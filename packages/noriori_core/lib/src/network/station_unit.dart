import '../date/date_span.dart';
import 'network.dart';
import 'network_data.dart';

/// 역 기준 화면이 보는 노드. 환승역에 든 역이면 그 환승역의 모든 노드, 아니면 역 묶음의 모든 노드다.
/// [hubs]는 노드 → 환승역(`sh_` + 노드 ID)이다. 새 역이 환승역에 든 떨어진 폐역([Network.withSites])도 그 환승역의 노드다.
Set<String> stationScopeNodes(Network network, Map<String, String> hubs, String station) {
  final hubOf = identical(hubs, network.stationHubs) ? hubs : network.withSites(hubs);
  final hub = station.startsWith(_hubPrefix) ? station : hubOf[station];
  final seeds = {
    if (!station.startsWith(_hubPrefix)) station,
    if (hub != null)
      for (final MapEntry(key: node, value: of) in hubOf.entries)
        if (of == hub) node,
  };
  // 환승역 ID에 든 노드가 판에 없으면(판이 바뀜) 환승역 ID가 가리키는 노드 하나를 본다
  if (seeds.isEmpty && hub != null) seeds.add(hub.substring(_hubPrefix.length));
  return {for (final node in seeds) ...network.stationNodes(node)};
}

const _hubPrefix = 'sh_';
const _archivePrefix = 'a_';

/// 역 상세가 한 역으로 다루는 단위 (DESIGN §8.4). 지도의 환승역이 있으면 그 환승역, 없으면 역 묶음이다.
/// 열람 전용 역(`a_…`)은 노드 없이 [archive]만 가진다.
final class StationUnit {
  const StationUnit({required this.key, required this.nodes, required this.main, this.hub, this.platform, this.archive, this.site = const {}});

  /// 같은 역인지 가리는 열쇠. 어느 노드로 열었든 같은 역이면 같다.
  final String key;

  /// 이 역의 노드 전부. 열람 전용 역은 비어 있다.
  final Set<String> nodes;

  /// 이름을 읽을 노드(또는 열람 전용 역 ID). 노드로 열었으면 그 노드, 환승역으로 열었으면 환승역이 가리키는 노드다.
  final String main;

  /// 지도의 환승역 ID.
  final String? hub;

  /// 승강장 노드로 열었을 때 그 노드. 여러 노드가 있는 역에서만 뜻이 있다.
  final String? platform;

  /// 열람 전용 역 ID.
  final String? archive;

  /// 떨어진 옛 자리의 폐역(東名（旧）)으로 열었을 때 그 자리의 노드. 머리글(상태·번호)과 앞의 노선 줄(이웃 역·마지막 해)은 이 노드들만의 것이고,
  /// [nodes]의 나머지 노선은 「이 역의 다른 노선」이다. 연혁·기록은 [nodes] 전부고, 방문은 이 자리만이다([visitNodesOf]). 다른 역은 비어 있다.
  final Set<String> site;

  /// [site]만의 단위와 그 나머지의 단위. [site]가 비면 null이다.
  (StationUnit here, StationUnit rest)? get split {
    if (site.isEmpty) return null;
    final others = nodes.difference(site);
    return (StationUnit(key: key, nodes: site, main: main), StationUnit(key: key, nodes: others, main: others.firstOrNull ?? main));
  }

  bool get viewOnly => archive != null;

  /// 역 기준 기록 목록(`/rides?station=`)과 방문을 묻는 ID.
  String get scope => hub ?? main;

  @override
  bool operator ==(Object other) => other is StationUnit && other.key == key && other.main == main && other.platform == platform;

  @override
  int get hashCode => Object.hash(key, main, platform);
}

/// 역 ID(노드 `n_…`, 환승역 `sh_…`, 열람 전용 역 `a_…`)의 역 단위. 이 판에 없는 노드면 null이다.
/// 열람 전용 역이 판에 있는지는 부르는 쪽이 본다(선로망에 없다).
///
/// 환승역이 아닌 역을 노드로 열면 [StationUnit.platform]은 없다: 역 하나를 연 것이지 그 안의 승강장을 고른 것이 아니다.
StationUnit? stationUnitOf(Network network, String id) {
  if (id.startsWith(_archivePrefix)) return StationUnit(key: id, nodes: const {}, main: id, archive: id);
  final hubOf = network.stationHubs;
  final isHub = id.startsWith(_hubPrefix);
  final nodes = {
    for (final node in stationScopeNodes(network, hubOf, id))
      if (network.data.publicNodes.contains(node)) node,
  };
  if (nodes.isEmpty) return null;
  if (!isHub && !nodes.contains(id)) return null;
  final hub = isHub ? id : (hubOf[id] ?? nodes.map((node) => hubOf[node]).nonNulls.firstOrNull);
  final site = isHub ? const <String>{} : network.ownSiteNodes(id);
  final main = isHub ? (nodes.contains(id.substring(_hubPrefix.length)) ? id.substring(_hubPrefix.length) : nodes.first) : id;
  return StationUnit(
    key: hub ?? network.groupOf(id),
    nodes: nodes,
    main: main,
    hub: hub,
    platform: !isHub && hub != null && nodes.length > 1 && site.isEmpty ? id : null,
    site: site,
  );
}

/// 이 역 화면의 「가 봤음」이 보는 노드 (DESIGN §8.4). 떨어진 옛 자리로 열었으면 그 자리만, 아니면 떨어진 옛 자리를 뺀 나머지다.
/// 지도의 점이 자리마다라서, 한쪽 화면의 켜짐·끄기·잠금이 다른 자리의 방문과 승하차를 건드리지 않게 한다. 방문한 역 수는 역 묶음으로 센다.
Set<String> visitNodesOf(Network network, StationUnit unit) =>
    unit.site.isNotEmpty ? unit.site : {for (final node in unit.nodes) if (!network.data.nodeSites.containsKey(node)) node};

/// 두 역 ID가 같은 역 단위인가.
bool sameStationUnit(Network network, String a, String b) {
  final x = stationUnitOf(network, a), y = stationUnitOf(network, b);
  return x != null && y != null && x.key == y.key;
}

/// 간접환승 한 줄: 이 역에서 걸어서 갈아타는 이름이 다른 역.
final class StationTransfer {
  const StationTransfer({required this.node, required this.meters});

  /// 상대 역의 노드.
  final String node;
  final int? meters;
}

/// [unit]에서 [day]에 간접환승하는 역 (`route_link` transfer, DESIGN §2.12). 정기권 등만 인정하는 도보환승(`walk_pair`)은 넣지 않는다.
/// 지도가 한 환승역으로 그리는 역은 이 역의 노선 목록에 이미 있으므로 뺀다. 가까운 역이 먼저다.
List<StationTransfer> stationTransfers(Network network, StationUnit unit, DateSpan day) {
  final found = <String, StationTransfer>{};
  for (final node in unit.nodes) {
    for (final other in network.walksFrom(node, day)) {
      if (unit.nodes.contains(other) || network.transferKind(node, other, day) != TransferKind.indirect) continue;
      // 그날 서는 역만 갈아탈 수 있다
      if (!network.routesAt(other).any((route) => network.stopsOn(route, other, day))) continue;
      final key = network.stationHubs[other] ?? network.groupOf(other);
      final meters = network.walkMeters(node, other);
      final held = found[key];
      if (held == null || (meters ?? _far) < (held.meters ?? _far)) found[key] = StationTransfer(node: other, meters: meters);
    }
  }
  return found.values.toList()
    ..sort((a, b) {
      final near = (a.meters ?? _far).compareTo(b.meters ?? _far);
      return near != 0 ? near : a.node.compareTo(b.node);
    });
}

const _far = 1 << 30;
