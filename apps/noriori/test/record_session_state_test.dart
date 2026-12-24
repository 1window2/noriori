import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/record/controller/line_search_controller.dart';
import 'package:noriori/features/record/controller/record_session_controller.dart';
import 'package:noriori/features/record/ui/record_session_screen.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';

import 'real_pack_rig.dart';

/// 역 선택기의 입력 상태: 늦게 끝난 읽기, 고치는 기록, 계통을 넘은 승차권.
void main() {
  late RealPack rig;

  setUpAll(() async {
    if (noPack == null) rig = await RealPack.open();
  });
  tearDownAll(() async {
    if (noPack == null) await rig.close();
  });

  const edited = RideId('ride-a');
  EditRouteSeed seedOf(RideId id) => EditRouteSeed(
        lineId: 'l_nambu_line',
        routeId: rig.network.mainRouteOf('l_nambu_line'),
        fromNode: 'n_kawasaki',
        toNode: 'n_noborito',
        dateInput: '2026-12-01',
        editingRideId: id,
      );

  test('계통을 넘어 저장한 승차권의 도착역은 마지막 구간의 도착역이다', skip: noPack, () async {
    final container = rig.container();
    addTearDown(container.dispose);
    final session = container.read(recordSessionProvider.notifier);
    final network = rig.network;
    RecordSessionState state() => container.read(recordSessionProvider);
    for (final branch in network.routes.values.where((route) => route.role != 'main')) {
      final main = network.mainRouteOf(branch.lineId);
      final onMain = {for (final stop in network.stops(main)) stop.node};
      await session.open(lineId: branch.lineId, routeId: branch.id, dateUnknown: true);
      final start = state().rows.where((row) => row.selectable && !onMain.contains(row.node)).firstOrNull;
      if (start == null) continue;
      session.tap(start);
      await session.selectRoute(main);
      final end = state().rows.where((row) => row.selectable).lastOrNull;
      if (end == null) continue;
      session.tap(end);
      if ((state().preview?.legs.length ?? 0) < 2 || !state().preview!.saved) continue;
      final arrival = state().nameOf(state().to!.node);
      final done = await session.save() as SaveDone;
      expect((done.change.after.single as Ride).legs.length, greaterThan(1));
      expect(done.ticket.toName, arrival);
      return;
    }
    fail('계통을 넘는 구간을 찾지 못했다');
  });

  test('고치는 기록을 읽는 사이 다른 노선을 열면 늦게 끝난 쪽이 역을 고르지 않는다', skip: noPack, () async {
    final hits = StreamController<Map<int, String?>>();
    addTearDown(hits.close);
    final container = ProviderContainer(overrides: [
      ...rig.overrides,
      unitHitsExcludingProvider(edited).overrideWith((ref) => hits.stream),
    ]);
    addTearDown(container.dispose);
    final session = container.read(recordSessionProvider.notifier);
    final late = session.openForEdit(seedOf(edited));
    expect(session.busy, isTrue, reason: '줄을 읽기 전이라 누름을 받지 않는다');
    await session.open(lineId: 'l_nambu_line');
    hits.add(const {});
    await late;
    final state = container.read(recordSessionProvider);
    expect((state.from, state.to, state.editPristine), (null, null, false));
    expect(session.busy, isFalse);
  });

  test('다른 기록을 고치거나 새 기록을 열면 앞 기록의 듣기를 놓는다', skip: noPack, () async {
    final alive = <String>{};
    final container = ProviderContainer(overrides: [
      ...rig.overrides,
      unitHitsExcludingProvider.overrideWith((ref, ride) {
        alive.add(ride.value);
        ref.onDispose(() => alive.remove(ride.value));
        return Stream.value(const {});
      }),
    ]);
    addTearDown(container.dispose);
    final session = container.read(recordSessionProvider.notifier);
    await session.openForEdit(seedOf(edited));
    await container.pump();
    expect(alive, {'ride-a'});
    await session.openForEdit(seedOf(const RideId('ride-b')));
    await container.pump();
    expect(alive, {'ride-b'});
    await session.open(lineId: 'l_nambu_line');
    await container.pump();
    expect(alive, isEmpty);
  });

  testWidgets('노선을 새로 골라 고쳐도 고치는 기록을 뺀 값으로 센다', skip: noPack != null, (tester) async {
    LocaleSettings.setLocaleSync(AppLocale.ko);
    final container = rig.container();
    addTearDown(container.dispose);
    await tester.pumpWidget(TranslationProvider(
      child: UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: appTheme(Brightness.light),
          home: RecordSessionScreen(
            edit: seedOf(edited),
            editLine: const SearchRow(title: '난부선', subtitle: '', lineId: 'l_nambu_line'),
          ),
        ),
      ),
    ));
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 16));
    }
    final state = container.read(recordSessionProvider);
    expect(state.rows, isNotEmpty);
    expect(state.editingRideId, edited);
  });
}
