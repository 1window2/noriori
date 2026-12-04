import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

// 조용히 끝나던 한도에 실제 판의 어느 노선도 닿지 않는다 (9회차 앱 2차 점검 B11).
// 닿으면 계통이 본선에 이어지지 않거나 길 일부만 보고 판정하는데, 오류가 나지 않아 알 길이 없었다.
void main() {
  final master = File('../../build/master.sqlite');
  final names = File('../../build/names.sqlite');
  final skip = needsPack([master, names], '판이 없다');
  const today = '2026-12-01';

  late UserDb db;
  late Network network;

  setUpAll(() async {
    if (skip != null) return;
    db = UserDb(openDirect(File(':memory:')));
    await db.customStatement("ATTACH 'file:${master.absolute.path}?mode=ro&immutable=1' AS master");
    await db.customStatement("ATTACH 'file:${names.absolute.path}?mode=ro&immutable=1' AS names");
    network = Network(await NetworkReader(db).read());
  });

  tearDownAll(() async {
    if (skip == null) await db.close();
  });

  test('모든 노선의 화면(오늘·날짜 모름·옛 날짜 2개, 승계 켬·끔)이 이어 그리기 한도에 닿지 않는다', () async {
    final hit = <String>[];
    LimitWatch.onHit = hit.add;
    addTearDown(() => LimitWatch.onHit = null);
    final screens = SessionScreenBuilder(network, PackReader(db), DisplayRules(network, today: today));
    final lines = {for (final route in network.routes.values) route.lineId};
    expect(lines.length, greaterThan(1000));
    for (final line in lines) {
      for (final raw in const [today, null, '1975-06-15', '2000-01-01']) {
        for (final carryover in const [true, false]) {
          await screens.build(line, date: raw == null ? null : DateSpan.parse(raw), options: DisplayOptions(carryover: carryover));
        }
      }
    }
    expect(hit, isEmpty);
  }, skip: skip, timeout: const Timeout(Duration(minutes: 10)));

  test('모든 계통의 처음부터 끝까지 탄 기록(오늘·날짜 모름·옛 날짜)이 단순 경로 한도에 닿지 않는다', () {
    final hit = <String>[];
    LimitWatch.onHit = hit.add;
    addTearDown(() => LimitWatch.onHit = null);
    final interpreter = RideInterpreter(network);
    var rides = 0;
    for (final route in network.routes.values) {
      final stops = network.stops(route.id).where((stop) => network.isShown(stop.node)).toList();
      if (stops.length < 2) continue;
      for (final date in const [today, null, '1975-06-15']) {
        // 끝에서 끝까지와, 가운데에서 끝까지
        for (final from in {stops.first, stops[stops.length ~/ 2]}) {
          if (from.node == stops.last.node) continue;
          interpretRideIsolated(
            interpreter,
            Ride(
              rideId: RideId('r${rides++}'),
              legs: [
                RideLeg(
                  seq: 0,
                  lineId: LineId(route.lineId),
                  routeId: RouteId(route.id),
                  fromNode: NodeId(from.node),
                  toNode: NodeId(stops.last.node),
                  lineLabel: '',
                  fromLabel: '',
                  toLabel: '',
                ),
              ],
              datasetVersion: 'e',
              createdAt: 1,
              updatedAt: 1,
              deviceId: 'd',
              dateInput: date,
            ),
          );
        }
      }
    }
    expect(rides, greaterThan(3000));
    expect(hit, isEmpty);
  }, skip: skip);
}
