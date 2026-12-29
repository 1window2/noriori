import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:path_provider/path_provider.dart';

import '../../../app/session_providers.dart';
import '../platform/channel_backup_folder.dart';
import '../../../app/journey_fill_runner.dart';
import '../../../app/log.dart';
import 'merge_offer.dart';

export 'package:noriori_core/noriori_core.dart' show BackupNotice, keepDays;
export 'package:noriori_store/noriori_store.dart'
    show BackupCandidate, CandidateState, RestoreMerged, RestoreOutcome, RestoreRefused, RestoreUnsaved;
export 'merge_offer.dart';

/// Android 클라우드 백업의 한계에 가까운가 (ARCHITECTURE §3.7). iOS는 OS 백업을 보장으로 치지 않아 알리지 않는다
final osBackupLargeProvider = FutureProvider.autoDispose<bool>((ref) async {
  if (!Platform.isAndroid) return false;
  final support = await getApplicationSupportDirectory();
  return osBackupTooLarge(await StorePaths(Directory(support.path)).osBackupBytes());
});

const _lastAtKey = 'backup.last_at';
const _failedKey = 'backup.failed';

final class BackupState {
  const BackupState({
    this.folder,
    this.lastAt,
    this.failed = false,
    this.unreadable = const [],
    this.needsMerge = const [],
    this.running = false,
  });

  final FolderStatus? folder;
  final int? lastAt;
  final bool failed;
  final List<String> unreadable;
  final List<String> needsMerge;
  final bool running;

  BackupState copyWith({
    FolderStatus? folder,
    int? lastAt,
    bool? failed,
    List<String>? unreadable,
    List<String>? needsMerge,
    bool? running,
  }) =>
      BackupState(
        folder: folder ?? this.folder,
        lastAt: lastAt ?? this.lastAt,
        failed: failed ?? this.failed,
        unreadable: unreadable ?? this.unreadable,
        needsMerge: needsMerge ?? this.needsMerge,
        running: running ?? this.running,
      );
}

final backupFolderProvider = Provider<ChannelBackupFolder>((ref) => const ChannelBackupFolder());

final backupControllerProvider =
    NotifierProvider<BackupController, BackupState>(BackupController.new);

/// 마지막 백업 뒤에 바뀐 기록 가운데 가장 먼저 바뀐 것의 시각.
final _unsavedSinceProvider = StreamProvider.autoDispose.family<int?, int?>(
  (ref, lastAt) => ref.watch(recordQueriesProvider).watchFirstChangeAfter(lastAt),
);

/// 지도 홈에 띄울 안내. 판단은 core가 한다.
final backupNoticeProvider = Provider<BackupNotice?>((ref) {
  final state = ref.watch(backupControllerProvider);
  final folder = state.folder;
  return backupNotice(
    hasFolder: folder != null,
    granted: folder?.granted ?? false,
    failed: state.failed,
    unreadable: state.unreadable.isNotEmpty,
    needsMerge: state.needsMerge.isNotEmpty,
    lastChangeAt: ref.watch(lastChangeProvider).value,
    unsavedSince: ref.watch(_unsavedSinceProvider(state.lastAt)).value,
    now: ref.read(nowProvider)(),
  );
});

/// 자동 백업을 앱에 잇는다. 무엇을 쓰고 지울지는 store의 `AutoBackup`이 정한다.
class BackupController extends Notifier<BackupState> {
  Future<void>? _running;

  @override
  BackupState build() {
    unawaited(ref.read(sessionProvider).track(_load()));
    return const BackupState();
  }

  SettingStore get _settings => SettingStore(ref.read(sessionProvider).db);

  Future<void> _load() async {
    final FolderStatus? folder;
    try {
      folder = await ref.read(backupFolderProvider).status();
    } on Object catch (e) {
      // 폴더 상태를 못 읽으면 백업이 도는지 알 수 없다. 지도 홈에 실패로 알린다
      logFailure('백업 폴더 상태 실패', e);
      if (!ref.mounted) return;
      state = const BackupState(failed: true);
      return;
    }
    // 읽는 사이마다 세션이 내려갈 수 있다(받은 데이터 「지금 적용」). 내려간 뒤에는 상태를 쓰지 않는다
    if (!ref.mounted) return;
    final settings = _settings;
    final last = await settings.read(_lastAtKey);
    final failed = await settings.read(_failedKey);
    if (!ref.mounted) return;
    state = BackupState(
      folder: folder,
      lastAt: last == null ? null : int.parse(last),
      failed: failed == 'true',
    );
    // 보관 기간이 지난 스냅샷과 닫은 격리 사본을 지운다. 세션에 한 번이고, 실패해도 다음 시작이 다시 한다
    await tidyKept().then<void>((_) {}, onError: (Object error) => logFailure('보관 기간 정리 실패', error));
    if (!ref.mounted) return;
    if (folder != null && folder.granted) await run();
  }

  bool get _granted => state.folder?.granted ?? false;

  /// 스냅샷이 놓일 수 있는 자리. 고른 폴더와 앱 안 폴더다.
  PremergeShelf get _shelf => PremergeShelf([
        if (_granted) ref.read(backupFolderProvider),
        ref.read(sessionProvider).premergeFolder,
      ]);

  /// 만든(닫은) 뒤 [keepDays]일이 지난 병합 전 스냅샷과 닫은 격리 사본을 지운다.
  Future<void> tidyKept() async {
    ref.read(sessionProvider).dropExpiredQuarantine();
    await _shelf.dropExpired(now: ref.read(nowProvider)());
  }

  /// 폴더를 고르면 바로 한 번 돈다. 재설치 뒤라면 여기서 병합 복원을 알게 된다.
  Future<FolderPick?> pick() async {
    final folders = ref.read(backupFolderProvider);
    final picked = await folders.pick();
    if (picked == null || picked.insideApp) return picked;
    if (!ref.mounted) return picked;
    final status = await folders.status();
    if (!ref.mounted) return picked;
    state = state.copyWith(folder: status);
    await _runAfresh();
    return picked;
  }

  /// 겹쳐 돌지 않는다. 앱이 백그라운드로 갈 때와 사용자가 누를 때 부른다.
  /// 세션이 닫히기 전에 끝나기를 기다린다([AppSession.track]).
  Future<void> run() => _running ??= ref.read(sessionProvider).track(_run().whenComplete(() => _running = null));

  /// 도는 백업이 있으면 끝나기를 기다렸다가 새로 돈다. 도는 것은 앞 폴더나 합치기 전 기록을 보고 시작했다
  /// (폴더 고르는 창이 뜨면 Android는 앱을 백그라운드로 보내 백업이 돈다).
  Future<void> _runAfresh() async {
    await _running;
    if (!ref.mounted) return;
    await run();
  }

  Future<void> _run() async {
    final folder = state.folder;
    if (folder == null || !folder.granted) return;
    final session = ref.read(sessionProvider);
    final folders = ref.read(backupFolderProvider);
    // 도는 사이에 화면이 내려가도 쓴 백업의 시각은 남긴다. 세션은 이 일이 끝난 뒤에 닫힌다
    final settings = _settings;
    state = state.copyWith(running: true);
    final now = ref.read(nowProvider);
    try {
      // 삭제한 기록의 정리가 먼저다. 정리가 실패해도 백업은 쓴다
      await ref.read(retentionProvider.future).then<void>((_) {}, onError: (Object error) => logFailure('삭제한 기록 정리 실패', error));
      final report = await folders.keepAlive(
        () => AutoBackup(
          folder: folders,
          records: session.records,
          edition: session.pack.edition,
          appBuild: session.appBuild,
          now: now,
        ).run(),
      );
      final ok = report.written || report.upToDate;
      final lastAt = report.written ? now() : report.heldAt;
      if (lastAt != null) await settings.write(_lastAtKey, '$lastAt');
      await settings.write(_failedKey, '${!ok}');
      if (!ref.mounted) return;
      state = state.copyWith(
        lastAt: lastAt,
        failed: !ok,
        unreadable: report.unreadable,
        needsMerge: report.needsMerge,
        running: false,
      );
    } on Object catch (error) {
      logFailure('백업 실패', error);
      // 먼저 상태를 푼다. 기록까지 실패하면 `지금 백업`이 꺼진 채로 남는다
      if (ref.mounted) state = state.copyWith(failed: true, running: false);
      try {
        await settings.write(_failedKey, 'true');
      } on Object {
        // 다음 실행이 다시 쓴다
      }
    }
  }

  /// 병합 직전 스냅샷을 쓰는 길 (ARCHITECTURE §3.7). 폴더를 골랐으면 그 폴더에, 고르지 않았거나
  /// 권한을 잃었으면 앱 안 폴더에 쓴다. 스냅샷 없는 병합은 없다.
  PremergeSnapshot get _premerge {
    final session = ref.read(sessionProvider);
    return PremergeSnapshot(
      folder: _granted ? ref.read(backupFolderProvider) : session.premergeFolder,
      records: session.records,
      edition: session.pack.edition,
      appBuild: session.appBuild,
      now: ref.read(nowProvider),
    );
  }

  BackupRestore get _restore {
    final records = ref.read(sessionProvider).records;
    final network = ref.read(networkProvider);
    return BackupRestore(
      folder: ref.read(backupFolderProvider),
      records: records,
      premerge: _premerge,
      // 병합·되돌리기 뒤 옛 한 번에 기록 묶음을 다시 채운다 (DESIGN §6.1). 쓰는 사이에 화면이 내려가도 돈다
      afterWrite: () => runJourneyFill(records, network),
    );
  }

  Future<List<BackupCandidate>> candidates() => _restore.candidates();

  /// 폴더의 백업 파일을 병합하면 달라지는 것. 고를 수 없는 파일이면 null이다. 아무것도 쓰지 않는다.
  Future<MergeOffer?> offer(String name) async {
    final contents = (await _restore.read(name)).contents;
    return contents == null ? null : offerContents(contents);
  }

  /// 폴더 밖에서 고른 백업 파일도 같다.
  Future<MergeOffer?> offerFile(String name, String text) async {
    final contents = _restore.readText(name, text).contents;
    return contents == null ? null : offerContents(contents);
  }

  /// 전체판 CSV나 격리 사본에서 읽은 내용을 병합하면 달라지는 것.
  ///
  /// [foreign]이면 처음 보는 기기의 기록이 들어오는지도 본다. 백업 파일은 남에게 받은 것일 수 있다.
  /// 이 기기의 격리 사본에서 살린 기록은 옛 기기 ID를 달고 있어도 남의 것이 아니라 보지 않는다.
  Future<MergeOffer> offerContents(BackupContents contents, {bool foreign = true}) async {
    final own = foreign ? await ref.read(deviceIdProvider.future) : null;
    final preview = await ref.read(sessionProvider).records.previewMerge(contents, ownDevice: own);
    return MergeOffer(contents: contents, preview: preview, rows: await namePreviewRows(ref, preview));
  }

  /// 병합 전 스냅샷. 새것이 먼저다.
  Future<List<SnapshotEntry>> snapshots() => _shelf.entries();

  /// [entry]로 되돌리면 달라지는 것. 읽을 수 없는 스냅샷이면 null이다.
  Future<MergeOffer?> offerRevert(SnapshotEntry entry) async {
    final to = await _shelf.read(entry);
    if (to == null) return null;
    final preview = await ref.read(sessionProvider).records.previewRevert(to);
    return MergeOffer(contents: to, preview: preview, rows: await namePreviewRows(ref, preview), revert: true);
  }

  Future<void> deleteSnapshot(SnapshotEntry entry) => _shelf.delete(entry);

  /// 확인을 받은 병합(되돌리기)을 한다. 직전 기록을 스냅샷으로 남기지 못하면 하지 않는다.
  /// 함께 들어온 설정(언어·테마·표시)은 그 자리에서 적용한다. 끝나면 자동 백업이 다시 돌아 안내를 지운다.
  Future<RestoreOutcome> commit(MergeOffer offer) async {
    final restore = _restore;
    final outcome = await ref.read(sessionProvider).track(offer.revert ? restore.revertTo(offer.contents) : restore.mergeContents(offer.contents));
    if (!ref.mounted) return outcome;
    // 설정을 못 읽어도 합친 결과는 그대로 알린다. 다음 시작이 다시 읽는다
    await reloadSettings(ref).then<void>((_) {}, onError: (Object error) => logFailure('복원한 설정 적용 실패', error));
    if (!ref.mounted) return outcome;
    await _runAfresh();
    return outcome;
  }

  /// 격리 사본에서 읽을 수 있는 기록을 꺼내 병합 미리보기까지 만든다. 원본은 건드리지 않는다.
  Future<({Salvaged salvaged, MergeOffer offer})> offerSalvage(List<QuarantineCopy> copies) async {
    final salvaged = await salvageOffMain(copies);
    return (salvaged: salvaged, offer: await offerContents(salvaged.contents, foreign: false));
  }

  /// 아직 닫지 않은 격리 사본. 복원 전용 화면이 여기서 기록을 살린다.
  List<QuarantineCopy> get openCopies => ref.read(sessionProvider).openQuarantine;

  /// 손상된 파일을 고른 폴더로 내보낸다. 사용자가 다른 도구로 살려 볼 수 있게 한다.
  Future<int> exportQuarantined() => exportCopies(openCopies);

  /// 닫은 격리 사본도 같은 이름 규칙으로 내보낸다.
  Future<int> exportCopies(List<QuarantineCopy> copies) async {
    final folders = ref.read(backupFolderProvider);
    var count = 0;
    for (final copy in copies) {
      for (final file in copy.files) {
        final name = file.uri.pathSegments.last;
        await folders.writeBytes('quarantine-${copy.name}-$name', await file.readAsBytes());
        count++;
      }
    }
    return count;
  }

  /// 닫은 격리 사본을 지운다. 되돌릴 수 없다.
  void deleteClosedCopy(QuarantineCopy copy) {
    ref.read(sessionProvider).deleteClosedQuarantine(copy.name);
    ref.invalidate(closedCopiesProvider);
  }
}

/// 닫은 격리 사본 (닫은 뒤 [keepDays]일 동안 둔다). 설정의 데이터 화면이 살리기·내보내기·삭제를 둔다.
final closedCopiesProvider = Provider.autoDispose<List<QuarantineCopy>>(
  (ref) => ref.watch(sessionProvider).closedQuarantine,
);
