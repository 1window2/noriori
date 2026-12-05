import '../db/user_db.dart';
import 'pack_contract.g.dart';
import 'pack_folder.dart' show PackUnavailable;

/// 팩이 스스로 적어 둔 값(`master.pack_meta`). 기준일과 기준 시점은 앱의 상수가 아니라 여기서 온다.
final class PackMeta {
  const PackMeta({
    required this.edition,
    required this.asOf,
    required this.floorDate,
    required this.schemaVersion,
    required this.minAppBuild,
  });

  final String edition;

  /// 팩을 만든 기준 시점. 이날까지의 사실이 들어 있다.
  final String asOf;

  /// 기준일. 이보다 이른 탑승일은 날짜 모름이다 (DESIGN §4.6).
  final String floorDate;
  final int schemaVersion;

  /// 이 팩을 읽을 수 있는 가장 낮은 앱 빌드 번호.
  final int minAppBuild;

  static final _read = Expando<PackMeta>('pack meta');

  /// 붙인 팩의 값. 세션 동안 팩은 바뀌지 않으므로 연결마다 한 번만 읽는다.
  static Future<PackMeta> of(UserDb db) async => _read[db] ??= await _load(db);

  static Future<PackMeta> _load(UserDb db) async {
    final values = {
      for (final row in await db.customSelect('SELECT key, value FROM master.pack_meta').get())
        row.read<String>('key'): row.read<String>('value'),
    };
    String need(String key) => values[key] ?? (throw PackUnavailable('pack_meta에 $key가 없다'));
    return PackMeta(
      edition: need('edition'),
      asOf: need('as_of'),
      floorDate: need('floor_date'),
      schemaVersion: int.parse(need('schema_version')),
      minAppBuild: int.parse(need('min_app_build')),
    );
  }
}

/// 붙인 팩이 이 앱이 읽는 표와 열을 모두 가졌는지 한 번 본다 (팩 계약, ARCHITECTURE §4.3).
///
/// 팩은 자기가 가진 표·열을 `pack_contract`에 적어 온다. 앱이 읽는 목록은 같은 선언(tools/schema.py)에서 만든
/// `pack_contract.g.dart`다. 하나라도 모자라거나 스키마 판·최소 앱 빌드가 맞지 않으면 [PackUnavailable]이다.
/// 읽는 쪽([PackReader]·[NetworkReader])은 표와 열이 있는지 묻지 않는다: 여기서 걸러졌기 때문이다.
Future<PackMeta> checkPackContract(UserDb db, {required int appBuild}) async {
  Future<Set<String>> held(String schema) async {
    try {
      return {
        for (final row in await db.customSelect('SELECT table_name, column_name FROM $schema.pack_contract').get())
          '${row.read<String>('table_name')}.${row.read<String>('column_name')}',
      };
    } on Object catch (e) {
      if (!'$e'.contains('no such table')) rethrow;
      throw PackUnavailable('$schema 팩에 계약 표가 없다');
    }
  }

  final missing = <String>[];
  for (final (schema, tables) in [('master', packMasterTables), ('names', packNamesTables)]) {
    final have = await held(schema);
    for (final MapEntry(key: table, value: columns) in tables.entries) {
      for (final column in columns) {
        if (!have.contains('$table.$column')) missing.add('$schema.$table.$column');
      }
    }
  }
  if (missing.isNotEmpty) {
    throw PackUnavailable('팩 계약에 없는 표·열 ${missing.length}: ${missing.take(5).join(', ')}');
  }
  final PackMeta meta;
  try {
    meta = await PackMeta.of(db);
  } on FormatException catch (e) {
    throw PackUnavailable('pack_meta를 읽을 수 없다: ${e.message}');
  }
  if (meta.schemaVersion != packSchemaVersion) throw PackUnavailable('팩의 스키마가 ${meta.schemaVersion}이다');
  if (meta.minAppBuild > appBuild) throw PackUnavailable('팩이 앱 빌드 ${meta.minAppBuild} 이상을 요구한다');
  return meta;
}
