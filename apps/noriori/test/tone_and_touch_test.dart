import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/theme/tokens.dart';
import 'package:noriori/app/widgets/pills.dart';
import 'package:noriori/features/data/controller/backup_controller.dart';
import 'package:noriori/features/data/ui/backup_notice_bar.dart';
import 'package:noriori/features/map/ui/map_home_panels.dart';
import 'package:noriori/features/record/ui/journey_input_rows.dart';
import 'package:noriori/features/record/ui/line_mark.dart';
import 'package:noriori/features/record/ui/map_panel_look.dart';
import 'package:noriori/features/record/ui/map_sheets.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';

import 'shown_text.dart';

// 여러 화면이 같이 쓰는 색·테두리·누르는 크기 (DESIGN §7.1·§7.2·§7.4).

Future<void> _pump(WidgetTester tester, Widget child, {Brightness brightness = Brightness.light, double width = 360, double scale = 1}) async {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    TranslationProvider(
      child: MaterialApp(
        theme: appTheme(brightness),
        themeAnimationDuration: Duration.zero,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(body: child),
      ),
    ),
  );
  await tester.pump();
}

/// WCAG 대비.
double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return ((x > y ? x : y) + .05) / ((x > y ? y : x) + .05);
}

void main() {
  for (final (brightness, tokens) in [(Brightness.light, AppTokens.light), (Brightness.dark, AppTokens.dark)]) {
    test('${brightness.name}: 작은 글·슬라이더·진행 막대·오른쪽 값의 색과 단추 테두리', () {
      final theme = appTheme(brightness);
      expect(theme.textTheme.labelSmall?.color, tokens.textMuted);
      expect(theme.sliderTheme.activeTrackColor, tokens.text);
      expect(theme.sliderTheme.thumbColor, tokens.text);
      expect(theme.sliderTheme.inactiveTrackColor, tokens.track);
      expect(theme.progressIndicatorTheme.linearTrackColor, tokens.track);
      final value = theme.listTileTheme.leadingAndTrailingTextStyle!;
      expect((value.fontSize, value.color), (theme.textTheme.labelMedium!.fontSize, tokens.textMuted));
      expect(value.fontFeatures, tabularFigures);
      // 그림이 아닌 경계의 대비 하한(3:1)
      expect(_contrast(theme.colorScheme.outline, tokens.surface), greaterThanOrEqualTo(3));
    });

    testWidgets('${brightness.name}: 지도 아래 패널의 위 구분선은 어두운 화면에만 있고, 화면을 다 덮은 판에는 없다', (tester) async {
      late BuildContext context;
      await _pump(tester, Builder(builder: (c) {
        context = c;
        return const SizedBox();
      }), brightness: brightness);
      final border = mapPanelDecoration(context).border as Border?;
      expect(border?.top.color, brightness == Brightness.dark ? tokens.mapEdge : null);
      expect(mapPanelDecoration(context, radius: 0).border, isNull);
    });

    for (final notice in BackupNotice.values) {
      testWidgets('${brightness.name}: 백업 안내 ${notice.name}의 색·그림·꺾쇠, 누르는 높이 48', (tester) async {
        await _pump(
          tester,
          ProviderScope(
            overrides: [backupNoticeProvider.overrideWithValue(notice)],
            child: const Align(alignment: Alignment.topLeft, child: BackupNoticeBar()),
          ),
          brightness: brightness,
          width: 320,
          scale: maxTextScale,
        );
        final warning = notice == BackupNotice.failed || notice == BackupNotice.folderLost;
        final board = tester.widget<MapFloating>(find.byType(MapFloating));
        expect(board.color, warning ? tokens.noticeSuspended.box : null);
        expect(find.byIcon(Icons.warning_amber_rounded), warning ? findsOneWidget : findsNothing);
        expect(find.byIcon(Icons.chevron_right), findsOneWidget);
        expect(tester.getSize(find.byType(InkWell)).height, greaterThanOrEqualTo(48));
        expect(tester.takeException(), isNull);
      });
    }
  }

  test('지도 판의 테: 라이트는 구분선 그대로고, 다크는 카드와 땅에서 모두 구분선보다 또렷하다', () {
    const light = AppTokens.light, dark = AppTokens.dark;
    expect(light.mapEdge, light.hairline);
    expect(_contrast(dark.hairline, dark.paper), lessThan(1.3));
    expect(_contrast(dark.mapEdge, dark.paper), inInclusiveRange(1.6, 1.8));
    expect(_contrast(dark.mapEdge, dark.land), greaterThanOrEqualTo(2));
  });

  testWidgets('칩은 고르거나 풀어도 크기가 같고, 지도 위의 고르지 않은 칩에는 테가 있다', (tester) async {
    Future<(Size, Border)> chip({required bool selected}) async {
      await _pump(tester, Align(alignment: Alignment.topLeft, child: FilterPill(label: '승차만', selected: selected, elevated: true, onTap: () {})));
      await tester.pumpAndSettle();
      final box = tester.widget<AnimatedContainer>(find.byType(AnimatedContainer)).decoration! as BoxDecoration;
      return (tester.getSize(find.byType(AnimatedContainer)), box.border! as Border);
    }

    final (plain, edge) = await chip(selected: false);
    expect(edge.top.color, AppTokens.light.mapEdge);
    final (picked, _) = await chip(selected: true);
    expect(picked, plain);
  });

  for (final year in const [1872, 1999, 2026]) {
    testWidgets('연도 막대: $year년에도 슬라이더의 폭과 자리가 같다', (tester) async {
      Future<Rect> slider(int year) async {
        await _pump(
          tester,
          Align(alignment: Alignment.topLeft, child: MapYearPanel(year: year, first: 1872, last: 2026, onChanged: (_) {})),
          width: 320,
          scale: maxTextScale,
        );
        expect(tester.takeException(), isNull);
        return tester.getRect(find.byType(Slider));
      }

      expect(await slider(year), await slider(1900));
    });
  }

  for (final scale in const [1.0, maxTextScale]) {
    testWidgets('노선 고르기: 기호의 너비가 달라도 이름의 왼쪽 끝이 같다 (x$scale)', (tester) async {
      const looks = {
        'wide': (mark: RouteMark(owner: 'wide', code: 'WIDE'), hue: 0xFF0067C0),
        'code': (mark: RouteMark(owner: 'code', code: 'A'), hue: 0xFF0067C0),
        'none': (mark: null, hue: null),
      };
      await _pump(
        tester,
        LinePicker(
          at: const Offset(160, 200),
          lines: [for (final id in looks.keys) TappedLine(lineId: id, kind: TappedLineKind.current)],
          names: const {'wide': '넓은선', 'code': '기호선', 'none': '없는선'},
          looks: looks,
          onPick: (_) {},
          onInfo: (_) {},
        ),
        scale: scale,
      );
      expect(tester.takeException(), isNull);
      expect({for (final name in ['넓은선', '기호선', '없는선']) tester.getTopLeft(findShown(name)).dx}, hasLength(1));
      for (final slot in find.byType(LineMarkSlot).evaluate()) {
        expect((slot.renderObject! as RenderBox).size.width, LineMarkSlot.width);
      }
    });
  }

  testWidgets('출발 줄도 도착 줄처럼 긴 이름을 두 줄로 적고, 짧은 이름이면 두 줄의 화살표가 같은 자리다', (tester) async {
    const long = 'Shimonoseki Kokusai Terminal Mae';
    await _pump(
      tester,
      Column(
        children: [
          JourneyPickRow(key: const ValueKey('from'), label: '출발', value: long, placeholder: '선택', onTap: () {}),
          JourneyPickRow(key: const ValueKey('to'), label: '도착', value: '도쿄', placeholder: '선택', onTap: () {}, option: const Text('왕복')),
        ],
      ),
      width: 320,
      scale: maxTextScale,
    );
    expect(tester.takeException(), isNull);
    final line = tester.getSize(findShown('도쿄')).height;
    expect(tester.getSize(findShown(long)).height, closeTo(line * 2, 2));
    double arrow(String key) => tester.getCenter(find.descendant(of: find.byKey(ValueKey(key)), matching: find.byIcon(Icons.chevron_right))).dx;
    expect(arrow('from'), arrow('to'));
  });
}
