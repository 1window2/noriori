import '../date/date_span.dart';
import '../date/period.dart';
import 'journey_finder.dart';
import 'named_trains.dart';
import 'network.dart';
import 'network_data.dart';
import 'route_resolver.dart';
import 'selector.dart';
import 'service_splitter.dart';

/// 한 번에 기록에서 두 구간이 맞닿는 경계의 판정 (DESIGN §6.1).
enum BoundaryKind {
  /// P: 같은 노드에서 내리거나 탈 수 없다(분기점·신호장·그날 안 섬·한 방향 정차, 고른 열차나 운행 계통이 서지 않음). 앉은 채 지났다.
  passed,

  /// S: 운행 계통 표가 그날 두 구간을 한 열차로 적는다. 그날 다녔는지 확실한 판만 본다(범위 날짜에 걸친 판은 [BoundaryCall.byService]).
  service,

  /// C: 그날 직통할 수 있는 선로 연결이 있다(route_link continue·branch, 방향이 맞음).
  through,

  /// R: 선로는 이어지나 방향을 바꿔야 한다(스위치백·반대쪽 분기).
  reversal,

  /// U: 판정할 근거가 없다.
  unknown,

  /// X: 연결이 환승(transfer)뿐이다. 궤간·분리 개업 등으로 직통할 수 없다.
  cut,

  /// W: 다른 노드로 걸어서 갈아탔다.
  walk,

  /// V: 경유역이 한 계통 구간 가운데라 같은 계통을 두 구간으로 쪼갰다. 스위치는 그 역을 내린 역으로 넣을지만 정한다(길은 그대로).
  /// 판정 차례는 P → S → V다 (DESIGN §6.1).
  via,
}

/// 운행 계통의 열차가 노드가 다른 두 역에 걸쳐 노선을 넘어가는 경계(伊予鉄道 6系統 西堀端–本町一丁目)의 정차. [haltsBefore]는 앞 노선이 끝나는 역,
/// [haltsAfter]는 뒤 노선이 시작하는 역에 그날 판의 열차가 서는가다. 갈아타거나 내린 자리는 서는 쪽뿐이다 (DESIGN §6.1).
typedef ServiceHop = ({bool haltsBefore, bool haltsAfter});

extension ServiceHopStation on ServiceHop {
  /// 경계를 한 역으로 부를 때 뒤 역인가. 서는 역이 하나면 그 역이고, 두 역이 같으면(모두 서거나 모두 서지 않음) 앞 역이다.
  bool get atAfter => haltsAfter && !haltsBefore;
}

/// 경계 하나의 판정. [toggle]이면 화면이 「내려서 환승」 스위치를 단다.
final class BoundaryCall {
  const BoundaryCall(this.kind, {this.seam, this.viaChange = false, this.namedTrain, this.trainChange = false, this.hop, this._service = Sure.no});

  final BoundaryKind kind;

  /// V 경계의 경유에서 「여기서 환승」을 켰다. V 스위치의 처음 값이다.
  final bool viaChange;

  /// 이관 이음매로 이어 달린 경계면 그 정보([Journey.seams]). 판정(`kind`)은 그대로 두고 기본값과 글만 바꾼다 (DESIGN §6.1).
  final SeamInfo? seam;

  /// 두 구간을 갈아타지 않고 잇는 것으로 사용자가 고른 애칭 열차 (DESIGN §2.13). 서는 역이면 직통(C)이고, 서지 않으면 통과(P)다. 처음 값이
  /// 꺼진다.
  final String? namedTrain;

  /// 앞뒤 구간에 고른 애칭 열차가 서로 다르다(한쪽만 고른 것도 다르다). 두 구간은 한 열차가 아니다.
  final bool trainChange;

  /// 운행 계통이 다른 두 역에 걸쳐 넘어가는 경계면 두 역의 정차다. 같은 역에서 맞닿는 경계면 null이다.
  final ServiceHop? hop;

  /// 열차를 바꿔 탄 자리로 적은 같은 판정.
  BoundaryCall changingTrain() => BoundaryCall(kind, seam: seam, viaChange: viaChange, trainChange: true, hop: hop, service: _service);

  final Sure _service;

  /// 운행 계통 표가 두 구간을 한 열차로 적는가. S면 확실이다. 그날일 수만 있는 판(범위 날짜)이면 아마이고 판정(`kind`)은 그 판이 없을 때와
  /// 같다. 정차하지 않는 분기점(P)에서도 적는다: 그 노드는 지나가기만 하지만 계통은 이어 달린다(富山地方鉄道 分岐点).
  Sure get byService => kind == BoundaryKind.service ? Sure.yes : _service;

  /// 한 계통으로 이어진 경계인가. 이름을 자동으로 정하는 묶음이 넘는다: 운행 계통 이음·경유 쪼갬·계통이 확실히 지나는 분기점.
  bool get joined => byService == Sure.yes || kind == BoundaryKind.via;

  /// 사용자가 고른 계통이 넘을 수 있는 경계인가. 그날일 수만 있는 판의 이음까지 넣되, 갈아탐이 확실한 경계(W·X)는 뺀다.
  bool get joinable => joined || (byService == Sure.maybe && kind != BoundaryKind.walk && kind != BoundaryKind.cut);

  /// 사용자가 고를 수 있는가. P·W·X는 물리적으로 확실해 고정이다.
  bool get toggle => switch (kind) {
        BoundaryKind.passed || BoundaryKind.walk || BoundaryKind.cut => false,
        _ => true,
      };

  /// 직통 근거가 있다(S·C·R). 화면이 스위치 옆에 「직통 가능」을 작게 적는다.
  bool get through => switch (kind) {
        BoundaryKind.service || BoundaryKind.through || BoundaryKind.reversal => true,
        _ => false,
      };

  /// 이 경계 하나만 보고 정한 처음 값. 자동 고정(P·W·X)이 먼저다: 통과 고정만 꺼짐이고 환승 고정은 켜짐이다.
  /// 스위치가 뜨는 경계는 이관 이음매면 꺼짐(이후 직통, 사용자 결정 2026-12-21), V면 그 경유의 「여기서 환승」(처음 꺼짐,
  /// 사용자 결정 2026-12-21), 그 밖은 켜짐이다 (DESIGN §6.1).
  ///
  /// 한 열차로 이어 달린 경계인지는 앞뒤 구간까지 보아야 안다. 화면과 요약의 처음 값은 경로 전체를 보는 [defaultAlightedFlags]다.
  bool get defaultAlighted {
    if (!toggle) return kind != BoundaryKind.passed;
    if (namedTrain != null) return false;
    if (trainChange) return true;
    if (seam != null) return false;
    if (kind == BoundaryKind.via) return viaChange;
    return true;
  }

  @override
  bool operator ==(Object other) =>
      other is BoundaryCall && other.kind == kind && other.seam == seam && other.viaChange == viaChange && other.namedTrain == namedTrain && other.trainChange == trainChange && other.hop == hop && other.byService == byService;

  @override
  int get hashCode => Object.hash(kind, seam, viaChange, namedTrain, trainChange, hop, byService);

  @override
  String toString() => 'BoundaryCall(${kind.name}${seam == null ? '' : ', seam ${seam!.raw}'}${viaChange ? ', viaChange' : ''}${namedTrain == null ? '' : ', train $namedTrain'}${trainChange ? ', trainChange' : ''}${hop == null ? '' : ', hop $hop'}'
      '${kind != BoundaryKind.service && byService.possible ? ', service ${byService.name}' : ''})';
}

/// 날짜 [day]에 기간 [period]가 걸칠 수 있는가. 날짜 모름이면 늘 참이다. 범위 날짜는 하나라도 겹치면 참이라
/// 고정(P·W·X)은 기간 전체에서 확실할 때만 일어난다.
bool _possible(DateSpan? day, NetPeriod period) => day == null || stateOfPeriod(day, period).possible;

/// 선로 연결 없이 정할 수 있는 판정(역 묶음이 다른 W·P·S, [train]이 잇는 C). 없으면 null이다. 화면은 연결을 읽는 동안 이것만으로 경계를 보인다.
///
/// [dated]가 거짓이면(날짜 모름, [Journey.dated]) [day]는 길을 찾은 망의 날일 뿐이다. 통과 고정의 정차는 날짜 없이
/// 구조로 본다. 오늘의 정차 공백으로 통과를 잠그지 않는다 (DESIGN §6.1).
///
/// [seam]은 이 경계의 이음매([Journey.seamAt])다. 판정 결과에 그대로 붙는다.
///
/// [via]는 이 경계가 경유 쪼갬([Journey.viaAt])이면 그것이다. P·S가 아니면 V를 돌려준다(DESIGN §6.1).
///
/// [train]과 [service]는 두 구간을 함께 탄 것으로 사용자가 고른 애칭 열차와 운행 계통이다. 고른 탈것이 경계에 서지 않으면([rideSeam]) 통과(P)다: 서지
/// 않는 역에서는 내려서 환승할 수 없다. 열차가 서는 경계면 직통이다: 다른 근거로 정해진 통과와 계통은 판정을 지키고, 나머지는 C다(특급은 계통 표가
/// 말하지 않는 노선 사이도 이어 달린다). 덮지 않으면 고르지 않은 것과 같다.
BoundaryCall? judgeBoundaryEarly(Network net, JourneyLeg a, JourneyLeg b,
    {required DateSpan? day, bool dated = true, SeamInfo? seam, ViaSplit? via, String? train, String? service}) {
  final found = _judgeEarly(net, a, b, day: day, dated: dated, seam: seam, via: via);
  if (train == null && service == null || found?.kind == BoundaryKind.walk) return found;
  final joint = found == null ? _inService(net, a, b, day) : (sure: found.byService, hop: found.hop);
  final seat = rideSeam(net, a, b, dated ? day : null, train: train, service: service);
  if (seat == TrainSeam.passes) {
    return BoundaryCall(BoundaryKind.passed, seam: seam, namedTrain: train, hop: joint.hop, service: joint.sure);
  }
  if (train == null || found?.kind == BoundaryKind.via || seat == TrainSeam.apart) return found;
  return switch (found?.kind) {
    BoundaryKind.passed || BoundaryKind.service => BoundaryCall(found!.kind, seam: seam, namedTrain: train, hop: joint.hop, service: joint.sure),
    _ => BoundaryCall(BoundaryKind.through, seam: seam, namedTrain: train, hop: joint.hop, service: joint.sure),
  };
}

/// 두 구간을 이어 탄 탈것이 그 경계에서 하는 일. [train]을 골랐으면 그 열차([NamedTrains.seamOf]), 아니면 [service]의 그날일 수 있는 판이다. 판 가운데
/// 하나라도 그 역에 서거나 정차역 목록이 없으면 서는 것으로 본다. 경계의 스위치를 막는 근거는 이 하나다.
TrainSeam rideSeam(Network net, JourneyLeg a, JourneyLeg b, DateSpan? day, {String? train, String? service}) {
  if (train != null) return NamedTrains.of(net).seamOf(train, a, b, day);
  final found = service == null ? null : net.data.services.where((s) => s.id == service).firstOrNull;
  if (found == null) return TrainSeam.apart;
  final editions = ServiceSplitter(net).possible(found, day);
  if (editions.isEmpty) return TrainSeam.apart;
  final here = {...net.stationNodes(a.to), ...net.stationNodes(b.from)};
  return editions.any((edition) => edition.stops == null || here.any(edition.halts)) ? TrainSeam.calls : TrainSeam.passes;
}

BoundaryCall? _judgeEarly(Network net, JourneyLeg a, JourneyLeg b,
    {required DateSpan? day, required bool dated, required SeamInfo? seam, required ViaSplit? via}) {
  final x = a.to;
  final y = b.from;
  final stopDay = dated ? day : null;
  final (sure: service, :hop) = _inService(net, a, b, day);
  // 다른 역까지 걸어서 환승(三ノ宮→三宮). 두 역 사이는 타지 않았으므로 그날 직통 선로가 있었어도 환승이다(그 열차는 연락선 구간으로 탄다).
  // 운행 계통 표가 두 역을 한 열차로 적으면(伊予鉄道 6系統 西堀端→本町一丁目) 걷지 않았다
  if (!service.possible && !net.sameStation(x, y)) return const BoundaryCall(BoundaryKind.walk);
  // 두 역에 걸쳐 넘어가는 열차가 어느 쪽에도 서지 않으면 그 사이에서 내릴 수 없다
  if (hop case (haltsBefore: false, haltsAfter: false)) return BoundaryCall(BoundaryKind.passed, seam: seam, hop: hop, service: service);
  if (x == y) {
    final (:arrive, :depart) = _stopWays(net, a, b, day);
    if (!net.stopsOn(a.routeId, x, stopDay, departing: false, direction: arrive) ||
        !net.stopsOn(b.routeId, y, stopDay, departing: true, direction: depart)) {
      return BoundaryCall(BoundaryKind.passed, seam: seam, service: service);
    }
  }
  if (service == Sure.yes) return BoundaryCall(BoundaryKind.service, seam: seam, hop: hop);
  if (via != null) return BoundaryCall(BoundaryKind.via, seam: seam, viaChange: via.change, hop: hop, service: service);
  return null;
}

/// 경계 판정 (DESIGN §6.1). [linksA]·[linksB]는 두 계통의 선로 연결(`PackReader.routeLinks`)이다.
/// 날짜 모름(null)이면 승계 표 연결까지 넣어 읽는다(구멍 6). [dated]와 [train]·[service]는 [judgeBoundaryEarly]와 같다.
BoundaryCall judgeBoundary(
  Network net,
  JourneyLeg a,
  JourneyLeg b, {
  required List<SelectorLink> linksA,
  required List<SelectorLink> linksB,
  required DateSpan? day,
  bool dated = true,
  SeamInfo? seam,
  ViaSplit? via,
  String? train,
  String? service,
}) {
  final early = judgeBoundaryEarly(net, a, b, day: day, dated: dated, seam: seam, via: via, train: train, service: service);
  if (early != null) return early;
  final (:sure, :hop) = _inService(net, a, b, day);
  final track = judgeTrack(net, a, b, linksA: linksA, linksB: linksB, day: day);
  // 그날일 수도 있는 계통이 두 역을 넘어가면 걸었는지 타고 갔는지 모른다. 걸은 것으로 잠그지 않는다
  return BoundaryCall(track == BoundaryKind.walk && hop != null ? BoundaryKind.unknown : track, seam: seam, hop: hop, service: sure);
}

/// 선로 연결만 보고 정하는 판정(C·R·W·X·U). 운행 계통 표·정차·경유는 보지 않는다. [judgeBoundary]의 뒤 절반이고, 자료 시험이 운행 계통의
/// 이음마다 선로 근거가 따로 있는지 볼 때 쓴다.
BoundaryKind judgeTrack(
  Network net,
  JourneyLeg a,
  JourneyLeg b, {
  required List<SelectorLink> linksA,
  required List<SelectorLink> linksB,
  required DateSpan? day,
}) {
  final x = a.to;
  final y = b.from;
  // 구간의 노선은 그날 소속이다(길찾기가 그날 주인 노선으로 만듦). 계통의 정적 노선을 보면 이관 뒤 경계가 근거 없음으로 떨어진다
  final lineA = a.lineId;
  final lineB = b.lineId;
  final pathA = _path(net, a, day);
  final pathB = _path(net, b, day);
  final (:sideA, :sideB) = _sides(net, a, b, day, pathA, pathB);

  // 신호장·분기점이 되어 정차 행이 끝난 자리(三岐朝明信号場, 1989)도 열차는 지난다. 그날 정차 행이 없으면 그 자리의 순번을 모두 본다.
  // 연결 행은 제 기간으로 따로 거른다
  Set<int> seqsAt(String route, String node) {
    final rows = [for (final stop in net.stops(route)) if (stop.node == node) stop];
    final open = {for (final stop in rows) if (_possible(day, stop.period)) stop.seq};
    return open.isEmpty ? {for (final stop in rows) stop.seq} : open;
  }

  final seqsA = seqsAt(a.routeId, x);
  final seqsB = seqsAt(b.routeId, y);
  // 방향을 모르면(그날 순번 없음) 분기 자리는 보지 않고 다음 정차역만 본다
  bool okA(SelectorLink r) => (r.side == null || sideA == null || r.side == sideA) && (r.nextStop == null || pathB.contains(r.nextStop));
  bool okB(SelectorLink r) =>
      (r.side == null || sideB == null || r.side == _flip(sideB)) && (r.nextStop == null || pathA.contains(r.nextStop));
  // 상대 노드가 적혀 있으면 그 노드가 건너편이어야 한다. 비면 같은 역 안의 연결이라 같은 노드여야 한다. 같은 역 묶음의 다른 노드(名取, 田原町)면
  // 어느 승강장의 연결인지 행에 없으므로 다음 정차역과 방향까지 맞을 때만 받는다. 新宿은 都営新宿線이 新線新宿에서 京王線으로 이어지지만
  // 京王線 新宿 승강장으로는 걸어서 갈아탄다
  bool nodeOk(SelectorLink r, String mine, String theirs, bool Function(SelectorLink r) ok) => r.otherNode != null
      ? r.otherNode == theirs
      : mine == theirs || (net.sameStation(mine, theirs) && r.nextStop != null && ok(r));
  // 상대 계통(other_route_id)은 보지 않는다. 같은 노선의 어느 계통으로든 이어지면 된다
  final rowsA = [
    for (final r in linksA)
      if (seqsA.contains(r.seq) && r.otherLineId == lineB && !r.midway && _possible(day, r.period) && nodeOk(r, x, y, okA)) r,
  ];
  final rowsB = [
    for (final r in linksB)
      if (seqsB.contains(r.seq) && r.otherLineId == lineA && !r.midway && _possible(day, r.period) && nodeOk(r, y, x, okB)) r,
  ];
  bool joins(SelectorLink r) => r.kind == 'continue' || r.kind == 'branch';
  final joinA = rowsA.where(joins).toList();
  final joinB = rowsB.where(joins).toList();
  final reversal = [...rowsA, ...rowsB].any((r) => r.reverseSpans.any((span) => _possible(day, span.period)));

  if (reversal || joinA.any(okA) || joinB.any(okB)) return BoundaryKind.through;
  if (joinA.isNotEmpty || joinB.isNotEmpty) return BoundaryKind.reversal;
  if (x != y) return BoundaryKind.walk;
  if ([...rowsA, ...rowsB].any((r) => r.kind == 'transfer')) return BoundaryKind.cut;
  return BoundaryKind.unknown;
}

/// 같은 노선의 계통 [a]를 [before]에서 와서 [node]에서 계통 [b]로 바꿔 [after] 쪽으로 나갈 때, 이어 달리지 못하고 방향을 바꾸거나 이어지지 않는 갈래로
/// 옮겨 타야 하는가. 노선 이름이 같다고 한 열차가 다니는 것은 아니다: 大崎支線으로 西大井에 온 열차는 武蔵小杉 쪽으로만 간다. 이 자리는 환승이다.
///
/// 근거는 두 계통의 연결 행([NetLineLink])이다. 행의 분기 자리와 다음 정차역이 지나는 쪽과 맞으면 이어 달리는 것이고, 맞는 행이 없거나 그 행이 진행 방향을
/// 바꾸는 것(`reverse`)이면 갈아타야 한다. 거기서 끝나는 계통이 다른 노선으로만 이어지면 상대 계통의 분기 행이 있어도 갈아타야 한다: 埼京線은 大宮에서 川越線으로
/// 이어지고, 東北本線의 분기 행은 선로가 갈라진다는 것만 말한다. 연결 행이 하나도 없으면 두 계통이 모두 그날 거기서 끝날 때만 이어 달린다: 선로를 옮긴 자리(中央本線 田立)는
/// 본선이 끊긴 곳에서 옛 선로가 이어받고, 어느 한쪽이 지나가면 갈래다(越後湯沢 ガーラ湯沢支線). 방향을 바꿔 이어 다니는 열차는 운행 계통 표가 따로 말한다
/// (부르는 쪽이 먼저 본다).
bool turnsOnLine(Network net, {required String a, required String before, required String node, required String b, required String after, required DateSpan? day}) {
  final (:up, :down) = _waysAt(net, a: a, before: before, x: node, b: b, y: node, after: after, day: day);
  final leaving = up == null ? null : (up ? 'down' : 'up');
  final entering = down == null ? null : (down ? 'up' : 'down');
  late final ahead = _beyond(net, b, node, after, day);
  late final behind = _beyond(net, a, node, before, day);
  late final passes = _passes(net, a, node, before, day);
  late final passesOn = _passes(net, b, node, after, day);
  var known = false;
  // 맞는 행과, 거기서 끝나는 계통이 다른 노선으로만 이어지는 행. 날짜 모름이면 여러 시기의 행이 섞이므로 같은 때의 것끼리만 견준다
  final joined = <NetPeriod>[];
  final elsewhere = <NetPeriod>[];
  for (final (route, side, reach, ends) in [(a, leaving, () => ahead, () => !passes), (b, entering, () => behind, () => !passesOn)]) {
    final links = [for (final link in net.lineLinksAt(route, node)) if (_possible(day, link.period)) link];
    final own = links.where((link) => link.sameLine);
    if (own.isEmpty && links.isNotEmpty && ends()) elsewhere.addAll([for (final link in links) link.period]);
    for (final link in own) {
      known = true;
      if (link.side != null && side != null && link.side != side) continue;
      if (link.nextStop != null && !reach().contains(link.nextStop)) continue;
      if (link.reverse) return true;
      joined.add(link.period);
    }
  }
  if (!known) return passes || passesOn;
  return !joined.any((period) => !elsewhere.any((other) => overlap(period, other).possible));
}

/// 노선이 다른 두 계통 [a]·[b]가 함께 지나고 적어도 하나는 서지 않는 [node]에서, 열차가 한 계통에서 다른 계통으로 넘어갈 선로가 있는가. 서지 않는 자리는 갈아탈 수
/// 없으므로, 넘어갈 선로가 없으면 그 자리에서 두 노선은 이어지지 않는다. 노드를 함께 쓴다는 것은 역이 같다는 말이지 선로가 이어졌다는 말이 아니다.
///
/// 두 노선의 선로 연결 행([NetTrackLink])이 그날 있으면 넘어간다. 행이 없을 때는 이렇게 본다.
/// - 한쪽만 서면 못 넘어간다. 그 역은 한쪽 노선의 역이고, 다른 노선은 역을 열기 전에 옆이나 위아래를 지날 뿐이다(1994~2008년 千川·要町의 有楽町線과 新線, 2003년 전
///   品川의 新幹線).
/// - 둘 다 서지 않으면 선로의 꼴로 본다. 한 계통이 거기서 끝나거나(분기점), 두 계통이 한쪽 이웃만 함께 쓰면(調布의 옛 자리) 선로가 갈라지는 자리다. 두 계통이 모두
///   양쪽으로 지나가면서 이웃을 하나도 함께 쓰지 않으면 엇갈려 지나고(역을 열기 전의 長者原), 둘 다 함께 쓰면 나란히 지난다.
///
/// [before]에서 와서 [after]로 나가는 쪽을 주면, 거기서 되돌아야 하는 길은 이어지지 않은 것으로 본다. 서지 않는 자리에서는 되돌 수도 갈아탈 수도 없다
/// (西調布→京王多摩川은 調布까지 가서 갈아탄다). 진행 방향을 바꾸는 직통(`reverse`)이 적힌 자리만 되돌아 나간다.
/// - 두 계통의 연결 행이 있으면 분기가 놓인 쪽(`side`)과 다음 정차역이 맞는 행이 있어야 한다([_joinsAhead]).
/// - 행이 없는 분기점은 두 계통이 함께 쓰는 이웃이 갈라지기 전의 선로다. 그 이웃에서 오거나 그리로 가야 곧장 이어진다.
///
/// [dated]의 뜻은 [judgeBoundaryEarly]와 같다.
bool runsAcross(
  Network net, {
  required String a,
  required String b,
  required String node,
  required DateSpan? day,
  bool dated = true,
  String? before,
  String? after,
}) {
  final lineA = net.routes[a]!.lineId;
  final lineB = net.routes[b]!.lineId;
  final links = [
    for (final link in net.trackLinksAt(node))
      if (((link.line == lineA && link.otherLine == lineB) || (link.line == lineB && link.otherLine == lineA)) && _possible(day, link.period)) link,
  ];
  final aimed = before != null && after != null;
  if (links.isNotEmpty) {
    if (!aimed || links.any((link) => link.reverse)) return true;
    return before != after && _joinsAhead(net, links, a: a, before: before, node: node, b: b, after: after, day: day);
  }
  final stopDay = dated ? day : null;
  if (net.stopsOn(a, node, stopDay) || net.stopsOn(b, node, stopDay)) return false;
  final besideA = _besides(net, a, node, day);
  final besideB = _besides(net, b, node, day);
  final shared = besideA.intersection(besideB);
  if (besideA.length >= 2 && besideB.length >= 2 && shared.length != 1) return false;
  if (!aimed) return true;
  if (before == after) return false;
  // 한 계통이 거기서 끝나고 함께 쓰는 이웃도 없으면 어느 쪽으로 이어지는지 말할 자료가 없다
  return shared.isEmpty || shared.contains(before) || shared.contains(after);
}

/// 계통 [a]로 [before]에서 [node]에 온 열차가, 선로 연결 [links] 가운데 하나를 따라 되돌지 않고 계통 [b]의 [after] 쪽으로 나가는가.
///
/// 두 계통 자신의 행만 쪽을 말한다. 같은 노선의 다른 계통에 적힌 행뿐이면 쪽을 알 수 없어 막지 않는다.
bool _joinsAhead(Network net, List<NetTrackLink> links,
    {required String a, required String before, required String node, required String b, required String after, required DateSpan? day}) {
  final (:up, :down) = _waysAt(net, a: a, before: before, x: node, b: b, y: node, after: after, day: day);
  final leaving = up == null ? null : (up ? 'down' : 'up');
  final entering = down == null ? null : (down ? 'up' : 'down');
  late final ahead = _beyond(net, b, node, after, day);
  late final behind = _beyond(net, a, node, before, day);
  var known = false;
  for (final (route, side, reach) in [(a, leaving, () => ahead), (b, entering, () => behind)]) {
    for (final link in links) {
      if (link.route != route) continue;
      known = true;
      if (link.side != null && side != null && link.side != side) continue;
      if (link.nextStop == null || reach().contains(link.nextStop)) return true;
    }
  }
  return !known;
}

/// 계통 [route]의 열차가 그날 [node]에서 갈 수 있는 이웃 노드.
Set<String> _besides(Network net, String route, String node, DateSpan? day) => {
      for (final hop in net.hops(route))
        if ((hop.a == node || hop.b == node) && net.edgeOwned(route, hop.edge, day, passSuspended: true).ridable) hop.a == node ? hop.b : hop.a,
    };

/// 계통 [route]가 그날 [node]에서 [neighbour] 말고 다른 쪽으로도 이어지는가.
bool _passes(Network net, String route, String node, String neighbour, DateSpan? day) => net.hops(route).any((hop) =>
    (hop.a == node || hop.b == node) &&
    hop.a != neighbour &&
    hop.b != neighbour &&
    net.edgeOwned(route, hop.edge, day, passSuspended: true).ridable);

/// 계통 [route]에서 [node]를 떠나 [next] 쪽으로 가면 닿는 노드. 기간은 보지 않는다. 돌아서 [node]의 반대쪽 이웃까지 오는 고리(ポートライナー)는 양쪽이 모두
/// 닿으므로, 그날 처음 서는 역까지만이다.
Set<String> _beyond(Network net, String route, String node, String next, DateSpan? day) {
  Set<String> reach({required bool toStop}) {
    final seen = {next};
    final queue = [next];
    for (var at = 0; at < queue.length; at++) {
      if (toStop && net.stopsOn(route, queue[at], day)) continue;
      for (final hop in net.hops(route)) {
        final other = hop.a == queue[at] ? hop.b : (hop.b == queue[at] ? hop.a : null);
        if (other != null && other != node && seen.add(other)) queue.add(other);
      }
    }
    return seen;
  }

  final all = reach(toStop: false);
  final loop = net.hops(route).any((hop) => (hop.a == node && hop.b != next && all.contains(hop.b)) || (hop.b == node && hop.a != next && all.contains(hop.a)));
  return loop ? reach(toStop: true) : all;
}

/// 경로 [journey]의 경계 [index]에서 같은 노선의 계통이 바뀌는데 이어 달리지 못하는가([turnsOnLine]). 운행 계통 표가 두 구간을 한 열차로 적으면 아니다.
bool journeyTurnsAt(Network net, Journey journey, int index) {
  final a = journey.legs[index];
  final b = journey.legs[index + 1];
  if (a.lineId != b.lineId || a.routeId == b.routeId || a.to != b.from) return false;
  if (journey.viaAt(index) != null || journey.seamAt(index) != null) return false;
  final before = _path(net, a, journey.day);
  final after = _path(net, b, journey.day);
  return turnsOnLine(net, a: a.routeId, before: before[before.length - 2], node: a.to, b: b.routeId, after: after[1], day: journey.day) &&
      _inService(net, a, b, journey.day).sure != Sure.yes;
}

/// 운행 계통 표가 두 구간을 이어 적는가. 어느 쪽 차례로 적었든 보되, 적힌 차례로만 다니는 판은 그 차례만 본다. 그날 다녔는지 확실한 계통이 있으면 확실, 범위 날짜에 걸친 판뿐이면 아마다.
/// 구간이 계통의 부분이 놓인 쪽([serviceSide])에서 들어오고 나가야 한다. 두 구간이 다른 역에서 맞닿으면 그 판들의 정차([ServiceHop])도 준다.
({Sure sure, ServiceHop? hop}) _inService(Network net, JourneyLeg a, JourneyLeg b, DateSpan? day) {
  var best = (sure: Sure.no, hop: null as ServiceHop?);
  final apart = !net.sameStation(a.to, b.from);
  late final beforeA = _path(net, a, day);
  late final afterB = _path(net, b, day);
  bool covers(NetServicePart part, List<String> path, String next) {
    // 그날 펼치지 못한 구간은 쪽을 말하지 못하므로 막지 않는다
    if (path.length <= 2 && !_adjacent(net, part.routeId, path, day)) return true;
    final side = serviceSide(net, part, day);
    // 옆 역으로 넘어가는 계통(伊予鉄 6号線)은 그 계통이 다니는 안에서만 탄 길이어야 한다: 道後温泉에서 온 열차는 西堀端에서 本町線으로 들어가지 않는다
    return side == null || (net.sameStation(a.to, b.from) ? side.contains(next) : side.containsAll(path));
  }

  for (final service in net.data.services) {
    final found = <NetPeriod>[];
    var before = false, after = false;
    for (final edition in service.editions) {
      if (!_possible(day, edition.period)) continue;
      for (final (p, q) in serviceJoints(service, edition)) {
        final (partA, partB) = p.routeId == a.routeId && p.to == a.to && q.routeId == b.routeId && q.from == b.from
            ? (p, q)
            : !edition.isForward && p.routeId == b.routeId && p.to == b.from && q.routeId == a.routeId && q.from == a.to
                ? (q, p)
                : (null, null);
        if (partA != null && covers(partA, beforeA, beforeA[beforeA.length - 2]) && covers(partB!, afterB, afterB[1])) {
          found.add(edition.period);
          before = before || apart && _haltsAt(net, edition, a.to);
          after = after || apart && _haltsAt(net, edition, b.from);
          break;
        }
      }
    }
    if (found.isEmpty) continue;
    final hop = apart ? (haltsBefore: before, haltsAfter: after) : null;
    if (surelyCovered(day, found)) return (sure: Sure.yes, hop: hop);
    best = (sure: Sure.maybe, hop: hop);
  }
  return best;
}

/// 판의 열차가 역 [node](같은 역 묶음의 노드 포함)에 서는가. 정차역 목록이 없는 판은 모든 역에 선다.
bool _haltsAt(Network net, NetServiceEdition edition, String node) => edition.halts(node) || net.stationNodes(node).any(edition.halts);

/// 경로 [journey]의 경계마다 [ServiceHop]. 모두 같은 역에서 맞닿으면 비어 있다. 기록으로 나눌 때(`journeyParts`)와 역을 셀 때 쓴다.
List<ServiceHop?> serviceHopsOf(Network net, Journey journey) {
  final legs = journey.legs;
  final hops = [for (var i = 0; i + 1 < legs.length; i++) serviceHopAt(net, legs[i], legs[i + 1], journey.day)];
  return hops.any((hop) => hop != null) ? hops : const [];
}

/// 이웃한 두 구간 사이의 [ServiceHop]. 같은 역에서 맞닿거나 그날 잇는 계통이 없으면 null이다.
ServiceHop? serviceHopAt(Network net, JourneyLeg a, JourneyLeg b, DateSpan? day) =>
    net.sameStation(a.to, b.from) || !hopsBetween(net, a.to, b.from) ? null : _inService(net, a, b, day).hop;

/// 두 역(이 판의 노드 ID)을 어느 때든 운행 계통이 [x]에서 [y]로 넘어 이어 달렸는가. 적힌 차례로만 다니는 판이 아니면 어느 쪽 차례로 물어도 같다.
/// 날짜는 보지 않는다.
bool hopsBetween(Network net, String x, String y) => _hopEditions(net).containsKey((x, y));

/// 구간 없이 두 역만 아는 자리(경로 그림)의 [ServiceHop]: [x]에서 [y]로 넘어간다. 그날 그 계통이 없거나 걸어서도 갈아타는 두 역이면 null이다.
ServiceHop? serviceHopBetween(Network net, String x, String y, DateSpan? day) {
  final editions = [
    for (final edition in _hopEditions(net)[(x, y)] ?? const <NetServiceEdition>[])
      if (_possible(day, edition.period)) edition,
  ];
  if (editions.isEmpty || net.transferKind(x, y, day) != null) return null;
  return (haltsBefore: editions.any((edition) => _haltsAt(net, edition, x)), haltsAfter: editions.any((edition) => _haltsAt(net, edition, y)));
}

Map<(String, String), List<NetServiceEdition>> _hopEditions(Network net) => _hops[net] ??= () {
      final out = <(String, String), List<NetServiceEdition>>{};
      for (final service in net.data.services) {
        for (final edition in service.editions) {
          for (final (p, q) in serviceJoints(service, edition)) {
            if (net.sameStation(p.to, q.from)) continue;
            (out[(p.to, q.from)] ??= []).add(edition);
            if (!edition.isForward) (out[(q.from, p.to)] ??= []).add(edition);
          }
        }
      }
      return out;
    }();

final _hops = Expando<Map<(String, String), List<NetServiceEdition>>>('service hops');

/// 판 [edition]에서 열차가 이어 달리는 이웃한 두 부분. 고리 계통은 마지막 부분도 첫 부분으로 이어진다(山手線의 品川, 大阪環状線의 天王寺, 名城線의 大曽根).
/// 고리가 되기 전의 판처럼 두 끝이 다른 역이면 잇지 않는다. 경계 판정과 길찾기의 그날 망이 모두 이것으로 이음을 센다.
Iterable<(NetServicePart, NetServicePart)> serviceJoints(NetService service, NetServiceEdition edition) sync* {
  final parts = edition.parts;
  for (var k = 0; k + 1 < parts.length; k++) {
    yield (parts[k], parts[k + 1]);
  }
  if (service.closed && parts.length > 1 && parts.last.to == parts.first.from) yield (parts.last, parts.first);
}

/// 운행 계통의 부분 [part]가 그날 지나는 노드. 그 계통의 열차는 부분의 끝에서 이 안의 이웃 노드 쪽으로만 다닌다: 横浜線 열차는 東神奈川에서
/// 横浜 쪽으로만 이어 다녀, 川崎에서 東神奈川로 온 사람은 갈아탄다. 고리 부분이거나 그날 펼치지 못하면 쪽을 말하지 못해 null이고, 어느 쪽도
/// 막지 않는다. 경계 판정과 길찾기의 그날 망이 모두 이것으로 쪽을 본다.
Set<String>? serviceSide(Network net, NetServicePart part, DateSpan? day) {
  if (part.from == part.to) return null;
  final kept = _partSides[part];
  if (kept != null && identical(kept.net, net) && kept.day == day) return kept.nodes;
  final nodes = RouteResolver(net).record(part.routeId, part.from, part.to, date: day).nodes;
  final side = nodes.length < 2 ? null : nodes.toSet();
  _partSides[part] = (net: net, day: day, nodes: side);
  return side;
}

/// 부분마다 마지막에 펼친 답([_paths]와 같은 까닭).
final _partSides = Expando<({Network net, DateSpan? day, Set<String>? nodes})>('service sides');

/// 두 끝뿐인 길이 정말 이웃한 두 역인가(펼치지 못해 두 끝만 남은 것과 가름).
bool _adjacent(Network net, String route, List<String> path, DateSpan? day) =>
    RouteResolver(net).record(route, path.first, path.last, date: day).nodes.length == 2;

/// 구간이 지나는 노드. 펼치지 못하면 두 끝만이다.
List<String> _path(Network net, JourneyLeg leg, DateSpan? day) {
  final kept = _paths[leg];
  if (kept != null && identical(kept.net, net) && kept.day == day) return kept.nodes;
  final nodes = RouteResolver(net).recordLeg(leg, date: day).nodes;
  final path = nodes.length >= 2 ? nodes : [leg.from, leg.to];
  _paths[leg] = (net: net, day: day, nodes: path);
  return path;
}

/// 구간마다 마지막에 펼친 답. 길 하나를 견주고 고르는 동안 같은 구간을 앞뒤 경계에서 여러 번 묻는다.
final _paths = Expando<({Network net, DateSpan? day, List<String> nodes})>('leg paths');

/// 경계 앞뒤 열차의 계통 순서 방향(`seq_up`·`seq_down`). 정차 판정(한 방향 정차)이 쓴다. 모르면 null이다.
({String? arrive, String? depart}) _stopWays(Network net, JourneyLeg a, JourneyLeg b, DateSpan? day) {
  final pathA = _path(net, a, day);
  final pathB = _path(net, b, day);
  final (:up, :down) = _ups(net, a, b, day, pathA, pathB);
  return (
    arrive: up == null ? null : (up ? seqUp : seqDown),
    depart: down == null ? null : (down ? seqUp : seqDown),
  );
}

/// 앞 구간이 경계로 들어올 때·뒤 구간이 경계를 떠날 때 순번이 커지는가. 그날 정차 행이 없는 이웃 노드(신호장이 된 美々, 아직 열지 않은 역)도 열차는
/// 지나므로 그때는 기간을 보지 않은 순번을 쓴다. 행이 아예 없으면 null이다.
///
/// 고리 계통(같은 노드가 두 번 나옴, 닫힌 고리의 이음매)에서는 경계 노드의 순번이 둘이다. 바로 앞·뒤 이웃 노드의
/// 순번에 가까운 쪽을 경계 순번으로 고른다. 첫 행만 읽으면 방향이 뒤집힌다.
({bool? up, bool? down}) _ups(Network net, JourneyLeg a, JourneyLeg b, DateSpan? day, List<String> pathA, List<String> pathB) =>
    _waysAt(net, a: a.routeId, before: pathA[pathA.length - 2], x: a.to, b: b.routeId, y: b.from, after: pathB[1], day: day);

/// [_ups]를 경계의 이웃 노드만으로 본 것: 계통 [a]가 [before]에서 [x]로 들어오고 계통 [b]가 [y]에서 [after]로 떠난다.
({bool? up, bool? down}) _waysAt(Network net,
    {required String a, required String before, required String x, required String b, required String y, required String after, required DateSpan? day}) {
  int? seq(String route, String node, int? near) => net.seqAt(route, node, day, near: near) ?? net.seqAt(route, node, null, near: near);
  final sx = seq(a, x, seq(a, before, null));
  final sy = seq(b, y, seq(b, after, null));
  final from = sx == null ? null : seq(a, before, sx);
  final to = sy == null ? null : seq(b, after, sy);
  return (
    up: sx == null || from == null ? null : from < sx,
    down: sy == null || to == null ? null : to > sy,
  );
}

/// 선로 연결의 분기 자리 이름(`up`·`down`). 순번이 커지는 쪽이 `down`이다 (DESIGN §6.1).
/// [sideA]는 앞 구간이 경계에서 나아갈 쪽, [sideB]는 뒤 구간이 경계에서 떠나는 쪽이다.
({String? sideA, String? sideB}) _sides(
    Network net, JourneyLeg a, JourneyLeg b, DateSpan? day, List<String> pathA, List<String> pathB) {
  final (:up, :down) = _ups(net, a, b, day, pathA, pathB);
  return (
    sideA: up == null ? null : (up ? 'down' : 'up'),
    sideB: down == null ? null : (down ? 'down' : 'up'),
  );
}

String _flip(String side) => side == 'up' ? 'down' : 'up';
