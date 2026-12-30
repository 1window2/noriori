import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/pills.dart';
import 'package:noriori/features/map/ui/map_home_panels.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';

/// 지도 위의 찾기 바와 탄 거리 말풍선 (DESIGN §7.2)
void main() {
  const score = Score(numMeters: 12345600, denMeters: 27890100, numUnits: 1, denUnits: 2);
  final searchArea = find.byKey(const ValueKey('map-search'));
  final percent = find.byKey(const ValueKey('map-score'));
  final bubble = find.byKey(const ValueKey('map-ridden'));

  late int searched, below, chips;
  late ValueNotifier<({Score? score, bool active, bool reading})> state;

  Future<void> pump(WidgetTester tester, {Score? score = score, bool reading = false, AppLocale locale = AppLocale.ko, double width = 390, double scale = 1}) async {
    searched = below = chips = 0;
    state = ValueNotifier((score: score, active: true, reading: reading));
    addTearDown(state.dispose);
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    LocaleSettings.setLocaleSync(locale);
    addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
    await tester.pumpWidget(TranslationProvider(
      child: MaterialApp(
        theme: appTheme(Brightness.light),
        home: ValueListenableBuilder(
          valueListenable: state,
          builder: (context, now, _) => MediaQuery(
            data: MediaQuery.of(context).copyWith(accessibleNavigation: now.reading, textScaler: TextScaler.linear(scale)),
            child: TickerMode(
              enabled: now.active,
              child: Scaffold(
                body: Stack(
                  children: [
                    Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => below++)),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 60, 16, 0),
                      child: MapTopBar(
                        label: '역·노선 찾기',
                        score: now.score,
                        onSearch: () => searched++,
                        chips: FilterPillRow(
                          left: 0,
                          clip: Clip.none,
                          pills: [for (final name in ['승차만', '폐선', '역 이름', '도도부현', '연도']) FilterPill(label: name, selected: false, elevated: true, onTap: () => chips++)],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
  }

  Future<void> tapScore(WidgetTester tester) async {
    await tester.tap(percent);
    await tester.pump();
    await tester.pump(MapTopBar.fade);
    await tester.pump();
  }

  testWidgets('완주율을 누르면 탄 거리가 바로 아래 오른쪽에 뜨고, 찾기로 가지 않으며 자리가 밀리지 않는다', (tester) async {
    await pump(tester);
    expect(bubble, findsNothing);
    final before = tester.getSize(find.byType(MapTopBar));
    final chip = tester.getRect(find.text('승차만'));
    await tapScore(tester);
    expect(bubble, findsOneWidget);
    expect(find.text(t.stats.rodeOf(num: kmLabel(score.numMeters), den: kmLabel(score.denMeters))), findsOneWidget);
    expect(searched, 0);
    expect(tester.getSize(find.byType(MapTopBar)), before);
    expect(tester.getRect(find.text('승차만')), chip);
    final bar = tester.getRect(find.byType(MapSearchBar)), at = tester.getRect(bubble);
    expect(at.top, bar.bottom + 6);
    expect(at.right, bar.right);
    expect(bar.height, MapSearchBar.height);
  });

  testWidgets('다시 누르면 바로 닫힌다', (tester) async {
    await pump(tester);
    await tapScore(tester);
    await tester.tap(percent);
    await tester.pump();
    expect(bubble, findsNothing);
    expect(searched, 0);
  });

  testWidgets('5초 뒤에 저절로 흐려지며 닫힌다', (tester) async {
    await pump(tester);
    await tester.tap(percent);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 4900));
    expect(bubble, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 200));
    expect(bubble, findsOneWidget, reason: '흐려지는 중이다');
    await tester.pump(MapTopBar.fade + const Duration(milliseconds: 1));
    await tester.pump();
    expect(bubble, findsNothing);
  });

  testWidgets('찾기를 누르면 바로 닫고 찾기로 간다', (tester) async {
    await pump(tester);
    await tapScore(tester);
    await tester.tap(searchArea);
    await tester.pump();
    expect(bubble, findsNothing);
    expect(searched, 1);
  });

  testWidgets('말풍선의 누름은 지도와 칩으로 새지 않고, 말풍선 왼쪽의 칩은 눌린다', (tester) async {
    // 시험의 글꼴은 글자마다 폭이 커서 짧은 거리로 본다
    await pump(tester, score: const Score(numMeters: 500, denMeters: 900, numUnits: 1, denUnits: 2));
    await tapScore(tester);
    final at = tester.getRect(bubble);
    for (final point in [at.center, at.centerLeft + const Offset(3, 0), at.bottomRight - const Offset(12, 3)]) {
      await tester.tapAt(point);
    }
    expect((below, chips, searched), (0, 0, 0));
    expect(bubble, findsOneWidget);
    await tester.tap(find.text('승차만'));
    expect(chips, 1);
    await tester.pump(MapTopBar.stay);
    await tester.pumpAndSettle();
  });

  testWidgets('완주율을 모르면 눌러도 아무 일이 없다', (tester) async {
    await pump(tester, score: null);
    await tapScore(tester);
    expect(bubble, findsNothing);
    expect((searched, below, chips), (0, 0, 0));
    expect(tester.getSize(percent).width, greaterThanOrEqualTo(48));
    expect(tester.getSize(percent).height, 48);
  });

  testWidgets('화면 읽기를 쓰면 저절로 닫히지 않고, 끄면 그때부터 5초를 센다', (tester) async {
    await pump(tester, reading: true);
    await tapScore(tester);
    await tester.pump(const Duration(seconds: 30));
    expect(bubble, findsOneWidget);
    state.value = (score: score, active: true, reading: false);
    await tester.pump();
    await tester.pump(MapTopBar.stay);
    await tester.pumpAndSettle();
    expect(bubble, findsNothing);
  });

  testWidgets('다른 탭으로 가면 닫혀 있고, 화면을 떠나면 시계가 남지 않는다', (tester) async {
    await pump(tester);
    await tapScore(tester);
    state.value = (score: score, active: false, reading: false);
    await tester.pump();
    state.value = (score: score, active: true, reading: false);
    await tester.pump();
    expect(bubble, findsNothing);
    await tapScore(tester);
    // 시계가 남으면 시험 틀이 실패로 알린다
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('완주율 단추는 펼친 상태를, 말풍선은 탄 거리를 읽는다', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester);
    expect(tester.getSemantics(percent), isSemantics(label: t.map.completion(percent: percentLabel(score)), isButton: true, hasExpandedState: true, isExpanded: false, hasTapAction: true));
    await tapScore(tester);
    expect(tester.getSemantics(percent), isSemantics(hasExpandedState: true, isExpanded: true));
    expect(tester.getSemantics(bubble), isSemantics(label: t.stats.spokenRidden(num: kmLabel(score.numMeters), den: kmLabel(score.denMeters)), isLiveRegion: true));
    expect(tester.getSemantics(searchArea), isSemantics(label: '역·노선 찾기', hasTapAction: true));
    handle.dispose();
    await tester.pumpWidget(const SizedBox());
  });

  for (final locale in AppLocale.values) {
    testWidgets('${locale.languageCode} 폭 320 큰 글자: 말풍선이 화면을 넘지 않고 글이 잘리지 않는다', (tester) async {
      await pump(tester, locale: locale, width: 320, scale: maxTextScale);
      await tapScore(tester);
      expect(tester.takeException(), isNull);
      final at = tester.getRect(bubble);
      expect(at.left, greaterThanOrEqualTo(16));
      expect(at.right, lessThanOrEqualTo(304));
      expect(at.height, greaterThan(30));
      final text = find.descendant(of: bubble, matching: find.byType(Text));
      expect(tester.renderObject<RenderParagraph>(text).didExceedMaxLines, isFalse);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
