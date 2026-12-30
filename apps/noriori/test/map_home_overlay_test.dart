import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/theme/tokens.dart';
import 'package:noriori/app/widgets/pills.dart';
import 'package:noriori/features/data/controller/backup_controller.dart';
import 'package:noriori/features/data/ui/backup_notice_bar.dart';
import 'package:noriori/features/map/map_style.dart';
import 'package:noriori/features/map/ui/map_home_panels.dart';
import 'package:noriori/i18n/strings.g.dart';

/// 지도 첫 화면 위에 뜨는 것들(상태 표시줄 띠, 필터 칩 이름, 도도부현 범례) (14회차)
Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  AppLocale locale = AppLocale.ko,
  Brightness brightness = Brightness.light,
  double width = 360,
  double scale = 1.0,
  EdgeInsets padding = EdgeInsets.zero,
}) async {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  LocaleSettings.setLocaleSync(locale);
  addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
  await tester.pumpWidget(
    TranslationProvider(
      child: MaterialApp(
        theme: appTheme(brightness),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale), padding: padding),
          child: child!,
        ),
        home: Scaffold(body: child),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  group('상태 표시줄 띠', () {
    for (final (name, brightness, tokens) in [
      ('라이트', Brightness.light, AppTokens.light),
      ('다크', Brightness.dark, AppTokens.dark),
    ]) {
      testWidgets('$name: 안전 여백 + 12 높이로 땅색을 위에서 아래로 흐리게 하고 손길을 막지 않는다', (tester) async {
        var tapped = 0;
        await _pump(
          tester,
          Stack(
            fit: StackFit.expand,
            children: [
              GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => tapped++),
              const MapTopScrim(),
            ],
          ),
          brightness: brightness,
          padding: const EdgeInsets.only(top: 47),
        );
        final scrim = find.byType(MapTopScrim);
        expect(scrim, findsOneWidget);
        expect(tester.getRect(scrim).top, 0);
        expect(tester.getSize(scrim), const Size(360, 47 + 12.0));
        expect(find.descendant(of: scrim, matching: find.byType(IgnorePointer)), findsOneWidget);
        final box = tester.widget<DecoratedBox>(find.descendant(of: scrim, matching: find.byType(DecoratedBox)));
        final gradient = (box.decoration as BoxDecoration).gradient! as LinearGradient;
        expect(gradient.begin, Alignment.topCenter);
        expect(gradient.end, Alignment.bottomCenter);
        expect(gradient.colors, [tokens.land.withValues(alpha: 0.9), tokens.land.withValues(alpha: 0)]);
        // 띠 위를 눌러도 아래 지도가 받는다
        await tester.tapAt(const Offset(180, 20));
        expect(tapped, 1);
      });
    }
  });

  group('필터 칩', () {
    test('지도 칩은 짧은 이름(map.chip.*)을 쓰고 범례 시트는 긴 이름 그대로다', () {
      final source = File('lib/features/map/ui/map_home_panels.dart').readAsStringSync();
      for (final key in ['ridden', 'closed', 'names', 'heat', 'year']) {
        expect(source, contains('label: t.chip.$key,'), reason: key);
      }
      for (final old in ['label: t.closed', 'label: t.names', 'label: t.heat', 'label: t.year']) {
        expect(source, isNot(contains(old)), reason: old);
      }
      expect(source, contains('clip: Clip.none'));
      final legend = File('lib/features/map/ui/map_legend_sheet.dart').readAsStringSync();
      expect(legend, isNot(contains('.chip.')));
    });

    test('세 언어 짧은 이름', () {
      String names(AppLocale locale) {
        final chip = locale.buildSync().map.chip;
        return [chip.ridden, chip.closed, chip.names, chip.heat, chip.year].join('/');
      }

      expect(names(AppLocale.ko), '승차만/폐선/역 이름/도도부현/연도');
      expect(names(AppLocale.en), 'Ridden/Closed/Names/Prefs/Year');
      expect(names(AppLocale.ja), '乗車のみ/廃線/駅名/都道府県/年');
    });

    for (final locale in AppLocale.values) {
      for (final (width, scale) in [(320.0, maxTextScale), (360.0, 1.0)]) {
        testWidgets('${locale.languageCode} 폭 $width 글자 $scale배: 칩 이름이 말줄임 없이 다 보인다', (tester) async {
          await _pump(
            tester,
            Builder(builder: (context) {
              final chip = context.t.map.chip;
              return Align(
                alignment: Alignment.topCenter,
                child: FilterPillRow(
                  left: 0,
                  clip: Clip.none,
                  pills: [
                    for (final label in [chip.ridden, chip.closed, chip.names, chip.heat, chip.year])
                      FilterPill(label: label, selected: false, elevated: true, onTap: () {}),
                  ],
                ),
              );
            }),
            locale: locale,
            width: width,
            scale: scale,
          );
          expect(tester.takeException(), isNull);
          final chip = locale.buildSync().map.chip;
          for (final label in [chip.ridden, chip.closed, chip.names, chip.heat, chip.year]) {
            final paragraph = tester.renderObject<RenderParagraph>(find.text(label));
            expect(paragraph.didExceedMaxLines, isFalse, reason: label);
          }
        });
      }
    }
  });

  group('백업 안내', () {
    for (final width in [320.0, 390.0]) {
      testWidgets('폭 $width: 위 카드와 카드 사이의 틈만큼 떨어지고, 안내가 없으면 자리가 없다', (tester) async {
        Future<void> pump(BackupNotice? notice) => _pump(
              tester,
              ProviderScope(
                key: ValueKey(notice),
                overrides: [backupNoticeProvider.overrideWithValue(notice)],
                child: const Align(
                  alignment: Alignment.topLeft,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [MapHeatLegend(), MapHeatLegend(), BackupNoticeBar()],
                  ),
                ),
              ),
              width: width,
            );
        Rect card(Finder of, Type surface) => tester.getRect(find.descendant(of: of, matching: find.byType(surface)).first);
        await pump(BackupNotice.noFolder);
        final first = card(find.byType(MapHeatLegend).first, DecoratedBox);
        final second = card(find.byType(MapHeatLegend).last, DecoratedBox);
        final gap = second.top - first.bottom;
        expect(gap, greaterThan(0));
        expect(card(find.byType(BackupNoticeBar), Material).top - second.bottom, gap);
        await pump(null);
        expect(tester.getSize(find.byType(BackupNoticeBar)).height, 0);
      });
    }
  });

  group('연도 막대', () {
    for (final (year, first, last, shown) in const [
      (2026, 2026, 2026, 2026), // 수록 기준일의 해가 올해다
      (2026, 1950, 2024, 2024), // 기기의 날짜가 뒤로 갔다
      (1940, 1950, 2026, 1950),
      (2026, 2027, 2026, 2027),
    ]) {
      testWidgets('$first~$last에서 $year: 범위 안의 해를 보이고 던지지 않는다', (tester) async {
        await _pump(tester, MapYearPanel(year: year, first: first, last: last, onChanged: (_) {}));
        expect(tester.takeException(), isNull);
        final slider = tester.widget<Slider>(find.byType(Slider));
        expect(slider.value, shown);
        expect(slider.onChanged == null, last <= first, reason: '고를 해가 하나면 움직이지 않는다');
        expect(find.text(AppLocale.ko.buildSync().stats.yearLabel(year: shown)), findsOneWidget);
      });
    }
  });

  group('도도부현 범례', () {
    for (final scale in const [1.0, maxTextScale]) {
      testWidgets('좁은 자리(글자 $scale배)에서는 줄째 줄어 넘치지 않는다', (tester) async {
        await _pump(tester, MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: const Center(child: SizedBox(width: 130, child: MapHeatLegend())),
        ));
        expect(tester.takeException(), isNull);
        expect(tester.getSize(find.byType(MapHeatLegend)).width, lessThanOrEqualTo(130));
      });
    }

    for (final (name, brightness, tokens) in [
      ('라이트', Brightness.light, AppTokens.light),
      ('다크', Brightness.dark, AppTokens.dark),
    ]) {
      testWidgets('$name: 단계 칸은 24×10이고 0.5 구분선 테를 두른다', (tester) async {
        await _pump(tester, const Align(alignment: Alignment.topLeft, child: MapHeatLegend()), brightness: brightness);
        expect(MapHeatLegend.swatch, const Size(24, 10));
        final swatches = find.descendant(
          of: find.byType(MapHeatLegend),
          matching: find.byWidgetPredicate((widget) =>
              widget is DecoratedBox &&
              widget.decoration is BoxDecoration &&
              (widget.decoration as BoxDecoration).color?.toARGB32() != null &&
              (widget.decoration as BoxDecoration).border == Border.all(color: tokens.hairline, width: 0.5)),
        );
        expect(swatches, findsNWidgets(heatLevels.length));
        for (final element in swatches.evaluate()) {
          expect(tester.getSize(find.byWidget(element.widget)), const Size(24, 10));
        }
        expect(tester.takeException(), isNull);
      });
    }
  });
}
