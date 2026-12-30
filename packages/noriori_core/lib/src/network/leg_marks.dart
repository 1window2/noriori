import '../date/date_span.dart';
import '../date/period.dart';
import 'journey_boundary.dart';
import 'journey_finder.dart';
import 'leg_line.dart';
import 'line_emblem.dart';
import 'line_hues.dart';
import 'network.dart';
import 'network_data.dart';
import 'route_marks.dart';
import 'route_resolver.dart';
import 'service_splitter.dart';
import 'shinkansen_joins.dart';

// 경로 구간의 표시(이름·색·기호·꼴)와 겹치는 구간의 운행 계통 고르기 (DESIGN §6.1 「구간 표시」).
// 후보 타일·그림·상세·기록 편집이 모두 [legMarks] 하나만 쓴다. 저장값(법적 노선 구간·경계 짝)은 바꾸지 않는다.
//
// 이름의 차례:
// 1. 사용자가 고른 계통(구간에 저장).
// 2. 탈 수 있는 넓지 않은 계통이 정확히 하나면 그 계통(자동). 구간의 법적 노선도 기본 계통으로 세므로, 한 노선 구간만 덮는 계통
//    (東北新幹線 福島→仙台의 秋田新幹線)으로 이름이 바뀌지 않는다. 법적 노선과 이름이 같은 계통(大阪環状線 등)은 그 노선이다.
//    그날 다른 노선의 일부이던 선로에 그 선로만 다니는 계통이 있으면 그 계통이 선로의 이름이라 법적 노선을 세지 않는다([_Cover.names]).
// 3. 법적 노선(그날 표시 노선). 그날 계통 자료가 없어도 여기다(표식 없음).
//
// 탈 수 있는 계통: 구간의 묶음에 대어 본다. 자동 이름의 묶음은 운행 계통 이음(S)·경유 쪼갬(V)으로 이어진 구간 전부이고, 고를 거리의
// 묶음은 그 구간과, 그 계통이 이어서 덮어 함께 묶일 이웃 구간이다. 두 조건을 함께 만족해야 한다.
// - 덮음: 그날 펼친 판의 부분이 묶음의 칸을 모두 품는다. 칸마다 보므로 계통의 다른 구간이 운휴여도 다닌 구간은 덮는다.
// - 정차: 묶음의 두 끝에 그날 선다(五反田→恵比寿에 埼京線을 내지 않음). 묶음 안 경계와 「내려서 환승함」이 꺼진 끝(같은 열차로
//   직통)은 지나가기만 해도 된다. 정차역 목록이 없는 판은 모든 역에 선다고 본다([NetServiceEdition.halts], 수는 [servicesWithoutStops]).
// 묶음 안 경계의 「내려서 환승함」 스위치는 자동 이름을 바꾸지 않는다.
//
// 확실한 것만 스스로 쓴다: 판의 시작·끝이 범위 날짜인 날의 계통은 고를 거리에만 나온다([ServiceOption.maybe]). 자동 이름·배지·색·
// 경로 후보의 차례는 그날 다닌 것이 확실한 계통([surelyCovered])만 본다. 고른 계통은 확실하지 않아도 이름을 보인다.
// 시트의 고를 거리([serviceOptions])는 누른 구간이 든 묶음을 푼 상태에서 잰다. 이웃 구간에 따로 고른 계통은 풀지 않으므로 그 구간까지는
// 묶지 않는다.
//
// 기호·그림([RouteMarks])은 보이는 이름과 같은 것의 것이다: 계통 이름이면 그 계통 행, 법적 노선 이름이면 그 노선 행만 본다
// (東海道本線에 JS를 달지 않음). 구간 전체를 덮는 기호가 하나일 때만 배지다. 색은 배지와 따로 정한다(docs/rules/line-colour.md):
// 계통 이름이면 계통의 제 색, 제 색이 없거나 법적 노선 이름이면 지나는 칸의 노선 색이다.

/// 법적 노선과 이름이 같은 운행 계통(계통 → 노선).
final class SameNames {
  const SameNames({this.exact = const {}, this.bare = const {}});

  static const none = SameNames();

  /// 이름이 꼭 같은 것(大阪環状線 등). 그 노선 위에서는 노선 자체로 본다.
  final Map<String, String> exact;

  /// 끝의 구간 괄호 「（A–B）」를 떼면 같은 것(吾妻線（高崎–大前） 등). [exact]에 든 것은 넣지 않는다.
  final Map<String, String> bare;
}

final _sectionSuffix = RegExp(r'\s*[（(][^（()）]*[–～][^（()）]*[)）]$');

/// 법적 노선과 이름이 같은 계통을 찾는다. 계통이 지나는 노선 가운데 이름(한 언어, 보통 ja)이 같은 것이다.
SameNames sameNamedServices(
  Network network, {
  required String? Function(String serviceId) serviceName,
  required String? Function(String lineId) lineName,
}) {
  final exact = <String, String>{};
  final bare = <String, String>{};
  for (final service in network.data.services) {
    final name = serviceName(service.id);
    if (name == null) continue;
    final short = name.replaceFirst(_sectionSuffix, '');
    for (final part in service.parts) {
      final line = network.routes[part.routeId]?.lineId;
      if (line == null) continue;
      if (lineName(line) == name) {
        exact[service.id] = line;
        break;
      }
      if (lineName(line) == short) bare[service.id] ??= line;
    }
    if (exact.containsKey(service.id)) bare.remove(service.id);
  }
  return SameNames(exact: exact, bare: bare);
}

/// 구간이 어디서 보이는 계통을 얻었나.
enum LegMarkSource {
  /// 사용자가 고른 계통.
  picked,

  /// 이어진 구간 전체를 덮는 계통이 정확히 하나이거나, 그 선로만의 계통이라 자동으로 정함.
  auto,

  /// 법적 노선.
  legal,
}

/// 구간 안에서 색이 같은 한 토막(타는 차례). 색만이다: 이름·기호·환승의 뜻이 없다.
final class LegStretch {
  const LegStretch({required this.from, required this.to, required this.edges, required this.meters, this.color});

  final String from;
  final String to;

  /// 토막의 칸(타는 차례).
  final List<String> edges;
  final int meters;

  /// `0xRRGGBB`. 없으면 중립 색이다.
  final int? color;

  @override
  String toString() => 'LegStretch($from–$to $meters m #${color?.toRadixString(16)})';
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
    this.emblem,
    this.legalCode,
    this.legalShape,
    this.legalEmblem,
    this.stretches = const [],
    this.whole,
    this.legalStretches = const [],
    this.legalWhole,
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

  /// 기호 그림. 법적 노선 이름이 보이는 구간에는 그 노선 자신의 그림만, 계통의 그림은 그 계통 이름과만 함께 보인다.
  final LineEmblem? emblem;

  /// 띠의 색 토막(타는 차례, 하나 이상). 보이는 계통에 제 색이 있으면 그 색 하나, 아니면 달리는 구간마다 노선 색이다
  /// (docs/rules/line-colour.md). 이름·기호·환승과는 상관이 없다.
  final List<LegStretch> stretches;

  /// 노선 전체에 준 제 색. 띠의 색이 여럿일 때 칩에 쓴다. 계통의 제 색으로 보이는 구간에는 없다.
  final int? whole;

  /// 칩 색(`0xRRGGBB`, [chipHue]). 없으면 null(중립 색). 글자 배지의 바탕도 꼴이 정한 색이 없으면 이 색이다.
  int? get color => chipHue(stretches.hues, whole);

  /// 법적 노선 이름으로 보일 때의 기호·꼴·색. 계통이 갈리는 갈래(경로 그림)가 쓴다.
  final String? legalCode;
  final String? legalShape;
  final LineEmblem? legalEmblem;
  final List<LegStretch> legalStretches;
  final int? legalWhole;

  /// 이 구간에서 고를 수 있는 운행 계통(넓지 않고, 법적 노선과 이름이 같지 않은 계통). ID 차례다.
  final List<String> options;

  /// 상세의 구간 줄을 눌러 계통을 고를 수 있다. 자동 직통 줄은 고를 것이 없다.
  bool get pickable => options.isNotEmpty && source != LegMarkSource.auto;
}

extension LegStretchHues on List<LegStretch> {
  /// 토막의 길이와 색만.
  List<HueSpan> get hues => [for (final s in this) (meters: s.meters, color: s.color)];
}

/// 구간마다 화면 표시를 정한다 (DESIGN §6.1). [calls]는 경계 판정(길이 = 구간 수 − 1), [alighted]는 경계마다 지금의
/// 「내려서 환승」(없으면 처음 값 [defaultAlightedFlags]), [picks]는 구간마다 사용자가 고른 계통(없거나 짧으면 고르지 않음), [day]는 계통 판·행을 고를
/// 날이다(없으면 [Journey.day]). [sameNamed]는 법적 노선과 이름이 같은 계통(계통 → 노선, [sameNamedServices])이다.
List<LegMark> legMarks(
  Network network,
  Journey journey,
  List<BoundaryCall> calls, {
  List<bool>? alighted,
  List<String?> picks = const [],
  DateSpan? day,
  RouteMarks? marks,
  SameNames sameNamed = SameNames.none,
}) {
  final on = day ?? journey.day;
  final rows = marks ?? RouteMarks.empty;
  final at = on?.hi;
  final legs = journey.legs;
  final cover = _Cover.of(network, on);
  final legEdges = [for (var i = 0; i < legs.length; i++) _edgesOf(network, journey, i)];
  final covers = [for (var i = 0; i < legs.length; i++) cover.covering(legs[i].routeId, legEdges[i], rows)];
  final sure = [
    for (var i = 0; i < legs.length; i++)
      [for (final s in covers[i]) if (surelyCovered(on, cover.periods(s, legs[i].routeId, legEdges[i]))) s],
  ];
  final resolver = RouteResolver(network);
  final shownLines = [
    for (final leg in legs)
      legLineOf(
              network,
              resolver.recordLeg(leg, date: journey.dated ? on : null),
              leg.routeId,
              journey.dated ? on : null)
          .shown,
  ];
  // 고른 계통은 그날일 수만 있는 이음도 넘고, 자동 이름은 확실한 이음만 넘는다
  bool joins(int b) => b < calls.length && calls[b].joinable;
  bool joined(int b) => b < calls.length && calls[b].joined;
  late final resting = defaultAlightedFlags(network, journey, calls);
  bool alightAt(int b) => alighted != null && b < alighted.length ? alighted[b] : (b < resting.length && resting[b]);
  // 고를 수 있는 계통: 덮고, 이 구간에서 고르면 묶일 범위의 두 끝에 선다
  final options = [
    for (var i = 0; i < legs.length; i++)
      [
        for (final s in covers[i])
          if (sameNamed.exact[s] != legs[i].lineId)
            if (_reachOf(network, journey, joins, cover, s, i, picks)
                case final reach
                when !_repeatsLine(network, journey, sameNamed, rows, s, i, reach, at) &&
                    _fit(network, journey, cover, s, i, reach, alightAt) != null)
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
        return _boards(network, journey, cover, s, (lo, hi), alightAt, only: i).isNotEmpty ? s : null;
      }(),
  ];
  // 구간마다 그 선로만의 계통(하나뿐이고 두 끝에 설 때). 법적 노선의 자리를 대신한다
  final named = [
    for (var j = 0; j < legs.length; j++)
      switch ([
        for (final s in sure[j])
          if (cover.names(s, legs[j].lineId, shownLines[j], legs[j].routeId, legEdges[j]) &&
              surelyCovered(on, _boards(network, journey, cover, s, (j, j), alightAt)))
            s,
      ]) {
        [final one] => one,
        _ => null,
      },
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
    // 자동: 고르지 않은 구간이 이음(S·V)으로 이어진 묶음 전체를 덮는 계통(법적 노선 자체 포함)이 정확히 하나. 그날 다닌 것이 확실한 계통만 센다
    var k = i;
    while (k + 1 < legs.length && picked[k + 1] == null && joined(k)) {
      k++;
    }
    Set<String>? common;
    for (var j = i; j <= k; j++) {
      final line = legs[j].lineId;
      final own = {...sure[j]};
      // 법적 노선 자체가 기본 계통이다. 이름이 같은 계통이 덮거나 그 선로만의 계통이 있으면 그 계통이 노선을 대신한다
      if (named[j] == null && !own.any((s) => sameNamed.exact[s] == line)) own.add('\u0000$line');
      common = common == null ? own : common.intersection(own);
    }
    // 계통은 묶음의 두 끝(탄 역·내린 역)에 서야 한다. 법적 노선 자체는 늘 선다
    final (lo, hi) = (i, k);
    common!.removeWhere((s) => !s.startsWith('\u0000') && !surelyCovered(on, _boards(network, journey, cover, s, (lo, hi), alightAt)));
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
        if (named[j] case final service?) {
          shown[j] = service;
          source[j] = LegMarkSource.auto;
        }
      }
    }
    i = k + 1;
  }
  return [
    for (var j = 0; j < legs.length; j++)
      () {
        final leg = legs[j];
        final shownLine = shownLines[j];
        final lineStretches = _stretchesOf(network, rows.hues, leg, legEdges[j], at);
        final lineWhole = rows.hues.whole(shownLine, day: at);
        // 법적 노선 자신의 기호: 노선 행과, 이름이 같아 노선 자체로 보는 계통 행
        final own = rows.badgeOver(
            lineId: shownLine,
            serviceIds: [for (final s in sure[j]) if (sameNamed.exact[s] == leg.lineId || sameNamed.exact[s] == shownLine) s],
            routeId: leg.routeId,
            from: leg.from,
            to: leg.to,
            day: at);
        final service = shown[j];
        if (service != null) {
          final badge = rows.badgeOver(serviceIds: [service], routeId: leg.routeId, from: leg.from, to: leg.to, day: at);
          final hue = rows.hues.service(service, day: at);
          return LegMark(
            run: run[j],
            source: source[j],
            serviceId: service,
            lineId: leg.lineId,
            shownLineId: shownLine,
            code: badge?.code,
            shape: badge?.shape,
            emblem: badge?.emblem,
            stretches: hue == null
                ? lineStretches
                : [
                    LegStretch(
                        from: leg.from, to: leg.to, edges: [for (final s in lineStretches) ...s.edges], meters: leg.meters, color: hue),
                  ],
            whole: hue == null ? lineWhole : null,
            legalCode: own?.code,
            legalShape: own?.shape,
            legalEmblem: own?.emblem,
            legalStretches: lineStretches,
            legalWhole: lineWhole,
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
          emblem: own?.emblem,
          stretches: lineStretches,
          whole: lineWhole,
          legalCode: own?.code,
          legalShape: own?.shape,
          legalEmblem: own?.emblem,
          legalStretches: lineStretches,
          legalWhole: lineWhole,
          options: options[j],
        );
      }(),
  ];
}

/// 경계마다 「내려서 환승」의 처음 값 (DESIGN §6.1). 길이는 [calls]와 같다. 저장된 값과 사용자가 바꾼 값은 이보다 앞선다.
///
/// 앉은 채 이어 가는 경계는 꺼짐이다.
/// - 통과 고정, 이관 이음매, 「여기서 환승」을 켜지 않은 경유역.
/// - 그날 한 줄로 이어지는 두 新幹線의 자리([shinkansenJoinsOn])와, 같은 노선을 방향을 바꾸지 않고 이어 달리는 자리([journeyTurnsAt]가 아님).
/// - 한 운행 계통의 열차가 지금까지 이어 탄 구간과 다음 구간을 모두 태우는 경계. 앞에서부터 그런 계통을 좁혀 가다 하나도 남지 않는 경계에서
///   갈아탄 것으로 켜고, 거기서부터 다시 센다(新宿→蒲田는 中央線快速과 京浜東北線이 저마다 잇지만 둘을 다 달리는 열차는 없어 東京에서 켜진다).
///   계통은 그날 다닌 것이 확실하고, 이어 탄 구간을 모두 덮고, 탄 역과 내린 역에 서야 한다([_boards]).
///   직통 띠([NetCorridor])도 같은 조건으로 함께 센다. 띠는 운행 계통 표가 말하지 않는, 선로가 이어진 경계(C)도 넘는다(江坂의 御堂筋線과
///   北大阪急行). 띠는 이 처음 값에만 쓴다: 이름·색·고를 거리·순위([rankingTransfers])는 띠를 보지 않는다.
/// - 경계 판정에 열차가 적혀 있다([BoundaryCall.namedTrain]).
///
/// 앞뒤 구간의 열차가 다르면([BoundaryCall.trainChange]) 계통이나 띠가 두 구간을 모두 덮어도 켜짐이다.
///
/// 나머지(걸어서 환승·직통 불가·방향 전환·근거 없음·띠 없이 선로만 이어짐·그날일 수만 있는 계통)는 켜짐이다.
List<bool> defaultAlightedFlags(Network network, Journey journey, List<BoundaryCall> calls) {
  final legs = journey.legs;
  final day = journey.day;
  final joins = shinkansenJoinsOn(network, day);
  // 하나만 보고 정해지는 경계는 그 값, 이어 탄 계통을 보아야 하는 경계는 null이다
  final flags = <bool?>[
    for (final (b, call) in calls.indexed)
      () {
        if (call.namedTrain != null) return false;
        // 열차를 바꿔 탄 자리는 선로나 띠가 이어져도 갈아탄 것이다(はるか에서 阪和線 보통으로)
        if (call.trainChange) return call.toggle || call.defaultAlighted;
        if (!call.toggle || call.seam != null || call.kind == BoundaryKind.via) return call.defaultAlighted;
        final a = legs[b];
        final c = legs[b + 1];
        if (a.to == c.from) {
          if (joins.contains((node: a.to, from: a.lineId, to: c.lineId))) return false;
          if (a.lineId == c.lineId && call.kind != BoundaryKind.reversal && !journeyTurnsAt(network, journey, b)) return false;
        }
        if (call.byService == Sure.yes) return null;
        return call.kind == BoundaryKind.through && network.data.corridors.isNotEmpty ? null : true;
      }(),
  ];
  if (!flags.contains(null)) return [for (final flag in flags) flag!];
  final cover = _Cover.of(network, day);
  // 선로만 이어진 경계는 띠만 넘는다. 계통은 표가 이어 적은 경계만 넘는다
  bool crosses(String service, int b) => flags[b] == false || calls[b].byService == Sure.yes || cover.isCorridor(service);
  bool rides(String service, int from, int to, {required bool aboard, bool onward = false}) => surelyCovered(
      day, _boards(network, journey, cover, service, (from, to), (b) => b == from - 1 ? !aboard : !onward));
  var lo = 0;
  // 앞 경계를 앉은 채 지나 왔다. 이 묶음의 첫 역에 서지 않아도 된다
  var aboard = false;
  while (lo < legs.length) {
    var services = {
      for (final s in [
        ...cover.covering(legs[lo].routeId, _edgesOf(network, journey, lo), RouteMarks.empty),
        ...cover.corridors(legs[lo].routeId, _edgesOf(network, journey, lo)),
      ])
        if (rides(s, lo, lo, aboard: aboard, onward: true)) s,
    };
    var k = lo;
    int? good;
    int? end;
    while (true) {
      final flag = k < flags.length ? flags[k] : true;
      // 이 구간 끝에서 내릴 수 있는 계통이 남아 있다
      if (flag != false && services.any((s) => rides(s, lo, k, aboard: aboard))) good = k;
      if (flag ?? false) break;
      final next = {for (final s in services) if (crosses(s, k) && rides(s, lo, k + 1, aboard: aboard, onward: true)) s};
      if (next.isEmpty) {
        // 앉은 채 지난 경계인데 그 열차를 계통 표가 말하지 않는다. 뒤 구간부터 새로 센다
        if (flag == false) end = k;
        break;
      }
      services = next;
      k++;
    }
    if (end == null) {
      final open = [for (var b = lo; b <= k && b < flags.length; b++) if (flags[b] == null) b].firstOrNull;
      end = good ?? open ?? k;
    }
    for (var b = lo; b < end; b++) {
      flags[b] ??= false;
    }
    if (end < flags.length) aboard = (flags[end] ??= true) == false;
    lo = end + 1;
  }
  return [for (final flag in flags) flag!];
}

/// 구간의 노선 색 토막. 칸마다 색을 읽고 이웃한 같은 색을 잇는다. 칸을 모르면 색 없는 한 토막이다.
List<LegStretch> _stretchesOf(Network network, LineHues hues, JourneyLeg leg, List<String> edges, String? day) {
  if (edges.isEmpty) return [LegStretch(from: leg.from, to: leg.to, edges: const [], meters: leg.meters)];
  final ordered = _ridden(network, leg.from, edges);
  final hops = {for (final hop in network.hops(leg.routeId)) hop.edge: hop};
  final out = <LegStretch>[];
  var at = leg.from;
  for (final id in ordered) {
    final edge = network.edges[id]!;
    final next = edge.from == at ? edge.to : edge.from;
    final hop = hops[id];
    final seq = hop == null ? null : hues.seqOf(leg.routeId, hop);
    final color = seq == null ? null : hues.cell(leg.routeId, seq, day: day);
    if (out.isNotEmpty && out.last.color == color) {
      final prev = out.removeLast();
      out.add(LegStretch(from: prev.from, to: next, edges: [...prev.edges, id], meters: prev.meters + edge.meters, color: color));
    } else {
      out.add(LegStretch(from: at, to: next, edges: [id], meters: edge.meters, color: color));
    }
    at = next;
  }
  return out;
}

/// 겹치는 구간에서 고를 수 있는 계통 하나 (DESIGN §6.1).
final class ServiceOption {
  const ServiceOption({
    required this.serviceId,
    required this.first,
    required this.last,
    required this.passes,
    required this.reachFrom,
    required this.reachTo,
    this.maybe = false,
    this.unsettled = false,
    this.color,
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

  /// 그날 다녔는지 자료가 확실히 말하지 않는다(판의 시작·끝이 범위 날짜).
  final bool maybe;

  /// 화면이 「운행 시기 불확실」을 함께 적는다. [maybe]여도, 지금도 다니고 시작의 하한이 없는 판을 민영화 뒤이자 그 경로의 선로가 지금 꼴이 된 뒤에
  /// 탔으면 적지 않는다: 자료가 시작을 말하지 않을 뿐 다니지 않았다고 볼 까닭이 없다. 자동 이름·배지·색은 [maybe]만 본다.
  final bool unsettled;

  /// 칩 색(`0xRRGGBB`): 계통의 제 색, 없으면 구간의 노선 색.
  final int? color;
}

/// 국철이 나뉜 날. 이 앞의 운행 계통은 지금과 다르게 짜였을 수 있다.
const _jrStart = '1987-04-01';

/// 확실하지 않은 계통 [service]에 「운행 시기 불확실」을 적는가([ServiceOption.unsettled]). [periods]는 탄 구간을 태울 수 있는 판의 기간이다.
bool _unsettled(_Cover cover, String service, List<NetPeriod> periods, DateSpan? day) =>
    day == null ||
    !cover.editions(service).any((edition) =>
        edition.period.startUnknown &&
        !edition.period.ended &&
        periods.contains(edition.period) &&
        later(later(_jrStart, cover.settledFrom(edition)), day.lo) == day.lo);

/// 계통 [service]를 골라도 법적 노선과 달라지는 것이 없는가: 구간 괄호를 뗀 이름이 같고, 묶일 구간 [reach]가 모두 그 노선이고,
/// 계통의 색·기호가 없거나 노선과 같다. 그런 계통은 고를 거리에서 뺀다.
bool _repeatsLine(Network network, Journey journey, SameNames names, RouteMarks marks, String service, int leg, (int, int) reach, String? day) {
  final line = names.bare[service];
  if (line == null) return false;
  final (lo, hi) = reach;
  if ([for (var i = lo; i <= hi; i++) journey.legs[i].lineId].any((id) => id != line)) return false;
  final mine = journey.legs[leg];
  final own = marks.serviceOver(service, routeId: mine.routeId, from: mine.from, to: mine.to, day: day);
  final legal = marks.lineOver(line, routeId: mine.routeId, from: mine.from, to: mine.to, day: day);
  if (own.any((row) => row.hasMark && !legal.any((l) => l.markKey == row.markKey))) return false;
  final hue = marks.hues.service(service, day: day);
  return hue == null ||
      _stretchesOf(network, marks.hues, mine, _edgesOf(network, journey, leg), day).any((stretch) => stretch.color == hue);
}

/// 구간 [leg]의 고른 묶음(같은 계통, 사이 경계가 이음이고 지금 직통)을 푼 상태: 구간마다 고른 계통, 경계마다 지금의 「내려서 환승」, 바뀐 경계.
/// 그 사이 경계 가운데 사용자가 직접 바꾸지 않은 것([touched] 밖)은 묶기 전 값([resting])으로 돌아간다.
///
/// 계통을 바꿔 고르면 먼저 이렇게 풀고 묶는다([pickLegService]). 고를 거리([serviceOptions])도 푼 상태에서 재야 시트에 적은 범위와
/// 고른 뒤의 범위가 같고, 고른 뒤 서지 않는 역이 될 계통을 권하지 않는다.
({List<String?> picks, List<bool> alighted, Map<int, bool?> boundaries}) _released(
    Network network, Journey journey, List<BoundaryCall> calls, int leg, List<String?> picks, List<bool> alighted, Set<int> touched, List<bool>? resting) {
  final count = journey.legs.length;
  late final initial = defaultAlightedFlags(network, journey, calls);
  bool byDefault(int b) => resting != null && b < resting.length ? resting[b] : b < initial.length && initial[b];
  final out = [for (var i = 0; i < count; i++) i < picks.length ? picks[i] : null];
  final now = [for (var b = 0; b < count - 1; b++) b < alighted.length ? alighted[b] : byDefault(b)];
  final boundaries = <int, bool?>{};
  bool bound(int b) => b < calls.length && calls[b].joinable && !now[b];
  final held = out[leg];
  if (held != null) {
    var lo = leg;
    var hi = leg;
    while (lo > 0 && out[lo - 1] == held && bound(lo - 1)) {
      lo--;
    }
    while (hi + 1 < count && out[hi + 1] == held && bound(hi)) {
      hi++;
    }
    out.fillRange(lo, hi + 1, null);
    for (var b = lo; b < hi; b++) {
      if (touched.contains(b)) continue;
      boundaries[b] = null;
      now[b] = byDefault(b);
    }
  }
  return (picks: out, alighted: now, boundaries: boundaries);
}

/// 구간 [leg]에서 고를 수 있는 계통과 그 범위. 이미 고른 묶음은 풀고 센다([_released]). 지금 고른 계통이 푼 상태에서 맞지 않으면
/// 지금 상태로 재어 넣는다: 고른 것이 시트에 없으면 풀 수도 없다. [resting]은 고른 계통이 없을 때의 경계 값(저장된 기록의 값 등)이고
/// 없으면 처음 값이다. 차례: 이웃 구간까지 이어짐(넓은 범위 먼저) → 서지 않는 역 적음 → 계통 ID.
/// 같은 순위의 이름 차례는 화면이 이름으로 안정 정렬한다.
List<ServiceOption> serviceOptions(
  Network network,
  Journey journey,
  List<BoundaryCall> calls, {
  required int leg,
  List<String?> picks = const [],
  required List<bool> alighted,
  List<bool>? resting,
  Set<int> touched = const {},
  DateSpan? day,
  RouteMarks? marks,
  SameNames sameNamed = SameNames.none,
}) {
  final on = day ?? journey.day;
  final cover = _Cover.of(network, on);
  final edges = _edgesOf(network, journey, leg);
  final mine = journey.legs[leg];
  final hues = (marks ?? RouteMarks.empty).hues;
  final lineHue = chipHue(_stretchesOf(network, hues, mine, edges, on?.hi).hues, hues.whole(mine.lineId, day: on?.hi));
  final free = _released(network, journey, calls, leg, picks, alighted, touched, resting);
  final held = leg < picks.length ? picks[leg] : null;
  ((int, int), List<NetPeriod>)? fitted(String s, List<String?> picks, List<bool> alighted) {
    bool alightAt(int b) => b < alighted.length && alighted[b];
    final reach = _fit(network, journey, cover, s, leg, _reach(network, journey, calls, cover, s, leg, picks, alighted, touched), alightAt);
    return reach == null ? null : (reach, _boards(network, journey, cover, s, reach, alightAt));
  }

  final options = [
    for (final s in cover.covering(mine.routeId, edges, marks ?? RouteMarks.empty))
      if (sameNamed.exact[s] != mine.lineId)
        if (fitted(s, free.picks, free.alighted) ?? (s == held ? fitted(s, picks, alighted) : null)
            case (final reach, final periods)? when !_repeatsLine(network, journey, sameNamed, marks ?? RouteMarks.empty, s, leg, reach, on?.hi))
        () {
          final (lo, hi) = reach;
          final stops = cover.stops(s, mine.routeId, edges);
          final maybe = !surelyCovered(on, periods);
          return ServiceOption(
            serviceId: s,
            first: stops.isEmpty ? mine.from : stops.first.node,
            last: stops.isEmpty ? mine.to : stops.last.node,
            passes: cover.passes(s, mine.routeId, edges),
            reachFrom: lo,
            reachTo: hi,
            maybe: maybe,
            unsettled: maybe && _unsettled(cover, s, periods, on),
            color: hues.service(s, day: on?.hi) ?? lineHue,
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

/// 구간 [leg]의 계통을 [serviceId]로 고른다(null이면 「정하지 않음」). (DESIGN §6.1: 이웃 묶기는 자동 + 알림)
///
/// - 먼저 그 구간이 든 고른 계통 묶음을 푼다([_released]). 「정하지 않음」은 여기서 끝난다. 지금 고른 계통을 다시 고르는데 푼 상태에서
///   맞지 않으면 그대로 둔다.
/// - 계통을 고르면 그 구간에 두고, 앞뒤로 다음이 모두 맞는 동안 이웃 구간도 같은 계통으로 묶고 경계를 직통으로 바꾼다:
///   경계가 운행 계통 이음(S)·경유 쪼갬(V)이거나 계통이 지날 수 있는 이음([BoundaryCall.joinable]), 사용자가 그 경계의 「내려서 환승」을 직접 켜지 않음, 이웃에 고른 계통이 없음,
///   그 계통이 이웃 구간을 덮음.
ServicePick pickLegService(
  Network network,
  Journey journey,
  List<BoundaryCall> calls, {
  required int leg,
  required String? serviceId,
  List<String?> picks = const [],
  required List<bool> alighted,
  List<bool>? resting,
  Set<int> touched = const {},
  DateSpan? day,
}) {
  final on = day ?? journey.day;
  final cover = _Cover.of(network, on);
  final (picks: out, alighted: now, :boundaries) = _released(network, journey, calls, leg, picks, alighted, touched, resting);
  if (serviceId == null) return ServicePick(picks: out, boundaries: boundaries, also: const []);
  out[leg] = serviceId;
  final reach = _fit(network, journey, cover, serviceId, leg, _reach(network, journey, calls, cover, serviceId, leg, out, now, touched),
      (b) => now[b]);
  if (reach == null && leg < picks.length && picks[leg] == serviceId) return ServicePick(picks: picks, boundaries: const {}, also: const []);
  final (lo, hi) = reach ?? (leg, leg);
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
  bool joins(int b) =>
      b < calls.length &&
      calls[b].joinable &&
      !(touched.contains(b) && b < alighted.length && alighted[b]);
  return _reachOf(network, journey, joins, cover, service, leg, picks);
}

/// [joins]가 참인 경계만 넘을 때 묶일 범위. [serviceOptions]는 [_reach]로 사용자가 켠 경계에서 멈추고, [legMarks]는 사용자가 직접 켠 경계를
/// 모르므로 이음([BoundaryCall.joinable]) 전부를 넘는다.
(int, int) _reachOf(
    Network network, Journey journey, bool Function(int b) joins, _Cover cover, String service, int leg, List<String?> picks) {
  final legs = journey.legs;
  bool free(int i) => i >= picks.length || picks[i] == null || i == leg;
  // 한 판이 묶음의 구간을 모두 덮는 동안만 넓힌다
  bool covered(int from, int to) => cover.editions(service).any((edition) => [
        for (var i = from; i <= to; i++) i,
      ].every((i) => cover.coveredBy(edition, legs[i].routeId, _edgesOf(network, journey, i))));
  var lo = leg;
  var hi = leg;
  while (lo > 0 && joins(lo - 1) && free(lo - 1) && covered(lo - 1, hi)) {
    lo--;
  }
  while (hi + 1 < legs.length && joins(hi) && free(hi + 1) && covered(lo, hi + 1)) {
    hi++;
  }
  return (lo, hi);
}

/// 계통 [service]를 구간 묶음 [range](양 끝 포함)에서 탔다고 할 수 있는 판의 기간(차례대로, 없으면 빔): 한 판이 묶음의 구간을 모두 덮고
/// 탄 역과 내린 역에 선다. 그 끝이 「내려서 환승함」이 꺼진 경계(같은 열차로 직통)면 지나가기만 하면 된다. 경로의 맨 처음·맨 끝은 늘 서야 한다.
/// [only]를 주면 덮는 것은 그 구간만 본다.
List<NetPeriod> _boards(
    Network network, Journey journey, _Cover cover, String service, (int, int) range, bool Function(int b) alightAt, {int? only}) {
  final legs = journey.legs;
  final (lo, hi) = range;
  final boardFree = lo > 0 && !alightAt(lo - 1);
  final alightFree = hi + 1 < legs.length && !alightAt(hi);
  final run = [
    for (var i = lo; i <= hi; i++)
      if (only == null || i == only) (legs[i], _edgesOf(network, journey, i)),
  ];
  return [
    for (final edition in cover.editions(service))
      if ((boardFree || cover.halts(edition, legs[lo].from)) &&
          (alightFree || cover.halts(edition, legs[hi].to)) &&
          cover.runsToward(service, edition, run) &&
          run.every((item) => cover.coveredBy(edition, item.$1.routeId, item.$2)))
        edition.period,
  ];
}

/// 계통 [service]를 구간 [leg]에서 고를 때 실제로 묶을 범위: 묶일 범위 [reach] 안에서 [leg]를 품고 두 끝에 서는 가장 넓은 범위(폭이 같으면 앞의 것).
/// 그런 범위가 없으면 null(고를 수 없음)이다.
(int, int)? _fit(Network network, Journey journey, _Cover cover, String service, int leg, (int, int) reach, bool Function(int b) alightAt) {
  final (lo, hi) = reach;
  for (var width = hi - lo; width >= 0; width--) {
    for (var from = lo; from <= leg && from + width <= hi; from++) {
      if (from + width < leg) continue;
      final range = (from, from + width);
      if (_boards(network, journey, cover, service, range, alightAt).isNotEmpty) return range;
    }
  }
  return null;
}

/// 정차역 목록이 없는 계통 판의 수. 그런 판은 모든 역에 선다고 보고(덮음만으로 판정) 정차 조건이 걸러 내지 못한다.
/// 시험 전용이다: 자료 보강의 크기를 시험이 적어 둔다. 앱은 부르지 않는다.
int servicesWithoutStops(Network network) => [
      for (final service in network.data.services)
        for (final edition in service.editions)
          if (edition.stops == null) edition,
    ].length;

/// 구간이 지나는 칸. 후보 경로는 칸 열을 들고, 저장 기록에서 만든 경로는 펼쳐 얻는다.
List<String> _edgesOf(Network network, Journey journey, int i) {
  if (i < journey.edges.length && journey.edges[i].isNotEmpty) return journey.edges[i];
  final leg = journey.legs[i];
  return RouteResolver(network).recordLeg(leg, date: journey.dated ? journey.day : null).edges;
}

/// 탄 역과 내린 역 사이의 역 하나. [skipped]면 애칭 열차가 서지 않고 지나는 역이다.
typedef LegStop = ({String node, bool skipped});

/// 구간 하나에서 열차가 서는 역 ([legStops]).
final class LegStops {
  const LegStops({required this.stopCount, required this.intermediates, required this.rows});

  /// 타고 나서 서는 역의 수. 내린 역은 세고 탄 역은 세지 않는다(「n개 역」). 구간마다 더하면 경로 전체의 수다.
  final int stopCount;

  /// 탄 역과 내린 역 사이에 서는 역의 노드(타는 차례).
  final List<String> intermediates;

  /// [intermediates]에 지나는 역을 타는 차례로 끼운 것. 지나는 역을 청하지 않았으면 서는 역만이다.
  final List<LegStop> rows;

  /// 지나는 역의 수.
  int get skipped => rows.where((row) => row.skipped).length;
}

/// 경로 [journey]의 구간 [leg]에서 열차가 서는 역 (DESIGN §6.1). [mark]는 그 구간의 표시([legMarks])다.
///
/// - 그날 그 노선이 서는 역만 센다. 날짜를 모르면 길을 찾은 망의 날([Journey.day])이라 없어진 역이 끼지 않는다.
/// - 계통 이름으로 보이는 구간은 그 계통이 서는 역만 센다(快速이 지나는 역은 빠진다).
/// - 애칭 열차로 탄 구간이면 그 열차가 서는 역 묶음([halts], [NamedTrains.stopsOf])만 센다. 계통보다 앞선다.
/// - 이웃한 노드가 한 역이면 한 번만 센다. 구간 끝이 서지 않는 분기점이면 그 자리는 세지 않는다.
/// - [passes]면 그날 그 노선이 서지만 그 열차는 서지 않는 역을 [LegStops.rows]에 끼운다. 수에는 들지 않는다.
/// - 저장된 기록의 경로는 날짜를 모르면 [Journey.day]가 비어 있다. 그때는 [on]([stopDay])의 역만 센다. 저장하기 전과 같은 역이다.
///
/// - [before]·[after]는 앞·뒤 경계에서 운행 계통이 두 역에 걸쳐 넘어간 자리([ServiceHop])다. 열차가 뒤 역에만 서면(本町一丁目) 그 역이 앞 구간의
///   내린 역이라 앞 구간에서 세고, 두 역에 모두 서면 뒤 역은 뒤 구간의 첫 정차역이다. 어느 쪽으로 타도 경로의 역 수가 같다.
///
/// 구간마다 칸을 걸으므로 후보를 찾는 동안에는 부르지 않고 화면에 낼 경로에만 쓴다.
LegStops legStops(Network network, Journey journey, int leg, LegMark mark, {Set<String>? halts, bool passes = false, DateSpan? on, ServiceHop? before, ServiceHop? after}) {
  final JourneyLeg(:routeId, :from) = journey.legs[leg];
  final edges = _ridden(network, from, _edgesOf(network, journey, leg));
  final nodes = _nodesAlong(network, from, edges);
  final day = journey.day ?? on;
  final cover = _Cover.of(network, day);
  final service = halts == null ? mark.serviceId : null;
  final edition = service == null ? null : cover._shown(service, routeId, edges);
  final start = network.groupOf(from);
  // 서는 역과 줄은 따로 겹침을 본다. 지나는 역을 끼워도 서는 역의 수와 차례가 바뀌지 않는다
  var lastStop = start;
  var lastRow = start;
  final stops = <String>[];
  final rows = <LegStop>[];
  for (final node in nodes.skip(1)) {
    if (!network.stopsOn(routeId, node, day) || (edition != null && !cover.halts(edition, node))) continue;
    final group = network.groupOf(node);
    final skipped = halts != null && !halts.contains(group);
    if (skipped ? !passes || group == lastRow : group == lastStop) continue;
    if (!skipped) {
      lastStop = group;
      stops.add(node);
    }
    lastRow = group;
    rows.add((node: node, skipped: skipped));
  }
  bool ends(String? node) => node != null && network.sameStation(node, nodes.last);
  final across = after != null && after.haltsAfter && !after.haltsBefore && !ends(stops.lastOrNull);
  if (before != null && before.haltsBefore && before.haltsAfter) {
    stops.insert(0, from);
    rows.insert(0, (node: from, skipped: false));
  }
  return LegStops(
    stopCount: stops.length + (across ? 1 : 0),
    intermediates: ends(stops.lastOrNull) ? stops.sublist(0, stops.length - 1) : stops,
    rows: ends(rows.lastOrNull?.node) ? rows.sublist(0, rows.length - 1) : rows,
  );
}

/// 경로 [journey]의 구간 [leg]가 지나는 노드(타는 차례, 두 끝 포함). 서지 않는 역과 분기점도 든다.
List<String> legNodes(Network network, Journey journey, int leg) {
  final from = journey.legs[leg].from;
  return _nodesAlong(network, from, _ridden(network, from, _edgesOf(network, journey, leg)));
}

List<String> _nodesAlong(Network network, String from, List<String> edges) {
  final nodes = [from];
  for (final id in edges) {
    final edge = network.edges[id]!;
    nodes.add(edge.from == nodes.last ? edge.to : edge.from);
  }
  return nodes;
}

/// 칸 [edges]를 [from]에서 타는 차례로. 저장 기록에서 펼친 칸은 계통 차례일 수 있다.
List<String> _ridden(Network network, String from, List<String> edges) {
  if (edges.isEmpty) return edges;
  final first = network.edges[edges.first]!;
  return first.from == from || first.to == from ? edges : edges.reversed.toList();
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
  final _editions = <String, List<NetServiceEdition>>{};
  final _edges = Map<NetServiceEdition, Set<String>>.identity();
  final _stops = Map<NetServiceEdition, List<ServiceStop>>.identity();
  final _byRoute = <String, List<String>>{};
  var _indexed = false;

  /// 그날일 수 있는 판들(기간 차례). [NetService.closed]는 고리 계통(山手線·大阪環状線 등)이라는 뜻이지 폐지가 아니다. 다니지 않게 된 계통은
  /// 판의 기간으로 가린다: 날짜가 있으면 그날 판이 없고, 날짜를 모르면(지금 기준) 마지막 판이 끝난 계통이다.
  List<NetServiceEdition> editions(String service) => _editions.putIfAbsent(service, () {
        final found = _byId[service] ?? _corridors[service];
        if (found == null) return const [];
        return [
          for (final edition in _splitter.possible(found, day))
            if (day != null || !edition.period.ended) edition,
        ];
      });

  late final Map<String, NetService> _byId = {for (final s in network.data.services) s.id: s};

  /// 직통 띠를 판 하나짜리 계통으로 본 것. 덮음과 정차를 계통과 같은 자로 잰다. 계통의 목록([covering])에는 넣지 않는다.
  late final Map<String, NetService> _corridors = {
    for (final c in network.data.corridors)
      c.id: NetService(id: c.id, closed: false, editions: [NetServiceEdition(period: c.period, parts: c.parts, stops: c.stops)]),
  };

  bool isCorridor(String id) => _corridors.containsKey(id);

  /// 한 방향으로만 넘어가는 띠.
  late final Set<String> _forward = {for (final c in network.data.corridors) if (c.forward) c.id};

  final _course = Map<NetServiceEdition, List<String>>.identity();

  /// 판이 구간들 [run](구간과 그 칸, 타는 차례)을 타는 방향으로 다니는가. 한 방향 띠만 가린다: 모든 구간의 칸이 띠가 달리는 차례와 방향 그대로 있어야 한다.
  /// 첫 구간만 맞고 다음 구간에서 되돌아가는 길은 그 띠가 아니다.
  bool runsToward(String service, NetServiceEdition edition, Iterable<(JourneyLeg, List<String>)> run) {
    if (!_forward.contains(service)) return true;
    String step(String route, String cell, String node) => '$route\u0000$cell\u0000$node';
    Iterable<String> steps(String route, String from, List<String> edges) sync* {
      final cells = _ridden(network, from, edges);
      final nodes = _nodesAlong(network, from, cells);
      for (final (i, cell) in cells.indexed) {
        yield step(route, cell, nodes[i]);
      }
    }

    final course = _course.putIfAbsent(edition, () => [
          for (final part in edition.parts) ...steps(part.routeId, part.from, _splitter.expandPart(part, day, edition).edges),
        ]);
    var at = -1;
    for (final (leg, edges) in run) {
      for (final want in steps(leg.routeId, leg.from, edges)) {
        at = course.indexOf(want, at + 1);
        if (at < 0) return false;
      }
    }
    return true;
  }

  /// 구간을 통째로 덮는 직통 띠.
  List<String> corridors(String routeId, List<String> edges) => [
        for (final c in network.data.corridors)
          if (c.parts.any((part) => part.routeId == routeId) && covers(c.id, routeId, edges)) c.id,
      ];

  /// 판이 그날 덮는 `계통\u0000칸`. 부분의 한 곳이 그날 쉬어 끝에서 끝까지 이어지지 않아도([ServiceSplitter.expandPart]) 다니던 칸은 덮는다:
  /// 1995-03-20의 東海道本線은 神戸 쪽이 끊겼어도 大阪–尼崎에는 JR神戸線이 다녔다. 쉬는 칸은 덮지 않는다.
  Set<String> _edgesOf(NetServiceEdition edition) => _edges.putIfAbsent(
        edition,
        () => {
          for (final part in edition.parts)
            for (final edge in _splitter.expandPart(part, day, edition).edges)
              if (network.edgeUsable(part.routeId, edge, day).ridable) '${part.routeId}\u0000$edge',
        },
      );

  /// 판이 구간(계통 [routeId], 칸 [edges])을 통째로 덮는가.
  bool coveredBy(NetServiceEdition edition, String routeId, List<String> edges) {
    if (edges.isEmpty) return false;
    final set = _edgesOf(edition);
    return edges.every((edge) => set.contains('$routeId\u0000$edge'));
  }

  /// 구간을 통째로 덮는 판들의 기간(차례대로).
  List<NetPeriod> periods(String service, String routeId, List<String> edges) => [
        for (final edition in editions(service))
          if (coveredBy(edition, routeId, edges)) edition.period,
      ];

  static final _settled = Expando<String>('service settled');

  /// 판의 경로가 지금 꼴이 된 날: 지금 지나는 칸 가운데 가장 늦게 열린 칸의 첫날(범위면 가장 늦은 날). 운휴는 선로의 변화로 보지 않는다.
  String settledFrom(NetServiceEdition edition) => _settled[edition] ??= () {
        final last = ServiceSplitter.lastDay(edition);
        var out = NetPeriod.minDate;
        for (final part in edition.parts) {
          for (final edge in _splitter.expandPart(part, last, edition).edges) {
            NetPeriod? open;
            for (final life in network.livesOf(edge)) {
              if (open == null || !follows(open, life.period).possible) out = later(out, life.period.fromHi);
              open = life.period;
            }
          }
        }
        return out;
      }();

  /// 그날일 수 있는 판 하나라도 구간을 통째로 덮는가.
  bool covers(String service, String routeId, List<String> edges) =>
      editions(service).any((edition) => coveredBy(edition, routeId, edges));

  /// 계통 [service]가 노선 [line]의 구간(계통 [routeId], 칸 [edges])이 깔린 선로만의 이름인가: 그날 그 선로는 다른 노선 [owner]의 일부이고
  /// ([shownLineOf]), 계통이 그날 지나는 칸이 모두 그 선로 안이다(2008년 전 副都心線 자리의 有楽町線（新線）). 밖까지 달리는 계통(1964년 전
  /// 横浜–桜木町의 京浜東北線)은 지나는 열차일 뿐 선로의 이름이 아니다.
  bool names(String service, String line, String owner, String routeId, List<String> edges) {
    if (owner == line) return false;
    final found = [for (final edition in editions(service)) if (coveredBy(edition, routeId, edges)) edition];
    return found.isNotEmpty &&
        found.every((edition) => _edgesOf(edition).every((key) {
              final [route, id] = key.split('\u0000');
              final edge = network.edges[id]!;
              return network.routes[route]?.lineId == line && shownLineOf(network, line, route, [edge.from, edge.to], day) == owner;
            }));
  }

  /// 구간을 통째로 덮는 넓지 않은 계통(ID 차례).
  List<String> covering(String routeId, List<String> edges, RouteMarks marks) {
    if (!_indexed) {
      for (final s in network.data.services) {
        for (final edition in editions(s.id)) {
          for (final part in edition.parts) {
            final list = _byRoute[part.routeId] ??= [];
            if (!list.contains(s.id)) list.add(s.id);
          }
        }
      }
      _indexed = true;
    }
    return [
      for (final s in _byRoute[routeId] ?? const <String>[])
        if (!marks.wide(s) && covers(s, routeId, edges)) s,
    ]..sort();
  }

  /// 판의 열차가 역 [node](같은 역 묶음의 노드 포함)에 서는가. 정차역 목록이 없는 판은 모든 역에 선다.
  bool halts(NetServiceEdition edition, String node) =>
      edition.stops == null || edition.halts(node) || network.stationNodes(node).any(edition.halts);

  /// 화면에 범위·통과 역으로 보일 판: 구간을 덮는 판 가운데 그날이 확실한 것, 없으면 가장 늦은 것.
  NetServiceEdition? _shown(String service, String routeId, List<String> edges) {
    NetServiceEdition? maybe;
    for (final edition in editions(service).reversed) {
      if (!coveredBy(edition, routeId, edges)) continue;
      if (surelyCovered(day, [edition.period])) return edition;
      maybe ??= edition;
    }
    return maybe;
  }

  List<ServiceStop> stops(String service, String routeId, List<String> edges) {
    final edition = _shown(service, routeId, edges);
    if (edition == null) return const [];
    return _stops.putIfAbsent(edition, () => _splitter.stops(_byId[service]!, day, edition: edition));
  }

  /// 구간 안쪽(두 끝 빼고)에서 그 계통 열차가 서지 않는 역 수.
  int passes(String service, String routeId, List<String> edges) {
    final edition = _shown(service, routeId, edges);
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
