import '../records/retention.dart';
import 'backup_envelope.dart';

/// 회전 판단에 필요한 백업 파일의 상태. 앱이 아는 것은 지금 읽혔는지뿐이다.
final class BackupFileView {
  const BackupFileView({
    required this.name,
    required this.readable,
    required this.mergeChangesNothing,
    this.premerge = false,
  });

  final String name;

  /// 읽고 해석까지 됐는가. 구름 자리표시자, 더 새로운 스키마, 깨진 파일은 거짓이다.
  final bool readable;

  /// 병합해도 아무것도 안 바뀌는가. 읽지 못했으면 거짓이다.
  final bool mergeChangesNothing;

  /// 병합 직전에 남긴 스냅샷인가 ([isPremergeBackup]).
  final bool premerge;
}

/// 읽을 수 있는 파일 수.
const keptBackups = 3;

/// 병합 직전에 남긴 스냅샷의 이름인가. 병합이 기록을 덮거나 삭제 표시로 바꿔도 되돌릴 사본이다.
bool isPremergeBackup(String name) =>
    name.startsWith(BackupHeader.namePrefix) && name.endsWith(BackupHeader.premergeSuffix);

/// 스냅샷의 이름 (`noriori-<시각>-premerge.json`).
String premergeName(int at) => '${BackupHeader.namePrefix}$at${BackupHeader.premergeSuffix}';

/// 스냅샷을 만든 시각. 이름에 적혀 있어 파일을 읽지 않고 안다. 우리 이름이 아니면 null이다.
int? premergeTakenAt(String name) {
  if (!isPremergeBackup(name)) return null;
  final stamp = name.substring(
    BackupHeader.namePrefix.length,
    name.length - BackupHeader.premergeSuffix.length,
  );
  final at = int.tryParse(stamp);
  return at == null || at < 0 ? null : at;
}

/// 보관 기간([keepDays]일)이 지나 지울 스냅샷. 시각을 알 수 없는 이름은 지우지 않는다.
List<String> expiredSnapshots(Iterable<String> names, {required int now}) => [
      for (final name in names)
        if (premergeTakenAt(name) case final at? when isPastKeep(at, now: now)) name,
    ];

/// 지워도 되는 파일. 오래된 것부터 온 [files]의 마지막은 방금 쓴 파일이다.
///
/// 읽지 못한 파일은 판단할 수 없으므로 지우지 않고 세지도 않는다. 재설치나 OS 복원 뒤에는
/// 옛 파일이 더 새로운 값을 들고 있으므로 지워지지 않는다 (ARCHITECTURE §3.7).
///
/// 병합 직전 스냅샷은 지우지도 세지도 않는다. 세면 그만큼 보통 백업이 먼저 밀려 나간다.
/// 스냅샷은 만든 뒤 [keepDays]일에 따로 지운다 ([expiredSnapshots]).
List<String> rotationVictims(List<BackupFileView> files) {
  if (files.isEmpty) return const [];
  final older = files.sublist(0, files.length - 1);
  var readable = files.where((f) => f.readable).length;
  readable -= files.where((f) => f.readable && f.premerge).length;
  final victims = <String>[];
  for (final file in older) {
    if (readable <= keptBackups) break;
    if (file.premerge) continue;
    if (file.readable && file.mergeChangesNothing) {
      victims.add(file.name);
      readable--;
    }
  }
  return victims;
}
