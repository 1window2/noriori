import 'dart:convert';

/// 층마다 마지막으로 보낸 필터와 보임 값. 달라진 것만 지도에 보낸다.
///
/// 저장 한 번에 층 갱신이 통째로 돌고, 탄 역 필터는 ID 수천 개를 식에 넣는다. 바뀌지 않은 식까지
/// 매번 플랫폼 채널을 건너면 그만큼 느리다. 보내다 실패한 값은 기억하지 않아 다음 갱신이 다시 보낸다.
/// 스타일을 다시 실으면 층이 처음 값으로 돌아가므로 [clear]로 잊는다.
final class LayerMemo {
  final _filters = <String, String>{};
  final _visible = <String, bool>{};

  Future<void> filter(String layer, Object filter, Future<void> Function() send) async {
    final String key;
    try {
      key = jsonEncode(filter);
    } on JsonUnsupportedObjectError {
      // 견줄 수 없는 식은 늘 보낸다
      _filters.remove(layer);
      return send();
    }
    if (_filters[layer] == key) return;
    await send();
    _filters[layer] = key;
  }

  Future<void> visible(String layer, bool on, Future<void> Function() send) async {
    if (_visible[layer] == on) return;
    await send();
    _visible[layer] = on;
  }

  /// 층마다 마지막으로 보낸 값. 새로 실을 스타일에 처음부터 담는다
  Map<String, bool> get shown => Map.of(_visible);
  Map<String, Object?> get filters => {for (final MapEntry(:key, :value) in _filters.entries) key: jsonDecode(value)};

  void clear() {
    _filters.clear();
    _visible.clear();
  }
}
