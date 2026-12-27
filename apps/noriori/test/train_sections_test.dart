import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/widgets/pills.dart';
import 'package:noriori/features/record/controller/train_catalog.dart';
import 'package:noriori/features/record/controller/train_session_controller.dart';
import 'package:noriori/features/record/ui/line_mark.dart';
import 'package:noriori/features/record/ui/train_list.dart';
import 'package:noriori/features/record/ui/train_session_screen.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';

import 'real_pack_rig.dart';
import 'station_rig.dart';
import 'train_rig.dart';

/// 역 상세의 「이 역에 서는 열차」와 노선 상세의 「이 노선을 달리는 열차」 (DESIGN §8.5). 실제 판으로 본다.
void main() {
  late RealPack rig;
  setUpAll(() async {
    if (noPack == null) rig = await RealPack.open();
  });
  tearDownAll(() async {
    if (noPack == null) await rig.close();
  });

  const tall = Size(390, 5000);
  Finder tiles() => find.byType(TrainRowTile);
  List<String> ids(WidgetTester tester) => [for (final tile in tester.widgetList<TrainRowTile>(tiles())) tile.card.id];

  Future<void> tap(StationApp app, Finder target) async {
    await app.tester.ensureVisible(target);
    await app.settle(2);
    await app.tester.tap(target);
    await app.settle(20);
  }

  for (final locale in AppLocale.values) {
    testWidgets('역 상세: 다섯까지만 보이고 「전체」 시트에서 종별로 거른다. 누르면 그 역에서 타는 열차 화면이다 (${locale.languageCode})', skip: noPack != null, (tester) async {
      await openAt(tester, rig, '/station/n_tokyo', size: tall, locale: locale, (app) async {
        await app.settle(20);
        expect(shown(t.train.atStation, exact: true), findsOneWidget);
        expect(tiles(), findsNWidgets(StationTrainList.most));
        // 열차는 노선보다 한 단계 낮다. 기호를 달지 않는다
        expect(find.descendant(of: tiles(), matching: find.byType(LineMark)), findsNothing);
        await tap(app, keyed('station-trains-all'));
        final sheet = find.byType(BottomSheet);
        expect(find.descendant(of: sheet, matching: find.byType(FilterPillRow)), findsOneWidget);
        final night = find.descendant(of: sheet, matching: find.byWidgetPredicate((w) => w is FilterPill && w.label == t.train.kinds.night));
        await tap(app, night);
        final kinds = {for (final tile in tester.widgetList<TrainRowTile>(find.descendant(of: sheet, matching: tiles()))) tile.card.kind};
        expect(kinds, {'night'});
        await tap(app, find.descendant(of: sheet, matching: tiles()).first);
        expect(find.byType(TrainSessionScreen), findsOneWidget);
        final state = app.container.read(trainSessionProvider);
        expect(state.rows[state.from!].node, 'n_tokyo');
        expect(tester.takeException(), isNull);
      });
    });
  }

  testWidgets('역 상세: 걸어서 갈아타는 이웃 역의 열차는 없고, 서지 않는 열차도 없다', skip: noPack != null, (tester) async {
    final trains = NamedTrains.of(rig.network);
    for (final (at, has, not) in const [
      ('n_osaka_umeda_hankyu', null, 'nt_haruka'),
      ('n_osaka', 'nt_haruka', 'nt_meihan'),
      ('n_hineno', 'nt_haruka', 'nt_nozomi'),
    ]) {
      await openAt(tester, rig, '/station/$at', size: tall, (app) async {
        await app.settle(20);
        if (keyed('station-trains-all').evaluate().isNotEmpty) await tap(app, keyed('station-trains-all'));
        final found = ids(tester).toSet();
        if (has != null) expect(found, contains(has), reason: at);
        expect(found, isNot(contains(not)), reason: at);
        for (final id in found) {
          expect(trains.stopsOf(id), isNotNull, reason: '$at $id: 정차역을 모르는 열차');
        }
      });
    }
  });

  testWidgets('역 상세: 주말 열차는 평일에 「주말·휴일 운행」을 달고, 토요일에는 달지 않는다. 평일만 다니는 열차는 토요일에 없다', skip: noPack != null, (tester) async {
    final network = rig.network;
    final trains = NamedTrains.of(network);
    final monday = DateSpan.parse('2026-12-21');
    // 여느 때는 서로 다른 요일에만 오는 열차와 그 열차가 서는 역
    ({String train, String node}) pick(TrainDays days) {
      for (final train in network.data.trains) {
        final note = trains.editionOn(train, monday).note;
        if (note.notRunning || !train.editions.last.stopsKnown) continue;
        if (!train.editions.last.paths.every((path) => TrainDays.of(path.condition, cadence: train.cadence) == days)) continue;
        for (final stop in train.editions.last.paths.first.stops) {
          if (trains.trainsAtStation(stop.node, date: DateSpan.parse(days == TrainDays.weekday ? '2026-12-21' : '2026-12-19')).any((at) => at.train.id == train.id && at.fits == Sure.yes)) {
            return (train: train.id, node: stop.node);
          }
        }
      }
      throw StateError('$days 열차가 없다');
    }

    addTearDown(() => rig.today = '2026-12-21');
    final weekend = pick(TrainDays.holiday), weekday = pick(TrainDays.weekday);
    for (final (date, saturday) in const [('2026-12-21', false), ('2026-12-19', true)]) {
      rig.today = date;
      Future<List<ListedTrain>> at(String node) async {
        final container = rig.container();
        addTearDown(container.dispose);
        return (await tester.runAsync(() => container.read(stationTrainsProvider(stationUnitOf(network, node)!).future)))!;
      }

      final off = (await at(weekend.node)).singleWhere((train) => train.card.id == weekend.train);
      expect(off.days, saturday ? isNull : TrainDays.holiday, reason: '$date ${weekend.train}');
      expect((await at(weekday.node)).any((train) => train.card.id == weekday.train), !saturday, reason: '$date ${weekday.train}');
      await openAt(tester, rig, '/station/${weekend.node}', size: tall, (app) async {
        await app.settle(20);
        if (keyed('station-trains-all').evaluate().isNotEmpty) await tap(app, keyed('station-trains-all'));
        final tile = find.byWidgetPredicate((w) => w is TrainRowTile && w.card.id == weekend.train);
        expect(find.descendant(of: tile.last, matching: shown('주말·휴일 운행')), saturday ? findsNothing : findsOneWidget);
      });
    }
  });

  testWidgets('노선 상세: 달리는 열차의 수와 시트. 열차가 없는 노선에는 줄이 없다', skip: noPack != null, (tester) async {
    await openAt(tester, rig, '/line/l_hanwa_line', size: tall, (app) async {
      await app.settle(20);
      final count = app.container.read(lineTrainIdsProvider('l_hanwa_line')).length;
      expect(count, greaterThan(1));
      expect(shown('이 노선을 달리는 열차 · $count'), findsOneWidget);
      await tap(app, keyed('line-trains'));
      expect(tiles(), findsNWidgets(count));
      await tap(app, find.ancestor(of: shown('하루카', exact: false), matching: tiles()).first);
      expect(find.byType(TrainSessionScreen), findsOneWidget);
      expect(app.container.read(trainSessionProvider).train!.id, 'nt_haruka');
    });
    await openAt(tester, rig, '/line/l_midosuji_line', size: tall, (app) async {
      await app.settle(20);
      expect(keyed('line-trains'), findsNothing);
    });
  });
}
