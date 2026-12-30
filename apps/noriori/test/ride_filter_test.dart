import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/features/record/controller/ride_filter.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

// 탑승 기록 목록의 찾기·거르기·정렬 (DESIGN §8.2).

RideSummary _ride(
  String id, {
  String? date,
  int? km10,
  int created = 0,
  int updated = 0,
  String line = '노선',
  String from = '가',
  String to = '나',
  String? fromNode,
  String? toNode,
  String? service,
  String? importSource,
  Set<String> lineIds = const {},
  String? dateInput,
  String? journey,
  int? seq,
}) =>
    RideSummary(
      rideId: RideId(id),
      status: ResolveStatus.ok,
      lineLabel: line,
      fromLabel: from,
      toLabel: to,
      fromNode: fromNode,
      toNode: toNode,
      date: date,
      km10: km10,
      createdAtMs: created,
      updatedAtMs: updated,
      serviceName: service,
      importSource: importSource,
      lineIds: lineIds,
      dateInput: dateInput ?? date,
      journeyId: journey == null ? null : RideId(journey),
      journeySeq: seq,
    );

List<String> _ids(Iterable<RideSummary> rides) => [for (final ride in rides) ride.rideId.value];

Set<RailTone> _none(RideSummary ride) => const {};

/// 목록 화면과 같은 길([arrangeRides])로 [rides]를 세운 차례.
List<RideSummary> _sorted(List<RideSummary> rides, RideSort sort) =>
    arrangeRides(rides, RideQuery(sort: sort), tonesOf: _none).rides;

void main() {
  test('탑승일 정렬은 글자가 아니라 될 수 있는 첫날과 끝날로 견준다. 읽을 수 없는 날짜는 모름과 같다', () {
    final rides = [
      _ride('5월15일', date: '2026-05-15'),
      _ride('5월', date: '2026-05-XX'),
      _ride('12월1일', date: '2026-12-01'),
      _ride('그해', date: '2026-XX-XX'),
      _ride('이상', date: '2026-5'),
    ];
    expect(_ids(_sorted(rides, const RideSort(descending: false))), ['그해', '5월', '5월15일', '12월1일', '이상']);
    expect(_ids(_sorted(rides, const RideSort())), ['12월1일', '5월15일', '5월', '그해', '이상']);
    // 같은 거리면 최근에 탄 것부터다. 이때도 같은 비교다
    expect(_ids(_sorted(rides, const RideSort(key: RideSortKey.distance))), ['12월1일', '5월15일', '5월', '그해', '이상']);
    expect(_ids(oldestFirst(rides)), ['그해', '5월', '5월15일', '12월1일', '이상']);
  });

  test('여정의 기록은 될 수 있는 첫날이 이른 것부터이고, 같으면 끝날과 만든 차례, 날짜를 모르면 만든 차례와 상관없이 맨 뒤다', () {
    final rides = [
      _ride('모름', created: 1),
      _ride('여름', date: '2019-07-01', created: 9),
      _ride('그해', date: '2019-XX-XX', created: 8),
      _ride('첫날', date: '2019-01-01', created: 7),
      _ride('첫날 나중', date: '2019-01-01', created: 12),
      _ride('앞 해', date: '2018-12-31', created: 20),
      _ride('모름 나중', created: 30),
    ];
    expect(_ids(oldestFirst(rides)), ['앞 해', '첫날', '첫날 나중', '그해', '여름', '모름', '모름 나중']);
    expect(_ids(oldestFirst(rides.reversed.toList())), ['앞 해', '첫날', '첫날 나중', '그해', '여름', '모름', '모름 나중']);
  });

  group('정렬', () {
    final rides = [
      _ride('a', date: '2024-03-02', km10: 100, created: 3, updated: 30),
      _ride('b', date: null, km10: 500, created: 9, updated: 10),
      _ride('c', date: '2025-01-01', km10: null, created: 1, updated: 50),
      _ride('d', date: '2023-12-31', km10: 20, created: 5, updated: 20),
    ];

    test('탑승일자: 내림·오름 모두 날짜 모름은 맨 아래', () {
      expect(_ids(_sorted(rides, const RideSort())), ['c', 'a', 'd', 'b']);
      expect(_ids(_sorted(rides, const RideSort(descending: false))), ['d', 'a', 'c', 'b']);
    });

    test('거리: 내림·오름 모두 거리 없음은 맨 아래', () {
      expect(_ids(_sorted(rides, const RideSort(key: RideSortKey.distance))), ['b', 'a', 'd', 'c']);
      expect(_ids(_sorted(rides, const RideSort(key: RideSortKey.distance, descending: false))), ['d', 'a', 'b', 'c']);
    });

    test('추가일자·수정일자: 방향대로', () {
      expect(_ids(_sorted(rides, const RideSort(key: RideSortKey.added))), ['b', 'd', 'a', 'c']);
      expect(_ids(_sorted(rides, const RideSort(key: RideSortKey.added, descending: false))), ['c', 'a', 'd', 'b']);
      expect(_ids(_sorted(rides, const RideSort(key: RideSortKey.updated))), ['c', 'a', 'd', 'b']);
      expect(_ids(_sorted(rides, const RideSort(key: RideSortKey.updated, descending: false))), ['b', 'd', 'a', 'c']);
    });

    test('같은 값은 탑승일자 → 추가일자 → 수정일자 → 거리 → ID 차례로 가른다', () {
      final tied = [
        _ride('z', date: '2024-01-01', km10: 10, created: 1, updated: 1),
        _ride('y', date: '2024-01-01', km10: 10, created: 1, updated: 1),
        _ride('x', date: '2024-01-01', km10: 30, created: 1, updated: 1),
        _ride('w', date: '2024-01-01', km10: 10, created: 1, updated: 2),
        _ride('v', date: '2024-01-01', km10: 10, created: 2, updated: 1),
        _ride('u', date: '2025-01-01', km10: 10, created: 0, updated: 0),
        _ride('t', date: null, km10: 10, created: 9, updated: 9),
      ];
      // 거리가 모두 같은 줄 안: 탑승일자 내림 → 추가일자 → 수정일자 → 거리 → ID
      final byDistance = _sorted(
        [for (final ride in tied) if (ride.km10 == 10) ride],
        const RideSort(key: RideSortKey.distance),
      );
      expect(_ids(byDistance), ['u', 'v', 'w', 'y', 'z', 't']);
      // 탑승일자가 같으면 추가 → 수정 → 거리(내림) → ID
      expect(_ids(_sorted(tied, const RideSort())), ['u', 'v', 'w', 'x', 'y', 'z', 't']);
      // 입력 차례를 바꿔도 결과는 같다
      for (var i = 0; i < 5; i++) {
        final shuffled = [...tied]..shuffle();
        expect(_ids(_sorted(shuffled, const RideSort())), ['u', 'v', 'w', 'x', 'y', 'z', 't']);
        expect(_ids(_sorted(shuffled, const RideSort(key: RideSortKey.added))), _ids(_sorted(tied, const RideSort(key: RideSortKey.added))));
      }
    });

    test('기본값 판정', () {
      expect(const RideSort().isDefault, isTrue);
      expect(const RideSort(descending: false).isDefault, isFalse);
      expect(const RideSort(key: RideSortKey.distance).isDefault, isFalse);
    });
  });

  group('검색어', () {
    final rides = [
      _ride('a', line: '야마노테선', from: '신주쿠', to: '시부야', fromNode: 'n_shinjuku', toNode: 'n_shibuya'),
      _ride('b', line: '주오선', from: '도쿄', to: '다치카와', fromNode: 'n_tokyo', toNode: 'n_tachikawa'),
      _ride('c', line: '판에 없는 선', from: '옛역', to: '먼역', service: '특급 아즈사', lineIds: {'l_azusa'}),
    ];
    const index = RideSearchIndex(
      nodes: {
        RideId('a'): RideNodeIndex(
          fromNode: 'n_shinjuku',
          toNode: 'n_shibuya',
          passed: {'n_yoyogi', 'n_harajuku'},
          alighted: {'n_shinjuku', 'n_shibuya'},
        ),
        RideId('b'): RideNodeIndex(
          fromNode: 'n_tokyo',
          toNode: 'n_tachikawa',
          passed: {'n_shinjuku'},
          alighted: {'n_tokyo', 'n_tachikawa'},
        ),
      },
      nodeNames: {
        'n_shinjuku': ['新宿', '신주쿠', 'Shinjuku', 'しんじゅく'],
        'n_shibuya': ['渋谷', '시부야'],
        'n_yoyogi': ['代々木', '요요기'],
        'n_harajuku': ['原宿', '하라주쿠'],
        'n_tokyo': ['東京', '도쿄'],
        'n_tachikawa': ['立川', '다치카와'],
      },
      lineNames: {
        'l_azusa': ['中央本線', 'Chuo Main Line'],
      },
    );
    List<String> find(String text, [RideFilter filter = const RideFilter()]) =>
        _ids(arrangeRides(rides, RideQuery(text: text, filter: filter), tonesOf: _none, index: index).rides);

    test('탄 역·내린 역·구간 안의 역을 모두 본다(다른 언어 이름·읽기 포함)', () {
      expect(find('新宿'), unorderedEquals(['a', 'b']));
      expect(find('しんじゅく'), unorderedEquals(['a', 'b']));
      expect(find('shinjuku'), unorderedEquals(['a', 'b']));
      expect(find('요요기'), ['a']);
    });

    test('범위: 승차역만', () {
      expect(find('新宿', const RideFilter(matchTo: false, matchVia: false)), ['a']);
    });

    test('범위: 하차역만', () {
      expect(find('시부야', const RideFilter(matchFrom: false, matchVia: false)), ['a']);
      expect(find('시부야', const RideFilter(matchTo: false)), isEmpty);
    });

    test('범위: 구간 포함 역만. 탄 역·내린 역은 구간 안의 역이 아니다', () {
      expect(find('新宿', const RideFilter(matchFrom: false, matchTo: false)), ['b']);
      expect(find('하라주쿠', const RideFilter(matchVia: false)), isEmpty);
    });

    test('노선·운행 계통 이름은 범위와 상관없이 늘 본다', () {
      const none = RideFilter(matchFrom: false, matchTo: false, matchVia: false);
      expect(find('야마노테', none), ['a']);
      expect(find('아즈사', none), ['c']);
      expect(find('Chuo Main', none), ['c']);
      expect(find('新宿', none), isEmpty);
    });

    test('판에 없는 기록은 적힌 라벨로 견준다', () {
      expect(find('옛역'), ['c']);
      expect(find('먼역', const RideFilter(matchTo: false)), isEmpty);
    });

    test('빈 검색어는 거르지 않는다', () {
      expect(find('  '), hasLength(3));
    });
  });

  group('거르기', () {
    final rides = [
      _ride('jr', lineIds: {'l_jr'}),
      _ride('other', lineIds: {'l_other'}),
      _ride('through', lineIds: {'l_jr', 'l_other'}),
      _ride('unknown', lineIds: {'l_gone'}),
      _ride('imported', lineIds: {'l_jr'}, importSource: 'noritsubushi:a.csv'),
    ];
    Set<RailTone> tones(RideSummary ride) => {
          for (final line in ride.lineIds)
            ...switch (line) {
              'l_jr' => {RailTone.jr},
              'l_other' => {RailTone.other},
              _ => <RailTone>{},
            },
        };
    List<String> keep(RideFilter filter) => _ids(arrangeRides(rides, RideQuery(filter: filter), tonesOf: tones).rides)..sort();

    test('JR·JR 외. 직통으로 둘 다 지난 기록은 양쪽에 든다', () {
      expect(keep(const RideFilter()), hasLength(5));
      expect(keep(const RideFilter(nonJr: false)), ['imported', 'jr', 'through']);
      expect(keep(const RideFilter(jr: false)), ['other', 'through']);
      expect(keep(const RideFilter(jr: false, nonJr: false)), isEmpty);
    });

    test('직접 기록·노리츠부시', () {
      expect(keep(const RideFilter(imported: false)), ['jr', 'other', 'through', 'unknown']);
      expect(keep(const RideFilter(manual: false)), ['imported']);
    });

    test('기본값 판정과 목록을 줄이는 거르기', () {
      expect(const RideFilter().isDefault, isTrue);
      expect(const RideFilter(matchVia: false).isDefault, isFalse);
      expect(const RideFilter(matchVia: false).narrows, isFalse);
      expect(const RideFilter(jr: false).narrows, isTrue);
      expect(const RideQuery(text: 'a').narrowing, isTrue);
      expect(const RideQuery().narrowing, isFalse);
    });
  });

  test('역 기준 목록의 노드: 환승역이면 환승역 전체, 아니면 역 묶음', () {
    final network = Network(
      const NetworkData(
        routes: [],
        edges: [],
        routeEdges: [],
        stops: [],
        attrs: [],
        lives: [],
        units: [],
        publicNodes: {},
        nodeGroups: {'a1': 'g', 'a2': 'g', 'b1': 'h', 'b2': 'h'},
        lineOrder: [],
      ),
    );
    const hubOf = {'a1': 'sh_a1', 'c': 'sh_a1'};
    expect(stationScopeNodes(network, hubOf, 'a1'), {'a1', 'a2', 'c'});
    expect(stationScopeNodes(network, hubOf, 'sh_a1'), {'a1', 'a2', 'c'});
    expect(stationScopeNodes(network, hubOf, 'b1'), {'b1', 'b2'});
    expect(stationScopeNodes(network, hubOf, 'z'), {'z'});
  });

  group('이어 탄 기록 묶음 단위 (DESIGN §6.1)', () {
    // 1.1.0 묶음 j(3건, 둘째를 나눈 조각 j2b는 같은 차례), 따로 남긴 x·y, 날짜를 따로 고친 묶음 k(옛 자료)
    final rides = [
      _ride('j1', date: '2024-05-01', km10: 100, created: 100, updated: 100, journey: 'j1', seq: 0, fromNode: 'a', toNode: 'b', line: 'L1'),
      _ride('j2', date: '2024-05-01', km10: 200, created: 100, updated: 150, journey: 'j1', seq: 1, fromNode: 'b', toNode: 'm', line: 'L2'),
      _ride('j2b', date: '2024-05-01', km10: 50, created: 101, updated: 101, journey: 'j1', seq: 1, fromNode: 'm', toNode: 'c', line: 'L2'),
      _ride('j3', date: '2024-05-01', km10: null, created: 100, updated: 100, journey: 'j1', seq: 2, fromNode: 'c', toNode: 'd', line: 'L3'),
      _ride('x', date: '2024-06-01', km10: 400, created: 300, updated: 300),
      _ride('y', date: '2024-04-01', km10: 10, created: 50, updated: 50),
      _ride('k1', date: '2024-03-01', km10: 5, created: 200, updated: 200, journey: 'k1', seq: 0, fromNode: 'p', toNode: 'q'),
      _ride('k2', date: '2024-07-01', km10: 5, created: 200, updated: 400, journey: 'k1', seq: 1, fromNode: 'q', toNode: 'r'),
    ];
    String idOf(RideListUnit unit) => switch (unit) {
          SingleUnit(:final ride) => ride.rideId.value,
          JourneyUnit(:final key) => 'J:${key.value}',
        };
    List<String> units(RideQuery query, {Set<RideId>? within}) =>
        [for (final unit in arrangeRides(rides, query, tonesOf: _none, within: within).units) idOf(unit)];

    test('묶음 줄 값: 노선 열·거리(모르는 하위는 「?」)·날짜 범위·추가 최소·수정 최대', () {
      final j = arrangeRides(rides, const RideQuery(), tonesOf: _none).units.whereType<JourneyUnit>().firstWhere((u) => u.key.value == 'j1');
      expect(_ids(j.journey.members), ['j1', 'j2', 'j2b', 'j3'], reason: '묶음 차례(seq, 만든 시각)');
      expect(j.journey.lines, ['L1', 'L2', 'L3'], reason: '이웃한 같은 노선은 접음');
      expect(j.journey.km10, 350);
      expect(j.journey.kmPartial, isTrue);
      expect(j.journey.sameDate, isTrue);
      expect([j.journey.createdAtMs, j.journey.updatedAtMs], [100, 150]);
      final k = arrangeRides(rides, const RideQuery(), tonesOf: _none).units.whereType<JourneyUnit>().firstWhere((u) => u.key.value == 'k1');
      expect([k.journey.dateFrom, k.journey.dateTo, k.journey.sortDate], ['2024-03-01', '2024-07-01', '2024-03-01']);
      expect(k.journey.sameDate, isFalse);
    });

    test('범위·모르는 날짜: lo 최소·hi 최대, 섞이면 일부 모름, 모두 모르면 맨 아래', () {
      final mixed = [
        _ride('a', date: '2024-05-XX', journey: 'a', seq: 0, fromNode: 'p', toNode: 'q'),
        _ride('b', date: '2024-04-20', journey: 'a', seq: 1, fromNode: 'q', toNode: 'r'),
        _ride('c', date: null, journey: 'a', seq: 2, fromNode: 'r', toNode: 's'),
        _ride('u1', date: null, journey: 'u1', seq: 0, fromNode: 'p', toNode: 'q'),
        _ride('u2', date: null, journey: 'u1', seq: 1, fromNode: 'q', toNode: 'r'),
        _ride('z', date: '2020-01-01'),
      ];
      final arranged = arrangeRides(mixed, const RideQuery(), tonesOf: _none).units;
      final a = arranged.whereType<JourneyUnit>().firstWhere((u) => u.key.value == 'a').journey;
      expect([a.dateFrom, a.dateTo, a.dateMixed], ['2024-04-20', '2024-05-XX', true]);
      expect([for (final unit in arranged) idOf(unit)], ['J:a', 'z', 'J:u1']);
      expect([for (final unit in arrangeRides(mixed, const RideQuery(sort: RideSort(descending: false)), tonesOf: _none).units) idOf(unit)],
          ['z', 'J:a', 'J:u1']);
    });

    test('네 정렬 × 방향: 묶음은 묶음 줄 값으로 하나로 선다', () {
      expect(units(const RideQuery()), ['x', 'J:j1', 'y', 'J:k1']);
      expect(units(const RideQuery(sort: RideSort(descending: false))), ['J:k1', 'y', 'J:j1', 'x']);
      expect(units(const RideQuery(sort: RideSort(key: RideSortKey.distance))), ['x', 'J:j1', 'y', 'J:k1']);
      expect(units(const RideQuery(sort: RideSort(key: RideSortKey.distance, descending: false))), ['y', 'J:k1', 'J:j1', 'x'],
          reason: '같은 거리는 탑승일 내림');
      expect(units(const RideQuery(sort: RideSort(key: RideSortKey.added))), ['x', 'J:k1', 'J:j1', 'y']);
      expect(units(const RideQuery(sort: RideSort(key: RideSortKey.added, descending: false))), ['y', 'J:j1', 'J:k1', 'x']);
      expect(units(const RideQuery(sort: RideSort(key: RideSortKey.updated))), ['J:k1', 'x', 'J:j1', 'y']);
      expect(units(const RideQuery(sort: RideSort(key: RideSortKey.updated, descending: false))), ['y', 'J:j1', 'x', 'J:k1']);
    });

    test('살아 있는 형제가 없는 묶음 기록은 기록 하나', () {
      final lone = [_ride('j1', date: '2024-05-01', journey: 'j1', seq: 0), _ride('x', date: '2024-06-01')];
      expect([for (final unit in arrangeRides(lone, const RideQuery(), tonesOf: _none).units) idOf(unit)], ['x', 'j1']);
    });

    test('검색이 일부에만 맞으면 저절로 펼침·강조, 모두 맞으면 접힌 채, 하나도 안 맞으면 숨김', () {
      final some = arrangeRides(rides, const RideQuery(text: 'L2'), tonesOf: _none);
      final j = some.units.single as JourneyUnit;
      expect(j.autoExpand, isTrue);
      expect(j.highlight, {const RideId('j2'), const RideId('j2b')});
      expect(_ids(some.rides), ['j2', 'j2b'], reason: '모두 선택은 맞은 기록');
      final all = arrangeRides(rides, const RideQuery(text: 'L'), tonesOf: _none);
      expect(all.units.whereType<JourneyUnit>().map((u) => (u.autoExpand, u.partial)), everyElement((false, false)));
      expect(arrangeRides(rides, const RideQuery(text: 'zzz'), tonesOf: _none).units, isEmpty);
    });

    test('연결 역: 경계 역에 맞으면 두 하위 모두, 탄 역·내린 역 범위 하나를 꺼도 둘 다', () {
      const index = RideSearchIndex(nodeNames: {'m': ['메이'], 'c': ['씨역']});
      for (final filter in [const RideFilter(), const RideFilter(matchFrom: false), const RideFilter(matchTo: false)]) {
        final found = arrangeRides(rides, RideQuery(text: '씨역', filter: filter), tonesOf: _none, index: index);
        final j = found.units.single as JourneyUnit;
        expect(j.highlight, {const RideId('j2b'), const RideId('j3')}, reason: '$filter');
      }
      // 나누기 조각 경계(m)도 같은 규칙
      final split = arrangeRides(rides, const RideQuery(text: '메이'), tonesOf: _none, index: index).units.single as JourneyUnit;
      expect(split.highlight, {const RideId('j2'), const RideId('j2b')});
      // 범위를 둘 다 끄면 경계는 넓히지 않는다(구간 안 역으로만)
      expect(arrangeRides(rides, const RideQuery(text: '씨역', filter: RideFilter(matchFrom: false, matchTo: false)), tonesOf: _none, index: index).units,
          isEmpty);
    });

    test('연결 역: 걸어서 갈아탄 두 역도 한 연결 역이고, 묶음은 확인 필요가 아니다', () {
      const index = RideSearchIndex(nodeNames: {'x': ['산노미야']});
      final pair = [_ride('w1', fromNode: 'a', toNode: 'x', journey: 'w', seq: 0), _ride('w2', fromNode: 'y', toNode: 'z', journey: 'w', seq: 1)];
      bool walks(String a, String b) => {a, b}.containsAll(const {'x', 'y'});
      JourneyUnit unit({StationWalk? by}) =>
          arrangeRides(pair, const RideQuery(text: '산노미야'), tonesOf: _none, index: index, walks: by).units.single as JourneyUnit;
      expect(unit(by: walks).journey.shape, JourneyShape.ok);
      expect(unit(by: walks).matched, {const RideId('w1'), const RideId('w2')});
      expect(unit().matched, {const RideId('w1')});
      expect(unit().journey.shape.kind, JourneyShapeKind.gap);
    });

    test('거르기만이면 접힌 채 k/n, 노선·역 자리는 저절로 펼침', () {
      Set<RailTone> tones(RideSummary ride) => ride.rideId.value == 'j2' ? {RailTone.other} : {RailTone.jr};
      final filtered = arrangeRides(rides, const RideQuery(filter: RideFilter(nonJr: false)), tonesOf: tones);
      final j = filtered.units.whereType<JourneyUnit>().firstWhere((u) => u.key.value == 'j1');
      expect([j.autoExpand, j.partial, j.matched.length], [false, true, 3]);
      final scoped = arrangeRides(rides, const RideQuery(), tonesOf: _none, within: {const RideId('j3'), const RideId('x')});
      expect([for (final unit in scoped.units) idOf(unit)], ['x', 'J:j1']);
      final inScope = scoped.units.whereType<JourneyUnit>().single;
      expect([inScope.autoExpand, inScope.highlight], [true, {const RideId('j3')}]);
      expect(inScope.journey.members.length, 4, reason: '자리 밖 형제까지 묶음 전체');
    });

    test('묶음 모양: 짝 어긋남·끊김이 단위에 실린다', () {
      final broken = [
        _ride('a', journey: 'a', seq: 0, fromNode: 'p', toNode: 'q'),
        _ride('b', journey: 'a', seq: 1, fromNode: 'x', toNode: 'y'),
      ];
      final j = arrangeRides(broken, const RideQuery(), tonesOf: _none).units.single as JourneyUnit;
      expect((j.journey.shape.kind, j.journey.shape.needsReview), (JourneyShapeKind.gap, true));
    });

    test('여정 화면 차례: 묶음은 첫 기록 자리에 서고 안은 출발 노선부터', () {
      final shuffled = [rides[3], rides[4], rides[0], rides[2], rides[1]];
      expect(_ids(orderJourneys(shuffled)), ['j1', 'j2', 'j2b', 'j3', 'x']);
    });
  });
}
