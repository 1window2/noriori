import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 열차로 기록 화면의 역 목록과 한 번에 기록의 열차 찾기를 앱에 실린 판으로 본다 (DESIGN §2.13·§6.1).
void main() {
  final master = File('../../apps/noriori/assets/pack/master.sqlite');
  final names = File('../../apps/noriori/assets/pack/names.sqlite');
  final skip = needsPack([master, names], '앱에 실을 판이 없다');

  late UserDb db;
  late Network network;
  late NamedTrains trains;

  setUpAll(() async {
    if (skip != null) return;
    db = UserDb(openDirect(File(':memory:')));
    await db.customStatement("ATTACH 'file:${master.absolute.path}?mode=ro&immutable=1' AS master");
    await db.customStatement("ATTACH 'file:${names.absolute.path}?mode=ro&immutable=1' AS names");
    network = Network(await NetworkReader(db).read());
    trains = NamedTrains.of(network);
  });
  tearDownAll(() async {
    if (skip == null) await db.close();
  });

  DateSpan day() => DateSpan.parse(network.data.asOf!);
  NetTrainEdition edition(String id) => trains.train(id)!.editions.last;
  List<TrainBranch> branches(String id) => trainBranches(trains, edition(id), date: day());

  test('모든 열차의 갈래: 경로가 빠짐없이 한 갈래에만 들고, 역은 한 번씩이며 이웃한 줄의 차례가 경로와 같다', () {
    for (final train in network.data.trains) {
      for (final edition in train.editions) {
        final last = edition.period.ended ? DateSpan.parse(dayBefore(edition.period.toLo)) : day();
        final all = trainBranches(trains, edition, date: last);
        final seen = [for (final branch in all) ...branch.indexes];
        expect(seen.toSet().length, seen.length, reason: train.id);
        final laid = {
          for (final path in edition.paths)
            if ((trains.trackOf(edition, path, date: last)?.halts.length ?? 0) > 1) path.index,
        };
        expect(seen.toSet(), laid, reason: train.id);
        for (final branch in all) {
          for (final path in branch.paths) {
            final halts = trains.trackOf(edition, path, date: last)!.halts;
            final rows = [for (final halt in halts) branch.rowOf(halt.node)];
            expect(rows, isNot(contains(null)), reason: '${train.id} ${path.index}');
          }
        }
      }
    }
  }, skip: skip);

  test('끝이 갈라지는 열차는 갈래가 여럿이고, 선로만 갈리는 열차는 하나다', () {
    expect(branches('nt_odoriko').length, greaterThan(1));
    expect(branches('nt_haruka'), hasLength(1));
    expect(branches('nt_shirasagi'), hasLength(1));
  }, skip: skip);

  test('경로의 구간을 통째로 달리는 열차만 고르고, 두 구간에 걸친 열차는 한 묶음이다', () {
    final legs = [
      ...trains.resolve('nt_nozomi', 'n_tokyo', 'n_shin_osaka', date: day()).initial!.legs,
      ...trains.resolve('nt_haruka', 'n_shin_osaka', 'n_kansai_airport', date: day()).initial!.legs,
    ];
    final journey = storedJourney(network, legs, date: network.data.asOf);
    final runs = trainRuns(trains, journey);
    expect(runs, contains((trainId: 'nt_nozomi', from: 0, to: 0)));
    expect(runs, contains((trainId: 'nt_haruka', from: 1, to: legs.length - 1)));
    // 정차역을 모르는 열차는 없다
    for (final run in runs) {
      expect(trains.stopGroups(run.trainId, date: day()), isNotNull, reason: run.trainId);
    }
  }, skip: skip);

  test('노조미가 서는 역만 센다', () {
    final leg = trains.resolve('nt_nozomi', 'n_tokyo', 'n_shin_osaka', date: day()).initial!.legs;
    final journey = storedJourney(network, leg, date: network.data.asOf);
    final mark = legMarks(network, journey, const []).single;
    final all = legStops(network, journey, 0, mark);
    final fast = legStops(network, journey, 0, mark, halts: trains.stopGroups('nt_nozomi', date: day()));
    expect(fast.intermediates, ['n_shinagawa', 'n_shin_yokohama', 'n_nagoya', 'n_kyoto']);
    expect(fast.stopCount, 5);
    expect(all.stopCount, greaterThan(fast.stopCount));
  }, skip: skip);

  test('名阪特急은 中川短絡線에서 두 노선을 0.6 km씩 남기고, 역에 서는 열차는 남기지 않는다', () {
    final meihan = trains.resolve('nt_meihan', 'n_osaka_namba_kintetsu', 'n_kintetsu_nagoya', date: day()).initial!;
    final missed = missedAtShortcuts(network, meihan.legs, day());
    expect([for (final item in missed) (item.lineId, item.meters)], [('l_osaka_line', 600), ('l_nagoya_line', 600)]);
    final haruka = trains.resolve('nt_haruka', 'n_kyoto', 'n_kansai_airport', date: day()).initial!;
    expect(missedAtShortcuts(network, haruka.legs, day()), isEmpty);
  }, skip: skip);

  test('운영사는 달리는 칸의 회사만이다', () {
    expect(trains.operatorsOf(edition('nt_haruka'), date: day()), ['o_jr_west']);
  }, skip: skip);
}
