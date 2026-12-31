import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:go_router/go_router.dart';
import 'package:noriori_store/noriori_store.dart';

import '../features/data/controller/backup_controller.dart';
import '../features/data/ui/blocked_start_screen.dart';
import '../features/data/ui/restore_screen.dart';
import '../i18n/strings.g.dart';
import 'bootstrap.dart';
import 'day_on_resume.dart';
import 'debug_open.dart';
import 'file_share.dart';
import 'log.dart';
import 'session_providers.dart';
import 'theme/app_theme.dart';
import 'router.dart';
import 'widgets/notice_snack.dart';

/// 시작 결과가 나온 뒤에야 앱 본체를 만든다. 그래서 본체는 항상 고른 팩이 있는 상태다.
class StartGate extends StatefulWidget {
  const StartGate({
    super.key,
    required this.start,
    this.theme = ThemeChoice.system,
    this.share = const OsFileShare(),
    this.rescue = rescueApp,
  });

  final Future<AppStart> Function({bool restoring}) start;

  /// 저장된 테마(거울 파일). 세션이 열리기 전의 화면이 이것을 따른다.
  final ThemeChoice theme;

  /// 막힌 시작 화면의 기록 파일 내보내기가 쓰는 공유. 시험이 바꿔 끼운다.
  final FileShare share;

  /// 세션 없이 기록 파일을 만든다 (ARCHITECTURE §3.6 S9).
  final Future<RescueFile?> Function({required bool noSpace}) rescue;

  @override
  State<StartGate> createState() => _StartGateState();
}

class _StartGateState extends State<StartGate> {
  late Future<AppStart> _start = _run();

  /// 복원 전용 화면을 닫기 전이다.
  bool _restoring = false;

  /// 시작 화면(준비하는 중·막힘)의 테마. 앱 본체에서 고친 것도 따라간다: 새 데이터를 적용하며 다시 시작할 때 이 화면이 또 뜬다.
  late ThemeChoice _theme = widget.theme;

  /// 복원 전용 화면을 닫을 때의 값. 복원하며 들어온 설정이 담긴다. 다시 시작하면 비운다.
  PackWorld? _restored;

  /// 화면이 듣기 전에 끝난 실패가 「처리 안 된 오류」로 새지 않게 한다. 결과는 [FutureBuilder]가 받는다.
  Future<AppStart> _run({bool restoring = false}) => widget.start(restoring: restoring).then((start) {
        if (start.world case final world?) _theme = world.theme;
        return start;
      })
        ..ignore();

  Future<void> _themePicked(ThemeChoice theme) {
    _theme = theme;
    return writeThemeMirror(theme);
  }

  Widget _bare(Widget child) => _Bare(themeMode: _theme.mode, child: child);

  void _again({bool restoring = false}) => setState(() {
        _restarting = false;
        _restoring = restoring;
        _restored = null;
        _start = _run(restoring: restoring);
      });

  /// 세션을 닫고 다시 시작하는 중이다. 「지금 적용」을 거듭 눌러도 시작은 한 번이다: 두 번 돌면 같은 기록 파일과 팩 폴더를 함께 연다.
  bool _restarting = false;

  /// 받은 데이터를 지금 적용한다: 세션 앱을 내리고 도는 백업·정리가 끝나면([AppSession.close]) 세션을 닫은 뒤 처음부터 시작한다.
  /// 새 시작이 높은 판을 고른다.
  Future<void> _restart(AppSession session) async {
    if (_restarting) return;
    _restarting = true;
    setState(() {
      _restoring = false;
      _start = Completer<AppStart>().future;
    });
    await WidgetsBinding.instance.endOfFrame;
    try {
      await session.close();
    } on Object catch (error) {
      logFailure('세션 닫기 실패', error);
    }
    if (mounted) _again();
  }

  /// 복원 전용 화면을 닫고 앱 본체를 연다. 격리 사본을 닫지 못해도(공간 부족) 막지 않는다: 남은 사본은 다음 시작이 다시 묻는다.
  void _restoredWith(AppSession session, PackWorld world) {
    try {
      session.closeQuarantine();
    } on Object catch (error) {
      logFailure('격리 사본 닫기 실패', error);
    }
    setState(() {
      _restoring = false;
      _restored = world;
    });
  }

  /// 기록 파일을 만들어 공유한다. 화면은 결과에 맞는 알림을 띄운다.
  Future<RescueShown> _rescue({required bool noSpace}) async {
    final file = await widget.rescue(noSpace: noSpace);
    switch (file) {
      case null:
        return RescueShown.none;
      case RescueBackup(:final name, :final bytes):
        await widget.share.share(name, bytes);
        return RescueShown.exported;
      case RescueDatabase(:final name, :final bytes):
        await widget.share.share(name, bytes);
        return RescueShown.raw;
      case RescueOriginal(:final files):
        await widget.share.shareFiles(files);
        return RescueShown.raw;
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: _start,
        builder: (context, snapshot) => switch (snapshot) {
          AsyncSnapshot(connectionState: ConnectionState.waiting) => _bare(const _Splash()),
          AsyncSnapshot(hasError: true, :final error) => _bare(
              BlockedStartScreen.retry(
                reason: '$error',
                code: startCode(null),
                onAction: _again,
                onRescue: () => _rescue(noSpace: false),
              ),
            ),
          AsyncSnapshot(data: AppStart(outcome: StartReady(:final session), :final world?)) =>
            _restoring
                ? _RestoreApp(
                    session: session,
                    world: world,
                    onTheme: _themePicked,
                    onFinish: (world) => _restoredWith(session, world),
                  )
                : _SessionApp(
                    session: session,
                    world: _restored ?? world,
                    onTheme: _themePicked,
                    onRestart: () => _restart(session),
                  ),
          AsyncSnapshot(data: AppStart(outcome: StartNeedsAppUpdate())) =>
            _bare(BlockedStartScreen.update(onRescue: () => _rescue(noSpace: false))),
          AsyncSnapshot(data: AppStart(outcome: StartRetryLater(:final reason, :final stage, noSpace: true))) => _bare(
              BlockedStartScreen.noSpace(
                reason: reason,
                code: startCode(stage),
                onAction: _again,
                onRescue: () => _rescue(noSpace: true),
              ),
            ),
          AsyncSnapshot(data: AppStart(outcome: StartRetryLater(:final reason, :final stage))) => _bare(
              BlockedStartScreen.retry(
                reason: reason,
                code: startCode(stage),
                onAction: _again,
                onRescue: () => _rescue(noSpace: false),
              ),
            ),
          AsyncSnapshot(data: AppStart(outcome: StartRestoreOnly())) => _bare(
              BlockedStartScreen.restoreOnly(onAction: () => _again(restoring: true)),
            ),
          _ => _bare(const _Splash()),
        },
      );
}

/// 시작이 멈춘 자리의 분류 코드. 화면은 예외 원문 대신 이것을 앞에 둔다.
///
/// 번호는 시작 차례다(ARCHITECTURE §3.6). 9는 분류하지 못한 예외다: 팩은 읽히지만 앱이 기대한 꼴이 아닐 때처럼
/// 손상도 공간 부족도 아닌 오류가 세션을 여는 중에 그대로 올라온 것이다.
String startCode(StartStage? stage) => switch (stage) {
      StartStage.userFile => 'S1',
      StartStage.migration => 'S2',
      StartStage.pack => 'S3',
      StartStage.session => 'S4',
      StartStage.unclassified || null => 'S9',
    };

List<Override> _overrides(
  AppSession session,
  PackWorld world, {
  required Future<void> Function(ThemeChoice theme) onTheme,
  void Function()? restart,
}) =>
    [
      if (restart != null) restartProvider.overrideWithValue(restart),
      sessionProvider.overrideWithValue(session),
      networkProvider.overrideWithValue(world.network),
      initialNameBooksProvider.overrideWithValue(world.books),
      initialLanguageProvider.overrideWithValue(world.language),
      languageMirrorProvider.overrideWithValue(writeLanguageMirror),
      themeMirrorProvider.overrideWithValue(onTheme),
      editionProvider.overrideWithValue(session.pack.edition),
      railTilesProvider.overrideWithValue(session.pack.railTiles),
      osmTilesProvider.overrideWithValue(session.pack.osmRailTiles),
      baseTilesProvider.overrideWithValue(session.pack.baseTiles),
      glyphsProvider.overrideWithValue(session.pack.glyphs),
      initialDisplayOptionsProvider.overrideWithValue(world.options),
      initialThemeProvider.overrideWithValue(world.theme),
      initialMapStyleProvider.overrideWithValue(world.mapStyle),
      packFactsProvider.overrideWith((ref) async {
        final summary = await PackReader(session.db).summary();
        return PackFacts(stations: summary.stations, lines: summary.lines);
      }),
    ];

/// 복원 전용 화면. 닫기 전에는 탭이 없어 빈 DB로 넘어가지 않는다.
class _RestoreApp extends StatelessWidget {
  const _RestoreApp({required this.session, required this.world, required this.onTheme, required this.onFinish});

  final AppSession session;
  final PackWorld world;
  final Future<void> Function(ThemeChoice theme) onTheme;

  /// 닫는다. 복원하며 바뀐 설정을 담은 값을 넘겨 앱 본체가 그대로 연다.
  final ValueChanged<PackWorld> onFinish;

  @override
  Widget build(BuildContext context) => ProviderScope(
        overrides: _overrides(session, world, onTheme: onTheme),
        child: Consumer(
          builder: (context, ref, _) => _Bare(
            themeMode: ref.watch(themeChoiceProvider).mode,
            child: RestoreScreen(
              onFinish: () => onFinish(
                PackWorld(
                  network: world.network,
                  books: ref.read(nameBooksProvider),
                  language: ref.read(languageProvider),
                  options: ref.read(displayOptionsProvider),
                  theme: ref.read(themeChoiceProvider),
                  mapStyle: ref.read(mapStyleChoiceProvider),
                ),
              ),
            ),
          ),
        ),
      );
}

/// 세션 앱 밖의 화면(준비하는 중·막힘·복원 전용)을 띄우는 앱. 테마와 시스템 막대 색은 앱 본체와 같다.
class _Bare extends StatelessWidget {
  const _Bare({required this.themeMode, required this.child});

  final ThemeMode themeMode;
  final Widget child;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: context.t.app.name,
        theme: appTheme(Brightness.light),
        darkTheme: appTheme(Brightness.dark),
        themeMode: themeMode,
        locale: TranslationProvider.of(context).flutterLocale,
        supportedLocales: AppLocaleUtils.supportedLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: withOverlayStyle,
        navigatorObservers: [NoticeCloser()],
        home: child,
      );
}

class _Splash extends StatelessWidget {
  const _Splash();

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 16,
            children: [
              const CircularProgressIndicator(),
              Text(context.t.start.loading),
            ],
          ),
        ),
      );
}

/// 한 세션의 앱. 팩과 생명주기를 여기서 묶는다.
class _SessionApp extends StatefulWidget {
  const _SessionApp({required this.session, required this.world, required this.onTheme, required this.onRestart});

  final AppSession session;
  final PackWorld world;
  final Future<void> Function(ThemeChoice theme) onTheme;

  /// 받은 데이터를 지금 적용한다.
  final void Function() onRestart;

  @override
  State<_SessionApp> createState() => _SessionAppState();
}

class _SessionAppState extends State<_SessionApp> {
  late final GoRouter _router = buildRouter();

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    return ProviderScope(
      overrides: _overrides(session, widget.world, onTheme: widget.onTheme, restart: widget.onRestart),
      child: _Lifecycle(
        router: _router,
        child: Consumer(
          builder: (context, ref, _) => MaterialApp.router(
            title: context.t.app.name,
            theme: appTheme(Brightness.light),
            darkTheme: appTheme(Brightness.dark),
            themeMode: ref.watch(themeChoiceProvider).mode,
            locale: TranslationProvider.of(context).flutterLocale,
            supportedLocales: AppLocaleUtils.supportedLocales,
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            builder: withOverlayStyle,
            routerConfig: _router,
            onNavigationNotification: (notification) => reportBackOwner(_router, notification),
          ),
        ),
      ),
    );
  }
}

/// 쓰지 않는 판을 지운다. 지우지 못해도(권한·입출력 오류) 앱은 그대로 돌고 다음 시작이 다시 한다
@visibleForTesting
void cleanUnusedPacks(void Function() delete) {
  try {
    delete();
  } on Object catch (error) {
    logFailure('쓰지 않는 데이터 팩 정리 실패', error);
  }
}

/// 백그라운드로 갈 때 할 일의 차례. 앞의 실패가 뒤의 백업을 막지 않는다
@visibleForTesting
Future<void> pauseSession({required Future<void> Function() checkpoint, required Future<void> Function() backup}) async {
  try {
    await checkpoint();
  } on Object catch (error) {
    logFailure('체크포인트 실패', error);
  }
  await backup();
}

/// 열린 세션의 판과 그 내용을 해시로 보는 일. 시험이 바꿔 끼운다.
@visibleForTesting
final packCheckProvider = Provider<({String edition, Future<bool> Function() verify})>((ref) {
  final session = ref.watch(sessionProvider);
  return (edition: session.pack.edition, verify: session.verifyPack);
});

/// 데이터 팩의 내용을 해시로 보고, 깨졌으면 로그를 남긴다.
/// 해시가 끝나기 전에 세션 앱이 내려갈 수 있다(받은 데이터 적용·복원). 그 뒤에는 [ref]를 읽지 못하므로 필요한 것을 먼저 다 읽는다.
@visibleForTesting
Future<void> checkPack(WidgetRef ref) {
  final (:edition, :verify) = ref.read(packCheckProvider);
  return verify().then<void>(
    (intact) => intact ? null : logFailure('데이터 팩 내용이 깨짐', edition),
    onError: (Object error) => logFailure('데이터 팩 확인 실패', error),
  );
}

/// 앱이 백그라운드로 갈 때 체크포인트와 자동 백업을 한다. 돌아올 때 날짜를 다시 세는 일은 [DayOnResume]이 한다.
class _Lifecycle extends ConsumerStatefulWidget {
  const _Lifecycle({required this.child, required this.router});

  final GoRouter router;

  final Widget child;

  @override
  ConsumerState<_Lifecycle> createState() => _LifecycleState();
}

class _LifecycleState extends ConsumerState<_Lifecycle> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onPause: _paused);
    WidgetsBinding.instance.addPostFrameCallback((_) => debugOpen(ref, widget.router));
    ref.read(backupControllerProvider);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => cleanUnusedPacks(ref.read(sessionProvider).deleteUnusedPacks),
    );
    // 첫 화면 뒤에 데이터 팩의 내용을 해시로 본다. 깨졌으면 다음 시작이 새로 고른다
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => checkPack(ref),
    );
    // 첫 화면 뒤에 삭제한 기록을 정리한다. 실패해도 앱은 그대로 돌고 다음 시작이 다시 한다
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => ref.read(retentionProvider.future).then<void>((_) {}, onError: (Object error) => logFailure('삭제한 기록 정리 실패', error)),
    );
  }

  /// 체크포인트가 실패해도(잠김·공간 부족) 자동 백업은 돈다. 못 옮긴 `-wal`은 다음 체크포인트가 옮긴다
  Future<void> _paused() => pauseSession(
        checkpoint: ref.read(sessionProvider).checkpoint,
        backup: ref.read(backupControllerProvider.notifier).run,
      );

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => DayOnResume(child: widget.child);
}
