import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

// redirect 읽기 (DESIGN §2.10 「redirect 규칙」, ARCHITECTURE §7.3 #2). 은퇴한 ID를 가리키는 기록을 해석할 때만 새 ID로 옮겨 읽고,
// 저장된 기록의 ID는 고치지 않는다. 1:1은 사슬 끝까지, 1:N은 needs_input, 묘비·순환은 invalid다.

const ongoing = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);

NetStop stop(String routeId, int seq, String node) =>
    NetStop(routeId: routeId, seq: seq, node: node, kmCum: null, isStop: true, period: ongoing);

NetAttr attr(String edge, String line) => NetAttr(
      edgeId: edge,
      lineId: line,
      operatorId: 'o_test',
      lineageId: 'lg-$line',
      carryoverGroup: 'c-$line',
      period: ongoing,
    );

const redirects = [
  // 1:1 한 단계
  NetRedirect(oldId: 'n_old_a', kind: 'node', mode: RedirectMode.redirect, newId: 'n_a'),
  // 여러 판을 건너뛴 사슬: n_older → n_mid → n_c
  NetRedirect(oldId: 'n_older', kind: 'node', mode: RedirectMode.redirect, newId: 'n_mid'),
  NetRedirect(oldId: 'n_mid', kind: 'node', mode: RedirectMode.redirect, newId: 'n_c'),
  NetRedirect(oldId: 'r_old', kind: 'route', mode: RedirectMode.redirect, newId: 'r_main'),
  NetRedirect(oldId: 'l_old', kind: 'line', mode: RedirectMode.redirect, newId: 'l_main'),
  // 1:N 분리
  NetRedirect(oldId: 'n_split', kind: 'node', mode: RedirectMode.split, newId: 'n_a'),
  NetRedirect(oldId: 'n_split', kind: 'node', mode: RedirectMode.split, newId: 'n_b'),
  NetRedirect(oldId: 'l_split', kind: 'line', mode: RedirectMode.split, newId: 'l_main'),
  NetRedirect(oldId: 'l_split', kind: 'line', mode: RedirectMode.split, newId: 'l_other'),
  // 묘비
  NetRedirect(oldId: 'n_dead', kind: 'node', mode: RedirectMode.tombstone),
  NetRedirect(oldId: 'l_dead', kind: 'line', mode: RedirectMode.tombstone),
  // 깨진 팩의 순환(빌드가 막지만 앱은 멈추지 않는다)
  NetRedirect(oldId: 'n_loop1', kind: 'node', mode: RedirectMode.redirect, newId: 'n_loop2'),
  NetRedirect(oldId: 'n_loop2', kind: 'node', mode: RedirectMode.redirect, newId: 'n_loop1'),
];

/// 계통 r_main(노선 l_main): n_a–n_b–n_c, 계통 r_other(노선 l_other): n_c–n_d.
NetworkData data({List<NetRedirect> rows = redirects}) => NetworkData(
      routes: const [
        NetRoute(id: 'r_main', lineId: 'l_main', role: 'main', fromNode: 'n_a', toNode: 'n_c', closed: false),
        NetRoute(id: 'r_other', lineId: 'l_other', role: 'main', fromNode: 'n_c', toNode: 'n_d', closed: false),
      ],
      edges: const [
        NetEdge(id: 'e_ab', n: 1, from: 'n_a', to: 'n_b', meters: 1200),
        NetEdge(id: 'e_bc', n: 2, from: 'n_b', to: 'n_c', meters: 800),
        NetEdge(id: 'e_cd', n: 3, from: 'n_c', to: 'n_d', meters: 500),
      ],
      routeEdges: const [
        NetRouteEdge(routeId: 'r_main', seq: 0, edgeId: 'e_ab'),
        NetRouteEdge(routeId: 'r_main', seq: 1, edgeId: 'e_bc'),
        NetRouteEdge(routeId: 'r_other', seq: 0, edgeId: 'e_cd'),
      ],
      stops: [
        stop('r_main', 0, 'n_a'),
        stop('r_main', 1, 'n_b'),
        stop('r_main', 2, 'n_c'),
        stop('r_other', 0, 'n_c'),
        stop('r_other', 1, 'n_d'),
      ],
      attrs: [attr('e_ab', 'l_main'), attr('e_bc', 'l_main'), attr('e_cd', 'l_other')],
      lives: [for (final e in ['e_ab', 'e_bc', 'e_cd']) NetLife(edgeId: e, suspended: false, period: ongoing)],
      units: const [],
      publicNodes: const {'n_a', 'n_b', 'n_c', 'n_d'},
      nodeGroups: const {'n_a': 'g_a', 'n_b': 'g_b', 'n_c': 'g_c', 'n_d': 'g_d'},
      redirects: rows,
    );

RideLeg leg(String line, String route, String from, String to, {int seq = 0}) => RideLeg(
      seq: seq,
      lineId: LineId(line),
      routeId: RouteId(route),
      fromNode: NodeId(from),
      toNode: NodeId(to),
      lineLabel: '',
      fromLabel: '',
      toLabel: '',
    );

Ride ride(List<RideLeg> legs, {List<String> transfers = const []}) => Ride(
      rideId: const RideId('ride'),
      legs: legs,
      datasetVersion: 'old-edition',
      createdAt: 1,
      updatedAt: 1,
      deviceId: 'd',
      dateInput: '2010-05-01',
      transferNodes: [for (final node in transfers) NodeId(node)],
    );

void main() {
  final network = Network(data());
  final resolver = RouteResolver(network);
  final interpreter = RideInterpreter(network);

  group('resolveId', () {
    test('redirect가 없는 ID는 그대로', () {
      expect(network.resolveId('n_a').fate, IdFate.same);
      expect(network.resolveId('n_a').id, 'n_a');
      expect(network.resolveId('n_unknown').fate, IdFate.same);
    });

    test('1:1 한 단계와 여러 단계 사슬을 끝까지 따라간다', () {
      expect(network.resolveId('n_old_a').fate, IdFate.moved);
      expect(network.resolveId('n_old_a').id, 'n_a');
      final chain = network.resolveId('n_older');
      expect(chain.fate, IdFate.moved);
      expect(chain.id, 'n_c');
      expect(chain.usable, isTrue);
    });

    test('1:N은 후보를 팩의 차례로 돌려준다', () {
      final split = network.resolveId('n_split');
      expect(split.fate, IdFate.split);
      expect(split.candidates, ['n_a', 'n_b']);
      expect(split.usable, isFalse);
    });

    test('묘비와 순환', () {
      expect(network.resolveId('n_dead').fate, IdFate.tombstone);
      expect(network.resolveId('n_loop1').fate, IdFate.cycle);
      expect(network.resolveId('n_loop2').fate, IdFate.cycle);
    });

    test('redirect 행이 없는 판은 손대지 않는다', () {
      final plain = Network(data(rows: const []));
      expect(plain.hasRedirects, isFalse);
      expect(plain.resolveId('n_old_a').fate, IdFate.same);
      expect(RouteResolver(plain).record('r_old', 'n_a', 'n_c').status, ResolveStatus.unknownRef);
    });

    test('mode 글자를 읽는다', () {
      expect(RedirectMode.parse('split'), RedirectMode.split);
      expect(() => RedirectMode.parse('merge'), throwsFormatException);
    });

    test('split 후보가 다시 redirect 사슬을 타면 끝 ID까지 풀어 돌려준다', () {
      final chained = Network(data(rows: const [
        ...redirects,
        NetRedirect(oldId: 'n_split_chain', kind: 'node', mode: RedirectMode.split, newId: 'n_older'),
        NetRedirect(oldId: 'n_split_chain', kind: 'node', mode: RedirectMode.split, newId: 'n_b'),
        // 중첩 split 평탄화 및 중복 제거
        NetRedirect(oldId: 'n_split_nested', kind: 'node', mode: RedirectMode.split, newId: 'n_split'),
        NetRedirect(oldId: 'n_split_nested', kind: 'node', mode: RedirectMode.split, newId: 'n_b'),
        // 한 후보가 묘비면 살아 있는 단일 후보로 moved
        NetRedirect(oldId: 'n_split_one_alive', kind: 'node', mode: RedirectMode.split, newId: 'n_older'),
        NetRedirect(oldId: 'n_split_one_alive', kind: 'node', mode: RedirectMode.split, newId: 'n_dead'),
        // 두 후보가 같은 끝 ID로 모이면 중복 제거되어 moved
        NetRedirect(oldId: 'n_split_merge', kind: 'node', mode: RedirectMode.split, newId: 'n_old_a'),
        NetRedirect(oldId: 'n_split_merge', kind: 'node', mode: RedirectMode.split, newId: 'n_a'),
        // 모든 후보가 묘비면 tombstone
        NetRedirect(oldId: 'n_split_all_dead', kind: 'node', mode: RedirectMode.split, newId: 'n_dead'),
        NetRedirect(oldId: 'n_split_all_dead', kind: 'node', mode: RedirectMode.split, newId: 'n_dead2'),
        NetRedirect(oldId: 'n_dead2', kind: 'node', mode: RedirectMode.tombstone),
        // split 후보가 원래 ID나 순환으로 되돌아가면 cycle
        NetRedirect(oldId: 'n_split_self', kind: 'node', mode: RedirectMode.split, newId: 'n_a'),
        NetRedirect(oldId: 'n_split_self', kind: 'node', mode: RedirectMode.split, newId: 'n_split_self_back'),
        NetRedirect(oldId: 'n_split_self_back', kind: 'node', mode: RedirectMode.redirect, newId: 'n_split_self'),
        NetRedirect(oldId: 'n_split_loop', kind: 'node', mode: RedirectMode.split, newId: 'n_a'),
        NetRedirect(oldId: 'n_split_loop', kind: 'node', mode: RedirectMode.split, newId: 'n_loop1'),
      ]));

      final sc = chained.resolveId('n_split_chain');
      expect(sc.fate, IdFate.split);
      expect(sc.candidates, ['n_c', 'n_b']);
      final exp = RouteResolver(chained).record('r_main', 'n_split_chain', 'n_a');
      expect(exp.status, ResolveStatus.needsInput);
      expect(exp.candidates, ['n_c', 'n_b']);

      final nested = chained.resolveId('n_split_nested');
      expect(nested.fate, IdFate.split);
      expect(nested.candidates, ['n_a', 'n_b']);

      final oneAlive = chained.resolveId('n_split_one_alive');
      expect(oneAlive.fate, IdFate.moved);
      expect(oneAlive.id, 'n_c');
      expect(RouteResolver(chained).record('r_main', 'n_a', 'n_split_one_alive').status, ResolveStatus.ok);

      final merged = chained.resolveId('n_split_merge');
      expect(merged.fate, IdFate.moved);
      expect(merged.id, 'n_a');

      expect(chained.resolveId('n_split_all_dead').fate, IdFate.tombstone);
      expect(chained.resolveId('n_split_self').fate, IdFate.cycle);
      expect(chained.resolveId('n_split_loop').fate, IdFate.cycle);
    });
  });

  group('CSV duplicate key with redirects', () {
    test('은퇴한 ID로 저장된 기록도 현재 ID로 옮겨 중복 후보를 잡는다', () {
      final stored = ride([leg('l_old', 'r_old', 'n_old_a', 'n_older')]);
      final existing = ExistingRide.of(stored, network);
      expect(existing, isNotNull);

      final matched = RowMatched(
        lineId: 'l_main',
        routeId: 'r_main',
        fromNode: 'n_a',
        toNode: 'n_c',
        meters: 2000,
        legs: [leg('l_main', 'r_main', 'n_a', 'n_c')],
      );
      final importedKey = rideKeyOfMatch(matched, '2010-05-01', network);
      expect(existing!.key, importedKey);

      final index = DuplicateIndex(network, [existing]);
      expect(index.find(importedKey), hasLength(1));
    });

    test('split·묘비·순환 ID가 든 저장 기록은 중복 열쇠에서 제외한다', () {
      expect(rideKeyOf(ride([leg('l_split', 'r_main', 'n_a', 'n_c')]), network), isNull);
      expect(rideKeyOf(ride([leg('l_main', 'r_main', 'n_split', 'n_c')]), network), isNull);
      expect(rideKeyOf(ride([leg('l_dead', 'r_main', 'n_a', 'n_c')]), network), isNull);
      expect(rideKeyOf(ride([leg('l_main', 'r_main', 'n_a', 'n_dead')]), network), isNull);
      expect(rideKeyOf(ride([leg('l_main', 'r_main', 'n_loop1', 'n_c')]), network), isNull);
    });
  });

  group('RouteResolver', () {
    test('옛 계통·역 ID의 기록이 새 ID 기록과 같게 펼쳐진다', () {
      final now = resolver.record('r_main', 'n_a', 'n_c');
      final old = resolver.record('r_old', 'n_old_a', 'n_older');
      expect(now.status, ResolveStatus.ok);
      expect(old.status, ResolveStatus.ok);
      expect(old.edges, now.edges);
      expect(old.nodes, ['n_a', 'n_b', 'n_c']);
      expect(old.meters, now.meters);
      expect(old.legs.single.routeId, 'r_main');
    });

    test('1:N 분리는 needs_input과 후보', () {
      final split = resolver.record('r_main', 'n_split', 'n_c');
      expect(split.status, ResolveStatus.needsInput);
      expect(split.reason, ExpandReason.splitId);
      expect(split.candidates, ['n_a', 'n_b']);
      expect(split.saved, isFalse);
    });

    test('묘비와 순환은 invalid', () {
      final dead = resolver.record('r_main', 'n_a', 'n_dead');
      expect(dead.status, ResolveStatus.invalid);
      expect(dead.reason, ExpandReason.retiredId);
      expect(resolver.record('r_main', 'n_loop1', 'n_c').status, ResolveStatus.invalid);
    });

    test('묘비가 분리보다 앞선다', () {
      expect(resolver.record('r_main', 'n_split', 'n_dead').status, ResolveStatus.invalid);
    });
  });

  group('RideInterpreter', () {
    test('옛 ID 기록을 새 판에서 해석해도 원본 기록은 그대로다', () {
      final stored = ride([leg('l_old', 'r_old', 'n_old_a', 'n_older')], transfers: ['n_old_a']);
      final fresh = ride([leg('l_main', 'r_main', 'n_a', 'n_c')], transfers: ['n_a']);
      final before = stored.legs.single;
      final old = interpreter.ride(stored);
      final now = interpreter.ride(fresh);
      expect(old.status, ResolveStatus.ok);
      expect(old.km10, now.km10);
      expect(old.km10, 20);
      expect([for (final hit in old.edges) hit.edge], [for (final hit in now.edges) hit.edge]);
      expect({for (final hit in old.nodes) hit.node: hit.role}, {for (final hit in now.nodes) hit.node: hit.role});
      expect(old.legs.single.lineId, 'l_main');
      // 저장된 기록의 ID는 고치지 않는다
      expect(identical(stored.legs.single, before), isTrue);
      expect(stored.legs.single.routeId, 'r_old');
      expect(stored.legs.single.fromNode, 'n_old_a');
      expect(stored.legs.single.toNode, 'n_older');
      expect(stored.legs.single.lineId, 'l_old');
      expect(stored.transferNodes, ['n_old_a']);
    });

    test('노선이 묘비면 invalid, 나뉘었으면 needs_input', () {
      expect(interpreter.ride(ride([leg('l_dead', 'r_main', 'n_a', 'n_c')])).status, ResolveStatus.invalid);
      expect(interpreter.ride(ride([leg('l_split', 'r_main', 'n_a', 'n_c')])).status, ResolveStatus.needsInput);
    });

    test('여러 구간 중 하나가 나뉘거나 묘비면 그 구간만 풀지 못하고 나머지는 산다', () {
      final split = ride([leg('l_main', 'r_main', 'n_a', 'n_c'), leg('l_other', 'r_other', 'n_split', 'n_d', seq: 1)]);
      final asked = interpreter.ride(split);
      expect((asked.status, asked.awaitsAnswer), (ResolveStatus.partial, true));
      expect([for (final leg in asked.legs) (leg.input, leg.status)], [(0, ResolveStatus.ok), (1, ResolveStatus.needsInput)]);
      expect(asked.edges, isNotEmpty);
      expect(asked.edges.map((hit) => hit.legSeq).toSet(), {0});
      final dead = ride([leg('l_main', 'r_main', 'n_a', 'n_c'), leg('l_other', 'r_other', 'n_c', 'n_dead', seq: 1)]);
      final broken = interpreter.ride(dead);
      expect((broken.status, broken.awaitsAnswer), (ResolveStatus.partial, false));
      expect(broken.legs.last.status, ResolveStatus.invalid);
      expect(broken.edges.length, asked.edges.length);
      // 한 구간도 풀지 못하면 그 까닭이 기록의 상태다
      final gone = interpreter.ride(ride([leg('l_other', 'r_other', 'n_c', 'n_dead'), leg('l_other', 'r_other', 'n_split', 'n_d', seq: 1)]));
      expect((gone.status, gone.legs.length, gone.edges.length), (ResolveStatus.invalid, 0, 0));
    });

    test('방문 기록의 역도 옮겨 읽는다', () {
      const visit = Visit(
        visitId: VisitId('v'),
        nodeId: NodeId('n_older'),
        nodeLabel: '',
        nodeExplicit: true,
        createdAt: 1,
        updatedAt: 1,
        deviceId: 'd',
      );
      expect(interpreter.visit(visit).groupId, 'g_c');
      expect(visit.nodeId, 'n_older');
    });
  });
}
