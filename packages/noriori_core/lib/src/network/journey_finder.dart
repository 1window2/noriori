import 'dart:collection';

import '../date/date_rules.dart';
import '../date/date_span.dart';
import '../date/period.dart';
import '../records/derived.dart';
import '../records/record.dart';
import 'journey_boundary.dart';
import 'leg_line.dart';
import 'network.dart';
import 'network_data.dart';
import 'route_resolver.dart';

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
  });

  /// 그날 이 구간 모든 칸의 주인 노선(계통의 노선). 날짜가 정해진 흐름은 그날 소속만 쓴다 (v1.1.0 그날 설계 §2.6).
  final String lineId;
  final String routeId;
  final String from;
  final String to;
  final int meters;

  /// 닫힌 계통(고리)에서 길이 도는 방향(`seq_up`·`seq_down`). 닫히지 않은 계통은 null이다. 고리의 긴 쪽을 도는 후보도
  /// 펼치기·경계 판정·이름·저장이 같은 칸을 보게 한다 (v1.1.0 경로 후보 설계 §1.6).
  final String? direction;

  @override
  bool operator ==(Object other) =>
      other is JourneyLeg &&
      other.lineId == lineId &&
      other.routeId == routeId &&
      other.from == from &&
      other.to == to &&
      other.meters == meters &&
      other.direction == direction;

  @override
  int get hashCode => Object.hash(lineId, routeId, from, to, meters, direction);
}

/// 경유역이 한 계통 구간 가운데라 같은 계통을 두 구간으로 쪼갠 경계 (v1.1.0 경로 후보 설계 §2.3·§10-1).
final class ViaSplit {
  const ViaSplit(this.boundary, {required this.glue, required this.change});

  /// 경계 번호(앞 구간 boundary, 뒤 구간 boundary + 1).
  final int boundary;

  /// 「내림」을 끄면 두 구간을 한 구간으로 붙일 수 있다: 같은 계통·같은 방향이고 붙인 구간을 다시 펼친 칸이 두 구간 칸의 이음과 같다.
  /// 길찾기가 노선망을 보고 정한다. 저장·이름 날이 같은 값을 쓴다.
  final bool glue;

  /// 그 경유에서 「여기서 환승」을 켰다. V 경계 스위치의 처음 값이다.
  final bool change;

  @override
  bool operator ==(Object other) => other is ViaSplit && other.boundary == boundary && other.glue == glue && other.change == change;

  @override
  int get hashCode => Object.hash(boundary, glue, change);
}

/// 이관 이음매(같은 옛 노선의 칸이 그날 두 노선으로 나뉜 자리)에서 이어 달린 경계. [raw]는 이관일의 EDTF 꼴이다.
/// 10년·범위처럼 하루·달·해로 말할 수 없으면 null이다(날짜 없이 적음, v1.1.0 그날 설계 §2.3).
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
  });

  final List<JourneyLeg> legs;

  /// 길을 찾은 망의 날. 입력한 날(정규화한 탑승일), 날짜 모름이면 오늘(또는 두 끝이 함께 선 마지막 날),
  /// 기준일 이전 원문이면 기준일, 그래도 길이 없어 모든 날로 넓혔으면 null이다.
  /// 경계 판정(`judgeBoundary`)이 같은 날로 정차·연결을 본다 (v1.1.0 설계 §3.2).
  final DateSpan? day;

  /// [day]가 입력한 날인가. 날짜 모름이면 거짓이다. 그때 [day]는 길을 찾을 망일 뿐이라 경계의 정차는 구조로 본다
  /// (v1.1.0 설계 §13.4).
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

  /// 칸 열 (칸, 노선). 후보를 고른 것을 질의가 바뀌어도 알아보는 열쇠다 (v1.1.0 경로 후보 설계 §3.4).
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
      Object.hash(day, dated, Object.hashAll(legs), Object.hashAll(seams), Object.hashAll(detour), Object.hashAll(viaSplits));
}

/// 끝 역에서 길을 못 찾은 까닭.
enum JourneyMissReason {
  none,

  /// 그날 그 역에 서는 노선이 없다.
  noStop,

  /// 그 역의 노선이 그날 운휴·비시즌이다.
  suspended,
}

/// 길이 없다. 날짜가 있으면 끝 역마다 까닭과, 운휴 칸을 지나면 길이 나오는 노선들을 싣는다 (v1.1.0 그날 설계 §2.5).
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
/// - [weighted]: 그 찾기의 거리 비용(첫 후보·alt는 칸 거리 + 환승, trunk는 新幹線 칸이 0)
/// - [real]: 칸의 실제 거리 합
/// - [stale]: 범위 끝에 자기 노선이 갖지 않는 칸 수
/// - [joins]: 운행계통 이음 수의 음수(많을수록 앞)
/// - [shink]: 新幹線 칸 수
/// - [alt]: 운행계통 이음을 환승으로 세지 않는 비용(`C_alt`)
typedef _Tally = ({int weighted, int real, int stale, int joins, int shink, int alt});

/// 힙의 한 상태. 비교 키는 (비용 네 칸, 노선 표 자리, 계통, 노드, 막 탄 상태, 경유 층)의 전순서다 (그날 설계 §2.4,
/// 경로 후보 설계 §1.2). 가운데 셋은 [_Seat.index]의 차례다.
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
  });

  final _Cost cost;
  final _Tally tally;

  /// 지나온 운휴·비시즌 칸 수. 비교 키가 아니다(운휴를 지나는 찾기의 결과가 운휴 칸을 썼는지 알려고 든다).
  final int suspended;
  final _Seat seat;

  /// 상태 번호(자리·막 탔는지·경유 층).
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

  /// 힙에서 꺼냈다. 비용은 늘기만 하므로 꺼낸 상태는 더 싸지지 않는다.
  bool taken = false;

  int compareTo(_Step other) {
    final by = _order(cost, other.cost);
    if (by != 0) return by;
    if (seat.index != other.seat.index) return seat.index - other.seat.index;
    if (fresh != other.fresh) return fresh ? 1 : -1;
    if (layer != other.layer) return layer - other.layer;
    return changes - other.changes;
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

/// 그날 소속·그날 서는 노드만으로 두 역을 잇는다 (v1.1.0 그날 설계 §2).
///
/// - 하루·범위 날짜: 그날 망. 운휴·비시즌 칸은 지나지 않고, 그 칸 때문에 돌아가면 [Journey.detour]에 적는다.
/// - 날짜 모름: 오늘 망 → 두 끝 역이 함께 선 마지막 날의 망 → 모든 날의 망. 앞의 둘은 운휴 칸도 지난다.
/// - 기준일 이전 원문: 오늘 대신 기준일 망부터 찾는다. 저장은 날짜 모름이다.
///
/// [via]는 차례대로 지날 경유역(역 묶음으로 본다), [viaChange]는 경유마다 「여기서 환승」이다. 켜면 그 역에서 내리거나
/// 갈아타는 길만 찾고, 같은 계통을 그 역에서 다시 타는 것도 환승으로 친다 (v1.1.0 경로 후보 설계 §2.2).
///
/// 가장 싼 길보다 추정 시간([estimatedMinutes])도 구조 환승도 나쁘지 않은 길([_asGood])을 세 곳에서 더 찾는다. 바꿀 때는 모두 한 문([_Lead.offer])을
/// 지나므로 같은 역을 두 번 지나는 길은 1번이 되지 않는다. 밀린 길은 다른 후보로 고를 길에 넣는다([_planFirst]).
/// - 다른 역까지 걸어서 갈아타면 걷지 않는 길([_dryInstead])
/// - 환승이 남아 있으면 운행계통 이음에 환승 무게를 두지 않은 가장 싼 길. 둘 가운데 하나는 더 나아야 한다. 이음은 타고 가는 한 열차라 경계마다
///   3 km를 더하면 짧은 환승 길이 직통을 밀어낸다(千葉→新宿)
/// - 거리도 환승도 못하지 않으면서 더 빠른 길(菊川→西日暮里는 岩本町에서 秋葉原까지 걷는 길). 환승 한 번을 3 km로 치는 비용은 환승의
///   시간보다 가벼워, 이런 길을 두고 갈아타기 많은 길을 고를 때가 있다. 新幹線을 새로 타는 길은 아래의 줄기 규칙만 올린다
///
/// 도보환승([TransferKind.walk])이 든 길은 그날 그것 없이 갈 수 있으면 1번이 아니다. 정기권이나 특별한 표로만 이어지는 두 역이라 대개는 운임을 다시
/// 낸다. 시간과 환승 수를 견주지 않고, 그 쌍이 없는 것처럼 찾은 답이 1번이다. 간접환승만 든 길은 위의 견줌을 그대로 따른다.
///
/// 다만 新幹線 줄기가 앞의 길을 밀고 1번이 될 것인데([_Pick.prefers]) 새 길로 바꾸면 되지 못하면 바꾸지 않는다. 그때 1번은 앞의 길이 아니라
/// 줄기다. 기본 후보와 목록의 첫 후보가 모두 이 답이라 판정은 여기 하나다.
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

/// [planJourney]의 답과, 더 나은 길에 첫 자리를 내준 길들. 목록([JourneyChoiceRun])은 밀린 길을 다시 찾아 주기를 기다리지 않고 받아 쓴다.
/// trunks는 그동안 찾아 둔, 그 길이 1번일 때의 新幹線 줄기([_trunkOf])다.
typedef _First = ({JourneyResult result, List<Journey> pushed, Map<Journey, Journey?> trunks});

_First _planFirst(
  Network network,
  String from,
  String to, {
  DateSpan? date,
  required String today,
  List<String> via = const [],
  List<bool> viaChange = const [],
}) {
  final ask = _Ask.of(network, via, viaChange);
  final any = _settle(network, from, to, date: date, today: today, ask: ask);
  if (any.result case final Journey first when _walksUnjoined(network, first)) {
    final joined = _settle(network, from, to, date: date, today: today, ask: ask.copy(walk: _joinedWalks));
    if (joined.result case final Journey other) {
      final lead = _Lead(network, first)..offer(other);
      final taken = identical(lead.now, other);
      return (result: lead.now, pushed: [if (taken) ...joined.pushed, ...lead.pushed, ...any.pushed], trunks: taken ? const {} : any.trunks);
    }
  }
  return any;
}

/// 1번 자리. 1번을 바꾸는 길은 어느 규칙에서 왔든 [offer]로만 든다. 그래서 1번이 될 수 있는지는 여기 한 곳에서 본다.
final class _Lead {
  _Lead(this.network, this.now);

  final Network network;

  /// 지금 1번.
  Journey now;

  /// 1번 자리를 내준 길들.
  final pushed = <Journey>[];

  /// [other]를 1번으로 올린다. 1번이 될 수 없는 길이면 그대로 둔다: 다른 날의 망에서 찾았거나(없어진 노선이 오늘 걷는 길을 이기지 않게) 같은
  /// 역을 두 번 지난다. [unless]는 자리마다의 까닭이다.
  void offer(Journey other, {bool Function(Journey other)? unless}) {
    if (other.day != now.day || _revisits(network, other) || (unless?.call(other) ?? false)) return;
    pushed.add(now);
    now = other;
  }
}

/// [ask]가 걷게 한 쌍만으로 정한 첫 후보.
_First _settle(Network network, String from, String to, {DateSpan? date, required String today, required _Ask ask}) {
  final met = _Met();
  final trunks = Map<Journey, Journey?>.identity();
  final found = _plan(network, from, to, date: date, today: today, ask: ask.copy(met: met));
  if (found is Journey) {
    _Found? search(_Ask ask) => _searchLike(network, from, to, found, date, ask);
    final lead = _Lead(network, found);
    if (_revisits(network, found)) {
      if (_once(network, ask, search) case final once?) lead.offer(once);
    }

    // 新幹線 줄기가 1번이 될 것인데 새 길이 그것을 막으면 바꾸지 않는다
    void take(Journey other) => lead.offer(other, unless: (other) {
          final trunk = trunks.putIfAbsent(lead.now, () => _trunkOf(network, from, to, lead.now, date, ask));
          return trunk != null && _Pick(network, lead.now).prefers(trunk) && !_Pick(network, other).prefers(trunk);
        });

    if (_walks(network, lead.now)) {
      if (_dryInstead(network, lead.now, ask, search) case final dry?) take(dry);
    }
    // 이음을 한 번도 만나지 않았으면 이음의 무게를 빼도 가장 싼 길이 같다
    if (met.join && rankingTransfers(network, lead.now) > 0) {
      final through = _once(network, ask.copy(kind: _CostKind.alt, cap: lead.now.cost), search);
      if (through != null && _asGood(network, through, lead.now) && !_asGood(network, lead.now, through)) {
        take((_walks(network, through) ? _dryInstead(network, through, ask, search) : null) ?? through);
      }
    }
    // 구조 환승도 거리도 나을 것 없이 늦기만 한 길은 1번에 서지 않는다. 新幹線을 새로 타는 길은 여기서 보지 않는다: 거리와 단축을 보는 줄기
    // 규칙([_Pick.prefers])만 1번으로 올린다
    final beating = ask.copy(
        kind: _CostKind.timed, within: _within(network, lead.now, real: true), shinkansen: _ridesShinkansen(network, lead.now));
    final beats = _once(network, beating, search);
    if (beats != null && _beats(network, beats, lead.now)) {
      take((_walks(network, beats) ? _dryInstead(network, beats, ask, search) : null) ?? beats);
    }
    return (result: lead.now, pushed: lead.pushed, trunks: trunks);
  }
  if (found is JourneyMiss && ask.via.isNotEmpty) {
    // 경유 때문에만 길이 없는지: 경유 없이 같은 날짜 사슬로 한 번 더 본다
    if (_plan(network, from, to, date: date, today: today, ask: const _Ask()) is Journey) {
      final miss = JourneyMiss(from: found.from, to: found.to, suspendedLines: found.suspendedLines, via: true);
      return (result: miss, pushed: const [], trunks: const {});
    }
  }
  return (result: found, pushed: const [], trunks: const {});
}

/// 걷는 길 [walk]가 1번을 내줄, 걷지 않는 길: 추정 시간이 늦지 않고 구조 환승이 많지 않으며 같은 역을 두 번 지나지 않는다. [ask]의 비용으로
/// 가장 싼 길이 그러면 그 길, 아니면 환승이 [walk]보다 많지 않은 가장 빠른 길이다. 없으면 null이다.
Journey? _dryInstead(Network network, Journey walk, _Ask ask, _Found? Function(_Ask ask) search) {
  final within = _within(network, walk);
  for (final kind in [ask.kind, _CostKind.timed]) {
    final dry = _once(network, ask.copy(walk: const {TransferKind.direct}, kind: kind, within: within), search);
    if (dry != null && _asGood(network, dry, walk)) return dry;
  }
  return null;
}

/// [a]가 [b]보다 추정 시간이 늦지 않고 구조 환승이 많지 않다. 이렇지 않은 길로는 첫 후보를 바꾸지 않는다.
bool _asGood(Network network, Journey a, Journey b) =>
    estimatedMinutes(network, a) <= estimatedMinutes(network, b) && rankingTransfers(network, a) <= rankingTransfers(network, b);

/// [a]가 구조 환승·거리에서 [b]에 지지 않고 추정 시간이 짧다. 찾기의 무게는 앉은 채 지나는 이음매처럼 추정 시간과 다르게 세는
/// 자리가 있어, 상한 안에서 찾은 길도 다시 본다.
bool _beats(Network network, Journey a, Journey b) =>
    a.meters <= b.meters &&
    rankingTransfers(network, a) <= rankingTransfers(network, b) &&
    estimatedMinutes(network, a) < estimatedMinutes(network, b);

/// [journey]보다 늦지 않고 환승이 많지 않은 길의 상한. [real]이면 더 멀지도 않다.
_Within _within(Network network, Journey journey, {bool real = false}) => (
      transfers: rankingTransfers(network, journey),
      meters: (estimatedMinutes(network, journey) * railKmh * 1000 / 60).ceil(),
      real: real ? journey.meters : null,
    );

bool _ridesShinkansen(Network network, Journey journey) => journey.legs.any((leg) => network.data.shinkansenLines.contains(leg.lineId));

/// 다른 역까지 걸어서 갈아타는 자리가 있다. 지도가 한 환승역으로 그리는 두 역은 걷는 것이 아니다.
bool _walks(Network network, Journey journey) => _transfersOf(network, journey).any((kind) => kind != TransferKind.direct);

/// 도보환승([TransferKind.walk])으로 갈아타는 자리가 있다.
bool _walksUnjoined(Network network, Journey journey) => _transfersOf(network, journey).contains(TransferKind.walk);

/// 구간 사이마다의 환승 갈래([Network.transferKind]). 길찾기는 자료의 쌍만 걸으므로 갈래가 늘 있다.
Iterable<TransferKind> _transfersOf(Network network, Journey journey) sync* {
  for (var i = 1; i < journey.legs.length; i++) {
    yield network.transferKind(journey.legs[i - 1].to, journey.legs[i].from, journey.day)!;
  }
}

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
      Journey(legs, day: day, dated: dated, seams: seams, detour: lines, viaSplits: viaSplits, cost: cost, edges: edges);
}

/// 운휴 칸까지 지나 찾은 길에서 그날 운휴·비시즌인 칸의 노선들. 노선 표 순서다.
List<String> _suspendedLines(Network network, Journey journey, DateSpan day) {
  final lines = <String>{};
  for (final leg in journey.legs) {
    final edges = RouteResolver(network).record(leg.routeId, leg.from, leg.to, date: day, direction: leg.direction).edges;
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
/// 자리에서 한 칸 달림: 그 계통의 건너편 자리와 거리.
typedef _Hop = ({_Seat to, String edge, int meters, int stale, int shink, int suspended});

/// 이관 이음 칸: (X, A)에서 B로 e2([edge])를 타고 Y로 나간다([to] = (Y, B)). e2가 빠지면 이 이음도 못 쓴다.
typedef _Seam = ({_Seat to, String edge, int meters, int stale, int shink, int suspended, SeamInfo info});

/// 그날 망의 한 자리: 노드에서 그 계통에 타고 있다. 찾기는 상태를 글자 열쇠가 아니라 [index]로 가린다. 한 찾기가 자리를 만 번 넘게
/// 보므로 열쇠를 이어 붙이고 되찾는 일이 찾기 시간의 대부분이었다.
final class _Seat {
  _Seat(this.place, this.routeId, this.rank, this.kmh);

  final _Place place;
  final String routeId;

  /// 노선 표 자리([Network.lineRankOf]).
  final int rank;

  /// 추정 시간의 종별 속도([_kmhOf]).
  final int kmh;

  /// (노선 표 자리, 계통, 노드) 차례의 번호. 비교 키다.
  late final int index;

  /// 그 방향으로 갈 수 있는 칸.
  final hops = <_Hop>[];

  /// 이 자리에서 이어 달릴 이음 칸.
  final seams = <_Seam>[];

  /// 운행계통 이음: 그날 판이 맞는 운행계통의 이웃한 두 부분이 이 노드에서 이 계통과 저 계통을 잇는다 (v1.1.0 경로 후보 설계 §1.2). 타고 온
  /// 이웃 노드 → 그 열차가 이어 달리는 저 계통의 칸. 두 쪽 모두 계통의 부분이 놓인 쪽([serviceSide])이다.
  final joins = <String, Set<_Hop>>{};

  /// 그날 정차 판정의 답([_Rules]). 그날 망의 것이라 찾기끼리 나눠 쓴다.
  bool? stands;
  bool? idle;

  String get node => place.node;
}

/// 그날 계통이 지나는 노드.
final class _Place {
  _Place(this.node);

  final String node;
  late final int index;

  /// 여기서 탈 수 있는(칸이 있는) 자리.
  final boards = <_Seat>[];

  /// 같은 역 묶음의 노드(자신도 든다).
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

  final _remaining = <_Remaining>[];

  /// [goal]까지 남은 거리. 한 질의의 찾기들은 도착이 같아 그 도착의 것만 기억한다.
  _Remaining remaining(Set<_Place> goal, {required bool timed, bool shinkansen = true}) {
    if (_remaining.isNotEmpty && !(_remaining.first.goal.length == goal.length && _remaining.first.goal.containsAll(goal))) _remaining.clear();
    for (final kept in _remaining) {
      if (kept.timed == timed && kept.shinkansen == shinkansen) return kept;
    }
    final made = _Remaining(this, goal, timed: timed, shinkansen: shinkansen);
    _remaining.add(made);
    return made;
  }
}

/// 노드에서 도착까지 남은 거리의 하한. 환승을 거저로 쳐서, 어느 찾기에서도 정말 남은 거리는 이보다 짧지 않다. 상한이 있는 찾기가 상한 안에
/// 도착할 수 없는 상태를 버리는 데 쓴다. 답은 바뀌지 않고 보는 자리만 준다.
final class _Remaining {
  _Remaining(_Graph graph, this.goal, {required this.timed, required this.shinkansen})
      : _places = List.filled(graph.places.length, null),
        _least = List.filled(graph.places.length, _far) {
    for (final place in goal) {
      _reach(place, 0);
    }
  }

  final Set<_Place> goal;

  /// 추정 시간을 바꾼 재래선 거리([_CostKind.timed]의 무게)로 잰다. 아니면 실제 거리이고 걷기도 거저다.
  final bool timed;

  /// 新幹線 칸도 탄다.
  final bool shinkansen;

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
        if (!shinkansen && kmh == shinkansenKmh) continue;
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
      _reach(other, timed ? meters + far : meters);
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

/// 선로망마다 기억할 날 수를 바꾼 값. 작업 isolate는 메모리를 아끼려고 둘만 둔다 (v1.1.0 경로 후보 설계 §3.5).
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
        return _Seat(places[node] ??= _Place(node), route, network.lineRankOf(line), _kmhOf(network, line));
      });

  for (final route in network.routes.keys) {
    final oneWay = network.hasOneWay(route);
    final shink = shinkansen.contains(network.routes[route]!.lineId) ? 1 : 0;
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
        seat.hops.add((to: seatOf(route, to), edge: hop.edge, meters: meters, stale: stale, shink: shink, suspended: suspended));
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
  _addServiceJoins(network, day, graph);
  for (final seat in graph.seats) {
    for (final hop in seat.hops) {
      hop.to.place.into.add((from: seat.place, meters: hop.meters, kmh: hop.to.kmh));
    }
    for (final seam in seat.seams) {
      seam.to.place.into.add((from: seat.place, meters: seam.meters, kmh: seam.to.kmh));
    }
  }
  for (final (i, place) in places.values.toList().indexed) {
    place
      ..index = i
      ..here = [for (final node in network.stationNodes(place.node)) ?places[node]]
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

/// 그날 운행계통 이음([_Seat.joins])을 단다. 그날 다녔는지 확실한 것만 센다(범위 날짜에 걸친 판은 후보 차례를 바꾸지 않는다). 모든 날의
/// 망(null)이면 확실히 다닌 날이 있는 판이다.
void _addServiceJoins(Network network, DateSpan? day, _Graph graph) {
  final sides = <(String, String, String), Set<String>?>{};
  Set<String>? sideOf(NetServicePart part) =>
      sides.putIfAbsent((part.routeId, part.from, part.to), () => serviceSide(network, part, day));
  bool runs(NetServicePart part, String node) => sideOf(part)?.contains(node) ?? true;
  Iterable<String> around(_Seat seat) => [
        for (final hop in network.hops(seat.routeId))
          if (hop.a == seat.node) hop.b else if (hop.b == seat.node) hop.a,
      ];
  for (final service in network.data.services) {
    final joins = <(_Seat, String, _Hop), List<NetPeriod>>{};
    for (final edition in service.editions) {
      if (day != null && !stateOfPeriod(day, edition.period).possible) continue;
      final parts = edition.parts;
      for (var k = 0; k + 1 < parts.length; k++) {
        final p = parts[k];
        final q = parts[k + 1];
        if (p.to != q.from || p.routeId == q.routeId) continue;
        final a = graph.seatAt(p.to, p.routeId);
        final b = graph.seatAt(p.to, q.routeId);
        if (a == null || b == null) continue;
        for (final (from, part, onto, next) in [(a, p, b, q), (b, q, a, p)]) {
          final hops = [for (final hop in onto.hops) if (runs(next, hop.to.node)) hop];
          for (final node in around(from).where((node) => runs(part, node))) {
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

  /// [previous]에서 와서 이 자리에 서서 내릴 수 있다: 그날 서고, 한 방향 정차가 그 방향의 내림을 막지 않는다.
  /// 경유에서 같은 계통을 다시 탈 때 본다. 경계 판정의 통과 고정과 같은 규칙이다 (경로 후보 설계 §10-2).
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

/// 갈아타기 한 번을 이만큼의 거리로 친다. 조금 돌더라도 환승이 적은 길을 고른다. 시험을 맞추려고 바꾸지
/// 않는다(DESIGN §6.1).
const _transferMeters = 3000;

/// 다른 역까지 [minutes]분 걷는 환승에 더하는 거리. 걷는 시간([Network.walkMinutes])을 재래선 거리로 바꾼 값이라, 같은 역에서
/// 갈아타는 길보다 그만큼 짧을 때만 걷는다.
int _walkMeters(int minutes) => minutes * railKmh * 1000 ~/ 60;

/// 추정 시간에 맞춘 新幹線 줄기 찾기([_CostKind.timedTrunk])의 환승 한 번. 추정 시간([estimatedMinutes])의 환승 시간을 재래선 거리로
/// 바꾼 값이다(10분 = 8.3 km).
const _timedTransferMeters = transferMinutes * railKmh * 1000 ~/ 60;

/// 新幹線에 탈 때의 승차 시간([shinkansenBoardMinutes])을 재래선 거리로 바꾼 값.
const _timedBoardMeters = shinkansenBoardMinutes * railKmh * 1000 ~/ 60;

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

/// 찾기의 비용 종류 (v1.1.0 경로 후보 설계 §1.2).
enum _CostKind {
  /// 첫 후보: (거리 + 환승, 묵은 칸, −운행계통 이음, 新幹線 칸). 이음 수는 정확히 같은 비용의 동률만 가른다.
  first,

  /// 다른 후보: 운행계통 이음의 환승 무게만 0. 이음 수 키는 늘 0이다(무게 0인 비용에서 음수 키는 동률 깨기를 흔든다).
  alt,

  /// 新幹線 줄기 뿌리: 新幹線 칸 무게 0, 동률은 실제 거리. 라벨마다 `C_alt`를 들고 상한을 넘으면 버린다.
  trunk,

  /// 1번으로 올릴 수 있는 거리([preferMinMeters] 이상)의 줄기 뿌리: 칸 거리를 종별 속도([_kmhOf])로 재래선 거리에 맞추고(新幹線 1 km는
  /// 재래선 1/4 km), 환승은 [_timedTransferMeters]다. 거리 상한이 없다. 新幹線 무게를 0으로 두면 상한 없이는 거꾸로 돌아가서라도
  /// 新幹線만 탄다(大阪→福井를 東京으로 돈다).
  timedTrunk,

  /// [_Ask.within] 안에서 가장 빠른 길: 추정 시간([estimatedMinutes])을 재래선 거리로 바꾼 무게다. 같은 노선의 계통 바꿈, 서지 않는 자리, 운행계통
  /// 이음은 환승이 아니고, 新幹線에 탈 때 승차 시간이 붙는다. 구조 환승 수마다 따로 찾아, 빠르지만 환승이 많은 길이 다른 길을 가리지 않는다.
  timed,
}

/// 구조 환승, 추정 시간을 바꾼 재래선 거리, 실제 거리(없으면 보지 않음).
typedef _Within = ({int transfers, int meters, int? real});

/// 칸 하나를 [to] 노드 쪽으로 지나는 것.
typedef _Way = ({String edge, String to});

/// 찾기 조건. 기본값이면 경유 없는 첫 후보 찾기다.
final class _Ask {
  const _Ask({
    this.kind = _CostKind.first,
    this.banned = const {},
    this.bannedWays = const {},
    this.via = const [],
    this.viaChange = const [],
    this.cap,
    this.only,
    this.walk = const {..._joinedWalks, TransferKind.walk},
    this.shinkansen = true,
    this.within,
    this.met,
  });

  /// 경유역 원문(노드 ID)을 그 역 묶음의 노드 집합으로 바꾼다.
  factory _Ask.of(Network network, List<String> via, List<bool> viaChange) => via.isEmpty
      ? const _Ask()
      : _Ask(
          via: [for (final node in via) network.stationNodes(node)],
          viaChange: [for (var i = 0; i < via.length; i++) i < viaChange.length && viaChange[i]],
        );

  _Ask copy({_CostKind? kind, Set<String>? banned, Set<_Way>? bannedWays, int? cap, Set<String>? only, Set<TransferKind>? walk, bool? shinkansen, _Within? within, _Met? met}) => _Ask(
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
        met: met,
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
  /// 검증하는 찾기다(조합 칸 열만 허용, v1.1.0-route-tree.md §5.2).
  final Set<String>? only;

  /// 다른 역까지 걸어서 갈아탈 수 있는 쌍의 갈래. 비면 걷지 않는다.
  final Set<TransferKind> walk;

  /// 新幹線 칸을 탄다.
  final bool shinkansen;

  /// [_CostKind.timed]의 상한. 넘는 길은 찾지 않는다.
  final _Within? within;

  /// 찾는 동안 만난 것을 적을 자리. 이 찾기에만 쓰고 [copy]로 물려주지 않는다.
  final _Met? met;
}

/// 찾는 동안 만난 것.
final class _Met {
  /// 운행계통 이음을 탈 수 있는 자리를 지났다.
  bool join = false;
}

/// [Journey.edges]와 짝인 허용 칸 열쇠.
String _onlyKey(String edge, String route) => '$edge\u0000$route';

_Cost _costOf(_CostKind kind, _Tally t) => switch (kind) {
  _CostKind.first => (t.weighted, t.stale, t.joins, t.shink),
  _CostKind.alt => (t.weighted, t.stale, 0, t.shink),
  _CostKind.trunk || _CostKind.timedTrunk || _CostKind.timed => (t.weighted, t.real, t.stale, 0),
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
  final change = timed || kind == _CostKind.timedTrunk ? _timedTransferMeters : _transferMeters;
  bool shink(_Seat seat) => seat.kmh == shinkansenKmh;
  // 앞 자리(없으면 출발)에서 이 자리로 옮겨 탈 때 추정 시간에 붙는 新幹線 승차
  int boarding(_Seat? before, _Seat onto) => timed && shink(onto) && (before == null || !shink(before)) ? _timedBoardMeters : 0;
  // 같은 노드에서 같은 노선의 다른 계통으로 바꾸거나 서지 않고 지나가는 것(통과 고정)은 구조 환승이 아니다([rankingTransfers])
  bool seated(_Seat before, _Seat onto) =>
      identical(before.place, onto.place) &&
      (network.routes[before.routeId]!.lineId == network.routes[onto.routeId]!.lineId || !rules.stands(before) || !rules.stands(onto));
  int changing(_Seat before, _Seat onto) => timed && seated(before, onto) ? 0 : change;
  final within = timed ? ask.within : null;
  final banned = ask.banned;
  final bannedWays = ask.bannedWays;
  bool blocked(String edge, _Seat to) =>
      (!ask.shinkansen && shink(to)) || banned.contains(edge) || (bannedWays.isNotEmpty && bannedWays.contains((edge: edge, to: to.node)));
  final via = ask.via;
  final viaChange = ask.viaChange;
  final cap = kind == _CostKind.trunk || kind == _CostKind.alt ? ask.cap : null;
  final only = ask.only;
  List<_Place> station(String node) => [for (final n in network.stationNodes(node)) ?graph.places[n]];
  final starts = station(from);
  final goal = station(to).toSet();
  // 상한을 넘는 상태는 만들지 않는다. 같은 상태를 상한 안의 다음 상태가 차지한다 (H1). 상한이 비교 키로 재는 값이거나 짧은 길이면
  // 상한 안에 도착할 수 없는 상태도 만들지 않는다
  final onTime = within == null ? null : graph.remaining(goal, timed: true, shinkansen: ask.shinkansen);
  final most = kind == _CostKind.alt ? cap : within?.real;
  final onward = most == null ? null : graph.remaining(goal, timed: false);
  bool reaches(_Place place, _Tally tally) =>
      (cap == null || tally.alt <= cap) &&
      (onTime == null || onTime.within(place, within!.meters - tally.weighted)) &&
      (onward == null || onward.within(place, most! - (cap == null ? tally.real : tally.alt)));
  // 출발역·도착역에서 걸어갈 수 있는 역. 거기로 갈아타러 돌아가면 처음부터 걸었을 길이다(神戸三宮→元町→三ノ宮⇢三宮)
  Set<_Place> around(Iterable<_Place> places) => {for (final place in places) for (final far in place.near) if (ask.walk.contains(far.kind)) far.place};
  final nearStart = around(starts);
  final nearGoal = around(goal);
  // 상태 번호: (구조 환승 수, 경유 층, 자리, 막 탔는지). 환승 수는 상한이 있는 찾기만 가른다
  final span = graph.seats.length * 2;
  final layers = via.length + 1;
  int state(_Seat seat, bool fresh, int layer, int changes) => (changes * layers + layer) * span + seat.index * 2 + (fresh ? 1 : 0);
  bool usable(int suspended) => allowSuspended || suspended == 0;
  // 경유 층 오름: 지금 층의 경유 묶음에 들었고, 「여기서 환승」이면 갈아탈(내릴) 때만 오른다
  int up(int layer, _Place place, {required bool changing}) {
    while (layer < via.length && via[layer].contains(place.node) && (changing || !viaChange[layer])) {
      layer++;
    }
    return layer;
  }

  final states = span * layers * ((within?.transfers ?? 0) + 1);
  // 상태마다 지금까지 가장 싼 것
  final best = List<_Step?>.filled(states, null);
  final heap = _Heap();
  // 노드·층·환승 수 → 거기서 먼저 내린 계통. 뒤에 온 자리의 환승은 비용이 같거나 크다. 먼저 내린 계통이 이미 다 내놓은 자리는 다시 보지 않는다
  final left = <int, List<({String route, int alt})>>{};
  for (final place in starts) {
    final layer = up(0, place, changing: true);
    for (final seat in place.boards) {
      if (!seat.hops.any((hop) => usable(hop.suspended)) || !rules.stands(seat)) continue;
      final at = state(seat, true, layer, 0);
      final tally = (weighted: boarding(null, seat), real: 0, stale: 0, joins: 0, shink: 0, alt: 0);
      heap.add(best[at] = _Step(_costOf(kind, tally), tally, 0, seat, at: at, fresh: true, layer: layer, changes: 0));
    }
  }
  _Step? arrived;
  while (!heap.isEmpty) {
    final step = heap.take();
    if (!identical(best[step.at], step)) continue;
    step.taken = true;
    final seat = step.seat;
    final place = seat.place;
    if (!step.fresh && step.layer == via.length && goal.contains(place) && rules.stands(seat)) {
      arrived = step;
      break;
    }
    final t = step.tally;
    void go(_Seat to, _Tally tally, int suspended, int layer, {int? onto, SeamInfo? seam, String? edge, bool fresh = false, bool change = false}) {
      final changes = within != null && change ? step.changes + 1 : step.changes;
      if ((within != null && changes > within.transfers) || !reaches(to.place, tally)) return;
      final at = state(to, fresh, layer, changes);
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
      if (!fresh && (best[at + 1]?.taken ?? false)) return;
      // 다른 계통으로 갈아타면 비용에서 이긴 자리만 정차를 본다
      if (fresh && !identical(to, seat) && !rules.canChange(seat, to)) return;
      heap.add(best[at] = _Step(cost, tally, step.suspended + suspended, to,
          at: at, fresh: fresh, layer: layer, changes: changes, edge: edge, before: step, onto: onto, seam: seam));
    }

    _Tally ride(_Seat to, int meters, int stale, int shink) => (
      weighted: t.weighted +
          switch (kind) {
            _CostKind.timedTrunk || _CostKind.timed => meters * railKmh ~/ to.kmh,
            _CostKind.trunk when shink > 0 => 0,
            _ => meters,
          },
      real: t.real + meters,
      stale: t.stale + stale,
      joins: t.joins,
      shink: t.shink + shink,
      alt: t.alt + meters,
    );

    // 경유에서 다시 탄 상태면 떠나는 방향도 한 방향 정차에 막히지 않아야 한다
    final came = step.before;
    final again = step.fresh && came != null && identical(came.seat, seat);
    // 이 노드에 닿으며 경유 층이 오른 상태(경유역을 막 지남)
    final passed = step.layer > 0 && (step.onto ?? came?.layer) == step.layer - 1;
    for (final hop in seat.hops) {
      if (!usable(hop.suspended) || blocked(hop.edge, hop.to)) continue;
      if (only != null && !only.contains(_onlyKey(hop.edge, seat.routeId))) continue;
      if (again && !rules.leaves(seat, hop.to.node)) continue;
      // 타고 온 칸을 바로 되짚기: 그 계통이 끝나는 막다른 곳이면 열차가 돌아 나가 무게가 없다. 계통 가운데면 내려서 반대 방향을
      // 다시 타는 것이라 막 지난 경유역에서만 되고 환승 무게가 붙는다. 그래야 닫힌 계통에서 경유역까지 갔다 무게 없이
      // 되돌아오는 길이 반대쪽으로 도는 길을 이기지 않는다
      final turn = hop.edge == step.edge && seat.hops.length > 1;
      if (turn && !passed) continue;
      final rode = ride(hop.to, hop.meters, hop.stale, hop.shink);
      go(
        hop.to,
        turn
            ? (
                weighted: rode.weighted + change,
                real: rode.real,
                stale: rode.stale,
                joins: rode.joins,
                shink: rode.shink,
                alt: rode.alt + _transferMeters,
              )
            : rode,
        hop.suspended,
        up(step.layer, hop.to.place, changing: false),
        edge: hop.edge,
        change: turn,
      );
    }
    // 막 탄 상태에서는 다시 갈아타지 않는다: 길이 0인 구간이 빠지면서 그날 서지 않는 자리에서 출발·환승하는 것처럼 보인다
    if (step.fresh) continue;
    // 이관 이음매에서 이어 달린다. 환승 무게 없이 뒤 칸을 실제로 타고 나갈 때만이다
    for (final seam in seat.seams) {
      if (!usable(seam.suspended) || blocked(seam.edge, seam.to)) continue;
      if (only != null && !only.contains(_onlyKey(seam.edge, seam.to.routeId))) continue;
      final onto = graph.seatAt(place.node, seam.to.routeId);
      if (rules.idle(seat) || onto == null || rules.idle(onto)) continue;
      go(
        seam.to,
        ride(seam.to, seam.meters, seam.stale, seam.shink),
        seam.suspended,
        up(step.layer, seam.to.place, changing: false),
        onto: step.layer,
        seam: seam.info,
        edge: seam.edge,
      );
    }
    final changed = up(step.layer, place, changing: true);
    // 운행계통 이음: 그 계통의 열차가 온 쪽에서 왔고 가는 쪽으로 나갈 때만이라, 이음매처럼 뒤 칸까지 함께 탄다. 다른 후보 찾기(alt·줄기)에서는
    // 환승 무게가 없고, 첫 후보 찾기에서는 무게가 같은 길끼리의 차례만 가른다
    for (final hop in seat.joins[came!.seat.node] ?? const <_Hop>{}) {
      if (!usable(hop.suspended) || blocked(hop.edge, hop.to)) continue;
      if (only != null && !only.contains(_onlyKey(hop.edge, hop.to.routeId))) continue;
      final onto = graph.seatAt(place.node, hop.to.routeId);
      if (onto == null || !rules.canChange(seat, onto)) continue;
      ask.met?.join = true;
      final rode = ride(hop.to, hop.meters, hop.stale, hop.shink);
      final first = kind == _CostKind.first;
      go(
        hop.to,
        (
          weighted: rode.weighted + (first ? change : 0) + boarding(seat, onto),
          real: rode.real,
          stale: rode.stale,
          joins: rode.joins - (first ? 1 : 0),
          shink: rode.shink,
          alt: rode.alt,
        ),
        hop.suspended,
        up(changed, hop.to.place, changing: false),
        onto: changed,
        edge: hop.edge,
      );
    }
    // 경유역에서 「여기서 환승」이면 같은 계통을 그 역에서 다시 탈 수 있다(途中下車). 경유 노드에서만이고,
    // 한 방향 정차가 그 방향 승하차를 막지 않아야 한다(V 판정의 통과 고정과 같은 규칙, 설계 §10-2)
    final layer = step.layer;
    if (layer < via.length && viaChange[layer] && via[layer].contains(place.node) && rules.arrives(seat, came.seat.node)) {
      go(
        seat,
        (
          weighted: t.weighted + change,
          real: t.real,
          stale: t.stale,
          joins: t.joins,
          shink: t.shink,
          alt: t.alt + _transferMeters,
        ),
        0,
        layer + 1,
        fresh: true,
        change: true,
      );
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
    // 추정 시간으로 찾을 때는 앞 계통에 따라 무게가 주는 갈아타기가 있어, 먼저 내린 계통이 대신하지 못한다
    bool cheaper(_Seat to) => timed && (changing(seat, to) == 0 || (shink(seat) && shink(to)));
    if (many && !timed) continue;
    void board(_Place at, int far, int onward) {
      for (final to in at.boards) {
        // 먼저 내린 계통이 하나면 그 계통으로 갈아타는 것만 남는다
        if (to.routeId == seat.routeId) continue;
        if ((many || (first != null && to.routeId != first)) && !cheaper(to)) continue;
        final weighted = t.weighted + changing(seat, to) + boarding(seat, to) + far;
        // 이미 더 싸게 탄 자리다
        if (within == null) {
          final held = best[state(to, true, onward, 0)]?.cost;
          if (held != null && held.$1 < weighted) continue;
        }
        go(
          to,
          (
            weighted: weighted,
            real: t.real,
            stale: t.stale,
            joins: t.joins,
            shink: t.shink,
            alt: t.alt + _transferMeters + far,
          ),
          0,
          onward,
          fresh: true,
          change: changing(seat, to) > 0,
        );
      }
    }

    // 같은 역의 다른 계통으로 갈아탄다
    for (final at in place.here) {
      board(at, 0, changed);
    }
    for (final (place: far, :meters, :kind) in place.near) {
      if (!ask.walk.contains(kind)) continue;
      // 걸어 들어간 역이 다음 경유역이면 거기서 타므로 경유를 지난 것이다
      final onward = up(changed, far, changing: true);
      // 도착역으로 걸어 들어가지 않는다: 걷기만 한 구간은 기록할 것이 없고, 막 탄 자리로 남아 그 노선으로 오는 길까지 막는다
      if (onward == via.length && (goal.contains(far) || nearGoal.contains(place))) continue;
      if (layer == 0 && nearStart.contains(far)) continue;
      board(far, meters, onward);
    }
  }
  if (arrived == null) return null;
  final journey = _journeyOf(network, arrived, day, date, dated: dated, via: viaChange);
  return journey == null ? null : (journey: journey, weighted: arrived.tally.weighted, real: arrived.tally.real, suspended: arrived.suspended);
}

/// 길 위 한 자리: 노드, 계통, 경유 층, 이 자리로 온 칸(칸을 타지 않았으면 null), 이 자리에서 시작한 이음매.
typedef _Mark = ({String node, String route, int layer, String? edge, SeamInfo? seam});

/// 되짚어 구간을 만든다 (v1.1.0 경로 후보 설계 §1.6).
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
}) {
  final marks = <_Mark>[];
  for (_Step? at = arrived; at != null; at = at.before) {
    marks.add((node: at.seat.node, route: at.seat.routeId, layer: at.layer, edge: at.edge, seam: null));
    if (at.onto case final onto?) marks.add((node: at.before!.seat.node, route: at.seat.routeId, layer: onto, edge: null, seam: at.seam));
  }
  final ordered = marks.reversed.toList();
  final resolver = RouteResolver(network);
  final on = date ?? day;
  final legs = <JourneyLeg>[];
  final legEdges = <List<String>>[];
  final seams = <SeamInfo?>[];
  final splits = <({int boundary, bool change})>[];
  ({bool change})? pending;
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
      // 경유가 노선(계통)이 바뀌는 자리와 같으면 쪼갬이 아니다. 그 경계의 판정·기본값 그대로다 (설계 §2.3)
      if (pending != null && legs.last.routeId == first.route) {
        splits.add((boundary: legs.length - 1, change: pending!.change));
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
          pending = (change: via[previous.layer]);
          start = at;
          continue;
        }
        // 경유에서 같은 계통을 다시 탐
        if (!close(at - 1)) return null;
        pending = (change: via[previous.layer]);
        start = at;
        continue;
      }
    }
    if (!close(at - 1)) return null;
    start = at;
  }
  if (legs.isEmpty) return null;
  return Journey(
    legs,
    day: day,
    dated: dated,
    seams: seams.any((seam) => seam != null) ? seams : const [],
    viaSplits: [
      for (final (:boundary, :change) in splits)
        ViaSplit(
          boundary,
          change: change,
          glue: _glues(network, resolver, legs[boundary], legs[boundary + 1], legEdges[boundary], legEdges[boundary + 1], on),
        ),
    ],
    cost: arrived.tally.alt,
    edges: legEdges,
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

/// 경유 쪼갬의 두 구간을 「내림」을 끄면 한 구간으로 붙일 수 있는가 (설계 §2.4·§10-1). 같은 계통·같은 방향이고, 붙인 구간을 다시
/// 펼친 칸이 두 구간 칸의 이음과 같아야 한다. 되짚기·고리 긴 쪽처럼 맞지 않으면 붙이지 않는다.
bool _glues(Network network, RouteResolver resolver, JourneyLeg a, JourneyLeg b, List<String> edgesA, List<String> edgesB, DateSpan? on) {
  if (a.routeId != b.routeId || a.direction != b.direction || a.from == b.to) return false;
  final walked = resolver.record(a.routeId, a.from, b.to, date: on, direction: a.direction);
  return walked.saved && _sameEdges(walked.edges, [...edgesA, ...edgesB]);
}

/// 그날 망의 이관 이음 칸 목록(이음 노드, 앞 계통, 뒤 계통, 이관일 꼴). 시험·점검이 이음매 전수를 본다.
List<({String node, String fromRoute, String toRoute, String? raw})> debugJourneySeams(Network network, DateSpan day) => [
  for (final seat in _graphOf(network, day).seats)
    for (final seam in seat.seams) (node: seat.node, fromRoute: seat.routeId, toRoute: seam.to.routeId, raw: seam.info.raw),
];
