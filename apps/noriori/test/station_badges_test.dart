import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/features/record/controller/journey_display.dart';
import 'package:noriori/features/record/controller/line_search_controller.dart';
import 'package:noriori_core/noriori_core.dart';

// 찾기 역 줄의 기호: 운행 계통과, 이름 그대로 안내하는 법적 노선 자체의 기호 (stationBadgesProvider).

const _always = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);

/// 2000-04-01에 끝난 기간과 그날부터의 기간.
const _before = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: '2000-04-01', toHi: '2000-04-01');
const _after = NetPeriod.fromRow(fromLo: '2000-04-01', fromHi: '2000-04-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);

/// 역 x에 모이는 노선들. 노선마다 끝 역은 제 이름이다. `l_ended`는 2000-04-01에 끝났다.
const _lines = ['l_code', 'l_twin', 'l_plain', 'l_shin', 'l_none', 'l_same', 'l_other', 'l_shared', 'l_unknown', 'l_ended', 'l_inside', 'l_ends', 'l_guide'];

/// 계통마다 달리는 노선.
const _services = {'s_code': 'l_code', 's_twin': 'l_twin', 's_plain': 'l_plain', 's_shin': 'l_shin', 's_same': 'l_same', 's_other': 'l_other', 's_shared': 'l_shared', 's_guide': 'l_guide'};

LineEmblem _emblem(String id) => LineEmblem(id: id, show: EmblemShow.vector, vector: id, aspect: 1);

final _network = Network(NetworkData(
  routes: [for (final l in _lines) NetRoute(id: 'r_$l', lineId: l, role: 'main', fromNode: 'x', toNode: 'e_$l', closed: l == 'l_ended')],
  edges: [for (final (i, l) in _lines.indexed) NetEdge(id: 'd_$l', n: i + 1, from: 'x', to: 'e_$l', meters: 1000)],
  routeEdges: [for (final l in _lines) NetRouteEdge(routeId: 'r_$l', seq: 0, edgeId: 'd_$l')],
  stops: [
    for (final l in _lines)
      for (final (seq, node) in ['x', 'e_$l'].indexed)
        NetStop(routeId: 'r_$l', seq: seq, node: node, kmCum: null, isStop: true, period: l == 'l_ended' ? _before : _always),
  ],
  attrs: [
    for (final l in _lines)
      NetAttr(edgeId: 'd_$l', lineId: l, operatorId: 'o', lineageId: 'g_$l', carryoverGroup: 'c_$l', period: l == 'l_ended' ? _before : _always),
  ],
  lives: [for (final l in _lines) NetLife(edgeId: 'd_$l', suspended: false, period: l == 'l_ended' ? _before : _always)],
  units: const [],
  publicNodes: {'x', for (final l in _lines) 'e_$l'},
  nodeGroups: const {},
  shinkansenLines: const {'l_shin'},
  services: [
    for (final MapEntry(key: s, value: l) in _services.entries)
      NetService(id: s, closed: false, editions: [
        NetServiceEdition(parts: [NetServicePart(routeId: 'r_$l', from: 'x', to: 'e_$l')], period: _always),
      ]),
  ],
));

final _marks = RouteMarks(
  lines: [
    const RouteMark(owner: 'l_code', code: 'JE'),
    const RouteMark(owner: 'l_twin', code: 'JY'),
    const RouteMark(owner: 'l_same', code: 'JC'),
    RouteMark(owner: 'l_other', code: 'S', emblem: _emblem('one_S')),
    RouteMark(owner: 'l_shared', code: 'S', emblem: _emblem('one_S')),
    const RouteMark(owner: 'l_ended', code: 'OLD', period: _before),
    const RouteMark(owner: 'l_ended', code: 'NEW', period: _after),
    // 역 x를 가운데에 둔 구간, 역 x에서 만나는 두 구간
    const RouteMark(owner: 'l_inside', code: 'W'),
    const RouteMark(owner: 'l_inside', routeId: 'm_inside', fromNode: 'a', toNode: 'b', code: 'A'),
    const RouteMark(owner: 'l_ends', routeId: 'm_ends', fromNode: 'a', toNode: 'x', code: 'S'),
    const RouteMark(owner: 'l_ends', routeId: 'm_ends', fromNode: 'x', toNode: 'b', code: 'W'),
  ],
  services: [
    const RouteMark(owner: 's_code', code: 'JK'),
    const RouteMark(owner: 's_twin', code: 'JY'),
    const RouteMark(owner: 's_same', code: 'JC'),
    RouteMark(owner: 's_other', code: 'S', emblem: _emblem('two_S')),
    RouteMark(owner: 's_shared', code: 'S', emblem: _emblem('one_S')),
    const RouteMark(owner: 's_guide', code: 'G'),
    RouteMark(owner: 's_guide', routeId: 'm_guide', fromNode: 'x', toNode: 'b', code: 'JU', emblem: _emblem('JU')),
    const RouteMark(owner: 's_guide', routeId: 'm_guide', fromNode: 'b', toNode: 'c', code: 'FAR'),
  ],
  seqs: const {
    'm_inside': {'a': [0], 'x': [1], 'b': [2]},
    'm_ends': {'a': [0], 'x': [1], 'b': [2]},
    'm_guide': {'x': [0], 'b': [1], 'c': [2]},
  },
  hues: LineHues(
    lines: [
      for (final (line, color, period) in const [
        ('l_code', 0xC9242F, _always),
        ('l_twin', 0x80C241, _always),
        ('l_plain', 0x0072BC, _always),
        ('l_shin', 0x008803, _always),
        ('l_none', 0x777777, _always),
        ('l_same', 0xF15A22, _always),
        ('l_other', 0xED1C24, _always),
        ('l_shared', 0xED1C24, _always),
        ('l_ended', 0x111111, _before),
        ('l_ended', 0x222222, _after),
      ])
        LineHue(lineId: line, routeId: 'r_$line', from: 'x', to: 'e_$line', color: color, period: period),
    ],
    services: const [
      OwnHue('s_code', 0x00B2E5),
      OwnHue('s_twin', 0x80C241),
      OwnHue('s_plain', 0xF68B1E),
      OwnHue('s_shin', 0xE6007E),
      OwnHue('s_same', 0xF15A22),
      OwnHue('s_other', 0xED1C24),
      OwnHue('s_shared', 0xED1C24),
    ],
    seqs: {
      for (final line in _lines)
        'r_$line': {'x': const [0], 'e_$line': const [1]},
    },
  ),
);

void main() {
  Future<List<StationBadge>> badges(String lineId, {bool dim = false}) async {
    final container = ProviderContainer(overrides: [
      networkProvider.overrideWithValue(_network),
      todayProvider.overrideWithValue('2026-12-22'),
      routeMarksProvider.overrideWith((ref) async => _marks),
      sameNamedProvider.overrideWith((ref) async => const SameNames(exact: {'s_twin': 'l_twin'})),
    ]);
    addTearDown(container.dispose);
    final provider = stationBadgesProvider((node: 'x', lineId: lineId, dim: dim));
    container.listen(provider, (_, _) {});
    return container.read(provider.future);
  }

  Future<List<String>> ids(String lineId) async => [for (final b in await badges(lineId)) b.id];

  test('기호가 있는 노선에 이름이 같은 계통이 없으면 노선 자체의 기호가 맨 앞이다', () async {
    final found = await badges('l_code');
    expect([for (final b in found) (b.id, b.code)], [('l_code', 'JE'), ('s_code', 'JK')]);
  });

  test('이름이 같은 계통이 있으면 그 계통만(같은 기호가 두 번 서지 않는다)', () async {
    expect(await ids('l_twin'), ['s_twin']);
  });

  test('색만 있는 노선은 다른 계통이 있으면 더하지 않고, 新幹線은 색만 있어도 더한다', () async {
    expect(await ids('l_plain'), ['s_plain']);
    expect(await ids('l_shin'), ['l_shin', 's_shin']);
  });

  test('보일 계통이 없으면 색만 있는 노선도 그 색 칩을 단다. 색을 모르면 아무것도 없다', () async {
    final found = await badges('l_none');
    expect([for (final b in found) (b.id, b.code, b.color)], [('l_none', null, 0x777777)]);
    expect(await ids('l_unknown'), isEmpty);
  });

  test('이름은 달라도 기호와 색이 같은 계통이 있으면 노선 기호를 겹쳐 달지 않는다', () async {
    expect(await ids('l_same'), ['s_same']);
  });

  test('글자와 색이 같아도 기호 그림이 다르면 둘 다, 같은 그림이면 하나만 단다. 노선 자체의 기호가 맨 앞이다', () async {
    expect(await ids('l_other'), ['l_other', 's_other']);
    expect((await ids('l_shared')).length, 1);
  });

  test('역을 덮는 구간 기호를 모두 단다: 만나는 두 구간은 둘 다, 구간 안쪽에서는 전체 기호를 갈음한다', () async {
    expect([for (final b in await badges('l_ends')) b.code], ['S', 'W']);
    expect([for (final b in await badges('l_inside')) b.code], ['A']);
  });

  test('운행 계통의 구간 기호도 단다. 역을 덮지 않는 구간은 없다', () async {
    expect([for (final b in await badges('l_guide')) (b.code, b.emblem?.id)], [('G', null), ('JU', 'JU')]);
  });

  test('흐린 줄(지금 서지 않는 노선)은 마지막으로 다닌 날의 노선 기호다', () async {
    final found = await badges('l_ended', dim: true);
    expect([for (final b in found) (b.id, b.code)], [('l_ended', 'OLD')]);
  });
}
