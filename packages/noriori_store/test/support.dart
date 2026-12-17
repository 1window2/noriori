import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart' show Ed25519;
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as s3;

/// 실제 판을 읽는 시험의 `skip` 값. 판 파일이 다 있으면 null(돌린다)이다.
///
/// 없으면 건너뛰는 까닭을 준다. 다만 `REQUIRE_PACK=1`(CI)이면 건너뛰지 않고 그 자리에서 실패한다:
/// 팩이 빠진 채 실제 판 시험이 조용히 0개 돈 것을 통과로 읽지 않게 한다 (9회차 점검 A02).
String? needsPack(Iterable<File> files, [String reason = '판이 없다']) {
  final missing = [for (final file in files) if (!file.existsSync()) file.path];
  if (missing.isEmpty) return null;
  if (Platform.environment['REQUIRE_PACK'] == '1') throw StateError('REQUIRE_PACK=1인데 판 파일이 없다: ${missing.join(', ')}');
  return reason;
}

/// 기간 표 행의 6열. [from]·[to]는 원문(EDTF)이고 4열은 그 하한·상한이다. 시작을 모르면 [from]을 비우고, 끝이 없으면 [to]가 `ongoing`이다.
Map<String, Object?> period6(String? from, [String to = 'ongoing']) {
  final f = from == null ? null : DateSpan.parse(from);
  final t = DateSpan.parse(to);
  return {
    'valid_from': from,
    'valid_from_lo': f?.lo ?? NetPeriod.minDate,
    'valid_from_hi': f?.hi ?? NetPeriod.minDate,
    'valid_to': to,
    'valid_to_lo': t.lo,
    'valid_to_hi': t.hi,
  };
}

/// 팩 표에 한 행을 넣는다. 적지 않은 열은 NULL이라, NOT NULL 열을 빠뜨리면 그 자리에서 드러난다.
void putRow(s3.Database db, String table, Map<String, Object?> values) => db.execute(
      'INSERT INTO $table (${values.keys.join(', ')}) VALUES (${List.filled(values.length, '?').join(', ')})',
      values.values.toList(),
    );

/// 계약대로 모든 표를 빈 채 만든 팩(`master.sqlite`, `names.sqlite`). 시험은 이 위에 필요한 행만 넣는다.
///
/// 표와 열은 앱이 읽는 계약(`pack_contract.g.dart`의 선언문)에서 나온다. 손으로 표를 만들면 앱이 읽는 표가 빠진 팩이 되어
/// 계약 검사에 걸린다. 팩의 `pack_contract`·`pack_meta`도 채워 둔다.
({String master, String names}) emptyPack(
  Directory dir, {
  void Function(s3.Database master)? master,
  void Function(s3.Database names)? names,
  String edition = 'test',
  String asOf = '2026-11-20',
  String floorDate = defaultFloorDate,
  int schema = packSchemaVersion,
  int minAppBuild = 0,
}) {
  String build(String name, List<String> ddl, void Function(s3.Database)? fill, {bool meta = false}) {
    final path = p.join(dir.path, name);
    final db = s3.sqlite3.open(path);
    try {
      ddl.forEach(db.execute);
      final tables = [
        for (final row in db.select("SELECT name FROM sqlite_schema WHERE type IN ('table', 'view') AND name NOT LIKE 'search#_%' ESCAPE '#' ORDER BY name"))
          row['name'] as String,
      ];
      for (final table in tables) {
        for (final column in db.select('SELECT name, type FROM pragma_table_xinfo(?) WHERE hidden = 0', [table])) {
          putRow(db, 'pack_contract', {'table_name': table, 'column_name': column['name'], 'type': column['type'] == '' ? 'TEXT' : column['type'], 'required': 1});
        }
      }
      if (meta) {
        for (final MapEntry(:key, :value) in {
          'edition': edition,
          'as_of': asOf,
          'floor_date': floorDate,
          'schema_version': '$schema',
          'min_app_build': '$minAppBuild',
        }.entries) {
          putRow(db, 'pack_meta', {'key': key, 'value': value});
        }
      }
      fill?.call(db);
    } finally {
      db.close();
    }
    return path;
  }

  return (
    master: build('master.sqlite', packMasterDdl, master, meta: true),
    names: build('names.sqlite', packNamesDdl, names),
  );
}

/// [emptyPack]을 붙인 연결. 닫는 것은 부른 쪽 몫이다.
Future<UserDb> attachPack(({String master, String names}) pack) async {
  final db = UserDb(openDirect(File(':memory:')));
  await db.customStatement("ATTACH 'file:${pack.master}?mode=ro&immutable=1' AS master");
  await db.customStatement("ATTACH 'file:${pack.names}?mode=ro&immutable=1' AS names");
  return db;
}

/// 작은 합성 팩: 역 둘(n_a, n_b)이 선 노선 하나(l_a). 실제 판의 복사는 한 시험에서만 한다.
/// [master]로 계약에 어긋난 팩(표를 지운 팩 등)을 만든다.
Map<String, Uint8List> packFiles(Directory scratch, {void Function(s3.Database master)? master, int minAppBuild = 0}) {
  final dir = scratch.createTempSync('pack');
  final pack = emptyPack(
    dir,
    minAppBuild: minAppBuild,
    master: (db) {
      putRow(db, 'line', {'id': 'l_a', 'type': 'rail'});
      putRow(db, 'route', {'id': 'r_a', 'line_id': 'l_a', 'role': 'main', 'from_node': 'n_a', 'to_node': 'n_b', 'via_nodes': '[]', 'closed': 0, 'map_coverage': 'full'});
      for (final (seq, id) in ['n_a', 'n_b'].indexed) {
        putRow(db, 'node', {'id': id, 'kind': 'station', 'group_id': 'g_$id', 'pref': '13'});
        putRow(db, 'route_stop', {
          'route_id': 'r_a',
          'seq': seq,
          'node_id': id,
          'km_cum': seq.toDouble(),
          'is_stop': 1,
          'is_end_point': 0,
          'km_estimated': 0,
          ...period6('1900-01-01'),
        });
      }
      master?.call(db);
    },
  );
  return {
    'master.sqlite': File(pack.master).readAsBytesSync(),
    'names.sqlite': File(pack.names).readAsBytesSync(),
    'rail.pmtiles': Uint8List.fromList([...utf8.encode('PMTiles'), 3, 0, 0, 0]),
  };
}

String manifestOf(Map<String, Uint8List> files, {required String edition, int schema = packSchemaVersion, int? minAppBuild}) =>
    jsonEncode({
      'edition': edition,
      'schema_version': schema,
      'min_app_build': ?minAppBuild,
      'files': {
        for (final MapEntry(:key, :value) in files.entries)
          key: {'sha256': sha256.convert(value).toString(), 'size': value.length},
      },
    });

final class MemoryAssets implements PackAssets {
  MemoryAssets(this.files, {required this.edition, this.schema = packSchemaVersion, this.minAppBuild, this.signed = false});

  final Map<String, Uint8List> files;
  String edition;
  final int schema;

  /// 매니페스트의 최소 앱 빌드. 없으면 적지 않는다.
  final int? minAppBuild;

  /// true이면 시험 키로 서명한 `manifest.json.sig`를 함께 돌려준다.
  final bool signed;

  /// 이 파일을 읽을 때 죽는다. 복사 도중의 강제 종료를 흉내 낸다.
  String? failOn;

  /// 복사할 때 나는 파일 오류. 공간 부족을 흉내 낸다.
  FileSystemException? failure;

  @override
  Future<Uint8List> fileBytes(String name) async {
    if (name == failOn) throw StateError('복사 중 종료');
    final error = failure;
    if (error != null) throw error;
    return files[name]!;
  }

  @override
  Future<String> manifestText() async => manifestOf(files, edition: edition, schema: schema, minAppBuild: minAppBuild);

  @override
  Future<String?> signatureText() async => signed ? testSign(utf8.encode(await manifestText())) : null;
}

/// 시험용 매니페스트 서명 키. 씨앗이 고정이라 공개 키도 늘 같다.
final _testKeys = Ed25519().newKeyPairFromSeed(List.filled(32, 7));

/// 시험 키의 공개 키(base64). `ColdStart.packKeys`·`PackFolder.publicKeys`에 넣는다.
Future<String> testPublicKey() async => base64.encode((await (await _testKeys).extractPublicKey()).bytes);

/// [manifest] 바이트에 시험 키로 단 서명(base64 한 줄).
Future<String> testSign(List<int> manifest) async =>
    base64.encode((await Ed25519().sign(manifest, keyPair: await _testKeys)).bytes);

/// 폴더에 이미 받아 둔 판을 만든다. 내려받은 판은 서명이 있어야 고르므로 [signed]이면 시험 키로 서명한다.
Future<void> installPack(
  Directory datasets,
  Map<String, Uint8List> files, {
  required String edition,
  int schema = packSchemaVersion,
  int? minAppBuild,
  bool signed = true,
}) async {
  final dir = Directory(p.join(datasets.path, edition))..createSync(recursive: true);
  for (final MapEntry(:key, :value) in files.entries) {
    File(p.join(dir.path, key)).writeAsBytesSync(value);
  }
  final manifest = manifestOf(files, edition: edition, schema: schema, minAppBuild: minAppBuild);
  File(p.join(dir.path, 'manifest.json')).writeAsStringSync(manifest);
  if (signed) File(p.join(dir.path, 'manifest.json.sig')).writeAsStringSync(await testSign(utf8.encode(manifest)));
}

/// 규칙이 아직 없는 자리. km10은 구간 수이고 메모가 `깨짐`이면 계산에 실패한다.
final class StubInterpreter implements RecordInterpreter {
  int rides = 0;

  /// 이 메모의 기록은 캐시 쓰기에서 실패한다. 공간 부족 같은 저장 실패를 흉내 낸다.
  static const unwritable = '쓰기 실패';

  @override
  RideDerived ride(Ride ride) {
    rides++;
    if (ride.note == '깨짐') throw StateError('깨짐');
    if (ride.note == unwritable) return duplicatedLegs(ride);
    return RideDerived(
      status: ResolveStatus.ok,
      km10: ride.legs.length,
      edges: [
        for (final leg in ride.legs)
          EdgeHit(edge: leg.seq, legSeq: leg.seq, unitOn: leg.seq, unitOff: leg.seq),
      ],
      legs: [
        for (final leg in ride.legs)
          LegDerived(seq: leg.seq, lineId: leg.lineId, routeId: leg.routeId, km10: 1),
      ],
    );
  }

  @override
  VisitDerived visit(Visit visit) {
    if (visit.note == '깨짐') throw StateError('깨짐');
    return VisitDerived(date: visit.dateInput, groupId: 'g_${visit.nodeId}');
  }
}

/// 기본 키가 겹쳐 쓰기에서 실패하는 결과.
RideDerived duplicatedLegs(Ride ride) => const RideDerived(
      status: ResolveStatus.ok,
      legs: [
        LegDerived(seq: 0, lineId: LineId('l'), routeId: RouteId('r'), km10: 1),
        LegDerived(seq: 0, lineId: LineId('l'), routeId: RouteId('r'), km10: 1),
      ],
    );

Ride sampleRide(String id, {String? note, int legs = 1, int? deletedAt}) => Ride(
      rideId: RideId(id),
      datasetVersion: '2026-11-02',
      createdAt: 1,
      updatedAt: 0,
      deviceId: 'd',
      note: note,
      deletedAt: deletedAt,
      trainName: 'はやぶさ3号',
      transferNodes: const [NodeId('n_b')],
      legs: [
        for (var seq = 0; seq < legs; seq++)
          RideLeg(
            seq: seq,
            lineId: const LineId('l_a'),
            routeId: const RouteId('r_a'),
            fromNode: const NodeId('n_a'),
            toNode: const NodeId('n_b'),
            lineLabel: '線',
            fromLabel: 'A',
            toLabel: 'B',
          ),
      ],
    );

Visit sampleVisit(String id, {String? note}) => Visit(
      visitId: VisitId(id),
      nodeId: const NodeId('n_a'),
      nodeLabel: 'A',
      nodeExplicit: true,
      createdAt: 1,
      updatedAt: 0,
      deviceId: 'd',
      note: note,
    );

/// 시험용 ZIP 묶음. [deflate]이면 DEFLATE(8), 아니면 STORED(0)로 넣는다. 이름은 UTF-8 플래그를 단다.
///
/// [declared]에 이름이 있으면 머리말과 중앙 디렉터리에 실제 크기 대신 그 값을 적는다(크기를 속인 묶음, zip bomb 시험).
/// [zip64]이면 중앙 디렉터리의 크기·자리와 끝 레코드를 모두 ZIP64 덧붙임·끝 레코드로 적는다(4 GiB 넘는 묶음의 꼴).
Uint8List zipOf(Map<String, List<int>> entries, {bool deflate = true, Map<String, int> declared = const {}, bool zip64 = false}) {
  final out = BytesBuilder();
  final central = BytesBuilder();
  void u16(BytesBuilder b, int v) => b.add([v & 0xff, v >> 8 & 0xff]);
  void u32(BytesBuilder b, int v) => b.add([v & 0xff, v >> 8 & 0xff, v >> 16 & 0xff, v >> 24 & 0xff]);
  void u64(BytesBuilder b, int v) {
    u32(b, v & 0xffffffff);
    u32(b, v ~/ 0x100000000);
  }

  for (final MapEntry(:key, :value) in entries.entries) {
    final name = utf8.encode(key);
    final data = deflate ? ZLibEncoder(raw: true).convert(value) : value;
    final method = deflate ? 8 : 0;
    final crc = crc32(value);
    final size = declared[key] ?? value.length;
    final offset = out.length;
    u32(out, 0x04034b50);
    u16(out, 20);
    u16(out, 0x800);
    u16(out, method);
    u32(out, 0);
    u32(out, crc);
    u32(out, data.length);
    u32(out, size);
    u16(out, name.length);
    u16(out, 0);
    out
      ..add(name)
      ..add(data);
    u32(central, 0x02014b50);
    u16(central, 20);
    u16(central, 20);
    u16(central, 0x800);
    u16(central, method);
    u32(central, 0);
    u32(central, crc);
    u32(central, zip64 ? 0xffffffff : data.length);
    u32(central, zip64 ? 0xffffffff : size);
    u16(central, name.length);
    u16(central, zip64 ? 28 : 0);
    u16(central, 0);
    u16(central, 0);
    u16(central, 0);
    u32(central, 0);
    u32(central, zip64 ? 0xffffffff : offset);
    central.add(name);
    if (zip64) {
      // 덧붙임 0x0001: 풀린 크기, 압축 크기, 머리말 자리 순서
      u16(central, 0x0001);
      u16(central, 24);
      u64(central, size);
      u64(central, data.length);
      u64(central, offset);
    }
  }
  final cdOffset = out.length;
  final cdSize = central.length;
  out.add(central.takeBytes());
  if (zip64) {
    final z64Offset = out.length;
    u32(out, 0x06064b50);
    u64(out, 44);
    u16(out, 45);
    u16(out, 45);
    u32(out, 0);
    u32(out, 0);
    u64(out, entries.length);
    u64(out, entries.length);
    u64(out, cdSize);
    u64(out, cdOffset);
    u32(out, 0x07064b50);
    u32(out, 0);
    u64(out, z64Offset);
    u32(out, 1);
  }
  u32(out, 0x06054b50);
  u16(out, 0);
  u16(out, 0);
  u16(out, zip64 ? 0xffff : entries.length);
  u16(out, zip64 ? 0xffff : entries.length);
  u32(out, zip64 ? 0xffffffff : cdSize);
  u32(out, zip64 ? 0xffffffff : cdOffset);
  u16(out, 0);
  return out.takeBytes();
}

final _crcTable = List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? 0xedb88320 ^ (c >> 1) : c >> 1;
  }
  return c;
});

/// ZIP의 CRC-32.
int crc32(List<int> bytes) {
  var c = 0xffffffff;
  for (final b in bytes) {
    c = _crcTable[(c ^ b) & 0xff] ^ (c >> 8);
  }
  return c ^ 0xffffffff;
}
