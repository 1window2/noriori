import '../db/user_db.dart';

/// 내보내기·가져오기가 쓰는 노드의 일본어 공식명(`export_name`): 숨은 노드, 역 이전의 옛 역 (DESIGN §10.3).
///
/// 앱 코드는 `node`가 아니라 `node_public`을 읽는다. 숨은 노드의 이름은 `node_public`에 없어서 이 파일만 `master.node`를 읽는다.
/// 다른 파일이 `master.node`를 읽으면 경계 검사(tools/check_boundaries.py)가 막는다.
Future<Map<String, String>> nodeExportNames(UserDb db) async => {
      for (final row in await db.customSelect('SELECT id, export_name FROM master.node WHERE export_name IS NOT NULL ORDER BY rowid').get())
        row.read<String>('id'): row.read<String>('export_name'),
    };
