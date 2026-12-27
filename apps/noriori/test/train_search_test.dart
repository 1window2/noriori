import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/widgets/pills.dart';
import 'package:noriori/features/record/controller/line_search_controller.dart';
import 'package:noriori/features/record/controller/recent_search_controller.dart';
import 'package:noriori/features/record/ui/line_search_screen.dart';
import 'package:noriori/features/record/ui/train_session_screen.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_store/noriori_store.dart';

import 'real_pack_rig.dart';
import 'station_rig.dart';

/// 검색의 애칭 열차와, 이어지는 역·노선이 없는 열람 전용 노선 (DESIGN §2.13·§8.5). 실제 판으로 본다.
void main() {
  late RealPack rig;
  setUpAll(() async {
    if (noPack == null) rig = await RealPack.open();
  });
  tearDownAll(() async {
    if (noPack == null) await rig.close();
  });

  Future<void> open(WidgetTester tester, Future<void> Function(StationApp app) body, {AppLocale locale = AppLocale.ko}) async {
    final app = await pumpStationApp(tester, rig, locale: locale);
    try {
      unawaited(app.router.push<void>('/search'));
      await app.settle();
      await body(app);
    } finally {
      await app.close();
    }
  }

  Future<List<SearchRow>> rows(StationApp app, String text) async =>
      (await app.tester.runAsync(() => app.container.read(lineSearchProvider(text).future)))!;

  testWidgets('이름이 같은 역보다 열차가 앞이고, 둘째 줄에 대표 구간이 있다. 끝난 열차는 마지막 해를 적는다', (tester) async {
    await open(tester, (app) async {
      for (final name in ['하루카', '하야부사', '히카리', '사쿠라', '미즈호', '카이지', '미도리']) {
        final found = await rows(app, name);
        final train = found.indexWhere((row) => row.trainId != null && row.title == name);
        final station = found.indexWhere((row) => row.fromNode != null && row.title == name);
        expect(train, 0, reason: name);
        if (station >= 0) expect(train, lessThan(station), reason: name);
      }
      final haruka = (await rows(app, '하루카')).first;
      expect(haruka.tag, '특급');
      expect(haruka.subtitle, '야스–간사이 공항');
      final sakura = [for (final row in await rows(app, '사쿠라')) if (row.trainId != null && row.title == '사쿠라') row];
      expect([for (final row in sakura) row.tag], unorderedEquals(['신칸센', '야간', '특급']));
      expect(sakura.singleWhere((row) => row.tag == '야간').subtitle, contains('~20'));
      // 이름이 곧 구간인 유료 특급은 구간을 되풀이하지 않는다
      final namba = (await rows(app, '오사카난바–카시코지마')).firstWhere((row) => row.trainId != null);
      expect(namba.subtitle, isEmpty);
      expect(namba.tag, '특급');
    });
  }, skip: noPack != null);

  testWidgets('차량 애칭과 브랜드로 찾으면 그 열차들이 나오고 둘째 줄 끝에 찾은 말이 있다', (tester) async {
    await open(tester, (app) async {
      for (final (text, trains, reason) in const [
        ('로망스카', ['nt_hakone', 'nt_super_hakone', 'nt_enoshima'], '로망스카'),
        ('Laview', ['nt_chichibu', 'nt_musashi'], 'Laview'),
        ('스페시아', ['nt_spacia_x', 'nt_kegon', 'nt_kinu'], null),
        ('리버티', ['nt_revaty_kegon'], null),
        ('히노토리', ['nt_meihan'], '히노토리'),
        ('이세시마 라이너', <String>[], '이세시마 라이너'),
        ('사쿠라 라이너', ['nt_kintetsu_abenobashi_yoshino'], '사쿠라 라이너'),
        ("N'EX", ['nt_narita_express'], null),
        ('NEX', ['nt_narita_express'], null),
      ]) {
        final found = [for (final row in await rows(app, text)) if (row.trainId != null) row];
        expect(found, isNotEmpty, reason: text);
        expect([for (final row in found) row.trainId], containsAll(trains), reason: text);
        if (reason != null) expect([for (final row in found) if (row.subtitle.endsWith('· $reason') || row.subtitle == reason) row], isNotEmpty, reason: text);
      }
      final urban = [for (final row in await rows(app, '어반라이너')) if (row.trainId != null) row];
      expect(urban, isNotEmpty);
    });
  }, skip: noPack != null);

  testWidgets('열차 줄을 누르면 열차로 기록하는 화면이 열리고 최근 검색에 남는다', (tester) async {
    await open(tester, (app) async {
      await tester.enterText(find.byType(TextField), '하루카');
      await app.settle();
      expect(find.widgetWithText(KindTag, '특급'), findsWidgets);
      await tester.tap(find.byType(TaggedTitle).first);
      await app.settle();
      expect(find.byType(TrainSessionScreen), findsOneWidget);
      // 저장한 글을 다시 읽어도 그 줄이다
      app.container.invalidate(recentSearchProvider);
      app.container.listen(recentSearchProvider, (_, _) {});
      await app.settle();
      final recent = app.container.read(recentSearchProvider);
      expect(recent.first.key.kind, 'train');
      expect(recent.first.row.trainId, 'nt_haruka');
    });
  }, skip: noPack != null);

  testWidgets('이어지는 역·노선이 없는 열람 전용 노선은 모두 한 줄로 나오고, 누르면 이름·기간·「기록 불가」만 있는 시트다', (tester) async {
    await open(tester, (app) async {
      final ids = (await tester.runAsync(() async => [
            for (final row in await rig.session.db.customSelect('SELECT id FROM master.archive_line WHERE at_node IS NULL').get()) row.read<String>('id'),
          ]))!;
      expect(ids, hasLength(16));
      final names = (await tester.runAsync(() => PackReader(rig.session.db, languages: const ['ko', 'ja']).archiveNames(ids)))!;
      for (final id in ids) {
        final row = (await rows(app, names[id]!)).firstWhere((row) => row.id == id);
        expect(row.isolated, isTrue, reason: id);
        expect(row.picksLine, isFalse);
        expect(row.fromNode ?? row.focusNode, isNull);
        expect(row.subtitle, matches(RegExp(r'^열람 전용 · (\d{4})?~\d{4}$')), reason: id);
      }
      await tester.enterText(find.byType(TextField), names['a_zenkojihakuba_electric_railway']!);
      await app.settle();
      expect(find.byIcon(Icons.map_outlined).hitTestable(), findsNothing);
      await tester.tap(find.byType(ListTile).first);
      await app.settle();
      final sheet = find.byType(BottomSheet);
      expect(find.descendant(of: sheet, matching: find.textContaining('~1944')), findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.text('기록 불가')), findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.byType(IconButton)), findsNothing);
      expect(find.descendant(of: sheet, matching: find.byType(FilledButton)), findsNothing);
      expect(app.path, '/search');
      await app.back();
      expect(app.container.read(recentSearchProvider).first.row.isolated, isTrue);
    });
  }, skip: noPack != null);

  testWidgets('기록 수정의 노선 고르기에는 열차와 갈 곳 없는 노선이 나오지 않는다', (tester) async {
    await open(tester, (app) async {
      unawaited(Navigator.of(tester.element(find.byType(LineSearchScreen))).push(MaterialPageRoute<void>(builder: (_) => LineSearchScreen(onPick: (_) {}))));
      await app.settle();
      await tester.enterText(find.byType(TextField).last, '하루카');
      await app.settle();
      expect(find.byType(KindTag), findsNothing);
    });
  }, skip: noPack != null);
}
