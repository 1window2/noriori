import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/features/record/controller/browse_controller.dart';
import 'package:noriori/features/record/controller/train_session_controller.dart';
import 'package:noriori/features/record/ui/line_search_screen.dart';
import 'package:noriori/features/record/ui/record_edit_screen.dart';
import 'package:noriori/features/record/ui/record_split_screen.dart';
import 'package:noriori/features/record/ui/journey_rows.dart';
import 'package:noriori/features/record/ui/train_session_screen.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';

import 'real_pack_rig.dart';
import 'station_rig.dart';
import 'train_rig.dart';

/// 애칭 열차로 탄 기록의 표시·검색·수정 (DESIGN §2.13·§5·§6.1). 실제 판으로 본다.
void main() {
  late RealPack rig;
  setUp(() async {
    if (noPack == null) rig = await RealPack.open();
  });
  tearDown(() async {
    LocaleSettings.setLocaleSync(AppLocale.ko);
    if (noPack == null) await rig.close();
  });

  var made = 0;

  /// [train]의 [from]에서 [to]까지 탄 기록. [as]를 주면 그 ID로 적는다(판에서 빠진 열차).
  Ride ride(String train, String from, String to, {String date = '2026-12-20', String? as, RideId? journey, int? seq, List<NodeId> transfers = const []}) {
    final legs = NamedTrains.of(rig.network).resolve(train, from, to, date: DateSpan.parse(date)).initial!.legs;
    final names = rig.book;
    final id = RideId('ride-${made++}');
    final at = RealPack.now + made;
    return Ride(
      rideId: id,
      legs: [
        for (final leg in legs)
          leg.labeled(lineLabel: names.lines[leg.lineId.value]!, fromLabel: '출발', toLabel: '도착'),
      ],
      datasetVersion: rig.session.pack.edition,
      createdAt: at,
      updatedAt: at,
      deviceId: 'test',
      dateInput: date,
      journeyId: journey,
      journeySeq: seq,
      transferNodes: transfers,
      namedTrainId: NamedTrainId(as ?? train),
    );
  }

  Future<void> put(WidgetTester tester, List<Ride> rides) async {
    await tester.runAsync(() => rig.session.records.apply(Change(before: const [], after: rides)));
  }

  Future<Ride> stored(StationApp app, Ride ride) async => (await app.tester.runAsync(() => rig.session.records.ride(ride.rideId)))!;

  const tap = tapShown;

  void noIds() => expect(find.textContaining('nt_', findRichText: true), findsNothing);

  const tall = Size(390, 2000);

  testWidgets('기록 수정의 환승한 역에는 그날 없던 역이 없다. 이미 고른 역은 남아 풀 수 있다', skip: noPack != null, (tester) async {
    for (final date in [null, '2026-05-05']) {
      final id = RideId('soya-${made++}');
      await put(tester, [
        Ride(
          rideId: id,
          legs: const [
            RideLeg(
                seq: 0,
                lineId: LineId('l_soya_main_line'),
                routeId: RouteId('r_soya_main_line'),
                fromNode: NodeId('n_asahikawa'),
                toNode: NodeId('n_wakkanai'),
                lineLabel: '소야 본선',
                fromLabel: '아사히카와',
                toLabel: '왓카나이'),
          ],
          datasetVersion: rig.session.pack.edition,
          createdAt: RealPack.now + made,
          updatedAt: RealPack.now + made,
          deviceId: 'test',
          dateInput: date,
          transferNodes: const [NodeId('n_minami_pippu')],
        ),
      ]);
      await openAt(tester, rig, '/record/${id.value}', size: const Size(390, 4000), (app) async {
        await app.settle(20);
        await tap(app, find.byKey(const PageStorageKey<String>('transfers')));
        Finder box(String name) => find.byWidgetPredicate((w) => w is CheckboxListTile && w.title is Text && (w.title! as Text).data!.startsWith(name));
        expect(box('비후카'), findsOneWidget);
        expect(box('키타핏푸'), findsNothing, reason: '2021-03-13에 닫았다');
        expect(box('니시나가야마'), findsNothing);
        expect(tester.widget<CheckboxListTile>(box('미나미핏푸')).value, isTrue);
        await tap(app, box('미나미핏푸'));
        expect(tester.widget<CheckboxListTile>(box('미나미핏푸')).value, isFalse, reason: '저장된 역은 풀어도 다시 고를 수 있다');
        await tap(app, find.text(app.tester.element(find.byType(RecordEditScreen)).t.editRide.save));
        final saved = (await tester.runAsync(() => rig.session.records.ride(id)))!;
        expect(saved.transferNodes, isEmpty);
      });
    }
  });

  testWidgets('기록 수정의 환승한 역을 펼쳐도 목록 아래 구분선은 한 줄이다', skip: noPack != null, (tester) async {
    final it = ride('nt_haruka', 'n_kyoto', 'n_kansai_airport');
    await put(tester, [it]);
    await openAt(tester, rig, '/record/${it.rideId.value}', size: const Size(390, 6000), (app) async {
      await app.settle(20);
      final tile = find.byKey(const PageStorageKey<String>('transfers'));
      // 모양을 주면 Material이, 주지 않으면 DecoratedBox가 테를 그린다
      Iterable<Border> edges() => [
            for (final widget in tester.widgetList(find.descendant(of: tile, matching: find.byWidgetPredicate((widget) => widget is Material || widget is DecoratedBox))))
              switch (widget) {
                Material(:final shape) => shape,
                DecoratedBox(decoration: ShapeDecoration(:final shape)) => shape,
                _ => null,
              },
          ].whereType<Border>();
      for (final open in [false, true]) {
        if (open) await tap(app, tile);
        expect(find.descendant(of: tile, matching: find.byType(CheckboxListTile)), open ? findsWidgets : findsNothing);
        expect(edges(), isNotEmpty);
        expect(edges().every((edge) => edge.top.style == BorderStyle.none && edge.bottom.style == BorderStyle.none), isTrue, reason: '펼침 $open');
        final bottom = tester.getRect(tile).bottom;
        final below = find.byType(Divider).evaluate().where((line) => (tester.getRect(find.byWidget(line.widget)).top - bottom).abs() < 30);
        expect(below, hasLength(1), reason: '펼침 $open');
      }
    });
  });

  for (final (locale, text) in const [(AppLocale.ko, '하루카 탑승'), (AppLocale.ja, 'はるか'), (AppLocale.en, 'Haruka')]) {
    testWidgets('기록 목록과 활동은 여러 노선에 걸친 열차 기록을 열차 이름 한 줄로 적는다 (${locale.languageCode})', skip: noPack != null, (tester) async {
      await put(tester, [ride('nt_haruka', 'n_kyoto', 'n_kansai_airport')]);
      await openAt(tester, rig, '/rides?line=l_hanwa_line', locale: locale, (app) async {
        await app.settle(20);
        expect(find.byType(RideCard), findsOneWidget);
        expect(find.descendant(of: find.byType(RideCard), matching: shown(text)), findsOneWidget);
        expect(find.descendant(of: find.byType(RideCard), matching: shown('99.7 km')), findsOneWidget);
        expect(shown(rig.book.lines['l_tokaido_main_line']!), findsNothing);
        app.router.go('/stats/activity');
        await app.settle(30);
        expect(shown(text), findsOneWidget);
        expect(shown(rig.book.lines['l_tokaido_main_line']!), findsNothing);
        noIds();
      });
    });
  }

  testWidgets('이어 탄 기록 안에서는 열차마다 하위 한 줄이다', skip: noPack != null, (tester) async {
    const key = RideId('ride-0');
    made = 0;
    await put(tester, [
      ride('nt_nozomi', 'n_tokyo', 'n_shin_osaka', journey: key, seq: 0),
      ride('nt_haruka', 'n_shin_osaka', 'n_kansai_airport', journey: key, seq: 1),
    ]);
    await openAt(tester, rig, '/rides?line=l_tokaido_shinkansen', size: tall, (app) async {
      await app.settle(20);
      // 접힌 묶음의 줄도 열차 이름이다
      expect(find.descendant(of: find.byType(JourneyLinesLine), matching: shown('노조미')), findsWidgets);
      if (find.byType(JourneyChildRow).evaluate().isEmpty) await tap(app, find.byType(JourneyHead));
      expect(find.byType(JourneyChildRow), findsNWidgets(2));
      expect(find.descendant(of: find.byType(JourneyChildRow), matching: shown('노조미 탑승')), findsOneWidget);
      expect(find.descendant(of: find.byType(JourneyChildRow), matching: shown('하루카 탑승')), findsOneWidget);
      expect(shown('도카이도 본선'), findsNothing);
    });
  });

  testWidgets('기록 검색은 열차의 이름과 별칭을 찾는다', skip: noPack != null, (tester) async {
    await put(tester, [
      ride('nt_haruka', 'n_kyoto', 'n_kansai_airport'),
      ride('nt_meihan', 'n_osaka_namba_kintetsu', 'n_kintetsu_nagoya'),
    ]);
    await openAt(tester, rig, '/map', size: tall, (app) async {
      app.container.read(recordViewProvider.notifier).set(RecordView.rides);
      app.router.go('/record');
      await app.settle(20);
      expect(find.byType(RideCard), findsNWidgets(2));
      final names = await tester.runAsync(() => app.container.read(packReaderProvider).nameTexts('named_train', ['nt_meihan', 'nt_haruka']));
      expect(names!['nt_meihan'], contains('히노토리'));
      await tap(app, find.byIcon(Icons.search).first);
      for (final (train, mine) in const [('nt_meihan', '메이한'), ('nt_haruka', '하루카')]) {
        for (final name in names[train]!) {
          await tester.enterText(find.byType(TextField).first, name);
          await app.settle(20);
          expect(find.byType(RideCard), findsOneWidget, reason: name);
          expect(find.descendant(of: find.byType(RideCard), matching: shown(mine)), findsOneWidget, reason: name);
        }
      }
    });
  });

  group('기록 수정', () {
    Future<void> edit(WidgetTester tester, Ride it, Future<void> Function(StationApp app) body, {Size size = tall, double scale = 1, AppLocale locale = AppLocale.ko}) async {
      await put(tester, [it]);
      await openAt(tester, rig, '/map', size: size, scale: scale, locale: locale, (app) async {
        unawaited(app.router.push<void>('/record/${it.rideId.value}'));
        await app.settle(30);
        expect(find.byType(RecordEditScreen), findsOneWidget);
        await body(app);
      });
    }

    Finder card() => find.byIcon(Icons.chevron_right).first;
    Finder saveButton() => find.widgetWithText(TextButton, t.editRide.save);

    testWidgets('노선이 하나인 열차 기록도 열차 화면으로 구간을 고치고 열차가 남는다', skip: noPack != null, (tester) async {
      final it = ride('nt_nozomi', 'n_tokyo', 'n_shin_osaka');
      await edit(tester, it, (app) async {
        expect(shown('노조미 탑승 · 552.6 km'), findsOneWidget);
        await tap(app, card());
        final screen = find.byType(TrainSessionScreen);
        expect(screen, findsOneWidget);
        final scope = ProviderScope.containerOf(tester.element(screen));
        final open = scope.read(trainSessionProvider);
        expect((open.rows[open.from!].node, open.rows[open.to!].node), ('n_tokyo', 'n_shin_osaka'));
        final session = scope.read(trainSessionProvider.notifier);
        int at(String node) => scope.read(trainSessionProvider).rows.indexWhere((row) => row.node == node);
        session.tap(at('n_tokyo'));
        expect(session.tap(at('n_nagoya')), TrainTap.done);
        await app.settle(5);
        await tap(app, keyed('train-save'));
        expect(screen, findsNothing);
        expect(shown('노조미 탑승 · 366.0 km'), findsOneWidget);
        expect(keyed('ride-train-released'), findsNothing);
        await tap(app, saveButton());
        final after = await stored(app, it);
        expect((after.namedTrainId?.value, after.legs.last.toNode.value), ('nt_nozomi', 'n_nagoya'));
      });
    });

    testWidgets('「열차 지정 해제」 뒤에는 노선 이름으로 적고 노선부터 고른다. 원래대로 돌리면 열차가 돌아온다', skip: noPack != null, (tester) async {
      final it = ride('nt_haruka', 'n_kyoto', 'n_kansai_airport');
      await edit(tester, it, (app) async {
        await tap(app, keyed('ride-train-release'));
        expect(shown('하루카 탑승'), findsNothing);
        expect(shown('도카이도 본선 → '), findsOneWidget);
        // 직접 뗀 것은 알리지 않는다
        expect(keyed('ride-train-released'), findsNothing);
        expect(shown(t.editRide.multiLineLocked), findsNothing);
        await tap(app, find.text(t.editRide.reset));
        expect(shown('하루카 탑승'), findsOneWidget);
        await tap(app, keyed('ride-train-release'));
        await tap(app, card());
        expect(find.byType(TrainSessionScreen), findsNothing);
        expect(find.byType(LineSearchScreen), findsOneWidget);
        Navigator.of(tester.element(find.byType(LineSearchScreen))).pop();
        await app.settle(10);
        await tap(app, saveButton());
        final after = await stored(app, it);
        expect(after.namedTrainId, isNull);
        expect(after.legs.length, it.legs.length);
      });
    });

    testWidgets('메모만 고치면 열차가 그대로이고, 그날 다니지 않은 날짜로 고치면 저장 전에 알린다', skip: noPack != null, (tester) async {
      final it = ride('nt_haruka', 'n_kyoto', 'n_kansai_airport');
      await edit(tester, it, (app) async {
        await tester.enterText(find.widgetWithText(TextField, t.editRide.note), '창가');
        await app.settle(5);
        expect(keyed('ride-train-released'), findsNothing);
        await tester.enterText(find.widgetWithText(TextField, t.editRide.date), '1994-09-03');
        await app.settle(10);
        expect(shown('하루카 경로와 다름 · 열차 표시 해제'), findsOneWidget);
        expect(shown('하루카 탑승'), findsNothing);
        await tester.enterText(find.widgetWithText(TextField, t.editRide.date), '2026-12-20');
        await app.settle(10);
        expect(keyed('ride-train-released'), findsNothing);
        await tap(app, saveButton());
        final after = await stored(app, it);
        expect((after.note, after.namedTrainId?.value), ('창가', 'nt_haruka'));
      });
    });

    for (final (date, kept) in const [('2015-08-23', true), ('2015-08-24', false)]) {
      testWidgets('마지막 호쿠토세이의 기록을 $date로 고치면 ${kept ? '열차가 남는다' : '알리고 열차를 떼며, 저장은 막히지 않는다'}', skip: noPack != null, (tester) async {
        final it = ride('nt_hokutosei', 'n_ueno', 'n_sapporo', date: '2015-08-20');
        await edit(tester, it, (app) async {
          await tester.enterText(find.widgetWithText(TextField, t.editRide.date), date);
          await app.settle(10);
          expect(keyed('ride-train-released'), kept ? findsNothing : findsOneWidget);
          await tap(app, saveButton());
          final after = await stored(app, it);
          expect((after.dateInput, after.namedTrainId?.value), (date, kept ? 'nt_hokutosei' : null));
          expect(after.legs.length, it.legs.length);
        });
      });
    }

    testWidgets('기록 나누기: 열차가 지나친 역은 통과라고 적고, 거기서 내린 것으로 나누면 열차가 떨어진다고 먼저 알린다', skip: noPack != null, (tester) async {
      final it = ride('nt_haruka', 'n_shin_osaka', 'n_kansai_airport');
      await edit(tester, it, (app) async {
        await tap(app, find.widgetWithText(TextButton, t.editRide.split));
        final screen = find.byType(RecordSplitScreen);
        Finder row(String name) => find.ancestor(of: find.descendant(of: screen, matching: find.textContaining(name, findRichText: true)), matching: find.byType(InkWell));
        expect(find.descendant(of: screen, matching: shown('신이마미야  통과', exact: true)), findsOneWidget);
        expect(find.descendant(of: screen, matching: shown('텐노지', exact: true)), findsOneWidget);
        await tap(app, row('텐노지'));
        expect(keyed('split-train-off'), findsNothing);
        await tap(app, row('텐노지'));
        await tap(app, row('신이마미야'));
        expect(find.descendant(of: screen, matching: shown('하루카 표시 해제')), findsOneWidget);
        // 내리지 않고 나누면 열차는 그대로다
        await tap(app, find.byType(SwitchListTile).last);
        expect(keyed('split-train-off'), findsNothing);
        await tap(app, find.byType(SwitchListTile).last);
        await tap(app, find.widgetWithText(FilledButton, t.split.apply(n: 2)));
        expect(shown('하루카 표시 해제'), findsOneWidget, reason: '되돌리기 알림에도 적는다');
        expect((await stored(app, it)).namedTrainId, isNull);
      });
    });

    group('환승한 역과 열차의 통과역', () {
      Finder box(String name) => find.byWidgetPredicate((w) => w is CheckboxListTile && w.title is Text && (w.title! as Text).data == name);
      Finder passed(String name, [String text = '통과']) => find.descendant(of: box(name), matching: shown(text, exact: true));
      Future<void> expand(StationApp app) => tap(app, find.byKey(const PageStorageKey<String>('transfers')));

      testWidgets('열차가 지나친 역은 목록에 없고, 열차 지정을 해제하면 바로 보인다. 그 역을 고른 채 원래대로 돌리면 열차 표시 해제를 알린다', skip: noPack != null, (tester) async {
        final it = ride('nt_haruka', 'n_shin_osaka', 'n_kansai_airport');
        await edit(tester, it, size: const Size(390, 6000), (app) async {
          await expand(app);
          expect(box('텐노지'), findsOneWidget);
          expect(box('신이마미야'), findsNothing);
          await tap(app, keyed('ride-train-release'));
          expect(box('신이마미야'), findsOneWidget);
          expect(passed('신이마미야'), findsNothing, reason: '열차를 떼면 지나친 역이 없다');
          await tap(app, box('신이마미야'));
          await tap(app, find.text(t.editRide.reset));
          expect(keyed('ride-train-released'), findsOneWidget);
          expect(passed('신이마미야', '통과 · 하루카 표시 해제'), findsOneWidget);
          await tap(app, box('신이마미야'));
          expect(keyed('ride-train-released'), findsNothing);
          expect(box('신이마미야'), findsNothing, reason: '저장된 적 없는 통과역은 풀면 다시 숨는다');
          await tap(app, saveButton());
          expect((await stored(app, it)).namedTrainId?.value, 'nt_haruka');
        });
      });

      testWidgets('저장된 통과역은 열차가 정해져 있어도 남고, 풀 수 있다', skip: noPack != null, (tester) async {
        final it = ride('nt_haruka', 'n_shin_osaka', 'n_kansai_airport', transfers: const [NodeId('n_shin_imamiya')]);
        await edit(tester, it, size: const Size(390, 6000), (app) async {
          await expand(app);
          expect(tester.widget<CheckboxListTile>(box('신이마미야')).value, isTrue);
          expect(passed('신이마미야'), findsOneWidget);
          await tap(app, box('신이마미야'));
          expect(tester.widget<CheckboxListTile>(box('신이마미야')).value, isFalse);
        });
      });

      testWidgets('정차역을 모르는 열차는 지나친 역도 모르므로 역이 모두 남는다', skip: noPack != null, (tester) async {
        const date = '2023-05-05';
        final trains = NamedTrains.of(rig.network);
        final train = trains.train('nt_unazuki')!;
        final edition = train.editions[trains.editionOn(train, DateSpan.parse(date)).index];
        expect(edition.stopsKnown, isFalse);
        final it = ride(train.id, edition.paths.first.parts.first.from, edition.paths.first.parts.last.to, date: date);
        await edit(tester, it, size: const Size(390, 6000), (app) async {
          await expand(app);
          expect(find.byType(CheckboxListTile), findsWidgets);
          expect(find.descendant(of: find.byType(CheckboxListTile), matching: shown('통과', exact: true)), findsNothing);
        });
      });

      testWidgets('일부 열차만 서는 역은 지나친 역이 아니라 남는다', skip: noPack != null, (tester) async {
        final day = DateSpan.parse('2026-12-20');
        final trains = NamedTrains.of(rig.network);
        final azusa = trains.train('nt_azusa')!;
        final paths = azusa.editions[trains.editionOn(azusa, day).index].paths;
        final path = paths.firstWhere((path) => path.stops.skip(1).take(path.stops.length - 2).any((stop) => stop.use == TrainStopUse.partial));
        final partial = path.stops.skip(1).firstWhere((stop) => stop.use == TrainStopUse.partial).node;
        final it = ride(azusa.id, path.stops.first.node, path.stops.last.node);
        final name = (await tester.runAsync(() => nameOfNode(rig, partial, AppLocale.ko)))!;
        await edit(tester, it, size: const Size(390, 6000), (app) async {
          await expand(app);
          expect(box(name), findsOneWidget, reason: partial);
          expect(passed(name), findsNothing);
        });
      });

      testWidgets('가운데 역을 모두 지나친 열차는 목록을 아예 두지 않는다', skip: noPack != null, (tester) async {
        final it = ride('nt_nozomi', 'n_shin_yokohama', 'n_nagoya');
        await edit(tester, it, size: const Size(390, 6000), (app) async {
          expect(find.byKey(const PageStorageKey<String>('transfers')), findsNothing);
          await tap(app, keyed('ride-train-release'));
          expect(find.byKey(const PageStorageKey<String>('transfers')), findsOneWidget);
        });
      });

      testWidgets('줄은 한 줄이든 두 줄이든 48dp 이상이고, 두 줄도 64dp를 넘지 않는다', skip: noPack != null, (tester) async {
        final it = ride('nt_haruka', 'n_shin_osaka', 'n_kansai_airport', transfers: const [NodeId('n_shin_imamiya')]);
        await edit(tester, it, size: const Size(390, 6000), (app) async {
          await expand(app);
          expect(tester.getSize(box('텐노지')).height, 48);
          expect(tester.getSize(box('신이마미야')).height, inInclusiveRange(48, 64));
        });
      });
    });

    for (final locale in AppLocale.values) {
      testWidgets('판에서 빠진 열차의 기록은 노선 이름으로 보이고 잠기지 않는다. 내부 ID는 없다 (${locale.languageCode})', skip: noPack != null, (tester) async {
        final it = ride('nt_haruka', 'n_kyoto', 'n_kansai_airport', as: 'nt_gone');
        await edit(tester, it, size: const Size(320, 1600), scale: 1.2, locale: locale, (app) async {
          noIds();
          expect(shown(rig.book.lines['l_hanwa_line']!), findsOneWidget);
          expect(keyed('ride-train-release'), findsNothing);
          expect(shown(t.editRide.multiLineLocked), findsNothing);
          await tap(app, card());
          expect(find.byType(LineSearchScreen), findsOneWidget);
          Navigator.of(tester.element(find.byType(LineSearchScreen))).pop();
          await app.settle(10);
          await tester.enterText(find.widgetWithText(TextField, t.editRide.note), 'memo');
          await app.settle(5);
          await tap(app, saveButton());
          // 메모만 고치면 모르는 열차도 지운 적이 없다. 판에 돌아오면 다시 보인다
          expect((await stored(app, it)).namedTrainId?.value, 'nt_gone');
          expect(tester.takeException(), isNull);
        });
        await openAt(tester, rig, '/rides?line=l_hanwa_line', locale: locale, (app) async {
          await app.settle(20);
          noIds();
          expect(find.byType(RideCard), findsOneWidget);
        });
      });
    }
  });
}
