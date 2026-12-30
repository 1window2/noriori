import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 운행 계통 판과 정차역을 팩에서 읽는다. a-b-c-d 한 노선의 합성 팩이다.
void main() {
  late Directory scratch;

  setUp(() {
    scratch = Directory.systemTemp.createTempSync('service');
    addTearDown(() => scratch.deleteSync(recursive: true));
  });

  /// a-b-c-d 한 노선과 운행 계통 s(판 둘). 표는 계약대로 다 있고 필요한 행만 넣는다.
  ({String master, String names}) pack() => emptyPack(
        scratch,
        master: (db) {
          putRow(db, 'line', {'id': 'l', 'type': 'rail'});
          putRow(db, 'operator', {'id': 'o', 'category': 'private'});
          putRow(db, 'route', {'id': 'r', 'line_id': 'l', 'role': 'main', 'from_node': 'a', 'to_node': 'd', 'via_nodes': '[]', 'closed': 0, 'map_coverage': 'full'});
          for (final (n, (id, from, to, m)) in const [('ab', 'a', 'b', 1000), ('bc', 'b', 'c', 2000), ('cd', 'c', 'd', 3000)].indexed) {
            putRow(db, 'edge', {'id': id, 'n': n + 1, 'from_node': from, 'to_node': to, 'seed_line': 'l', 'geometry_quality': 'none'});
            putRow(db, 'edge_km', {'edge_id': id, 'km': m / 1000, 'm': m});
            putRow(db, 'route_edge', {'route_id': 'r', 'seq': n, 'edge_id': id});
            putRow(db, 'edge_attr', {
              'edge_id': id,
              'line_id': 'l',
              'operator_id': 'o',
              'lineage_id': 'lg',
              'carryover_group': 'cg',
              'denominator_class': 'normal',
              ...period6('1900-01-01'),
            });
            putRow(db, 'edge_life', {'edge_id': id, 'status': 'open', ...period6('1900-01-01')});
          }
          for (final (seq, (id, km)) in const [('a', 0.0), ('b', 1.0), ('c', 3.0), ('d', 6.0)].indexed) {
            putRow(db, 'node', {'id': id, 'kind': 'station', 'group_id': 'g_$id', 'pref': '13'});
            putRow(db, 'station_group', {'id': 'g_$id', 'n': seq + 1});
            putRow(db, 'route_stop', {
              'route_id': 'r',
              'seq': seq,
              'node_id': id,
              'km_cum': km,
              'is_stop': 1,
              'is_end_point': 0,
              'km_estimated': 0,
              ...period6('1900-01-01'),
            });
          }
          putRow(db, 'service', {'id': 's', 'closed': 0, ...period6('1985-09-30')});
          putRow(db, 'service_edition', {'service_id': 's', 'edition': 0, 'all_stops': 0, 'direction': 'forward', ...period6('1985-09-30', '1986-03-03')});
          putRow(db, 'service_edition', {'service_id': 's', 'edition': 1, 'all_stops': 1, 'direction': 'both', ...period6('1986-03-03')});
          putRow(db, 'service_part', {'service_id': 's', 'edition': 0, 'seq': 0, 'route_id': 'r', 'from_node': 'a', 'to_node': 'c'});
          putRow(db, 'service_part', {'service_id': 's', 'edition': 1, 'seq': 0, 'route_id': 'r', 'from_node': 'a', 'to_node': 'd'});
          putRow(db, 'service_stop', {'service_id': 's', 'edition': 0, 'seq': 0, 'node_id': 'a'});
          putRow(db, 'service_stop', {'service_id': 's', 'edition': 0, 'seq': 1, 'node_id': 'c'});
        },
      );

  Future<NetworkData> read(({String master, String names}) pack) async {
    final db = await attachPack(pack);
    addTearDown(db.close);
    await checkPackContract(db, appBuild: 1);
    return NetworkReader(db).read();
  }

  List<String> nodes(List<ServiceStop> stops) => [for (final stop in stops) stop.node];

  test('판마다 기간·경로·정차역을 읽는다', () async {
    final data = await read(pack());
    final service = data.services.single;
    expect(service.editions, hasLength(2));
    final [first, last] = service.editions;
    expect((first.period.fromLo, first.period.toHi), ('1985-09-30', '1986-03-03'));
    expect((last.period.fromLo, last.period.ended), ('1986-03-03', false));
    expect(first.stops, {'a', 'c'});
    expect([for (final edition in service.editions) (edition.direction, edition.isForward)], [('forward', true), ('both', false)]);
    expect(last.stops, isNull, reason: '정차역을 적지 않은 판은 모든 역');
    expect([for (final part in first.parts) (part.from, part.to)], [('a', 'c')]);
    expect([for (final part in last.parts) (part.from, part.to)], [('a', 'd')]);

    final splitter = ServiceSplitter(Network(data));
    expect(nodes(splitter.halts(service, DateSpan.parse('1985-12-01'))), ['a', 'c']);
    expect(nodes(splitter.stops(service, DateSpan.parse('1985-12-01'))), ['a', 'b', 'c']);
    expect(nodes(splitter.halts(service, DateSpan.parse('1990-01-01'))), ['a', 'b', 'c', 'd']);
    expect(splitter.edition(service, DateSpan.parse('1980-01-01')), isNull);
  });

  test('기준일과 기준 시점은 팩이 적어 둔 값이다', () async {
    final data = await read(emptyPack(scratch, floorDate: '1960-01-01', asOf: '2030-05-05'));
    expect(data.floorDate, '1960-01-01');
    expect(data.asOf, '2030-05-05');
    final network = Network(data);
    expect(network.floorYear, 1960);
    expect(network.rideDate(DateSpan.parse('1955-06-01')), isNull, reason: '팩의 기준일보다 이른 날은 날짜 모름');
    expect(network.rideDate(DateSpan.parse('1960-01-01')), isNotNull);
  });
}
