import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

/// 지도의 JR·그 밖 색 갈래 (DESIGN §7.2).
const _ongoing = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);
const _until2000 = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: '2000-04-01', toHi: '2000-04-01');
const _from2000 = NetPeriod.fromRow(fromLo: '2000-04-01', fromHi: '2000-04-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);
const _until2010 = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: '2010-04-01', toHi: '2010-04-01');
const _today = '2026-12-14';

NetAttr _attr(String edge, String line, String operator, {NetPeriod period = _ongoing, String? lineage}) => NetAttr(
      edgeId: edge,
      lineId: line,
      operatorId: operator,
      lineageId: lineage ?? 'lg-$line',
      carryoverGroup: 'c-$line',
      period: period,
    );

NetUnit _unit(int n, String edge, String line, {bool normal = true}) => NetUnit(
      n: n,
      key: 'c-$line:$edge',
      carryover: false,
      edgeId: edge,
      meters: 1000,
      normal: normal,
      period: _ongoing,
    );

/// 선로 하나에 역이 줄지어 있다.
///   a –e1(JR)– b –e2(그 밖)– c1/c2(한 역 두 노드) –e3(JR·그 밖 공용)– d –e4(国鉄→3섹 2000)– e –e5(분모 안 그 밖 + 분모 밖 JR)– f
///   f –e6(분모 밖 사철만)– g –e7(2010 폐지)– h
/// c는 JR 노드 c1과 그 밖 노드 c2가 한 역 묶음이고, e2는 c2, e3은 c1에서 나간다. c1·c2는 환승역 sh_c의 승강장 노드다.
Network _network() => Network(
      NetworkData(
        routes: const [],
        edges: const [
          NetEdge(id: 'e1', n: 1, from: 'a', to: 'b', meters: 1000),
          NetEdge(id: 'e2', n: 2, from: 'b', to: 'c2', meters: 1000),
          NetEdge(id: 'e3', n: 3, from: 'c1', to: 'd', meters: 1000),
          NetEdge(id: 'e4', n: 4, from: 'd', to: 'e', meters: 1000),
          NetEdge(id: 'e5', n: 5, from: 'e', to: 'f', meters: 1000),
          NetEdge(id: 'e6', n: 6, from: 'f', to: 'g', meters: 1000),
          NetEdge(id: 'e7', n: 7, from: 'g', to: 'h', meters: 1000),
        ],
        routeEdges: const [],
        stops: const [],
        attrs: [
          _attr('e1', 'lj', 'o_jr'),
          _attr('e2', 'lo', 'o_private'),
          _attr('e3', 'lj', 'o_jr'),
          _attr('e3', 'lo', 'o_private', lineage: 'lg-lj'),
          _attr('e4', 'lt', 'o_jnr', period: _until2000, lineage: 'lg-t'),
          _attr('e4', 'lp', 'o_third', period: _from2000, lineage: 'lg-t'),
          _attr('e5', 'lo', 'o_private'),
          _attr('e5', 'lx', 'o_jr'),
          _attr('e6', 'lm', 'o_private'),
          _attr('e7', 'lc', 'o_jr', period: _until2010),
        ],
        lives: [
          for (final edge in ['e1', 'e2', 'e3', 'e4', 'e5', 'e6']) NetLife(edgeId: edge, suspended: false, period: _ongoing),
          const NetLife(edgeId: 'e7', suspended: false, period: _until2010),
        ],
        units: [
          _unit(1, 'e1', 'lj'),
          _unit(2, 'e2', 'lo'),
          _unit(3, 'e3', 'lj'),
          _unit(4, 'e3', 'lo'),
          _unit(5, 'e4', 'lt'),
          _unit(6, 'e4', 'lp'),
          _unit(7, 'e5', 'lo'),
          _unit(8, 'e5', 'lx', normal: false),
          _unit(9, 'e6', 'lm', normal: false),
          _unit(10, 'e7', 'lc'),
        ],
        publicNodes: const {'a', 'b', 'c1', 'c2', 'd', 'e', 'f', 'g', 'h'},
        nodeGroups: const {'a': 'g_a', 'b': 'g_b', 'c1': 'g_c', 'c2': 'g_c', 'd': 'g_d', 'e': 'g_e', 'f': 'g_f', 'g': 'g_g', 'h': 'g_h'},
        groupNumbers: const {'g_a': 1, 'g_b': 2, 'g_c': 3, 'g_d': 4, 'g_e': 5, 'g_f': 6, 'g_g': 7, 'g_h': 8},
        operators: const [
          NetOperator(id: 'o_jr', category: 'jr'),
          NetOperator(id: 'o_jnr', category: 'jr'),
          NetOperator(id: 'o_private', category: 'major_private'),
          NetOperator(id: 'o_third', category: 'public'),
        ],
      ),
    );

const _hubs = {'c1': 'sh_c', 'c2': 'sh_c'};

void main() {
  final network = _network();

  group('구간의 갈래', () {
    test('JR·国鉄은 녹색, 그 밖의 회사는 파랑이다', () {
      expect(edgeTone(network, 'e1', day: _today), RailTone.jr);
      expect(edgeTone(network, 'e2', day: _today), RailTone.other);
    });

    test('3섹 전환 구간은 넘기기 전 해는 녹색, 넘긴 해부터와 오늘은 파랑이다', () {
      expect(mapToneDay(today: _today, year: 1995), '1995-12-31');
      expect(mapToneDay(today: _today), _today);
      expect(edgeTone(network, 'e4', day: mapToneDay(today: _today, year: 1999)), RailTone.jr);
      expect(edgeTone(network, 'e4', day: mapToneDay(today: _today, year: 2000)), RailTone.other);
      expect(edgeTone(network, 'e4', day: _today), RailTone.other);
    });

    test('JR과 그 밖이 함께 쓰는 선로는 탄 노선으로 가리고, 둘 다 탔으면 JR이다', () {
      expect(edgeTone(network, 'e3', day: _today, rode: const {'lj'}), RailTone.jr);
      expect(edgeTone(network, 'e3', day: _today, rode: const {'lo'}), RailTone.other, reason: '두 노선의 사슬이 같아도 탄 노선 그대로를 먼저 본다');
      expect(edgeTone(network, 'e3', day: _today, rode: const {'lj', 'lo'}), RailTone.jr);
      expect(edgeTone(network, 'e3', day: _today), RailTone.jr, reason: '탄 노선을 모르면 JR이 먼저');
    });

    test('분모 밖 노선(연결선)은 회사를 가릴 때 빼고, 분모 밖 노선뿐이면 그 회사다', () {
      expect(edgeTone(network, 'e5', day: _today, rode: const {'lx'}), RailTone.other);
      expect(edgeTone(network, 'e6', day: _today), RailTone.other);
    });

    test('칠할 구간을 녹색·파랑·빨강(지금 달리지 않음)으로 나눈다', () {
      final tones = riddenEdgeTones(network, const {1, 2, 3, 4, 7, 99}, day: _today, riddenLines: const {3: {'lo'}});
      expect(tones.jr, {1});
      expect(tones.other, {2, 3, 4, 99});
      expect(tones.closed, {7});
      final past = riddenEdgeTones(network, const {1, 4}, day: mapToneDay(today: _today, year: 1990));
      expect(past.jr, {1, 4});
      expect(past.of(4), RailTone.jr);
      expect(past.of(7), isNull);
    });
  });

  test('기록 줄 끝 역 점: 그 끝 노선을 탄 날 맡은 회사의 갈래, 모르는 노선은 null', () {
    expect(lineEndTone(network, 'lj'), RailTone.jr);
    expect(lineEndTone(network, 'lo'), RailTone.other);
    expect(lineEndTone(network, 'lc'), RailTone.jr, reason: '폐선은 마지막 회사');
    expect(lineEndTone(network, null), isNull);
    expect(lineEndTone(network, 'nowhere'), isNull);
  });

  group('점의 칠', () {
    StationPaints paints({
      Set<int> edges = const {},
      List<String> alighted = const [],
      List<String> visited = const [],
      List<(String, RailTone)> toned = const [],
      List<String> ridden = const [],
      Map<int, Set<String>> lines = const {},
      Map<String, String> hubOf = _hubs,
    }) {
      final marks = stationMarks(network, alighted: alighted, visited: visited, ridden: ridden, tonedVisits: toned);
      return stationPaints(
        network,
        marks,
        riddenEdgeTones(network, edges, day: _today, riddenLines: lines),
        day: _today,
        hubOf: hubOf,
      );
    }

    test('한 갈래만 탄 역은 그 색의 원이다', () {
      final out = paints(edges: const {1}, ridden: const ['a', 'b'], alighted: const ['a']);
      expect(out.sites[1], const MarkPaint(StationMark.stepped, jr: StationMark.stepped));
      expect(out.sites[2], const MarkPaint(StationMark.passed, jr: StationMark.passed));
    });

    test('JR과 그 밖을 함께 탄 역은 반반이고 반쪽마다 밟음을 따로 안다', () {
      // a에서 b를 지나 c1(JR 노드)까지는 지나갔고 c2(그 밖 노드)에서 내렸다
      final out = paints(edges: const {1, 2, 3}, ridden: const ['a', 'b', 'c1', 'c2', 'd'], alighted: const ['c2']);
      final b = out.sites[2]!;
      expect(b.split, isTrue);
      expect((b.jr, b.other), (StationMark.passed, StationMark.passed));
      final c = out.sites[3]!;
      expect(c.state, StationMark.stepped);
      expect((c.jr, c.other), (StationMark.passed, StationMark.stepped));
      // 환승역은 통합 노드 하나로 같은 칠, 승강장 노드는 반반 없이 노드마다 한 색
      expect(out.hubs['sh_c'], c);
      expect(out.platforms['c1'], const MarkPaint(StationMark.passed, jr: StationMark.passed));
      expect(out.platforms['c2'], const MarkPaint(StationMark.stepped, other: StationMark.stepped));
    });

    test('같은 노드에서 두 갈래를 다 탄 승강장 노드는 JR이다', () {
      final out = paints(edges: const {1, 2}, ridden: const ['a', 'b', 'c2'], hubOf: const {'b': 'sh_b'});
      expect(out.hubs['sh_b'], const MarkPaint(StationMark.passed, jr: StationMark.passed, other: StationMark.passed));
      expect(out.platforms['b'], const MarkPaint(StationMark.passed, jr: StationMark.passed));
    });

    test('폐선만 탄 지금 역은 폐선 칠이다 (폐선을 끄면 화면이 칠하지 않음)', () {
      final out = paints(edges: const {7}, ridden: const ['g', 'h']);
      expect(out.sites[7]!.closedOnly, isTrue);
      expect(out.sites[8]!.closedOnly, isTrue);
    });

    test('지금 선을 하나라도 탔으면 폐선보다 그 색이 먼저다', () {
      final out = paints(edges: const {6, 7}, ridden: const ['f', 'g', 'h']);
      expect(out.sites[7], const MarkPaint(StationMark.passed, other: StationMark.passed));
    });

    test('방문만 한 역은 그날 그 역에 서는 분모 안 노선의 갈래다', () {
      final out = paints(visited: const ['a', 'd', 'f']);
      expect(out.sites[1], const MarkPaint(StationMark.stepped, jr: StationMark.stepped));
      // d에는 JR·그 밖 공용선(e3)과 3섹(e4)이 선다
      expect(out.sites[4], const MarkPaint(StationMark.stepped, jr: StationMark.stepped, other: StationMark.stepped));
      // f에는 그 밖(e5 lo)만 선다: 분모 밖 JR 연결선(lx)과 분모 밖 사철(e6)은 세지 않는다
      expect(out.sites[6], const MarkPaint(StationMark.stepped, other: StationMark.stepped));
    });

    test('탄 선이 닿지 않는 노드를 방문하면 그 노드에 서는 갈래의 반쪽이 꽉 찬다', () {
      // b를 지나 c2에서 내리지 않고 지나갔다(그 밖). 같은 역의 JR 노드 c1은 방문만 했다
      // c1에는 JR·그 밖 공용선(e3)이 서므로 타지 않은 JR 반쪽도 더해 반반이다
      final out = paints(edges: const {1, 2}, ridden: const ['a', 'b', 'c2'], visited: const ['c1']);
      expect(out.sites[3], const MarkPaint(StationMark.stepped, jr: StationMark.stepped, other: StationMark.stepped));
      // 두 노드 모두 탄 선이 닿으면 방문은 그 노드의 갈래만 꽉 채운다
      final both = paints(edges: const {1, 2, 3}, ridden: const ['a', 'b', 'c1', 'c2', 'd'], visited: const ['c1'], lines: const {3: {'lj'}});
      expect(both.sites[3], const MarkPaint(StationMark.stepped, jr: StationMark.stepped, other: StationMark.passed));
    });

    test('표시가 없는 역은 칠하지 않는다', () {
      final out = paints();
      expect(out.sites, isEmpty);
      expect(out.hubs, isEmpty);
      expect(out.platforms, isEmpty);
    });

    group('갈래를 고른 방문 (visit.tone)', () {
      const jrOnly = {3: {'lj'}};

      test('JR만 승하차한 환승역에서 JR 외 방문을 켜면 반반이다', () {
        // c1에서 JR(e3 lj)로 내렸다. 그 밖 노드 c2는 탄 선이 닿지 않는다
        final before = paints(edges: const {3}, ridden: const ['c1', 'd'], alighted: const ['c1'], lines: jrOnly);
        expect(before.hubs['sh_c'], const MarkPaint(StationMark.stepped, jr: StationMark.stepped));
        final after = paints(
          edges: const {3},
          ridden: const ['c1', 'd'],
          alighted: const ['c1'],
          lines: jrOnly,
          toned: const [('c2', RailTone.other)],
        );
        expect(after.hubs['sh_c'], const MarkPaint(StationMark.stepped, jr: StationMark.stepped, other: StationMark.stepped));
      });

      test('JR로 지나가기만 한 환승역에서 JR 외 방문을 켜면 JR 반쪽은 뚫린 채 반반이다', () {
        final out = paints(
          edges: const {3},
          ridden: const ['c1', 'd'],
          lines: jrOnly,
          toned: const [('c2', RailTone.other)],
        );
        expect(out.hubs['sh_c'], const MarkPaint(StationMark.stepped, jr: StationMark.passed, other: StationMark.stepped));
      });

      test('타지 않은 JR·JR 외 환승역은 고른 갈래만 칠한다', () {
        expect(
          paints(toned: const [('c1', RailTone.jr)]).hubs['sh_c'],
          const MarkPaint(StationMark.stepped, jr: StationMark.stepped),
        );
        expect(
          paints(toned: const [('c2', RailTone.other)]).hubs['sh_c'],
          const MarkPaint(StationMark.stepped, other: StationMark.stepped),
        );
        expect(
          paints(toned: const [('c1', RailTone.jr), ('c2', RailTone.other)]).hubs['sh_c'],
          const MarkPaint(StationMark.stepped, jr: StationMark.stepped, other: StationMark.stepped),
        );
      });

      test('한 노드가 두 갈래를 맡는 역은 방문의 갈래로 반쪽을 가린다', () {
        // d에는 JR·그 밖 공용선(e3)과 3섹(e4)이 선다(盛岡·青森처럼 노드 하나)
        const hubOf = {'d': 'sh_d'};
        expect(
          paints(toned: const [('d', RailTone.other)], hubOf: hubOf).hubs['sh_d'],
          const MarkPaint(StationMark.stepped, other: StationMark.stepped),
        );
        expect(
          paints(toned: const [('d', RailTone.jr)], hubOf: hubOf).hubs['sh_d'],
          const MarkPaint(StationMark.stepped, jr: StationMark.stepped),
        );
        // JR로 d를 지나갔다. 그 밖 방문은 JR 반쪽을 채우지 않는다
        final passed = paints(
          edges: const {3},
          ridden: const ['c1', 'd'],
          lines: jrOnly,
          toned: const [('d', RailTone.other)],
          hubOf: hubOf,
        );
        expect(passed.hubs['sh_d'], const MarkPaint(StationMark.stepped, jr: StationMark.passed, other: StationMark.stepped));
        // 역 전체 방문은 전처럼 그 노드에 서는 갈래를 모두 채운다
        expect(
          paints(visited: const ['d'], hubOf: hubOf).hubs['sh_d'],
          const MarkPaint(StationMark.stepped, jr: StationMark.stepped, other: StationMark.stepped),
        );
      });

      test('갈래 없는 옛 방문은 전과 같다', () {
        expect(
          paints(visited: const ['c1']).hubs['sh_c'],
          const MarkPaint(StationMark.stepped, jr: StationMark.stepped, other: StationMark.stepped),
        );
        final marks = stationMarks(network, alighted: const [], visited: const ['c1'], ridden: const []);
        expect(marks.tonedOnlyNodes, isEmpty);
        expect(marks.visitTones, isEmpty);
      });

      test('갈래를 고른 방문도 역 묶음과 노드를 밟은 것으로 센다', () {
        final marks = stationMarks(
          network,
          alighted: const [],
          visited: const [],
          ridden: const [],
          tonedVisits: const [('c2', RailTone.other)],
        );
        expect(marks.stepped, {3});
        expect(marks.steppedNodes, {'c2'});
        expect(marks.tonedOnlyNodes, {'c2'});
        expect(marks.visitTones, {'c2': {RailTone.other}});
      });
    });
  });

  group('환승역 방문 토글', () {
    const jrOnly = {3: {'lj'}};

    HubVisitState state({
      List<HubVisitRow> visits = const [],
      List<String> alighted = const [],
      Set<int> edges = const {},
      Map<String, Set<int>>? rodeAt,
      Map<int, Set<String>> lines = const {},
      String hub = 'sh_c',
      Map<String, String> hubOf = _hubs,
    }) =>
        hubVisitState(
          network,
          hub: hub,
          hubOf: hubOf,
          visits: visits,
          alighted: alighted,
          // 따로 주지 않으면 탄 구간 모두 거기서 내린 기록의 것이다
          rodeAt: rodeAt ?? {for (final node in alighted) node: edges},
          edges: riddenEdgeTones(network, edges, day: _today, riddenLines: lines),
          day: _today,
        );

    test('대표 노드는 그 갈래만 맡는 노드가 먼저이고 결정적이다', () {
      // c1은 JR·그 밖 공용선(e3), c2는 그 밖(e2)만 맡는다
      expect(hubToneNode(network, 'sh_c', const ['c2', 'c1'], RailTone.jr, day: _today), 'c1');
      expect(hubToneNode(network, 'sh_c', const ['c1', 'c2'], RailTone.other, day: _today), 'c2');
      final s = state();
      expect(s.split, isTrue);
      expect(s.representatives, {RailTone.jr: 'c1', RailTone.other: 'c2'});
    });

    test('대표 노드는 환승역 ID와 같은 노드의 역 묶음 안이 먼저, 그다음 그 노드 자체다', () {
      // sh_b: b(JR e1·그 밖 e2)와 d(공용 e3·3섹 e4). 둘 다 두 갈래를 맡는다
      const hubOf = {'b': 'sh_b', 'd': 'sh_b'};
      expect(hubToneNode(network, 'sh_b', hubOf.keys, RailTone.jr, day: _today), 'b');
      expect(hubToneNode(network, 'sh_d', hubOf.keys, RailTone.jr, day: _today), 'd');
      // 같은 묶음 안(c1·c2)이 묶음 밖의 이름 같은 노드보다 먼저다
      const split = {'c1': 'sh_c2', 'c2': 'sh_c2', 'd': 'sh_c2'};
      expect(hubToneNode(network, 'sh_c2', split.keys, RailTone.jr, day: _today), 'c1');
    });

    test('켜면 그 갈래의 대표 노드에 갈래를 고른 방문을 남긴다', () {
      final s = state();
      expect(s.isOn(RailTone.jr), isFalse);
      final edit = hubVisitToggle(s, tone: RailTone.other, on: true);
      expect(edit.remove, isEmpty);
      expect(edit.add, (node: 'c2', tone: RailTone.other));
    });

    test('끄면 그 갈래의 방문만 지운다', () {
      final s = state(visits: const [
        (id: 'v1', node: 'c1', tone: RailTone.jr),
        (id: 'v2', node: 'c2', tone: RailTone.other),
      ]);
      expect((s.isOn(RailTone.jr), s.isOn(RailTone.other)), (true, true));
      final edit = hubVisitToggle(s, tone: RailTone.jr, on: false);
      expect(edit.remove, ['v1']);
      expect(edit.add, isNull);
    });

    test('역 전체 방문이 있을 때 한 갈래를 끄면 역 전체 방문을 지우고 반대 갈래 방문 하나를 남긴다', () {
      final s = state(visits: const [(id: 'v0', node: 'c1', tone: null)]);
      expect((s.isOn(RailTone.jr), s.isOn(RailTone.other)), (true, true));
      final edit = hubVisitToggle(s, tone: RailTone.jr, on: false);
      expect(edit.remove, ['v0']);
      expect(edit.add, (node: 'c2', tone: RailTone.other));
      // 반대 갈래 방문이 이미 있으면 더 남기지 않는다
      final both = state(visits: const [(id: 'v0', node: 'c1', tone: null), (id: 'v2', node: 'c2', tone: RailTone.other)]);
      expect(hubVisitToggle(both, tone: RailTone.jr, on: false).add, isNull);
    });

    test('같은 환승역인지는 승강장 노드 → 환승역으로 가린다 (역 묶음이 갈린 환승역)', () {
      // d는 c1·c2와 역 묶음이 다르지만 같은 환승역이다
      const hubOf = {'c1': 'sh_c', 'c2': 'sh_c', 'd': 'sh_c'};
      final s = state(hubOf: hubOf, visits: const [(id: 'v', node: 'd', tone: RailTone.jr), (id: 'x', node: 'a', tone: null)]);
      expect(s.visits.map((v) => v.id), ['v']);
      expect(s.isOn(RailTone.jr), isTrue);
      expect(s.whole, isFalse);
    });

    test('승하차한 갈래는 잠긴 채 켜진다', () {
      final s = state(edges: const {3}, lines: jrOnly, alighted: const ['c1']);
      expect(s.locked, {RailTone.jr});
      expect(s.isOn(RailTone.jr), isTrue);
      expect(s.isOn(RailTone.other), isFalse);
    });

    test('두 갈래가 함께 쓰는 역을 한 갈래로 지나기만 했으면 내린 갈래만 잠긴다', () {
      // b에는 JR 선(e1)과 그 밖의 선(e2)이 닿는다. e1로 와서 b에서 내렸고, 다른 기록이 e2를 탔지만 b에서 내리지 않았다
      const hubOf = {'b': 'sh_b'};
      HubVisitState at(Set<int> rode) =>
          state(hub: 'sh_b', hubOf: hubOf, alighted: const ['b'], edges: const {1, 2}, rodeAt: {'b': rode});
      expect(at(const {1}).locked, {RailTone.jr});
      expect(at(const {2}).locked, {RailTone.other});
      expect(at(const {1, 2}).locked, {RailTone.jr, RailTone.other});
      expect(edgesTouching(network, const ['b']), {1, 2});
    });

    test('갈래가 하나인 역은 한 줄 스위치로 역 전체 방문을 남기고 모두 지운다', () {
      const hubOf = {'a': 'sh_a'};
      final s = state(hub: 'sh_a', hubOf: hubOf);
      expect(s.split, isFalse);
      expect(s.tones, {RailTone.jr});
      expect(hubVisitToggle(s, tone: null, on: true).add, (node: 'a', tone: null));
      final on = state(hub: 'sh_a', hubOf: hubOf, visits: const [(id: 'v', node: 'a', tone: RailTone.jr)]);
      expect(on.anyOn, isTrue);
      expect(hubVisitToggle(on, tone: null, on: false).remove, ['v']);
    });
  });
}
