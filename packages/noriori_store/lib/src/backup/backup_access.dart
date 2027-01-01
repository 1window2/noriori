import 'package:noriori_core/noriori_core.dart';

import 'backup_folder.dart';

/// 자동 백업·복원·병합 전 스냅샷이 함께 쓰는 파일 읽기와 쓰기. 실패는 값으로 돌려준다: 폴더가 사라지거나 구름 자리표시자여도 던지지 않는다.
extension BackupAccess on BackupFolder {
  /// 읽지 못하면 null이다.
  Future<String?> readOrNull(String name) async {
    try {
      return await read(name);
    } on Object {
      return null;
    }
  }

  /// 다시 읽어 같은 내용이고, 그 글이 백업으로 풀릴 때만 쓴 것으로 친다. 아니면 못 쓸 파일을 남기지 않게 지운다.
  /// 글자만 견주면 읽을 때 거부될 값이 든 파일도 성공으로 보인다.
  Future<bool> writeVerified(String name, String text) async {
    try {
      await write(name, text);
      if (await read(name) == text && _opens(text)) return true;
      await delete(name);
      return false;
    } on Object {
      return false;
    }
  }

  static bool _opens(String text) {
    try {
      BackupFile.decode(text);
      return true;
    } on FormatException {
      return false;
    }
  }
}

/// 백업 글을 연 결과. 앱보다 새 파일이면 머리말만 있고, 읽지 못했으면 둘 다 null이다.
typedef OpenedBackup = ({BackupHeader? header, BackupFile? file});

/// 머리말로 버전을 먼저 보고, 앱이 읽을 수 있는 파일만 해석한다.
OpenedBackup openBackup(String? text, {required int appUserVersion, Map<int, BackupStep> steps = backupSteps}) {
  if (text == null) return (header: null, file: null);
  try {
    final header = BackupFile.decodeHeader(text);
    if (restorePath(header: header, appVersion: appUserVersion) == RestorePath.refuse) {
      return (header: header, file: null);
    }
    return (header: header, file: BackupFile.decode(text, upgradeTo: appUserVersion, steps: steps));
  } on Object {
    return (header: null, file: null);
  }
}
