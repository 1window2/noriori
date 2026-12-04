import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/session_providers.dart';
import '../platform/channel_file_pick.dart';
import 'backup_controller.dart';
import 'import_worker.dart';
import '../../../app/log.dart';

export 'package:noriori_core/noriori_core.dart'
    show BackupContents, CsvRide, ImportPlan, ImportRow, ImportState, MissReason, RowMatched, RowMissed;
export 'merge_offer.dart' show MergeOffer, MergePreview, SnapshotEntry;

/// 가져오기의 단계 (DESIGN §10.2). 확인 전에는 아무것도 쓰지 않는다.
sealed class ImportStep {
  const ImportStep();
}

final class ImportIdle extends ImportStep {
  const ImportIdle({this.undone = false, this.reverted = false});

  final bool undone;

  /// 전체판 병합을 되돌렸다.
  final bool reverted;
}

final class ImportBusy extends ImportStep {
  const ImportBusy();
}

final class ImportRefused extends ImportStep {
  const ImportRefused(this.fileName);

  final String fileName;
}

/// 읽기나 저장이 실패했다. 저장은 한 트랜잭션이라 쓴 것이 없다.
final class ImportFailed extends ImportStep {
  const ImportFailed();
}

final class ImportReady extends ImportStep {
  const ImportReady(this.fileName, this.plan);

  final String fileName;
  final ImportPlan plan;
}

/// noriori 전체판. 이름을 다시 맞추지 않고 병합한다. 병합하면 달라지는 것을 먼저 보여 준다.
final class ImportFullReady extends ImportStep {
  const ImportFullReady(this.fileName, this.offer);

  final String fileName;
  final MergeOffer offer;
}

/// 전체판을 병합했다. [snapshot]이 있으면 그것으로 되돌릴 수 있다.
final class ImportMerged extends ImportStep {
  const ImportMerged(this.preview, {this.snapshot});

  final MergePreview preview;
  final SnapshotEntry? snapshot;
}

/// 병합 전 기록을 남기지 못해 병합(되돌리기)하지 않았다. 기록은 그대로다.
final class ImportUnsaved extends ImportStep {
  const ImportUnsaved();
}

final class ImportDone extends ImportStep {
  const ImportDone(this.change, {this.undated = 0});

  final Change change;

  /// 날짜 모름으로 넣은 행 수. 기준일은 말하지 않는다 (DESIGN §10.2).
  final int undated;

  int get count => change.after.length;
}

final importControllerProvider =
    NotifierProvider.autoDispose<ImportController, ImportStep>(ImportController.new);

class ImportController extends Notifier<ImportStep> {
  final _files = const ChannelFilePick();

  @override
  ImportStep build() => const ImportIdle();

  /// 도중에 화면을 나가도 끝까지 돈다. 실패하면 처음 화면에서 다시 고를 수 있다.
  Future<void> _guard(Future<void> Function() work) async {
    final alive = ref.keepAlive();
    try {
      await work();
    } on Object catch (error) {
      logFailure('가져오기 실패', error);
      state = const ImportFailed();
    } finally {
      alive.close();
    }
  }

  Future<void> choose() => _guard(() async {
        final picked = await _files.pick();
        if (picked == null) return;
        await _read(picked.name, picked.bytes);
      });

  /// 판단은 core가 한다. 여기서는 판의 이름과 지금 있는 기록을 건넨다.
  /// 풀기·해석·경로 맞추기는 작업 격리에서 돈다 (import_worker.dart).
  Future<void> _read(String name, List<int> bytes) async {
    state = const ImportBusy();
    final (:text, :full) = await decodeCsvOffMain(bytes);
    if (full) {
      final deviceId = await ref.read(deviceIdProvider.future);
      try {
        final contents = await parseFullCsvOffMain(text, deviceId: deviceId);
        state = ImportFullReady(name, await ref.read(backupControllerProvider.notifier).offerContents(contents));
      } on FormatException {
        state = ImportRefused(name);
      }
      return;
    }
    final CsvFile file;
    try {
      file = await parseNoritsubushiCsvOffMain(text);
    } on FormatException {
      state = ImportRefused(name);
      return;
    }
    final names = await ref.read(packReaderProvider).importNames();
    final rides = await ref.read(sessionProvider).records.allRides();
    final plan = await planImportOffMain(
      file,
      network: ref.read(networkProvider),
      names: names,
      known: {for (final ride in rides) ride.rideId.value: ride.deletedAt != null},
    );
    state = ImportReady(name, plan);
  }

  /// 전체판도 시각이 늦은 쪽이 이기는 병합이다. 백업 복원과 같은 길로 직전 기록을 남기고 합친다.
  /// 화면이 미리보기의 확인을 받은 뒤에 부른다.
  Future<void> confirmFull() {
    final ready = state;
    if (ready is! ImportFullReady) return Future.value();
    return _guard(() async {
      state = const ImportBusy();
      state = switch (await ref.read(backupControllerProvider.notifier).commit(ready.offer)) {
        RestoreMerged(:final snapshot) => ImportMerged(ready.offer.preview, snapshot: snapshot),
        RestoreUnsaved() => const ImportUnsaved(),
        RestoreRefused() => const ImportFailed(),
      };
    });
  }

  /// 미리보기에서 취소했다. 쓴 것이 없다.
  void cancelFull() {
    if (state is ImportFullReady) state = const ImportIdle();
  }

  /// 방금 한 전체판 병합을 되돌린다. [offer]는 화면이 확인을 받은 되돌리기다.
  Future<void> revertFull(MergeOffer offer) {
    if (state is! ImportMerged) return Future.value();
    return _guard(() async {
      state = const ImportBusy();
      state = switch (await ref.read(backupControllerProvider.notifier).commit(offer)) {
        RestoreMerged() => const ImportIdle(reverted: true),
        RestoreUnsaved() => const ImportUnsaved(),
        RestoreRefused() => const ImportFailed(),
      };
    });
  }

  /// 전체가 변경 하나라 도중에 죽으면 없던 일이고 한 번에 되돌릴 수 있다.
  Future<void> confirm({required bool restoreDeleted}) {
    final ready = state;
    if (ready is! ImportReady) return Future.value();
    return _guard(() => _save(ready, restoreDeleted: restoreDeleted));
  }

  Future<void> _save(ImportReady ready, {required bool restoreDeleted}) async {
    state = const ImportBusy();
    final session = ref.read(sessionProvider);
    final rows = ready.plan.ofState(ImportState.fresh).toList();
    final now = ref.read(nowProvider)();
    final deviceId = await ref.read(deviceIdProvider.future);
    // 되살리기는 삭제 표시만 푼다. 파일에서 다시 만들면 사용자가 고친 값이 덮인다 (DESIGN §10.2)
    // 되살릴 기간이 지난 삭제 표시는 내용이 비어 있다. 그런 행은 파일에서 다시 만든다
    final deleted = <Ride>[];
    final unmarked = <Ride>[];
    final remade = <ImportRow>[];
    if (restoreDeleted) {
      for (final row in ready.plan.ofState(ImportState.deleted)) {
        final old = await session.records.ride(row.rideId);
        if (old != null) deleted.add(old);
        if (old != null && isRestorable(old, now: now)) {
          unmarked.add(old.withMeta(updatedAt: old.updatedAt, deletedAt: null));
        } else {
          remade.add(row);
        }
      }
    }
    final rides = await _rides(
      [...rows, ...remade],
      edition: session.pack.edition,
      now: now,
      deviceId: deviceId,
      fileName: ready.fileName,
    );
    final change = await session.records.apply(Change(before: deleted, after: [...rides, ...unmarked]));
    state = ImportDone(change, undated: ready.plan.undated.length);
  }

  /// 행마다 기록을 만든다. 역 이름은 모든 행의 물음을 모아 한 번에 읽는다: 행마다 읽으면 행 수만큼
  /// DB 격리를 오간 뒤에야 저장이 시작된다 (9회차 앱 2차 점검 B08).
  Future<List<Ride>> _rides(
    List<ImportRow> rows, {
    required String edition,
    required int now,
    required String deviceId,
    required String fileName,
  }) async {
    String? dayOf(ImportRow row) => row.row.dateInput == null ? null : DateSpan.parse(row.row.dateInput!).lo;
    // 물음의 차례: 맞춘 행마다 양 끝 역 1번, 이어서 운행 계통으로 펼친 구간마다 1번
    final asks = <({Iterable<String> ids, String? lineId, String? date})>[];
    for (final row in rows) {
      final result = row.result;
      if (result is! RowMatched) continue;
      asks.add((ids: [result.fromNode, result.toNode], lineId: result.lineId, date: dayOf(row)));
      for (final leg in result.legs) {
        asks.add((ids: [leg.fromNode.value, leg.toNode.value], lineId: leg.lineId.value, date: dayOf(row)));
      }
    }
    final answers = (await ref.read(packReaderProvider).nodeNamesFor(asks)).iterator;
    Map<String, String> next() => (answers..moveNext()).current;
    // 노선 이름표는 역 이름과 같이 그날의 이름이다. 직접 저장한 기록과 같다 (DESIGN §8, 9회차 4차 점검 R4B-12).
    // 그날 이름표는 날짜마다 한 번만 만든다
    final today = ref.read(nameBookProvider);
    final books = {null as String?: today};
    Map<String, String> linesOn(ImportRow row) => (books[dayOf(row)] ??= today.on(dayOf(row))).lines;
    final rides = <Ride>[];
    for (final row in rows) {
      final result = row.result;
      var lineLabel = row.row.line;
      var fromLabel = row.row.from;
      var toLabel = row.row.to;
      // 운행 계통으로 펼친 행(노리츠부시 대응표)은 공식 구간마다 그 노선의 이름으로 적는다 (DESIGN §10.2)
      List<RideLeg>? legs;
      if (result is RowMatched) {
        final labels = next();
        final lines = linesOn(row);
        lineLabel = lines[result.lineId] ?? lineLabel;
        fromLabel = labels[result.fromNode] ?? fromLabel;
        toLabel = labels[result.toNode] ?? toLabel;
        if (result.legs.isNotEmpty) {
          legs = [
            for (final leg in result.legs)
              () {
                final names = next();
                return RideLeg(
                  seq: leg.seq,
                  lineId: leg.lineId,
                  routeId: leg.routeId,
                  fromNode: leg.fromNode,
                  toNode: leg.toNode,
                  direction: leg.direction,
                  resolveAsOf: leg.resolveAsOf,
                  lineLabel: lines[leg.lineId.value] ?? leg.lineId.value,
                  fromLabel: names[leg.fromNode.value] ?? leg.fromNode.value,
                  toLabel: names[leg.toNode.value] ?? leg.toNode.value,
                );
              }(),
          ];
        }
      }
      rides.add(
        importedRide(
          row,
          edition: edition,
          now: now,
          deviceId: deviceId,
          lineLabel: lineLabel,
          fromLabel: fromLabel,
          toLabel: toLabel,
          fileName: fileName,
          legs: legs,
        ),
      );
    }
    return rides;
  }

  /// 되돌리기는 새 변경이다. 그 사이 나간 백업을 이긴다.
  Future<void> undo() {
    final done = state;
    if (done is! ImportDone) return Future.value();
    return _guard(() async {
      state = const ImportBusy();
      final now = ref.read(nowProvider)();
      await ref.read(sessionProvider).records.apply(done.change.undo(now: now));
      state = const ImportIdle(undone: true);
    });
  }
}
