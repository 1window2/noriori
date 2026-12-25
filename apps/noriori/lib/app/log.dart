import 'package:flutter/foundation.dart';

/// 실패를 개발 중에만 로그에 남긴다. 오류 글에는 가져온 파일의 칸 값이나 경로가 들 수 있어
/// 릴리스에서는 기기 로그에 남기지 않는다(보안 점검 2026-12-03)
void logFailure(String what, Object? error) {
  if (kDebugMode) debugPrint('$what: $error');
}

final _missingNames = <String>{};

/// 이름이 없는 항목의 ID를 개발 중에만 로그에 남긴다. 화면이 다시 그려질 때마다 쌓이지 않게 ID마다 한 번이다.
void logMissingName(String id) {
  if (kDebugMode && _missingNames.add(id)) debugPrint('이름 없음: $id');
}
