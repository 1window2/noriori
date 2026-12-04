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

/// 병합 직전 스냅샷을 지우지 않고 넘기는 회전 수.
const premergeHeldRotations = 3;

/// 병합 직전에 남긴 스냅샷의 이름인가. 병합이 기록을 덮거나 삭제 표시로 바꿔도 되돌릴 사본이다.
bool isPremergeBackup(String name) =>
    name.startsWith(BackupHeader.namePrefix) && name.endsWith(BackupHeader.premergeSuffix);

/// 아직 붙들어 둘 스냅샷. 회전은 새 파일을 쓴 뒤에만 돌므로, 스냅샷 뒤에 놓인 보통 파일 수가
/// 그 스냅샷이 겪은 회전 수다. 따로 세어 둘 상태가 없어 재설치 뒤에도 같은 답이 나온다.
Set<String> _heldPremerge(List<BackupFileView> files) {
  final held = <String>{};
  for (var i = 0; i < files.length; i++) {
    if (!files[i].premerge) continue;
    final rotations = files.skip(i + 1).where((f) => f.readable && !f.premerge).length;
    if (rotations <= premergeHeldRotations) held.add(files[i].name);
  }
  return held;
}

/// 지워도 되는 파일. 오래된 것부터 온 [files]의 마지막은 방금 쓴 파일이다.
///
/// 읽지 못한 파일은 판단할 수 없으므로 지우지 않고 세지도 않는다. 재설치나 OS 복원 뒤에는
/// 옛 파일이 더 새로운 값을 들고 있으므로 지워지지 않는다 (ARCHITECTURE §3.7).
///
/// 병합 직전 스냅샷은 뒤이은 회전 [premergeHeldRotations]번 동안 지우지도 세지도 않는다. 세면
/// 그만큼 보통 백업이 먼저 밀려 나간다. 그 뒤로는 보통 파일과 같다.
List<String> rotationVictims(List<BackupFileView> files) {
  if (files.isEmpty) return const [];
  final older = files.sublist(0, files.length - 1);
  final held = _heldPremerge(files);
  var readable = files.where((f) => f.readable).length;
  readable -= files.where((f) => f.readable && held.contains(f.name)).length;
  final victims = <String>[];
  for (final file in older) {
    if (readable <= keptBackups) break;
    if (held.contains(file.name)) continue;
    if (file.readable && file.mergeChangesNothing) {
      victims.add(file.name);
      readable--;
    }
  }
  return victims;
}
