import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

// 폐선 컬렉션의 폐지 해는 선택기와 같은 꼴로 적는다 (9회차 앱 2차 점검 B16).
// 끝이 범위인 구간을 상한의 해로 적으면 선택기의 「196?」·「?」와 다른 해가 나왔다.
void main() {
  final master = File('../../build/master.sqlite');
  final skip = needsPack([master], '판이 없다');

  test('모든 노선을 다 탔을 때의 폐선 구간: 해가 정해진 것은 그 해, 범위인 것은 연대나 「?」다', () async {
    final db = UserDb(openDirect(File(':memory:')));
    await db.customStatement("ATTACH 'file:${master.absolute.path}?mode=ro&immutable=1' AS master");
    final network = Network(await NetworkReader(db).read());
    await db.close();
    const today = '2026-12-01';
    final hits = <int, String?>{for (final unit in network.data.units) unit.n: null};
    final lastYears = {for (final unit in network.data.units) unit.n: 1900};
    final rides = closedRides(
      network,
      lines: {for (final route in network.routes.values) route.lineId},
      hits: hits,
      today: today,
      lastYears: lastYears,
    );
    expect(rides.length, greaterThan(500));
    // 범위 끝의 답: 구간의 칸 가운데 가장 늦게 끝난 수명 행
    final exact = RegExp(r'^\d{4}$');
    var ranged = 0;
    for (final ride in rides) {
      final label = ride.closeLabel;
      expect(label, isNotNull, reason: '${ride.lineId} ${ride.from}–${ride.to}');
      expect(ride.closeYear, isNotNull);
      if (exact.hasMatch(label!)) {
        expect('${ride.closeYear}', label);
        expect(ride.yearsBefore, ride.closeYear! - 1900);
      } else {
        ranged++;
        expect(label, anyOf('?', matches(RegExp(r'^\d{3}\?$'))));
        expect(ride.yearsBefore, isNull, reason: '해가 하나로 정해지지 않으면 「폐지 N년 전」을 말하지 않는다');
      }
    }
    expect(ranged, greaterThan(0), reason: '끝이 범위인 구간이 판에 있다');
    // 차례는 폐지가 늦은 것부터다
    final years = [for (final ride in rides) ride.closeYear!];
    expect(years, [...years]..sort((a, b) => b.compareTo(a)));
  }, skip: skip);
}
