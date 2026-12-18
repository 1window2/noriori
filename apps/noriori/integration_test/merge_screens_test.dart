import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/features/data/controller/backup_controller.dart';
import 'package:noriori/features/data/ui/merge_preview_dialog.dart';
import 'package:noriori/features/map/ui/map_home_screen.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori/main.dart' as app;
import 'package:noriori_core/noriori_core.dart';

/// 병합 전 확인 창, 병합 전 기록 목록, 되돌리기 전 확인 창을 실제 팩과 실제 기록으로 찍는다
/// (docs/research/audit9-2-app-retention-design.md §6). `tools/dev/tour.sh`가 `TOUR_SHOT:` 줄마다 갈무리한다.
///
/// 기기의 기록에 시험 기록 3건을 넣었다가 되돌린다(삭제 표시가 남는다). 시험용 기기에서만 돌린다.
/// `--dart-define=SHOT_LANG=ko|en|ja`로 앱 언어를 고른다.
const _lang = String.fromEnvironment('SHOT_LANG');

Future<void> _wait(WidgetTester tester, bool Function() done, {Duration limit = const Duration(seconds: 90)}) async {
  final end = DateTime.now().add(limit);
  while (!done()) {
    if (DateTime.now().isAfter(end)) fail('$limit 안에 화면이 나오지 않았다');
    await tester.pump(const Duration(milliseconds: 200));
  }
}

var _errors = 0;

Future<void> _shot(WidgetTester tester, String name) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
  // ignore: avoid_print
  print('TOUR_SHOT:$name');
  final end = DateTime.now().add(const Duration(milliseconds: 1600));
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 200));
  }
  final ex = tester.takeException();
  if (ex != null) {
    _errors++;
    // ignore: avoid_print
    print('SWEEP_EXCEPTION:$name|${(ex is FlutterError ? ex.toStringDeep() : '$ex').replaceAll('\n', ' ⏎ ')}');
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('병합 전 확인·병합 전 기록·되돌리기 화면', (tester) async {
    await app.main();
    await _wait(tester, () => find.byType(MapHomeScreen).evaluate().isNotEmpty);
    for (var i = 0; i < 25 && find.byType(Dialog).evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    if (find.byType(Dialog).evaluate().isNotEmpty) {
      await tester.tap(find.descendant(of: find.byType(Dialog), matching: find.byType(FilledButton)).last);
      await tester.pump(const Duration(milliseconds: 500));
    }
    final context = tester.element(find.byType(MapHomeScreen));
    final container = ProviderScope.containerOf(context);
    final router = GoRouter.of(context);
    if (_lang.isNotEmpty) {
      await container.read(languageProvider.notifier).set(AppLocale.values.firstWhere((l) => l.languageCode == _lang));
      await tester.pump(const Duration(seconds: 2));
    }
    final network = container.read(networkProvider);
    final session = container.read(sessionProvider);
    final backup = container.read(backupControllerProvider.notifier);
    final now = DateTime.now().millisecondsSinceEpoch;

    // 기록할 수 있는 본선 2개. 이름이 긴 노선과 짧은 노선을 하나씩 본다
    final picked = <({String line, String route, List<String> nodes})>[];
    for (final lineId in const ['l_azumada_main_line', 'l_uchiko_line', 'l_yamanote_line', 'l_tokaido_main_line']) {
      if (picked.length == 2) break;
      final mains = network.routesOfLine(lineId).where((r) => network.routes[r]!.role == 'main');
      if (mains.isEmpty) continue;
      final shown = [for (final stop in network.stops(mains.first)) if (network.isShown(stop.node)) stop.node];
      if (shown.length < 4) continue;
      final probe = Ride(
        rideId: const RideId('probe'),
        legs: [
          RideLeg(seq: 0, lineId: LineId(lineId), routeId: RouteId(mains.first), fromNode: NodeId(shown.first), toNode: NodeId(shown.last), lineLabel: '', fromLabel: '', toLabel: ''),
        ],
        datasetVersion: 'e',
        createdAt: 1,
        updatedAt: 1,
        deviceId: 'd',
      );
      if (interpretRideIsolated(RideInterpreter(network), probe).status != ResolveStatus.ok) continue;
      picked.add((line: lineId, route: mains.first, nodes: shown));
    }
    expect(picked, hasLength(2));
    Ride ride(String id, int which, {required String to, String? note, String? date}) => Ride(
          rideId: RideId('shot-$now-$id'),
          legs: [
            RideLeg(
              seq: 0,
              lineId: LineId(picked[which].line),
              routeId: RouteId(picked[which].route),
              fromNode: NodeId(picked[which].nodes.first),
              toNode: NodeId(to),
              lineLabel: '',
              fromLabel: '',
              toLabel: '',
            ),
          ],
          dateInput: date,
          datasetVersion: session.pack.edition,
          createdAt: now,
          updatedAt: 0,
          deviceId: 'shot',
          note: note,
        );
    await session.records.apply(
      Change(
        before: const [],
        after: [
          ride('keep', 0, to: picked[0].nodes.last, note: '내 기록', date: '2015-03-14'),
          ride('gone', 1, to: picked[1].nodes.last, date: '2019-08-02'),
        ],
      ),
    );
    final middle = picked[0].nodes[picked[0].nodes.length ~/ 2];
    final incoming = BackupContents(
      trips: const [],
      rides: [
        ride('keep', 0, to: middle, note: '덮는 값').stamped(now + 600000) as Ride,
        ride('gone', 1, to: picked[1].nodes.last, date: '2019-08-02').stamped(now + 600000).withDeletedAt(now + 1) as Ride,
        ride('new', 1, to: picked[1].nodes[1], date: '2021-05-05').stamped(now + 1) as Ride,
      ],
      visits: const [],
    );

    // 병합 전 확인 창
    final offer = await backup.offerContents(incoming);
    expect((offer.preview.added, offer.preview.changed, offer.preview.deleted), (1, 1, 1));
    unawaited(confirmMerge(context, offer));
    await _shot(tester, 'merge_preview');
    await tester.tap(find.descendant(of: find.byType(MergePreviewDialog), matching: find.byType(OutlinedButton)).first);
    await tester.pump(const Duration(milliseconds: 500));

    // 병합한 뒤의 복원 화면: 병합 전 기록 묶음
    final merged = await backup.commit(offer);
    expect(merged, isA<RestoreMerged>());
    unawaited(router.push('/settings/data/restore'));
    await _shot(tester, 'restore_snapshots');

    // 되돌리기 전 확인 창
    final entry = (await backup.snapshots()).first;
    final revert = (await backup.offerRevert(entry))!;
    final restoreContext = tester.element(find.byType(Scaffold).last);
    unawaited(confirmMerge(restoreContext, revert));
    await _shot(tester, 'revert_preview');
    await tester.tap(find.descendant(of: find.byType(MergePreviewDialog), matching: find.byType(OutlinedButton)).first);
    await tester.pump(const Duration(milliseconds: 500));
    expect(await backup.commit(revert), isA<RestoreMerged>());
    router.pop();
    await tester.pump(const Duration(milliseconds: 500));

    // 데이터 설정
    unawaited(router.push('/settings/data'));
    await _shot(tester, 'data_settings');
    expect(_errors, 0, reason: '그리기 오류 $_errors건 (SWEEP_EXCEPTION 줄)');
  });
}
