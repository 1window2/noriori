import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

// 애칭 열차의 날짜 판정과 경계 정차 (DESIGN §2.13·§6.1). 만든 판으로 규칙만 본다. 실제 판은 store의 named_trains_real_test다.

NetPeriod _during(String from, String? to) =>
    NetPeriod.fromRow(fromLo: from, fromHi: from, toLo: to ?? DateSpan.maxDate, toHi: to ?? DateSpan.maxDate);

/// 「2010」과 「2010-03」은 그해와 그달이다.
DateSpan _span(String day) => DateSpan.parse([...day.split('-'), 'XX', 'XX'].take(3).join('-'));

final _always = _during('1900-01-01', null);

/// 노선 l1(r1): a – b – c – d, 노선 l2(r2): d – e – f.
const _lines = [
  ('r1', 'l1', ['a', 'b', 'c', 'd'], 1),
  ('r2', 'l2', ['d', 'e', 'f'], 10),
];

NetTrainPath _path(Map<String, TrainStopUse> stops, {String? condition}) => NetTrainPath(
      index: 0,
      isDefault: true,
      condition: condition,
      parts: const [NetServicePart(routeId: 'r1', from: 'a', to: 'd'), NetServicePart(routeId: 'r2', from: 'd', to: 'f')],
      stops: [
        for (final MapEntry(key: node, value: use) in stops.entries) NetTrainStop(part: 'ef'.contains(node) ? 1 : 0, node: node, use: use),
      ],
    );

NetTrainEdition _edition(String from, String? to, String stops, {bool startKnown = true, bool stopsKnown = true, String? condition}) => NetTrainEdition(
      period: _during(from, to),
      startKnown: startKnown,
      stopsKnown: stopsKnown,
      paths: [_path({for (final node in stops.split('')) node: TrainStopUse.stop}, condition: condition)],
    );

NetNamedTrain _train(String id, List<NetTrainEdition> editions, {String kind = 'ltd_exp', String cadence = 'daily'}) =>
    NetNamedTrain(id: id, kind: kind, cadence: cadence, period: _always, editions: editions);

/// [stopsFrom]은 역이 생긴 날, [railFrom]은 선로가 열린 날이다.
Network _network(List<NetNamedTrain> trains, {String stopsFrom = '1900-01-01', String railFrom = '1900-01-01'}) {
  final edges = [
    for (final (route, _, nodes, n) in _lines)
      for (var i = 0; i + 1 < nodes.length; i++) NetEdge(id: '$route-$i', n: n + i, from: nodes[i], to: nodes[i + 1], meters: 1000),
  ];
  return Network(NetworkData(
    asOf: '2026-12-01',
    routes: [for (final (route, line, nodes, _) in _lines) NetRoute(id: route, lineId: line, role: 'main', fromNode: nodes.first, toNode: nodes.last, closed: false)],
    edges: edges,
    routeEdges: [for (final edge in edges) NetRouteEdge(routeId: edge.id.split('-').first, seq: int.parse(edge.id.split('-').last), edgeId: edge.id)],
    stops: [
      for (final (route, _, nodes, _) in _lines)
        for (final (i, node) in nodes.indexed)
          NetStop(routeId: route, seq: i, node: node, kmCum: i.toDouble(), isStop: true, isEndPoint: false, period: _during(stopsFrom, null)),
    ],
    attrs: [
      for (final edge in edges)
        NetAttr(edgeId: edge.id, lineId: edge.id.startsWith('r1') ? 'l1' : 'l2', operatorId: 'o', lineageId: 'g', carryoverGroup: 'c', period: _always),
    ],
    lives: [for (final edge in edges) NetLife(edgeId: edge.id, suspended: false, period: _during(railFrom, null))],
    units: const [],
    publicNodes: {for (final (_, _, nodes, _) in _lines) ...nodes},
    nodeGroups: const {},
    trains: trains,
  ));
}

void main() {
  TrainDateNote noteOn(NetNamedTrain train, String? day) =>
      NamedTrains.of(_network([train])).editionOn(train, day == null ? null : _span(day)).note;

  group('첫 운행일과 마지막 운행일', () {
    final train = _train('t', [_edition('2000-03-11', '2010-03-13', 'adf')]);

    test('첫 운행일 전과 마지막 운행일 뒤만 막는다', () {
      expect({for (final day in ['2000-03-10', '2000-03-11', '2010-03-12', '2010-03-13']) day: noteOn(train, day)}, {
        '2000-03-10': TrainDateNote.beforeStart,
        '2000-03-11': TrainDateNote.none,
        '2010-03-12': TrainDateNote.none,
        '2010-03-13': TrainDateNote.afterEnd,
      });
      expect(TrainDateNote.values.where((note) => note.notRunning), {TrainDateNote.beforeStart, TrainDateNote.betweenEditions, TrainDateNote.afterEnd});
    });

    test('연·월은 운행 기간과 하루도 겹치지 않을 때만 막는다', () {
      expect({for (final day in ['1999', '2000', '2000-02', '2000-03', '2005', '2010', '2010-03', '2010-04', '2011']) day: noteOn(train, day)}, {
        '1999': TrainDateNote.beforeStart,
        '2000': TrainDateNote.maybe,
        '2000-02': TrainDateNote.beforeStart,
        '2000-03': TrainDateNote.maybe,
        '2005': TrainDateNote.none,
        '2010': TrainDateNote.maybe,
        '2010-03': TrainDateNote.maybe,
        '2010-04': TrainDateNote.afterEnd,
        '2011': TrainDateNote.afterEnd,
      });
    });

    test('시작일을 모르면 확인된 날보다 일러도 막지 않는다', () {
      final unknown = _train('t', [_edition('2000-03-11', '2010-03-13', 'adf', startKnown: false)]);
      expect(noteOn(unknown, '1995-01-01'), TrainDateNote.beforeConfirmed);
      expect(noteOn(unknown, '1995-01-01').notRunning, isFalse);
      expect(NamedTrains.of(_network([unknown])).resolve('t', 'a', 'f', date: _span('1995-01-01')).ways, hasLength(1));
      expect(noteOn(unknown, '2010-03-13'), TrainDateNote.afterEnd);
      expect(noteOn(unknown, null), TrainDateNote.undated);
    });

    test('기준일(1950년)보다 이른 날도 첫 판보다 앞이면 다니기 전이다. 운행 기간과 겹칠 수 있는 날짜만 날짜 모름이다', () {
      final trains = NamedTrains.of(_network([train]));
      expect({for (final day in ['1949-12-31', '1949-12', '1949', '194X', '1872-10-14', '19XX', '20XX']) day: noteOn(train, day)}, {
        '1949-12-31': TrainDateNote.beforeStart,
        '1949-12': TrainDateNote.beforeStart,
        '1949': TrainDateNote.beforeStart,
        '194X': TrainDateNote.beforeStart,
        '1872-10-14': TrainDateNote.beforeStart,
        '19XX': TrainDateNote.beforeStart,
        '20XX': TrainDateNote.maybe,
      });
      final early = _span('1949-12-31');
      expect(trains.editionOn(train, early).index, 0);
      expect(trains.editionsOn(train, early), [0]);
      expect(trains.resolve('t', 'a', 'f', date: early).note, TrainDateNote.beforeStart);
      expect(trains.trainsBetween('a', 'f', date: early), isEmpty);
      expect(trains.trainsBetween('a', 'f', date: null), isEmpty, reason: '끝난 열차는 날짜를 모르면 고르지 않는다');
      expect(trains.trainsAtStation('a', date: early), isEmpty);
      final legs = trains.resolve('t', 'a', 'f').initial!.legs;
      expect(trains.keeps('t', legs, date: early), TrainRelease.notRunning);
      expect(trains.keeps('t', legs), isNull);
      // 기준일 전부터 다닌 열차는 그 앞의 날이 날짜 모름 그대로다
      final old = _train('t', [_edition('1930-10-01', null, 'adf')]);
      expect(noteOn(old, '1949-12-31'), TrainDateNote.undated);
      expect(noteOn(old, '1920-01-01'), TrainDateNote.beforeStart);
      expect(NamedTrains.of(_network([old])).keeps('t', legs, date: early), isNull);
      // 시작일을 모르면 막지 않는다
      final unknown = _train('t', [_edition('2000-03-11', '2010-03-13', 'adf', startKnown: false)]);
      expect(noteOn(unknown, '1949-12-31'), TrainDateNote.beforeConfirmed);
      expect(NamedTrains.of(_network([unknown])).keeps('t', legs, date: early), isNull);
    });

    test('야간열차는 마지막으로 떠난 다음 날 아침까지다. 낮 열차는 그날까지다', () {
      final night = _train('t', [_edition('2000-03-11', '2010-03-13', 'adf')], kind: 'night');
      expect([for (final day in ['2010-03-12', '2010-03-13', '2010-03-14', '2010-04']) noteOn(night, day)],
          [TrainDateNote.none, TrainDateNote.none, TrainDateNote.afterEnd, TrainDateNote.afterEnd]);
      expect(noteOn(train, '2010-03-13'), TrainDateNote.afterEnd);
      final legs = NamedTrains.of(_network([night])).resolve('t', 'a', 'f').initial!.legs;
      expect(NamedTrains.of(_network([night])).keeps('t', legs, date: _span('2010-03-13')), isNull);
      expect(NamedTrains.of(_network([night])).keeps('t', legs, date: _span('2010-03-14')), TrainRelease.notRunning);
    });
  });

  group('판 사이의 쉰 때', () {
    final train = _train('t', [_edition('2000-01-01', '2005-01-01', 'acf'), _edition('2010-01-01', null, 'abf')]);
    final trains = NamedTrains.of(_network([train]));

    test('운행 종료가 아니라 쉰 때로 막고, 가까운 판을 편다', () {
      ({int index, TrainDateNote note}) on(String day) => trains.editionOn(train, _span(day));
      expect(on('2004-12-31'), (index: 0, note: TrainDateNote.none));
      expect(on('2005-01-01'), (index: 0, note: TrainDateNote.betweenEditions));
      expect(on('2009-12-31'), (index: 1, note: TrainDateNote.betweenEditions));
      expect(on('2010-01-01'), (index: 1, note: TrainDateNote.none));
      expect(on('2007'), (index: 0, note: TrainDateNote.betweenEditions));
      expect(on('2005').note, TrainDateNote.betweenEditions, reason: '2005년은 첫 판의 끝 다음 날부터라 겹치지 않는다');
      expect(on('2004').note, TrainDateNote.none);
    });

    test('쉰 때의 기록은 열차를 지키지 못하고, 역 상세와 구간의 열차에도 나오지 않는다', () {
      final legs = trains.resolve('t', 'a', 'f').initial!.legs;
      final gap = _span('2007-07-07');
      expect(trains.keeps('t', legs, date: gap), TrainRelease.notRunning);
      expect(trains.trainsBetween('a', 'f', date: gap), isEmpty);
      expect(trains.trainsAtStation('a', date: gap), isEmpty);
      expect(trains.trainsAtStation('a', date: _span('2012-07-07')), hasLength(1));
    });

    test('다시 다닌 날을 모르면 쉬었다고 단정하지 않는다', () {
      final unsure = _train('t', [_edition('2000-01-01', '2005-01-01', 'acf'), _edition('2010-01-01', null, 'abf', startKnown: false)]);
      expect(noteOn(unsure, '2007-07-07'), TrainDateNote.beforeConfirmed);
    });
  });

  group('겹치는 판의 합', () {
    final train = _train('t', [_edition('2000-01-01', '2010-03-13', 'abf'), _edition('2010-03-13', null, 'acf')]);
    final trains = NamedTrains.of(_network([train]));
    Set<String>? stops(String? day) => trains.stopsOf('t', date: day == null ? null : _span(day))?.groups;

    test('그해에 다닌 판의 역을 모두 인정한다', () {
      final legs = trains.resolve('t', 'a', 'b', date: _span('2009-01-01')).initial!.legs;
      expect(trains.keeps('t', legs, date: _span('2010')), isNull);
      expect(trains.keeps('t', legs, date: _span('2010-03')), isNull);
      expect(trains.keeps('t', legs, date: _span('2011')), TrainRelease.notAStop);
      expect(trains.resolve('t', 'a', 'b', date: _span('2010')).ways, hasLength(1));
      expect(trains.resolve('t', 'a', 'c', date: _span('2010')).ways, hasLength(1));
      expect(trains.resolve('t', 'a', 'b', date: _span('2011')).block, TrainBlock.noAlighting);
    });

    test('서는 역도 겹치는 판의 합이고, 날짜를 모르면 모든 판의 합이다', () {
      expect(stops('2009-01-01'), {'a', 'b', 'f'});
      expect(stops('2010-06-01'), {'a', 'c', 'f'});
      expect(stops('2010'), {'a', 'b', 'c', 'f'});
      expect(stops(null), {'a', 'b', 'c', 'f'});
    });

    test('정차역을 모르는 판이 섞이면 지나는 역을 흐리게 적지 않는다', () {
      final mixed = _train('t', [_edition('2000-01-01', '2010-03-13', '', stopsKnown: false), _edition('2010-03-13', null, 'acf')]);
      final trains = NamedTrains.of(_network([mixed]));
      final legs = trains.resolve('t', 'a', 'f').initial!.legs;
      bool passed(String node, {String? day}) => trains.passingOf('t', legs, date: day == null ? null : _span(day))(node);
      expect(passed('b'), isFalse);
      expect(passed('b', day: '2020-01-01'), isTrue);
      expect(passed('c', day: '2020-01-01'), isFalse);
      expect(trains.stopsOf('t', date: _span('2005-01-01')), isNull);
    });
  });

  test('역 상세: 시작을 모르는 열차도 역이나 선로가 없던 날에는 나오지 않는다', () {
    final train = _train('t', [_edition('2000-01-01', null, 'adf', startKnown: false)]);
    List<TrainAtStation> at(String day, Network network) => NamedTrains.of(network).trainsAtStation('a', date: _span(day));
    for (final network in [_network([train], stopsFrom: '1990-01-01'), _network([train], railFrom: '1990-01-01')]) {
      expect(at('1980-01-01', network), isEmpty);
      expect(at('1995-01-01', network), hasLength(1));
    }
  });

  group('요일과 운행 주기', () {
    List<TrainAtStation> at(String day, {String cadence = 'daily', String? condition}) => NamedTrains.of(_network([
          _train('t', [_edition('2000-01-01', null, 'adf', condition: condition)], cadence: cadence),
        ])).trainsAtStation('a', date: _span(day));

    test('주말 열차는 평일에 나오지 않는다. 휴일일 수 있는 평일은 「주말·휴일」로 남는다', () {
      // 2026-12-19는 토요일, 2026-12-21은 월요일
      expect(at('2026-12-19', cadence: 'weekend').single.fits, Sure.yes);
      expect(at('2026-12-21', cadence: 'weekend').single, isA<TrainAtStation>().having((a) => a.fits, 'fits', Sure.maybe).having((a) => a.days, 'days', TrainDays.holiday));
      expect(at('2026-12-21', cadence: 'seasonal').single, isA<TrainAtStation>().having((a) => a.fits, 'fits', Sure.maybe).having((a) => a.days, 'days', TrainDays.other));
      expect(at('2026-12-21').single.fits, Sure.yes);
      expect(at('2026-12-19', condition: '平日のみ'), isEmpty);
      expect(at('2026-12-21', condition: '平日のみ').single.days, TrainDays.weekday);
    });
  });

  group('경계의 정차', () {
    JourneyLeg leg(String line, String route, String from, String to) => JourneyLeg(lineId: line, routeId: route, from: from, to: to, meters: 1000);
    final a = leg('l1', 'r1', 'a', 'd'), b = leg('l2', 'r2', 'd', 'f');
    final day = _span('2026-12-01');
    BoundaryCall? judge(NetTrainPath path) => judgeBoundaryEarly(
        _network([
          _train('t', [NetTrainEdition(period: _always, startKnown: true, stopsKnown: true, paths: [path])]),
        ]),
        a,
        b,
        day: day,
        train: 't');

    test('고른 열차가 서지 않는 역은 통과라 내려서 환승할 수 없다', () {
      final call = judge(_path(const {'a': TrainStopUse.stop, 'f': TrainStopUse.stop}));
      expect((call!.kind, call.toggle), (BoundaryKind.passed, false));
    });

    test('서는 역은 직통이고, 승차·하차 전용 역은 통과와 같다', () {
      final call = judge(_path(const {'a': TrainStopUse.stop, 'd': TrainStopUse.stop, 'f': TrainStopUse.stop}));
      expect((call!.kind, call.toggle), (BoundaryKind.through, true));
      for (final use in [TrainStopUse.boardOnly, TrainStopUse.alightOnly]) {
        final call = judge(_path({'a': TrainStopUse.stop, 'd': use, 'f': TrainStopUse.stop}));
        expect((call!.kind, call.toggle), (BoundaryKind.passed, false), reason: use.name);
      }
    });
  });
}
