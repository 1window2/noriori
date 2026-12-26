import 'package:drift/drift.dart';
import 'package:noriori_core/noriori_core.dart';

import '../db/user_db.dart';
import 'network_reader.dart' show periodColumns, periodOfRow, sqlMarks;

/// 열람 전용 역 하나 (`archive_stop`).
final class ArchiveStation {
  const ArchiveStation({required this.id, required this.period, this.lineId, this.routeId, this.after, this.before, this.node});

  final String id;
  final NetPeriod period;
  final String? lineId;
  final String? routeId;

  /// 앞뒤 역.
  final String? after;
  final String? before;

  /// 같은 자리의 기록할 수 있는 역.
  final String? node;
}

/// 역 상세(DESIGN §8.4)가 선로망과 이름표 밖에서 읽는 것: 도도부현, 별칭, 열람 전용 역.
final class StationReader {
  const StationReader(this._db);

  final UserDb _db;

  /// 역마다 도도부현(JIS 코드). 없으면 넣지 않는다.
  Future<Map<String, int>> prefs(Iterable<String> nodes) async {
    final list = nodes.toSet().toList();
    if (list.isEmpty) return const {};
    final rows = await _db.customSelect(
      'SELECT id, pref FROM master.node_public WHERE id IN (${sqlMarks(list.length)})',
      variables: [for (final id in list) Variable.withString(id)],
    ).get();
    return {for (final row in rows) row.read<String>('id'): ?int.tryParse(row.read<String>('pref'))};
  }

  /// 역의 별칭(`alias`: 통칭과 다른 표기, `old_title`: 옛 이름). 노리츠부시 표기처럼 찾는 데만 쓰는 것은 뺀다.
  Future<({List<({String lang, String text})> other, List<({String lang, String text})> old})> aliases(Iterable<String> nodes) async {
    final list = nodes.toSet().toList();
    if (list.isEmpty) return (other: const <({String lang, String text})>[], old: const <({String lang, String text})>[]);
    final rows = await _db.customSelect(
      "SELECT DISTINCT kind, lang, text FROM names.alias WHERE entity_type = 'node' AND kind IN ('alias', 'old_title') "
      'AND entity_id IN (${sqlMarks(list.length)}) ORDER BY rowid',
      variables: [for (final id in list) Variable.withString(id)],
    ).get();
    List<({String lang, String text})> of(String kind) => [
          for (final row in rows)
            if (row.read<String>('kind') == kind) (lang: row.read('lang'), text: row.read('text')),
        ];
    return (other: of('alias'), old: of('old_title'));
  }

  /// 열람 전용 역. 이 판에 없으면 null이다.
  Future<ArchiveStation?> archive(String id) async {
    final row = await _db.customSelect(
      'SELECT id, line_id, route_id, after_id, before_id, node_id, $periodColumns FROM master.archive_stop WHERE id = ?',
      variables: [Variable.withString(id)],
    ).getSingleOrNull();
    if (row == null) return null;
    return ArchiveStation(
      id: id,
      period: periodOfRow(row),
      lineId: row.readNullable('line_id'),
      routeId: row.readNullable('route_id'),
      after: row.readNullable('after_id'),
      before: row.readNullable('before_id'),
      node: row.readNullable('node_id'),
    );
  }
}
