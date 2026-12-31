import 'dart:async' show unawaited;

import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/features/record/controller/browse_controller.dart';
import 'package:noriori/features/record/controller/record_session_controller.dart';
import 'package:noriori/features/record/ui/browse_screens.dart' show LineBrowseView;
import 'package:noriori/features/record/ui/record_list_screen.dart';
import 'package:noriori/features/record/ui/session_save_bar.dart';
import 'package:noriori/i18n/strings.g.dart';

import 'real_pack_rig.dart';
import 'station_rig.dart';
import 'train_rig.dart';
import 'whole_words.dart';

// 여러 노선 한 번에 기록을 저장하면 기록 탭의 「탑승 기록」에서 방금 저장한 기록이 보인다. 실제 판과 실제 경로로 돌고 지도 엔진만 가짜다.

void main() {
  late RealPack rig;
  setUpAll(() async {
    await loadAppFont();
    if (noPack == null) rig = await RealPack.open();
  });
  tearDownAll(() async {
    if (noPack == null) await rig.close();
  });

  for (final (what, date) in const [('지난 날', '2026-05-02'), ('앞날', '2026-12-28')]) {
    testWidgets('$what의 경로를 저장하면 노선 목록을 보던 기록 탭도 「탑승 기록」으로 열린다', skip: noPack != null, (tester) async {
      RealPack.now += 60000;
      final app = await pumpStationApp(tester, rig, at: '/record');
      expect(app.container.read(recordViewProvider), RecordView.lines);
      expect(find.byType(LineBrowseView), findsOneWidget);
      final before = (await savedRides(app, rig)).length;
      // 나라선과 도카이도 본선
      unawaited(app.router.push<void>('/journey?from=n_uji&to=n_osaka&date=$date'));
      for (var i = 0; i < 40 && keyed('journey-save').evaluate().isEmpty; i++) {
        await app.settle(10);
      }
      await app.settle(10);
      await tester.tap(keyed('journey-save'));
      await app.settle(50);
      expect(app.path, '/record');
      expect(app.container.read(recordViewProvider), RecordView.rides);
      expect(find.byType(LineBrowseView), findsNothing);
      expect((await savedRides(app, rig)).length, greaterThan(before));
      expect(find.byType(RecordListScreen), findsOneWidget);
      expect(find.descendant(of: find.byType(RecordListScreen), matching: find.textContaining('우지')).hitTestable(), findsWidgets);
      expect(tester.takeException(), isNull);
      await app.close();
    });
  }

  testWidgets('한 노선을 골라 저장해도 노선 목록을 보던 기록 탭이 「탑승 기록」으로 열린다', skip: noPack != null, (tester) async {
    RealPack.now += 60000;
    final app = await pumpStationApp(tester, rig, at: '/record');
    expect(app.container.read(recordViewProvider), RecordView.lines);
    final before = (await savedRides(app, rig)).length;
    final session = app.container.read(recordSessionProvider.notifier);
    await tester.runAsync(() => session.open(lineId: 'l_nara_line'));
    unawaited(app.router.push<void>('/record/session'));
    await app.settle(30);
    final rows = [for (final row in app.container.read(recordSessionProvider).rows) if (row.selectable) row];
    session.tap(rows[1]);
    session.tap(rows[3]);
    await app.settle(10);
    await tester.tap(find.descendant(of: find.byType(SessionSaveBar), matching: find.text(t.session.save)));
    await app.settle(50);
    expect(app.path, '/record');
    expect(app.container.read(recordViewProvider), RecordView.rides);
    expect(find.byType(LineBrowseView), findsNothing);
    expect(find.byType(RecordListScreen), findsOneWidget);
    expect((await savedRides(app, rig)).length, before + 1);
    expect(tester.takeException(), isNull);
    await app.close();
  });
}
