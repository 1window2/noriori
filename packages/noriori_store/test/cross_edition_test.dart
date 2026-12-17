import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as s3;
import 'package:test/test.dart';

import 'support.dart';

// 판 사이 재해석 (ARCHITECTURE §7.3 #3, DESIGN §2.10). 실제 팩(build/pack-master.sqlite·names.sqlite)을 옛 판으로 두고,
// 그 사본에 ① 손대지 않은 구간 ② 1:1 redirect 개명(노드, 노선·계통) ③ 1:N split ④ 묘비 ⑤ 최소 앱 빌드 상향을 넣은 새 판을 만든다.
// 전 계통 × 여러 날짜(1950·1980·2000년대·현행)의 합성 기록을 옛 판으로 저장한 뒤 새 판으로 콜드 스타트해 캐시를 다시 해석하고,
//   손대지 않은 기록은 두 판에서 상태·거리·지난 구간·역이 같고, 개명된 ID의 기록은 원본 ID 그대로 같게(ID만 새 이름으로) 풀리며,
//   split 기록은 needs_input, 묘비 기록은 invalid이고, 최소 앱 빌드를 넘는 판은 고르지도 받지도 않는지 본다.

const _e1 = '2030-01-01';
const _e2 = '2030-01-02';
const _e3 = '2030-01-03';
const _appBuild = 50;
const _dates = ['1955-06-15', '1985-06-15', '2005-06-15', '2026-11-01'];
final _tiles = Uint8List.fromList([...utf8.encode('PMTiles'), 3, 0, 0, 0]);

/// 그 판의 해석 결과를 견줄 글자열. [id]로 ID를 옮겨 적는다(개명된 ID의 기록을 새 판과 견줄 때).
String signature(RideDerived d, [String Function(String) id = _same]) => [
      d.status.wire,
      d.date,
      d.km10,
      d.effectiveLo,
      d.effectiveHi,
      d.pendingMeters,
      for (final leg in d.legs) 'L${leg.seq}/${id(leg.lineId)}/${id(leg.routeId)}/${leg.km10}',
      for (final e in d.edges) 'E${e.edge}/${e.legSeq}/${e.unitOn}/${e.unitOff}',
      for (final n in d.nodes) 'N${id(n.node)}/${n.role.wire}',
    ].join('|');

String _same(String id) => id;

/// 두 DB의 모든 글자 칸에서 ID를 낱말 단위로 바꾼다(`n_abc`는 바꾸되 `n_abc_def`는 그대로). JSON 목록 칸(via_nodes 등)도 같다.
void renameIds(s3.Database db, Map<String, String> map) {
  final pattern = RegExp('(?<![a-z0-9_])(${map.keys.map(RegExp.escape).join('|')})(?![a-z0-9_])');
  db.createFunction(
    functionName: 'xe_rename',
    argumentCount: const s3.AllowedArgumentCount(1),
    deterministic: true,
    function: (args) {
      final value = args[0];
      return value is String ? value.replaceAllMapped(pattern, (m) => map[m[1]]!) : value;
    },
  );
  final tables = [
    for (final row in db.select("SELECT name FROM sqlite_schema WHERE type = 'table' AND name NOT LIKE 'sqlite#_%' ESCAPE '#' "
        "AND name NOT LIKE 'search#_%' ESCAPE '#' AND name <> 'pack_contract'"))
      row['name'] as String,
  ];
  for (final table in tables) {
    for (final column in db.select('SELECT name, type FROM pragma_table_info(?)', [table])) {
      final type = column['type'] as String;
      if (type != 'TEXT' && type.isNotEmpty) continue;
      final name = column['name'] as String;
      final like = [for (final _ in map.keys) '"$name" LIKE ?'].join(' OR ');
      db.execute('UPDATE "$table" SET "$name" = xe_rename("$name") WHERE $like', [for (final key in map.keys) '%$key%']);
    }
  }
}

final class Plan {
  Plan(this.samples, this.v1);

  /// 합성 기록(원본 ID)과 옛 판의 해석.
  final List<Ride> samples;
  final Map<String, RideDerived> v1;
  late final String renamedNode;
  late final String renamedRoute;
  late final String renamedLine;
  late final String splitNode;
  late final String deadNode;

  Map<String, String> get renames => {
        renamedNode: '${renamedNode}_renamed',
        renamedRoute: '${renamedRoute}_renamed',
        renamedLine: '${renamedLine}_renamed',
        splitNode: '${splitNode}_east',
        deadNode: '${deadNode}_rebuilt',
      };

  String moved(String id) => renames[id] ?? id;
}

Future<Network> readNetwork(String master) async {
  final db = UserDb(openDirect(File(':memory:')));
  try {
    await db.customStatement("ATTACH 'file:$master?mode=ro&immutable=1' AS master");
    return Network(await NetworkReader(db).read());
  } finally {
    await db.close();
  }
}

/// 전 계통의 대표 구간 × 날짜. 계통마다 앞쪽 짧은 구간과 가운데–끝 구간.
List<Ride> syntheticRides(Network network) {
  final out = <Ride>[];
  final ids = network.routes.keys.toList()..sort();
  for (final routeId in ids) {
    final route = network.routes[routeId]!;
    final nodes = <String>[];
    for (final stop in network.stops(routeId)) {
      if (!stop.isStop || !network.data.publicNodes.contains(stop.node)) continue;
      if (!nodes.contains(stop.node)) nodes.add(stop.node);
    }
    if (nodes.length < 2) continue;
    final pairs = {
      (nodes.first, nodes[nodes.length > 2 ? 2 : 1]),
      (nodes[nodes.length ~/ 2], nodes.last),
    };
    for (final (index, (from, to)) in pairs.indexed) {
      if (from == to) continue;
      for (final date in _dates) {
        out.add(Ride(
          rideId: RideId('x-$routeId-$index-$date'),
          datasetVersion: _e1,
          createdAt: DateTime.utc(2026, 12, 1).millisecondsSinceEpoch,
          updatedAt: 1,
          deviceId: 'cross',
          dateInput: date,
          legs: [
            RideLeg(
              seq: 0,
              lineId: LineId(route.lineId),
              routeId: RouteId(routeId),
              fromNode: NodeId(from),
              toNode: NodeId(to),
              lineLabel: route.lineId,
              fromLabel: from,
              toLabel: to,
            ),
          ],
        ));
      }
    }
  }
  return out;
}

/// 고칠 대상을 옛 판의 해석에서 고른다. 모두 2000년대 날짜에 정상 해석되는 서로 다른 기록의 끝 역·계통이다.
void pickTargets(Plan plan) {
  final ok = [
    for (final ride in plan.samples)
      if (ride.dateInput == '2005-06-15' && plan.v1[ride.id]!.status == ResolveStatus.ok) ride,
  ];
  final used = <String>{};
  Ride next(bool Function(Ride ride) fits) {
    final ride = ok.firstWhere((ride) {
      final leg = ride.legs.single;
      return !used.contains(leg.routeId) && !used.contains(leg.fromNode) && !used.contains(leg.toNode) && fits(ride);
    });
    final leg = ride.legs.single;
    used.addAll([leg.routeId, leg.lineId, leg.fromNode, leg.toNode]);
    return ride;
  }

  plan.renamedNode = next((_) => true).legs.single.fromNode;
  final routed = next((_) => true).legs.single;
  plan.renamedRoute = routed.routeId;
  plan.renamedLine = routed.lineId;
  plan.splitNode = next((_) => true).legs.single.toNode;
  plan.deadNode = next((_) => true).legs.single.fromNode;
}

Uint8List editPack(File source, Directory dir, String name, void Function(s3.Database db) edit) {
  final path = p.join(dir.path, name);
  source.copySync(path);
  final db = s3.sqlite3.open(path);
  try {
    edit(db);
  } finally {
    db.close();
  }
  return File(path).readAsBytesSync();
}

void setMeta(s3.Database db, Map<String, String> values) {
  for (final MapEntry(:key, :value) in values.entries) {
    db.execute('UPDATE pack_meta SET value = ? WHERE key = ?', [value, key]);
  }
}

void main() {
  final master = File('../../build/pack-master.sqlite');
  final names = File('../../build/names.sqlite');
  final skip = needsPack([master, names], '실제 판이 없다 (tools/all.sh)');

  group('판 사이 재해석 (ARCHITECTURE §7.3 #3)', () {
    late Directory scratch;
    late Plan plan;
    late Map<String, Uint8List> v1Files;
    late Map<String, Uint8List> v2Files;
    late Map<String, Uint8List> v3Files;
    late Network v2;
    late Map<String, RideDerived> v2Direct;
    late String key;

    setUpAll(() async {
      if (skip != null) return;
      key = await testPublicKey();
      scratch = Directory.systemTemp.createTempSync('cross-edition');
      // 옛 판: 실제 팩 그대로(판 이름만 시험용)
      v1Files = {
        'master.sqlite': editPack(master, scratch, 'v1-master.sqlite', (db) => setMeta(db, {'edition': _e1, 'min_app_build': '1'})),
        'names.sqlite': names.readAsBytesSync(),
        'rail.pmtiles': _tiles,
      };
      final v1 = await readNetwork(p.join(scratch.path, 'v1-master.sqlite'));
      final rides = syntheticRides(v1);
      final interpreter = RideInterpreter(v1);
      plan = Plan(rides, {for (final ride in rides) ride.id: interpreter.ride(ride)});
      pickTargets(plan);
      // 새 판: ID를 바꾸고 redirect를 단다
      final renames = plan.renames;
      v2Files = {
        'master.sqlite': editPack(master, scratch, 'v2-master.sqlite', (db) {
          renameIds(db, renames);
          setMeta(db, {'edition': _e2, 'min_app_build': '1'});
          for (final (old, kind, mode, target) in [
            (plan.renamedNode, 'node', 'redirect', renames[plan.renamedNode]),
            (plan.renamedRoute, 'route', 'redirect', renames[plan.renamedRoute]),
            (plan.renamedLine, 'line', 'redirect', renames[plan.renamedLine]),
            (plan.splitNode, 'node', 'split', '${plan.splitNode}_east'),
            (plan.splitNode, 'node', 'split', '${plan.splitNode}_west'),
            (plan.deadNode, 'node', 'tombstone', null),
          ]) {
            putRow(db, 'id_redirect', {'old_id': old, 'kind': kind, 'mode': mode, 'new_id': target});
          }
        }),
        'names.sqlite': editPack(names, scratch, 'v2-names.sqlite', (db) => renameIds(db, renames)),
        'rail.pmtiles': _tiles,
      };
      // 앱보다 새 빌드를 요구하는 판
      v3Files = {
        'master.sqlite': editPack(File(p.join(scratch.path, 'v2-master.sqlite')), scratch, 'v3-master.sqlite',
            (db) => setMeta(db, {'edition': _e3, 'min_app_build': '${_appBuild + 1}'})),
        'names.sqlite': v2Files['names.sqlite']!,
        'rail.pmtiles': _tiles,
      };
      v2 = await readNetwork(p.join(scratch.path, 'v2-master.sqlite'));
      final second = RideInterpreter(v2);
      v2Direct = {for (final ride in plan.samples) ride.id: second.ride(ride)};
    });

    tearDownAll(() {
      if (skip == null) scratch.deleteSync(recursive: true);
    });

    bool touches(RideDerived d, Ride ride, Set<String> ids) =>
        ride.legs.any((leg) => ids.contains(leg.lineId) || ids.contains(leg.routeId) || ids.contains(leg.fromNode) || ids.contains(leg.toNode)) ||
        d.legs.any((leg) => ids.contains(leg.lineId) || ids.contains(leg.routeId)) ||
        d.nodes.any((hit) => ids.contains(hit.node));

    bool endsAt(Ride ride, String node) => ride.legs.any((leg) => leg.fromNode == node || leg.toNode == node);

    test('합성 기록은 전 계통 × 4개 날짜이고 옛 판에서 대부분 풀린다', () {
      expect(plan.samples.length, greaterThan(8000));
      final routes = {for (final ride in plan.samples) ride.legs.single.routeId};
      expect(routes.length, greaterThan(1300));
      final ok = plan.v1.values.where((d) => d.status == ResolveStatus.ok).length;
      expect(ok, greaterThan(plan.samples.length ~/ 3));
      for (final date in _dates) {
        expect(plan.samples.where((ride) => ride.dateInput == date), isNotEmpty, reason: date);
      }
    }, skip: skip);

    test('손대지 않은 기록은 두 판에서 상태·거리·지난 구간·역이 모두 같다', () {
      final changed = plan.renames.keys.toSet();
      var same = 0;
      for (final ride in plan.samples) {
        final before = plan.v1[ride.id]!;
        if (touches(before, ride, changed)) continue;
        expect(signature(v2Direct[ride.id]!), signature(before), reason: ride.id);
        same++;
      }
      expect(same, greaterThan(plan.samples.length * 9 ~/ 10));
    }, skip: skip);

    test('1:1 redirect 기록은 원본 ID 그대로 새 ID로 풀린다(지나기만 한 기록 포함)', () {
      final moved = {plan.renamedNode, plan.renamedRoute, plan.renamedLine};
      var endpoint = 0;
      var mapped = 0;
      for (final ride in plan.samples) {
        final before = plan.v1[ride.id]!;
        if (endsAt(ride, plan.splitNode) || endsAt(ride, plan.deadNode)) continue;
        if (!touches(before, ride, plan.renames.keys.toSet())) continue;
        expect(signature(v2Direct[ride.id]!), signature(before, plan.moved), reason: ride.id);
        mapped++;
        final leg = ride.legs.single;
        if (before.status == ResolveStatus.ok &&
            (moved.contains(leg.routeId) || moved.contains(leg.lineId) || moved.contains(leg.fromNode) || moved.contains(leg.toNode))) {
          endpoint++;
        }
      }
      expect(endpoint, greaterThan(0), reason: '개명된 ID를 직접 가리키는 정상 기록');
      expect(mapped, greaterThan(endpoint), reason: '개명된 노선의 다른 계통·개명된 역을 지나기만 한 기록도 있다');
      // 개명된 노드의 기록 하나: 새 판에서 ok이고 펼친 역에 새 ID가 있다
      final sample = plan.samples.firstWhere((ride) =>
          ride.legs.single.fromNode == plan.renamedNode && plan.v1[ride.id]!.status == ResolveStatus.ok);
      final after = v2Direct[sample.id]!;
      expect(after.status, ResolveStatus.ok);
      expect(after.nodes.first.node, plan.renames[plan.renamedNode]);
      expect(sample.legs.single.fromNode, plan.renamedNode, reason: '원본 기록은 옛 ID 그대로');
    }, skip: skip);

    test('split 기록은 needs_input, 묘비 기록은 invalid', () {
      final split = plan.samples.where((ride) => endsAt(ride, plan.splitNode) && !endsAt(ride, plan.deadNode)).toList();
      final dead = plan.samples.where((ride) => endsAt(ride, plan.deadNode)).toList();
      expect(split, isNotEmpty);
      expect(dead, isNotEmpty);
      for (final ride in split) {
        expect(v2Direct[ride.id]!.status, ResolveStatus.needsInput, reason: ride.id);
      }
      for (final ride in dead) {
        expect(v2Direct[ride.id]!.status, ResolveStatus.invalid, reason: ride.id);
      }
      final leg = split.first.legs.single;
      final node = leg.fromNode == plan.splitNode ? leg.fromNode : leg.toNode;
      final expansion = RouteResolver(v2).record(leg.routeId, node, node == leg.fromNode ? leg.toNode : leg.fromNode);
      expect(expansion.reason, ExpandReason.splitId);
      expect(expansion.candidates, ['${plan.splitNode}_east', '${plan.splitNode}_west']);
    }, skip: skip);

    test('콜드 스타트: 옛 판으로 저장한 기록을 새 판이 다시 해석하고 원본은 그대로 둔다', () async {
      final support = Directory(p.join(scratch.path, 'app'));
      final paths = StorePaths(support);
      var clock = 1000;
      ColdStart start(Map<String, Uint8List> assets, String edition) => ColdStart(
            paths: paths,
            assets: MemoryAssets(assets, edition: edition),
            appBuild: _appBuild,
            interpreter: (db) async => RideInterpreter(Network(await NetworkReader(db).read())),
            now: () => clock++,
            connect: openDirect,
            packKeys: [key],
          );
      Future<Map<String, ({String resolveStatus, int? km10, String? effectiveHi})>> caches(AppSession session) async => {
            for (final row in await session.db.customSelect('SELECT ride_id, resolve_status, km10, effective_hi FROM ride_cache').get())
              row.read<String>('ride_id'): (
                resolveStatus: row.read<String>('resolve_status'),
                km10: row.read<int?>('km10'),
                effectiveHi: row.read<String?>('effective_hi'),
              ),
          };

      // 1. 옛 판(자산)으로 시작해 합성 기록을 저장한다
      final first = (await start(v1Files, _e1).run() as StartReady).session;
      expect(first.pack.edition, _e1);
      await first.records.apply(Change(before: const [], after: plan.samples));
      final saved = await caches(first);
      expect(saved.length, plan.samples.length);
      for (final ride in plan.samples) {
        expect(saved[ride.id]!.resolveStatus, plan.v1[ride.id]!.status.wire, reason: ride.id);
        expect(saved[ride.id]!.km10, plan.v1[ride.id]!.km10, reason: ride.id);
      }
      await first.close();

      // 2. 새 판이 폴더에 깔리면(서명된 내려받기 판) 다음 시작이 그 판을 고르고 전체를 다시 해석한다
      await installPack(paths.datasets, v2Files, edition: _e2);
      final second = (await start(v1Files, _e1).run() as StartReady).session;
      expect(second.pack.edition, _e2);
      final state = await second.db.select(second.db.cacheStateTable).getSingle();
      expect(state.edition, _e2);
      final again = await caches(second);
      for (final ride in plan.samples) {
        final want = v2Direct[ride.id]!;
        expect(again[ride.id]!.resolveStatus, want.status.wire, reason: ride.id);
        expect(again[ride.id]!.km10, want.km10, reason: ride.id);
        expect(again[ride.id]!.effectiveHi, want.effectiveHi, reason: ride.id);
      }
      final statuses = {for (final row in again.values) row.resolveStatus};
      expect(statuses, containsAll([ResolveStatus.ok.wire, ResolveStatus.needsInput.wire, ResolveStatus.invalid.wire]));
      // 원본 기록은 옛 ID 그대로
      final stored = {for (final ride in await second.records.allRides()) ride.id: ride};
      for (final ride in plan.samples) {
        final leg = stored[ride.id]!.legs.single;
        final want = ride.legs.single;
        expect([leg.lineId, leg.routeId, leg.fromNode, leg.toNode], [want.lineId, want.routeId, want.fromNode, want.toNode]);
        expect(stored[ride.id]!.dateInput, ride.dateInput);
      }
      // 바뀐 기록은 변경 내역에 남는다
      final reports = await second.db.select(second.db.changeReportTable).get();
      expect(reports.map((row) => row.edition), contains(_e2));
      await second.close();

      // 3. 앱보다 새 빌드를 요구하는 판은 폴더에 있어도 고르지 않는다(새 판 그대로, 다시 해석하지 않음)
      await installPack(paths.datasets, v3Files, edition: _e3, minAppBuild: _appBuild + 1);
      final third = (await start(v1Files, _e1).run() as StartReady).session;
      expect(third.pack.edition, _e2);
      expect((await third.db.select(third.db.cacheStateTable).getSingle()).edition, _e2);
      await third.close();
    }, skip: skip, timeout: const Timeout(Duration(minutes: 15)));

    test('최소 앱 빌드를 넘는 판은 계약 검사·자산·내려받기에서 모두 막힌다', () async {
      // 팩 자체의 pack_meta: 붙여도 계약 검사가 거부한다
      final db = UserDb(openDirect(File(':memory:')));
      await db.customStatement("ATTACH 'file:${p.join(scratch.path, 'v3-master.sqlite')}?mode=ro&immutable=1' AS master");
      await db.customStatement("ATTACH 'file:${p.join(scratch.path, 'v2-names.sqlite')}?mode=ro&immutable=1' AS names");
      await expectLater(checkPackContract(db, appBuild: _appBuild), throwsA(isA<PackUnavailable>()));
      await checkPackContract(db, appBuild: _appBuild + 1);
      await db.close();

      // 앱 자산이 그 판이면 시작하지 않고 팩 단계에서 멈춘다(기록 파일은 그대로)
      final support = Directory(p.join(scratch.path, 'asset-too-new'));
      final outcome = await ColdStart(
        paths: StorePaths(support),
        assets: MemoryAssets(v3Files, edition: _e3, minAppBuild: _appBuild + 1),
        appBuild: _appBuild,
        interpreter: (db) async => RideInterpreter(Network(await NetworkReader(db).read())),
        now: () => 1,
        connect: openDirect,
        packKeys: [key],
      ).run();
      expect(outcome, isA<StartRetryLater>().having((o) => o.stage, 'stage', StartStage.pack));

      // 내려받기는 매니페스트만 보고 앱 갱신을 안내하고 아무 판도 깔지 않는다
      const source = 'https://example.test/rel/manifest.json';
      final manifest = manifestOf(v3Files, edition: _e3, minAppBuild: _appBuild + 1);
      final served = {source: utf8.encode(manifest), '$source.sig': utf8.encode(await testSign(utf8.encode(manifest)))};
      final downloads = Directory(p.join(scratch.path, 'download'));
      final downloader = PackDownloader(
        support: downloads,
        datasets: Directory(p.join(downloads.path, 'datasets')),
        fetch: (url) async {
          final body = served['$url'];
          if (body == null) throw const PackFetchException('HTTP 404', statusCode: 404);
          return Stream.value(body);
        },
        appBuild: _appBuild,
        source: source,
        publicKeys: [key],
      );
      expect(await downloader.check(currentEdition: _e2), isA<PackNeedsAppUpdate>());
      expect(Directory(p.join(downloads.path, 'datasets', _e3)).existsSync(), isFalse);
    }, skip: skip);
  });
}
