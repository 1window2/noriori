import 'dart:convert';

import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

const ongoing = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);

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

    test('호환판은 예정 기록(「곧 탈 구간」)을 넣지 않고, 전체판은 그대로 넣는다', () {
      final rides = [ride(date: '2020-03-04'), ride(date: '2027-05-01', id: 'r2')];
      final one = parseNoritsubushiCsv(exporter.compat([rides.first])).rides.length;
      expect(parseNoritsubushiCsv(exporter.compat(rides, today: '2026-12-21')).rides, hasLength(one));
      expect(plannedCount(rides, today: '2026-12-21'), 1);
      // 그날이 오면 탄 기록이다
      expect(parseNoritsubushiCsv(exporter.compat(rides, today: '2027-05-01')).rides, hasLength(one * 2));
      expect(plannedCount(rides, today: '2027-05-01'), 0);
      final full = parseFullCsv(exporter.full(BackupContents(trips: const [], rides: rides, visits: const [])), deviceId: 'd');
      expect({for (final r in full.rides) r.rideId.value: r.dateInput}, {'r1': '2020-03-04', 'r2': '2027-05-01'});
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
      // 본디 따옴표로 시작하던 글도 그대로 돌아온다
      for (final note in ["'-5도", "''=1", "'", "''"]) {
        expect(unguardCsvCell(guardCsvCell(note)), note);
      }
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

  // 9회차 4차 점검 R4B-03: 못 맞춘 가져오기 행은 내보내도 파일의 글이 남고, 다시 가져오면 같은 ID다
  group('펼치지 못한 기록', () {
    const header = '会社名,路線名,乗車開始駅,乗車終了駅,乗車キロ,乗車日,コメント';
    const matcherNames = ImportNames(routes: {}, lines: {'試験線': {'l'}}, nodes: {'甲': {'a'}, '乙': {'b'}, '丙': {'c'}});
    final matcher = CsvMatcher(network(), matcherNames);
    String idOf(String key) => 'id:${key.hashCode}';
    ImportPlan plan(String text, [Map<String, bool> known = const {}]) => planImport(parseNoritsubushiCsv(text), matcher, known, idOf: idOf);

    /// 가져오기 화면이 저장하는 꼴: 못 맞춘 행은 파일의 글이 이름표다.
    Ride saved(ImportRow row) => importedRide(
          row,
          edition: 'e',
          now: 9,
          deviceId: 'd',
          lineLabel: row.row.line,
          fromLabel: row.row.from,
          toLabel: row.row.to,
          fileName: 'a.csv',
        );

    test('못 맞춘 행의 호환판은 파일의 6칸 그대로이고 다시 가져오면 같은 ID다', () {
      const text = '$header\n謎鉄道,謎線 (支線),赤,青,12.3,2020-03-04,"a,b"\n謎鉄道,謎線 (支線),赤,青,12.3,0000-00-00,\n';
      final first = plan(text);
      expect(first.rows.map((row) => row.result), everyElement(isA<RowMissed>()));
      final rides = [for (final row in first.rows) saved(row)];
      expect(rides.first.legs.single.lineId.value, unmatchedRef);
      final out = exporter.compat(rides);
      expect(out, isNot(contains(unmatchedRef)));
      final back = parseNoritsubushiCsv(out);
      expect(back.broken, isEmpty);
      expect(
        [for (final row in back.rides) (row.company, row.line, row.from, row.to, row.meters, row.dateInput, row.comment)],
        [('謎鉄道', '謎線 (支線)', '赤', '青', 12300, '2020-03-04', 'a,b'), ('謎鉄道', '謎線 (支線)', '赤', '青', 12300, null, null)],
      );
      final again = plan(out, {for (final ride in rides) ride.rideId.value: false});
      expect(again.rows.map((row) => row.rideId), rides.map((ride) => ride.rideId));
      expect(again.rows.map((row) => row.state), everyElement(ImportState.existing));
    });

    test('날짜와 코멘트는 원문이 아니라 앱에서 고친 값을 적는다', () {
      final ride = saved(plan('$header\n謎鉄道,謎線,赤,青,12.3,2020-03-04,옛 메모\n').rows.single).edited(
        dateInput: '2021-XX-XX',
        times: null,
        trainName: null,
        carNo: null,
        note: '고친 메모',
        fromAlighted: false,
        toAlighted: false,
      );
      final row = parseNoritsubushiCsv(exporter.compat([ride])).rides.single;
      expect((row.line, row.dateInput, row.comment), ('謎線', null, '고친 메모 2021'));
    });

    test('못 맞춘 행의 전체판도 회사·노선·역·거리가 남고 다시 읽은 이름표가 같다', () {
      final ride = saved(plan('$header\n謎鉄道,謎線,赤,青,12.3,2020-03-04,\n').rows.single);
      final text = exporter.full(BackupContents(trips: const [], rides: [ride], visits: const []));
      final cells = csvRows(text)[1];
      expect(cells.take(6), ['謎鉄道', '謎線', '赤', '青', '12.3', '2020-03-04']);
      final leg = parseFullCsv(text, deviceId: 'me').rides.single.legs.single;
      expect((leg.lineId.value, leg.lineLabel, leg.fromLabel, leg.toLabel), (unmatchedRef, '謎線', '赤', '青'));
    });

    test('직접 저장한 기록의 노선·역 ID가 판에서 사라졌으면 저장할 때의 이름표를 적는다', () {
      const gone = Ride(
        rideId: RideId('g'),
        datasetVersion: 'e',
        createdAt: 5,
        updatedAt: 6,
        deviceId: 'd',
        dateInput: '2020-03-04',
        legs: [
          RideLeg(seq: 0, lineId: LineId('l_gone'), routeId: RouteId('r_gone'), fromNode: NodeId('x'), toNode: NodeId('y'), lineLabel: '옛선', fromLabel: '가', toLabel: '나'),
        ],
      );
      final compat = csvRows(exporter.compat([gone]))[1];
      expect(compat.sublist(1, 4), ['옛선', '가', '나']);
      final full = csvRows(exporter.full(const BackupContents(trips: [], rides: [gone], visits: [])))[1];
      expect(full.sublist(1, 4), ['옛선', '가', '나']);
      // 판이 아는 노선은 이름표가 아니라 판의 이름이다
      expect(csvRows(exporter.compat([ride(date: '2020-03-04')]))[1][1], '試験線');
    });

    test('맞춘 뒤 판에서 구간이 사라진 가져온 기록도 원문 한 행으로 나간다', () {
      final matched = plan('$header\n東社,試験線,甲,乙,1.2,2020-03-04,\n').rows.single;
      expect(matched.result, isA<RowMatched>());
      final ride = saved(matched);
      // 지금 판에서는 판의 이름과 계산한 거리로 나간다
      expect(csvRows(exporter.compat([ride]))[1].take(5), ['東社', '試験線', '甲', '乙', '1.2']);
      final broken = Ride(
        rideId: ride.rideId,
        datasetVersion: 'e',
        createdAt: 9,
        updatedAt: 9,
        deviceId: 'd',
        dateInput: ride.dateInput,
        importSource: ride.importSource,
        importRaw: ride.importRaw,
        legs: const [
          RideLeg(seq: 0, lineId: LineId('l'), routeId: RouteId('r_gone'), fromNode: NodeId('a'), toNode: NodeId('b'), lineLabel: '시험선', fromLabel: '갑', toLabel: '을'),
        ],
      );
      expect(csvRows(exporter.compat([broken]))[1].take(6), ['東社', '試験線', '甲', '乙', '1.2', '2020-03-04']);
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

    test('표 계산 앱이 다시 저장해 참·거짓이 대문자가 된 파일도 같은 뜻으로 읽는다', () {
      final text = exporter.full(BackupContents(trips: const [], rides: [ride(date: '2015-XX-XX')], visits: const []));
      final lines = const LineSplitter().convert(text);
      final header = lines.first.split(',');
      (bool, bool, bool) read(String unknown, String from, String to) {
        final cells = lines[1].split(',');
        cells[header.indexOf('resolve_unknown')] = unknown;
        cells[header.indexOf('from_alighted')] = from;
        cells[header.indexOf('to_alighted')] = to;
        final got = parseFullCsv('${lines.first}\n${cells.join(',')}\n', deviceId: 'me').rides.single;
        return (got.legs.single.resolveUnknown, got.fromAlighted, got.toAlighted);
      }

      expect(read('true', 'false', 'false'), (true, false, false));
      expect(read('TRUE', 'FALSE', 'FALSE'), (true, false, false));
      expect(read('FALSE', 'TRUE', 'TRUE'), (false, true, true));
      expect(read('', '', ''), (false, true, true));
    });

    // 9회차 4차 점검 R4B-11
    test('구간 칸의 꼴을 본다: 음수 leg_seq·모르는 direction·하루가 아닌 resolve_as_of·빈 방문 노드는 행 번호와 함께 거부한다', () {
      final text = exporter.full(BackupContents(trips: const [], rides: [ride(date: '2015-XX-XX')], visits: const [visit]));
      final lines = const LineSplitter().convert(text);
      expect(lines, hasLength(3));
      final header = lines.first.split(',');
      String change(String line, String column, String value) {
        final out = line.split(',');
        out[header.indexOf(column)] = value;
        return out.join(',');
      }

      String file({String? leg, String? visited}) => '${lines.first}\n${leg ?? lines[1]}\n${visited ?? lines[2]}\n';
      Matcher refuses(String row) => throwsA(isA<FormatException>().having((e) => e.message, 'message', contains(row)));
      // 고치지 않은 파일과 바른 값은 받는다
      expect(parseFullCsv(file(), deviceId: 'me').rides.single.legs.single.direction, isNull);
      final good = parseFullCsv(file(leg: change(change(lines[1], 'direction', seqDown), 'resolve_as_of', '1968-08-05')), deviceId: 'me');
      expect((good.rides.single.legs.single.direction, good.rides.single.legs.single.resolveAsOf), (seqDown, '1968-08-05'));
      expect(() => parseFullCsv(file(leg: change(lines[1], 'leg_seq', '-1')), deviceId: 'me'), refuses('2행'));
      expect(() => parseFullCsv(file(leg: change(lines[1], 'direction', 'north')), deviceId: 'me'), refuses('2행'));
      for (final bad in ['[1968-01-01..1969-01-01]', '1968-XX-XX', 'ongoing', '어제', '1968-02-30']) {
        expect(() => parseFullCsv(file(leg: change(lines[1], 'resolve_as_of', bad)), deviceId: 'me'), refuses('2행'), reason: bad);
      }
      expect(() => parseFullCsv(file(visited: change(lines[2], 'node_id', '')), deviceId: 'me'), refuses('3행'));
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
