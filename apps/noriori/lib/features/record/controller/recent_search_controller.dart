import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_store/noriori_store.dart';

import '../../../app/session_providers.dart';
import 'line_search_controller.dart';

/// 설정 표의 최근 검색 칸. 백업에 넣지 않는다(기기마다의 편의다).
const recentSearchSetting = 'search_recent';

/// 최근 검색은 10개까지다.
const recentSearchLimit = 10;

/// 최근 검색 한 줄의 열쇠. 같은 역이라도 노선(계통)마다 다른 줄이다.
final class RecentSearchKey {
  const RecentSearchKey({required this.kind, required this.id, this.lineId, this.routeId});

  /// `line`·`node`·`archive`·`service`·`train`.
  final String kind;
  final String id;
  final String? lineId;
  final String? routeId;

  /// 찾기 줄의 열쇠. 열쇠를 정할 수 없는 줄(ID 모를 열람 전용 줄)은 null이다.
  static RecentSearchKey? of(SearchRow row) {
    final kind = row.kind ??
        (row.trainId != null
            ? 'train'
            : row.serviceId != null
            ? 'service'
            : row.fromNode != null
                ? 'node'
                : row.focusNode != null
                    ? 'archive'
                    : 'line');
    final id = row.id ??
        switch (kind) {
          'service' => row.serviceId,
          'train' => row.trainId,
          'node' => row.fromNode,
          'line' => row.lineId,
          _ => null,
        };
    if (id == null || id.isEmpty) return null;
    final placed = kind == 'node' || kind == 'archive';
    return RecentSearchKey(
      kind: kind,
      id: id,
      lineId: placed ? row.lineId : null,
      routeId: placed ? row.routeId : null,
    );
  }

  /// 같은 항목인가. 판이 바뀌어 계통 ID만 달라졌으면 노선까지 같은 것으로 본다
  bool sameLine(RecentSearchKey other) => kind == other.kind && id == other.id && lineId == other.lineId;

  @override
  bool operator ==(Object other) =>
      other is RecentSearchKey &&
      other.kind == kind &&
      other.id == id &&
      other.lineId == lineId &&
      other.routeId == routeId;

  @override
  int get hashCode => Object.hash(kind, id, lineId, routeId);
}

/// 최근 검색 한 줄. [row]는 찾기 결과와 같은 규칙으로 만든 지금 판의 줄이다(맞은 까닭 없이 기본 부제).
final class RecentSearch {
  const RecentSearch({required this.key, required this.at, required this.row});

  final RecentSearchKey key;

  /// 연 시각(UTC 밀리초).
  final int at;
  final SearchRow row;
}

/// 최근 검색의 저장과 풀이. 시험이 바꿔 끼운다
abstract interface class RecentSearchSource {
  Future<String?> read();
  Future<void> write(String value);

  /// 열쇠마다 지금 판의 줄. 판에 없는 열쇠는 빠진다
  Future<Map<RecentSearchKey, SearchRow>> resolve(List<RecentSearchKey> keys);
}

final class _PackRecentSource implements RecentSearchSource {
  _PackRecentSource(this._settings, this._sources);

  final SettingStore _settings;
  final SearchRowSources _sources;

  @override
  Future<String?> read() => _settings.read(recentSearchSetting);

  @override
  Future<void> write(String value) => _settings.write(recentSearchSetting, value);

  @override
  Future<Map<RecentSearchKey, SearchRow>> resolve(List<RecentSearchKey> keys) async {
    final hits = await _sources.reader.searchHitsFor([for (final key in keys) (key.kind == 'train' ? 'named_train' : key.kind, key.id)]);
    final rows = await searchRowsFor(_sources, hits);
    final keyed = [for (final row in rows) (RecentSearchKey.of(row), row)];
    final found = <RecentSearchKey, SearchRow>{};
    for (final key in keys) {
      final exact = keyed.where((item) => item.$1 == key).firstOrNull;
      final near = exact ?? keyed.where((item) => item.$1 != null && item.$1!.sameLine(key)).firstOrNull;
      if (near != null) found[key] = near.$2;
    }
    return found;
  }
}

final recentSearchSourceProvider = Provider<RecentSearchSource>(
  (ref) => _PackRecentSource(SettingStore(ref.watch(sessionProvider).db), ref.watch(searchRowSourcesProvider)),
);

/// 검색 화면의 최근 검색. 찾은 결과를 열었을 때만 남는다. 지금 판에 없는 항목은 조용히 빼고 다음 저장 때 지운다.
final recentSearchProvider = NotifierProvider<RecentSearchController, List<RecentSearch>>(RecentSearchController.new);

final class RecentSearchController extends Notifier<List<RecentSearch>> {
  RecentSearchSource? _source;

  /// 저장된 순서 그대로의 열쇠와 시각. 판에 없는 것은 읽을 때 뺀다
  List<(RecentSearchKey, int)> _entries = const [];
  Future<void> _ready = Future.value();

  /// 마지막 변경의 차례. 풀이 도중에 바뀌면 그 풀이는 버린다
  int _turn = 0;

  /// 저장된 목록을 다 읽었을 때 끝난다.
  Future<void> get loaded => _ready;

  @override
  List<RecentSearch> build() {
    try {
      _source = ref.watch(recentSearchSourceProvider);
    } on Object {
      // 세션 없이 그린 화면(시험)에는 최근 검색이 없다
      _source = null;
      return const [];
    }
    _entries = const [];
    _ready = _load(_source!);
    return const [];
  }

  Future<void> _load(RecentSearchSource source) async {
    final turn = ++_turn;
    try {
      final raw = await source.read();
      final entries = _decode(raw);
      final rows = entries.isEmpty ? const <RecentSearchKey, SearchRow>{} : await source.resolve([for (final (key, _) in entries) key]);
      if (!ref.mounted || turn != _turn) return;
      _entries = [for (final entry in entries) if (rows.containsKey(entry.$1)) entry];
      state = [for (final (key, at) in _entries) RecentSearch(key: key, at: at, row: rows[key]!)];
    } on Object {
      // 읽지 못하면 비어 있는 것으로 본다
    }
  }

  /// 찾기 결과를 열었다. 맨 위로 올리고 10개까지 남긴다. 구간 애칭으로 찾은 노선은 평소의 노선 줄로 남는다
  Future<void> record(SearchRow opened) async {
    final row = opened.plain;
    final source = _source;
    final key = RecentSearchKey.of(row);
    if (source == null || key == null) return;
    await _ready;
    if (!ref.mounted) return;
    final at = ref.read(nowProvider)();
    _entries = [(key, at), for (final entry in _entries) if (entry.$1 != key) entry].take(recentSearchLimit).toList();
    final turn = ++_turn;
    final previous = {for (final item in state) item.key: item.row};
    // 연 줄을 바로 맨 위에 둔다. 맞은 까닭은 풀이가 끝나면 기본 부제로 바뀐다
    state = [
      for (final (entryKey, entryAt) in _entries)
        if ((entryKey == key ? row : previous[entryKey]) case final shown?) RecentSearch(key: entryKey, at: entryAt, row: shown),
    ];
    await _save(source);
    try {
      final rows = await source.resolve([for (final (entryKey, _) in _entries) entryKey]);
      if (!ref.mounted || turn != _turn) return;
      state = [
        for (final (entryKey, entryAt) in _entries)
          if (rows[entryKey] case final shown?) RecentSearch(key: entryKey, at: entryAt, row: shown),
      ];
    } on Object {
      // 풀지 못하면 연 줄 그대로 둔다
    }
  }

  /// 한 줄을 지운다. 되돌리기에 쓸 앞 목록을 돌려준다
  List<RecentSearch> remove(RecentSearch item) {
    final previous = state;
    _set([for (final other in state) if (other.key != item.key) other]);
    return previous;
  }

  /// 모두 지운다. 되돌리기에 쓸 앞 목록을 돌려준다
  List<RecentSearch> clearAll() {
    final previous = state;
    _set(const []);
    return previous;
  }

  /// 지우기 전 목록으로 되돌린다
  void restore(List<RecentSearch> items) => _set(items);

  void _set(List<RecentSearch> items) {
    ++_turn;
    state = List.unmodifiable(items);
    _entries = [for (final item in items) (item.key, item.at)];
    final source = _source;
    if (source != null) unawaited(_save(source));
  }

  Future<void> _save(RecentSearchSource source) async {
    try {
      await source.write(jsonEncode([
        for (final (key, at) in _entries)
          {
            'kind': key.kind,
            'id': key.id,
            if (key.lineId != null) 'lineId': key.lineId,
            if (key.routeId != null) 'routeId': key.routeId,
            't': at,
          },
      ]));
    } on Object {
      // 남기지 못해도 화면은 그대로다
    }
  }

  static List<(RecentSearchKey, int)> _decode(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return const [];
    }
    if (decoded is! List) return const [];
    final seen = <RecentSearchKey>{};
    final entries = <(RecentSearchKey, int)>[];
    for (final item in decoded) {
      if (item is! Map) continue;
      final kind = item['kind'];
      final id = item['id'];
      if (kind is! String || id is! String || !const {'line', 'node', 'archive', 'service', 'train'}.contains(kind)) continue;
      final lineId = item['lineId'];
      final routeId = item['routeId'];
      final key = RecentSearchKey(
        kind: kind,
        id: id,
        lineId: lineId is String ? lineId : null,
        routeId: routeId is String ? routeId : null,
      );
      if (!seen.add(key)) continue;
      final at = item['t'];
      entries.add((key, at is int ? at : 0));
      if (entries.length == recentSearchLimit) break;
    }
    return entries;
  }
}
