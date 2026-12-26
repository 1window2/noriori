import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 팩 계약: 앱이 읽는 표와 열(`pack_contract.g.dart`, tools/schema.py의 선언에서 생성)이 붙인 팩에 모두 있어야 한다.
/// 앱은 표·열이 있는지 묻지 않고 읽는다. 어긋난 팩은 붙인 직후의 검사 한 번에서 걸러진다 (10회차, 9회차 점검 A06).
void main() {
  late Directory scratch;

  setUp(() {
    scratch = Directory.systemTemp.createTempSync('contract');
    addTearDown(() => scratch.deleteSync(recursive: true));
  });

  // 앱 빌드 기본값은 지금 앱 팩이 요구하는 최소 앱 빌드(tools/schema.py MIN_APP_BUILD 15, 팩 스키마 10)다
  Future<PackMeta> check(({String master, String names}) pack, {int appBuild = 15}) async {
    final db = await attachPack(pack);
    addTearDown(db.close);
    return checkPackContract(db, appBuild: appBuild);
  }

  Matcher unavailable(String part) => throwsA(isA<PackUnavailable>().having((e) => e.reason, 'reason', contains(part)));

  test('계약대로 만든 빈 팩은 검사를 지나고 읽힌다', () async {
    final pack = emptyPack(scratch);
    final meta = await check(pack);
    expect(meta.schemaVersion, packSchemaVersion);
    expect(meta.floorDate, '1950-01-01');
    final db = await attachPack(pack);
    addTearDown(db.close);
    // 표가 다 있으니 행이 없어도 읽는 쪽은 예외 없이 빈 값을 준다
    final data = await NetworkReader(db).read();
    expect(data.routes, isEmpty);
    expect(data.kmPeriods, isEmpty);
    expect(data.stationNumbers, isEmpty);
    final reader = PackReader(db);
    expect((await reader.summary()).stations, 0);
    expect(await reader.routeLinks('r'), isEmpty);
    expect(await reader.routeParallels('r'), isEmpty);
    expect(await reader.archiveStops('r'), isEmpty);
    expect(await reader.tempWindows('r'), isEmpty);
    expect(await reader.pastTempMarks(['n'], 'l', routeId: 'r'), isEmpty);
    expect(await reader.movedNotes(['n']), isEmpty);
    expect((await reader.importNames()).nodes, isEmpty);
    expect((await reader.exportNames()).nodes, isEmpty);
    expect(await reader.search('東京'), isEmpty);
  });

  test('앱이 읽는 표가 빠진 팩은 쓰지 않는다', () async {
    final pack = emptyPack(scratch, master: (db) => db.execute("DELETE FROM pack_contract WHERE table_name = 'route_stop_gap'"));
    await expectLater(check(pack), unavailable('master.route_stop_gap.'));
  });

  test('앱이 읽는 열이 빠진 팩은 쓰지 않는다', () async {
    final pack = emptyPack(
      scratch,
      names: (db) => db.execute("DELETE FROM pack_contract WHERE table_name = 'name' AND column_name = 'valid_to_lo'"),
    );
    await expectLater(check(pack), unavailable('names.name.valid_to_lo'));
  });

  test('계약 표가 없는 팩(옛 스키마)은 쓰지 않는다', () async {
    final pack = emptyPack(scratch, master: (db) => db.execute('DROP TABLE pack_contract'));
    await expectLater(check(pack), unavailable('계약 표가 없다'));
  });

  test('스키마 판이 다른 팩은 쓰지 않는다', () async {
    await expectLater(check(emptyPack(scratch, schema: packSchemaVersion + 1)), unavailable('스키마'));
  });

  test('팩이 요구하는 앱 빌드보다 낮은 앱은 그 팩을 쓰지 않는다', () async {
    final pack = emptyPack(scratch, minAppBuild: 5);
    await expectLater(check(pack, appBuild: 4), unavailable('앱 빌드 5'));
    expect((await check(pack, appBuild: 5)).minAppBuild, 5);
  });

  test('redirect 표(id_redirect)가 계약에 들고, 행을 선로망에 싣는다 (DESIGN §2.10, ARCHITECTURE §7.3 #2)', () async {
    expect(packMasterTables['id_redirect'], ['old_id', 'kind', 'mode', 'new_id']);
    await expectLater(
      check(emptyPack(scratch.createTempSync('nocontract'), master: (db) => db.execute("DELETE FROM pack_contract WHERE table_name = 'id_redirect'"))),
      unavailable('master.id_redirect.'),
    );
    final pack = emptyPack(scratch.createTempSync('rows'), master: (db) {
      for (final (old, kind, mode, target) in [
        ('n_old', 'node', 'redirect', 'n_new'),
        ('n_both', 'node', 'split', 'n_east'),
        ('n_both', 'node', 'split', 'n_west'),
        ('l_gone', 'line', 'tombstone', null),
      ]) {
        putRow(db, 'id_redirect', {'old_id': old, 'kind': kind, 'mode': mode, 'new_id': target});
      }
    });
    await check(pack);
    final db = await attachPack(pack);
    addTearDown(db.close);
    final rows = (await NetworkReader(db).read()).redirects;
    expect([for (final row in rows) (row.oldId, row.kind, row.mode, row.newId)], [
      ('n_old', 'node', RedirectMode.redirect, 'n_new'),
      ('n_both', 'node', RedirectMode.split, 'n_east'),
      ('n_both', 'node', RedirectMode.split, 'n_west'),
      ('l_gone', 'line', RedirectMode.tombstone, null),
    ]);
  });

  test('팩이 적어 둔 값이 모자라면 쓰지 않는다', () async {
    final pack = emptyPack(scratch, master: (db) => db.execute("DELETE FROM pack_meta WHERE key = 'floor_date'"));
    await expectLater(check(pack), unavailable('floor_date'));
  });

  test('읽는 코드에 표·열 탐침이 없다', () {
    // 탐침이 돌아오면 표가 빠진 팩이 「없는 자료」로 조용히 넘어간다
    final probe = RegExp(r'sqlite_master|sqlite_schema|pragma_table_info|pragma_table_xinfo|_hasTable|_hasColumn|_hasNames');
    for (final file in Directory('lib/src/pack').listSync().whereType<File>()) {
      if (!file.path.endsWith('.dart') || file.path.endsWith('.g.dart')) continue;
      expect(probe.allMatches(file.readAsStringSync()).map((m) => m[0]), isEmpty, reason: file.path);
    }
  });

  group('실제 팩', () {
    final master = File('../../apps/noriori/assets/pack/master.sqlite');
    final names = File('../../apps/noriori/assets/pack/names.sqlite');
    final skip = needsPack([master, names], '앱 팩이 없다');

    test('앱 팩이 계약 검사를 지난다', () async {
      final meta = await check((master: master.absolute.path, names: names.absolute.path));
      expect(meta.schemaVersion, packSchemaVersion);
      expect(meta.asOf, matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')));
    }, skip: skip);

    test('팩에 실제로 있는 표·열이 팩의 계약 표와 같고, 앱이 읽는 목록을 모두 품는다', () {
      for (final (file, tables) in [(master, packMasterTables), (names, packNamesTables)]) {
        final db = sqlite3.open(file.path, mode: OpenMode.readOnly);
        addTearDown(db.close);
        final real = <String>{};
        for (final row in db.select("SELECT name FROM sqlite_schema WHERE type IN ('table', 'view') AND name NOT LIKE 'search#_%' ESCAPE '#'")) {
          for (final column in db.select('SELECT name FROM pragma_table_xinfo(?) WHERE hidden = 0', [row['name']])) {
            real.add('${row['name']}.${column['name']}');
          }
        }
        final declared = {
          for (final row in db.select('SELECT table_name, column_name FROM pack_contract')) '${row['table_name']}.${row['column_name']}',
        };
        expect(declared.difference(real), isEmpty, reason: '${file.path}: 계약 표에만 있다');
        expect(real.difference(declared), isEmpty, reason: '${file.path}: 계약 표에 없다');
        final reads = {
          for (final MapEntry(:key, :value) in tables.entries)
            for (final column in value) '$key.$column',
        };
        expect(reads.difference(declared), isEmpty, reason: '${file.path}: 앱이 읽는데 팩에 없다');
      }
    }, skip: skip);
  });
}
