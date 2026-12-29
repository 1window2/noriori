import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/features/record/controller/train_session_controller.dart';

import 'real_pack_rig.dart';

/// 같은 역에 두 번 서는 열차(1982년의 오오조라)는 날짜를 바꾸거나 고칠 때도 고른 줄이 그대로다.
void main() {
  late RealPack rig;
  late ProviderContainer container;
  setUpAll(() async {
    if (noPack != null) return;
    rig = await RealPack.open();
    container = rig.container();
  });
  tearDownAll(() async {
    if (noPack != null) return;
    container.dispose();
    await rig.close();
  });

  TrainSessionController session() => container.read(trainSessionProvider.notifier);
  TrainSessionState state() => container.read(trainSessionProvider);
  List<int> rowsAt(String node) => [for (final (i, row) in state().rows.indexed) if (row.node == node) i];

  test('날짜를 바꿔도 아래 줄의 千歳空港는 아래 줄이다', () async {
    await session().open('nt_ozora');
    expect(session().setDate('1982-06-01'), isFalse);
    final airport = rowsAt('n_minami_chitose');
    expect(airport, hasLength(2));
    for (final row in airport) {
      session().clear();
      session().tap(row);
      expect(state().from, row);
      expect(session().setDate('1982-06-15'), isFalse);
      expect((state().from, state().to), (row, null));
      expect(session().setDate('1982-06-01'), isFalse);
      expect(state().from, row);
    }
  }, skip: noPack);

  test('저장한 기록을 다시 열면 달린 줄의 짝이 골라진다', () async {
    await session().open('nt_ozora');
    expect(session().setDate('1982-06-01'), isFalse);
    final airport = rowsAt('n_minami_chitose');
    final sapporo = rowsAt('n_sapporo').single;
    for (final (from, to) in [(airport.first, sapporo), (sapporo, airport.last), (airport.last, state().rows.length - 1), (0, sapporo)]) {
      session().clear();
      session().tap(from);
      session().tap(to);
      final legs = state().legs!;
      expect((state().from, state().to), (from, to));
      expect(await session().openForEdit('nt_ozora', TrainEditSeed(legs: legs, dateInput: '1982-06-01')), isTrue);
      expect((state().from, state().to), (from, to), reason: '$from→$to');
      expect([for (final leg in state().legs!) (leg.routeId, leg.fromNode, leg.toNode)], [for (final leg in legs) (leg.routeId, leg.fromNode, leg.toNode)]);
    }
  }, skip: noPack);
}
