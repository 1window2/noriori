import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

// 도도부현별 분모의 합은 전국 분모와 같다 (9회차 앱 2차 점검 B12).
// 현 몫은 지금 km를 나눈 값이라, 길이가 그와 다른 단위(승계 끔의 옛 시기 길이, 특정 연도의 길이)에서 합이 어긋났다.
void main() {
  final master = File('../../build/master.sqlite');
  final skip = needsPack([master], '판이 없다');

  test('기준 4가지 × 승계 켬·끔에서 현별 분모의 합이 단위 길이의 합과 같다', () async {
    final db = UserDb(openDirect(File(':memory:')));
    await db.customStatement("ATTACH 'file:${master.absolute.path}?mode=ro&immutable=1' AS master");
    final network = Network(await NetworkReader(db).read());
    await db.close();
    const today = '2026-12-01';
    final withPref = {for (final row in network.data.edgePrefs) row.edgeId};
    for (final carryover in const [true, false]) {
      for (final ScoreBasis basis in const [BasisCurrent(), BasisAllTime(), BasisYear(1990), BasisYear(1975)]) {
        final lengthOf = basisMeters(network, basis);
        var units = 0;
        var hitUnits = 0;
        final hits = <int, String?>{};
        for (final unit in network.data.units) {
          if (unit.carryover != carryover || !unitCounts(unit, basis, today: today)) continue;
          // 현 몫이 없는 칸은 어느 현에도 들지 않는다. 지금 판에는 없다
          expect(withPref, contains(unit.edgeId));
          final length = lengthOf?.call(unit) ?? unit.meters;
          units += length;
          // 셋에 하나를 탄 것으로 친다. 분자도 같은 몫으로 나뉜다
          if (unit.n % 3 == 0) {
            hits[unit.n] = null;
            if (hitCounts(null, basis)) hitUnits += length;
          }
        }
        expect(units, greaterThan(20000000));
        final prefs = prefScores(network, hits: hits, basis: basis, today: today, carryover: carryover);
        expect(prefs.values.fold(0, (sum, score) => sum + score.denMeters), units, reason: '승계 $carryover, $basis 분모');
        expect(prefs.values.fold(0, (sum, score) => sum + score.numMeters), hitUnits, reason: '승계 $carryover, $basis 분자');
        expect(prefs.values.every((score) => score.denMeters >= 0 && score.numMeters <= score.denMeters), isTrue);
      }
    }
  }, skip: skip);

  // 단위는 마지막 노선·회사 한 곳에만 든다. 이관 앞뒤 노선에 두 번 들면 회사별 합이 전국보다 커진다
  test('현재·역대 기준에서 회사별·노선별 분자와 분모의 합은 전국과 같다', () async {
    final db = UserDb(openDirect(File(':memory:')));
    await db.customStatement("ATTACH 'file:${master.absolute.path}?mode=ro&immutable=1' AS master");
    final network = Network(await NetworkReader(db).read());
    await db.close();
    for (final carryover in const [true, false]) {
      final hits = {for (final unit in network.data.units) if (unit.carryover == carryover && unit.n % 3 == 0) unit.n: '1970-05-05'};
      for (final ScoreBasis basis in const [BasisCurrent(), BasisAllTime(), BasisYear(1990), BasisYear(1975)]) {
        final table = scoreTable(network, hits: hits, basis: basis, carryover: carryover, today: '2026-12-01');
        (int, int, int, int) sum(Iterable<Score> scores) => scores.fold(
            (0, 0, 0, 0), (a, s) => (a.$1 + s.numMeters, a.$2 + s.denMeters, a.$3 + s.numUnits, a.$4 + s.denUnits));
        final total = sum([table.total]);
        expect(total.$1, greaterThan(0));
        // 연도 기준은 그해 도중에 넘어간 구간을 앞뒤 회사 모두의 그해 노선으로 보므로 합이 전국보다 작지만 않으면 된다
        if (basis is BasisYear) {
          expect(sum(table.byOperator.values).$2, greaterThanOrEqualTo(total.$2), reason: '승계 $carryover, $basis');
          continue;
        }
        expect(sum(table.byOperator.values), total, reason: '승계 $carryover, $basis 회사');
        expect(sum(table.byLine.values), total, reason: '승계 $carryover, $basis 노선');
      }
    }
  }, skip: skip);
}
