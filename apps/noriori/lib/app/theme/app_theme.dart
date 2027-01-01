import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'tokens.dart';

/// 한글과 라틴 글자는 앱에 넣은 글꼴로 그린다. 일본어 한자는 기기 글꼴로 내려간다.
const appFontFamily = 'Pretendard';

/// 글꼴은 SIL OFL이라 배포물에 라이선스를 함께 넣어야 한다.
void registerFontLicense() => LicenseRegistry.addLicense(() async* {
      final text = await rootBundle.loadString('assets/fonts/LICENSE-Pretendard.txt');
      yield LicenseEntryWithLineBreaks(const [appFontFamily], text);
      // 지도의 역 이름 글리프다. 앱 글꼴은 아니지만 함께 나간다
      final noto = await rootBundle.loadString('assets/fonts/LICENSE-Noto.txt');
      yield LicenseEntryWithLineBreaks(const ['Noto Sans', 'Noto Sans CJK'], noto);
    });

/// 숫자 열은 자리를 맞춘다. 큰 대표 수치에는 쓰지 않는다.
const tabularFigures = [FontFeature.tabularFigures()];

/// 상단바와 아래 내비게이션 막대는 앱 바탕이 비치게 둔다. 값이 없는 화면에서 Android는 위에 회색 띠, 아래에 검은 띠(14 이하)를 남긴다.
SystemUiOverlayStyle overlayStyle(Brightness brightness) {
  final icons = brightness == Brightness.light ? Brightness.dark : Brightness.light;
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarBrightness: brightness,
    statusBarIconBrightness: icons,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: icons,
  );
}

/// 시스템 글자 크기(일반·접근성 단계)를 따르되 이 배율을 넘지 않는다. 화면은 기본 크기를 중심으로 짜고, 이보다 큰 글자만을 위한
/// 배치는 따로 두지 않는다 (사용자 결정 2026-12-22, 1.4에서 낮춤). 넘침 시험은 이 값으로 본다.
const double maxTextScale = 1.2;

/// 글자 배율 상한을 건다. 작게 쓰는 설정은 그대로 둔다(노선 기호만은 기본 높이 아래로 줄지 않는다, `lineMarkHeight`)
Widget withTextScaleCap(BuildContext context, Widget child) {
  final media = MediaQuery.of(context);
  return MediaQuery(data: media.copyWith(textScaler: media.textScaler.clamp(maxScaleFactor: maxTextScale)), child: child);
}

/// 글 단추·테두리 단추·꽉 찬 단추의 가장 작은 크기. 기본값은 글 단추 40에 꽉 찬 단추만 여백이 커서 한 줄의 「취소」와 「저장」 높이가
/// 달랐다. 셋이 같은 값을 쓰고, 글자를 키워도(상한 [maxTextScale]) 한 줄 글은 이 높이를 넘지 않는다
const buttonMinSize = Size(64, 44);

/// 화면마다 AppBar가 있지는 않다. 앱 전체에 한 번 깐다.
Widget withOverlayStyle(BuildContext context, Widget? child) => AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle(Theme.of(context).brightness),
      child: withTextScaleCap(context, child ?? const SizedBox.shrink()),
    );

ThemeData appTheme(Brightness brightness) {
  final t = brightness == Brightness.light ? AppTokens.light : AppTokens.dark;
  // 시드 색으로 만들면 탭과 버튼이 라벤더가 되어 크림색과 어긋난다. 역할을 직접 적는다.
  final scheme = ColorScheme(
    brightness: brightness,
    primary: t.lineRidden,
    onPrimary: t.onAccent,
    primaryContainer: t.lineRiddenSoft,
    onPrimaryContainer: t.text,
    secondary: t.text,
    onSecondary: t.surface,
    secondaryContainer: t.land,
    onSecondaryContainer: t.text,
    error: t.lineClosedRidden,
    onError: t.onAccent,
    surface: t.surface,
    onSurface: t.text,
    onSurfaceVariant: t.textMuted,
    surfaceContainerLowest: t.paper,
    surfaceContainerLow: t.paper,
    surfaceContainer: t.paper,
    surfaceContainerHigh: t.paper,
    surfaceContainerHighest: t.land,
    // 누를 수 있는 테두리(테두리 단추·입력 칸)다. 구분선 색(대비 1.25)은 바탕에 묻혀 단추로 보이지 않아 3:1을 넘는 색을 쓴다
    outline: t.textClosed,
    outlineVariant: t.hairline,
    inverseSurface: t.text,
    onInverseSurface: t.surface,
    inversePrimary: t.lineRiddenSoft,
    surfaceTint: Colors.transparent,
  );
  final base = ThemeData(
    brightness: brightness,
    colorScheme: scheme,
    fontFamily: appFontFamily,
  ).textTheme;
  TextStyle size(TextStyle? style, double px, FontWeight weight, Color color, [double height = 1.3]) =>
      style!.copyWith(
        fontSize: px,
        fontWeight: weight,
        color: color,
        height: height,
        letterSpacing: 0,
      );
  // 굵기 3단계, 크기 5단계 (시안 0번)
  final text = base.copyWith(
    displayMedium: size(base.displayMedium, 52, FontWeight.w700, t.text, 1.05),
    displaySmall: size(base.displaySmall, 40, FontWeight.w700, t.text, 1.1),
    headlineMedium: size(base.headlineMedium, 28, FontWeight.w700, t.text),
    titleLarge: size(base.titleLarge, 20, FontWeight.w700, t.text, 1.25),
    titleMedium: size(base.titleMedium, 16, FontWeight.w500, t.text),
    titleSmall: size(base.titleSmall, 14, FontWeight.w700, t.text),
    bodyLarge: size(base.bodyLarge, 16, FontWeight.w400, t.text),
    bodyMedium: size(base.bodyMedium, 14, FontWeight.w400, t.text),
    bodySmall: size(base.bodySmall, 12, FontWeight.w400, t.textMuted),
    labelLarge: size(base.labelLarge, 15, FontWeight.w700, t.text),
    labelMedium: size(base.labelMedium, 13, FontWeight.w500, t.textMuted),
    labelSmall: size(base.labelSmall, 11, FontWeight.w400, t.textMuted),
  );
  return ThemeData(
    brightness: brightness,
    colorScheme: scheme,
    fontFamily: appFontFamily,
    textTheme: text,
    scaffoldBackgroundColor: t.surface,
    splashFactory: InkRipple.splashFactory,
    extensions: [t],
    dividerTheme: DividerThemeData(color: t.hairline, thickness: 1, space: 1),
    appBarTheme: AppBarTheme(
      backgroundColor: t.surface,
      foregroundColor: t.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text.titleLarge,
      systemOverlayStyle: overlayStyle(brightness),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: t.lineRidden,
      foregroundColor: t.onAccent,
      shape: const CircleBorder(),
      elevation: 4,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: t.lineRidden,
        foregroundColor: t.onAccent,
        disabledBackgroundColor: t.track,
        disabledForegroundColor: t.textClosed,
        textStyle: text.labelLarge,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
        minimumSize: buttonMinSize,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(minimumSize: buttonMinSize)),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(minimumSize: buttonMinSize)),
    // 꺼진 스위치의 테와 손잡이는 outline과 같은 흐린 글자색(textClosed)이다. 구분선 색(outlineVariant)은 종이 바탕에 묻혀 스위치가 없는 듯 보인다.
    // 막힌 스위치와 켜진 스위치는 기본 규칙(null) 그대로다
    switchTheme: SwitchThemeData(
      thumbColor: _switchOff(t.textClosed),
      trackOutlineColor: _switchOff(t.textClosed),
    ),
    // 파랑은 탄 구간과 기록 동작에만 쓴다 (DESIGN §7.1). 해를 고르는 막대는 먹색이다
    sliderTheme: SliderThemeData(
      activeTrackColor: t.text,
      inactiveTrackColor: t.track,
      thumbColor: t.text,
      overlayColor: t.text.withValues(alpha: .12),
      activeTickMarkColor: t.surface.withValues(alpha: .5),
      inactiveTickMarkColor: t.textClosed,
    ),
    // 돌림 표시는 바탕 고리 없이 그대로 둔다
    progressIndicatorTheme: ProgressIndicatorThemeData(color: t.lineRidden, linearTrackColor: t.track),
    dialogTheme: DialogThemeData(backgroundColor: t.paper),
    // 손잡이를 둔 시트는 지도 첫 화면의 이어서 타기 시트와 같은 손잡이다
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: t.paper, dragHandleColor: t.track, dragHandleSize: const Size(36, 4)),
    listTileTheme: ListTileThemeData(
      titleTextStyle: text.titleMedium,
      subtitleTextStyle: text.bodySmall,
      leadingAndTrailingTextStyle: text.labelMedium?.copyWith(fontFeatures: tabularFigures),
      contentPadding: const EdgeInsets.symmetric(horizontal: 24),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: t.text,
      contentTextStyle: text.bodyMedium?.copyWith(color: t.surface),
      actionTextColor: t.lineRiddenSoft,
    ),
  );
}

/// 누를 수 있고 꺼진 스위치에만 [color]를 준다.
WidgetStateProperty<Color?> _switchOff(Color color) => WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.selected) || states.contains(WidgetState.disabled) ? null : color,
    );

extension AppThemeTokens on BuildContext {
  AppTokens get tokens => Theme.of(this).extension<AppTokens>()!;
}
