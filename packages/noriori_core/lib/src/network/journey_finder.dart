import 'dart:collection';
import '../date/date_rules.dart';
import '../date/date_span.dart';
import '../date/period.dart';
import '../records/derived.dart';
import '../records/record.dart';
import 'journey_boundary.dart';
import 'leg_line.dart';
import 'leg_marks.dart';
import 'named_trains.dart';
import 'network.dart';
import 'network_data.dart';
import 'route_resolver.dart';
import 'service_course.dart';
import 'shinkansen_joins.dart';

part 'journey_choices.dart';
part 'stored_journey.dart';

/// 경로의 한 구간. 한 계통 위를 달린다.
final class JourneyLeg {
  const JourneyLeg({
    required this.lineId,
    required this.routeId,
    required this.from,
    required this.to,
    required this.meters,
    this.direction,
    this.resolveAsOf,
    this.resolveUnknown = false,
  });

  /// 저장된 구간 [leg]. 거리는 재지 않는다. [answers]가 거짓이면 이설 선형의 답을 버린다(날짜를 고치면 옛 날짜의 답이다).
  factory JourneyLeg.of(RideLeg leg, {bool answers = true}) => JourneyLeg(
        lineId: leg.lineId.value,
        routeId: leg.routeId.value,
        from: leg.fromNode.value,
        to: leg.toNode.value,
        meters: 0,
        direction: leg.direction,
        resolveAsOf: answers ? leg.resolveAsOf : null,
        resolveUnknown: answers && leg.resolveUnknown,
      );

  /// 그날 이 구간 모든 칸의 주인 노선(계통의 노선). 날짜가 정해진 흐름은 그날 소속만 쓴다 (DESIGN §6.1).
  final String lineId;
  final String routeId;
  final String from;
  final String to;
  final int meters;

  /// 닫힌 계통(고리)에서 길이 도는 방향(`seq_up`·`seq_down`). 닫히지 않은 계통은 null이다. 고리의 긴 쪽을 도는 후보도
  /// 펼치기·경계 판정·이름·저장이 같은 칸을 보게 한다 (DESIGN §6.1).
  final String? direction;

  /// 저장된 기록이 이설 앞뒤의 선형을 고른 답([RideLeg.resolveAsOf]·[RideLeg.resolveUnknown]). 찾은 경로에는 없다.
  final String? resolveAsOf;
  final bool resolveUnknown;

  @override
  bool operator ==(Object other) =>
      other is JourneyLeg &&
      other.lineId == lineId &&
      other.routeId == routeId &&
      other.from == from &&
      other.to == to &&
      other.meters == meters &&
      other.direction == direction &&
      other.resolveAsOf == resolveAsOf &&
      other.resolveUnknown == resolveUnknown;

  @override
  int get hashCode => Object.hash(lineId, routeId, from, to, meters, direction, resolveAsOf, resolveUnknown);
}

extension JourneyLegRecord on RouteResolver {
  /// 구간 [leg]를 저장된 기록과 같게 펼친다. 저장된 선형 답이 있으면 그 답으로 푼다. 경로 구간을 펼치는 곳은 모두 이것을 쓴다.
  Expansion recordLeg(JourneyLeg leg, {DateSpan? date}) => record(
        leg.routeId,
        leg.from,
        leg.to,
        date: date,
        direction: leg.direction,
        asOf: leg.resolveAsOf == null ? null : DateSpan.parse(leg.resolveAsOf!),
        resolveUnknown: leg.resolveUnknown,
      );
}

/// 경유역이 한 계통 구간 가운데라 같은 계통을 두 구간으로 쪼갠 경계 (DESIGN §6.1).
final class ViaSplit {
  const ViaSplit(this.boundary, {required this.glue, required this.change, this.turned = false});

  /// 경계 번호(앞 구간 boundary, 뒤 구간 boundary + 1).
  final int boundary;

  /// 「내림」을 끄면 두 구간을 한 구간으로 붙일 수 있다: 같은 계통·같은 방향이고 붙인 구간을 다시 펼친 칸이 두 구간 칸의 이음과 같다.
  /// 길찾기가 노선망을 보고 정한다. 저장·이름 날이 같은 값을 쓴다.
  final bool glue;

  /// 그 경유에서 「여기서 환승」을 켰다. V 경계 스위치의 처음 값이다.
  final bool change;

  /// 사용자의 경유가 아니라 같은 노선의 다른 열차로 갈아타야 하는 자리다: 한 방향만 서는 역의 다음 역에서 돌아 탐, 옆 역으로 넘어가는 계통(伊予鉄 6号線)으로
  /// 그 계통이 갈라지는 역에서 갈아탐. 환승으로 센다([rankingTransfers]).
  final bool turned;

  @override
  bool operator ==(Object other) =>
      other is ViaSplit && other.boundary == boundary && other.glue == glue && other.change == change && other.turned == turned;

  @override
  int get hashCode => Object.hash(boundary, glue, change, turned);
}

/// 이관 이음매(같은 옛 노선의 칸이 그날 두 노선으로 나뉜 자리)에서 이어 달린 경계. [raw]는 이관일의 EDTF 꼴이다.
/// 10년·범위처럼 하루·달·해로 말할 수 없으면 null이다(날짜 없이 적음, DESIGN §6.1).
final class SeamInfo {
  const SeamInfo(this.raw);

  final String? raw;

  /// 이관 행 시작의 하한·상한에서 꼴을 되살린다. core에는 원문 EDTF가 없다.
  factory SeamInfo.of(String lo, String hi) {
    if (lo == hi) return SeamInfo(lo);
    final year = lo.substring(0, 4);
    if (lo == '$year-01-01' && hi == '$year-12-31') return SeamInfo('$year-XX-XX');
    if (lo.endsWith('-01')) {
      final month = '${lo.substring(0, 7)}-XX';
      if (DateSpan.parse(month).hi == hi) return SeamInfo(month);
    }
    return const SeamInfo(null);
  }

  @override
  bool operator ==(Object other) => other is SeamInfo && other.raw == raw;

  @override
  int get hashCode => raw.hashCode;

  @override
  String toString() => 'SeamInfo($raw)';
}

/// 고른 출발역에서 첫 열차를 타는 역까지, 또는 마지막 열차에서 내린 역에서 고른 도착역까지 걷기 (DESIGN §6.1 「끝에서 걷기」).
/// 열차를 타지 않은 사이라 기록에 남지 않는다: 고른 역은 방문·거리·완주율·역 수 어디에도 들지 않는다.
final class EndpointWalk {
  const EndpointWalk({required this.nodeId, required this.minutes, required this.kind});

  /// 고른 역(그 역 묶음에서 걷는 쌍을 가진 노드). 타거나 내린 역은 첫 구간의 [JourneyLeg.from]·끝 구간의 [JourneyLeg.to]다.
  final String nodeId;

  /// 걷는 시간([Network.walkMinutes]).
  final int minutes;

  /// 두 역의 갈래([Network.transferKind]).
  final TransferKind kind;

  @override
  bool operator ==(Object other) => other is EndpointWalk && other.nodeId == nodeId && other.minutes == minutes && other.kind == kind;

  @override
  int get hashCode => Object.hash(nodeId, minutes, kind);

  @override
  String toString() => 'EndpointWalk($nodeId, $minutes, ${kind.name})';
}

/// 길찾기 결과. 길을 찾았으면 [Journey], 못 찾았으면 [JourneyMiss]다.
sealed class JourneyResult {
  const JourneyResult();
}

final class Journey extends JourneyResult {
  const Journey(
    this.legs, {
    this.day,
    this.dated = false,
    this.seams = const [],
    this.detour = const [],
    this.viaSplits = const [],
    this.cost = 0,
    this.edges = const [],
    this.entry,
    this.exit,
  });

  /// 열차로 탄 구간. 끝에서 걷기([entry]·[exit])는 들지 않는다.
  final List<JourneyLeg> legs;

  /// 고른 출발역에서 걸어가 첫 구간을 탔으면 그 걷기.
  final EndpointWalk? entry;

  /// 끝 구간에서 내려 고른 도착역까지 걸으면 그 걷기.
  final EndpointWalk? exit;

  /// 출발역이나 도착역에서 걷는다.
  bool get walksEnds => entry != null || exit != null;

  /// 길을 찾은 망의 날. 입력한 날(정규화한 탑승일), 날짜 모름이면 오늘(또는 두 끝이 함께 선 마지막 날),
  /// 기준일 이전 원문이면 기준일, 그래도 길이 없어 모든 날로 넓혔으면 null이다.
  /// 경계 판정(`judgeBoundary`)이 같은 날로 정차·연결을 본다 (DESIGN §6.1).
  final DateSpan? day;

  /// [day]가 입력한 날인가. 날짜 모름이면 거짓이다. 그때 [day]는 길을 찾을 망일 뿐이라 경계의 정차는 구조로 본다
  /// (DESIGN §6.1).
  final bool dated;

  /// 경계마다(앞 구간 i, 뒤 구간 i + 1) 이관 이음매로 이어 달렸으면 그 정보. 비어 있으면 이음매가 없다.
  final List<SeamInfo?> seams;

  /// 날짜가 있고 그날 운휴·비시즌 칸 때문에 길이 돌아갔으면 그 칸의 노선들(그날 노선, 노선 표 순서).
  final List<String> detour;

  /// 경유역에서 같은 계통을 쪼갠 경계들(V). 경계 번호 차례다.
  final List<ViaSplit> viaSplits;

  /// 운행계통 이음을 환승으로 세지 않는 비용(칸 거리 + 환승 3000 m, `C_alt`). 후보 정렬·거르기가 쓴다. 같음 판정에 넣지 않는다.
  final int cost;

  /// 구간마다 지난 칸 ID(차례대로). 후보의 「칸 열」이다. 같음 판정에 넣지 않는다(구간이 정하면 칸도 정해진다).
  final List<List<String>> edges;

  /// 경계 [index]의 이음매.
  SeamInfo? seamAt(int index) => index < seams.length ? seams[index] : null;

  /// 경계 [index]가 경유 쪼갬이면 그것.
  ViaSplit? viaAt(int index) {
    for (final split in viaSplits) {
      if (split.boundary == index) return split;
    }
    return null;
  }

  int get meters => legs.fold(0, (sum, leg) => sum + leg.meters);

  /// 칸 열 (칸, 노선). 후보를 고른 것을 질의가 바뀌어도 알아보는 열쇠다 (DESIGN §6.1).
  String get pathKey => [
    for (final (i, leg) in legs.indexed)
      for (final edge in i < edges.length ? edges[i] : const <String>[]) '$edge/${leg.lineId}',
  ].join(',');

  /// 저장되는 구간 열(계통·두 끝·방향). 기록은 칸을 적지 않으므로 이것이 같은 두 경로는 저장하면 같은 기록이다.
  String get savedKey => [for (final leg in legs) '${leg.routeId} ${leg.from} ${leg.to} ${leg.direction ?? ''}'].join(',');

  /// 같은 구간·같은 날이면 같은 경로다. 화면이 경로를 열쇠로 경계 판정을 기억한다.
  @override
  bool operator ==(Object other) {
    if (other is! Journey ||
        other.day != day ||
        other.dated != dated ||
        other.entry != entry ||
        other.exit != exit ||
        other.legs.length != legs.length ||
        other.seams.length != seams.length ||
        other.detour.length != detour.length ||
        other.viaSplits.length != viaSplits.length) {
      return false;
    }
    for (var i = 0; i < legs.length; i++) {
      if (other.legs[i] != legs[i]) return false;
    }
    for (var i = 0; i < seams.length; i++) {
      if (other.seams[i] != seams[i]) return false;
    }
    for (var i = 0; i < detour.length; i++) {
      if (other.detour[i] != detour[i]) return false;
    }
    for (var i = 0; i < viaSplits.length; i++) {
      if (other.viaSplits[i] != viaSplits[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode =>
      Object.hash(day, dated, entry, exit, Object.hashAll(legs), Object.hashAll(seams), Object.hashAll(detour), Object.hashAll(viaSplits));
}

/// 끝 역에서 길을 못 찾은 까닭.
enum JourneyMissReason {
  none,

  /// 그날 그 역에 서는 노선이 없다.
  noStop,

  /// 그 역의 노선이 그날 운휴·비시즌이다.
  suspended,
}

/// 길이 없다. 날짜가 있으면 끝 역마다 까닭과, 운휴 칸을 지나면 길이 나오는 노선들을 싣는다 (DESIGN §6.1).
final class JourneyMiss extends JourneyResult {
  const JourneyMiss({
    this.from = JourneyMissReason.none,
    this.to = JourneyMissReason.none,
    this.suspendedLines = const [],
    this.via = false,
  });

  final JourneyMissReason from;
  final JourneyMissReason to;
  final List<String> suspendedLines;

  /// 경유역 때문에만 길이 없다(경유 없이는 길이 있다).
  final bool via;

  @override
  bool operator ==(Object other) =>
      other is JourneyMiss &&
      other.from == from &&
      other.to == to &&
      other.via == via &&
      other.suspendedLines.join('\u0000') == suspendedLines.join('\u0000');

  @override
  int get hashCode => Object.hash(from, to, via, Object.hashAll(suspendedLines));
}

/// 찾기 한 번이 길 위에 쌓는 값. 비교 키([_Cost])는 찾기 종류마다 이것으로 만든다.
///
/// - [weighted]: 그 찾기의 비용(alt는 칸 거리 + 환승, trunk는 新幹線 칸이 0, timed는 G)
/// - [real]: 칸의 실제 거리 합
/// - [stale]: 범위 끝에 자기 노선이 갖지 않는 칸 수
/// - [shink]: 新幹線 칸 수
/// - [alt]: 운행계통 이음을 환승으로 세지 않는 비용(`C_alt`)
/// - [crossed]: 서지 않는 자리에서 다른 노선으로 넘어간 수
typedef _Tally = ({int weighted, int real, int stale, int shink, int alt, int crossed});

/// 힙의 한 상태. 비교 키는 (비용 네 칸, 노선 표 자리, 계통, 노드, 막 탄 상태, 경유 층, 환승 수, 온 쪽)의 전순서다 (DESIGN §6.1).
/// 가운데 셋은 [_Seat.index]의 차례다.
final class _Step {
  _Step(
    this.cost,
    this.tally,
    this.suspended,
    this.seat, {
    required this.at,
    required this.fresh,
    required this.layer,
    required this.changes,
    this.edge,
    this.before,
    this.onto,
    this.seam,
    this.walk,
    this.jump,
    this.bound,
  });

  final _Cost cost;
  final _Tally tally;

  /// 지나온 운휴·비시즌 칸 수. 비교 키가 아니다(운휴를 지나는 찾기의 결과가 운휴 칸을 썼는지 알려고 든다).
  final int suspended;
  final _Seat seat;

  /// 상태 번호(자리·막 탔는지 또는 온 쪽·경유 층·환승 수).
  final int at;

  /// 이 노드에서 막 탔다(그 계통으로 아직 달리지 않음). 막 탄 상태에서는 다시 갈아타지 않는다:
  /// 길이 0인 구간이 빠지면서 그날 서지 않는 자리에서 출발·환승하는 것처럼 보이게 된다(불변식 C).
  final bool fresh;

  /// 지난 경유역 수(경유 층).
  final int layer;

  /// 지난 구조 환승 수. 상한([_Ask.within])이 있는 찾기만 센다.
  final int changes;

  /// 이 상태로 타고 온 칸. 환승·다시 타기·출발이면 null이다. 비교 키가 아니다.
  final String? edge;

  /// 앞 상태. 출발이면 null이다. 도착에서 이것을 따라 되짚는다.
  final _Step? before;

  /// 앞 자리에서 계통을 바꾸며 바로 뒤 칸을 탔으면(이관 이음매·운행계통 이음) 그 자리에서 뒤 계통에 탄 경유 층이다.
  final int? onto;

  /// 그 자리의 이관 이음매.
  final SeamInfo? seam;

  /// 끝에서 걷기의 고른 역: 앞 상태가 없으면 출발역(거기서 [seat]의 노드로 걸어와 탔다), 있으면 도착역(앞 상태에서 내려 걸어갔다).
  final _Place? walk;

  /// 열차가 앞 자리에서 이 자리로 칸 없이 넘어왔으면(두 노드가 다른 운행계통 이음) 그 이음이다.
  final _Jump? jump;

  /// 옆 역으로 넘어가는 운행계통([_Jump.side])의 열차에 타고 있으면 그 계통이 지금 노선에서 다니는 노드. 그 밖으로는 갈아타야 나간다.
  final Set<String>? bound;

  /// 힙에서 꺼냈다. 비용은 늘기만 하므로 꺼낸 상태는 더 싸지지 않는다.
  bool taken = false;

  int compareTo(_Step other) {
    final by = _order(cost, other.cost);
    if (by != 0) return by;
    if (seat.index != other.seat.index) return seat.index - other.seat.index;
    if (fresh != other.fresh) return fresh ? 1 : -1;
    if (layer != other.layer) return layer - other.layer;
    if (changes != other.changes) return changes - other.changes;
    return at - other.at;
  }
}

/// 최소 힙. core는 패키지를 쓰지 않는다.
final class _Heap {
  final _items = <_Step>[];

  bool get isEmpty => _items.isEmpty;

  void add(_Step step) {
    _items.add(step);
    var at = _items.length - 1;
    while (at > 0) {
      final up = (at - 1) ~/ 2;
      if (_items[up].compareTo(_items[at]) <= 0) break;
      final held = _items[up];
      _items[up] = _items[at];
      _items[at] = held;
      at = up;
    }
  }

  _Step take() {
    final top = _items.first;
    final last = _items.removeLast();
    if (_items.isNotEmpty) {
      _items[0] = last;
      var at = 0;
      while (true) {
        final left = at * 2 + 1;
        final right = left + 1;
        var least = at;
        if (left < _items.length && _items[left].compareTo(_items[least]) < 0) least = left;
        if (right < _items.length && _items[right].compareTo(_items[least]) < 0) least = right;
        if (least == at) break;
        final held = _items[least];
        _items[least] = _items[at];
        _items[at] = held;
        at = least;
      }
    }
    return top;
  }
}

/// 노선을 넘어 두 역을 잇는다. 시각표는 보지 않는다. 기록을 한 번에 넣기 위한 길찾기다 (DESIGN §6.1).
/// 길이 없으면 null이다. 까닭이 필요하면 [planJourney]를 쓴다.
Journey? findJourney(Network network, String from, String to, {DateSpan? date, required String today}) =>
    switch (planJourney(network, from, to, date: date, today: today)) {
      final Journey journey => journey,
      JourneyMiss() => null,
    };

/// 그날 소속·그날 서는 노드만으로 두 역을 잇는다 (DESIGN §6.1).
///
/// - 하루·범위 날짜: 그날 망. 운휴·비시즌 칸은 지나지 않고, 그 칸 때문에 돌아가면 [Journey.detour]에 적는다.
/// - 날짜 모름: 오늘 망 → 두 끝 역이 함께 선 마지막 날의 망 → 모든 날의 망. 앞의 둘은 운휴 칸도 지난다.
/// - 기준일 이전 원문: 오늘 대신 기준일 망부터 찾는다. 저장은 날짜 모름이다.
///
/// [via]는 차례대로 지날 경유역(역 묶음으로 본다), [viaChange]는 경유마다 「여기서 환승」이다. 켜면 그 역에서 내리거나
/// 갈아타는 길만 찾고, 같은 계통을 그 역에서 다시 타는 것도 환승으로 친다 (DESIGN §6.1).
///
/// 잣대는 일반화 시간 G([estimatedMinutes])다. G가 가장 작은 길을 찾고, 그 길이 같은 역을 두 번 지나면 두 번 지나지 않는 다음 길을 정한 수
/// ([_onceSearches])까지 찾는다. 그 안에 없으면 거리의 차례로 한 번 더 찾고, 그래도 없으면 같은 역을 두 번 지나는 처음 길이 답이다.
/// 新幹線을 타는 길은 新幹線 없는 길보다 뚜렷이 나을 때만([_worthShinkansen]) 1번이고, 그때도 이 함수의 답은 新幹線 없는 길이다. 1번은
/// [planJourneyDefault]가 낸다.
///
/// 도보환승([TransferKind.walk])이 든 길은 그날 그것 없이 갈 수 있으면 1번이 아니다. 정기권이나 특별한 표로만 이어지는 두 역이라 대개는 운임을 다시
/// 낸다. G를 견주지 않고, 그 쌍이 없는 것처럼 찾은 답이 1번이다. 간접환승만 든 길은 G로만 견준다.
///
/// 서는 역이 하나도 없고 애칭 열차만 지나는 선로(伊勢中川의 中川短絡線)는 두 끝이 모두 그 열차가 서는 역일 때만 지난다
/// ([NamedTrains.closedBypasses]): 今里→桑名를 그리로 가는 열차는 없다.
///
/// 짜임: 그날 망([_Graph], 날마다 한 번 만들고 기억), 그날 노드 상태([_Rules]), 한 망 찾기([_search])로 나눈다.
/// 경로 후보([JourneyChoiceRun])는 같은 망·같은 규칙 위에 뺀 칸·비용 종류만 바꿔 찾는다.
JourneyResult planJourney(
  Network network,
  String from,
  String to, {
  DateSpan? date,
  required String today,
  List<String> via = const [],
  List<bool> viaChange = const [],
}) =>
    _planFirst(network, from, to, date: date, today: today, via: via, viaChange: viaChange).result;

/// 첫 후보 고르기의 답. [result]는 新幹線 규칙을 보기 전의 첫 후보(新幹線 없는 길, 그런 길이 없거나 필요 없으면 G가 가장 작은 길)이고,
/// [fast]는 그보다 G가 작은 新幹線 길, [promoted]는 [fast]가 1번이라는 뜻이다. [pushed]는 도보환승이 들어 1번을 내준 길들이다.
typedef _First = ({JourneyResult result, Journey? fast, bool promoted, List<Journey> pushed});

extension on _First {
  JourneyResult get lead => promoted ? fast! : result;
}

_First _planFirst(
  Network network,
  String from,
  String to, {
  DateSpan? date,
  required String today,
  List<String> via = const [],
  List<bool> viaChange = const [],
  bool ends = true,
}) {
  final ask = _Ask.of(network, via, viaChange).copy(kind: _CostKind.timed, ends: ends);
  final any = _settle(network, from, to, date: date, today: today, ask: ask);
  final lead = any.lead;
  if (lead is! Journey || !_walksUnjoined(network, lead)) return any;
  final joined = _settle(network, from, to, date: date, today: today, ask: ask.copy(walk: _joinedWalks));
  final other = joined.lead;
  // 다른 날의 망에서 찾은 길에는 내주지 않는다(없어진 노선이 오늘 걷는 길을 이기지 않게)
  if (other is! Journey || other.day != lead.day || _revisits(network, other)) return any;
  return (result: joined.result, fast: joined.fast, promoted: joined.promoted, pushed: [lead, if (any.promoted) any.result as Journey]);
}

/// [ask]가 걷게 한 쌍만으로 정한 첫 후보.
_First _settle(Network network, String from, String to, {DateSpan? date, required String today, required _Ask ask}) {
  _First only(JourneyResult result) => (result: result, fast: null, promoted: false, pushed: const []);
  final found = _plan(network, from, to, date: date, today: today, ask: ask);
  if (found is! Journey) {
    // 경유 때문에만 길이 없는지: 경유 없이 같은 날짜 사슬로 한 번 더 본다
    if (found is JourneyMiss && ask.via.isNotEmpty && _plan(network, from, to, date: date, today: today, ask: _Ask(ends: ask.ends)) is Journey) {
      return only(JourneyMiss(from: found.from, to: found.to, suspendedLines: found.suspendedLines, via: true));
    }
    return only(found);
  }
  _Found? search(_Ask ask) => _searchLike(network, from, to, found, date, ask);
  // G의 차례로 찾다가 정한 수 안에 못 찾으면 거리의 차례로도 찾는다(경유가 있는 먼 길에만 있다)
  final best = _revisits(network, found) ? _once(network, ask, search) ?? _once(network, ask.copy(kind: _CostKind.alt), search) : found;
  // 같은 역을 두 번 지나는 길밖에 없으면 그 길이다
  if (best == null) return only(found);
  if (!_ridesShinkansen(network, best)) return only(best);
  final plain = _once(network, ask.copy(shinkansen: false), search);
  if (plain == null) return only(best);
  if (_worthShinkansen(network, best, plain)) return (result: plain, fast: best, promoted: true, pushed: const []);
  // 환승이 늘어 자격을 잃었으면, 환승을 늘리지 않으면서 그만큼 빠른 길을 따로 찾는다
  final limit = estimatedMinutes(network, plain) - preferMinutes;
  if (estimatedMinutes(network, best) <= limit) {
    final within = (transfers: rankingTransfers(network, plain), meters: (limit * railKmh * 1000 / 60).ceil());
    final fewer = _once(network, ask.copy(within: within), search);
    if (fewer != null && _worthShinkansen(network, fewer, plain)) return (result: plain, fast: fewer, promoted: true, pushed: [best]);
  }
  return (result: plain, fast: best, promoted: false, pushed: const []);
}

/// 新幹線 길 [fast]가 新幹線 없는 길 [plain]을 두고 1번이 될 만하다: G가 [preferMinutes] 이상 작다. [plain]이 [preferMinMeters]보다 짧으면
/// 환승도 늘지 않아야 한다.
bool _worthShinkansen(Network network, Journey fast, Journey plain) =>
    estimatedMinutes(network, plain) - estimatedMinutes(network, fast) >= preferMinutes &&
    (plain.meters >= preferMinMeters || rankingTransfers(network, fast) <= rankingTransfers(network, plain));

bool _ridesShinkansen(Network network, Journey journey) => journey.legs.any((leg) => network.data.shinkansenLines.contains(leg.lineId));

/// 도보환승([TransferKind.walk])으로 갈아타는 자리나 끝에서 걷기가 있다.
bool _walksUnjoined(Network network, Journey journey) => [
      journey.entry?.kind,
      // 운행계통이 옆 역으로 넘어간 자리(伊予鉄 6号線)는 걷지 않아 갈래가 없다
      for (var i = 1; i < journey.legs.length; i++) network.transferKind(journey.legs[i - 1].to, journey.legs[i].from, journey.day),
      journey.exit?.kind,
    ].contains(TransferKind.walk);

/// 운임이 이어지거나 회사가 환승으로 안내하는 걷기([_Ask.walk]).
const _joinedWalks = {TransferKind.direct, TransferKind.indirect};

JourneyResult _plan(Network network, String from, String to, {DateSpan? date, required String today, required _Ask ask}) {
  final day = network.rideDate(date);
  if (day != null) return _planDated(network, from, to, day, date, ask);
  // 날짜 모름: 원문이 기준일보다 이르면 기준일 망, 아니면 오늘 망부터. 운휴 칸도 지난다(그날을 모르므로)
  final first = DateSpan.parse(date == null ? today : network.floorDate);
  final one = _search(network, from, to, first, date, dated: false, allowSuspended: true, ask: ask);
  if (one != null) return one.journey;
  final last = _lastSharedDay(network, from, to);
  if (last != null && last.compareTo(first.lo) < 0 && last.compareTo(network.floorDate) >= 0) {
    final half = _search(network, from, to, DateSpan.parse(last), date, dated: false, allowSuspended: true, ask: ask);
    if (half != null) return half.journey;
  }
  final all = _search(network, from, to, null, date, dated: false, ask: ask);
  return all?.journey ?? const JourneyMiss();
}

/// 1번 후보 [first]를 찾은 망에서 다른 조건 [ask]로 다시 찾는다. 다른 날의 망은 보지 않는다.
_Found? _searchLike(Network network, String from, String to, Journey first, DateSpan? date, _Ask ask) {
  final day = first.day;
  if (day != null && first.dated) return _searchDated(network, from, to, day, date, ask).found;
  return _search(network, from, to, day, date, dated: false, allowSuspended: day != null, ask: ask);
}

/// 날짜가 있는 찾기. 길이 없으면 까닭을 적는다.
JourneyResult _planDated(Network network, String from, String to, DateSpan day, DateSpan? date, _Ask ask) {
  final (:found, :around) = _searchDated(network, from, to, day, date, ask);
  if (found != null) return found.journey;
  return JourneyMiss(
    from: _missAt(network, from, day),
    to: _missAt(network, to, day),
    suspendedLines: around == null ? const [] : _suspendedLines(network, around.journey, day),
  );
}

/// 날짜가 있는 찾기 (N4). 운휴 칸까지 넣어 먼저 찾고, 그 길이 운휴 칸을 지나지 않으면 그대로 답이다(운휴를 뺀 망은 부분 망이라
/// 같은 길이 가장 짧다). 지나면 운휴를 뺀 망에서 다시 찾고, 길이 돌아가면 우회로 적는다. around는 운휴 칸까지 넣은 길이다.
({_Found? found, _Found? around}) _searchDated(Network network, String from, String to, DateSpan day, DateSpan? date, _Ask ask) {
  final around = _search(network, from, to, day, date, dated: true, allowSuspended: true, ask: ask);
  if (around == null || around.suspended == 0) return (found: around, around: around);
  final found = _search(network, from, to, day, date, dated: true, ask: ask);
  if (found == null || found.weighted <= around.weighted) return (found: found, around: around);
  final journey = found.journey.withDetour(_suspendedLines(network, around.journey, day));
  return (found: (journey: journey, weighted: found.weighted, real: found.real, suspended: found.suspended), around: around);
}

extension on Journey {
  Journey withDetour(List<String> lines) =>
      Journey(legs, day: day, dated: dated, seams: seams, detour: lines, viaSplits: viaSplits, cost: cost, edges: edges, entry: entry, exit: exit);
}

/// 운휴 칸까지 지나 찾은 길에서 그날 운휴·비시즌인 칸의 노선들. 노선 표 순서다.
List<String> _suspendedLines(Network network, Journey journey, DateSpan day) {
  final lines = <String>{};
  for (final leg in journey.legs) {
    final edges = RouteResolver(network).recordLeg(leg, date: day).edges;
    for (final edge in edges) {
      if (_suspendedOn(network.edgeOwned(leg.routeId, edge, day))) lines.add(leg.lineId);
    }
  }
  return lines.toList()..sort((a, b) => network.lineRankOf(a).compareTo(network.lineRankOf(b)));
}

bool _suspendedOn(Usable state) => state == Usable.suspended || state == Usable.offSeason;

/// 날짜가 있는데 길이 없을 때 끝 역의 까닭. 그날 서고 그날 탈 칸이 있는 계통이 있으면 까닭 없음,
/// 운휴·비시즌 칸뿐이면 운휴, 아니면 그날 서는 노선 없음이다.
JourneyMissReason _missAt(Network network, String node, DateSpan day) {
  final graph = _graphOf(network, day);
  var suspended = false;
  for (final n in network.stationNodes(node)) {
    for (final seat in graph.places[n]?.boards ?? const <_Seat>[]) {
      if (!network.stopsOn(seat.routeId, n, day)) continue;
      if (seat.hops.any((hop) => hop.suspended == 0)) return JourneyMissReason.none;
      suspended = true;
    }
  }
  return suspended ? JourneyMissReason.suspended : JourneyMissReason.noStop;
}

/// 두 역 묶음이 함께 선(정차 행 기간 − 정차 공백) 마지막 날. 없으면 null이다 (§2.5 ①½).
String? _lastSharedDay(Network network, String from, String to) {
  final end = lastSharedEnd(_standSpans(network, from), _standSpans(network, to));
  return end == null ? null : dayBefore(end);
}

/// 역 묶음의 모든 노드·계통이 확실히 선 기간들 [처음, 끝). 정차 공백을 뺀다.
List<DaySpan> _standSpans(Network network, String node) {
  final out = <DaySpan>[];
  for (final n in network.stationNodes(node)) {
    if (!network.isShown(n)) continue;
    for (final route in network.routesAt(n)) {
      for (final stop in network.stops(route)) {
        if (stop.node != n || !stop.isStop) continue;
        var spans = <DaySpan>[(stop.period.fromHi, stop.period.toLo)];
        for (final gap in stop.gaps) {
          spans = [for (final span in spans) ...spanWithout(span, gap)];
        }
        out.addAll(spans);
      }
    }
  }
  return out;
}

// ── 그날 망 ──────────────────────────────────────────────────────────────

/// 탐색 그래프의 한 칸 이웃. [suspended]는 그날 운휴·비시즌이라 운휴를 지나는 찾기에서만 쓰는 칸(1)이다.
/// [edge]는 그 칸의 ID다(후보 찾기가 칸을 뺀다).
/// 자리에서 한 칸 달림: 그 계통의 건너편 자리와 거리, G의 종별 속도([_kmhOf]).
typedef _Hop = ({_Seat to, String edge, int meters, int kmh, int stale, int shink, int suspended});

/// 이관 이음 칸: (X, A)에서 B로 e2([edge])를 타고 Y로 나간다([to] = (Y, B)). e2가 빠지면 이 이음도 못 쓴다.
typedef _Seam = ({_Seat to, String edge, int meters, int kmh, int stale, int shink, int suspended, SeamInfo info});

/// 두 노드가 다른 운행계통 이음: 그 열차는 앞 자리에서 [to]로 칸 없이 넘어와 [hops]로만 나간다. 다른 역이면 그 열차가 다니는 노드(앞 노선의 [own], 뒤 노선의 [side]) 안에서만 달린다:
/// 6号線은 南堀端에서 松山市駅으로 가므로 道後温泉에서 온 사람은 南堀端에서 갈아탄다(같은 역의 두 노드면 null이고 [_Seat.joins]처럼 온 쪽만 본다). 선로 연결로 옆 역에 곧장 들어가거나
/// (伊予鉄 6号線: 城南線 西堀端 → 本町線 本町一丁目) 같은 역의 다른 노드로 이어진다(ほくほく線의 六日町). [boards]는 앞 역에, [alights]는 뒤 역에
/// 그 열차가 서는가이다: 西堀端에는 서지 않으므로 거기서 타거나 내리지 못한다.
typedef _Jump = ({_Seat to, Set<String> hops, Set<String>? own, Set<String>? side, bool boards, bool alights});

/// 그날 망의 한 자리: 노드에서 그 계통에 타고 있다. 찾기는 상태를 글자 열쇠가 아니라 [index]로 가린다. 한 찾기가 자리를 만 번 넘게
/// 보므로 열쇠를 이어 붙이고 되찾는 일이 찾기 시간의 대부분이었다.
final class _Seat {
  _Seat(this.place, this.routeId, this.rank, {required this.shinkansen});

  final _Place place;
  final String routeId;

  /// 노선 표 자리([Network.lineRankOf]).
  final int rank;

  /// 新幹線 노선의 자리([NetworkData.shinkansenLines]).
  final bool shinkansen;

  /// (노선 표 자리, 계통, 노드) 차례의 번호. 비교 키다.
  late final int index;

  /// 이 자리로 타고 올 수 있는 앞 노드 → 0부터의 번호. 환승 무게 없이 이어 달리는 자리([joins]·[sameLine])는 온 쪽에 달렸다.
  final arrivals = <String, int>{};

  /// 찾기 상태 번호의 처음. 막 탄 상태 하나와 [arrivals]마다 하나를 쓴다.
  late final int slot;

  /// 그 방향으로 갈 수 있는 칸.
  final hops = <_Hop>[];

  /// 이 자리에서 이어 달릴 이음 칸.
  final seams = <_Seam>[];

  /// 운행계통 이음: 그날 판이 맞는 운행계통의 이웃한 두 부분이 이 노드에서 이 계통과 저 계통을 잇는다 (DESIGN §6.1). 타고 온
  /// 이웃 노드 → 그 열차가 이어 달리는 저 계통의 칸. 두 쪽 모두 계통의 부분이 놓인 쪽([serviceSide])이다. 두 新幹線이 한 줄로 이어지는
  /// 자리([shinkansenJoinsOn])도 같은 이음이다. 두 노선이 모두 거기서 끝나므로 쪽을 볼 것이 없다.
  final joins = <String, Set<_Hop>>{};

  /// 두 노드가 다른 운행계통 이음([_Jump]): 타고 온 이웃 노드 → 넘어갈 자리. 그 열차를 이 역에서 처음 타는 것은 빈 글자에 둔다.
  final jumps = <String, List<_Jump>>{};

  /// 이 자리가 옆 역으로 넘어가는 계통의 부분이 노선에서 갈라지는 끝이고 그 열차가 서면, 그 계통이 다니는 노드들. 다른 열차로 온 사람이 여기서 그 열차로 갈아탄다.
  final binds = <Set<String>>[];

  /// 같은 노선의 다른 계통으로 이어 달리는 자리: 타고 온 이웃 노드 → 방향을 바꾸지 않고 나가는 저 계통의 칸([turnsOnLine]의 반대). G로 찾을 때만
  /// 환승 무게가 없다.
  final sameLine = <String, List<_Hop>>{};

  /// 그날 정차 판정의 답([_Rules]). 그날 망의 것이라 찾기끼리 나눠 쓴다.
  bool? stands;
  bool? idle;

  /// 같은 노드의 다른 노선 자리로 서지 않고 넘어갈 선로가 있는가([runsAcross]). 온 쪽과 나가는 쪽마다 다르고, 날짜를 아는 찾기와 모르는 찾기의 답도 다르다.
  final across = <(_Seat, String, String, bool), bool>{};

  String get node => place.node;
}

/// 그날 계통이 지나는 노드.
final class _Place {
  _Place(this.node);

  final String node;
  late final int index;

  /// 여기서 탈 수 있는(칸이 있는) 자리.
  final boards = <_Seat>[];

  /// 같은 역 묶음에서 갈아탈 수 있는 노드([Network.changesInside]). 자신도 든다.
  late final List<_Place> here;

  /// 이리로 오는 칸의 앞 노드·거리·종별 속도.
  final into = <({_Place from, int meters, int kmh})>[];

  /// 그날 걸어서 갈아탈 수 있는 다른 역의 노드([Network.walksFrom])와 걷는 무게.
  late final List<({_Place place, int meters, TransferKind kind})> near;
}

/// 그날 망. 그날 노선 자신이 가진 칸으로 지나는 계통의 자리와, 자리마다 다음 칸·이관 이음 칸이다.
/// 운휴·비시즌 칸도 표시를 달아 함께 든다. 한 망으로 운휴를 지나는 찾기와 빼는 찾기를 모두 한다.
final class _Graph {
  _Graph(this.places, this.seats, this._byRoute);

  final Map<String, _Place> places;

  /// [_Seat.index] 차례의 모든 자리.
  final List<_Seat> seats;

  /// 계통 → 노드 → 자리.
  final Map<String, Map<String, _Seat>> _byRoute;

  _Seat? seatAt(String node, String route) => _byRoute[route]?[node];

  /// 찾기 상태의 수([_Seat.slot]).
  int slots = 0;

  final _remaining = <_Remaining>[];

  /// [goal]까지 남은 거리. 한 질의의 찾기들은 도착이 같아 그 도착의 것만 기억한다.
  _Remaining remaining(Set<_Place> goal, {required bool timed}) {
    if (_remaining.isNotEmpty && !(_remaining.first.goal.length == goal.length && _remaining.first.goal.containsAll(goal))) _remaining.clear();
    for (final kept in _remaining) {
      if (kept.timed == timed) return kept;
    }
    final made = _Remaining(this, goal, timed: timed);
    _remaining.add(made);
    return made;
  }
}

/// 노드에서 도착까지 남은 거리의 하한. 환승을 거저로 쳐서, 어느 찾기에서도 정말 남은 거리는 이보다 짧지 않다. 상한이 있는 찾기가 상한 안에
/// 도착할 수 없는 상태를 버리는 데 쓴다. 답은 바뀌지 않고 보는 자리만 준다.
final class _Remaining {
  _Remaining(_Graph graph, this.goal, {required this.timed})
      : _places = List.filled(graph.places.length, null),
        _least = List.filled(graph.places.length, _far) {
    for (final place in goal) {
      _reach(place, 0);
    }
  }

  final Set<_Place> goal;

  /// G를 바꾼 재래선 거리([_CostKind.timed]의 무게)로 잰다. 아니면 실제 거리이고 걷기도 거저다.
  final bool timed;

  static const _far = 1 << 40;

  final List<_Place?> _places;

  /// 노드 → 지금까지 안 남은 거리.
  final List<int> _least;

  /// 아직 펴지 않은 노드: 거리 × 노드 수 + 노드 번호. 가까운 것부터 편다.
  final _open = _IntHeap();

  /// [place]에서 도착까지 [limit] 안에 갈 수 있을지도 모른다.
  bool within(_Place place, int limit) {
    if (_least[place.index] <= limit) return true;
    while (!_open.isEmpty && _open.least ~/ _least.length <= limit) {
      final top = _open.take();
      final at = top ~/ _least.length;
      final next = _places[top % _least.length]!;
      if (_least[next.index] < at) continue;
      for (final (:from, :meters, :kmh) in next.into) {
        _reach(from, at + (timed ? meters * railKmh ~/ kmh : meters));
      }
      if (_least[place.index] <= limit) return true;
    }
    return false;
  }

  /// 역 묶음과 걸어갈 수 있는 역까지 함께 닿는다.
  void _reach(_Place place, int meters) {
    if (_least[place.index] <= meters) return;
    _least[place.index] = meters;
    _places[place.index] = place;
    _open.add(meters * _least.length + place.index);
    for (final other in place.here) {
      _reach(other, meters);
    }
    for (final (place: other, meters: far, kind: _) in place.near) {
      _reach(other, timed ? meters + far * walkWeight : meters);
    }
  }
}

/// 수의 최소 힙.
final class _IntHeap {
  final _items = <int>[];

  bool get isEmpty => _items.isEmpty;
  int get least => _items.first;

  void add(int item) {
    _items.add(item);
    var at = _items.length - 1;
    while (at > 0) {
      final up = (at - 1) ~/ 2;
      if (_items[up] <= item) break;
      _items[at] = _items[up];
      at = up;
    }
    _items[at] = item;
  }

  int take() {
    final top = _items.first;
    final last = _items.removeLast();
    if (_items.isEmpty) return top;
    var at = 0;
    while (true) {
      var next = at * 2 + 1;
      if (next >= _items.length) break;
      if (next + 1 < _items.length && _items[next + 1] < _items[next]) next++;
      if (_items[next] >= last) break;
      _items[at] = _items[next];
      at = next;
    }
    _items[at] = last;
    return top;
  }
}

/// 선로망마다 최근에 쓴 날의 그래프. 세션 안에서 선로망은 바뀌지 않으므로 같은 날이면 다시 만들지 않는다.
/// 찾기 한 번이 전 계통의 칸을 훑지 않게 한다 (9회차 4차 점검 R4B-24).
final _graphs = Expando<Map<String, _Graph>>('journey graphs');

/// 기억해 두는 날 수. 날짜 모름 찾기가 오늘·두 끝이 함께 선 마지막 날·「모든 날」을 쓴다.
const _graphsKept = 6;

/// 선로망마다 기억할 날 수를 바꾼 값. 작업 isolate는 메모리를 아끼려고 둘만 둔다 (DESIGN §6.1).
final _keptOf = Expando<int>('journey graphs kept');

/// [network]의 그날 망을 [count]개까지 기억한다.
void keepJourneyGraphs(Network network, int count) => _keptOf[network] = count;

/// 그래프를 새로 만든 횟수. 기억이 듣는지 시험이 본다.
int debugJourneyGraphBuilds = 0;

_Graph _graphOf(Network network, DateSpan? day) {
  final kept = _graphs[network] ??= {};
  final key = day == null ? '' : '${day.lo}\u0000${day.hi}';
  final found = kept.remove(key);
  if (found != null) {
    // 방금 쓴 것을 맨 뒤로 옮긴다
    kept[key] = found;
    return found;
  }
  debugJourneyGraphBuilds++;
  final graph = _build(network, day);
  kept[key] = graph;
  while (kept.length > (_keptOf[network] ?? _graphsKept)) {
    kept.remove(kept.keys.first);
  }
  return graph;
}

_Graph _build(Network network, DateSpan? day) {
  final shinkansen = network.data.shinkansenLines;
  // 범위 날짜에서 범위 끝에 자기 노선이 갖지 않는 칸은 1이다. 같은 비용이면 늦은 주인의 계통을 고른다
  final end = day == null || day.isDay ? null : DateSpan.parse(day.hi);
  int staleOf(String route, String edge) {
    if (end == null) return 0;
    final line = network.routes[route]!.lineId;
    return network.attrsOf(edge, line).any((attr) => stateOfPeriod(end, attr.period) == PeriodState.yes) ? 0 : 1;
  }

  final places = <String, _Place>{};
  final byRoute = <String, Map<String, _Seat>>{};
  _Seat seatOf(String route, String node) => (byRoute[route] ??= {}).putIfAbsent(node, () {
        final line = network.routes[route]!.lineId;
        return _Seat(places[node] ??= _Place(node), route, network.lineRankOf(line),
            shinkansen: shinkansen.contains(line));
      });

  for (final route in network.routes.keys) {
    final oneWay = network.hasOneWay(route);
    final line = network.routes[route]!.lineId;
    final shink = shinkansen.contains(line) ? 1 : 0;
    for (final hop in network.hops(route)) {
      final state = network.edgeOwned(route, hop.edge, day);
      final suspended = _suspendedOn(state) ? 1 : 0;
      if (!state.ridable && suspended == 0) continue;
      final meters = network.edges[hop.edge]!.meters;
      final stale = staleOf(route, hop.edge);
      for (final (from, to) in [(hop.a, hop.b), (hop.b, hop.a)]) {
        // 한 방향 칸은 그 방향으로만 잇는다. 양쪽으로 이으면 거꾸로 지나는 길이 가장 짧을 때 그 길을 고르고,
        // 구간 확인에서 떨어져 다른 길이 있어도 「경로 없음」이 된다
        if (oneWay && !network.passable(route, hop.edge, from, to, day)) continue;
        final seat = seatOf(route, from);
        if (seat.hops.isEmpty) seat.place.boards.add(seat);
        seat.hops.add((to: seatOf(route, to), edge: hop.edge, meters: meters, kmh: _kmhOf(network, line, hop.edge), stale: stale, shink: shink, suspended: suspended));
      }
    }
  }
  if (day != null) _addSeams(network, day, staleOf, seatOf);
  final graph = _Graph(
    places,
    [for (final seats in byRoute.values) ...seats.values]..sort((a, b) {
        if (a.rank != b.rank) return a.rank - b.rank;
        final route = a.routeId.compareTo(b.routeId);
        return route != 0 ? route : a.node.compareTo(b.node);
      }),
    byRoute,
  );
  for (final (i, seat) in graph.seats.indexed) {
    seat.index = i;
  }
  _addLineJoins(network, day, graph);
  _addServiceJoins(network, day, graph);
  _addShinkansenJoins(network, day, graph);
  for (final seat in graph.seats) {
    for (final hop in seat.hops) {
      hop.to.arrivals.putIfAbsent(seat.node, () => hop.to.arrivals.length);
      hop.to.place.into.add((from: seat.place, meters: hop.meters, kmh: hop.kmh));
    }
    for (final seam in seat.seams) {
      seam.to.arrivals.putIfAbsent(seat.node, () => seam.to.arrivals.length);
      seam.to.place.into.add((from: seat.place, meters: seam.meters, kmh: seam.kmh));
    }
  }
  // 넘어온 상태는 나가는 쪽이 정해져 있어 칸으로 온 상태와 섞지 않는다. 칸으로 오는 쪽을 다 센 뒤에 번호를 준다
  for (final seat in graph.seats) {
    for (final jump in {for (final list in seat.jumps.values) ...list}) {
      jump.to.arrivals.putIfAbsent(_jumpFrom(seat), () => jump.to.arrivals.length);
      jump.to.place.into.add((from: seat.place, meters: 0, kmh: railKmh));
    }
  }
  // 옆 역으로 넘어가는 계통의 열차에 탄 상태는 같은 자리의 다른 열차와 갈 수 있는 곳이 달라 따로 센다
  for (final seat in graph.seats) {
    final sides = [...seat.binds, for (final list in seat.jumps.values) for (final jump in list) ?jump.side];
    if (sides.isEmpty) continue;
    for (final side in sides) {
      for (final node in side) {
        for (final other in graph.places[node]?.boards ?? const <_Seat>[]) {
          other.arrivals.putIfAbsent(_boundFrom(null), () => other.arrivals.length);
          for (final hop in other.hops) {
            hop.to.arrivals.putIfAbsent(_boundFrom(node), () => hop.to.arrivals.length);
          }
        }
      }
    }
  }
  for (final seat in graph.seats) {
    seat.slot = graph.slots;
    graph.slots += 1 + seat.arrivals.length;
  }
  for (final (i, place) in places.values.toList().indexed) {
    place
      ..index = i
      ..here = [for (final node in network.stationNodes(place.node)) if (network.changesInside(place.node, node)) ?places[node]]
      ..near = [
        for (final node in network.walksFrom(place.node, day))
          if (places[node] case final far?) (
              place: far,
              meters: _walkMeters(network.walkMinutes(place.node, node)!),
              kind: network.transferKind(place.node, node, day)!,
            ),
      ];
  }
  return graph;
}

/// [_Seat.arrivals]에서 이 자리로부터 넘어온 상태([_Jump])의 열쇠. 노드 ID와 섞이지 않는다.
String _jumpFrom(_Seat seat) => '\u0000${seat.routeId}\u0000${seat.node}';

/// [_Seat.arrivals]에서 옆 역으로 넘어가는 계통의 열차([_Step.bound])로 [node]에서 온 상태의 열쇠. null이면 그 열차에 막 탔다.
String _boundFrom(String? node) => '\u0001${node ?? ''}';

/// 같은 노선의 두 계통이 만나는 노드에서 이어 달리는 칸([_Seat.sameLine])을 단다.
void _addLineJoins(Network network, DateSpan? day, _Graph graph) {
  for (final place in graph.places.values) {
    if (place.boards.length < 2) continue;
    for (final from in place.boards) {
      final line = network.routes[from.routeId]!.lineId;
      for (final onto in place.boards) {
        if (identical(onto, from) || network.routes[onto.routeId]!.lineId != line) continue;
        for (final before in _around(network, from)) {
          for (final hop in onto.hops) {
            if (turnsOnLine(network, a: from.routeId, before: before, node: place.node, b: onto.routeId, after: hop.to.node, day: day)) continue;
            (from.sameLine[before] ??= []).add(hop);
          }
        }
      }
    }
  }
}

/// 계통에서 [seat]의 이웃 노드.
Set<String> _around(Network network, _Seat seat) => {
      for (final hop in network.hops(seat.routeId))
        if (hop.a == seat.node) hop.b else if (hop.b == seat.node) hop.a,
    };

/// 그날 운행계통 이음([_Seat.joins])을 단다. 그날 다녔는지 확실한 것만 센다(범위 날짜에 걸친 판은 후보 차례를 바꾸지 않는다). 모든 날의
/// 망(null)이면 확실히 다닌 날이 있는 판이다.
void _addServiceJoins(Network network, DateSpan? day, _Graph graph) {
  final sides = <(String, String, String), Set<String>?>{};
  Set<String>? sideOf(NetServicePart part) =>
      sides.putIfAbsent((part.routeId, part.from, part.to), () => serviceSide(network, part, day));
  bool runs(NetServicePart part, String node) => sideOf(part)?.contains(node) ?? true;
  for (final service in network.data.services) {
    final joins = <(_Seat, String, _Hop), List<NetPeriod>>{};
    final jumps = <(_Seat, NetServicePart, _Seat, NetServicePart), List<({NetServiceEdition edition, NetPeriod period})>>{};
    for (final edition in service.editions) {
      if (day != null && !stateOfPeriod(day, edition.period).possible) continue;
      for (final (p, q) in serviceJoints(service, edition)) {
        if (p.routeId == q.routeId) continue;
        final a = graph.seatAt(p.to, p.routeId);
        final b = graph.seatAt(q.from, q.routeId);
        if (a == null || b == null) continue;
        // 적힌 차례로만 다니는 판은 거꾸로 이어 달리지 않는다
        final both = !edition.isForward;
        if (p.to != q.from) {
          (jumps[(a, p, b, q)] ??= []).add((edition: edition, period: edition.period));
          if (both) (jumps[(b, q, a, p)] ??= []).add((edition: edition, period: edition.period));
          continue;
        }
        for (final (from, part, onto, next) in [(a, p, b, q), if (both) (b, q, a, p)]) {
          final hops = [for (final hop in onto.hops) if (runs(next, hop.to.node)) hop];
          for (final node in _around(network, from).where((node) => runs(part, node))) {
            for (final hop in hops) {
              (joins[(from, node, hop)] ??= []).add(edition.period);
            }
          }
        }
      }
    }
    for (final MapEntry(key: (from, node, hop), value: periods) in joins.entries) {
      if (surelyCovered(day, periods)) (from.joins[node] ??= {}).add(hop);
    }
    for (final MapEntry(key: (from, part, to, next), value: found) in jumps.entries) {
      if (!surelyCovered(day, [for (final one in found) one.period])) continue;
      final onward = {for (final hop in to.hops) if (runs(next, hop.to.node)) hop.to.node};
      final far = !network.sameStation(from.node, to.node);
      // 넘어가는 부분의 반대쪽 끝
      if ((far, sideOf(part)) case (true, final side?)) {
        final end = part.from == from.node ? part.to : part.from;
        if (graph.seatAt(end, part.routeId) case final seat? when found.every((one) => one.edition.halts(end))) seat.binds.add(side);
      }
      final jump = (
        to: to,
        hops: onward,
        own: far ? sideOf(part) : null,
        side: far ? sideOf(next) : null,
        boards: found.every((one) => one.edition.halts(from.node)),
        alights: found.every((one) => one.edition.halts(to.node)),
      );
      void add(String came) {
        final kept = from.jumps[came] ??= [];
        final same = kept.indexWhere((one) => identical(one.to, to));
        if (same < 0) {
          kept.add(jump);
        } else {
          // 두 계통이 같은 이음을 쓰면 한쪽이라도 서는 역이면 선다
          final one = kept[same];
          kept[same] = (
            to: to,
            hops: {...one.hops, ...onward},
            own: one.own == null || jump.own == null ? null : {...one.own!, ...jump.own!},
            side: one.side == null || jump.side == null ? null : {...one.side!, ...jump.side!},
            boards: one.boards || jump.boards,
            alights: one.alights || jump.alights,
          );
        }
      }

      for (final node in _around(network, from).where((node) => runs(part, node))) {
        add(node);
      }
      // 같은 역이면 두 노드 모두 출발 자리라 넘어가며 탈 까닭이 없다
      if (jump.boards && far) add('');
    }
  }
}

/// 그날 두 新幹線이 한 줄로 이어지는 자리([shinkansenJoinsOn])를 이음([_Seat.joins])으로 단다.
void _addShinkansenJoins(Network network, DateSpan? day, _Graph graph) {
  for (final (:node, :from, :to) in shinkansenJoinsOn(network, day)) {
    final onto = [for (final route in network.routesOfLine(to)) ...?graph.seatAt(node, route)?.hops];
    for (final seat in [for (final route in network.routesOfLine(from)) ?graph.seatAt(node, route)]) {
      for (final hop in seat.hops) {
        (seat.joins[hop.to.node] ??= {}).addAll(onto);
      }
    }
  }
}

/// 이관 이음 칸 (§2.3)을 단다. 사슬 관용으로 그날 지나는 옛 계통 R의 이웃한 두 칸이 노드 X에서 만나고 그날 두 칸의 주인이
/// 다르면, 앞 칸 주인의 계통 A에서 뒤 칸 주인의 계통 B로 X에서 환승 무게 없이 이어 달린다. e2를 실제로 타고 나갈 때만이다.
void _addSeams(
  Network network,
  DateSpan day,
  int Function(String route, String edge) staleOf,
  _Seat Function(String route, String node) seatOf,
) {
  final seen = <String>{};
  final shinkansen = network.data.shinkansenLines;
  bool runs(Usable state) => state.ridable || _suspendedOn(state);
  for (final route in network.routes.values) {
    final at = <String, List<RouteHop>>{};
    for (final hop in network.hops(route.id)) {
      if (!runs(network.edgeUsable(route.id, hop.edge, day))) continue;
      (at[hop.a] ??= []).add(hop);
      (at[hop.b] ??= []).add(hop);
    }
    for (final MapEntry(key: x, value: hops) in at.entries) {
      if (hops.length < 2) continue;
      for (final h1 in hops) {
        for (final h2 in hops) {
          if (h1.edge == h2.edge) continue;
          final o1 = network.ownerOn(h1.edge, day, lineId: route.lineId);
          final o2 = network.ownerOn(h2.edge, day, lineId: route.lineId);
          if (o1 == null || o2 == null || o1 == o2) continue;
          // 앞날의 사슬로 과거에 소급하지 않는다: 두 칸 모두 R의 노선이 그날 가졌거나 그 전에 넘겨준 칸이어야 한다 (N1)
          bool handed(String edge) =>
              network.ownerOn(edge, day, lineId: route.lineId) == route.lineId ||
              network.attrsOf(edge, route.lineId).any((attr) => stateOfPeriod(day, attr.period) == PeriodState.after);
          if (!handed(h1.edge) || !handed(h2.edge)) continue;
          final y = h2.a == x ? h2.b : h2.a;
          final info = _seamDate(network, h1.edge, h2.edge, route.lineId, day);
          for (final a in network.routesOfEdge(h1.edge)) {
            if (network.routes[a]!.lineId != o1 || !runs(network.edgeOwned(a, h1.edge, day))) continue;
            for (final b in network.routesOfEdge(h2.edge)) {
              if (network.routes[b]!.lineId != o2) continue;
              final state = network.edgeOwned(b, h2.edge, day);
              if (!runs(state)) continue;
              if (network.hasOneWay(b) && !network.passable(b, h2.edge, x, y, day)) continue;
              if (!seen.add('$x\u0000$a\u0000$b\u0000$y')) continue;
              seatOf(a, x).seams.add((
                to: seatOf(b, y),
                edge: h2.edge,
                meters: network.edges[h2.edge]!.meters,
                kmh: _kmhOf(network, o2, h2.edge),
                stale: staleOf(b, h2.edge),
                shink: shinkansen.contains(o2) ? 1 : 0,
                suspended: _suspendedOn(state) ? 1 : 0,
                info: info,
              ));
            }
          }
        }
      }
    }
  }
}

/// 이음매의 이관일 (N3): 두 칸 가운데 R의 노선에서 넘어간 칸의 주인 행 시작. 같은 노선의 회사 행 쪼개짐(国鉄→JR)은
/// 거슬러 올라가 건너뛴다. 둘 다 넘어갔으면 늦은 쪽이다.
SeamInfo _seamDate(Network network, String e1, String e2, String line, DateSpan day) {
  (String, String)? handover(String edge) {
    var current = network.ownerRowOn(edge, day, lineId: line);
    if (current == null || current.lineId == line) return null;
    for (var guard = 0; guard < 64; guard++) {
      final now = current!;
      final previous = network
          .attrsOfEdge(edge)
          .where((row) => row.lineId == now.lineId && row.lineageId == now.lineageId && row.period.toLo == now.period.fromLo && row != now);
      if (previous.isEmpty) break;
      current = previous.first;
    }
    return (current!.period.fromLo, current.period.fromHi);
  }

  final one = handover(e1);
  final two = handover(e2);
  final pick = one == null ? two : (two == null || one.$1.compareTo(two.$1) >= 0 ? one : two);
  return pick == null ? const SeamInfo(null) : SeamInfo.of(pick.$1, pick.$2);
}

// ── 그날 노드 상태 ───────────────────────────────────────────────────────

/// 그날 자리의 정차 판정 (§2.2). 답은 자리에 적어 두어 같은 망의 찾기들이 나눠 쓴다.
final class _Rules {
  _Rules(this.network, this.day);

  final Network network;
  final DateSpan? day;

  /// 출발·도착·도보 환승의 두 끝: 그날 그 계통이 그 노드에 서서 타고 내릴 수 있다.
  bool stands(_Seat seat) => seat.stands ??= network.stopsOn(seat.routeId, seat.node, day);

  /// 정차 행은 그날 기간 안인데 서지 않는다(정차 공백). 그 자리에서는 갈아타지 않는다.
  bool idle(_Seat seat) => seat.idle ??= !stands(seat) && !network.passesOn(seat.routeId, seat.node, day);

  /// 다른 노드로 걸어 갈아타면 두 끝 모두 서야 하고, 같은 노드면 둘 다 정차 공백이 아니어야 한다.
  bool canChange(_Seat a, _Seat b) => !identical(a.place, b.place) ? stands(a) && stands(b) : !idle(a) && !idle(b);

  /// [before]에서 온 열차가 같은 노드에서 다른 노선의 [b]로 서지 않고, 되돌지도 않고 [after] 쪽으로 넘어갈 선로가 있다([runsAcross]).
  bool crosses(_Seat a, _Seat b, {required String before, required String after, required bool dated}) => a.across[(b, before, after, dated)] ??=
      runsAcross(network, a: a.routeId, b: b.routeId, node: a.node, day: day, dated: dated, before: before, after: after);

  /// [previous]에서 와서 이 자리에 서서 내릴 수 있다: 그날 서고, 한 방향 정차가 그 방향의 내림을 막지 않는다.
  /// 경유에서 같은 계통을 다시 탈 때 본다. 경계 판정의 통과 고정과 같은 규칙이다 (DESIGN §6.1).
  bool arrives(_Seat seat, String? previous) =>
      stands(seat) && (previous == null || !_refuses(seat.routeId, seat.node, from: previous, to: seat.node, departing: false));

  /// 이 자리에서 [toward]로 떠나며 탈 수 있다(한 방향 정차가 막지 않는다).
  bool leaves(_Seat seat, String toward) => !_refuses(seat.routeId, seat.node, from: seat.node, to: toward, departing: true);

  bool _refuses(String route, String node, {required String from, required String to, required bool departing}) {
    final row = network.stopDirectionOf(route, node, day);
    if (row == null) return false;
    final a = network.seqAt(route, from, day, near: network.seqAt(route, to, day));
    final b = a == null ? null : network.seqAt(route, to, day, near: a);
    if (a == null || b == null || a == b) return false;
    return row.refuses(a < b ? seqUp : seqDown, departing: departing);
  }
}

// ── 한 망 찾기 ───────────────────────────────────────────────────────────

/// 다른 후보를 넓혀 찾을 때 갈아타기 한 번을 이만큼의 거리로 친다. 1번은 G로 찾으므로 보통 이 값을 보지 않지만, G의 차례로 같은 역을 두 번
/// 지나지 않는 길을 못 찾아 거리의 차례로 다시 찾을 때([_settle])는 1번도 이 값으로 정해진다. 시험을 맞추려고 바꾸지 않는다(DESIGN §6.1).
const _transferMeters = 3000;

/// 다른 역까지 [minutes]분 걷는 환승에 더하는 거리. 걷는 시간([Network.walkMinutes])을 재래선 거리로 바꾼 값이다. G로 찾을 때는
/// [walkWeight]를 곱한다.
int _walkMeters(int minutes) => minutes * railKmh * 1000 ~/ 60;

/// G로 찾을 때의 환승 한 번: [transferMinutes]를 재래선 거리로 바꾼 값이다(10분 = 8.3 km).
const _timedTransferMeters = transferMinutes * railKmh * 1000 ~/ 60;

/// 끝에서 걷기([EndpointWalk])의 무게. 뒤에 탈 열차가 없어 환승의 10분을 더하지 않고 걷는 시간만 친다.
int _endWalkMeters(int far, {required bool timed}) => timed ? far * walkWeight : far;

/// 경로 단위로 누적되는 비교 키 (§2.4). 앞에서부터 사전식으로 본다. 네 칸의 뜻은 찾기 종류마다 다르다([_costOf]).
typedef _Cost = (int, int, int, int);

/// 사전식 비교. 음수면 [a]가 앞이다.
int _order(_Cost a, _Cost b) {
  if (a.$1 != b.$1) return a.$1 < b.$1 ? -1 : 1;
  if (a.$2 != b.$2) return a.$2 < b.$2 ? -1 : 1;
  if (a.$3 != b.$3) return a.$3 < b.$3 ? -1 : 1;
  if (a.$4 != b.$4) return a.$4 < b.$4 ? -1 : 1;
  return 0;
}

bool _better(_Cost cost, _Cost? held) => held == null || _order(cost, held) < 0;

/// 찾기의 비용 종류 (DESIGN §6.1).
enum _CostKind {
  /// 다른 후보: 거리 + 환승. 운행계통 이음은 환승이 아니다.
  alt,

  /// 新幹線 줄기 뿌리: 新幹線 칸 무게 0, 동률은 실제 거리. 라벨마다 `C_alt`를 들고 상한을 넘으면 버린다.
  trunk,

  /// G([estimatedMinutes])가 가장 작은 길: G를 재래선 거리로 바꾼 무게다. 같은 노선의 계통을 이어 달리는 것, 서지 않는 자리, 운행계통 이음은 환승이 아니다.
  /// [_Ask.within]이 있으면 그 안에서, 구조 환승 수마다 따로 찾는다. 빠르지만 환승이 많은 길이 다른 길을 가리지 않는다.
  timed,
}

/// 구조 환승, G를 바꾼 재래선 거리의 상한.
typedef _Within = ({int transfers, int meters});

/// 칸 하나를 [to] 노드 쪽으로 지나는 것. 끝에서 걷기도 하나의 길이다([_walkWay]).
typedef _Way = ({String edge, String to});

/// 역 [from]에서 역 [to]로 끝에서 걷기. 칸 ID와 섞이지 않는 열쇠다.
_Way _walkWay(Network network, String from, String to) => (edge: 'walk ${network.groupOf(from)}', to: network.groupOf(to));

/// 찾기 조건.
final class _Ask {
  const _Ask({
    this.kind = _CostKind.alt,
    this.banned = const {},
    this.bannedWays = const {},
    this.via = const [],
    this.viaChange = const [],
    this.cap,
    this.only,
    this.walk = const {..._joinedWalks, TransferKind.walk},
    this.shinkansen = true,
    this.within,
    this.ends = false,
    this.fixed,
  });

  /// 경유역 원문(노드 ID)을 그 역 묶음의 노드 집합으로 바꾼다.
  factory _Ask.of(Network network, List<String> via, List<bool> viaChange) => via.isEmpty
      ? const _Ask(ends: true)
      : _Ask(
          ends: true,
          via: [for (final node in via) network.stationNodes(node)],
          viaChange: [for (var i = 0; i < via.length; i++) i < viaChange.length && viaChange[i]],
        );

  _Ask copy({_CostKind? kind, Set<String>? banned, Set<_Way>? bannedWays, int? cap, Set<String>? only, Set<TransferKind>? walk, bool? shinkansen, _Within? within, bool? ends, _Ends? fixed}) => _Ask(
        kind: kind ?? this.kind,
        banned: banned ?? this.banned,
        bannedWays: bannedWays ?? this.bannedWays,
        via: via,
        viaChange: viaChange,
        cap: cap ?? this.cap,
        only: only ?? this.only,
        walk: walk ?? this.walk,
        shinkansen: shinkansen ?? this.shinkansen,
        within: within ?? this.within,
        ends: ends ?? this.ends,
        fixed: fixed ?? this.fixed,
      );

  final _CostKind kind;

  /// 뺀 칸.
  final Set<String> banned;

  /// 뺀 칸의 방향.
  final Set<_Way> bannedWays;

  /// 경유 역 묶음의 노드 집합, 차례대로.
  final List<Set<String>> via;

  /// 경유마다 「여기서 환승」.
  final List<bool> viaChange;

  /// trunk·alt 가지치기 상한(`C_alt`).
  final int? cap;

  /// 허용 칸: `칸\u0000계통`. 있으면 이 밖의 칸(이관 이음 칸 포함)은 타지 않는다. 사용자가 경로 그림에서 고른 갈래의 조합을
  /// 검증하는 찾기다(조합 칸 열만 허용, DESIGN §6.1).
  final Set<String>? only;

  /// 다른 역까지 걸어서 갈아탈 수 있는 쌍의 갈래. 비면 걷지 않는다.
  final Set<TransferKind> walk;

  /// 新幹線 칸을 탄다.
  final bool shinkansen;

  /// [_CostKind.timed]의 상한. 넘는 길은 찾지 않는다.
  final _Within? within;

  /// 출발역에서 걸어 나가 타거나, 내린 역에서 도착역까지 걸을 수 있다(걷는 쌍은 [walk]가 거른다).
  final bool ends;

  /// 있으면 두 끝에서 걷는지와 타고 내리는 노드가 이것으로 정해져 있다(조합 검증).
  final _Ends? fixed;
}

/// 걸어가서 탄 노드와 내려서 걷기 시작한 노드. 걷지 않은 끝은 null이다.
typedef _Ends = ({String? entry, String? exit});

/// [Journey.edges]와 짝인 허용 칸 열쇠.
String _onlyKey(String edge, String route) => '$edge\u0000$route';

_Cost _costOf(_CostKind kind, _Tally t) => switch (kind) {
  _CostKind.alt => (t.weighted, t.stale, 0, t.shink),
  // 나란한 두 노선(新潟–上沼垂信号場)을 섞어도 거리가 같으면 한 노선으로 가는 길이 먼저다
  _CostKind.trunk || _CostKind.timed => (t.weighted, t.real, t.stale, t.crossed),
};

/// 찾은 길과 그 비용(찾기 종류의 거리 비용), 지난 운휴·비시즌 칸 수.
typedef _Found = ({Journey journey, int weighted, int real, int suspended});

/// 한 망에서 찾는다. [day]가 null이면 모든 날의 망이다. [allowSuspended]면 운휴·비시즌 칸도 지난다.
_Found? _search(
  Network network,
  String from,
  String to,
  DateSpan? day,
  DateSpan? date, {
  required bool dated,
  bool allowSuspended = false,
  _Ask ask = const _Ask(),
}) {
  final graph = _graphOf(network, day);
  final rules = _Rules(network, day);
  final kind = ask.kind;
  final timed = kind == _CostKind.timed;
  final change = timed ? _timedTransferMeters : _transferMeters;
  // 같은 노드에서 서지 않고 다른 노선으로 지나가는 것(통과 고정)은 구조 환승이 아니다([rankingTransfers]). 날짜 모름이면 경계 판정([judgeBoundaryEarly])처럼
  // 어느 날에도 서지 않은 자리만 통과로 본다. 넘어갈 선로가 있을 때만 지나간다. 이 자리와 같은 노선의 다른 계통은 나가는 쪽까지 보아야 하므로 아래에서 다음 칸과 함께 탄다([_Seat.sameLine])
  bool passes(_Seat seat) => dated ? !rules.stands(seat) : !network.stopsOn(seat.routeId, seat.node, null);
  bool seated(_Seat before, _Seat onto) =>
      identical(before.place, onto.place) &&
      network.routes[before.routeId]!.lineId != network.routes[onto.routeId]!.lineId &&
      (passes(before) || passes(onto));
  final within = timed ? ask.within : null;
  final banned = ask.banned;
  final bannedWays = ask.bannedWays;
  final bypass = NamedTrains.of(network).closedBypasses(from, to, day);
  bool blocked(String edge, _Seat to) =>
      (!ask.shinkansen && to.shinkansen) || banned.contains(edge) || bypass.contains(edge) || (bannedWays.isNotEmpty && bannedWays.contains((edge: edge, to: to.node)));
  final via = ask.via;
  final viaChange = ask.viaChange;
  final cap = kind == _CostKind.trunk || kind == _CostKind.alt ? ask.cap : null;
  final only = ask.only;
  List<_Place> station(String node) => [for (final n in network.stationNodes(node)) ?graph.places[n]];
  final starts = station(from);
  final goal = station(to).toSet();
  // 상한을 넘는 상태는 만들지 않는다. 같은 상태를 상한 안의 다음 상태가 차지한다 (H1). 상한이 비교 키로 재는 값이면
  // 상한 안에 도착할 수 없는 상태도 만들지 않는다
  final onTime = within == null ? null : graph.remaining(goal, timed: true);
  final most = kind == _CostKind.alt ? cap : null;
  final onward = most == null ? null : graph.remaining(goal, timed: false);
  bool reaches(_Place place, _Tally tally) =>
      (cap == null || tally.alt <= cap) &&
      (onTime == null || onTime.within(place, within!.meters - tally.weighted)) &&
      (onward == null || onward.within(place, most! - tally.alt));
  // 출발역·도착역에서 걸어갈 수 있는 역. 거기로 갈아타러 돌아가면 처음부터 걸었을 길이다(神戸三宮→元町→三ノ宮⇢三宮)
  Set<_Place> around(Iterable<_Place> places) => {for (final place in places) for (final far in place.near) if (ask.walk.contains(far.kind)) far.place};
  final nearStart = around(starts);
  final nearGoal = around(goal);
  // 상태 번호: (구조 환승 수, 경유 층, 자리, 막 탔는지 또는 온 쪽). 환승 수는 상한이 있는 찾기만 가른다. 온 쪽은 G로 찾을 때만 가른다: 이어 달릴
  // 수 있는 쪽으로 온 길을, 반대쪽에서 더 싸게 와 거기서 돌아서야 하는 길이 지우지 않는다(大崎→松戸의 日暮里)
  final span = graph.slots;
  final layers = via.length + 1;
  // [own]이면 온 쪽을 어느 찾기에서나 가른다(운행계통 열차에 정해진 상태)
  int state(_Seat seat, int layer, int changes, {String? from, bool own = false}) =>
      (changes * layers + layer) * span + seat.slot + (from == null ? 0 : 1 + (timed || own ? seat.arrivals[from]! : 0));
  bool usable(int suspended) => allowSuspended || suspended == 0;
  // 끝에서 걷기 ([EndpointWalk]). 고른 두 역이 서로 갈아타는 역이면(さっぽろ–札幌) 걷기만 하면 되므로 끝에서 걷는 길을 내지 않는다. 고른 역도 그날
  // 영업해야 한다
  final fixed = ask.fixed;
  final walksEnds = fixed != null ||
      (ask.ends && !starts.any((place) => place.near.any((far) => far.kind != TransferKind.walk && goal.contains(far.place))));
  bool open(_Place place) => place.boards.any((seat) => seat.hops.any((hop) => usable(hop.suspended)) && rules.stands(seat));
  bool walksEnd(_Place station, _Place from, _Place to, TransferKind kind) =>
      ask.walk.contains(kind) && !bannedWays.contains(_walkWay(network, from.node, to.node)) && open(station);
  // 경유 층 오름: 지금 층의 경유 묶음에 들었고, 「여기서 환승」이면 갈아탈(내릴) 때만 오른다
  int up(int layer, _Place place, {required bool changing}) {
    while (layer < via.length && via[layer].contains(place.node) && (changing || !viaChange[layer])) {
      layer++;
    }
    return layer;
  }

  final states = span * layers * ((within?.transfers ?? 0) + 1);
  // 상태마다 지금까지 가장 싼 것. 마지막 하나는 도착역까지 걸어 끝난 상태다
  final best = List<_Step?>.filled(states + 1, null);
  final heap = _Heap();
  // 노드·층·환승 수 → 거기서 먼저 내린 계통. 뒤에 온 자리의 환승은 비용이 같거나 크다. 먼저 내린 계통이 이미 다 내놓은 자리는 다시 보지 않는다
  final left = <int, List<({String route, int alt})>>{};
  void start(_Place place, {_Place? walk, int far = 0}) {
    final layer = up(0, place, changing: true);
    final tally = (weighted: _endWalkMeters(far, timed: timed), real: 0, stale: 0, shink: 0, alt: far, crossed: 0);
    final cost = _costOf(kind, tally);
    if (walk != null && !reaches(place, tally)) return;
    for (final seat in place.boards) {
      if (!seat.hops.any((hop) => usable(hop.suspended)) || !rules.stands(seat)) continue;
      final at = state(seat, layer, 0);
      if (!_better(cost, best[at]?.cost)) continue;
      heap.add(best[at] = _Step(cost, tally, 0, seat, at: at, fresh: true, layer: layer, changes: 0, walk: walk));
    }
  }

  for (final place in starts) {
    if (fixed?.entry == null) start(place);
    if (!walksEnds) continue;
    for (final (place: far, :meters, :kind) in place.near) {
      // 도착역으로 걸어가면 탈 것이 없다
      if (goal.contains(far) || (fixed != null && fixed.entry != far.node) || !walksEnd(place, place, far, kind)) continue;
      start(far, walk: place, far: meters);
    }
  }
  // 바로 앞 역이 한 방향만 서는 역이고, 거기서 떠난 출발역이거나 내리지 못하고 지난 도착역이다. 그 역에서 이리로 오는 칸을 같은 계통으로 탔을 때만이다
  bool turns(_Step step) {
    final last = step.before!;
    final stop = last.seat;
    if (stop.routeId != step.seat.routeId || !rules.stands(stop) || network.stopDirectionOf(stop.routeId, stop.node, day) == null) return false;
    if (last.before == null) return last.walk == null;
    final before = last.before!.seat;
    return !last.fresh && step.layer == via.length && goal.contains(stop.place) && !rules.arrives(stop, before.node);
  }

  // 지금 탄 열차를 [own] 안에서 탔다(그 계통의 열차일 수 있다)
  bool ridesWithin(_Step step, Set<String>? own) {
    if (own == null || step.bound != null) return true;
    for (var at = step; at.edge != null; at = at.before!) {
      final last = at.before!.seat;
      if (!own.contains(last.node)) return false;
      if (last.routeId != step.seat.routeId) return true;
    }
    return true;
  }

  _Step? arrived;
  while (!heap.isEmpty) {
    final step = heap.take();
    if (!identical(best[step.at], step)) continue;
    step.taken = true;
    // 도착역까지 걸어 끝났다
    if (step.at == states) {
      arrived = step;
      break;
    }
    final seat = step.seat;
    final place = seat.place;
    if (fixed?.exit == null && !step.fresh && step.layer == via.length && goal.contains(place) && (step.jump?.alights ?? true) && !(step.jump != null && step.before!.fresh) && rules.arrives(seat, step.before?.seat.node)) {
      arrived = step;
      break;
    }
    final t = step.tally;
    // 출발하거나 경유에서 다시 탄 상태면 떠나는 방향도 한 방향 정차에 막히지 않아야 한다
    final came = step.before;
    final again = step.fresh && came != null && identical(came.seat, seat);
    // 한 방향만 서는 역 때문에 다음 역에서 돌아 탄 자리([turns])
    final turned = again && step.layer == came.layer;
    void go(_Seat to, _Tally tally, int suspended, int layer, {int? onto, SeamInfo? seam, String? edge, bool fresh = false, bool change = false, _Jump? jump, Set<String>? bound}) {
      final changes = within != null && change ? step.changes + 1 : step.changes;
      if ((within != null && changes > within.transfers) || !reaches(to.place, tally)) return;
      final from = jump != null
          ? _jumpFrom(seat)
          : bound != null
              ? _boundFrom(fresh ? null : seat.node)
              : (fresh ? null : seat.node);
      final at = state(to, layer, changes, from: from, own: jump != null || bound != null);
      final held = best[at]?.cost;
      if (held != null && held.$1 < tally.weighted) return;
      final cost = _costOf(kind, tally);
      if (!_better(cost, held)) return;
      // 환승이 더 적으면서 비용도 같거나 적은 길이 이미 있다
      for (var fewer = at - layers * span; fewer >= 0; fewer -= layers * span) {
        if (!_better(cost, best[fewer]?.cost)) return;
      }
      // 탄 자리로 같은 계통을 타고 되돌아오지 않는다. 되돌아온 구간은 길이 0이라 빠지고, 그날 서지 않는 자리에서
      // 갈아탄 것처럼 보이게 된다(1960 佃: 土讃線으로 나갔다 돌아와 徳島線)
      if (!fresh && !turned && (best[state(to, layer, changes)]?.taken ?? false)) return;
      // 다른 계통으로 갈아타면 비용에서 이긴 자리만 정차를 본다
      if (fresh && !identical(to, seat) && !rules.canChange(seat, to)) return;
      heap.add(best[at] = _Step(cost, tally, step.suspended + suspended, to,
          at: at, fresh: fresh, layer: layer, changes: changes, edge: edge, before: step, onto: onto, seam: seam, jump: jump, bound: bound));
    }

    _Tally ride(int meters, int kmh, int stale, int shink) => (
      weighted: t.weighted +
          switch (kind) {
            _CostKind.timed => meters * railKmh ~/ kmh,
            _CostKind.trunk when shink > 0 => 0,
            _ => meters,
          },
      real: t.real + meters,
      stale: t.stale + stale,
      shink: t.shink + shink,
      alt: t.alt + meters,
      crossed: t.crossed,
    );

    // 이 노드에 닿으며 경유 층이 오른 상태(경유역을 막 지남)
    final passed = step.layer > 0 && (step.onto ?? came?.layer) == step.layer - 1;
    for (final hop in seat.hops) {
      if (!usable(hop.suspended) || blocked(hop.edge, hop.to)) continue;
      if (only != null && !only.contains(_onlyKey(hop.edge, seat.routeId))) continue;
      if (step.jump case final jump? when !jump.hops.contains(hop.to.node)) continue;
      if (step.bound case final side? when !side.contains(hop.to.node)) continue;
      if ((again || (step.fresh && came == null)) && !rules.leaves(seat, hop.to.node)) continue;
      // 타고 온 칸을 바로 되짚기는 막 지난 경유역에서만 된다. 그 계통이 끝나는 막다른 곳이면 열차가 돌아 나가 무게가 없고, 계통 가운데면 내려서
      // 반대 방향을 다시 타는 것이라 환승 무게가 붙는다. 경유가 아닌 곳에서 되짚으면 되돌 수 없는 갈림목을 끝 역까지 갔다 와서 환승 없이 넘어가게 된다
      // (西調布→調布→京王多摩川을 相模原線만으로). 그래야 닫힌 계통에서 경유역까지 갔다 무게 없이
      // 되돌아오는 길이 반대쪽으로 도는 길을 이기지 않는다
      final back = hop.edge == step.edge;
      if (back && !passed) continue;
      final turn = back && seat.hops.length > 1;
      final rode = ride(hop.meters, hop.kmh, hop.stale, hop.shink);
      go(
        hop.to,
        turn
            ? (
                weighted: rode.weighted + change,
                real: rode.real,
                stale: rode.stale,
                shink: rode.shink,
                alt: rode.alt + _transferMeters,
                crossed: rode.crossed,
              )
            : rode,
        hop.suspended,
        up(step.layer, hop.to.place, changing: false),
        edge: hop.edge,
        change: turn,
        bound: step.bound,
      );
    }
    // 두 노드가 다른 운행계통 이음: 그 열차가 온 쪽에서 왔으면 내리지 않고 옆 노드의 계통으로 넘어간다. 나가는 쪽은 넘어간 자리에서 [_Jump.hops]만이다
    if (step.jump == null) {
      for (final jump in seat.jumps[step.fresh ? '' : came!.seat.node] ?? const <_Jump>[]) {
        if (rules.idle(seat) || rules.idle(jump.to)) continue;
        if (!ridesWithin(step, jump.own)) continue;
        go(jump.to, t, 0, up(step.layer, jump.to.place, changing: false), jump: jump, bound: jump.side);
      }
    }
    // 막 탄 상태에서는 다시 갈아타지 않는다: 길이 0인 구간이 빠지면서 그날 서지 않는 자리에서 출발·환승하는 것처럼 보인다
    if (step.fresh) continue;
    // 넘어온 역에 서지 않는 열차(6号線의 西堀端)에서는 내리지도 갈아타지도 못한다
    if (step.jump case final jump? when !jump.alights) continue;
    // 이관 이음매에서 이어 달린다. 환승 무게 없이 뒤 칸을 실제로 타고 나갈 때만이다
    for (final seam in step.bound == null ? seat.seams : const <_Seam>[]) {
      if (!usable(seam.suspended) || blocked(seam.edge, seam.to)) continue;
      if (only != null && !only.contains(_onlyKey(seam.edge, seam.to.routeId))) continue;
      final onto = graph.seatAt(place.node, seam.to.routeId);
      if (rules.idle(seat) || onto == null || rules.idle(onto)) continue;
      go(
        seam.to,
        ride(seam.meters, seam.kmh, seam.stale, seam.shink),
        seam.suspended,
        up(step.layer, seam.to.place, changing: false),
        onto: step.layer,
        seam: seam.info,
        edge: seam.edge,
      );
    }
    final changed = up(step.layer, place, changing: true);
    // 여기서 내려 도착역까지 걷는다. 출발역으로 돌아와 걷는 것은 처음부터 걸었을 길이다
    if (walksEnds && changed == via.length && nearGoal.contains(place) && !starts.contains(place) && rules.stands(seat)) {
      for (final (place: far, :meters, :kind) in place.near) {
        if (!goal.contains(far) || (fixed != null && fixed.exit != place.node) || !walksEnd(far, place, far, kind)) continue;
        final tally = (
          weighted: t.weighted + _endWalkMeters(meters, timed: timed),
          real: t.real,
          stale: t.stale,
          shink: t.shink,
          alt: t.alt + meters,
          crossed: t.crossed,
        );
        final cost = _costOf(ask.kind, tally);
        if (!reaches(far, tally) || !_better(cost, best[states]?.cost)) continue;
        heap.add(best[states] =
            _Step(cost, tally, step.suspended, seat, at: states, fresh: false, layer: changed, changes: step.changes, before: step, walk: far));
      }
    }
    // 앞 계통에서 뒤 계통의 칸 [hop]까지 이어 달린다. [counted]면 G 말고 다른 비용은 갈아타기로 친다
    void runOn(_Hop hop, {required bool counted, bool crossed = false}) {
      if (!usable(hop.suspended) || blocked(hop.edge, hop.to)) return;
      if (only != null && !only.contains(_onlyKey(hop.edge, hop.to.routeId))) return;
      final onto = graph.seatAt(place.node, hop.to.routeId);
      if (onto == null || !rules.canChange(seat, onto)) return;
      final rode = ride(hop.meters, hop.kmh, hop.stale, hop.shink);
      go(
        hop.to,
        counted
            ? (
                weighted: rode.weighted + (timed ? 0 : change),
                real: rode.real,
                stale: rode.stale,
                shink: rode.shink,
                alt: rode.alt + _transferMeters,
                crossed: rode.crossed + (crossed ? 1 : 0),
              )
            : rode,
        hop.suspended,
        up(changed, hop.to.place, changing: false),
        onto: changed,
        edge: hop.edge,
      );
    }

    // 운행계통 이음과 新幹線의 이음: 그 열차가 온 쪽에서 왔고 가는 쪽으로 나갈 때만이라, 이음매처럼 뒤 칸까지 함께 탄다. 환승 무게가
    // 없다
    for (final hop in seat.joins[came!.seat.node] ?? const <_Hop>{}) {
      runOn(hop, counted: false);
    }
    // 같은 노선의 계통 바꿈: 방향을 바꾸지 않고 나갈 때만 G의 환승이 아니다. 다른 후보를 넓혀 찾는 비용(`C_alt`)은 늘 갈아타기로 친다
    if (timed && step.bound == null) {
      for (final hop in seat.sameLine[came.seat.node] ?? const <_Hop>[]) {
        runOn(hop, counted: true);
      }
    }
    // 경유역에서 「여기서 환승」이면 같은 계통을 그 역에서 다시 탈 수 있다(途中下車). 경유 노드에서만이고,
    // 한 방향 정차가 그 방향 승하차를 막지 않아야 한다(V 판정의 통과 고정과 같은 규칙, DESIGN §6.1)
    final layer = step.layer;
    if (layer < via.length && viaChange[layer] && via[layer].contains(place.node) && rules.arrives(seat, came.seat.node)) {
      go(
        seat,
        (
          weighted: t.weighted + change,
          real: t.real,
          stale: t.stale,
          shink: t.shink,
          alt: t.alt + _transferMeters,
          crossed: t.crossed,
        ),
        0,
        layer + 1,
        fresh: true,
        change: true,
      );
    }
    // 한 방향 열차만 서는 역(長崎 昭和町通은 赤迫 방면만)에 반대쪽에서 가거나 그 역에서 반대쪽으로 떠나는 사람은 다음 역에서 내려 돌아 탄다. 그 역 바로 다음 역에서만이다:
    // 막아 두면 길이 없거나(昭和町通 → 若葉町), 있는 길이 고리를 한 바퀴 돌아(住吉 → 市役所 → 昭和町通) 반대 방향 열차로 온다
    // 옆 역으로 넘어가는 계통(6号線)은 노선에서 갈라지는 역에서 다른 열차와 갈아탄다: 그 계통의 열차로([_Step.bound]), 또는 그 열차에서 내려 노선을 더 간다
    void reboard({Set<String>? bound}) => go(
        seat,
        (
          weighted: t.weighted + change,
          real: t.real,
          stale: t.stale,
          shink: t.shink,
          alt: t.alt + _transferMeters,
          crossed: t.crossed,
        ),
        0,
        step.layer,
        fresh: true,
        change: true,
        bound: bound,
      );
    if (step.edge != null && rules.arrives(seat, came.seat.node)) {
      final side = step.bound;
      if (side != null) {
        if (seat.binds.any((own) => own.containsAll(side)) && seat.hops.any((hop) => !side.contains(hop.to.node))) reboard();
      } else {
        for (final own in seat.binds) {
          if (!own.contains(came.seat.node)) reboard(bound: own);
        }
        if (turns(step)) reboard();
      }
    }
    // 줄기 찾기의 상한은 비용과 다른 값(alt)을 보므로 그 값도 작아야 대신한다
    final before = left[(step.changes * layers + layer) * graph.places.length + place.index] ??= [];
    String? first;
    var many = false;
    for (final b in before) {
      if (cap != null && b.alt > t.alt) continue;
      many = first != null;
      if (many) break;
      first = b.route;
    }
    if (!many && !before.any((b) => b.route == seat.routeId) && rules.stands(seat)) before.add((route: seat.routeId, alt: t.alt));
    // 서지 않고 넘어가는 자리는 앞 계통의 선로에 달려 있어, 먼저 내린 계통이 대신하지 못한다
    void board(_Place at, int far, int onward) {
      for (final to in at.boards) {
        // 먼저 내린 계통이 하나면 그 계통으로 갈아타는 것만 남는다
        if (to.routeId == seat.routeId) continue;
        // 서지 않는 자리에서는 갈아타지 못한다. 선로가 이어져 있으면 앉은 채 넘어가고, 되돌지 않는지는 나가는 쪽까지 보아야 하므로 뒤 칸을 함께 탄다
        if (seated(seat, to)) {
          if (step.jump != null || step.bound != null) continue;
          for (final hop in to.hops) {
            if (rules.crosses(seat, to, before: came.seat.node, after: hop.to.node, dated: dated)) runOn(hop, counted: true, crossed: true);
          }
          continue;
        }
        if (many || (first != null && to.routeId != first)) continue;
        final weighted = t.weighted + change + (timed ? far * walkWeight : far);
        // 이미 더 싸게 탄 자리다
        if (within == null) {
          final held = best[state(to, onward, 0)]?.cost;
          if (held != null && held.$1 < weighted) continue;
        }
        go(
          to,
          (
            weighted: weighted,
            real: t.real,
            stale: t.stale,
            shink: t.shink,
            alt: t.alt + _transferMeters + far,
            crossed: t.crossed,
          ),
          0,
          onward,
          fresh: true,
          change: true,
        );
      }
    }

    // 같은 역의 다른 계통으로 갈아탄다. 도착역에서는 갈아타지 않는다: 그 역에 서지 않고 지나는 열차(急行, 개업 전의 新幹線)에서 무게 없이
    // 갈아탄 자리가 막 탄 자리로 남아, 그 노선으로 제대로 오는 길까지 막는다
    if (changed < via.length || !goal.contains(place)) {
      for (final at in place.here) {
        board(at, 0, changed);
      }
    }
    for (final (place: far, :meters, :kind) in place.near) {
      if (!ask.walk.contains(kind)) continue;
      // 걸어 들어간 역이 다음 경유역이면 거기서 타므로 경유를 지난 것이다
      final onward = up(changed, far, changing: true);
      // 도착역으로 걸어 들어가지도 않는다: 걷기만 한 구간은 기록할 것이 없고, 위와 같은 까닭으로 제대로 오는 길을 막는다
      if (onward == via.length && (goal.contains(far) || nearGoal.contains(place))) continue;
      if (layer == 0 && nearStart.contains(far)) continue;
      board(far, meters, onward);
    }
  }
  final last = arrived;
  if (last == null) return null;
  final walked = last.at == states;
  final journey = _journeyOf(network, walked ? last.before! : last, day, date, dated: dated, via: viaChange, exit: walked ? last.walk : null, cost: last.tally.alt);
  return journey == null ? null : (journey: journey, weighted: last.tally.weighted, real: last.tally.real, suspended: last.suspended);
}

/// 길 위 한 자리: 노드, 계통, 경유 층, 이 자리로 온 칸(칸을 타지 않았으면 null), 이 자리에서 시작한 이음매.
typedef _Mark = ({String node, String route, int layer, String? edge, SeamInfo? seam});

/// 되짚어 구간을 만든다 (DESIGN §6.1).
///
/// - 계통이 바뀌거나 칸을 타지 않고 같은 계통을 다시 탄 자리(경유 다시 타기)에서 끊는다.
/// - 칸을 타고 경유 층이 오른 자리(경유를 지나감)에서도 끊는다. 그 노드는 앞 구간의 끝이자 뒤 구간의 처음이다.
/// - 이음 칸으로 온 상태는 뒤 계통 구간이 이음매에서 시작한다.
/// - 닫힌 계통은 길의 칸과 같은 칸을 펼치는 방향을 구간에 싣는다. 어느 방향도 맞지 않으면 그 길은 버린다(null).
Journey? _journeyOf(
  Network network,
  _Step arrived,
  DateSpan? day,
  DateSpan? date, {
  required bool dated,
  required List<bool> via,
  required int cost,
  _Place? exit,
}) {
  final marks = <_Mark>[];
  _Place? entry;
  for (_Step? at = arrived; at != null; at = at.before) {
    if (at.before == null) entry = at.walk;
    marks.add((node: at.seat.node, route: at.seat.routeId, layer: at.layer, edge: at.edge, seam: null));
    if (at.onto case final onto?) marks.add((node: at.before!.seat.node, route: at.seat.routeId, layer: onto, edge: null, seam: at.seam));
  }
  final ordered = marks.reversed.toList();
  final resolver = RouteResolver(network);
  final on = date ?? day;
  final legs = <JourneyLeg>[];
  final legEdges = <List<String>>[];
  final seams = <SeamInfo?>[];
  final splits = <({int boundary, bool change, bool turned})>[];
  ({bool change, bool turned})? pending;
  var start = 0;
  bool close(int end) {
    final first = ordered[start];
    final a = first.node;
    final b = ordered[end].node;
    final edges = [for (var k = start + 1; k <= end; k++) ?ordered[k].edge];
    if (a == b || edges.isEmpty) return true;
    final direction = _directionOf(network, resolver, first.route, a, b, edges, on);
    if (direction == '') return false;
    final walked = resolver.record(first.route, a, b, date: on, direction: direction);
    if (!walked.saved && walked.status != ResolveStatus.needsInput) return false;
    if (legs.isNotEmpty) {
      seams.add(first.seam);
      // 경유가 노선(계통)이 바뀌는 자리와 같으면 쪼갬이 아니다. 그 경계의 판정·기본값 그대로다 (DESIGN §6.1)
      if (pending != null && legs.last.routeId == first.route) {
        splits.add((boundary: legs.length - 1, change: pending!.change, turned: pending!.turned));
      }
    }
    pending = null;
    legs.add(
      JourneyLeg(
        lineId: network.routes[first.route]!.lineId,
        routeId: first.route,
        from: a,
        to: b,
        meters: walked.meters ?? 0,
        direction: direction,
      ),
    );
    legEdges.add(edges);
    return true;
  }

  for (var at = 1; at <= ordered.length; at++) {
    if (at < ordered.length) {
      final mark = ordered[at];
      final previous = ordered[at - 1];
      if (mark.route == previous.route && mark.edge != null && mark.layer == previous.layer) continue;
      if (mark.route == previous.route && mark.layer != previous.layer) {
        if (mark.edge != null) {
          // 경유를 타고 지나감: 그 노드까지가 앞 구간이고 그 노드에서 뒤 구간이 시작한다
          if (!close(at)) return null;
          pending = (change: via[previous.layer], turned: false);
          start = at;
          continue;
        }
        // 경유에서 같은 계통을 다시 탐
        if (!close(at - 1)) return null;
        pending = (change: via[previous.layer], turned: false);
        start = at;
        continue;
      }
      if (mark.route == previous.route && mark.edge == null && mark.seam == null) {
        // 같은 계통의 다른 열차로 갈아탐(돌아 타기·갈라지는 역의 갈아타기). 경유에서 「여기서 환승」을 켠 것과 같은 쪼갬이다
        if (!close(at - 1)) return null;
        pending = (change: true, turned: true);
        start = at;
        continue;
      }
    }
    if (!close(at - 1)) return null;
    start = at;
  }
  if (legs.isEmpty) return null;
  EndpointWalk? walkBetween(_Place? station, String rail) => station == null
      ? null
      : EndpointWalk(nodeId: station.node, minutes: network.walkMinutes(station.node, rail)!, kind: network.transferKind(station.node, rail, day)!);
  return Journey(
    legs,
    day: day,
    dated: dated,
    seams: seams.any((seam) => seam != null) ? seams : const [],
    viaSplits: [
      for (final (:boundary, :change, :turned) in splits)
        ViaSplit(
          boundary,
          change: change,
          turned: turned,
          glue: _glues(resolver, legs[boundary], legs[boundary + 1], legEdges[boundary], legEdges[boundary + 1], on),
        ),
    ],
    cost: cost,
    edges: legEdges,
    entry: walkBetween(entry, legs.first.from),
    exit: walkBetween(exit, legs.last.to),
  );
}

/// 닫힌 계통 구간의 방향: 짧은 쪽(방향 없이 펼친 것)부터 두 방향을 차례로 펼쳐 길의 칸과 같은 것. 닫히지 않은 계통은 null,
/// 맞는 방향이 없으면 빈 문자열이다.
String? _directionOf(Network network, RouteResolver resolver, String route, String a, String b, List<String> edges, DateSpan? on) {
  if (!network.routes[route]!.closed) return null;
  for (final direction in const [null, seqUp, seqDown]) {
    final walked = resolver.record(route, a, b, date: on, direction: direction);
    if (walked.saved && _sameEdges(walked.edges, edges)) return walked.direction;
  }
  return '';
}

bool _sameEdges(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// 경유 쪼갬의 두 구간을 「내림」을 끄면 한 구간으로 붙일 수 있는가 (DESIGN §6.1). 같은 계통·같은 방향이고, 붙인 구간을 다시
/// 펼친 칸이 두 구간 칸의 이음과 같아야 한다. 되짚기·고리 긴 쪽처럼 맞지 않으면 붙이지 않는다.
bool _glues(RouteResolver resolver, JourneyLeg a, JourneyLeg b, List<String> edgesA, List<String> edgesB, DateSpan? on) {
  if (a.routeId != b.routeId || a.direction != b.direction || a.from == b.to) return false;
  final walked = resolver.record(a.routeId, a.from, b.to, date: on, direction: a.direction);
  return walked.saved && _sameEdges(walked.edges, [...edgesA, ...edgesB]);
}

/// 그날 망의 이관 이음 칸 목록(이음 노드, 앞 계통, 뒤 계통, 이관일 꼴). 시험 전용이다: 이음매 전수를 본다. 앱은 부르지 않는다.
List<({String node, String fromRoute, String toRoute, String? raw})> debugJourneySeams(Network network, DateSpan day) => [
  for (final seat in _graphOf(network, day).seats)
    for (final seam in seat.seams) (node: seat.node, fromRoute: seat.routeId, toRoute: seam.to.routeId, raw: seam.info.raw),
];
