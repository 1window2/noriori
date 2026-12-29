import 'dart:math' show min;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/shown_name.dart' show nameIn;
import 'package:noriori/app/widgets/pills.dart';
import 'package:noriori/app/widgets/tap_semantics.dart';
import 'package:noriori/app/widgets/text_rules.dart' show NamesText;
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
import 'whole_words.dart';

/// 역 상세의 「이 역에 서는 열차」와 노선 상세의 「이 노선을 달리는 열차」 (DESIGN §8.5). 실제 판으로 본다.
void main() {
  late RealPack rig;
  setUpAll(() async {
    await loadAppFont();
    if (noPack == null) rig = await RealPack.open();
  });
  tearDownAll(() async {
    if (noPack == null) await rig.close();
  });

  const tall = Size(390, 5000);
  Finder tiles() => find.byType(TrainRowTile);
  Finder chips() => find.byType(TrainChip);
  List<String> ids(WidgetTester tester) => [for (final chip in tester.widgetList<TrainChip>(chips())) chip.card.id];

  Future<void> tap(StationApp app, Finder target) async {
    await app.tester.ensureVisible(target);
    await app.settle(2);
    await app.tester.tap(target);
    await app.settle(20);
  }

  Future<List<StationTrainGroup>> groupsAt(WidgetTester tester, String node) async {
    final container = rig.container();
    addTearDown(container.dispose);
    return (await tester.runAsync(() => container.read(stationTrainsProvider(stationUnitOf(rig.network, node)!).future)))!;
  }

  for (final locale in AppLocale.values) {
    testWidgets('역 상세: 회사로 묶은 칩이 접히지 않고 모두 보인다. 누르면 그 역에서 타는 열차 화면이다 (${locale.languageCode})', skip: noPack != null, (tester) async {
      await openAt(tester, rig, '/station/n_tokyo', size: tall, locale: locale, (app) async {
        await app.settle(20);
        final semantics = tester.ensureSemantics();
        expect(shown(t.train.atStation, exact: true), findsOneWidget);
        final groups = app.container.read(stationTrainsProvider(stationUnitOf(rig.network, 'n_tokyo')!)).value!;
        final all = [for (final group in groups) ...group.trains];
        expect(all.length, greaterThan(20));
        expect(chips(), findsNWidgets(all.length));
        expect(ids(tester), [for (final train in all) train.card.id]);
        // 열차는 노선보다 한 단계 낮다. 기호를 달지 않는다
        expect(find.descendant(of: chips(), matching: find.byType(LineMark)), findsNothing);
        // 종별과 구간은 화면 읽기에만 있고 버튼이다
        final hayabusa = all.firstWhere((train) => train.card.id == 'nt_hayabusa').card;
        final chip = keyed('station-train-nt_hayabusa');
        expect(find.descendant(of: chip, matching: shown(hayabusa.span)), findsNothing);
        expect(find.descendant(of: chip, matching: find.byType(KindTag)), findsNothing);
        expect(tester.getSemantics(chip), isSemantics(label: '${hayabusa.name}, ${t.train.kinds.shinkansen}, ${hayabusa.span}', isButton: true, hasTapAction: true));
        // 회사 이름은 제목이다
        for (final group in groups) {
          expect(
            find.descendant(
              of: keyed('station-trains'),
              matching: find.byWidgetPredicate((w) => w is Semantics && w.properties.header == true && w.child is NamesText && (w.child! as NamesText).text == group.operator),
            ),
            findsOneWidget,
          );
        }
        await tap(app, keyed('station-train-nt_hayabusa'));
        expect(find.byType(TrainSessionScreen), findsOneWidget);
        final state = app.container.read(trainSessionProvider);
        expect(state.rows[state.from!].node, 'n_tokyo');
        expect(tester.takeException(), isNull);
        semantics.dispose();
      });
    });
  }

  testWidgets('역 상세: 묶음의 차례는 첫 열차의 팩 차례이고, 묶음 안은 신칸센이 먼저, 나머지는 팩의 차례다', skip: noPack != null, (tester) async {
    final order = {for (final (i, train) in rig.network.data.trains.indexed) train.id: i};
    for (final node in const ['n_tokyo', 'n_hakata', 'n_kanazawa', 'n_shin_osaka', 'n_sapporo']) {
      final groups = await groupsAt(tester, node);
      expect(groups, isNotEmpty, reason: node);
      final firsts = [for (final group in groups) [for (final train in group.trains) order[train.card.id]!].reduce(min)];
      expect(firsts, [...firsts]..sort(), reason: node);
      expect({for (final group in groups) group.operator}, hasLength(groups.length), reason: '$node: 회사마다 묶음 하나');
      for (final group in groups) {
        final keys = [for (final train in group.trains) (train.card.kind == 'shinkansen' ? 0 : 10000) + order[train.card.id]!];
        expect(keys, [...keys]..sort(), reason: '$node ${group.operator}');
      }
    }
  });

  testWidgets('역 상세: 남의 선로를 잠깐 지나는 열차는 그 열차를 가장 길게 달리는 회사에 있다', skip: noPack != null, (tester) async {
    final operators = rig.book.operators;
    for (final (node, train, operator) in const [
      ('n_kanazawa', 'nt_noto_kagaribi', 'o_jr_west'),
      ('n_kanazawa', 'nt_ainokaze_liner', 'o_ainokaze_toyama_railway'),
      ('n_izukyu_shimoda', 'nt_odoriko', 'o_jr_east'),
    ]) {
      final group = (await groupsAt(tester, node)).singleWhere((group) => group.trains.any((at) => at.card.id == train));
      expect(group.operator, nameIn(operators, operator), reason: '$node $train');
    }
  });

  testWidgets('역 상세의 칩: 누르는 높이 40, 보이는 높이 32, 사이 8. 가장 긴 이름도 두 줄 안에 다 보인다', skip: noPack != null, (tester) async {
    Finder box(Finder chip) => find.descendant(of: chip, matching: find.byWidgetPredicate((w) => w is Container && w.decoration != null)).first;
    for (final (locale, scale) in [for (final locale in AppLocale.values) for (final scale in const [1.0, 1.2]) (locale, scale)]) {
      for (final node in const ['n_tokyo', 'n_osaka_namba_kintetsu', 'n_yoshino_kintetsu', 'n_shin_osaka']) {
        await openAt(tester, rig, '/station/$node', size: const Size(320, 6000), locale: locale, scale: scale, (app) async {
          await app.settle(20);
          final reason = '$node ${locale.languageCode} $scale';
          expect(chips(), findsWidgets, reason: reason);
          final rects = [for (var i = 0; i < chips().evaluate().length; i++) (tap: tester.getRect(chips().at(i)), box: tester.getRect(box(chips().at(i))))];
          for (final (i, rect) in rects.indexed) {
            expect(rect.tap.height, greaterThan(39.99), reason: reason);
            expect(rect.box.height, greaterThan(31.99), reason: reason);
            expect(rect.box.width, greaterThan(43.99), reason: reason);
            expect(rect.tap.left, greaterThanOrEqualTo(20), reason: reason);
            expect(rect.tap.right, lessThanOrEqualTo(300.01), reason: reason);
            if (i > 0 && (rect.tap.center.dy - rects[i - 1].tap.center.dy).abs() < 1) {
              expect(rect.box.left - rects[i - 1].box.right, moreOrLessEquals(8, epsilon: 0.01), reason: reason);
            }
          }
          for (final paragraph in tester.renderObjectList<RenderParagraph>(find.descendant(of: chips(), matching: find.byType(RichText)))) {
            expect(paragraph.didExceedMaxLines, isFalse, reason: '$reason ${paragraph.text.toPlainText()}');
          }
          expect(tester.takeException(), isNull, reason: reason);
        });
      }
    }
  });

  testWidgets('역 상세: 걸어서 갈아타는 이웃 역의 열차는 없고, 서지 않는 열차도 없다', skip: noPack != null, (tester) async {
    final trains = NamedTrains.of(rig.network);
    for (final (at, has, not) in const [
      ('n_osaka_umeda_hankyu', null, 'nt_haruka'),
      ('n_osaka', 'nt_haruka', 'nt_meihan'),
      ('n_hineno', 'nt_haruka', 'nt_nozomi'),
    ]) {
      await openAt(tester, rig, '/station/$at', size: tall, (app) async {
        await app.settle(20);
        final found = ids(tester).toSet();
        if (has != null) expect(found, contains(has), reason: at);
        expect(found, isNot(contains(not)), reason: at);
        for (final id in found) {
          expect(trains.stopsOf(id), isNotNull, reason: '$at $id: 정차역을 모르는 열차');
        }
      });
    }
  });

  testWidgets('역 상세: 떨어진 옛 자리의 폐역에는 옮겨 간 역의 열차가 없다', skip: noPack != null, (tester) async {
    final network = rig.network;
    for (final (old, now) in const [('n_shiojiri_old', 'n_shiojiri'), ('n_hakata_old', 'n_hakata'), ('n_minami_wakkanai_old', 'n_minami_wakkanai')]) {
      expect(network.groupOf(old), network.groupOf(now), reason: '$old: 새 역과 한 묶음이다');
      expect(await groupsAt(tester, now), isNotEmpty, reason: now);
      expect(await groupsAt(tester, old), isEmpty, reason: old);
    }
    for (final node in network.data.nodeSites.keys) {
      if (stationUnitOf(network, node) == null) continue;
      expect(await groupsAt(tester, node), isEmpty, reason: node);
    }
    await openAt(tester, rig, '/station/n_shiojiri_old', size: tall, (app) async {
      await app.settle(20);
      expect(chips(), findsNothing);
      expect(shown(t.train.atStation, exact: true), findsNothing);
    });
    await openAt(tester, rig, '/station/n_shiojiri', size: tall, (app) async {
      await app.settle(20);
      expect(ids(tester), contains('nt_shinano'));
    });
  });

  testWidgets('역 상세: 주말 열차는 평일에 「주말·휴일」을 달고, 토요일에는 달지 않는다. 평일만 다니는 열차는 토요일에 없다', skip: noPack != null, (tester) async {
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
      Future<List<ListedTrain>> at(String node) async => [for (final group in await groupsAt(tester, node)) ...group.trains];

      final off = (await at(weekend.node)).singleWhere((train) => train.card.id == weekend.train);
      expect(off.days, saturday ? isNull : TrainDays.holiday, reason: '$date ${weekend.train}');
      expect((await at(weekday.node)).any((train) => train.card.id == weekday.train), !saturday, reason: '$date ${weekday.train}');
      await openAt(tester, rig, '/station/${weekend.node}', size: tall, (app) async {
        await app.settle(20);
        final chip = keyed('station-train-${weekend.train}');
        expect(find.descendant(of: chip, matching: find.widgetWithText(KindTag, '주말·휴일')), saturday ? findsNothing : findsOneWidget);
        expect(tester.widget<TapSemantics>(find.descendant(of: chip, matching: find.byType(TapSemantics))).label.contains('주말·휴일 운행'), !saturday);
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
