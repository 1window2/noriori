import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show CheckedState;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/text_rules.dart';
import 'package:noriori/features/record/controller/journey_controller.dart';
import 'package:noriori/features/record/controller/journey_display.dart';
import 'package:noriori/features/record/controller/record_list_controller.dart' show nodeNamesOnProvider;
import 'package:noriori/features/record/controller/ride_filter.dart';
import 'package:noriori/features/record/ui/journey_choice_tile.dart';
import 'package:noriori/features/record/ui/journey_screen.dart';
import 'package:noriori/features/record/ui/ride_ticket.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import 'shown_text.dart';

// 여러 노선 한 번에 기록의 「왕복」 (DESIGN §6.1, 사용자 결정 2026-12-22).

final _skip = File('assets/pack/manifest.json').existsSync() ? null : '팩이 없다';

const _ongoing = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);

/// a –r1– m –r2– z 가 첫 후보, a –r3– q –r3– z 가 다른 후보. r3의 a→q는 한 방향이고, z에서는 r2 열차가 한 방향만 선다([stopOnly]).
Network _network({bool stopOnly = false}) {
  const routes = [
    ('r1', 'l1', ['a', 'm'], [2000]),
    ('r2', 'l2', ['m', 'z'], [2000]),
    ('r3', 'l3', ['a', 'q', 'z'], [4000, 4000]),
  ];
  final edges = <NetEdge>[];
  final routeEdges = <NetRouteEdge>[];
  final stops = <NetStop>[];
  final attrs = <NetAttr>[];
  for (final (id, line, nodes, meters) in routes) {
    for (var k = 0; k + 1 < nodes.length; k++) {
      final edge = '${id}_$k';
      edges.add(NetEdge(id: edge, n: edges.length + 1, from: nodes[k], to: nodes[k + 1], meters: meters[k]));
      routeEdges.add(NetRouteEdge(routeId: id, seq: k, edgeId: edge));
      attrs.add(NetAttr(edgeId: edge, lineId: line, operatorId: 'o', lineageId: 'lg-$line', carryoverGroup: 'c', period: _ongoing));
    }
    for (final (seq, node) in nodes.indexed) {
      stops.add(NetStop(routeId: id, seq: seq, node: node, kmCum: null, isStop: true, period: _ongoing));
    }
  }
  return Network(NetworkData(
    routes: [
      for (final (id, line, nodes, _) in routes)
        NetRoute(id: id, lineId: line, role: 'main', fromNode: nodes.first, toNode: nodes.last, closed: false),
    ],
    edges: edges,
    routeEdges: routeEdges,
    stops: stops,
    attrs: attrs,
    lives: [for (final edge in edges) NetLife(edgeId: edge.id, suspended: false, period: _ongoing)],
    units: const [],
    oneWays: const [NetOneWay(routeId: 'r3', edgeId: 'r3_0', from: 'a', to: 'q', period: _ongoing)],
    stopDirections: [
      if (stopOnly) const NetStopDirection(routeId: 'r2', node: 'z', direction: seqUp, label: null, period: _ongoing),
    ],
    publicNodes: const {'a', 'm', 'q', 'z', 'z2'},
    nodeGroups: const {'z': 'g_z', 'z2': 'g_z'},
    // 다른 후보는 환승이 없다. 느린 노선이라 환승 1번인 첫 후보보다 일반화 시간이 길다(8 km 16분 대 4 km 4.8분 + 환승 10분)
    lineTypes: const {'l3': 'monorail'},
  ));
}

const _names = {'a': 'Kokura', 'm': 'Mojikō', 'q': 'Shin-Unuma', 'z': 'Yonezawa Long Terminal', 'z2': 'Yonezawa'};
const _book = NameBook(lines: {'l1': 'Kagoshima Main Line', 'l2': 'San-yō Main Line', 'l3': 'Tōhoku Main Line'}, routes: {}, operators: {});

/// 줄바꿈용 이음표를 뺀 글이 [text]인 자리.
Finder _shown(String text) => find.byWidgetPredicate((w) => w is Text && spoken(w.data ?? '') == text);

const _box = ValueKey('journey-round-trip');
const _blocked = ValueKey('journey-way-back-blocked');
const _double = ValueKey('journey-round-trip-km');

Widget _app(Widget home, {required AppLocale locale, double scale = 1, Brightness brightness = Brightness.light, RouterConfig<Object>? router}) {
  final theme = appTheme(brightness);
  Widget scaled(BuildContext context, Widget? child) =>
      MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!);
  return TranslationProvider(
    child: router == null
        ? MaterialApp(
            theme: theme,
            locale: locale.flutterLocale,
            supportedLocales: AppLocaleUtils.supportedLocales,
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            builder: scaled,
            home: home,
          )
        : MaterialApp.router(
            theme: theme,
            locale: locale.flutterLocale,
            supportedLocales: AppLocaleUtils.supportedLocales,
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            builder: scaled,
            routerConfig: router,
          ),
  );
}

Future<void> _pump(
  WidgetTester tester, {
  AppLocale locale = AppLocale.ko,
  double width = 360,
  double scale = 1,
  String to = 'z',
  bool stopOnly = false,
  bool picked = true,
}) async {
  LocaleSettings.setLocaleSync(locale);
  addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
  tester.view.physicalSize = Size(width, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      networkProvider.overrideWithValue(_network(stopOnly: stopOnly)),
      nameBookProvider.overrideWithValue(_book),
      todayProvider.overrideWithValue('2026-12-21'),
      legLabelsProvider.overrideWith((ref, journey) async => [
            for (final leg in journey.legs) (line: _book.lines[leg.lineId]!, from: _names[leg.from]!, to: _names[leg.to]!),
          ]),
      boundaryLinksProvider.overrideWith((ref, key) async => (const <SelectorLink>[], const <SelectorLink>[])),
      journeyWorkerProvider.overrideWith((ref) async => null),
      routeMarksProvider.overrideWith((ref) async => RouteMarks.empty),
      sameNamedProvider.overrideWith((ref) async => SameNames.none),
      serviceNamesProvider.overrideWith((ref) async => const <String, String>{}),
      nodeNamesOnProvider.overrideWithValue((nodes, {date}) async => {for (final n in nodes) n: _names[n] ?? n}),
      journeyLinksProvider.overrideWithValue((route, carry) async => const <SelectorLink>[]),
    ],
    child: _app(
      JourneyScreen(
        initialFrom: picked ? (node: 'a', name: _names['a']!) : null,
        initialTo: picked ? (node: to, name: _names[to]!) : null,
      ),
      locale: locale,
      scale: scale,
    ),
  ));
  await tester.pumpAndSettle();
}

bool? _value(WidgetTester tester) => tester.widget<Checkbox>(find.descendant(of: find.byKey(_box), matching: find.byType(Checkbox))).value;

/// 후보 시트에서 [index]번 후보를 고른다.
Future<void> _choose(WidgetTester tester, int index) async {
  await tester.tap(find.byKey(const ValueKey('journey-route-row')));
  await tester.pumpAndSettle();
  await tester.tap(find.byType(JourneyChoiceTile).at(index));
  await tester.pumpAndSettle();
  if (find.byType(JourneyChoiceTile).evaluate().isNotEmpty) {
    Navigator.of(tester.element(find.byType(JourneyChoiceTile).first)).pop();
    await tester.pumpAndSettle();
  }
}

final class _FileAssets implements PackAssets {
  @override
  Future<String> manifestText() => File('assets/pack/manifest.json').readAsString();

  @override
  Future<String?> signatureText() async => null;

  @override
  Future<Uint8List> fileBytes(String name) => File('assets/pack/$name').readAsBytes();
}

const _today = '2026-12-21';
final _now = DateTime.utc(2026, 12, 21, 3).millisecondsSinceEpoch;

final class _Rig {
  _Rig(this.dir, this.session, this.network, this.book);

  final Directory dir;
  final AppSession session;
  final Network network;
  final NameBook book;

  List<Override> get overrides => [
        sessionProvider.overrideWithValue(session),
        networkProvider.overrideWithValue(network),
        nameBookProvider.overrideWithValue(book),
        editionProvider.overrideWithValue(session.pack.edition),
        todayProvider.overrideWithValue(_today),
        nowProvider.overrideWithValue(() => _now),
        journeyWorkerProvider.overrideWith((ref) async => null),
      ];

  ProviderContainer container() {
    final container = ProviderContainer(overrides: overrides);
    addTearDown(container.dispose);
    return container;
  }

  Journey find(String from, String to, String? date, {List<String> via = const []}) => planJourney(network, from, to,
      date: date == null ? null : DateSpan.parse(date), today: _today, via: via, viaChange: [for (final _ in via) false]) as Journey;

  /// 기록을 모두 비운다. 시험마다 같은 저장소를 쓴다.
  Future<void> clear() async {
    await session.db.customStatement('DROP TRIGGER IF EXISTS fail_back');
    for (final table in ['ride_cache', 'ride_leg_cache', 'ride_edge', 'ride_node', 'ride', 'trip']) {
      await session.db.customStatement('DELETE FROM $table');
    }
  }

  /// ID·시각·판을 뺀 모든 표의 내용. 만든 차례로 ID를 번호로 바꾼다.
  Future<List<String>> dump() async {
    final ids = <String, String>{};
    for (final (table, order) in [('trip', 'created_at'), ('ride', 'created_at, journey_seq')]) {
      final rows = await session.db.customSelect('SELECT id FROM $table ORDER BY $order').get();
      for (final (i, row) in rows.indexed) {
        ids[row.read<String>('id')] = '$table$i';
      }
    }
    final out = <String>[];
    for (final table in ['trip', 'ride', 'ride_leg', 'ride_cache', 'ride_leg_cache', 'ride_edge', 'ride_node']) {
      final rows = await session.db.customSelect('SELECT * FROM $table').get();
      final lines = [
        for (final row in rows)
          '$table ${[
            for (final MapEntry(:key, :value) in row.data.entries)
              if (key != 'created_at' && key != 'updated_at') '$key=${ids[value] ?? value}',
          ].join(' ')}',
      ]..sort();
      out.addAll(lines);
    }
    return out;
  }
}

Future<_Rig> _open() async {
  final dir = Directory.systemTemp.createTempSync('round_trip');
  Network? network;
  NameBook? book;
  final outcome = await ColdStart(
    paths: StorePaths(dir),
    assets: _FileAssets(),
    appBuild: 19,
    connect: openDirect,
    interpreter: (db) async {
      network = Network(await NetworkReader(db).read());
      book = await PackReader(db).nameBook();
      return RideInterpreter(network!);
    },
    now: () => _now,
  ).run();
  return _Rig(dir, (outcome as StartReady).session, network!, book!);
}

void main() {
  // 앱 글꼴로 잰다. 시험 글꼴은 글자가 모두 정사각이라 좁은 폭의 넘침이 실제와 다르다
  setUpAll(() async {
    final loader = FontLoader('Pretendard');
    for (final weight in const ['Regular', 'Medium', 'Bold']) {
      loader.addFont(Future.value(File('assets/fonts/Pretendard-$weight.otf').readAsBytesSync().buffer.asByteData()));
    }
    await loader.load();
  });

  group('도착 줄의 「왕복」', () {
    testWidgets('처음에는 꺼져 있고, 상자나 글자를 누르면 바뀌며 역 고르기는 열리지 않는다. 줄의 나머지는 역 고르기다', (tester) async {
      await _pump(tester);
      expect(_value(tester), isFalse);
      expect(find.byKey(_double), findsNothing);
      await tester.tap(find.descendant(of: find.byKey(_box), matching: find.byType(Checkbox)));
      await tester.pumpAndSettle();
      expect(_value(tester), isTrue);
      expect(find.byType(TextField), findsNothing);
      // 한 길 4 km 옆에 왕복 8 km
      expect(findShownContaining('4.0 km · '), findsWidgets);
      expect(tester.widget<Text>(find.byKey(_double)).data, '왕복 8.0 km');
      await tester.tap(find.descendant(of: find.byKey(_box), matching: find.text('왕복')));
      await tester.pumpAndSettle();
      expect(_value(tester), isFalse);
      expect(find.byKey(_double), findsNothing);
      await tester.tap(find.text(_names['z']!).first);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
    });

    testWidgets('역을 고르기 전에도 켤 수 있고, 같은 역이면 없다', (tester) async {
      await _pump(tester, picked: false);
      expect(find.byKey(_box), findsOneWidget);
      await tester.tap(find.byKey(_box));
      await tester.pump();
      expect(_value(tester), isTrue);
      await tester.pumpWidget(const SizedBox());
      await _pump(tester, to: 'a');
      expect(find.byKey(_box), findsNothing);
    });

    testWidgets('돌아올 수 없는 경로로 바꾸면 꺼지고 막히며 까닭을 보인다. 돌아오면 다시 켤 수 있고 저절로 켜지지 않는다', (tester) async {
      await _pump(tester);
      await tester.tap(find.byKey(_box));
      await tester.pumpAndSettle();
      expect(_value(tester), isTrue);
      await _choose(tester, 1);
      expect(findShownContaining('8.0 km · '), findsWidgets);
      expect(_value(tester), isFalse);
      expect(find.descendant(of: find.byKey(_blocked), matching: _shown(AppLocale.ko.buildSync().journey.wayBackOneWay)), findsOneWidget);
      // 막힌 상자를 눌러도 켜지지 않고 역 고르기도 열리지 않는다
      await tester.tap(find.byKey(_box));
      await tester.pumpAndSettle();
      expect(_value(tester), isFalse);
      expect(find.byType(TextField), findsNothing);
      await _choose(tester, 0);
      expect(find.byKey(_blocked), findsNothing);
      expect(_value(tester), isFalse);
      await tester.tap(find.byKey(_box));
      await tester.pumpAndSettle();
      expect(_value(tester), isTrue);
    });

    testWidgets('돌아오는 방향으로 탈 수 없는 역은 이름을 적는다', (tester) async {
      await _pump(tester, stopOnly: true);
      expect(_value(tester), isFalse);
      expect(_shown(AppLocale.ko.buildSync().journey.wayBackStop(name: _names['z']!)), findsOneWidget);
    });

    testWidgets('화면 읽기: 이름과 켜짐이 한 단추로 읽힌다', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester);
      final data = tester.getSemantics(find.bySemanticsLabel('왕복')).getSemanticsData();
      expect(data.flagsCollection.isChecked, CheckedState.isFalse);
      expect(data.hasAction(SemanticsAction.tap), isTrue);
      handle.dispose();
    });

    for (final locale in AppLocale.values) {
      for (final width in [320.0, 390.0]) {
        testWidgets('${locale.languageCode} ${width.toInt()}dp 큰 글자: 넘치지 않고 누르는 높이가 48dp 이상', (tester) async {
          for (final stopOnly in [false, true]) {
            await _pump(tester, locale: locale, width: width, scale: maxTextScale, stopOnly: stopOnly);
            expect(tester.takeException(), isNull);
            final size = tester.getSize(find.byKey(_box));
            expect(size.height, greaterThanOrEqualTo(48));
            expect(size.width, greaterThanOrEqualTo(48));
            // 이름은 한 줄이고 줄임표가 없다
            final label = tester.renderObject(find.descendant(of: find.byKey(_box), matching: find.byType(RichText)).last);
            expect(label.semanticBounds.height, lessThan(40));
            await tester.pumpWidget(const SizedBox());
          }
        });
      }
    }
  });

  group('저장 (실제 판)', () {
    late _Rig rig;
    setUpAll(() async {
      if (_skip == null) rig = await _open();
    });
    tearDown(() async {
      if (_skip == null) await rig.clear();
    });
    tearDownAll(() async {
      if (_skip != null) return;
      await rig.session.db.close();
      rig.dir.deleteSync(recursive: true);
    });

    // 경유, 직통 운행 계통, 한 노선, 앞날, 지난날의 폐선, 날짜 모름
    for (final (label, from, to, date, via) in [
      ('경유', 'n_yokohama', 'n_omiya', _today, const ['n_shinagawa']),
      ('직통 운행 계통', 'n_osaka_umeda_hankyu', 'n_kyoto_kawaramachi', _today, const <String>[]),
      ('한 노선', 'n_shinjuku', 'n_shibuya', _today, const <String>[]),
      ('앞날', 'n_yokohama', 'n_omiya', '2027-05-01', const <String>[]),
      ('지난날의 폐선', 'n_obihiro', 'n_nukabira', '1980-05-05', const <String>[]),
      ('날짜 모름', 'n_yokohama', 'n_omiya', null, const <String>[]),
    ]) {
      test('$label: 왕복 저장은 두 길을 손으로 따로 적은 것과 모든 표가 같다', skip: _skip, () async {
        final container = rig.container();
        final commands = container.read(journeyCommandsProvider);
        Future<String> title(Journey journey) async {
          final labels = await container.read(legLabelsProvider(journey).future);
          return '${labels.first.from} → ${labels.last.to}';
        }

        final journey = rig.find(from, to, date, via: via);
        final alight = List.filled(journey.legs.length - 1, true);
        final back = planWayBack(rig.network, journey, date: date, alight: alight);
        expect(back.exact, isTrue);
        final change = (await commands.save(journey, title: await title(journey), date: date, alight: alight, back: back)).change;
        final once = await rig.dump();
        final queries = container.read(recordQueriesProvider);
        final km = await queries.watchTotalKm10(today: _today).first;
        final edges = await queries.watchRiddenEdges(today: _today).first;
        final csv = await _csv(container, rig);
        // 여정 둘, 묶음 둘
        expect(change!.after.whereType<Trip>(), hasLength(2));
        final rides = change.after.whereType<Ride>().toList();
        expect({for (final ride in rides) ride.journeyId}, hasLength(2));
        expect({for (final ride in rides) ride.dateInput}, {date});

        await commands.undo(change);
        final live = await rig.session.records.snapshot();
        expect([...live.rides, ...live.trips].where((row) => !row.isDeleted), isEmpty);

        await rig.clear();
        final byHand = rig.find(to, from, date, via: via.reversed.toList());
        await commands.save(journey, title: await title(journey), date: date, alight: alight);
        // 손으로 하면 뒤에 적은 것이 늦다
        await rig.session.db.customStatement('UPDATE ride SET created_at = created_at - 1000');
        await rig.session.db.customStatement('UPDATE trip SET created_at = created_at - 1000');
        await commands.save(byHand, title: await title(byHand), date: date, alight: List.filled(byHand.legs.length - 1, true));
        expect(once, await rig.dump());
        expect(km, await queries.watchTotalKm10(today: _today).first);
        expect(edges, await queries.watchRiddenEdges(today: _today).first);
        expect(csv, await _csv(container, rig));
      });
    }

    test('목록: 두 묶음 줄이고 돌아오는 길이 뒤(최근 먼저면 위)다. 가져오기의 중복으로 세지 않고 백업에 그대로 든다', skip: _skip, () async {
      final container = rig.container();
      final journey = rig.find('n_yokohama', 'n_omiya', _today);
      final back = planWayBack(rig.network, journey, date: _today, alight: [true]);
      final change = ((await container.read(journeyCommandsProvider).save(journey, title: '가는 길', date: _today, alight: [true], back: back)).change)!;
      final all = await container.read(recordQueriesProvider).watchRides().first;
      final keys = [for (final ride in change.after.whereType<Ride>()) if (ride.journeySeq == 0) ride.rideId.value];
      final units =
          arrangeRides(all, const RideQuery(), tonesOf: (_) => RailTone.values.toSet(), groupOf: stationGroupOf(rig.network)).units;
      expect([for (final unit in units) (unit as JourneyUnit).key.value], keys.reversed.toList());
      final trips = await container.read(recordQueriesProvider).watchTrips(today: _today).first;
      expect([for (final trip in trips) trip.rides], [2, 2]);
      // 방향이 다르면 같은 기록이 아니다
      final rides = change.after.whereType<Ride>().toList();
      expect({for (final ride in rides) rideKeyOf(ride, rig.network)}, hasLength(4));
      final contents = await rig.session.records.snapshot();
      final file = BackupFile(
        header: BackupHeader(userVersion: userSchemaVersion, edition: rig.session.pack.edition, appBuild: 8, exportedAt: _now),
        contents: contents,
      );
      final before = await rig.dump();
      await rig.clear();
      await rig.session.records.merge(BackupFile.decode(file.encode()).contents);
      expect(await rig.dump(), before);
    });

    test('돌아오는 여정을 쓰다 실패하면 아무것도 남지 않는다. 다른 길이 오면 쓰지 않는다', skip: _skip, () async {
      final container = rig.container();
      final commands = container.read(journeyCommandsProvider);
      final journey = rig.find('n_yokohama', 'n_omiya', _today);
      final back = planWayBack(rig.network, journey, date: _today, alight: [true]);
      await rig.session.db.customStatement(
          "CREATE TRIGGER fail_back BEFORE INSERT ON ride WHEN (SELECT count(*) FROM ride) = 3 BEGIN SELECT RAISE(ABORT, '실패'); END");
      await expectLater(commands.save(journey, title: '가', date: _today, alight: [true], back: back), throwsA(anything));
      expect(await rig.dump(), isEmpty);
      await rig.session.db.customStatement('DROP TRIGGER fail_back');
      final wrong = WayBack(journey: rig.find('n_omiya', 'n_ueno', _today), alight: const []);
      expect(await commands.save(journey, title: '가', date: _today, alight: [true], back: wrong), isA<JourneySaveNoWayBack>());
      expect(await rig.dump(), isEmpty);
    });

for (final (round, count) in [(false, 2), (true, 4)]) {
      testWidgets('화면: 앞날이면${round ? ' 왕복도' : ''} 단추가 「예정 저장」이고, 저장하면 「예정 추가」와 곧 탈 승차권 하나가 뜬다', skip: _skip != null, (tester) async {
        LocaleSettings.setLocaleSync(AppLocale.ko);
        tester.view.physicalSize = const Size(390, 1600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        Future<void> settle() async {
          for (var i = 0; i < 25; i++) {
            await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
            await tester.pump(const Duration(milliseconds: 40));
          }
        }

        final t = AppLocale.ko.buildSync();
        final router = GoRouter(initialLocation: '/journey', routes: [
          GoRoute(
            path: '/journey',
            builder: (context, state) =>
                const JourneyScreen(initialFrom: (node: 'n_yokohama', name: '요코하마'), initialTo: (node: 'n_omiya', name: '오미야')),
          ),
          GoRoute(path: '/record', builder: (context, state) => const Scaffold(body: Text('목록'))),
        ]);
        // 앱의 라우터처럼 화면을 옮기면 자리 잡은 승차권을 닫는다. 저장이 옮긴 뒤에도 승차권은 남아 있어야 한다
        watchRideTicketRoutes(router);
        await tester.pumpWidget(ProviderScope(
          overrides: rig.overrides,
          child: _app(const SizedBox(), locale: AppLocale.ko, router: router),
        ));
        await settle();
        final save = find.byKey(const ValueKey('journey-save'));
        String label() => tester.widget<Text>(find.descendant(of: save, matching: find.byType(Text))).data!;
        expect(label(), t.session.save);
        // 사흘 뒤로 바꾼다
        final future = DateTime.parse(_today).add(const Duration(days: 3)).toIso8601String().substring(0, 10);
        await tester.tap(find.text(t.session.dateTitle));
        await settle();
        await tester.enterText(find.byType(TextField), future);
        await tester.tap(find.widgetWithText(FilledButton, t.session.apply));
        await settle();
        expect(label(), t.planned.save);
        expect(findShownContaining('${t.planned.badge} · '), findsOneWidget);
        if (round) {
          await tester.tap(find.byKey(_box));
          await settle();
        }
        await tester.tap(save);
        await settle();
        expect(find.text('목록'), findsOneWidget);
        expect(findShown(t.planned.added), findsOneWidget);
        expect(find.byType(RideTicket), findsOneWidget);
        expect(find.textContaining('D-3'), findsWidgets);
        expect(findShown(t.journey.saved(n: count)), findsNothing);
        Future<Iterable<Ride>> live() async =>
            (await tester.runAsync(() async => (await rig.session.records.snapshot()).rides.where((ride) => !ride.isDeleted)))!;
        expect([for (final ride in await live()) ride.dateInput], List.filled(count, future));
        await tester.tap(find.text(t.record.undo));
        await settle();
        expect(await live(), isEmpty);
        await tester.pumpWidget(const SizedBox());
        await settle();
      });
    }

    testWidgets('화면: 켜고 「기록하기」를 누르면 둘 다 저장되고 알림 하나, 되돌리기 한 번에 둘 다 없어진다', skip: _skip != null, (tester) async {
      LocaleSettings.setLocaleSync(AppLocale.ko);
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Future<void> settle() async {
        for (var i = 0; i < 25; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
          await tester.pump(const Duration(milliseconds: 40));
        }
      }

      final router = GoRouter(initialLocation: '/journey', routes: [
        GoRoute(
          path: '/journey',
          builder: (context, state) =>
              const JourneyScreen(initialFrom: (node: 'n_yokohama', name: '요코하마'), initialTo: (node: 'n_omiya', name: '오미야')),
        ),
        GoRoute(path: '/record', builder: (context, state) => const Scaffold(body: Text('목록'))),
      ]);
      await tester.pumpWidget(ProviderScope(
        overrides: rig.overrides,
        child: _app(const SizedBox(), locale: AppLocale.ko, router: router),
      ));
      await settle();
      await tester.tap(find.byKey(_box));
      await settle();
      expect(find.byKey(_double), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('journey-save')));
      await settle();
      expect(find.text('목록'), findsOneWidget);
      expect(findShown(AppLocale.ko.buildSync().journey.savedRoundTrip(n: 4)), findsOneWidget);
      Future<int> live() async => (await tester.runAsync(() async =>
          (await rig.session.records.snapshot()).rides.where((ride) => !ride.isDeleted).length))!;
      expect(await live(), 4);
      await tester.tap(find.text(AppLocale.ko.buildSync().record.undo));
      await settle();
      expect(await live(), 0);
      await tester.pumpWidget(const SizedBox());
      await settle();
    });
  });
}

/// 전체판 CSV의 기록 줄에서 ID·시각 칸을 뺀 것.
Future<String> _csv(ProviderContainer container, _Rig rig) async {
  final exporter = CsvExporter(rig.network, await container.read(packReaderProvider).exportNames());
  final contents = await rig.session.records.snapshot();
  return utf8.decode(compatBytes(exporter.compat(contents.rides, today: _today)).bytes, allowMalformed: true);
}
