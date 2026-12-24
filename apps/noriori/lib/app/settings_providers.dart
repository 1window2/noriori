// 앱 설정: 언어·테마·지도 스타일·표시 설정과 지금 시각·오늘. 설정 표에 남기고 시작 때 읽은 값으로 연다.
// session_providers.dart가 다시 내보낸다.
import 'dart:async';

import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import '../i18n/strings.g.dart';
import 'session_providers.dart' show heldBadgesProvider, nameBooksProvider, plannedAckProvider, sessionProvider;

/// 기기 언어. 세 언어가 아니면 영어다.
AppLocale deviceLanguage(String code) =>
    AppLocale.values.firstWhere((value) => value.languageCode == code, orElse: () => AppLocale.en);

Future<AppLocale?> readLanguage(SettingStore store) async {
  final name = await store.read('language');
  for (final value in AppLocale.values) {
    if (value.languageCode == name) return value;
  }
  return null;
}

/// 시작할 때 정한 언어. 시험에서는 한국어다.
final initialLanguageProvider = Provider<AppLocale>((ref) => AppLocale.ko);

/// 고른 언어를 앱 지원 폴더의 한 줄 파일에도 남긴다. 다음 시작의 첫 화면(「준비하는 중」)이 DB를 열기 전에 그 언어로 뜬다
/// (bootstrap.dart의 writeLanguageMirror). 시험에서는 아무것도 하지 않는다
final languageMirrorProvider = Provider<Future<void> Function(AppLocale language)>((ref) => (_) async {});

/// 고른 테마도 같은 까닭으로 남긴다 (bootstrap.dart의 writeThemeMirror)
final themeMirrorProvider = Provider<Future<void> Function(ThemeChoice theme)>((ref) => (_) async {});

/// 설정의 언어. 고르면 문구와 이름이 그 자리에서 바뀐다.
final languageProvider = NotifierProvider<LanguageController, AppLocale>(LanguageController.new);

class LanguageController extends Notifier<AppLocale> {
  /// 마지막으로 고른 차례. 이름을 읽는 동안 다른 언어를 또 고르면 앞의 것은 버린다.
  int _turn = 0;

  @override
  AppLocale build() => ref.watch(initialLanguageProvider);

  /// 그 언어의 이름을 먼저 읽고 문구와 이름을 한 번에 바꾼다. 문구만 먼저 바뀌어 옛 언어의
  /// 노선·회사 이름이 섞여 보이는 틈이 없다.
  Future<void> set(AppLocale next) async {
    if (!await _show(next)) return;
    await SettingStore(ref.read(sessionProvider).db).write('language', next.languageCode);
    await ref.read(languageMirrorProvider)(next);
  }

  /// 저장된 값으로 맞춘다. 고른 적이 없으면 지금 언어 그대로다 ([reloadSettings])
  Future<void> reload(AppLocale? saved) async {
    if (saved == null || saved == state || !await _show(saved)) return;
    await ref.read(languageMirrorProvider)(saved);
  }

  Future<bool> _show(AppLocale next) async {
    final turn = ++_turn;
    await ref.read(nameBooksProvider.notifier).ensure(next);
    if (turn != _turn || !ref.mounted) return false;
    LocaleSettings.setLocaleSync(next);
    state = next;
    return true;
  }
}

enum ThemeChoice {
  light(ThemeMode.light),
  dark(ThemeMode.dark),
  system(ThemeMode.system);

  const ThemeChoice(this.mode);

  final ThemeMode mode;
}

/// 시작할 때 읽은 테마. 시험에서는 기본값이다.
final initialThemeProvider = Provider<ThemeChoice>((ref) => ThemeChoice.system);

/// 테마는 라이트·다크·시스템 세 가지다 (DESIGN §7.1).
final themeChoiceProvider = NotifierProvider<ThemeController, ThemeChoice>(ThemeController.new);

Future<ThemeChoice> readThemeChoice(SettingStore store) async {
  final name = await store.read('theme');
  return ThemeChoice.values.firstWhere((value) => value.name == name, orElse: () => ThemeChoice.system);
}

class ThemeController extends Notifier<ThemeChoice> {
  @override
  ThemeChoice build() => ref.watch(initialThemeProvider);

  Future<void> set(ThemeChoice next) async {
    state = next;
    await SettingStore(ref.read(sessionProvider).db).write('theme', next.name);
    await ref.read(themeMirrorProvider)(next);
  }

  /// 저장된 값으로 맞춘다 ([reloadSettings])
  Future<void> reload(ThemeChoice saved) async {
    if (saved == state) return;
    state = saved;
    await ref.read(themeMirrorProvider)(saved);
  }
}

/// 지도 스타일. 플레인은 땅·물·도도부현 경계와 철도만, 일반은 거기에 도로·건물·지명을, 지형은 일반에 산 음영·숲·강을 더한다 (DESIGN §7.2).
/// 기본은 플레인이다. 이름이 설정 `map_style`에 그대로 저장되므로 바꾸지 않는다
enum MapStyleChoice { plain, standard, terrain }

/// 시작할 때 읽은 지도 스타일. 시험에서는 기본값이다.
final initialMapStyleProvider = Provider<MapStyleChoice>((ref) => MapStyleChoice.plain);

final mapStyleChoiceProvider = NotifierProvider<MapStyleController, MapStyleChoice>(MapStyleController.new);

/// 저장된 지도 스타일. 없거나 모르는 값이면 플레인이다
Future<MapStyleChoice> readMapStyleChoice(SettingStore store) async {
  final name = await store.read('map_style');
  return MapStyleChoice.values.firstWhere((value) => value.name == name, orElse: () => MapStyleChoice.plain);
}

class MapStyleController extends Notifier<MapStyleChoice> {
  @override
  MapStyleChoice build() => ref.watch(initialMapStyleProvider);

  Future<void> set(MapStyleChoice next) async {
    state = next;
    await SettingStore(ref.read(sessionProvider).db).write('map_style', next.name);
  }

  /// 저장된 값으로 맞춘다 ([reloadSettings])
  void reload(MapStyleChoice saved) => state = saved;
}

/// 시작할 때 읽은 표시 설정. 시험에서는 기본값이다.
final initialDisplayOptionsProvider = Provider<DisplayOptions>((ref) => const DisplayOptions());

/// 폐역·폐선 표시는 지도와 기록 화면이 하나다 (DESIGN §8).
final displayOptionsProvider =
    NotifierProvider<DisplayOptionsController, DisplayOptions>(DisplayOptionsController.new);

Future<DisplayOptions> readDisplayOptions(SettingStore store) async {
  Future<bool> flag(String key) async => await store.read(key) != '0';
  return DisplayOptions(
    showClosed: await flag('show_closed'),
    showArchive: await flag('show_archive'),
    showBranches: await flag('show_branches'),
    carryover: await flag('carryover'),
  );
}

final class DisplayOptionsController extends Notifier<DisplayOptions> {
  @override
  DisplayOptions build() => ref.watch(initialDisplayOptionsProvider);

  Future<void> set(DisplayOptions next) async {
    state = next;
    final store = SettingStore(ref.read(sessionProvider).db);
    await store.write('show_closed', next.showClosed ? '1' : '0');
    await store.write('show_archive', next.showArchive ? '1' : '0');
    await store.write('show_branches', next.showBranches ? '1' : '0');
    await store.write('carryover', next.carryover ? '1' : '0');
  }

  /// 저장된 값으로 맞춘다 ([reloadSettings])
  void reload(DisplayOptions saved) => state = saved;

  Future<void> update({bool? showClosed, bool? showArchive, bool? showBranches, bool? carryover}) => set(
        DisplayOptions(
          showClosed: showClosed ?? state.showClosed,
          showArchive: showArchive ?? state.showArchive,
          showBranches: showBranches ?? state.showBranches,
          carryover: carryover ?? state.carryover,
        ),
      );
}

/// 저장된 설정을 다시 읽어 켜 둔 화면에 바로 적용한다. 설정은 시작할 때 읽은 값을 쥐고 있어, 복원·병합이 설정 표를 채우면
/// 앱을 다시 켜야 언어·테마·표시 설정이 바뀌었다. 새 설정을 더하면 여기에도 넣는다
Future<void> reloadSettings(Ref ref) async {
  final store = SettingStore(ref.read(sessionProvider).db);
  final (language, theme, mapStyle, options) = await (
    readLanguage(store),
    readThemeChoice(store),
    readMapStyleChoice(store),
    readDisplayOptions(store),
  ).wait;
  if (!ref.mounted) return;
  ref.read(mapStyleChoiceProvider.notifier).reload(mapStyle);
  ref.read(displayOptionsProvider.notifier).reload(options);
  // 확인한 예정과 지닌 배지도 설정 표에 있고 병합이 고친다
  ref
    ..invalidate(plannedAckProvider)
    ..invalidate(heldBadgesProvider);
  await ref.read(themeChoiceProvider.notifier).reload(theme);
  if (!ref.mounted) return;
  await ref.read(languageProvider.notifier).reload(language);
}

/// UTC 밀리초. 시험에서 시계를 바꿀 수 있게 둔다.
final nowProvider = Provider<int Function()>(
  (ref) => () => DateTime.now().millisecondsSinceEpoch,
);

/// 앱의 "오늘"은 기기 시간대가 아니라 JST다. 켜 둔 채 자정을 넘기면 다시 계산한다.
final todayProvider = Provider<String>((ref) {
  final now = ref.watch(nowProvider)();
  final midnight = Timer(Duration(milliseconds: millisToNextJstDay(now)), ref.invalidateSelf);
  ref.onDispose(midnight.cancel);
  return jstDate(now);
});

/// 기록의 하루가 바뀌는 시각(JST). 막차가 자정을 넘어도 그 밤의 기록은 전날이다 (DESIGN §8.0).
const rideDayStartHours = 4;

/// 새 기록의 기본 탑승일. JST 04:00에 하루가 바뀐다(00:00~03:59는 전날). 노선별 막차 시각은 쓰지 않는다 (DESIGN §8.0).
/// 역 선택기·운행 계통·한 번에 기록의 기본값만 쓴다. 예정 판정·날짜 대화상자의 「오늘」은 [todayProvider](자정)다.
///
/// 오늘([todayProvider])에서 출발한다: 지금 시각의 JST 날짜가 오늘과 같을 때만 04:00 경계로 하루 당긴다. 오늘을 따로 정한 곳
/// (시험)에서도 기본 탑승일이 그 오늘과 어긋나지 않는다.
final rideDefaultDateProvider = Provider<String>((ref) {
  final today = ref.watch(todayProvider);
  final now = ref.watch(nowProvider)();
  if (jstDate(now) != today) return today;
  final shifted = now - rideDayStartHours * Duration.millisecondsPerHour;
  // 다음 04:00에 다시 계산한다. 자정에는 오늘이 바뀌어 저절로 다시 계산된다
  final next = Timer(Duration(milliseconds: millisToNextJstDay(shifted)), ref.invalidateSelf);
  ref.onDispose(next.cancel);
  return jstDate(shifted);
});
