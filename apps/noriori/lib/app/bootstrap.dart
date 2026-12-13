import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import '../features/data/platform/channel_backup_folder.dart';
import '../i18n/strings.g.dart';
import 'bundle_pack_assets.dart';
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
  final support = await getApplicationSupportDirectory();
  final info = await PackageInfo.fromPlatform();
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
      final network = Network(await NetworkReader(db).read());
      final language = await readLanguage(SettingStore(db)) ?? LocaleSettings.currentLocale;
      LocaleSettings.setLocaleSync(language);
      world = PackWorld(
        network: network,
        // 쓰는 것은 지금 언어 1벌이다. 나머지는 언어를 바꿀 때 읽는다 (NameBooks.ensure)
        books: {language: await PackReader(db, languages: nameLanguages(language)).nameBook()},
        language: language,
        options: await readDisplayOptions(SettingStore(db)),
        theme: await readThemeChoice(SettingStore(db)),
        mapStyle: await readMapStyleChoice(SettingStore(db)),
      );
      return RideInterpreter(network);
    },
    now: () => DateTime.now().millisecondsSinceEpoch,
  ).run(restoring: restoring);
  return AppStart(outcome, world);
}
