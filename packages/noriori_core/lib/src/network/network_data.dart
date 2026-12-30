import '../date/date_rules.dart';
import '../date/period.dart';
import 'station_number.dart';

/// 계통 순서대로 가는 방향과 거꾸로 가는 방향.
const seqUp = 'seq_up';
const seqDown = 'seq_down';

/// 데이터 팩의 선로망을 그대로 옮긴 값. store가 읽어 넘기고 core는 계산만 한다.
final class NetRoute {
  const NetRoute({
    required this.id,
    required this.lineId,
    required this.role,
    required this.fromNode,
    required this.toNode,
    required this.closed,
  });

  final String id;
  final String lineId;
  final String role;
  final String fromNode;
  final String toNode;

  /// 고리로 닫힌 계통(大江戸線, ポートアイランド線)이다. 폐선이라는 뜻이 아니다.
  final bool closed;
}

final class NetEdge {
  const NetEdge({
    required this.id,
    required this.n,
    required this.from,
    required this.to,
    required this.meters,
  });

  final String id;

  /// 타일과 `ride_edge`가 쓰는 정수 키.
  final int n;
  final String from;
  final String to;
  final int meters;
}

final class NetRouteEdge {
  const NetRouteEdge({required this.routeId, required this.seq, required this.edgeId});

  final String routeId;
  final int seq;
  final String edgeId;
}

/// 위치 미확인 표식 (DESIGN §7.3). 기준 역과 방향은 빌드가 정한다.
final class MapMarker {
  const MapMarker({
    required this.id,
    required this.anchorNode,
    required this.lineId,
    required this.toNode,
    required this.km,
    required this.abolished,
    required this.edges,
  });

  final int id;
  final String anchorNode;
  final String lineId;
  final String toNode;
  final double km;
  final String? abolished;

  /// 표식이 가리키는 구간. 이 중 하나라도 탔으면 빨강이다.
  final Set<int> edges;
}

/// 운행 계통. 입력 편의용이고 통계 단위가 아니다 (DESIGN §2.7).
final class NetService {
  const NetService({
    required this.id,
    required this.closed,
    required this.editions,
  });

  final String id;
  final bool closed;

  /// 시기별 판. 시작일 순이고 기간이 겹치지 않는다. 마지막이 지금 판(폐지됐으면 마지막 판)이다.
  final List<NetServiceEdition> editions;

  /// 마지막 판의 부분. 검색 결과의 끝 역처럼 날짜와 상관없는 표시에만 쓴다.
  List<NetServicePart> get parts => editions.isEmpty ? const [] : editions.last.parts;
}

/// 운행 계통의 한 판. 그 기간의 경로(parts)와 정차역이다.
final class NetServiceEdition {
  const NetServiceEdition({
    this.period = NetPeriod.always,
    required this.parts,
    this.stops,
    this.direction = 'both',
  });

  /// 판의 기간. 범위로 적힌 날짜는 넓게 본다(겹치는 판이 둘이면 늦은 판, ServiceSplitter.edition).
  final NetPeriod period;
  final List<NetServicePart> parts;

  /// 그 계통 열차가 서는 역. null이면 경로의 모든 역에 선다.
  final Set<String>? stops;

  /// `both`·`forward`. `forward`면 [parts]에 적힌 차례로만 다닌다(伊予鉄 1号線은 시계 방향, 2号線은 그 반대 방향의 고리다).
  final String direction;

  bool get isForward => direction == 'forward';

  bool halts(String node) => stops?.contains(node) ?? true;
}

final class NetServicePart {
  const NetServicePart({required this.routeId, required this.from, required this.to});

  final String routeId;
  final String from;
  final String to;
}

/// 애칭 열차 (`named_train`, DESIGN §2.13). 노선·운행 계통·분모와 이어지지 않는 이름표이고 [NamedTrains]가 법적 노선 구간으로 푼다.
final class NetNamedTrain {
  const NetNamedTrain({required this.id, required this.kind, required this.cadence, required this.period, required this.editions});

  final String id;

  /// `shinkansen`·`ltd_exp`·`express`·`rapid`·`local`·`liner`·`airport`·`sightseeing`·`night`·`route_group`.
  final String kind;

  /// `regular`·`weekend`·`seasonal`·`historical`.
  final String cadence;
  final NetPeriod period;

  /// 경로가 바뀐 날마다의 판. 기간 차례이고 겹치거나 비지 않는다.
  final List<NetTrainEdition> editions;
}

/// 애칭 열차의 한 판. 그 기간의 경로들이다.
final class NetTrainEdition {
  const NetTrainEdition({required this.period, required this.startKnown, required this.stopsKnown, required this.paths});

  /// 시작은 그 경로로 다닌 것이 확인된 첫날이다. 확인한 날짜가 없으면 [NetPeriod.startUnknown]이다.
  final NetPeriod period;

  /// 거짓이면 [period]의 시작보다 앞에도 다녔을 수 있다.
  final bool startKnown;

  /// 거짓이면 정차역을 모른다. 경로의 모든 역을 고를 수 있지만 역 상세에는 싣지 않는다.
  final bool stopsKnown;
  final List<NetTrainPath> paths;
}

/// 판 안에서 갈리는 경로 하나.
final class NetTrainPath {
  const NetTrainPath({
    required this.index,
    required this.parts,
    this.stops = const [],
    this.forward = false,
    this.condition,
    this.isDefault = false,
    this.labelJa,
    this.labelKo,
    this.labelEn,
  });

  /// 판 안의 번호(`path`).
  final int index;
  final List<NetServicePart> parts;

  /// 정차역. 앞에서 뒤로 가는 차례다. 비면 모른다.
  final List<NetTrainStop> stops;

  /// 참이면 [parts]의 차례로만 다닌다(되돌아오는 열차는 다른 경로다). 거짓이면 거꾸로도 다닌다.
  final bool forward;

  /// 운행일 조건의 원문(平日のみ運転 등). 없으면 null이다.
  final String? condition;
  final bool isDefault;
  final String? labelJa;
  final String? labelKo;
  final String? labelEn;
}

/// 애칭 열차의 정차역 하나. [use]는 [NetTrainPath.parts] 차례로 갈 때의 것이고 거꾸로 가면 타기 전용과 내리기 전용이 바뀐다.
final class NetTrainStop {
  const NetTrainStop({required this.part, required this.node, this.use = TrainStopUse.stop});

  /// 몇 번째 부분의 역인가.
  final int part;
  final String node;
  final TrainStopUse use;
}

/// 애칭 열차가 역에 서는 방식 (`named_train_stop.use`).
enum TrainStopUse {
  stop('stop'),

  /// 일부 열차만 선다. 타고 내릴 수 있다.
  partial('partial'),
  boardOnly('board_only'),
  alightOnly('alight_only');

  const TrainStopUse(this.wire);

  final String wire;

  /// 모르는 값은 보통 정차로 읽는다.
  static TrainStopUse parse(String wire) => values.firstWhere((use) => use.wire == wire, orElse: () => stop);

  bool get boards => this != alightOnly;
  bool get alights => this != boardOnly;

  /// 거꾸로 가는 열차의 것.
  TrainStopUse get reversed => switch (this) { boardOnly => alightOnly, alightOnly => boardOnly, _ => this };
}

/// 직통 띠 (`through_corridor`, DESIGN §2.13): 노선이 갈려도 갈아타지 않고 가는, 종일 다니는 직통 구간. 이름·색·차례에는 쓰지 않는다.
final class NetCorridor {
  const NetCorridor({required this.id, required this.tier, required this.period, required this.parts, this.stops, this.forward = false});

  final String id;

  /// `A`·`B`.
  final String tier;

  /// 직통이 시작된 날을 모르면 시작의 가장 늦은 날이 직통이 확인된 첫날이다. 그 앞의 날은 다녔는지 모른다([PeriodState.maybe]).
  final NetPeriod period;
  final List<NetServicePart> parts;

  /// 참이면 [parts]의 차례로만 넘어간다(名鉄 新鵜沼→河和).
  final bool forward;

  /// 직통 열차가 서는 역. 있으면 타고 내리는 역이 모두 여기 있을 때만 한 번에 탄 것이다(`stops_restricted`). null이면 가리지 않는다.
  final Set<String>? stops;
}

final class NetStop {
  const NetStop({
    required this.routeId,
    required this.seq,
    required this.node,
    required this.kmCum,
    required this.isStop,
    this.isEndPoint = false,
    required this.period,
    this.kmEstimated = false,
    this.gaps = const [],
    this.selectSpans = const [],
  });

  final String routeId;
  final int seq;
  final String node;
  final double? kmCum;
  final bool isStop;
  /// 승하차 불가 끝 노드 행: 승객 정차가 있는 계통의 끝인데 서지 않는 노드(분기점·신호장·정류장이 없어진 경계점)와,
  /// 그 노드를 지나는 다른 계통의 같은 노드. 노선 일람에 가운데가 회색인 노드로 보이고 고를 수 있다 (5번 결정 junction-nodes-rule, 2026-11-19)
  final bool isEndPoint;
  final NetPeriod period;

  /// 정차 기간 사이 서지 않은 때 (印場 1944~1995). from이 서지 않기 시작한 날, to가 다시 선 날이다.
  final List<NetPeriod> gaps;

  /// 営業キロ를 몰라 선 위 위치로 추정한 km다. 화면은 `54.1? km` (DESIGN §4.5).
  final bool kmEstimated;

  /// 끝 노드로 고를 수 있는데 이 계통이 서지 않는 기간과 그날 노드의 정체 (route_stop_select, 5번 결정 2026-11-21).
  /// 정차·연도는 [period]·[gaps]가 정하고, 노드 모양만 이것이 정한다.
  final List<NetSelectSpan> selectSpans;
}

/// 고를 수 있는 서지 않는 기간 하나. style: signal·junction(가운데 회색) / nostop(역은 있으나 이 계통이 서지 않음) / none(아직 없던 경계점, 숨김)
final class NetSelectSpan {
  const NetSelectSpan({required this.period, required this.style});

  final NetPeriod period;
  final String style;
}

final class NetAttr {
  const NetAttr({
    required this.edgeId,
    required this.lineId,
    required this.operatorId,
    required this.lineageId,
    required this.carryoverGroup,
    required this.period,
  });

  final String edgeId;
  final String lineId;
  final String operatorId;
  final String lineageId;
  final String carryoverGroup;
  final NetPeriod period;
}

final class NetLife {
  const NetLife({required this.edgeId, required this.suspended, required this.period});

  final String edgeId;
  final bool suspended;
  final NetPeriod period;
}

/// 한 방향으로만 지나는 칸. 그 계통에서 [from]에서 [to]로만 간다 (DESIGN §8 한 방향 운행).
final class NetOneWay {
  const NetOneWay({required this.routeId, required this.edgeId, required this.from, required this.to, required this.period});

  final String routeId;
  final String edgeId;
  final String from;
  final String to;
  final NetPeriod period;
}

/// 한 방향 열차만 서는 역. [direction]은 계통 순서 기준이고 [label]은 상·하행 이름(`down`·`up`)이다 (DESIGN §8 한 방향 정차).
final class NetStopDirection {
  const NetStopDirection({
    required this.routeId,
    required this.node,
    required this.direction,
    required this.period,
    this.label,
    this.use,
  });

  final String routeId;
  final String node;
  final String direction;
  final String? label;

  /// `alight`면 내리기만(출발역으로 못 고름), `board`면 타기만이다. 없으면 둘 다다 (仮降車場, DESIGN §8 한 방향 정차).
  final String? use;
  final NetPeriod period;

  /// [direction] 열차에 이 역에서 타거나([departing]) 내릴 수 없는가. 내리기만 하는 역(仮降車場)은 출발역이 될 수 없다
  bool refuses(String direction, {required bool departing}) =>
      direction != this.direction || use == (departing ? 'alight' : 'board');
}

/// 완주율의 단위 하나 (DESIGN §3.1).
final class NetUnit {
  const NetUnit({
    required this.n,
    required this.key,
    required this.carryover,
    required this.edgeId,
    required this.meters,
    required this.normal,
    required this.period,
  });

  final int n;
  final String key;
  final bool carryover;
  final String edgeId;
  final int meters;

  /// 분모에 드는 단위인가.
  final bool normal;

  /// 개업부터 폐지까지. 날짜가 범위면 특정 연도에 확실히 영업했는지를 상한·하한으로 가린다 (DESIGN §5.4).
  final NetPeriod period;
}

/// 구간이 도도부현마다 지나는 길이. 현 경계를 넘는 구간은 행이 여럿이다.
final class NetEdgePref {
  const NetEdgePref({required this.edgeId, required this.pref, required this.meters});

  final String edgeId;

  /// JIS 코드.
  final int pref;
  final int meters;
}

/// 사업자. 목록은 팩에 든 순서대로 보여 준다.
final class NetOperator {
  const NetOperator({required this.id, required this.category});

  final String id;
  final String category;
}

final class NetworkData {
  const NetworkData({
    required this.routes,
    required this.edges,
    required this.routeEdges,
    required this.stops,
    required this.attrs,
    required this.lives,
    required this.units,
    required this.publicNodes,
    required this.nodeGroups,
    this.groupNumbers = const {},
    this.nodeSites = const {},
    this.services = const [],
    this.trains = const [],
    this.corridors = const [],
    this.operators = const [],
    this.lineOrder = const [],
    this.shinkansenLines = const {},
    this.lineTypes = const {},
    this.edgeTypes = const {},
    this.edgePrefs = const [],
    this.eraMeters = const {},
    this.oneWays = const [],
    this.stopDirections = const [],
    this.members = const [],
    this.lineDups = const [],
    this.seasonOff = const [],
    this.seasonRules = const [],
    this.kmPeriods = const [],
    this.carryoverStops = const {},
    this.redirects = const [],
    this.walks = const [],
    this.changes = const [],
    this.trackLinks = const [],
    this.lineLinks = const [],
    this.hubs = const {},
    this.stationNumbers = const [],
    this.nodeMoves = const [],
    this.nodeAliases = const [],
    this.floorDate = defaultFloorDate,
    this.asOf,
  });

  /// 기준일(팩의 `pack_meta.floor_date`). 이보다 이른 탑승일은 날짜 모름이다 (DESIGN §4.6).
  final String floorDate;

  /// 팩을 만든 기준 시점(`pack_meta.as_of`). 비시즌 행은 이 해의 다음 해 말까지만 만들어져 있다. 손으로 만든 선로망은 없다.
  final String? asOf;

  final List<NetRoute> routes;
  final List<NetEdge> edges;

  /// 계통, 순번 순서.
  final List<NetRouteEdge> routeEdges;

  /// 계통, 순번 순서.
  final List<NetStop> stops;
  final List<NetAttr> attrs;
  final List<NetLife> lives;
  final List<NetUnit> units;
  final Set<String> publicNodes;
  final List<NetService> services;

  /// 애칭 열차와 직통 띠 (DESIGN §2.13). 팩의 차례다.
  final List<NetNamedTrain> trains;
  final List<NetCorridor> corridors;
  final Map<String, String> nodeGroups;

  /// 역 묶음의 정수 키. 그 묶음의 점이 지도 타일에서 쓰는 `g`다.
  final Map<String, int> groupNumbers;

  /// 노드 → 제 지도 자리 번호(`node.site`). 역 묶음의 점에서 떨어진 자리에 제 점이 있는 폐역(東名（旧）)만 있다. [groupNumbers]와 겹치지 않는다.
  /// 자리는 지도 표시만 가른다: 길찾기·열차 정차·방문 역 수·기록 묶기는 [nodeGroups]를 본다. 읽을 때는 [Network.siteOf]를 쓴다.
  final Map<String, int> nodeSites;
  final List<NetOperator> operators;

  /// 팩에 든 노선 순서. 시드의 순서라 한 회사의 간선이 먼저 온다.
  final List<String> lineOrder;

  /// 신칸센 노선 ID 집합 (`master.line.rule_class = 'shinkansen'`). 단독 보기 저배율 주요역 가중치(신칸센 3점·일반 1점)에 쓴다.
  final Set<String> shinkansenLines;

  /// 노선 종별(`master.line.type`: rail·subway·tram 등). 1번을 고르는 일반화 시간 G가 쓴다(DESIGN §6.1).
  /// 손으로 만든 선로망은 비어 있고 그때는 재래선으로 본다.
  final Map<String, String> lineTypes;

  /// 노선 종별과 다른 종별로 달리는 칸(`master.edge_type`, 福武線의 鉄道 구간). G의 속도만 읽는다.
  final Map<String, String> edgeTypes;
  final List<NetEdgePref> edgePrefs;

  /// 3섹 전환 때 営業キロ를 다시 정한 구간의 국철·JR 시대 길이. 키는 `노선\u0000edge` (DESIGN §2.8 E)
  final Map<String, int> eraMeters;
  final List<NetOneWay> oneWays;
  final List<NetStopDirection> stopDirections;

  /// 한때 다른 노선에 속했던 구간 (`line_period` kind=member, 例 柳ヶ瀬線 = 北陸本線 1909-10-12~1957-10-01, DESIGN §8.3).
  /// [NetMember.fromNode]·[NetMember.toNode]가 없으면 노선 전체다
  final List<NetMember> members;

  /// 면허가 한 회사뿐이던 때 같은 선로를 다른 노선으로도 둔 역 (`line_dup`, 神戸高速線 1968~88).
  /// 그때 그 역의 환승·분기에는 분모에 드는 노선만 적는다
  final List<NetLineDup> lineDups;

  /// 계통 운행(해마다 정한 기간에만 다님)의 비시즌. 그 칸은 그날 탈 수 없다 (`season_off`, 사용자 결정 2026-11-24)
  final List<NetSeasonOff> seasonOff;

  /// 계절 운행 노선의 보통 운행 달(안내용).
  final List<NetSeasonRule> seasonRules;

  /// 営業キロ가 바뀐 구간의 기간 km (`edge_km_period`, DESIGN §2.8 C). 바뀐 적 없는 구간은 없다.
  final List<NetKmPeriod> kmPeriods;

  /// 승계 켬일 때 계통에서 정차역으로 보이는 국철 시대 폐역 (`route_stop_carryover`, DESIGN §2.9 E). 계통 → 순번 → 정차 기간.
  /// 기록 화면(SessionScreenBuilder)과 노선 상세(lineDiagram)가 이 행을 함께 쓴다 (10-2회차 D4)
  final Map<String, Map<int, NetPeriod>> carryoverStops;

  /// 동결 뒤 은퇴한 공개·기록 ID의 redirect (`id_redirect`, DESIGN §2.10). 기록을 해석할 때만 적용하고 저장된 원본은 고치지 않는다.
  final List<NetRedirect> redirects;

  /// 역 묶음이 다른 두 역을 걸어서 갈아타는 쌍(`route_link` transfer의 상대 역, 三ノ宮–三宮)과, 같은 쌍의 선로가 이어진 기간. 한 쌍이
  /// 여러 행일 수 있다.
  final List<NetWalk> walks;

  /// 노드가 둘 이상인 역 묶음에서 그 역이 다른 노선과 이어진 기간(`route_link` 전부). 한 묶음인데 갈아타는 역이 아닌 쌍([Network.changesInside])을 가린다.
  final List<NetChange> changes;

  /// 두 노선의 선로가 한 역에서 이어지는 기간(`route_link` continue·branch, `route_link_reverse`). 新幹線의 직통([shinkansenJoinsOn])과, 서지 않고
  /// 지나는 자리에서 다른 노선으로 넘어갈 선로가 있는지([runsAcross]) 본다.
  final List<NetTrackLink> trackLinks;

  /// 같은 노선의 두 계통이 한 역에서 이어지는 기간과 쪽(`route_link` branch·continue, `route_link_reverse`). 계통이 바뀌는 자리에서 방향을
  /// 바꾸는지([turnsOnLine]) 본다.
  final List<NetLineLink> lineLinks;

  /// 노드 → 지도에서 그 노드를 작은 노드로 두는 환승역(`station_platform`). 배치가 없는 노드는 없다.
  final Map<String, String> hubs;

  /// 역 번호 (`station_number`, DESIGN §2.7 「역 번호」). 팩의 차례 그대로다.
  final List<StationNumber> stationNumbers;

  /// 역의 이설 (`node_move`): 옛 자리 노드가 새 자리 노드로 이어진 날. 역 상세의 연혁이 쓴다.
  final List<NetNodeMove> nodeMoves;

  /// 나뉜 역의 계통별 대응 (`route_node_alias`). 앞 판에 저장된 기록을 읽을 때만 쓴다([RouteResolver.record]의 `stored`).
  final List<NetNodeAlias> nodeAliases;
}

/// 한 노드이던 두 시설을 나눈 뒤 한 계통에서 옛 노드가 가리키는 지금 노드. 그 기간의 기록만이다.
final class NetNodeAlias {
  const NetNodeAlias({required this.routeId, required this.oldNode, required this.newNode, required this.period});

  final String routeId;
  final String oldNode;
  final String newNode;
  final NetPeriod period;
}

/// 이설 하나. 옮긴 날은 범위일 수 있다([lo]부터 [hi]까지).
final class NetNodeMove {
  const NetNodeMove({required this.oldNode, required this.newNode, required this.lo, required this.hi});

  final String oldNode;
  final String newNode;
  final String lo;
  final String hi;
}

/// 두 노선의 선로 연결 한 행: [node]에서 [line]의 선로가 [otherLine]의 선로로 이어진다.
final class NetTrackLink {
  const NetTrackLink({
    required this.line,
    this.route,
    required this.node,
    required this.otherLine,
    this.side,
    this.nextStop,
    this.fork = false,
    this.reverse = false,
    required this.period,
  });

  final String line;

  /// 이 행이 적힌 계통. 모르면 null이고, 그때는 쪽을 말하지 않는다.
  final String? route;
  final String node;
  final String otherLine;

  /// [route]에서 분기가 놓인 쪽(`up`·`down`, 순번이 커지는 쪽이 `down`). 계통의 끝에서 이어지면 null이다.
  final String? side;

  /// 상대 노선으로 들어가 처음 서는 역.
  final String? nextStop;

  /// [line]은 지나가고 [otherLine]이 갈라지는 연결이다(`route_link` branch).
  final bool fork;

  /// 이어지지만 그 역에서 진행 방향을 바꾼다(`route_link_reverse`). 같은 연결의 continue 행에 덧붙는 행이다.
  final bool reverse;
  final NetPeriod period;
}

/// 같은 노선의 다른 계통으로 이어 달리는지 보는 선로 연결 한 행: [routeId]의 [node]에서 같은 노선의 다른 계통으로 이어지거나([sameLine]), 계통이 거기서
/// 끝나고 다른 노선으로 이어진다.
final class NetLineLink {
  const NetLineLink({required this.routeId, required this.node, this.side, this.nextStop, this.reverse = false, this.sameLine = true, required this.period});

  final String routeId;
  final String node;

  /// 그 계통에서 분기가 놓인 쪽(`up`·`down`, 순번이 커지는 쪽이 `down`). 계통의 끝에서 이어지면 null이다.
  final String? side;

  /// 상대 계통으로 들어가 처음 서는 역.
  final String? nextStop;

  /// 이어지지만 그 역에서 진행 방향을 바꾼다(`route_link_reverse`). 같은 연결의 행에 덧붙는 행이다.
  final bool reverse;

  /// 상대가 같은 노선의 계통이다.
  final bool sameLine;
  final NetPeriod period;
}

/// 환승의 세 갈래. 정의는 DESIGN §6.1 「환승의 세 갈래」이고 정하는 곳은 [Network.transferKind] 하나다.
enum TransferKind {
  /// 환승: 같은 역에서 갈아탄다(다른 회사·다른 노선이어도).
  direct,

  /// 간접환승: 다른 역까지 걷고, 운임이 이어지거나 회사가 환승으로 안내한다. 지도에 잇는다.
  indirect,

  /// 도보환승: 다른 역까지 걷고, 정기권이나 특별한 표만 인정한다. 한 번에 기록에만 쓴다.
  walk;

  /// 팩에 적힌 값. 모르는 값은 오류다.
  static TransferKind parse(String wire) =>
      values.firstWhere((kind) => kind.name == wire, orElse: () => throw FormatException('transfer kind: $wire'));
}

/// [node]에서 [line]으로 갈아타거나 이어지는 기간 한 행.
final class NetChange {
  const NetChange({required this.node, required this.line, required this.period});

  final String node;
  final String line;
  final NetPeriod period;
}

/// 이름이 다른 두 역의 연결 한 행과 그 기간. 어느 쪽 노선에 적혔든 한 쌍이고, 두 방향 모두 읽는다([Network.walkable]).
final class NetWalk {
  const NetWalk({required this.from, required this.to, required this.period, this.meters, this.minutes, this.track = false, this.kind = TransferKind.indirect});

  final String from;
  final String to;
  final NetPeriod period;

  /// 두 역 좌표의 직선거리(m). 좌표가 없는 역이 끼면 null이다. 쌍은 회사 안내로 정하므로 거리를 몰라도 걷는다.
  final int? meters;

  /// 자료에 적힌 걷는 시간(분). 도보환승(`walk_pair`)만 가지고, 있으면 [meters]로 어림하지 않는다([Network.walkMinutes]).
  final int? minutes;

  /// 걷는 환승이 아니라 선로가 이어진 기간이다(`route_link` continue·branch, 1990년 鵜沼–新鵜沼). 그동안은 걷지 않고 그 선로를 탄다.
  final bool track;

  /// 이 기간의 갈래. [TransferKind.direct]는 자료에 적지 않는다(같은 역은 쌍이 아니다).
  final TransferKind kind;
}

/// redirect 종류 (DESIGN §2.10 「redirect 규칙」).
enum RedirectMode {
  /// 1:1 정정. 새 ID로 옮겨 읽는다.
  redirect('redirect'),

  /// 1:N 분리. 어느 쪽인지 기록만으로 풀 수 없어 사용자의 답을 기다린다(`needs_input`).
  split('split'),

  /// 대상 없는 삭제(잘못 만든 역 등). 기록은 `invalid`다.
  tombstone('tombstone');

  const RedirectMode(this.wire);

  /// `id_redirect.mode`의 값.
  final String wire;

  static RedirectMode parse(String wire) =>
      values.firstWhere((mode) => mode.wire == wire, orElse: () => throw FormatException('id_redirect mode: $wire'));
}

/// `id_redirect` 한 행. split은 옛 ID마다 대상 행이 여럿이고, tombstone은 대상이 없다.
final class NetRedirect {
  const NetRedirect({required this.oldId, required this.kind, required this.mode, this.newId});

  final String oldId;

  /// node·line·route·service·operator·archive.
  final String kind;
  final RedirectMode mode;
  final String? newId;
}

/// ID 하나를 redirect 사슬 끝까지 따라간 결과.
enum IdFate {
  /// redirect가 없는 ID. 그대로 읽는다.
  same,

  /// 1:1 redirect(여러 단계 사슬 포함)로 옮겨 읽는다.
  moved,

  /// 1:N으로 나뉘었다. [IdResolution.candidates] 가운데 사용자가 고른다.
  split,

  /// 묘비. 가리킬 대상이 없다.
  tombstone,

  /// 사슬이 돌아 끝나지 않는다. 빌드가 막지만 팩이 깨졌을 때 앱이 멈추지 않게 invalid로 다룬다.
  cycle,
}

final class IdResolution {
  const IdResolution(this.fate, this.id, {this.candidates = const []});

  final IdFate fate;

  /// 읽을 ID. [IdFate.same]·[IdFate.moved]일 때만 뜻이 있고 그 밖에는 원래 ID다.
  final String id;

  /// split 대상(팩의 차례).
  final List<String> candidates;

  /// 그 ID로 해석을 이어갈 수 있는가.
  bool get usable => fate == IdFate.same || fate == IdFate.moved;
}

/// 구간의 기간 km 하나. [lineId]가 있으면 그 노선의 것이다.
final class NetKmPeriod {
  const NetKmPeriod({required this.edgeId, required this.meters, required this.period, this.lineId});

  final String edgeId;
  final String? lineId;
  final NetPeriod period;
  final int meters;
}

/// 그 노선이 그 역에서 다른 노선과 같은 면허 구간뿐인 기간 하나.
final class NetLineDup {
  const NetLineDup({required this.lineId, required this.node, required this.period});

  final String lineId;
  final String node;
  final NetPeriod period;
}

/// 계절 운행 칸 하나의 비시즌 기간 하나.
final class NetSeasonOff {
  const NetSeasonOff({required this.lineId, required this.edge, required this.period, this.routeId});

  final String lineId;
  final String? routeId;
  final String edge;
  final NetPeriod period;
}

/// 계절 운행 노선(또는 계통)의 보통 운행 달. [fromMonth]가 [toMonth]보다 크면 해를 넘긴다(12월~5월).
final class NetSeasonRule {
  const NetSeasonRule({required this.lineId, required this.fromMonth, required this.toMonth, this.routeId});

  final String lineId;
  final String? routeId;
  final int fromMonth;
  final int toMonth;

  /// [month]월이 보통 운행하는 달인가.
  bool runsIn(int month) => fromMonth <= toMonth ? month >= fromMonth && month <= toMonth : month >= fromMonth || month <= toMonth;

  /// [lo]부터 [hi]까지(ISO 날짜)가 드는 달이 모두 운행 달 밖인가. 1년이 넘는 범위는 운행 달을 반드시 지나므로 아니다.
  bool offMonths(String lo, String hi) {
    var year = int.parse(lo.substring(0, 4)), month = int.parse(lo.substring(5, 7));
    final lastYear = int.parse(hi.substring(0, 4)), lastMonth = int.parse(hi.substring(5, 7));
    if ((lastYear - year) * 12 + lastMonth - month >= 12) return false;
    while (true) {
      if (runsIn(month)) return false;
      if (year == lastYear && month == lastMonth) return true;
      if (++month > 12) {
        month = 1;
        year++;
      }
    }
  }
}

final class NetMember {
  const NetMember({required this.lineId, required this.memberOf, required this.period, this.fromNode, this.toNode});

  final String lineId;
  final String memberOf;
  final String? fromNode;
  final String? toNode;
  final NetPeriod period;

  /// 그날 그 노선에 속했는가. 경계가 범위면 넓게 본다.
  bool on(String day) => stateOnDay(day, period).possible;

  /// 속한 것이 끝난 날. 끝나지 않았으면 없다.
  String? get until => period.ended ? period.toHi : null;
}
