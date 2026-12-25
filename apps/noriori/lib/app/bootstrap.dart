import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import '../features/data/platform/channel_backup_folder.dart';
import '../i18n/strings.g.dart';
import 'bundle_pack_assets.dart';
import 'journey_fill_runner.dart';
import 'log.dart';
import 'session_providers.dart';

/// 세션 동안 바뀌지 않는, 팩에서 읽은 값 (불변식 4).
final class PackWorld {
  const PackWorld({
    required this.network,
    required this.books,
    this.language = AppLocale.ko,
    this.options = const DisplayOptions(),
    this.theme = ThemeChoice.system,
    this.mapStyle = MapStyleChoice.plain,
  });

  final Network network;

  /// 언어별 이름. 앱은 시작할 때 [language] 1벌만 읽고 나머지는 언어를 바꿀 때 읽는다.
  final Map<AppLocale, NameBook> books;
  final AppLocale language;

  /// 저장된 표시 설정과 테마, 지도 스타일.
  final DisplayOptions options;
  final ThemeChoice theme;
  final MapStyleChoice mapStyle;
}

final class AppStart {
  const AppStart(this.outcome, this.world);

  final StartOutcome outcome;

  /// [StartReady]일 때만 있다.
  final PackWorld? world;
}

/// 앱 지원 폴더와 빌드 번호를 모아 콜드 스타트를 돌린다.
///
/// [restoring]이면 격리 파일을 둔 채 복원 전용 화면이 쓸 세션을 연다.
Future<AppStart> startApp({bool restoring = false}) async {
  // core가 조용히 끝내던 한도(이어 그리기 반복, 단순 경로 개수)에 닿으면 남긴다
  LimitWatch.onHit = (what) => logFailure('한도에 닿음', what);
  // 서로 기다릴 까닭이 없는 플랫폼 호출은 함께 묻는다 (13회차 콜드 스타트)
  final (support, info) = await (getApplicationSupportDirectory(), PackageInfo.fromPlatform()).wait;
  final paths = StorePaths(Directory(support.path));
  await const ChannelBackupFolder().excludeFromOsBackup([
    for (final folder in paths.outsideOsBackup) folder.path,
  ]);
  PackWorld? world;
  final outcome = await ColdStart(
    paths: paths,
    assets: const BundlePackAssets(),
    appBuild: int.parse(info.buildNumber),
    interpreter: (db) async {
      // 언어를 먼저 읽고(이름 책이 그 언어다), 서로 기다리지 않는 나머지는 함께 읽는다 (13회차 콜드 스타트)
      final settings = SettingStore(db);
      final language = await readLanguage(settings) ?? LocaleSettings.currentLocale;
      LocaleSettings.setLocaleSync(language);
      final (data, book, options, theme, mapStyle, _) = await (
        NetworkReader(db).read(),
        // 쓰는 것은 지금 언어 1벌이다. 나머지는 언어를 바꿀 때 읽는다 (NameBooks.ensure)
        PackReader(db, languages: nameLanguages(language)).nameBook(),
        readDisplayOptions(settings),
        readThemeChoice(settings),
        readMapStyleChoice(settings),
        // 다음 시작의 첫 화면을 이 언어로 띄운다. 거울 파일이 DB와 어긋났으면(백업 복원 등) 여기서 맞춘다
        syncLanguageMirror(support, language),
      ).wait;
      await syncThemeMirror(support, theme);
      final network = Network(data);
      world = PackWorld(
        network: network,
        books: {language: book},
        language: language,
        options: options,
        theme: theme,
        mapStyle: mapStyle,
      );
      return RideInterpreter(network);
    },
    now: () => DateTime.now().millisecondsSinceEpoch,
  ).run(restoring: restoring);
  // 세션이 준비되면 옛 한 번에 기록 묶음을 한 번 채운다. 실패해도 시작을 막지 않는다
  if ((outcome, world) case (StartReady(:final session), final PackWorld ready?)) {
    await runJourneyFill(session.records, ready.network);
  }
  return AppStart(outcome, world);
}

/// 저장한 언어·테마의 거울 파일 이름. 앱 지원 폴더에 값 한 줄씩만 둔다
const _languageMirror = 'language';
const _themeMirror = 'theme';

/// 언어 거울 파일을 읽는다. 없거나 못 읽거나 모르는 언어면 null이다. `main`이 [runApp] 전에 읽어 시작 화면부터 그 언어로 띄운다
Future<AppLocale?> readLanguageMirror([Directory? support]) async {
  final code = await _readMirror(_languageMirror, support);
  return AppLocale.values.where((value) => value.languageCode == code).firstOrNull;
}

/// 언어를 고를 때 거울 파일에 쓴다. 못 써도 언어 설정(DB)은 그대로라 다음 시작의 첫 화면만 기기 언어로 뜬다
Future<void> writeLanguageMirror(AppLocale language, [Directory? support]) => _writeMirror(_languageMirror, language.languageCode, support);

/// 거울 파일이 [language]와 다르면 맞춘다.
Future<void> syncLanguageMirror(Directory support, AppLocale language) async {
  if (await readLanguageMirror(support) != language) await writeLanguageMirror(language, support);
}

/// 테마 거울 파일. 언어와 같은 까닭이다: DB를 열기 전의 시작 화면이 고른 테마와 달리 밝게 번쩍이지 않는다
Future<ThemeChoice?> readThemeMirror([Directory? support]) async {
  final name = await _readMirror(_themeMirror, support);
  return ThemeChoice.values.where((value) => value.name == name).firstOrNull;
}

Future<void> writeThemeMirror(ThemeChoice theme, [Directory? support]) => _writeMirror(_themeMirror, theme.name, support);

Future<void> syncThemeMirror(Directory support, ThemeChoice theme) async {
  if (await readThemeMirror(support) != theme) await writeThemeMirror(theme, support);
}

Future<String?> _readMirror(String name, Directory? support) async {
  try {
    final folder = support ?? await getApplicationSupportDirectory();
    final file = File('${folder.path}/$name');
    return await file.exists() ? (await file.readAsString()).trim() : null;
  } on Object catch (error) {
    logFailure('거울 파일을 읽지 못함 ($name)', error);
    return null;
  }
}

Future<void> _writeMirror(String name, String value, Directory? support) async {
  try {
    final folder = support ?? await getApplicationSupportDirectory();
    await File('${folder.path}/$name').writeAsString(value, flush: true);
  } on Object catch (error) {
    logFailure('거울 파일을 쓰지 못함 ($name)', error);
  }
}

/// 시작이 멈춘 화면의 기록 파일 내보내기 (ARCHITECTURE §3.6 S9). 세션 없이 `user.sqlite`(+`-wal`)의 사본을 읽어 백업 JSON을
/// 만든다. 머리말의 판은 앱 자산의 판이다(복원은 판을 보지 않는다). [noSpace]이면 사본 없이 원본 파일을 넘긴다.
Future<RescueFile?> rescueApp({required bool noSpace}) async {
  final support = await getApplicationSupportDirectory();
  final info = await PackageInfo.fromPlatform();
  var edition = '';
  try {
    edition = PackManifest.parse(await const BundlePackAssets().manifestText()).edition;
  } on Object catch (error) {
    logFailure('앱 자산의 판을 읽지 못함', error);
  }
  return rescueExport(
    paths: StorePaths(Directory(support.path)),
    edition: edition,
    appBuild: int.tryParse(info.buildNumber) ?? 0,
    now: DateTime.now().millisecondsSinceEpoch,
    noSpace: noSpace,
  );
}
