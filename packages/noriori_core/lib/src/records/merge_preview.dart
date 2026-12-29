import '../backup/backup_codec.dart';
import 'derived.dart';
import 'merge.dart';
import 'record.dart';
import 'retention.dart';

// 병합 미리보기와 되돌리기 (ARCHITECTURE §3.7).
// 병합과 같은 판정([incomingRowWins])으로 들어올 행을 고르고, 그 행들이 지금 기록을 어떻게 바꾸는지 나눈다.

/// 병합이나 되돌리기가 이미 있는 기록 한 건에 하는 일. 새로 들어오거나 되살아나는 기록은 건수만 센다([MergePreview]).
enum MergeEffect {
  /// 살아 있는 기록의 내용이 달라진다.
  changed,

  /// 살아 있는 기록이 삭제 표시로 바뀐다.
  deleted,
}

/// 「바뀜」에서 달라지는 칸. [other]는 나머지 칸(메모·열차 이름 등)만 다를 때다.
enum DiffField { date, line, from, to, distance, title, other }

/// 바뀌거나 지워지는 기록 한 건. 이름은 화면이 그날 이름으로 푼다.
final class RecordDiff {
  const RecordDiff({
    required this.effect,
    required this.before,
    required this.after,
    this.fields = const [],
    this.km10Before,
    this.km10After,
  });

  final MergeEffect effect;

  /// 지금 로컬의 행.
  final UserRecord before;

  /// 쓰고 난 뒤의 행.
  final UserRecord after;

  /// 달라지는 칸. 삭제면 비어 있다.
  final List<DiffField> fields;

  /// 거리(0.1 km). [DiffField.distance]일 때만 있다.
  final int? km10Before;
  final int? km10After;
}

/// 병합(되돌리기)이 지금 기록에 하는 일의 건수와, 확인을 받아야 하는 기록.
final class MergePreview {
  const MergePreview({
    this.added = 0,
    this.changed = 0,
    this.deleted = 0,
    this.revived = 0,
    this.diffs = const [],
    this.unseenDevices = 0,
    this.settings = 0,
  });

  final int added;
  final int changed;
  final int deleted;
  final int revived;

  /// 들어올 기록을 만든 기기 가운데 이 기기가 처음 보는 기기의 수 ([unseenDeviceIds]). 0이 아니면 화면이 한 줄로 알린다.
  final int unseenDevices;

  /// 되돌리면 달라지는 설정의 수. 병합은 고른 설정을 덮지 않으므로 늘 0이다.
  final int settings;

  /// 「바뀜·삭제됨」 기록. 쓰는 차례대로다.
  final List<RecordDiff> diffs;

  /// 살아 있는 기록이 바뀌거나 지워지면 먼저 묻는다.
  bool get asksFirst => changed + deleted > 0;

  int get total => added + changed + deleted + revived;
}

/// ID는 표 안에서만 하나다.
String _key(UserRecord row) => switch (row) {
      Ride() => 'ride:${row.id}',
      Visit() => 'visit:${row.id}',
      Trip() => 'trip:${row.id}',
      ChangeNote() => 'note:${row.id}',
    };

/// 사용자가 만든 기록. 변경 내역은 미리보기와 되돌리기에 들지 않는다.
Iterable<UserRecord> _records(BackupContents contents) sync* {
  yield* contents.trips;
  yield* contents.rides;
  yield* contents.visits;
}

/// [incoming]을 병합하면 [local]에서 달라지는 것. 병합과 같은 판정으로 들어올 행을 고른다.
///
/// [interpreter]를 주면 바뀌는 기록의 거리를 앞뒤로 견준다. [ownDevice](이 기기의 ID)를 주면 들어올 기록에
/// 처음 보는 기기의 것이 있는지도 센다. 이 기기의 사본에서 살리는 기록처럼 남의 파일이 아닐 때는 주지 않는다.
MergePreview previewMerge({
  required BackupContents local,
  required BackupContents incoming,
  required int now,
  RecordInterpreter? interpreter,
  String? ownDevice,
}) {
  final stamps = {for (final row in local.all) _key(row): row.updatedAt};
  final rows = <UserRecord>[];
  for (final row in incoming.all) {
    final key = _key(row);
    if (!incomingRowWins(local: stamps[key], incoming: row, now: now)) continue;
    stamps[key] = row.updatedAt;
    rows.add(row);
  }
  final preview = previewWrites(local: local, rows: rows, interpreter: interpreter);
  if (ownDevice == null) return preview;
  return MergePreview(
    added: preview.added,
    changed: preview.changed,
    deleted: preview.deleted,
    revived: preview.revived,
    diffs: preview.diffs,
    unseenDevices: unseenDeviceIds(local: local, rows: rows, ownDevice: ownDevice).length,
  );
}

/// [rows](들어올 행)를 만든 기기 가운데 이 기기가 처음 보는 기기의 ID (보안 점검 S06).
///
/// 아는 기기는 이 기기([ownDevice])와, 지금 기록(삭제 표시 포함)에 ID가 남아 있는 기기다. 한 번 합친 기기는
/// 그 뒤로 아는 기기다. 변경 내역은 사용자가 만든 기록이 아니라 보지 않고, ID가 빈 행도 세지 않는다.
/// 재설치 뒤 자기 백업을 합칠 때도 옛 설치의 ID는 처음 보는 기기다: 기기 ID는 복원으로 옮기지 않는다.
Set<String> unseenDeviceIds({
  required BackupContents local,
  required Iterable<UserRecord> rows,
  required String ownDevice,
}) {
  final known = {ownDevice, for (final row in _records(local)) row.deviceId};
  return {
    for (final row in rows)
      if (row is! ChangeNote && row.deviceId.isNotEmpty && !known.contains(row.deviceId)) row.deviceId,
  };
}

/// [snapshot]으로 되돌릴 때 쓸 행. `updated_at`은 저장이 지금으로 찍는다.
///
/// - 스냅샷에 있는 기록은 스냅샷의 내용 그대로다. 삭제 표시도 그대로 옮긴다. 지금 내용이 스냅샷과 같은 기록은 쓰지 않는다
///   (스냅샷에 묶음 칸이 비었으면 채움이 넣은 값은 견주지 않는다).
/// - 스냅샷에 없고 로컬에 살아 있는 기록은 지금 시각의 삭제 표시다.
/// - 로컬에 없는, 보존 기간이 지난 삭제 표시는 병합과 같이 건너뛴다. 정리가 다시 지울 행이다.
/// - 변경 내역은 건드리지 않는다. 판이 바뀌며 생긴 것이고 사용자가 고친 기록이 아니다.
List<UserRecord> revertRows({
  required BackupContents local,
  required BackupContents snapshot,
  required int now,
}) {
  final have = {for (final row in _records(local)) _key(row): row};
  final kept = <String>{};
  final rows = <UserRecord>[];
  for (final row in _records(snapshot)) {
    final key = _key(row);
    if (!kept.add(key)) continue;
    final mine = have[key];
    if (mine == null && isExpiredTombstone(row, now: now)) continue;
    // 지금도 같은 내용인 기록은 다시 쓰지 않는다. 시각까지 새로 찍으면 다른 기기에서 그 뒤에 고친 값을 이긴다
    if (mine != null && (sameRecordContent(mine, row) || _onlyFilled(mine, row))) continue;
    rows.add(row);
  }
  for (final row in _records(local)) {
    if (row.isDeleted || kept.contains(_key(row))) continue;
    rows.add(row.withDeletedAt(now));
  }
  return rows;
}

/// [mine]이 [row]에 묶음 칸만 채워진 기록인가. 1.0.4의 스냅샷에는 그 칸이 없고, 채움은 사용자가 고친 것이 아니다.
/// 내용까지 다른 기록은 스냅샷 그대로 빈 칸으로 쓰고, 되돌린 뒤의 채움이 다시 묶는다.
bool _onlyFilled(UserRecord mine, UserRecord row) =>
    mine is Ride &&
    row is Ride &&
    row.journeyId == null &&
    mine.journeyId != null &&
    sameRecordContent(mine.inJourney(null, null), row);

/// [snapshot]으로 되돌릴 때 고칠 설정. 값이 null이면 스냅샷 뒤에 생긴 설정이라 지운다(병합이 채운 것이면 병합 전처럼 비운다).
Map<String, String?> revertedSettings({required BackupContents local, required BackupContents snapshot}) => {
      for (final key in {...snapshot.settings.keys, ...local.settings.keys})
        if (local.settings[key] != snapshot.settings[key]) key: snapshot.settings[key],
    };

/// [snapshot]으로 되돌리면 [local]에서 달라지는 것.
MergePreview previewRevert({
  required BackupContents local,
  required BackupContents snapshot,
  required int now,
  RecordInterpreter? interpreter,
}) {
  final rows = previewWrites(
    local: local,
    rows: revertRows(local: local, snapshot: snapshot, now: now),
    interpreter: interpreter,
  );
  return MergePreview(
    added: rows.added,
    changed: rows.changed,
    deleted: rows.deleted,
    revived: rows.revived,
    diffs: rows.diffs,
    settings: revertedSettings(local: local, snapshot: snapshot).length,
  );
}

/// [rows]를 쓰면 [local]에서 달라지는 것을 넷으로 나눈다. 내용이 같은 행과 변경 내역은 세지 않는다.
MergePreview previewWrites({
  required BackupContents local,
  required Iterable<UserRecord> rows,
  RecordInterpreter? interpreter,
}) {
  final have = {for (final row in _records(local)) _key(row): row};
  // 같은 행이 두 번 오면 뒤의 것이 남는다
  final writes = <String, UserRecord>{};
  for (final row in rows) {
    if (row is! ChangeNote) writes[_key(row)] = row;
  }
  var added = 0;
  var revived = 0;
  final diffs = <RecordDiff>[];
  for (final MapEntry(:key, value: after) in writes.entries) {
    final before = have[key];
    if (before == null) {
      if (!after.isDeleted) added++;
    } else if (before.isDeleted) {
      if (!after.isDeleted) revived++;
    } else if (after.isDeleted) {
      diffs.add(RecordDiff(effect: MergeEffect.deleted, before: before, after: after));
    } else if (!sameRecordContent(before, after)) {
      diffs.add(_changed(before, after, interpreter));
    }
  }
  final deleted = diffs.where((diff) => diff.effect == MergeEffect.deleted).length;
  return MergePreview(
    added: added,
    changed: diffs.length - deleted,
    deleted: deleted,
    revived: revived,
    diffs: diffs,
  );
}

RecordDiff _changed(UserRecord before, UserRecord after, RecordInterpreter? interpreter) {
  final fields = <DiffField>[];
  int? kmBefore;
  int? kmAfter;
  switch ((before, after)) {
    case (final Ride b, final Ride a):
      if (b.dateInput != a.dateInput) fields.add(DiffField.date);
      if (!_sameLines(b, a)) fields.add(DiffField.line);
      if (b.legs.firstOrNull?.fromNode != a.legs.firstOrNull?.fromNode) fields.add(DiffField.from);
      if (b.legs.lastOrNull?.toNode != a.legs.lastOrNull?.toNode) fields.add(DiffField.to);
      if (interpreter != null) {
        final was = interpretRideIsolated(interpreter, b).km10;
        final will = interpretRideIsolated(interpreter, a).km10;
        if (was != will) {
          fields.add(DiffField.distance);
          kmBefore = was;
          kmAfter = will;
        }
      }
    case (final Visit b, final Visit a):
      if (b.dateInput != a.dateInput) fields.add(DiffField.date);
      if (b.nodeId != a.nodeId) fields.add(DiffField.from);
    case (final Trip b, final Trip a):
      if (b.title != a.title) fields.add(DiffField.title);
    default:
      break;
  }
  return RecordDiff(
    effect: MergeEffect.changed,
    before: before,
    after: after,
    fields: fields.isEmpty ? const [DiffField.other] : fields,
    km10Before: kmBefore,
    km10After: kmAfter,
  );
}

bool _sameLines(Ride a, Ride b) {
  if (a.legs.length != b.legs.length) return false;
  for (var i = 0; i < a.legs.length; i++) {
    if (a.legs[i].lineId != b.legs[i].lineId) return false;
  }
  return true;
}
