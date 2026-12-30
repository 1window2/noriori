import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/theme/tokens.dart';
import 'package:noriori/features/record/controller/journey_display.dart';
import 'package:noriori/features/record/controller/record_list_controller.dart';
import 'package:noriori/features/record/ui/journey_detail.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';

import 'chip_contrast_test.dart' show contrast;
import 'real_pack_rig.dart';
import 'station_rig.dart';

/// 줄 안의 스위치·칩·점이 무엇인지 읽히고, 누르는 자리와 글자색이 기준에 드는가 (DESIGN §8.0).
void main() {
  Future<void> pump(WidgetTester tester, Widget child, {Brightness brightness = Brightness.light}) async {
    tester.view.physicalSize = const Size(390, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    LocaleSettings.setLocaleSync(AppLocale.ko);
    await tester.pumpWidget(TranslationProvider(
      child: MaterialApp(
        theme: appTheme(brightness),
        locale: const Locale('ko'),
        supportedLocales: AppLocaleUtils.supportedLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(body: child),
      ),
    ));
  }

  testWidgets('「내려서 환승함」 스위치는 역 이름과 상태를 한 항목으로 읽고, 화면 읽기로도 바뀐다', (tester) async {
    final handle = tester.ensureSemantics();
    for (final value in [true, false]) {
      final changed = <bool>[];
      await pump(
        tester,
        JourneyStationRow(
          name: const StopTitle('텐노지'),
          role: StationRole.boundary,
          call: const BoundaryCall(BoundaryKind.through),
          value: value,
          onChanged: changed.add,
        ),
      );
      final label = ['텐노지', t.journey.boundaryAlight, value ? t.journey.boundaryThrough : t.journey.boundaryStayed].join(' · ');
      final node = tester.getSemantics(find.bySemanticsLabel(label));
      expect(node, isSemantics(label: label, hasToggledState: true, isToggled: value, hasTapAction: true));
      expect(find.semantics.byFlag(SemanticsFlag.hasToggledState).evaluate(), hasLength(1), reason: '이름 없는 스위치가 따로 읽히지 않는다');
      tester.semantics.tap(find.semantics.byLabel(label));
      expect(changed, [!value]);
    }
    handle.dispose();
  });

  testWidgets('서지 않는 역에는 스위치가 없다', (tester) async {
    await pump(tester, const JourneyStationRow(name: StopTitle('신이마미야'), role: StationRole.boundary, call: BoundaryCall(BoundaryKind.passed)));
    expect(find.byType(Switch), findsNothing);
    expect(find.text(t.journey.boundaryPassed), findsOneWidget);
  });

  testWidgets('통과 경계: 「통과」와 줄기의 흰 점이 역 이름의 첫 줄에 서고, 아래에 칩이 붙어도 처지지 않는다', (tester) async {
    for (final forks in [0, 1]) {
      await pump(
        tester,
        Column(mainAxisSize: MainAxisSize.min, children: [
          JourneyStationRow(
            name: const StopTitle('신이마미야'),
            role: StationRole.boundary,
            call: const BoundaryCall(BoundaryKind.passed),
            forks: forks,
            onFork: forks == 0 ? null : () {},
          ),
        ]),
      );
      final row = tester.getRect(find.byType(JourneyStationRow));
      final name = tester.getRect(find.text('신이마미야'));
      final word = tester.getRect(find.text(t.journey.boundaryPassed));
      expect(find.byType(OtherRoutesChip), forks == 0 ? findsNothing : findsOneWidget);
      expect(word.top, closeTo(name.top, .5), reason: '칩 $forks');
      expect(row.height, forks == 0 ? 36 : greaterThan(70));
      final tokens = tester.element(find.byType(JourneyStationRow)).tokens;
      final stem = find.descendant(of: find.byType(JourneyStationRow), matching: find.byType(CustomPaint)).first;
      expect(
        tester.renderObject(stem),
        paints
          ..rect(color: tokens.lineRidden)
          ..rect(color: tokens.lineRidden)
          ..circle(x: stemWidth / 2, y: name.center.dy - row.top, radius: 2, color: tokens.surface.withValues(alpha: .6)),
      );
    }
  });

  testWidgets('「다른 경로」 칩은 누르고 읽는 자리의 높이가 48이고, 그 끝을 눌러도 열린다', (tester) async {
    final handle = tester.ensureSemantics();
    var opened = 0;
    await pump(tester, Center(child: OtherRoutesChip(count: 2, onTap: () => opened++)));
    final chip = find.byType(OtherRoutesChip);
    expect(tester.getSize(chip).height, greaterThanOrEqualTo(48));
    expect(tester.getSemantics(find.bySemanticsLabel(t.journey.otherRoutes(n: 2))).rect.height, greaterThanOrEqualTo(48));
    await tester.tapAt(tester.getRect(chip).topCenter + const Offset(0, 2));
    expect(opened, 1);
    await tester.tap(chip);
    expect(opened, 2);
    handle.dispose();
  });

  for (final (name, tokens) in const [('밝은', AppTokens.light), ('어두운', AppTokens.dark)]) {
    test('$name 화면의 도보환승·예정 글자는 바탕과 4.5 이상이다', () {
      for (final ground in [tokens.paper, tokens.surface]) {
        expect(contrast(tokens.walkTransferText, ground), greaterThanOrEqualTo(4.5));
        expect(contrast(tokens.linePlannedText, ground), greaterThanOrEqualTo(4.5));
        expect(contrast(tokens.textMuted, ground), greaterThanOrEqualTo(4.5));
      }
    });
  }

  testWidgets('도보환승의 글은 글자용 색으로 적는다', (tester) async {
    await pump(tester,
        const JourneyStationRow(name: StopTitle('우메다'), role: StationRole.boundary, call: BoundaryCall(BoundaryKind.walk), transfer: TransferKind.walk));
    final texts = [for (final text in tester.widgetList<Text>(find.byType(Text))) text.style?.color];
    expect(texts, contains(AppTokens.light.walkTransferText));
  });

  group('노선 상세', skip: noPack, () {
    late RealPack rig;
    setUpAll(() async => rig = await RealPack.open());
    tearDownAll(() async => rig.close());

    testWidgets('역 점은 방문했는지를 켬·끔으로 읽는다', (tester) async {
      final handle = tester.ensureSemantics();
      final app = await pumpStationApp(tester, rig, size: const Size(390, 2400));
      await tester.runAsync(() => app.container.read(recordCommandsProvider).addVisitNow(node: 'n_okachimachi', label: '오카치마치', deviceId: Future.value('d')));
      app.router.go('/line/l_yamanote_line');
      await app.settle();
      final line = t.lineDetail;
      expect(tester.getSemantics(find.bySemanticsLabel(line.stopNode(name: '메구로')).first), isSemantics(hasToggledState: true, isToggled: false));
      await tester.runAsync(() => app.container.read(recordCommandsProvider).addVisitNow(node: 'n_meguro', label: '메구로', deviceId: Future.value('d')));
      await app.settle();
      expect(tester.getSemantics(find.bySemanticsLabel(line.stopNode(name: '메구로')).first), isSemantics(hasToggledState: true, isToggled: true));
      await app.close();
      handle.dispose();
    });
  });
}
