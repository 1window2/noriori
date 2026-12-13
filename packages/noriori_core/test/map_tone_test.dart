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

  group('점의 칠', () {
    StationPaints paints({
      Set<int> edges = const {},
      List<String> alighted = const [],
      List<String> visited = const [],
      List<String> ridden = const [],
      Map<int, Set<String>> lines = const {},
      Map<String, String> hubOf = _hubs,
    }) {
      final marks = stationMarks(network, alighted: alighted, visited: visited, ridden: ridden);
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
      expect(out.groups[1], const MarkPaint(StationMark.stepped, jr: StationMark.stepped));
      expect(out.groups[2], const MarkPaint(StationMark.passed, jr: StationMark.passed));
    });

    test('JR과 그 밖을 함께 탄 역은 반반이고 반쪽마다 밟음을 따로 안다', () {
      // a에서 b를 지나 c1(JR 노드)까지는 지나갔고 c2(그 밖 노드)에서 내렸다
      final out = paints(edges: const {1, 2, 3}, ridden: const ['a', 'b', 'c1', 'c2', 'd'], alighted: const ['c2']);
      final b = out.groups[2]!;
      expect(b.split, isTrue);
      expect((b.jr, b.other), (StationMark.passed, StationMark.passed));
      final c = out.groups[3]!;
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
      expect(out.groups[7]!.closedOnly, isTrue);
      expect(out.groups[8]!.closedOnly, isTrue);
    });

    test('지금 선을 하나라도 탔으면 폐선보다 그 색이 먼저다', () {
      final out = paints(edges: const {6, 7}, ridden: const ['f', 'g', 'h']);
      expect(out.groups[7], const MarkPaint(StationMark.passed, other: StationMark.passed));
    });

    test('방문만 한 역은 그날 그 역에 서는 분모 안 노선의 갈래다', () {
      final out = paints(visited: const ['a', 'd', 'f']);
      expect(out.groups[1], const MarkPaint(StationMark.stepped, jr: StationMark.stepped));
      // d에는 JR·그 밖 공용선(e3)과 3섹(e4)이 선다
      expect(out.groups[4], const MarkPaint(StationMark.stepped, jr: StationMark.stepped, other: StationMark.stepped));
      // f에는 그 밖(e5 lo)만 선다: 분모 밖 JR 연결선(lx)과 분모 밖 사철(e6)은 세지 않는다
      expect(out.groups[6], const MarkPaint(StationMark.stepped, other: StationMark.stepped));
    });

    test('탄 선이 닿지 않는 노드를 방문하면 그 노드에 서는 갈래의 반쪽이 꽉 찬다', () {
      // b를 지나 c2에서 내리지 않고 지나갔다(그 밖). 같은 역의 JR 노드 c1은 방문만 했다
      final out = paints(edges: const {1, 2}, ridden: const ['a', 'b', 'c2'], visited: const ['c1']);
      expect(out.groups[3], const MarkPaint(StationMark.stepped, other: StationMark.stepped));
      // 두 노드 모두 탄 선이 닿으면 방문은 그 노드의 갈래만 꽉 채운다
      final both = paints(edges: const {1, 2, 3}, ridden: const ['a', 'b', 'c1', 'c2', 'd'], visited: const ['c1'], lines: const {3: {'lj'}});
      expect(both.groups[3], const MarkPaint(StationMark.stepped, jr: StationMark.stepped, other: StationMark.passed));
    });

    test('표시가 없는 역은 칠하지 않는다', () {
      final out = paints();
      expect(out.groups, isEmpty);
      expect(out.hubs, isEmpty);
      expect(out.platforms, isEmpty);
    });
  });
}
