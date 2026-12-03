import 'dart:io';

import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

/// 앱은 옛 판·시험용 작은 판을 견디려고 표와 열이 있는지 물어본 뒤 읽는다(pack_reader·network_reader의 탐침).
/// 그래서 팩에서 표가 빠져도 예외 없이 「없는 자료」로 넘어간다. 실제 팩에는 그 표·열이 모두 있어야 한다는 계약을 여기서 본다
/// (9회차 점검 A06: 빌드가 표를 빼거나 이름을 바꾸면 화면이 조용히 비는 것을 막는다). 판이 없으면 건너뛴다.
void main() {
  final master = File('../../apps/noriori/assets/pack/master.sqlite');
  final names = File('../../apps/noriori/assets/pack/names.sqlite');
  final skip = master.existsSync() && names.existsSync() ? null : '앱 팩이 없다';

  // 탐침 뒤에서 읽는 표 (network_reader.dart)
  const masterTables = [
    'line_period', 'line_dup', 'route_stop_gap', 'route_stop_select', 'edge_km_era', 'edge_one_way', 'stop_direction',
    'season_off', 'season_rule', 'edge_km_period', 'service_edition',
    // pack_reader.dart
    'archive_node_link', 'bus_section', 'node_move', 'route_link_carryover', 'route_link_reverse', 'route_stop_carryover',
    'route_temp_window', 'route_parallel', 'archive_stop',
  ];
  const namesTables = ['import_station', 'name_route', 'stop_mark', 'stop_mark_route'];
  const masterColumns = {'archive_stop': 'node_id', 'route_parallel': 'same_licence'};

  Set<String> tablesOf(Database db) => {
        for (final row in db.select("SELECT name FROM sqlite_master WHERE type = 'table'")) row['name'] as String,
      };

  test('탐침 뒤에서 읽는 표와 열이 실제 팩에 모두 있다', () {
    final m = sqlite3.open(master.path, mode: OpenMode.readOnly);
    final n = sqlite3.open(names.path, mode: OpenMode.readOnly);
    addTearDown(m.dispose);
    addTearDown(n.dispose);
    expect(masterTables.where((t) => !tablesOf(m).contains(t)), isEmpty, reason: 'master.sqlite에 없는 표');
    expect(namesTables.where((t) => !tablesOf(n).contains(t)), isEmpty, reason: 'names.sqlite에 없는 표');
    for (final MapEntry(key: table, value: column) in masterColumns.entries) {
      final columns = {for (final row in m.select('PRAGMA table_info("$table")')) row['name'] as String};
      expect(columns, contains(column), reason: '$table.$column');
    }
  }, skip: skip);

  test('탐침 목록이 코드와 같다', () {
    // 탐침을 더하고 이 목록을 잊으면 계약에서 빠진다. 코드에서 이름을 다시 모아 견준다
    final source = [
      File('lib/src/pack/pack_reader.dart').readAsStringSync(),
      File('lib/src/pack/network_reader.dart').readAsStringSync(),
    ].join('\n');
    final probed = <String>{
      for (final m in RegExp(r"_hasTable\('([a-z_]+)'\)").allMatches(source)) m[1]!,
      for (final m in RegExp(r"_hasColumn\('([a-z_]+)'").allMatches(source)) m[1]!,
      for (final m in RegExp(r"has\('([a-z_]+)'\)").allMatches(source)) m[1]!,
      for (final m in RegExp(r"type = 'table' AND name = '([a-z_]+)'").allMatches(source)) m[1]!,
    };
    final probedNames = {for (final m in RegExp(r"_hasNames\('([a-z_]+)'\)").allMatches(source)) m[1]!};
    expect(probed.difference(namesTables.toSet()), masterTables.toSet());
    expect(probedNames, namesTables.toSet());
  });
}
