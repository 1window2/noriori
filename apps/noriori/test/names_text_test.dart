import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/text_rules.dart';
import 'package:noriori/features/record/controller/record_session_controller.dart';
import 'package:noriori/features/record/ui/journey_detail.dart';
import 'package:noriori/features/record/ui/journey_station_picker.dart';
import 'package:noriori/features/record/ui/record_session_screen.dart';
import 'package:noriori/i18n/strings.g.dart';

import 'real_pack_rig.dart';
import 'whole_words.dart';

/// 노선·역 이름이 이어지는 한국어 보조 글(환승 줄, 역·계통 고르기의 줄)은 이름의 마디에서만 접힌다(「토자/이선」「교토에키마/에」「메/이코선」 방지).
void main() {
  setUpAll(loadAppFont);

  group('keepNames', () {
    test('마디 사이에서만 줄을 바꿀 수 있고 글자는 그대로다', () {
      const text = '교토 시영 지하철 메이죠선·메이코선(교토에키마에) ~1970 · 외 3';
      final kept = keepNames(text);
      expect(spoken(kept), text);
      // 묶음 표식이 없는 이웃 글자 사이가 줄을 바꿀 수 있는 자리다
      expect(kept.replaceAll('\u2060', '').split(RegExp(r' ')), ['교토', '시영', '지하철', '메이죠선·메이코선(교토에키마에)', '~1970\u00A0·', '외\u00A03']);
      expect(kept, contains('·메'), reason: '가운뎃점 뒤');
      expect(kept, contains('선('), reason: '여는 괄호 앞');
      expect(kept, isNot(contains('메이')));
    });

    test('한글이 없는 마디는 일본어 금칙만 지킨다', () {
      expect(keepNames('東京メトロ千代田線'), kinsoku('東京メトロ千代田線'));
      expect(keepNames('사카에~나고야항'), contains('~나'));
    });
  });

  Future<void> pump(WidgetTester tester, Widget child, {AppLocale locale = AppLocale.ko, double width = 320, double scale = maxTextScale, double height = 1200, ProviderContainer? container}) async {
    LocaleSettings.setLocaleSync(locale);
    addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final app = MaterialApp(
      theme: appTheme(Brightness.light),
      locale: Locale(locale.languageCode),
      supportedLocales: AppLocaleUtils.supportedLocales,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
      home: child,
    );
    await tester.pumpWidget(TranslationProvider(child: container == null ? app : UncontrolledProviderScope(container: container, child: app)));
    await tester.pump();
  }

  /// 화면의 모든 글에서 마디 가운데가 끊긴 곳
  List<String> broken(WidgetTester tester) => [for (final p in paragraphs(tester)) ?brokenName(p)];

  testWidgets('역 고르기의 노선 줄과 계통 고르기 시트: 어느 폭에서도 이름 가운데서 접지 않는다', (tester) async {
    const names = ['야마노테선', '아카바네선', '도부 도조 본선', '세이부 이케부쿠로선', '도쿄메트로 마루노우치선', '도쿄메트로 유라쿠초선', '도쿄메트로 후쿠토신선'];
    for (var width = 280.0; width <= 430; width += 10) {
      await pump(
        tester,
        Scaffold(
          body: ListTile(
            title: const Text('이케부쿠로'),
            subtitle: LineNamesText(names: names, more: (n) => '외 $n', tail: '그날 정차 없음'),
          ),
        ),
        width: width,
        scale: 1,
      );
      expect(broken(tester), isEmpty, reason: '역 고르기 $width');
      final p = tester.renderObject<RenderParagraph>(find.descendant(of: find.byType(LineNamesText), matching: find.byType(RichText)));
      expect(p.didExceedMaxLines, isFalse, reason: '$width');
      await pump(
        tester,
        const Scaffold(
          body: ServicePickSheet(
            title: '사카에~나고야항',
            legal: '나고야 시영 지하철 메이죠선·메이코선',
            current: null,
            rows: [
              (id: 's', name: '도쿄메트로 유라쿠초선 (신선)', code: null, shape: null, emblem: null, color: 0x123456, span: '스나다바시~나고야항', passes: 0, also: null),
            ],
          ),
        ),
        width: width,
        scale: 1,
      );
      expect(broken(tester), isEmpty, reason: '계통 고르기 $width');
    }
  });

  testWidgets('NameList: 어느 폭에서도 줄 끝과 줄머리에 가운뎃점이 없고, 한 줄에 드는 이름은 끊기지 않는다', (tester) async {
    final handle = tester.ensureSemantics();
    const lists = {
      AppLocale.ko: ['JR 동일본', '게이오', '오다큐', '도쿄메트로', '도에이'],
      AppLocale.en: ['JR East', 'Keio', 'Odakyu', 'Tokyo Metro', 'Tokyo Metropolitan Bureau of Transportation'],
      AppLocale.ja: ['東日本旅客鉄道', '京王電鉄', '小田急電鉄', '東京地下鉄', '東京都交通局'],
    };
    for (final MapEntry(key: locale, value: names) in lists.entries) {
      var wrapped = 0;
      for (var width = 60.0; width <= 430; width += 10) {
        await pump(tester, Scaffold(body: Align(alignment: Alignment.topLeft, child: NameList(names))), locale: locale, width: width, scale: 1);
        final p = tester.renderObject<RenderParagraph>(find.descendant(of: find.byType(NameList), matching: find.byType(RichText)));
        final plain = p.text.toPlainText();
        final byTop = <double, StringBuffer>{};
        for (var i = 0; i < plain.length; i++) {
          final box = p.getBoxesForSelection(TextSelection(baseOffset: i, extentOffset: i + 1)).firstOrNull;
          if (box != null && plain[i] != '\n') (byTop[box.top.roundToDouble()] ??= StringBuffer()).write(plain[i]);
        }
        final lines = [for (final line in byTop.values) spoken('$line').trim()];
        expect(lines.where((line) => line.startsWith('·') || line.endsWith('·')), isEmpty, reason: '$locale $width $lines');
        expect(lines.join().replaceAll(RegExp('[ ·]'), ''), names.join().replaceAll(' ', ''), reason: '$locale $width');
        if (lines.length > 1) wrapped++;
        if (width >= 300) {
          for (final name in names) {
            expect(lines.expand((line) => line.split(' · ')).where((shown) => shown == name), hasLength(1), reason: '$locale $width $lines');
          }
        }
        expect(find.bySemanticsLabel(names.join(' · ')), findsOneWidget);
      }
      expect(wrapped, greaterThan(5));
    }
    handle.dispose();
  });

  testWidgets('NameList.items: 이름마다 제 색을 지키고, 어느 폭에서도 줄 끝에 가운뎃점이 없다. 덩어리는 한 줄보다 길 때만 나뉜다', (tester) async {
    const live = Color(0xFF111111), gone = Color(0xFF999999), dot = Color(0xFF00AA00);
    const items = [
      NameItem('한큐 교토 본선', color: live),
      NameItem('고베 전철 아리마선', color: live),
      NameItem('고베 고속선(신카이치)', color: live, joint: NameJoint.tight),
      NameItem('고베 시영 전차 산노미야선 ~1971', color: gone),
      NameItem('산요 전기철도 본선', color: live),
    ];
    // 낱말마다의 색. 줄이 어떻게 나뉘어도 같아야 한다
    const colours = {'교토': live, '아리마선': live, '신카이치': live, '산노미야선': gone, '~1971': gone, '산요': live};
    final tight = <bool>{};
    for (var width = 60.0; width <= 430; width += 5) {
      await pump(
        tester,
        const Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: NameList.items(items, style: TextStyle(fontSize: 12), dotColor: dot, semanticsLabel: '읽는 글'),
          ),
        ),
        width: width,
        scale: 1,
      );
      final p = tester.renderObject<RenderParagraph>(find.descendant(of: find.byType(NameList), matching: find.byType(RichText)));
      final lines = drawnLines(p);
      expect(danglingDot(p), isNull, reason: '$width $lines');
      expect(lines.join().replaceAll(RegExp('[ ·]'), ''), items.map((item) => item.text).join().replaceAll(' ', ''), reason: '$width');
      final seen = <String, Color?>{};
      p.text.visitChildren((span) {
        if (span case TextSpan(:final text?, :final style)) {
          final shown = spoken(text);
          if (shown.trim() == '·') expect(style?.color, shown == '·' ? live : dot, reason: '$width');
          for (final word in colours.keys) {
            if (shown.contains(word)) seen[word] = style?.color;
          }
        }
        return true;
      });
      expect(seen, colours, reason: '$width');
      final whole = lines.any((line) => line.contains('고베 전철 아리마선·고베 고속선(신카이치)'));
      tight.add(whole);
      if (width >= 260) expect(whole, isTrue, reason: '한 줄에 드는 덩어리는 나누지 않는다 $width $lines');
      expect(tester.takeException(), isNull);
    }
    expect(tight, {true, false}, reason: '시험이 헛돌지 않는다');
  });

  testWidgets('nameLines: 「›」은 줄이 바뀌어도 남고 가운뎃점만 빠진다', (tester) async {
    late BuildContext context;
    await pump(tester, Builder(builder: (c) => SizedBox(key: ValueKey(context = c))), scale: 1);
    const style = TextStyle(fontSize: 12, fontFamily: appFontFamily);
    const items = [NameItem('한신 고베 고속선'), NameItem('산요 전기철도 본선', joint: NameJoint.arrow), NameItem('한신 본선 ~2010')];
    List<String> at(double width) => [
          for (final line in nameLines(context, items, style, width)) spoken(line.map((span) => span.text).join()).trim(),
        ];
    expect(at(1000), ['한신 고베 고속선 › 산요 전기철도 본선 · 한신 본선 ~2010']);
    final first = textWidth(context, '한신 고베 고속선 ›', style);
    expect(at(first + 1), ['한신 고베 고속선 ›', '산요 전기철도 본선', '한신 본선 ~2010']);
    expect(at(first - 2).take(2), ['한신 고베 고속선', '› 산요 전기철도 본선']);
  });

  testWidgets('화면 읽기에는 묶음 표식이 없다', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester, const Scaffold(body: NamesText('메이죠선·메이코선 · 외 3')));
    expect(tester.getSemantics(find.byType(NamesText)).label, '메이죠선·메이코선 · 외 3');
    handle.dispose();
  });

  group('실제 판의 노선도', skip: noPack, () {
    late RealPack rig;
    setUpAll(() async => rig = await RealPack.open());
    tearDownAll(() async => rig.close());

    for (final line in const ['l_tokaido_main_line', 'l_yamanote_line', 'l_hankai_line', 'l_karasuma_line']) {
      for (final (width, scale) in const [(320.0, maxTextScale), (360.0, 1.0), (393.0, 1.0)]) {
        testWidgets('환승 줄이 이름 가운데서 접히지 않는다 ($line, $width×$scale)', (tester) async {
          final container = rig.container();
          container.listen(recordSessionProvider, (_, _) {});
          await tester.runAsync(() => container.read(recordSessionProvider.notifier).open(lineId: line));
          await pump(tester, const RecordSessionScreen(), width: width, scale: scale, height: 9000, container: container);
          for (var i = 0; i < 10; i++) {
            await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
            await tester.pump(const Duration(milliseconds: 40));
          }
          final wrapped = <String>[];
          final dots = <String>[];
          var seen = 0;
          for (final p in paragraphs(tester)) {
            // 이름을 「·」으로 잇거나 노선 이름 뒤에 역 이름을 괄호로 단 글. 역 이름 하나를 크게 적는 줄은 아니다
            if (!spoken(p.text.toPlainText()).contains(RegExp(r'·|선\('))) continue;
            seen++;
            if (brokenName(p) case final name?) wrapped.add('${spoken(name)} | ${spoken(p.text.toPlainText())} | ${p.constraints.maxWidth}');
          }
          final lists = tester.renderObjectList<RenderParagraph>(find.descendant(of: find.byType(NameList), matching: find.byType(RichText))).toList();
          for (final p in lists) {
            if (danglingDot(p) case final line?) dots.add('$line | ${drawnLines(p)}');
          }
          final found = seen;

          await tester.pumpWidget(const SizedBox());
          container.dispose();
          await tester.pump(const Duration(seconds: 1));
          expect(wrapped, isEmpty);
          expect(dots, isEmpty, reason: '줄 끝에 가운뎃점만 남지 않는다');
          expect(found, greaterThan(5), reason: '시험이 헛돌지 않는다');
          expect(lists, isNotEmpty, reason: '시험이 헛돌지 않는다');
        });
      }
    }
  });
}
