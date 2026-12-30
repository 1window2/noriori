import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/record/controller/journey_controller.dart';
import 'package:noriori/features/record/controller/journey_display.dart';
import 'package:noriori/features/record/controller/ride_query_controller.dart';
import 'package:noriori/features/record/ui/journey_detail.dart';
import 'package:noriori/features/record/ui/journey_screen.dart';
import 'package:noriori/features/record/ui/walk_text.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';

import 'real_pack_rig.dart';
import 'shown_text.dart';

// 운행 계통이 서지 않는 역을 지나 옆 역으로 넘어가는 경계 (DESIGN §6.1). 伊予鉄道 6系統은 西堀端에 서지 않고 本町線의 本町一丁目로 넘어간다: 걷지 않았고,
// 타고 내리는 역은 本町一丁目 하나다. 두 역에 모두 서거나 모두 서지 않는 꼴은 core의 journey_service_hop_test다.

const _city = 'n_matsuyama_city_iyotetsu_hanazono', _north = 'n_honmachi_6_chome';
const _passed = 'n_nishihoribata', _served = 'n_honmachi_1_chome';

void main() {
  late RealPack rig;
  setUpAll(() async {
    if (noPack == null) rig = await RealPack.open();
  });
  tearDownAll(() async {
    if (noPack == null) await rig.close();
  });

  ProviderContainer open() => ProviderContainer(overrides: [...rig.overrides, journeyWorkerProvider.overrideWith((ref) async => null)]);

  Future<void> show(WidgetTester tester, ProviderContainer container, String from, String to, {AppLocale locale = AppLocale.ko, double width = 393, double scale = 1}) async {
    LocaleSettings.setLocaleSync(locale);
    addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
    tester.view.physicalSize = Size(width, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(TranslationProvider(
      child: UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: appTheme(Brightness.light),
          locale: locale.flutterLocale,
          supportedLocales: AppLocaleUtils.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
          home: JourneyScreen(initialFrom: (node: from, name: '가'), initialTo: (node: to, name: '나')),
        ),
      ),
    ));
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  Future<void> leave(WidgetTester tester, ProviderContainer container) async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(seconds: 1));
  }

  Iterable<StopTitle> titles(WidgetTester tester) => tester.widgetList<WalkText>(find.byType(WalkText)).map((widget) => widget.title);
  JourneyStationRow boundary(WidgetTester tester) => tester
      .widgetList<JourneyStationRow>(find.byType(JourneyStationRow))
      .singleWhere((row) => row.role == StationRole.boundary && row.call?.hop != null);

  for (final (from, to) in const [(_city, _north), (_north, _city)]) {
    testWidgets('마츠야마 6계통 $from→$to: 6개 역이고, 경계는 혼마치잇초메 하나에 걷는 표시가 없다', skip: noPack != null, (tester) async {
      final container = open();
      await show(tester, container, from, to);
      final t = AppLocale.ko.buildSync();
      expect(findShownContaining(t.journey.stops(n: 6)), findsWidgets);
      expect(titles(tester).where((title) => title.walk), isEmpty);
      final row = boundary(tester);
      expect((row.name, row.passing, row.value), (const StopTitle('혼마치잇초메'), '니시호리바타', false), reason: '한 계통이 끝까지 달리면 꺼진 채 열린다');
      expect(find.text(t.record.passedAt(name: '니시호리바타')), findsOneWidget);
      // 화면 낭독: 스위치는 대표 역의 이름으로, 지난 역은 역 이름과 함께 읽는다
      final handle = tester.ensureSemantics();
      expect(find.bySemanticsLabel(RegExp('^혼마치잇초메 · ')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('^혼마치잇초메\n니시호리바타 통과')), findsOneWidget);
      handle.dispose();
      // 켜고 꺼도 역 수와 이름은 같다
      row.onChanged!(true);
      await tester.pump(const Duration(milliseconds: 50));
      expect((boundary(tester).value, boundary(tester).name), (true, const StopTitle('혼마치잇초메')));
      expect(findShownContaining(t.journey.stops(n: 6)), findsWidgets);
      expect(titles(tester).where((title) => title.walk), isEmpty);
      expect(find.text(t.record.passedAt(name: '니시호리바타')), findsOneWidget);
      await leave(tester, container);
    });
  }

  testWidgets('좁은 폭과 큰 글자에서 세 언어 모두 지난 역이 한 줄에 온전하다', skip: noPack != null, (tester) async {
    for (final locale in AppLocale.values) {
      final container = open();
      await show(tester, container, _city, _north, locale: locale, width: 320, scale: 1.2);
      final passing = boundary(tester).passing!;
      final text = find.text(locale.buildSync().record.passedAt(name: passing));
      expect(text, findsOneWidget, reason: '$locale');
      expect(tester.takeException(), isNull, reason: '$locale');
      await leave(tester, container);
    }
  });

  test('후보 목록과 경로 그림도 대표 역의 이름만 적고, 역 수가 상세와 같다', skip: noPack, () async {
    for (final (from, to, off, on) in const [(_city, _north, _passed, _served), (_north, _city, _served, _passed)]) {
      final container = open();
      final query = journeyDisplayProvider(JourneyQuery(from: from, to: to, date: rig.today));
      final kept = container.listen(query, (_, _) {});
      final display = (await container.read(query.future))!;
      final view = display.choices.first;
      expect((view.stopCount, view.shownTransfers), (6, 0));
      expect(view.stops.map((stop) => stop.title.walk), everyElement(isFalse));
      expect(display.changeName(off, on), const StopTitle('혼마치잇초메'));
      kept.close();
      container.dispose();
    }
  });

  test('날짜를 고쳐 저장하면 승하차는 새 날짜의 정차로 정한다', () {
    // r1(l1): a – x, r2(l2): y – d. 계통은 2018-03-01부터 x에서 y로 넘어가고 x에는 서지 않는다. 그 전에는 두 역 사이를 걸었다
    const always = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);
    const late = NetPeriod.fromRow(fromLo: '2018-03-01', fromHi: '2018-03-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);
    const lines = [('r1', 'l1', 'a', 'x'), ('r2', 'l2', 'y', 'd')];
    final network = Network(NetworkData(
      routes: [for (final (id, line, from, to) in lines) NetRoute(id: id, lineId: line, role: 'main', fromNode: from, toNode: to, closed: false)],
      edges: [for (final (i, (id, _, from, to)) in lines.indexed) NetEdge(id: 'e_$id', n: i + 1, from: from, to: to, meters: 1000)],
      routeEdges: [for (final (id, _, _, _) in lines) NetRouteEdge(routeId: id, seq: 0, edgeId: 'e_$id')],
      stops: [
        for (final (id, _, from, to) in lines)
          for (final (i, node) in [from, to].indexed) NetStop(routeId: id, seq: i, node: node, kmCum: i.toDouble(), isStop: true, isEndPoint: false, period: always),
      ],
      attrs: [for (final (id, line, _, _) in lines) NetAttr(edgeId: 'e_$id', lineId: line, operatorId: 'o', lineageId: line, carryoverGroup: line, period: always)],
      lives: [for (final (id, _, _, _) in lines) NetLife(edgeId: 'e_$id', suspended: false, period: always)],
      units: const [],
      publicNodes: const {'a', 'x', 'y', 'd'},
      nodeGroups: const {},
      services: [
        NetService(id: 's', closed: false, editions: [
          NetServiceEdition(period: late, stops: const {'a', 'y', 'd'}, parts: [
            for (final (id, _, from, to) in lines) NetServicePart(routeId: id, from: from, to: to),
          ]),
        ]),
      ],
    ));
    List<Ride> members(String? date) => [
          for (final (i, (route, line, from, to)) in lines.indexed)
            Ride(
              rideId: RideId('m$i'),
              datasetVersion: 'v',
              createdAt: 1,
              updatedAt: 1,
              deviceId: 'd',
              dateInput: date,
              journeyId: const RideId('m0'),
              journeySeq: i,
              legs: [
                RideLeg(
                  seq: 0,
                  lineId: LineId(line),
                  routeId: RouteId(route),
                  fromNode: NodeId(from),
                  toNode: NodeId(to),
                  direction: seqUp,
                  lineLabel: line,
                  fromLabel: from,
                  toLabel: to,
                ),
              ],
            ),
        ];
    const both = [(from: true, to: true), (from: true, to: true)];
    const served = [(from: true, to: false), (from: true, to: true)];
    // 날짜를 고치지 않으면 저장된 날짜다
    expect(editedEnds(network, members('2015-05-01'), const [true]), both);
    expect(editedEnds(network, members('2026-12-01'), const [true]), served);
    // 고치면 새 날짜다. 날짜 모름으로 고친 것도 고친 것이다
    expect(editedEnds(network, members('2015-05-01'), const [true], date: (input: '2026-12-01')), served);
    expect(editedEnds(network, members('2026-12-01'), const [true], date: (input: '2015-05-01')), both);
    expect(editedEnds(network, members('2015-05-01'), const [true], date: (input: null)), editedEnds(network, members(null), const [true]));
  });

  test('걸어서 갈아타는 두 역은 걷는 표시를 그대로 단다(코베→모지)', skip: noPack, () async {
    final container = open();
    // 三ノ宮–三宮 간접환승
    final journey = planJourneyChoices(rig.network, 'n_kobe', 'n_moji', date: DateSpan.parse(rig.today), today: rig.today).all.map((c) => c.journey).firstWhere(
        (j) => [for (var b = 0; b + 1 < j.legs.length; b++) b].any((b) => !rig.network.sameStation(j.legs[b].to, j.legs[b + 1].from)));
    final query = journeyDisplayProvider(JourneyQuery(from: 'n_kobe', to: 'n_moji', date: rig.today));
    final kept = container.listen(query, (_, _) {});
    final display = (await container.read(query.future))!;
    final view = display.choices.firstWhere((c) => c.journey.pathKey == journey.pathKey);
    final walked = view.stops.where((stop) => stop.mark == StopMark.walk);
    expect(walked, isNotEmpty);
    expect(walked.every((stop) => stop.title.walk), isTrue);
    expect(serviceHopsOf(rig.network, journey), isEmpty);
    kept.close();
    container.dispose();
  });

  group('저장', skip: noPack, () {
    late ProviderContainer container;
    setUp(() async {
      for (final table in ['ride_cache', 'ride_leg_cache', 'ride_edge', 'ride_node', 'ride', 'trip']) {
        await rig.session.db.customStatement('DELETE FROM $table');
      }
      container = open();
      addTearDown(container.dispose);
    });

    Future<List<Ride>> members() async {
      final rows = await rig.session.db.customSelect('SELECT DISTINCT journey_id AS id FROM ride').getSingle();
      return [...await rig.session.records.ridesInJourney(RideId(rows.read<String>('id')))]..sort(compareJourneyMembers);
    }

    Journey find(String from, String to) => planJourney(rig.network, from, to, date: DateSpan.parse(rig.today), today: rig.today) as Journey;
    JourneyShape shape(List<Ride> rides) => rideJourneyShape(rides, stationGroupOf(rig.network), walks: stationWalkOf(rig.network), hops: serviceHopsBetween(rig.network));

    /// 넘어가는 경계의 (앞 기록 도착, 뒤 기록 출발).
    (bool, bool) endsOf(List<Ride> rides) {
      final m = [for (var i = 0; i + 1 < rides.length; i++) i]
          .singleWhere((i) => !rig.network.sameStation(rides[i].legs.last.toNode.value, rides[i + 1].legs.first.fromNode.value));
      return (rides[m].toAlighted, rides[m + 1].fromAlighted);
    }

    for (final (from, to, on) in const [(_city, _north, (false, true)), (_north, _city, (true, false))]) {
      test('$from→$to: 켜면 혼마치잇초메에서만 내리고 탔고, 끄면 어느 쪽도 아니다. 다시 열고 고쳐도 같다', () async {
        final journey = find(from, to);
        final b = serviceHopsOf(rig.network, journey).indexWhere((hop) => hop != null);
        List<bool> alight(bool value) => [for (var i = 0; i + 1 < journey.legs.length; i++) i == b && value];
        final commands = container.read(journeyCommandsProvider);
        await commands.save(journey, title: '여정', date: rig.today, alight: alight(true));
        var rides = await members();
        expect((endsOf(rides), shape(rides)), (on, JourneyShape.ok));
        final alighted = {
          for (final row in await rig.session.db.customSelect("SELECT DISTINCT node AS id FROM ride_node WHERE role = 'alighted'").get()) row.read<String>('id'),
        };
        expect(alighted, contains(_served));
        expect(alighted, isNot(contains(_passed)));

        // 다시 열면 켜진 채이고, 그대로 저장하면 바뀌는 것이 없다
        Journey back() => storedJourney(rig.network, [for (final ride in rides) ...ride.legs], date: rig.today);
        JourneyEditSeed seed() => JourneyEditSeed(key: rides.first.journeyId!.value, members: rides);
        expect(back().pathKey, journey.pathKey);
        expect(storedAlights(rides), alight(true));
        expect(await commands.saveEdit(seed(), back(), stored: true, date: rig.today, dateTouched: false, alight: storedAlights(rides)), isA<JourneyEditUnchanged>());

        // 끄고, 다시 켠다
        for (final value in const [false, true]) {
          expect(await commands.saveEdit(seed(), back(), stored: true, date: rig.today, dateTouched: false, alight: alight(value)), isA<JourneyEditSaved>());
          rides = await members();
          expect((endsOf(rides), shape(rides), storedAlights(rides)[b]), (value ? on : (false, false), JourneyShape.ok, value));
        }

        // 목록에서도 온전한 한 묶음이다
        final sub = container.listen(rideListResultProvider(RideScope.home), (_, _) {});
        addTearDown(sub.close);
        for (var i = 0; i < 200 && !(sub.read().value?.units.isNotEmpty ?? false); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        expect((sub.read().value!.units.single as JourneyUnit).journey.shape, JourneyShape.ok);
      });
    }

    test('끈 채로 새로 저장해도 온전하고, 두 끝을 모두 내린 것으로 남긴 옛 기록도 「확인 필요」가 아니다', () async {
      final journey = find(_city, _north);
      await container.read(journeyCommandsProvider).save(journey, title: '여정', date: rig.today, alight: List.filled(journey.legs.length - 1, false));
      final rides = await members();
      expect((endsOf(rides), shape(rides)), ((false, false), JourneyShape.ok));
      final m = [for (var i = 0; i + 1 < rides.length; i++) i].singleWhere((i) => rides[i].legs.last.toNode.value == _passed);
      Ride with_(Ride ride, {bool? from, bool? to}) => ride.piece(
            id: ride.rideId,
            legs: ride.legs,
            transferNodes: ride.transferNodes,
            fromAlighted: from ?? ride.fromAlighted,
            toAlighted: to ?? ride.toAlighted,
            updatedAt: ride.updatedAt,
            deletedAt: null,
          );
      expect(shape([for (final (i, ride) in rides.indexed) i == m ? with_(ride, to: true) : (i == m + 1 ? with_(ride, from: true) : ride)]), JourneyShape.ok);
    });
  });
}
