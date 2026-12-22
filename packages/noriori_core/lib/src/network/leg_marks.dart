import '../date/date_rules.dart';
import '../date/date_span.dart';
import 'journey_boundary.dart';
import 'journey_finder.dart';
import 'leg_line.dart';
import 'network.dart';
import 'network_data.dart';
import 'route_marks.dart';
import 'route_resolver.dart';
import 'service_splitter.dart';

// 경로 구간의 표시(이름·색·기호·꼴)와 겹치는 구간의 운행 계통 고르기 (v1.1.0-service-display.md §2~§4, v1.1.0-candidate-display.md §6).
// 후보 타일·그림·상세·기록 편집이 모두 [legMarks] 하나만 쓴다. 저장값(법적 노선 구간·경계 짝)은 바꾸지 않는다.
//
// 구간마다 보이는 계통의 차례:
// 1. 사용자가 고른 계통(구간에 저장, 그 계통이 그 구간을 덮을 때만).
// 2. 운행 계통 이음(S)·경유 쪼갬(V)으로 이어진 구간 전체를 덮는 넓지 않은 계통이 정확히 하나면 그 계통(자동). 경계의 「내려서 환승」
//    토글과 상관없다(2026-12-22 결정). 구간의 법적 노선 자체도 그 구간을 덮는 기본 계통으로 센다: 한 노선 구간만 덮는
//    계통(東北新幹線 福島→仙台의 秋田新幹線)으로 이름이 바뀌지 않는다. 법적 노선과 이름이 같은 계통(大阪環状線 등)은 그 노선
//    자체로 본다.
// 3. 법적 노선(그날 표시 노선). 그날 계통 자료가 없으면 여기로 온다(표식 없음).
// 색·기호는 보이는 이름과 같은 것의 것이다: 계통 이름이면 그 계통 행, 법적 노선 이름이면 그 노선 행(이름이 같은 계통은 그 노선으로
// 봄)만 본다. 구간 전체를 덮는 기호가 하나일 때만 배지이고, 배지가 정해지면 칩·띠 색도 배지 색이다(사용자 결정 2026-12-22).
// 노선을 덮는 다른 계통의 기호를 노선 이름에 붙이지 않는다(東海道本線에 JS, 東北本線에 JA·JK).
// 색·기호 자료는 팩 스키마 6의 두 표를 store가 읽어 넘긴 [RouteMarks]다. 계통이 구간을 덮는지는 칸 단위로 본다(계통 판의 부분을
// 그날 펼친 칸이 구간의 칸을 모두 품음).
//
// 정차 조건(2026-12-22): 선로를 덮는 것만으로는 그 계통을 탔다고 할 수 없다. 계통을 권하거나 이름으로 붙이는 「탄 구간」의
// 탄 역과 내린 역에 그날 그 계통이 서야 한다(五反田→恵比寿에 五反田를 지나치는 埼京線·湘南新宿ライン을 내지 않음). 탄 구간은
// 계통이 이어 달리는 구간 묶음이고, 그 양 끝 가운데 「내려서 환승함」이 꺼진 경계(같은 열차로 직통)는 지나가기만 하면 된다.
// 묶음 안 경계는 S·V 이음이라 지나가기만 하면 된다(이름은 토글과 무관하다는 v1.1.0-candidate-display.md §9-2와 같음). 정차역 목록이 없는 판은 모든 역에
// 선다고 본다([NetServiceEdition.halts], 수는 [servicesWithoutStops]).

/// 법적 노선과 이름이 같은 계통을 찾는다. 계통이 지나는 노선 가운데 이름(한 언어, 보통 ja)이 같은 것이다.
Map<String, String> sameNamedServices(
  Network network, {
  required String? Function(String serviceId) serviceName,
  required String? Function(String lineId) lineName,
}) {
  final out = <String, String>{};
  for (final service in network.data.services) {
    final name = serviceName(service.id);
    if (name == null) continue;
    for (final part in service.parts) {
      final line = network.routes[part.routeId]?.lineId;
      if (line != null && lineName(line) == name) {
        out[service.id] = line;
        break;
      }
    }
  }
  return out;
}

/// 구간이 어디서 보이는 계통을 얻었나.
enum LegMarkSource {
  /// 사용자가 고른 계통.
  picked,

  /// 이어진 구간 전체를 덮는 계통이 정확히 하나라 자동으로 정함.
  auto,

  /// 법적 노선.
  legal,
}

/// 구간 하나의 화면 표시.
final class LegMark {
  const LegMark({
    required this.run,
    required this.source,
    required this.lineId,
    required this.shownLineId,
    this.serviceId,
    this.code,
    this.shape,
    this.color,
    this.legalCode,
    this.legalShape,
    this.legalColor,
    this.options = const [],
  });

  /// 표시 묶음 번호. 같은 번호의 이웃 구간은 이름 하나로 보인다(직통 줄·고른 계통 묶음). 법적 노선 구간은 구간마다 다르다.
  final int run;
  final LegMarkSource source;

  /// 보이는 계통(고른 것 또는 자동). 법적 노선이면 null이다.
  final String? serviceId;

  /// 저장 노선(「기록 노선」 작은 글).
  final String lineId;

  /// 그날 표시 노선(법적 노선 이름·색의 열쇠).
  final String shownLineId;

  /// 정해진 기호·꼴. 보이는 이름의 것이고, 하나로 정해지지 않으면 null(칩만).
  final String? code;
  final String? shape;

  /// 칩·띠 색(0xRRGGBB): 배지 행 색 > 보이는 계통 색 > 법적 노선 색. 없으면 null(중립 색).
  final int? color;

  /// 법적 노선 이름으로 보일 때의 기호·꼴·색. 계통이 갈리는 갈래(경로 그림)가 쓴다.
  final String? legalCode;
  final String? legalShape;
  final int? legalColor;

  /// 이 구간에서 고를 수 있는 운행 계통(넓지 않고, 법적 노선과 이름이 같지 않은 계통). ID 차례다.
  final List<String> options;

  /// 상세의 구간 줄을 눌러 계통을 고를 수 있다. 자동 직통 줄은 고를 것이 없다.
  bool get pickable => options.isNotEmpty && source != LegMarkSource.auto;
}

/// 구간마다 화면 표시를 정한다 (v1.1.0-service-display.md §4). [calls]는 경계 판정(길이 = 구간 수 − 1), [alighted]는 경계마다 지금의
/// 「내려서 환승」(없으면 처음 값), [picks]는 구간마다 사용자가 고른 계통(없거나 짧으면 고르지 않음), [day]는 계통 판·행을 고를
/// 날이다(없으면 [Journey.day]). [sameNamed]는 법적 노선과 이름이 같은 계통(계통 → 노선, [sameNamedServices])이다.
List<LegMark> legMarks(
  Network network,
  Journey journey,
  List<BoundaryCall> calls, {
  List<bool>? alighted,
  List<String?> picks = const [],
  DateSpan? day,
  RouteMarks? marks,
  Map<String, String> sameNamed = const {},
}) {
  final on = day ?? journey.day;
  final rows = marks ?? RouteMarks.empty;
  final at = on?.hi;
  final legs = journey.legs;
  final cover = _Cover.of(network, on);
  final legEdges = [for (var i = 0; i < legs.length; i++) _edgesOf(network, journey, i)];
  final covers = [for (var i = 0; i < legs.length; i++) cover.covering(legs[i].routeId, legEdges[i], rows)];
  bool joins(int b) => b < calls.length && (calls[b].kind == BoundaryKind.service || calls[b].kind == BoundaryKind.via);
  bool alightAt(int b) => alighted != null && b < alighted.length ? alighted[b] : (b < calls.length && calls[b].defaultAlighted);
  // 고를 수 있는 계통: 덮고, 이 구간에서 고르면 묶일 범위의 두 끝에 선다
  final options = [
    for (var i = 0; i < legs.length; i++)
      [
        for (final s in covers[i])
          if (sameNamed[s] != legs[i].lineId &&
              (_boards(network, journey, cover, s, _reachOf(network, journey, joins, cover, s, i, picks), alightAt) ||
                  _boards(network, journey, cover, s, (i, i), alightAt)))
            s,
      ]..sort(),
  ];
  // 고른 계통: 그 계통이 그 구간을 덮고, 그 구간이 든 고른 묶음의 두 끝에 설 때만 산다(판이 바뀌어 없어진 계통은 고르지 않은 것)
  final raw = [for (var i = 0; i < legs.length; i++) i < picks.length ? picks[i] : null];
  final picked = [
    for (var i = 0; i < legs.length; i++)
      () {
        final s = raw[i];
        if (s == null || !cover.covers(s, legs[i].routeId, legEdges[i])) return null;
        var lo = i;
        var hi = i;
        while (lo > 0 && raw[lo - 1] == s && joins(lo - 1) && !alightAt(lo - 1)) {
          lo--;
        }
        while (hi + 1 < legs.length && raw[hi + 1] == s && joins(hi) && !alightAt(hi)) {
          hi++;
        }
        return _boards(network, journey, cover, s, (lo, hi), alightAt) ? s : null;
      }(),
  ];
  final run = List.filled(legs.length, 0);
  final shown = List<String?>.filled(legs.length, null);
  final source = List.filled(legs.length, LegMarkSource.legal);
  var next = 0;
  var i = 0;
  while (i < legs.length) {
    if (picked[i] != null) {
      // 고른 계통 묶음: 같은 계통을 이음(S·V)으로 이어 탔고 그 경계에서 내리지 않았다
      var k = i;
      while (k + 1 < legs.length && picked[k + 1] == picked[i] && joins(k) && !alightAt(k)) {
        k++;
      }
      for (var j = i; j <= k; j++) {
        run[j] = next;
        shown[j] = picked[i];
        source[j] = LegMarkSource.picked;
      }
      next++;
      i = k + 1;
      continue;
    }
    // 자동: 고르지 않은 구간이 이음(S·V)으로 이어진 묶음 전체를 덮는 계통(법적 노선 자체 포함)이 정확히 하나
    var k = i;
    while (k + 1 < legs.length && picked[k + 1] == null && joins(k)) {
      k++;
    }
    Set<String>? common;
    for (var j = i; j <= k; j++) {
      final line = legs[j].lineId;
      final own = {...covers[j]};
      // 법적 노선 자체가 기본 계통이다. 이름이 같은 계통이 덮으면 그 계통이 노선을 대신한다
      if (!own.any((s) => sameNamed[s] == line)) own.add('\u0000$line');
      common = common == null ? own : common.intersection(own);
    }
    // 계통은 묶음의 두 끝(탄 역·내린 역)에 서야 한다. 법적 노선 자체는 늘 선다
    final (lo, hi) = (i, k);
    common!.removeWhere((s) => !s.startsWith('\u0000') && !_boards(network, journey, cover, s, (lo, hi), alightAt));
    final only = common.length == 1 && !common.single.startsWith('\u0000') ? common.single : null;
    if (only != null) {
      for (var j = i; j <= k; j++) {
        run[j] = next;
        shown[j] = only;
        source[j] = LegMarkSource.auto;
      }
      next++;
    } else {
      for (var j = i; j <= k; j++) {
        run[j] = next++;
      }
    }
    i = k + 1;
  }
  final resolver = RouteResolver(network);
  return [
    for (var j = 0; j < legs.length; j++)
      () {
        final leg = legs[j];
        final shownLine = legLineOf(
                network, resolver.record(leg.routeId, leg.from, leg.to, date: journey.dated ? on : null, direction: leg.direction),
                leg.routeId, journey.dated ? on : null)
            .shown;
        final lineRows = rows.lineOver(shownLine, routeId: leg.routeId, from: leg.from, to: leg.to, day: at);
        final lineColor = lineRows.length == 1 ? lineRows.single.color : rows.line(shownLine, day: at)?.color;
        // 법적 노선 자신의 기호: 노선 행과, 이름이 같아 노선 자체로 보는 계통 행
        final own = rows.badgeOver(
            lineId: shownLine,
            serviceIds: [for (final s in covers[j]) if (sameNamed[s] == leg.lineId || sameNamed[s] == shownLine) s],
            routeId: leg.routeId,
            from: leg.from,
            to: leg.to,
            day: at);
        final ownColor = own?.color ?? lineColor;
        final service = shown[j];
        if (service != null) {
          final badge = rows.badgeOver(serviceIds: [service], routeId: leg.routeId, from: leg.from, to: leg.to, day: at);
          return LegMark(
            run: run[j],
            source: source[j],
            serviceId: service,
            lineId: leg.lineId,
            shownLineId: shownLine,
            code: badge?.code,
            shape: badge?.shape,
            color: badge?.color ??
                rows.serviceColorOver(service, routeId: leg.routeId, from: leg.from, to: leg.to, day: at) ??
                lineColor,
            legalCode: own?.code,
            legalShape: own?.shape,
            legalColor: ownColor,
            options: options[j],
          );
        }
        return LegMark(
          run: run[j],
          source: LegMarkSource.legal,
          lineId: leg.lineId,
          shownLineId: shownLine,
          code: own?.code,
          shape: own?.shape,
          color: ownColor,
          legalCode: own?.code,
          legalShape: own?.shape,
          legalColor: ownColor,
          options: options[j],
        );
      }(),
  ];
}

/// 겹치는 구간에서 고를 수 있는 계통 하나 (v1.1.0-candidate-display.md §6.2).
final class ServiceOption {
  const ServiceOption({
    required this.serviceId,
    required this.first,
    required this.last,
    required this.passes,
    required this.reachFrom,
    required this.reachTo,
  });

  final String serviceId;

  /// 그날 판의 계통 전체 양 끝 노드.
  final String first;
  final String last;

  /// 이 구간 가운데서 그 계통 열차가 서지 않는 역 수.
  final int passes;

  /// 이 계통을 고르면 함께 묶일 구간 범위(양 끝 포함). 이웃까지 달리지 않으면 둘 다 고른 구간이다.
  final int reachFrom;
  final int reachTo;
}

/// 구간 [leg]에서 고를 수 있는 계통과 그 범위. 차례: 이웃 구간까지 이어짐(넓은 범위 먼저) → 서지 않는 역 적음 → 계통 ID.
/// 같은 순위의 이름 차례는 화면이 이름으로 안정 정렬한다.
List<ServiceOption> serviceOptions(
  Network network,
  Journey journey,
  List<BoundaryCall> calls, {
  required int leg,
  List<String?> picks = const [],
  required List<bool> alighted,
  Set<int> touched = const {},
  DateSpan? day,
  RouteMarks? marks,
  Map<String, String> sameNamed = const {},
}) {
  final on = day ?? journey.day;
  final cover = _Cover.of(network, on);
  final edges = _edgesOf(network, journey, leg);
  final mine = journey.legs[leg];
  bool alightAt(int b) => b < alighted.length ? alighted[b] : (b < calls.length && calls[b].defaultAlighted);
  final options = [
    for (final s in cover.covering(mine.routeId, edges, marks ?? RouteMarks.empty))
      if (sameNamed[s] != mine.lineId)
        if (_fit(network, journey, cover, s, leg, _reach(network, journey, calls, cover, s, leg, picks, alighted, touched), alightAt)
            case final reach?)
        () {
          final (lo, hi) = reach;
          final stops = cover.stops(s);
          return ServiceOption(
            serviceId: s,
            first: stops.isEmpty ? mine.from : stops.first.node,
            last: stops.isEmpty ? mine.to : stops.last.node,
            passes: cover.passes(s, mine.routeId, edges),
            reachFrom: lo,
            reachTo: hi,
          );
        }(),
  ];
  options.sort((a, b) {
    final wide = (b.reachTo - b.reachFrom) - (a.reachTo - a.reachFrom);
    if (wide != 0) return wide;
    if (a.passes != b.passes) return a.passes - b.passes;
    return a.serviceId.compareTo(b.serviceId);
  });
  return options;
}

/// 계통 고르기의 결과.
final class ServicePick {
  const ServicePick({required this.picks, required this.boundaries, required this.also});

  /// 구간마다 고른 계통(새 값). 저장되는 표시용 계통이다.
  final List<String?> picks;

  /// 바뀐 경계: false면 「직통」으로, null이면 처음 값으로 돌린다. 화면은 이것을 사용자가 직접 바꾼 값으로 세지 않는다.
  final Map<int, bool?> boundaries;

  /// 고른 구간 말고 함께 묶인 이웃 구간 범위(양 끝 포함). 알림 문구 「○～○ 구간도 함께」에 쓴다.
  final List<({int from, int to})> also;
}

/// 구간 [leg]의 계통을 [serviceId]로 고른다(null이면 「정하지 않음」). (v1.1.0-candidate-display.md §6.3: 이웃 묶기는 자동 + 알림)
///
/// - 먼저 그 구간이 든 고른 계통 묶음(같은 계통, 사이 경계가 이음이고 지금 직통)을 모두 풀고, 그 사이 경계 가운데 사용자가 직접
///   바꾸지 않은 것([touched] 밖)을 처음 값으로 돌린다. 「정하지 않음」은 여기서 끝난다.
/// - 계통을 고르면 그 구간에 두고, 앞뒤로 다음이 모두 맞는 동안 이웃 구간도 같은 계통으로 묶고 경계를 직통으로 바꾼다:
///   경계가 운행 계통 이음(S) 또는 경유 쪼갬(V), 사용자가 그 경계의 「내려서 환승」을 직접 켜지 않음, 이웃에 고른 계통이 없음,
///   그 계통이 이웃 구간을 덮음.
ServicePick pickLegService(
  Network network,
  Journey journey,
  List<BoundaryCall> calls, {
  required int leg,
  required String? serviceId,
  List<String?> picks = const [],
  required List<bool> alighted,
  Set<int> touched = const {},
  DateSpan? day,
}) {
  final on = day ?? journey.day;
  final cover = _Cover.of(network, on);
  final count = journey.legs.length;
  final out = [for (var i = 0; i < count; i++) i < picks.length ? picks[i] : null];
  final now = [...alighted];
  final boundaries = <int, bool?>{};
  bool joins(int b) => b < calls.length && (calls[b].kind == BoundaryKind.service || calls[b].kind == BoundaryKind.via);
  final held = out[leg];
  if (held != null) {
    var lo = leg;
    var hi = leg;
    while (lo > 0 && out[lo - 1] == held && joins(lo - 1) && !now[lo - 1]) {
      lo--;
    }
    while (hi + 1 < count && out[hi + 1] == held && joins(hi) && !now[hi]) {
      hi++;
    }
    for (var i = lo; i <= hi; i++) {
      out[i] = null;
    }
    for (var b = lo; b < hi; b++) {
      if (touched.contains(b)) continue;
      boundaries[b] = null;
      now[b] = b < calls.length && calls[b].defaultAlighted;
    }
  }
  if (serviceId == null) return ServicePick(picks: out, boundaries: boundaries, also: const []);
  out[leg] = serviceId;
  bool alightAt(int b) => b < now.length ? now[b] : (b < calls.length && calls[b].defaultAlighted);
  final (lo, hi) = _fit(network, journey, cover, serviceId, leg, _reach(network, journey, calls, cover, serviceId, leg, out, now, touched),
          alightAt) ??
      (leg, leg);
  for (var i = lo; i <= hi; i++) {
    out[i] = serviceId;
  }
  for (var b = lo; b < hi; b++) {
    if (now[b]) boundaries[b] = false;
  }
  return ServicePick(
    picks: out,
    boundaries: boundaries,
    also: [
      if (lo < leg) (from: lo, to: leg - 1),
      if (hi > leg) (from: leg + 1, to: hi),
    ],
  );
}

/// 계통 [service]를 구간 [leg]에서 고르면 이웃으로 묶일 범위(양 끝 포함).
(int, int) _reach(Network network, Journey journey, List<BoundaryCall> calls, _Cover cover, String service, int leg,
    List<String?> picks, List<bool> alighted, Set<int> touched) {
  final legs = journey.legs;
  bool joins(int b) =>
      b < calls.length &&
      (calls[b].kind == BoundaryKind.service || calls[b].kind == BoundaryKind.via) &&
      !(touched.contains(b) && b < alighted.length && alighted[b]);
  bool free(int i) => i >= picks.length || picks[i] == null || i == leg;
  bool covered(int i) => cover.covers(service, legs[i].routeId, _edgesOf(network, journey, i));
  var lo = leg;
  var hi = leg;
  while (lo > 0 && joins(lo - 1) && free(lo - 1) && covered(lo - 1)) {
    lo--;
  }
  while (hi + 1 < legs.length && joins(hi) && free(hi + 1) && covered(hi + 1)) {
    hi++;
  }
  return (lo, hi);
}

/// [legMarks]가 구간 [leg]의 고를 거리를 셀 때의 묶일 범위. 사용자가 직접 켠 경계를 모르므로 S·V 이음 전부를 넘는다
/// ([serviceOptions]는 [_reach]로 사용자가 켠 경계에서 멈춘다).
(int, int) _reachOf(
    Network network, Journey journey, bool Function(int b) joins, _Cover cover, String service, int leg, List<String?> picks) {
  final legs = journey.legs;
  bool free(int i) => i >= picks.length || picks[i] == null || i == leg;
  bool covered(int i) => cover.covers(service, legs[i].routeId, _edgesOf(network, journey, i));
  var lo = leg;
  var hi = leg;
  while (lo > 0 && joins(lo - 1) && free(lo - 1) && covered(lo - 1)) {
    lo--;
  }
  while (hi + 1 < legs.length && joins(hi) && free(hi + 1) && covered(hi + 1)) {
    hi++;
  }
  return (lo, hi);
}

/// 계통 [service]를 구간 묶음 [range](양 끝 포함)에서 탔다고 할 수 있는가: 묶음의 탄 역과 내린 역에 그날 그 계통이 선다.
/// 그 끝이 「내려서 환승함」이 꺼진 경계(같은 열차로 직통)면 지나가기만 하면 된다. 경로의 맨 처음·맨 끝은 늘 서야 한다.
bool _boards(Network network, Journey journey, _Cover cover, String service, (int, int) range, bool Function(int b) alightAt) {
  final legs = journey.legs;
  final (lo, hi) = range;
  final boardFree = lo > 0 && !alightAt(lo - 1);
  final alightFree = hi + 1 < legs.length && !alightAt(hi);
  return (boardFree || cover.halts(service, legs[lo].from)) && (alightFree || cover.halts(service, legs[hi].to));
}

/// 계통 [service]를 구간 [leg]에서 고를 때 실제로 묶을 범위. 묶일 범위 [reach] 전체의 두 끝에 서면 그 범위, 아니면 그 구간 하나의
/// 두 끝에 서면 그 구간만, 둘 다 아니면 null(고를 수 없음)이다.
(int, int)? _fit(Network network, Journey journey, _Cover cover, String service, int leg, (int, int) reach, bool Function(int b) alightAt) {
  if (_boards(network, journey, cover, service, reach, alightAt)) return reach;
  if (reach != (leg, leg) && _boards(network, journey, cover, service, (leg, leg), alightAt)) return (leg, leg);
  return null;
}

/// 정차역 목록이 없는 계통 판의 수. 그런 판은 모든 역에 선다고 보고(덮음만으로 판정) 정차 조건이 걸러 내지 못한다.
/// 자료 보강의 크기를 시험이 적어 둔다.
int servicesWithoutStops(Network network) => [
      for (final service in network.data.services)
        for (final edition in service.editions)
          if (edition.stops == null) edition,
    ].length;

/// 구간이 지나는 칸. 후보 경로는 칸 열을 들고, 저장 기록에서 만든 경로는 펼쳐 얻는다.
List<String> _edgesOf(Network network, Journey journey, int i) {
  if (i < journey.edges.length && journey.edges[i].isNotEmpty) return journey.edges[i];
  final leg = journey.legs[i];
  return RouteResolver(network)
      .record(leg.routeId, leg.from, leg.to, date: journey.dated ? journey.day : null, direction: leg.direction)
      .edges;
}

/// 그날 계통마다 덮는 칸(계통·칸)과 정차역. 선로망·날마다 한 번 펼쳐 기억한다.
final class _Cover {
  _Cover(this.network, this.day) : _splitter = ServiceSplitter(network);

  static final _memo = Expando<Map<String, _Cover>>('leg marks cover');

  /// 기억하는 날 수.
  static const _kept = 6;

  static _Cover of(Network network, DateSpan? day) {
    final kept = _memo[network] ??= {};
    final key = day == null ? '' : '${day.lo}\u0000${day.hi}';
    final found = kept.remove(key) ?? _Cover(network, day);
    kept[key] = found;
    // 기록 목록처럼 날이 많이 바뀌어도 펼친 칸을 끝없이 쥐지 않는다
    while (kept.length > _kept) {
      kept.remove(kept.keys.first);
    }
    return found;
  }

  final Network network;
  final DateSpan? day;
  final ServiceSplitter _splitter;
  final _edges = <String, Set<String>>{};
  final _halts = <String, NetServiceEdition?>{};
  final _stops = <String, List<ServiceStop>>{};
  final _byRoute = <String, List<String>>{};
  var _indexed = false;

  /// 그날 판. [NetService.closed]는 고리 계통(山手線·大阪環状線 등)이라는 뜻이지 폐지가 아니다. 다니지 않게 된 계통은 판의 기간으로
  /// 가린다: 날짜가 있으면 그날 판이 없고, 날짜를 모르면(지금 기준) 마지막 판이 끝난 계통이다.
  NetServiceEdition? _edition(String service) => _halts.putIfAbsent(service, () {
        for (final s in network.data.services) {
          if (s.id != service) continue;
          final edition = _splitter.edition(s, day);
          if (edition == null || (day == null && edition.period.ended)) return null;
          return edition;
        }
        return null;
      });

  /// 그날 판이 덮는 `계통\u0000칸`.
  Set<String> _edgesOfService(String service) => _edges.putIfAbsent(service, () {
        final edition = _edition(service);
        if (edition == null) return const {};
        final resolver = RouteResolver(network);
        final out = <String>{};
        for (final part in edition.parts) {
          final loop = network.routes[part.routeId]?.closed == true && part.from == part.to ? seqUp : null;
          var e = resolver.expand(part.routeId, part.from, part.to, date: day, direction: loop);
          if (e.edges.isEmpty && day == null) {
            final last = edition.period.ended ? DateSpan.parse(dayBefore(edition.period.toHi)) : DateSpan.parse('9999-12-30');
            e = resolver.expand(part.routeId, part.from, part.to, date: last, direction: loop);
          }
          for (final edge in e.edges) {
            out.add('${part.routeId}\u0000$edge');
          }
        }
        return out;
      });

  /// 계통 [service]가 구간(계통 [routeId], 칸 [edges])을 통째로 덮는가.
  bool covers(String service, String routeId, List<String> edges) {
    if (edges.isEmpty) return false;
    final set = _edgesOfService(service);
    return edges.every((edge) => set.contains('$routeId\u0000$edge'));
  }

  /// 구간을 통째로 덮는 넓지 않은 계통(ID 차례).
  List<String> covering(String routeId, List<String> edges, RouteMarks marks) {
    if (!_indexed) {
      for (final s in network.data.services) {
        if (_edition(s.id) == null) continue;
        for (final part in _edition(s.id)!.parts) {
          final list = _byRoute[part.routeId] ??= [];
          if (!list.contains(s.id)) list.add(s.id);
        }
      }
      _indexed = true;
    }
    return [
      for (final s in _byRoute[routeId] ?? const <String>[])
        if (!marks.wide(s) && covers(s, routeId, edges)) s,
    ]..sort();
  }

  /// 그날 판이 역 [node](같은 역 묶음의 노드 포함)에 서는가. 그날 판이 없으면 아니다. 정차역 목록이 없는 판은 모든 역에 선다.
  bool halts(String service, String node) {
    final edition = _edition(service);
    if (edition == null) return false;
    if (edition.stops == null) return true;
    return edition.halts(node) || network.stationNodes(node).any(edition.halts);
  }

  List<ServiceStop> stops(String service) => _stops.putIfAbsent(service, () {
        for (final s in network.data.services) {
          if (s.id == service) return _splitter.stops(s, day);
        }
        return const [];
      });

  /// 구간 안쪽(두 끝 빼고)에서 그 계통 열차가 서지 않는 역 수.
  int passes(String service, String routeId, List<String> edges) {
    final edition = _edition(service);
    if (edition == null || edition.stops == null) return 0;
    final nodes = <String>[];
    for (final id in edges) {
      final edge = network.edges[id]!;
      nodes
        ..add(edge.from)
        ..add(edge.to);
    }
    final inner = nodes.toSet();
    // 두 끝은 빼고 센다: 칸 열의 처음·끝 노드
    if (edges.isNotEmpty) {
      final first = network.edges[edges.first]!;
      final last = network.edges[edges.last]!;
      final second = edges.length > 1 ? network.edges[edges[1]]! : null;
      final before = edges.length > 1 ? network.edges[edges[edges.length - 2]]! : null;
      inner
        ..remove(second == null ? first.from : (second.from == first.to || second.to == first.to ? first.from : first.to))
        ..remove(before == null ? last.to : (before.from == last.from || before.to == last.from ? last.to : last.from));
    }
    return inner.where((node) => network.isShown(node) && !edition.halts(node)).length;
  }
}
