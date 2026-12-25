import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app/bootstrap.dart';
import 'app/phone_portrait.dart';
import 'app/session_providers.dart';
import 'app/start_gate.dart';
import 'app/theme/app_theme.dart';
import 'app/widgets/load_error.dart';
import 'features/record/ui/emblem_art.dart';
import 'i18n/strings.g.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerFontLicense();
  registerEmblemLicense();
  // 노선 기호 벡터 묶음은 첫 화면을 기다리게 하지 않고 뒤에서 읽어 둔다
  unawaited(EmblemArts.instance.load());
  // 저장한 언어(거울 파일)가 있으면 첫 화면(「준비하는 중」)부터 그 언어다. 없으면(처음 켬) 기기 언어다
  final dispatcher = WidgetsBinding.instance.platformDispatcher;
  final (language, savedTheme) = await (readLanguageMirror(), readThemeMirror()).wait;
  LocaleSettings.setLocaleSync(language ?? deviceLanguage(dispatcher.locale.languageCode));
  // 테마도 같다. 시스템 막대도 첫 그림 전에 정해 회색·검은 띠가 비치지 않게 한다
  final theme = savedTheme ?? ThemeChoice.system;
  if (defaultTargetPlatform == TargetPlatform.android) {
    // Android 15부터는 늘 이 모드다. 10~14도 화면을 막대 뒤까지 그려 같은 모습으로 둔다
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  }
  SystemChrome.setSystemUIOverlayStyle(overlayStyle(switch (theme) {
    ThemeChoice.light => Brightness.light,
    ThemeChoice.dark => Brightness.dark,
    ThemeChoice.system => dispatcher.platformBrightness,
  }));
  // 한국어는 복수형이 없다. 해석기를 주지 않으면 복수 문구마다 로그가 찍힌다
  LocaleSettings.setPluralResolverSync(
    language: 'ko',
    cardinalResolver: (n, {zero, one, two, few, many, other}) => other!,
    ordinalResolver: (n, {zero, one, two, few, many, other}) => other!,
  );
  // 릴리스에서 빌드 실패 자리는 빨간 화면·예외 글 대신 조용한 대체 화면이다. 개발 중에는 Flutter 기본 화면 그대로다
  if (kReleaseMode) ErrorWidget.builder = (details) => const WidgetErrorFallback();
  runApp(TranslationProvider(child: PhonePortrait(child: StartGate(start: startApp, theme: theme))));
}
