import 'dart:convert';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_core/src/importing/cp932.dart';
import 'package:test/test.dart';

const ongoing = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);
const before2000 = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: '2000-01-01', toHi: '2000-01-01');
const after2000 = NetPeriod.fromRow(fromLo: '2000-01-01', fromHi: '2000-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);

NetRoute route(String id, String line, String role, String from, String to, {bool closed = false}) =>
    NetRoute(
      id: id,
      lineId: line,
      role: role,
      fromNode: from,
      toNode: to,
      closed: closed,
      
    );

NetStop stop(String routeId, int seq, String node) => NetStop(
      routeId: routeId,
      seq: seq,
      node: node,
      kmCum: null,
      isStop: true,
      
      period: ongoing,
    );

NetAttr attr(String edge, String line, {NetPeriod period = ongoing}) => NetAttr(
      edgeId: edge,
      lineId: line,
      operatorId: 'o',
      lineageId: 'lg-$line',
      carryoverGroup: 'c-$line',
      period: period,
    );

NetLife life(String edge, {NetPeriod period = ongoing}) =>
    NetLife(edgeId: edge, suspended: false, period: period);

/// 본선 a-b-c, 지선 b-d, 이설 구간 p-q, 고리 x-y-z.
Network sample({Map<String, String> groups = const {}}) => Network(
      NetworkData(
        routes: [
          route('main', 'l', 'main', 'a', 'c'),
          route('branch', 'l', 'branch', 'b', 'd'),
          route('moved', 'm', 'main', 'p', 'q'),
          route('loop', 'o', 'main', 'x', 'x', closed: true),
        ],
        edges: const [
          NetEdge(id: 'ab', n: 1, from: 'a', to: 'b', meters: 1000),
          NetEdge(id: 'bc', n: 2, from: 'b', to: 'c', meters: 2000),
          NetEdge(id: 'bd', n: 3, from: 'b', to: 'd', meters: 3000),
          NetEdge(id: 'old', n: 4, from: 'p', to: 'q', meters: 1000),
          NetEdge(id: 'new', n: 5, from: 'p', to: 'q', meters: 1200),
          NetEdge(id: 'xy', n: 6, from: 'x', to: 'y', meters: 100),
          NetEdge(id: 'yz', n: 7, from: 'y', to: 'z', meters: 200),
          NetEdge(id: 'zx', n: 8, from: 'z', to: 'x', meters: 400),
        ],
        routeEdges: const [
          NetRouteEdge(routeId: 'main', seq: 0, edgeId: 'ab'),
          NetRouteEdge(routeId: 'main', seq: 1, edgeId: 'bc'),
          NetRouteEdge(routeId: 'branch', seq: 0, edgeId: 'bd'),
          NetRouteEdge(routeId: 'moved', seq: 0, edgeId: 'old'),
          NetRouteEdge(routeId: 'moved', seq: 1, edgeId: 'new'),
          NetRouteEdge(routeId: 'loop', seq: 0, edgeId: 'xy'),
          NetRouteEdge(routeId: 'loop', seq: 1, edgeId: 'yz'),
          NetRouteEdge(routeId: 'loop', seq: 2, edgeId: 'zx'),
        ],
        stops: [
          stop('main', 0, 'a'),
          stop('main', 1, 'b'),
          stop('main', 2, 'c'),
          stop('branch', 0, 'b'),
          stop('branch', 1, 'd'),
          stop('moved', 0, 'p'),
          stop('moved', 1, 'q'),
          stop('loop', 0, 'x'),
          stop('loop', 1, 'y'),
          stop('loop', 2, 'z'),
          stop('loop', 3, 'x'),
        ],
        attrs: [
          attr('ab', 'l'),
          attr('bc', 'l'),
          attr('bd', 'l'),
          attr('old', 'm', period: before2000),
          attr('new', 'm', period: after2000),
          attr('xy', 'o'),
          attr('yz', 'o'),
          attr('zx', 'o'),
        ],
        lives: [
          life('ab'),
          life('bc'),
          life('bd'),
          life('old', period: before2000),
          life('new', period: after2000),
          life('xy'),
          life('yz'),
          life('zx'),
        ],
        units: const [],
        publicNodes: const {'a', 'b', 'c', 'd', 'p', 'q', 'x', 'y', 'z'},
        nodeGroups: groups,
      ),
    );

const names = ImportNames(
  routes: {'本線(支線)': {'branch'}},
  lines: {'本線': {'l'}, '移設線': {'m'}, '環状線': {'o'}, '愛称線': {'l'}},
  nodes: {
    'えー': {'a'},
    'びー': {'b'},
    'しー': {'c'},
    'でぃー': {'d'},
    'ぴー': {'p'},
    'きゅー': {'q'},
    'えっくす': {'x'},
    'わい': {'y'},
    'ぜっと': {'z'},
    'よそ': {'elsewhere'},
    'けや': {'c'},
  },
);

String csv(List<String> rows, {bool comment = false}) => [
      '会社名,路線名,乗車開始駅,乗車終了駅,乗車キロ,乗車日${comment ? ',コメント' : ''}',
      ...rows,
      '',
    ].join('\n');

String idOf(String key) => key;

CsvRide one(String row) => parseNoritsubushiCsv(csv([row])).rides.single;

/// 이름 하나가 두 계통을 가리키는 노선 둘: 고리 x-y-z와 z-w, 이설 구간 p-q와 q-r.
Network twoRoutes() {
  const edges = [
    ('xy', 'x', 'y', 100, 'loop', 'o', ongoing),
    ('yz', 'y', 'z', 200, 'loop', 'o', ongoing),
    ('zx', 'z', 'x', 1400, 'loop', 'o', ongoing),
    ('zw', 'z', 'w', 500, 'out', 'o', ongoing),
    ('old', 'p', 'q', 1000, 'moved', 'm', before2000),
    ('new', 'p', 'q', 1300, 'moved', 'm', after2000),
    ('qr', 'q', 'r', 700, 'rest', 'm', ongoing),
  ];
  return Network(NetworkData(
    routes: [
      route('loop', 'o', 'main', 'x', 'x', closed: true),
      route('out', 'o', 'branch', 'z', 'w'),
      route('moved', 'm', 'main', 'p', 'q'),
      route('rest', 'm', 'branch', 'q', 'r'),
    ],
    edges: [for (final (i, e) in edges.indexed) NetEdge(id: e.$1, n: i + 1, from: e.$2, to: e.$3, meters: e.$4)],
    routeEdges: [
      for (final (i, e) in edges.indexed) NetRouteEdge(routeId: e.$5, seq: edges.take(i).where((x) => x.$5 == e.$5).length, edgeId: e.$1),
    ],
    stops: [
      for (final (id, nodes) in const [('loop', 'xyzx'), ('out', 'zw'), ('moved', 'pq'), ('rest', 'qr')])
        for (var i = 0; i < nodes.length; i++) stop(id, i, nodes[i]),
    ],
    attrs: [for (final e in edges) attr(e.$1, e.$6, period: e.$7)],
    lives: [for (final e in edges) life(e.$1, period: e.$7)],
    units: const [],
    publicNodes: const {'p', 'q', 'r', 'w', 'x', 'y', 'z'},
    nodeGroups: const {},
  ));
}

void main() {
  final matcher = CsvMatcher(sample(), names);

  group('두 계통으로 나뉘는 행', () {
    final net = twoRoutes();
    final two = CsvMatcher(
      net,
      const ImportNames(
        routes: {},
        lines: {'環状線': {'o'}, '移設線': {'m'}},
        nodes: {'わい': {'y'}, 'だぶ': {'w'}, 'ぴー': {'p'}, 'あーる': {'r'}},
      ),
    );
    (int, List<(String, String?, String?)>) legs(String row) {
      final item = one(row);
      final found = two.match(item) as RowMatched;
      final ride = importedRide(
        ImportRow(row: item, result: found, rideId: const RideId('i'), state: ImportState.fresh),
        edition: 'e', now: 0, deviceId: 'd', lineLabel: '', fromLabel: '', toLabel: '',
      );
      // 저장한 기록을 다시 펼쳐도 고른 길 그대로다
      final again = RideInterpreter(net).ride(ride);
      expect((again.status, again.km10), (ResolveStatus.ok, km10(found.meters)), reason: row);
      return (found.meters, [for (final leg in ride.legs) (leg.routeId.value, leg.direction, leg.resolveAsOf)]);
    }

    test('고리의 방향은 파일의 거리에 가까운 쪽이다', () {
      final (near, up) = legs('会社,環状線,わい,だぶ,0.7,2020-01-01');
      expect(near, 700);
      expect(up, [('loop', 'seq_up', null), ('out', null, null)]);
      final (far, down) = legs('会社,環状線,わい,だぶ,2.0,2020-01-01');
      expect(far, 2000);
      expect(down, [('loop', 'seq_down', null), ('out', null, null)]);
      expect(legs('会社,環状線,だぶ,わい,2.0,0000-00-00').$1, 2000);
    });

    test('이설 전후 선로는 파일의 거리로 고르고, 그 선로를 가리키는 날을 기록에 남긴다', () {
      final (now, after) = legs('会社,移設線,ぴー,あーる,2.0,0000-00-00');
      final (old, before) = legs('会社,移設線,ぴー,あーる,1.7,0000-00-00');
      expect((now, old), (2000, 1700));
      expect(before.first.$3, isNotNull);
      expect(before.first.$3, isNot(after.first.$3));
      expect(legs('会社,移設線,ぴー,あーる,2.0,1999-05-05').$1, 1700);
    });
  });

  test('역 이름의 표식·옛 이름·묶음을 규칙으로 읽는다 (DESIGN §10.2)', () {
    Set<String> keys(String name) => importStationKeys(name).toSet();
    Matcher has(String name) => contains(importKey(name));
    expect(keys('*東山'), has('東山'));
    expect(keys('[枇杷島分岐点]'), has('枇杷島分岐点'));
    expect(keys('【旧】高岡駅前'), has('高岡駅前'));
    expect(keys('興津(仮)'), has('興津'));
    expect(keys('興津仮乗降場'), has('興津'));
    expect(keys('(臨)偕楽園'), has('偕楽園'));
    expect(keys('名古屋城（旧市役所）'), allOf(has('名古屋城'), has('市役所')));
    expect(keys('とうきょうスカイツリー／押上'), allOf(has('とうきょうスカイツリー'), has('押上')));
    expect(keys('〈貨〉東高島'), has('東高島'));
    // 적힌 그대로가 먼저다
    expect(importStationKeys('千里中央（仮）').first, importKey('千里中央（仮）'));
    // 이름표에는 표식만 뗀 이름을 더 넣는다. 괄호 속 설명은 떼지 않는다
    expect(importIndexKeys('苗穂【旧】'), has('苗穂'));
    expect(importIndexKeys('西武秩父（影森方）'), [importKey('西武秩父（影森方）')]);
  });

  group('글자', () {
    test('CP932 확장 글자와 반각 가나를 읽는다', () {
      expect(decodeCp932([0xED, 0x95, 0xEE, 0xE0, 0x87, 0x40, 0x81, 0x60]), '﨑髙①～');
      expect(decodeCp932([0x41, 0xB6, 0xC0]), 'Aｶﾀ');
      expect(decodeCp932([0x90, 0xE7, 0x91, 0xCA, 0x83, 0x50, 0x92, 0x4A]), '千駄ケ谷');
    });

    test('잘린 바이트는 대체 글자다', () {
      expect(decodeCp932([0x41, 0x90]), 'A�');
      expect(decodeCp932([0xFF, 0x41]), '�A');
    });

    test('UTF-8은 그대로, 나머지는 CP932다', () {
      expect(decodeCsvBytes(utf8.encode('﻿駅')), '駅');
      expect(decodeCsvBytes([0x8B, 0x9E]), '京');
    });
  });

  group('파일', () {
    test('일반판과 코멘트판을 읽는다', () {
      final plain = one('会社,本線,えー,びー,1.0,0000-00-00');
      expect(plain.dateInput, isNull);
      expect(plain.meters, 1000);
      expect(plain.comment, isNull);
      expect(plain.raw, '会社,本線,えー,びー,1.0,0000-00-00');
      final file = parseNoritsubushiCsv(csv(['会社,本線,えー,びー,1.0,2015-03-14,메모'], comment: true));
      expect(file.rides.single.dateInput, '2015-03-14');
      expect(file.rides.single.comment, '메모');
    });

    test('코멘트의 쉼표와 줄바꿈과 따옴표를 지킨다', () {
      final file = parseNoritsubushiCsv(
        csv(['会社,本線,えー,びー,1.0,0000-00-00,"가,나\n다 ""라"""'], comment: true),
      );
      expect(file.rides.single.comment, '가,나\n다 "라"');
    });

    test('CRLF와 마지막 줄바꿈 없는 파일도 같다', () {
      const text = '会社名,路線名,乗車開始駅,乗車終了駅,乗車キロ,乗車日\r\n'
          '会社,本線,えー,びー,1.0,0000-00-00\r\n'
          '会社,本線,びー,しー,2.0,0000-00-00';
      final rides = parseNoritsubushiCsv(text).rides;
      expect(rides.map((r) => r.raw), [
        '会社,本線,えー,びー,1.0,0000-00-00',
        '会社,本線,びー,しー,2.0,0000-00-00',
      ]);
    });

    test('모양이 깨진 행은 따로 둔다', () {
      final file = parseNoritsubushiCsv(csv([
        '会社,本線,えー',
        '会社,本線,えー,びー,1.0,어제',
        '会社,本線,,びー,1.0,0000-00-00',
        '会社,本線,えー,びー,1.0,0000-00-00',
      ]));
      expect(file.rides, hasLength(1));
      expect(file.broken, hasLength(3));
    });

    test('다른 파일은 거부한다', () {
      expect(() => parseNoritsubushiCsv(''), throwsFormatException);
      expect(() => parseNoritsubushiCsv('a,b,c\n1,2,3\n'), throwsFormatException);
    });
  });

  group('맞추기', () {
    RowMatched matched(String row) => matcher.match(one(row)) as RowMatched;

    test('괄호까지 맞는 계통이 먼저다', () {
      final got = matched('会社,本線 (支線),びー,でぃー,3.0,0000-00-00');
      expect(got.routeId, 'branch');
      expect(got.lineId, 'l');
      expect(got.meters, 3000);
    });

    test('애칭 괄호는 노선 이름으로 내려간다', () {
      expect(matched('会社,愛称線 (3号線),えー,しー,3.0,0000-00-00').routeId, 'main');
    });

    test('ケ와 ヶ, 띄어쓰기는 같은 이름이다', () {
      expect(importKey('千駄ケ谷'), importKey('千駄ヶ谷'));
      expect(importKey('本線 （支線）'), importKey('本線(支線)'));
      expect(matched('会社,本線,えー,ケや,3.0,0000-00-00').toNode, 'c');
    });

    test('못 맞춘 까닭을 나눈다', () {
      RowMissed missed(String row) => matcher.match(one(row)) as RowMissed;
      expect(missed('会社,없는선,えー,びー,1.0,0000-00-00').reason, MissReason.line);
      expect(missed('会社,本線,えー,없는역,1.0,0000-00-00').reason, MissReason.station);
      expect(missed('会社,本線,えー,よそ,1.0,0000-00-00').reason, MissReason.path);
    });

    test('순환 방향은 파일의 거리로 고른다', () {
      expect(matched('会社,環状線,えっくす,ぜっと,0.3,0000-00-00').direction, seqUp);
      expect(matched('会社,環状線,えっくす,ぜっと,0.4,0000-00-00').direction, seqDown);
      expect(matched('会社,環状線,えっくす,ぜっと,0.4,0000-00-00').meters, 400);
    });

    test('같은 역으로 돌아오면 한 바퀴다', () {
      expect(matched('会社,環状線,えっくす,えっくす,0.7,0000-00-00').meters, 700);
    });

    test('이설 구간은 파일의 거리로 고른다', () {
      final old = matched('会社,移設線,ぴー,きゅー,1.0,0000-00-00');
      expect(old.meters, 1000);
      expect(old.asOf, isNotNull);
      expect(matched('会社,移設線,ぴー,きゅー,1.2,0000-00-00').meters, 1200);
    });

    test('날짜가 있으면 그날 선로로 맞춘다', () {
      final got = matched('会社,移設線,ぴー,きゅー,1.0,2010-05-01');
      expect(got.meters, 1200);
      expect(got.asOf, isNull);
    });
  });

  group('계획', () {
    CsvFile file(List<String> rows) => parseNoritsubushiCsv(csv(rows));

    test('ID는 내용으로 정해지고 일반판과 코멘트판이 같다', () {
      final plain = one('会社,本線,えー,びー,1.0,0000-00-00');
      final comment = parseNoritsubushiCsv(
        csv(['会社,本線,えー,びー,1.0,0000-00-00,메모'], comment: true),
      ).rides.single;
      expect(csvRideKey(plain, 1), csvRideKey(comment, 1));
      expect(csvRideKey(plain, 1), isNot(csvRideKey(plain, 2)));
    });

    test('같은 행이 두 번 있으면 두 기록이다', () {
      final plan = planImport(
        file(['会社,本線,えー,びー,1.0,0000-00-00', '会社,本線,えー,びー,1.0,0000-00-00']),
        matcher,
        const {},
        idOf: idOf,
      );
      expect(plan.rows.map((r) => r.rideId).toSet(), hasLength(2));
    });

    test('있던 기록과 지운 기록을 가른다', () {
      final rows = file(['会社,本線,えー,びー,1.0,0000-00-00', '会社,本線,びー,しー,2.0,0000-00-00',
          '会社,本線,えー,しー,3.0,0000-00-00']);
      final first = planImport(rows, matcher, const {}, idOf: idOf);
      expect(first.ofState(ImportState.fresh), hasLength(3));
      expect(first.freshMeters, 6000);
      final second = planImport(rows, matcher, {
        first.rows[0].rideId.value: false,
        first.rows[1].rideId.value: true,
      }, idOf: idOf);
      expect(second.rows.map((r) => r.state),
          [ImportState.existing, ImportState.deleted, ImportState.fresh]);
      expect(second.freshMeters, 3000);
    });

    test('그날 탈 수 없는 행과 기준일 이전 행은 날짜 모름으로 넣고 건수를 센다', () {
      // 2000년에 폐지된 노선 하나
      final closed = Network(
        NetworkData(
          routes: [route('gone', 'g', 'main', 'e', 'f')],
          edges: const [NetEdge(id: 'ef', n: 1, from: 'e', to: 'f', meters: 1000)],
          routeEdges: const [NetRouteEdge(routeId: 'gone', seq: 0, edgeId: 'ef')],
          stops: [stop('gone', 0, 'e'), stop('gone', 1, 'f')],
          attrs: [attr('ef', 'g', period: before2000)],
          lives: [life('ef', period: before2000)],
          units: const [],
          publicNodes: const {'e', 'f'},
          nodeGroups: const {},
        ),
      );
      const gone = ImportNames(
        routes: {},
        lines: {'廃線': {'g'}},
        nodes: {'いー': {'e'}, 'えふ': {'f'}},
      );
      final plan = planImport(
        file([
          '会社,廃線,いー,えふ,1.0,1990-05-01',
          '会社,廃線,いー,えふ,1.0,2010-05-01',
          '会社,廃線,いー,えふ,1.0,1949-05-01',
          '会社,廃線,いー,えふ,1.0,0000-00-00',
          '会社,없는선,いー,えふ,1.0,2010-05-01',
        ]),
        CsvMatcher(closed, gone),
        const {},
        idOf: idOf,
      );
      expect(plan.rows.map((r) => r.undated), [false, true, true, false, false]);
      expect(plan.undated.map((r) => r.row.dateInput), ['2010-05-01', '1949-05-01']);
      // 파일의 날짜는 date_input에 그대로 남고 계산된 날짜만 날짜 모름이다
      final ride = importedRide(
        plan.rows[1],
        edition: 'e',
        now: 0,
        deviceId: 'd',
        lineLabel: '',
        fromLabel: '',
        toLabel: '',
      );
      expect(ride.dateInput, '2010-05-01');
      expect(ride.importRaw, '会社,廃線,いー,えふ,1.0,2010-05-01');
      expect(RideInterpreter(closed).ride(ride).date, isNull);
      // 이미 있는 행은 세지 않는다
      final again = planImport(
        file(['会社,廃線,いー,えふ,1.0,2010-05-01']),
        CsvMatcher(closed, gone),
        {plan.rows[1].rideId.value: false},
        idOf: idOf,
      );
      expect(again.undated, isEmpty);
    });

    test('거리가 다른 행을 찾는다', () {
      final plan = planImport(
        file(['会社,本線,えー,びー,1.0,0000-00-00', '会社,本線,びー,しー,2.2,0000-00-00']),
        matcher,
        const {},
        idOf: idOf,
      );
      expect(plan.kmDiffers.single.row.to, 'しー');
    });
  });

  group('기록', () {
    Ride ride(ImportRow row) => importedRide(
          row,
          edition: 'e',
          now: 5,
          deviceId: 'd',
          lineLabel: '선',
          fromLabel: '출발',
          toLabel: '도착',
        );

    test('끝은 통과이고 원문을 남긴다', () {
      final plan = planImport(
        parseNoritsubushiCsv(csv(['会社,本線,えー,びー,1.0,2015-03-14,메모'], comment: true)),
        matcher,
        const {},
        idOf: idOf,
      );
      final got = ride(plan.rows.single);
      expect(got.fromAlighted, isFalse);
      expect(got.toAlighted, isFalse);
      expect(got.importSource, importSourceNoritsubushi);
      expect(got.importRaw, '会社,本線,えー,びー,1.0,2015-03-14,메모');
      expect(got.note, '메모');
      expect(got.dateInput, '2015-03-14');
      expect(got.legs.single.routeId, const RouteId('main'));
      expect(RideInterpreter(sample()).ride(got).status, ResolveStatus.ok);
    });

    test('못 맞춘 행은 기록으로 남고 완주율에 들지 않는다', () {
      final plan = planImport(
        parseNoritsubushiCsv(csv(['会社,없는선,えー,びー,1.0,0000-00-00'])),
        matcher,
        const {},
        idOf: idOf,
      );
      expect(plan.missed, hasLength(1));
      expect(RideInterpreter(sample()).ride(ride(plan.rows.single)).status, ResolveStatus.unknownRef);
    });
  });

  group('중복 후보·고르기·수동 선택 (DESIGN §10.2)', () {
    CsvFile file(List<String> rows) => parseNoritsubushiCsv(csv(rows));
    Ride saved(ImportRow row, {String? id}) => importedRide(
          id == null ? row : ImportRow(row: row.row, result: row.result, rideId: RideId(id), state: row.state),
          edition: 'e',
          now: 1,
          deviceId: 'd',
          lineLabel: '선',
          fromLabel: '출발',
          toLabel: '도착',
        );

    test('열쇠는 노선 집합·묶음 단위 양 끝·날짜 원문이고 방향을 가린다', () {
      final grouped = sample(groups: {'c': 'G', 'd': 'G'});
      const ab = RowMatched(lineId: 'l', routeId: 'main', fromNode: 'a', toNode: 'b', meters: 1000);
      const ba = RowMatched(lineId: 'l', routeId: 'main', fromNode: 'b', toNode: 'a', meters: 1000);
      const bc = RowMatched(lineId: 'l', routeId: 'main', fromNode: 'b', toNode: 'c', meters: 2000);
      const bd = RowMatched(lineId: 'l', routeId: 'branch', fromNode: 'b', toNode: 'd', meters: 3000);
      expect(rideKeyOfMatch(ab, '2015-03-14', grouped), rideKeyOfMatch(ab, '2015-03-14', grouped));
      expect(rideKeyOfMatch(ab, '2015-03-14', grouped), isNot(rideKeyOfMatch(ba, '2015-03-14', grouped)));
      expect(rideKeyOfMatch(ab, '2015-03-14', grouped), isNot(rideKeyOfMatch(ab, '2015-03', grouped)));
      expect(rideKeyOfMatch(ab, null, grouped), isNot(rideKeyOfMatch(ab, '2015-03-14', grouped)));
      // c와 d는 같은 역 묶음이라 같은 노선 l의 b→c와 b→d는 같은 열쇠다
      expect(rideKeyOfMatch(bc, null, grouped), rideKeyOfMatch(bd, null, grouped));
      expect(rideKeyOfMatch(bc, null, sample()), isNot(rideKeyOfMatch(bd, null, sample())));
      // 나눠 펼친 행은 노선을 정렬·중복 제거한 집합으로 본다
      final legs = RowMatched(
        lineId: 'm',
        routeId: 'moved',
        fromNode: 'p',
        toNode: 'c',
        meters: 0,
        legs: [
          for (final (seq, line, from, to) in [(0, 'm', 'p', 'q'), (1, 'l', 'q', 'b'), (2, 'm', 'b', 'c')])
            RideLeg(
              seq: seq,
              lineId: LineId(line),
              routeId: const RouteId('r'),
              fromNode: NodeId(from),
              toNode: NodeId(to),
              lineLabel: '',
              fromLabel: '',
              toLabel: '',
            ),
        ],
      );
      final key = rideKeyOfMatch(legs, null, sample());
      expect(key.lines, ['l', 'm']);
      expect(key.from, 'n:p');
      expect(key.to, 'n:c');
    });

    test('저장된 기록의 열쇠는 맞춘 행의 열쇠와 같고 못 맞춘 기록은 견주지 않는다', () {
      final plan = planImport(
        file(['会社,本線,えー,びー,1.0,2015-03-14', '会社,없는선,えー,びー,1.0,0000-00-00']),
        matcher,
        const {},
        idOf: idOf,
      );
      final ride = saved(plan.rows[0]);
      expect(rideKeyOf(ride, sample()), rideKeyOfMatch(plan.rows[0].result as RowMatched, '2015-03-14', sample()));
      expect(rideKeyOf(saved(plan.rows[1]), sample()), isNull);
      expect(ExistingRide.of(ride.withDeletedAt(5) as Ride, sample()), isNull);
      expect(ExistingRide.of(ride, sample())!.fromLabel, '출발');
    });

    test('열쇠가 같은 기존 기록은 중복 후보 구역이고 같은 파일의 같은 행끼리는 중복이 아니다', () {
      final first = planImport(file(['会社,本線,えー,びー,1.0,2015-03-14']), matcher, const {}, idOf: idOf);
      // 다른 파일(다른 회사명)에서 같은 구간·같은 날을 넣은 기록
      final other = saved(first.rows.single, id: 'other');
      // 같은 행이 둘인 파일. 첫째 행은 이미 들어와 있다
      final rows = file([
        '会社,本線,えー,びー,1.0,2015-03-14',
        '会社,本線,えー,びー,1.0,2015-03-14',
        '会社,本線,びー,しー,2.0,2015-03-14',
        '会社,本線,びー,えー,1.0,2015-03-14',
        '会社,없는선,えー,びー,1.0,0000-00-00',
      ]);
      final again = planImport(rows, matcher, const {}, idOf: idOf);
      final mine = saved(again.rows[0]);
      final existing = [ExistingRide.of(mine, sample())!];
      final plan = planImport(rows, matcher, {mine.rideId.value: false}, idOf: idOf, existing: existing);
      expect(plan.rows.map((r) => r.group), [
        ImportGroup.existing,
        // 순번 2는 순번 1에서 들어온 기록과 중복이 아니다
        ImportGroup.fresh,
        ImportGroup.fresh,
        // 방향이 다르면 중복이 아니다
        ImportGroup.fresh,
        ImportGroup.missed,
      ]);
      final withOther = planImport(rows, matcher, {mine.rideId.value: false}, idOf: idOf,
          existing: [...existing, ExistingRide.of(other, sample())!]);
      expect(withOther.rows[1].group, ImportGroup.duplicate);
      expect(withOther.rows[1].duplicates.single.rideId, const RideId('other'));
      expect(withOther.indexesOf(ImportGroup.duplicate), [1]);
    });

    test('처음 고르기: 새 기록·못 맞춘 행은 켬, 중복·지운 기록은 끔, 있던 기록은 고를 수 없다', () {
      final first = planImport(file(['会社,本線,えー,びー,1.0,2015-03-14']), matcher, const {}, idOf: idOf);
      final dup = ExistingRide.of(saved(first.rows.single, id: 'other'), sample())!;
      final rows = file([
        '会社,本線,えー,びー,1.0,2015-03-14',
        '会社,本線,びー,しー,2.0,0000-00-00',
        '会社,없는선,えー,びー,1.0,0000-00-00',
        '会社,本線,えー,しー,3.0,0000-00-00',
        '会社,本線,びー,でぃー,3.0,0000-00-00',
      ]);
      final ids = planImport(rows, matcher, const {}, idOf: idOf).rows.map((r) => r.rideId.value).toList();
      final plan = planImport(rows, matcher, {ids[3]: false, ids[4]: true}, idOf: idOf, existing: [dup]);
      expect(plan.rows.map((r) => r.group), [
        ImportGroup.duplicate,
        ImportGroup.fresh,
        ImportGroup.missed,
        ImportGroup.existing,
        ImportGroup.deleted,
      ]);
      var picked = ImportSelection.defaults(plan);
      expect(picked.picked, {1, 2});
      expect(picked.groupState(plan, ImportGroup.duplicate), isFalse);
      expect(picked.groupState(plan, ImportGroup.fresh), isTrue);
      picked = picked.toggle(plan, 0).toggle(plan, 3).setGroup(plan, ImportGroup.deleted, true);
      expect(picked.picked, {0, 1, 2, 4});
      picked = picked.setGroup(plan, ImportGroup.existing, true).toggle(plan, 1);
      expect(picked.picked, {0, 2, 4});
      expect(picked.groupState(plan, ImportGroup.fresh), isFalse);
      expect(picked.pickedIn(plan, ImportGroup.missed), [2]);
    });

    test('구역 체크는 섞이면 null(일부 선택)이다', () {
      final plan = planImport(file(['会社,本線,えー,びー,1.0,0000-00-00', '会社,本線,びー,しー,2.0,0000-00-00']), matcher,
          const {}, idOf: idOf);
      final picked = ImportSelection.defaults(plan).toggle(plan, 0);
      expect(picked.groupState(plan, ImportGroup.fresh), isNull);
      expect(plan.metersOf(picked.picked), 2000);
    });

    test('노선 후보는 노선명의 계통이 먼저이고 이름이 없으면 두 역이 서는 계통이다', () {
      expect(matcher.routeCandidates(one('会社,本線 (支線),びー,でぃー,3.0,0000-00-00')).first, 'branch');
      expect(matcher.routeCandidates(one('会社,없는선,えー,びー,1.0,0000-00-00')), ['main', 'branch']);
      expect(matcher.routeCandidates(one('会社,없는선,ぴー,없는역,1.0,0000-00-00')), ['moved']);
      expect(matcher.routeCandidates(one('会社,없는선,없는역,없는역,1.0,0000-00-00')), isEmpty);
    });

    test('같은 노선명의 다른 회사 계통은 두 역이 서는 계통과 파일의 회사가 맡은 계통이 먼저다', () {
      NetAttr by(String edge, String line, String op) =>
          NetAttr(edgeId: edge, lineId: line, operatorId: op, lineageId: 'lg-$line', carryoverGroup: 'c-$line', period: ongoing);
      // 오사카 메트로 中央線(om: 本町-森ノ宮)과 JR 中央本線(jr: 東京-高尾), 같은 회사가 맡은 다른 中央線(jr2: 신주쿠-나고야)
      final network = Network(NetworkData(
        routes: [
          route('om', 'osaka', 'main', 'hm', 'mn'),
          route('jr', 'chuo', 'main', 'tk', 'tko'),
          route('jr2', 'chuo2', 'main', 'sj', 'ng'),
        ],
        edges: const [
          NetEdge(id: 'e1', n: 1, from: 'hm', to: 'mn', meters: 1000),
          NetEdge(id: 'e2', n: 2, from: 'tk', to: 'tko', meters: 53100),
          NetEdge(id: 'e3', n: 3, from: 'sj', to: 'ng', meters: 300000),
        ],
        routeEdges: const [
          NetRouteEdge(routeId: 'om', seq: 0, edgeId: 'e1'),
          NetRouteEdge(routeId: 'jr', seq: 0, edgeId: 'e2'),
          NetRouteEdge(routeId: 'jr2', seq: 0, edgeId: 'e3'),
        ],
        stops: [
          stop('om', 0, 'hm'),
          stop('om', 1, 'mn'),
          stop('jr', 0, 'tk'),
          stop('jr', 1, 'tko'),
          stop('jr2', 0, 'sj'),
          stop('jr2', 1, 'ng'),
        ],
        attrs: [by('e1', 'osaka', 'osakametro'), by('e2', 'chuo', 'jreast'), by('e3', 'chuo2', 'jreast')],
        lives: [life('e1'), life('e2'), life('e3')],
        units: const [],
        publicNodes: const {'hm', 'mn', 'tk', 'tko', 'sj', 'ng'},
        nodeGroups: const {},
      ));
      final chuo = CsvMatcher(
        network,
        ImportNames(
          // 이름이 꼭 맞는 계통은 오사카 메트로 쪽이다(가장 나쁜 경우)
          routes: {importKey('中央線'): {'om'}},
          lines: {importKey('中央線'): {'osaka', 'chuo', 'chuo2'}},
          nodes: {
            importKey('本町'): {'hm'},
            importKey('森ノ宮'): {'mn'},
            importKey('東京'): {'tk'},
            importKey('高尾'): {'tko'},
            importKey('新宿'): {'sj'},
          },
          operators: {importKey('JR東日本'): {'jreast'}, importKey('大阪市高速電気軌道'): {'osakametro'}},
        ),
      );
      // 두 역이 다 서는 JR 中央本線이 맨 위다
      expect(chuo.routeCandidates(one('JR東日本,中央線,東京,高尾,53.1,0000-00-00')), ['jr', 'jr2', 'om']);
      // 두 역이 서는 계통이 없으면 파일의 회사가 맡은 계통이 이름이 꼭 맞는 계통보다 먼저다
      expect(chuo.routeCandidates(one('JR東日本,中央線,없는역,없는역,1.0,0000-00-00')), ['jr', 'jr2', 'om']);
      // 한 역만 서도 그 계통이 먼저다
      expect(chuo.routeCandidates(one('JR東日本,中央線,新宿,없는역,1.0,0000-00-00')).first, 'jr2');
      // 회사도 역도 가리지 못하면 이름이 꼭 맞는 계통이 먼저다
      expect(chuo.routeCandidates(one('모르는회사,中央線,없는역,없는역,1.0,0000-00-00')).first, 'om');
      expect(chuo.routeCandidates(one('大阪市高速電気軌道,中央線,本町,森ノ宮,1.0,0000-00-00')).first, 'om');
      // 실제 판처럼 「中央線」이 오사카 메트로만 가리키고 JR 노선 이름은 「中央本線」이면, 이름만 맞는 계통(역 0·회사 다름)이
      // 고른 역에 서고 파일의 회사가 맡은 계통보다 앞에 오지 않는다(iOS 시뮬레이터 v2 재검증 2026-12-16)
      final onlyOsaka = CsvMatcher(
        network,
        ImportNames(
          routes: {importKey('中央線'): {'om'}},
          lines: {importKey('中央線'): {'osaka'}, importKey('中央本線'): {'chuo', 'chuo2'}},
          nodes: {importKey('東京'): {'tk'}, importKey('高尾'): {'tko'}, importKey('本町'): {'hm'}, importKey('森ノ宮'): {'mn'}},
          operators: {importKey('JR東日本'): {'jreast'}, importKey('大阪市高速電気軌道'): {'osakametro'}},
        ),
      );
      expect(onlyOsaka.routeCandidates(one('JR東日本,中央線,없는역,高尾,53.1,0000-00-00')).first, 'jr');
      expect(onlyOsaka.routeCandidates(one('JR東日本,中央線,東京,高尾,53.1,0000-00-00')), ['jr', 'om']);
      // 이름이 맞고 역도 서면 그대로 먼저다
      expect(onlyOsaka.routeCandidates(one('大阪市高速電気軌道,中央線,本町,森ノ宮,1.0,0000-00-00')).first, 'om');
    });

    test('수동 선택: 고른 계통과 두 역으로 맞추고 순환·이설은 파일의 거리로 고른다', () {
      expect(matcher.manual(one('会社,없는선,何か,何か,3.0,0000-00-00'), routeId: 'main', from: 'a', to: 'c'),
          isA<RowMatched>().having((m) => m.meters, 'meters', 3000));
      expect(
          (matcher.manual(one('会社,없는선,何か,何か,0.4,0000-00-00'), routeId: 'loop', from: 'x', to: 'z') as RowMatched)
              .direction,
          seqDown);
      expect((matcher.manual(one('会社,없는선,何か,何か,1.0,0000-00-00'), routeId: 'moved', from: 'p', to: 'q') as RowMatched)
          .meters, 1000);
      expect(matcher.manual(one('会社,없는선,何か,何か,1.0,0000-00-00'), routeId: 'main', from: 'a', to: 'd'),
          isA<RowMissed>().having((m) => m.reason, 'reason', MissReason.path));
      expect(matcher.manual(one('会社,없는선,何か,何か,1.0,0000-00-00'), routeId: 'main', from: 'a', to: 'a'), isA<RowMissed>());
      expect(matcher.manual(one('会社,없는선,何か,何か,1.0,0000-00-00'), routeId: 'nope', from: 'a', to: 'b'), isA<RowMissed>());
    });

    test('직접 맞춘 행은 못 맞춘 행 구역에 남고, 해제하면 처음 행으로 돌아간다', () {
      final first = planImport(file(['会社,本線,えー,しー,3.0,0000-00-00']), matcher, const {}, idOf: idOf);
      final dup = ExistingRide.of(saved(first.rows.single, id: 'other'), sample())!;
      final original = planImport(file(['会社,없는선,えー,しー,3.0,0000-00-00']), matcher, const {}, idOf: idOf);
      final index = DuplicateIndex(sample(), [dup]);
      final hit = matcher.manual(original.rows.single.row, routeId: 'main', from: 'a', to: 'c') as RowMatched;
      final plan = original.withManual(0, hit, existing: index, interpreter: RideInterpreter(sample()));
      final row = plan.rows.single;
      expect(row.manual, isTrue);
      expect(row.group, ImportGroup.missed);
      expect(row.result, same(hit));
      expect(row.duplicates.single.rideId, const RideId('other'));
      expect(plan.missed, isEmpty);
      expect(plan.freshMeters, 3000);
      expect(original.rows.single.result, isA<RowMissed>());
      final cleared = plan.withRow(0, original.rows[0]);
      expect(cleared.rows.single.manual, isFalse);
      expect(cleared.missed, hasLength(1));
      // 저장하면 고른 계통의 기록이다
      final ride = saved(row);
      expect(ride.legs.single.routeId, const RouteId('main'));
      expect(RideInterpreter(sample()).ride(ride).status, ResolveStatus.ok);
    });

    test('직접 맞춘 행도 그날 탈 수 없으면 날짜 모름이다', () {
      RowMatched pick(String date) => matcher.manual(one('会社,없는선,ぴ,きゅ,1.0,$date'), routeId: 'moved', from: 'p', to: 'q')
          as RowMatched;
      // 1890년에는 선로가 없다
      final original = planImport(file(['会社,없는선,ぴ,きゅ,1.0,1890-05-01']), matcher, const {}, idOf: idOf);
      final plan = original.withManual(0, pick('1890-05-01'),
          existing: DuplicateIndex(sample(), const []), interpreter: RideInterpreter(sample()));
      expect(plan.rows.single.undated, isTrue);
      expect(plan.undated, hasLength(1));
      expect(plan.rows.single.duplicates, isEmpty);
      // 1990년에는 옛 선로로 그날 탈 수 있다
      final dated = planImport(file(['会社,없는선,ぴ,きゅ,1.0,1990-05-01']), matcher, const {}, idOf: idOf).withManual(
          0, pick('1990-05-01'),
          existing: DuplicateIndex(sample(), const []), interpreter: RideInterpreter(sample()));
      expect(dated.rows.single.undated, isFalse);
    });

    test('승하차로 넣으면 양 끝만 승하차이고 나눠 펼친 구간 사이는 그대로다', () {
      final plan = planImport(file(['会社,本線,えー,びー,1.0,2015-03-14']), matcher, const {}, idOf: idOf);
      final ride = importedRide(
        plan.rows.single,
        edition: 'e',
        now: 0,
        deviceId: 'd',
        lineLabel: '',
        fromLabel: '',
        toLabel: '',
        alighted: true,
      );
      expect(ride.fromAlighted, isTrue);
      expect(ride.toAlighted, isTrue);
      expect(ride.legs, hasLength(1));
      final plain = saved(plan.rows.single);
      expect(plain.fromAlighted, isFalse);
      expect(plain.toAlighted, isFalse);
    });
  });

  group('따옴표', () {
    const head = '会社名,路線名,乗車開始駅,乗車終了駅,乗車キロ,乗車日,コメント\n';

    test('칸 가운데 따옴표는 글자다', () {
      final file = parseNoritsubushiCsv('$head会社,線,A,B,1.0,2015-03-14,5"ゲージ\n会社,線,B,C,1.0,2015-03-14,\n');
      expect(file.rides.length, 2);
      expect(file.rides.first.comment, '5"ゲージ');
    });

    test('닫히지 않은 따옴표는 깨진 행이다', () {
      final file = parseNoritsubushiCsv('$head会社,線,A,B,1.0,2015-03-14,"ゲージ\n会社,線,B,C,1.0,2015-03-14,\n');
      expect(file.rides, isEmpty);
      expect(file.broken.length, 1);
    });

    test('무한대 거리는 거리를 모르는 것으로 읽는다', () {
      final file = parseNoritsubushiCsv('$head会社,線,A,B,Infinity,2015-03-14,\n');
      expect(file.rides.single.meters, isNull);
    });
  });
}
