import 'dart:convert';

import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

const ongoing = NetPeriod(
  fromLo: '1900-01-01',
  fromHi: '1900-01-01',
  toLo: DateSpan.maxDate,
  toHi: DateSpan.maxDate,
);

NetStop stop(int seq, String node) => NetStop(
      routeId: 'r',
      seq: seq,
      node: node,
      kmCum: null,
      isStop: true,
      
      period: ongoing,
    );

NetAttr attr(String edge, String operator) => NetAttr(
      edgeId: edge,
      lineId: 'l',
      operatorId: operator,
      lineageId: 'lg',
      carryoverGroup: 'c',
      period: ongoing,
    );

/// a-b는 가 회사, b-c는 나 회사가 맡는다.
Network network() => Network(
      NetworkData(
        routes: const [
          NetRoute(
            id: 'r',
            lineId: 'l',
            role: 'main',
            fromNode: 'a',
            toNode: 'c',
            closed: false,
          ),
        ],
        edges: const [
          NetEdge(id: 'ab', n: 1, from: 'a', to: 'b', meters: 1200),
          NetEdge(id: 'bc', n: 2, from: 'b', to: 'c', meters: 2500),
        ],
        routeEdges: const [
          NetRouteEdge(routeId: 'r', seq: 0, edgeId: 'ab'),
          NetRouteEdge(routeId: 'r', seq: 1, edgeId: 'bc'),
        ],
        stops: [stop(0, 'a'), stop(1, 'b'), stop(2, 'c')],
        attrs: [attr('ab', 'east'), attr('bc', 'west')],
        lives: const [
          NetLife(edgeId: 'ab', suspended: false, period: ongoing),
          NetLife(edgeId: 'bc', suspended: false, period: ongoing),
        ],
        units: const [],
        publicNodes: const {'a', 'b', 'c'},
        nodeGroups: const {},
      ),
    );

const names = ExportNames(
  operators: {'east': '東社', 'west': '西社'},
  lines: {'l': '試験線'},
  routes: {},
  nodes: {'a': '甲', 'b': '乙', 'c': '丙'},
);

Ride ride({String? date, String? note, String id = 'r1'}) => Ride(
      rideId: RideId(id),
      datasetVersion: 'e',
      createdAt: 5,
      updatedAt: 6,
      deviceId: 'd',
      dateInput: date,
      note: note,
      fromAlighted: false,
      transferNodes: const [NodeId('b')],
      legs: const [
        RideLeg(
          seq: 0,
          lineId: LineId('l'),
          routeId: RouteId('r'),
          fromNode: NodeId('a'),
          toNode: NodeId('c'),
          lineLabel: '시험선',
          fromLabel: '갑',
          toLabel: '병',
        ),
      ],
    );

void main() {
  final exporter = CsvExporter(network(), names);

  group('호환판', () {
    test('노리츠부시 모양이고 사업자마다 한 행이다', () {
      final file = parseNoritsubushiCsv(exporter.compat([ride(date: '2020-03-04')]));
      expect(file.broken, isEmpty);
      expect(file.rides.map((row) => row.company), ['東社', '西社']);
      expect(file.rides.first.from, '甲');
      expect(file.rides.first.to, '乙');
      expect(file.rides.first.meters, 1200);
      expect(file.rides.last.dateInput, '2020-03-04');
    });

    Ride legs(List<(String, String)> parts, {String? service}) => Ride(
          rideId: const RideId('r1'),
          datasetVersion: 'e',
          createdAt: 5,
          updatedAt: 6,
          deviceId: 'd',
          fromAlighted: false,
          serviceId: service == null ? null : ServiceId(service),
          legs: [
            for (final (index, (from, to)) in parts.indexed)
              RideLeg(
                seq: index,
                lineId: const LineId('l'),
                routeId: const RouteId('r'),
                fromNode: NodeId(from),
                toNode: NodeId(to),
                lineLabel: '',
                fromLabel: '',
                toLabel: '',
              ),
          ],
        );

    test('대응표의 운행 계통으로 탄 기록은 회사와 노선이 바뀌어도 한 행이고, 대응표에 없으면 나뉜다', () {
      const mapped = ExportNames(
        operators: {'east': '東社', 'west': '西社'},
        lines: {'l': '試験線'},
        routes: {},
        nodes: {'a': '甲', 'b': '乙', 'c': '丙'},
        services: {'s': '直通線 (9号線)'},
      );
      final ride = legs([('a', 'b'), ('b', 'c')], service: 's');
      final rows = CsvExporter(network(), mapped).rows(ride);
      expect([for (final r in rows) (r.line, r.from, r.to)], [('直通線 (9号線)', '甲', '丙')]);
      expect(rows.single.meters, exporter.rows(ride).fold(0, (sum, r) => sum + r.meters));
      expect(exporter.rows(ride), hasLength(2));
      // 되돌아간 구간은 합치지 않는다
      expect(CsvExporter(network(), mapped).rows(legs([('a', 'b'), ('b', 'a')], service: 's')), hasLength(2));
    });

    test('회사가 다른 구간과 되돌아간 구간은 합치지 않는다', () {
      expect(exporter.rows(legs([('a', 'b'), ('b', 'c')])), hasLength(2)); // 회사가 다르다
      final one = CsvExporter(network(), const ExportNames(operators: {}, lines: {}, routes: {}, nodes: {}));
      expect(one.rows(legs([('a', 'b'), ('b', 'a')])), hasLength(2));
    });

    test('역은 그 구간에서 마지막으로 선 날의 이름, 괄호가 구간인 노선명은 그 구간 안에서만 쓴다', () {
      const dated = ExportNames(
        operators: {},
        lines: {'l': '試験線'},
        routes: {'r': '試験線'},
        routeNames: {
          'r': ['試験線 (甲-乙)', '試験線'],
        },
        nodes: {'a': '甲', 'b': '乙', 'c': '丙'},
        nodeAliases: {'c': '丙（別）'},
      );
      final out = CsvExporter(network(), dated);
      expect([for (final r in out.rows(legs([('a', 'b')]))) (r.line, r.from, r.to)], [('試験線 (甲-乙)', '甲', '乙')]);
      expect([for (final r in out.rows(legs([('b', 'c')]))) (r.line, r.to)], [('試験線', '丙（別）')]);
    });

    test('연도만 아는 날짜는 코멘트 끝에 남긴다', () {
      final rows = exporter.rows(ride(date: '2015-XX-XX', note: '메모'));
      expect(rows.first.date, '0000-00-00');
      expect(rows.first.comment, '메모 2015');
    });

    test('지운 기록은 넣지 않는다', () {
      final file = parseNoritsubushiCsv(exporter.compat([ride().withDeletedAt(9) as Ride]));
      expect(file.rides, isEmpty);
    });

    test('쉼표와 따옴표는 RFC 4180으로 적는다', () {
      final file = parseNoritsubushiCsv(exporter.compat([ride(note: 'a,"b"')]));
      expect(file.rides.first.comment, 'a,"b"');
    });

    test('수식으로 읽힐 코멘트는 앞에 따옴표를 붙여 쓰고, 다시 읽으면 원래 글이다', () {
      for (final note in ['=HYPERLINK("http://example.invalid","x")', '+1時間', '-', '@home']) {
        final text = exporter.compat([ride(note: note)]);
        expect(csvRows(text).last.last, note, reason: note);
        expect(text.contains(",'${note[0]}") || text.contains(',"\'${note[0]}'), isTrue, reason: text);
        expect(parseNoritsubushiCsv(text).rides.first.comment, note);
      }
      // 수와 보통 글은 그대로다
      expect(guardCsvCell('-1.5'), '-1.5');
      expect(guardCsvCell('메모'), '메모');
      expect(unguardCsvCell("'70s"), "'70s");
    });

    test('CP932로 쓰고 한글이 있으면 알린 뒤 UTF-8로 쓴다', () {
      final plain = compatBytes('甲,ｱ,a\n');
      expect(plain.fellBack, isFalse);
      expect(decodeCsvBytes(plain.bytes), '甲,ｱ,a\n');
      final korean = compatBytes('한글\n');
      expect(korean.fellBack, isTrue);
      expect(decodeCsvBytes(korean.bytes), '한글\n');
    });
  });

  group('전체판', () {
    const visit = Visit(
      visitId: VisitId('v1'),
      nodeId: NodeId('b'),
      nodeLabel: '을',
      nodeExplicit: true,
      createdAt: 7,
      updatedAt: 7,
      deviceId: 'd',
      dateInput: '2020-XX-XX',
    );

    test('경로와 날짜가 돌아온다', () {
      final contents = BackupContents(
        trips: const [],
        rides: [ride(date: '2015-XX-XX', note: 'a,b')],
        visits: const [visit],
      );
      final text = exporter.full(contents);
      expect(isFullCsv(text), isTrue);
      final back = parseFullCsv(text, deviceId: 'me');
      final got = back.rides.single;
      expect(got.rideId.value, 'r1');
      expect(got.dateInput, '2015-XX-XX');
      expect(got.note, 'a,b');
      expect(got.fromAlighted, isFalse);
      expect(got.toAlighted, isTrue);
      expect(got.transferNodes.single.value, 'b');
      expect(got.legs.single.routeId.value, 'r');
      expect(got.legs.single.toNode.value, 'c');
      expect(got.createdAt, 5);
      expect(back.visits.single.nodeId.value, 'b');
      expect(back.visits.single.dateInput, '2020-XX-XX');
    });

    test('구간 행은 leg_seq 순서로 읽고, 겹치는 번호·빈 ID·범위 밖 날짜는 거부한다', () {
      final text = exporter.full(BackupContents(trips: const [], rides: [ride(date: '2015-XX-XX')], visits: const []));
      final lines = const LineSplitter().convert(text);
      expect(lines, hasLength(2));
      final header = lines.first.split(',');
      final cells = lines[1].split(',');
      String row({int seq = 0, String? route, String? date}) {
        final out = [...cells];
        out[header.indexOf('leg_seq')] = '$seq';
        if (route != null) out[header.indexOf('route_id')] = route;
        if (date != null) out[header.indexOf('date_input')] = date;
        return out.join(',');
      }

      // 뒤 구간이 먼저 나온 파일
      final swapped = parseFullCsv('${lines.first}\n${row(seq: 1)}\n${row()}\n', deviceId: 'me');
      expect([for (final leg in swapped.rides.single.legs) leg.seq], [0, 1]);
      expect(() => parseFullCsv('${lines.first}\n${row()}\n${row()}\n', deviceId: 'me'), throwsFormatException);
      expect(() => parseFullCsv('${lines.first}\n${row(route: '')}\n', deviceId: 'me'), throwsFormatException);
      expect(() => parseFullCsv('${lines.first}\n${row(date: '[2015-01-01..2016-01-01]')}\n', deviceId: 'me'), throwsFormatException);
    });

    test('BOM 붙은 UTF-8이다', () {
      final bytes = fullBytes('a\n').bytes;
      expect(bytes.take(3), [0xEF, 0xBB, 0xBF]);
      expect(utf8.decode(bytes.skip(3).toList()), 'a\n');
    });

    test('노리츠부시 파일은 전체판이 아니다', () {
      expect(isFullCsv('会社名,路線名,乗車開始駅,乗車終了駅,乗車キロ,乗車日\n'), isFalse);
    });
  });
}
