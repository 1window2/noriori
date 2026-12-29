import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import '../../../app/session_providers.dart';
import 'journey_controller.dart';
import 'journey_worker.dart' show ComboAnswer, computeCombo;
import 'record_list_controller.dart' show nodeNamesOnProvider;
import '../../../app/shown_name.dart';

// 한 번에 기록의 후보 표시 자료 (1.1.0 후보 표시 「목록 + 보조 경로 그림」, DESIGN §6.1).
// 화면(시트·타일·경로 그림·상세)은 이 모델만 그린다.
//
// - 표시 구간: 같은 계통 묶음(직통 줄·고른 계통, core `legMarks`의 run) 또는 이어 탄 같은 법적 노선. 후보 타일의 「환승역 사슬」과
//   띠, 상세 머리 띠가 같은 구간을 쓴다.
// - 가르는 말: 이름과 갈아타는 역이 모두 같은 후보는 뒤 후보의 노선 이름 뒤에 그 후보만 서는 역이나 계통 이름을 붙인다.
// - 1번 대비: 표시 구간 열쇠(역 묶음|계통 또는 노선|역 묶음|칸 열)의 가장 긴 공통 부분 열로 짝짓고, 짝이 2구간 이상 이어지면 접는다.
// - 갈림: 고른 후보가 다른 후보의 칸에서 벗어나는 첫 칸의 출발 역(상세의 「다른 경로 n」).

/// 팩의 노선·계통 색·기호 표. 표가 빈 팩이면 빈 것이다.
final routeMarksProvider = FutureProvider<RouteMarks>((ref) => ref.watch(packReaderProvider).routeMarks());

/// 법적 노선과 이름이 같은 운행 계통(계통 → 노선). 이름은 일본어로 견준다(공식 이름이 같은 것).
final sameNamedProvider = FutureProvider<SameNames>((ref) async {
  final network = ref.watch(networkProvider);
  final reader = PackReader(ref.watch(sessionProvider).db, languages: const ['ja']);
  final (book, names) = await (reader.nameBook(), reader.serviceNames([for (final s in network.data.services) s.id])).wait;
  return sameNamedServices(network, serviceName: (id) => names[id], lineName: (id) => book.lines[id]);
});

/// 모든 운행 계통의 지금 언어 이름.
final serviceNamesProvider = FutureProvider<Map<String, String>>((ref) async {
  final network = ref.watch(networkProvider);
  return ref.watch(packReaderProvider).serviceNames([for (final s in network.data.services) s.id]);
});

/// 사슬 경계 하나의 꼴.
enum StopMark {
  /// 내려서 환승(처음 값 켜짐, 직통 근거 없음).
  alight,

  /// 내려서 환승이 처음 값이지만 직통 근거(S·C·R)가 있다.
  through,

  /// 다른 역으로 걸어서 환승(간접환승·도보환승).
  walk,

  /// 경유역(V)에서 내리지 않음(처음 값 꺼짐). 이름만 흐리게 둔다.
  via,

  /// 앉은 채 이어감(통과 고정·이관 이음매·직통 처음 값). 사슬에서는 이름 없이 노선만 잇는다.
  stay,
}

/// 표시 구간 사이 경계.
final class ChainStop {
  const ChainStop({required this.node, required this.name, required this.mark, this.transfer = TransferKind.direct, this.walkName, this.twin, this.via = false});

  final String node;
  final String name;

  /// 걸어 간 쪽 이름(이름이 같으면 null).
  final String? walkName;

  /// 걸어 간 쪽의 이름이 [name]과 같게 보일 때 그 이름과, 두 역을 가르는 말(다음에 타는 노선의 회사, 회사가 같으면 그 노선)이다. 후보 목록이 이것을
  /// 적는다(`chainTitle`).
  final ({String name, String apart})? twin;
  final StopMark mark;

  /// 환승의 갈래([Network.transferKind]). 이어지지 않는 두 역이면 null이다.
  final TransferKind? transfer;

  /// 갈아타는 자리의 이름. 이름이 같은 두 역은 한 번만 적는다([twin]).
  StopTitle get title => mark == StopMark.walk ? StopTitle.change(transfer, name, walkName) : StopTitle(name);

  /// 경유역이다(내렸어도 마름모를 단다).
  final bool via;
}

/// 고른 출발역·도착역에서 걷기([EndpointWalk])의 표시. 기록에 남지 않는 자리라 구간·경계와 따로 든다 (DESIGN §6.1).
final class EndWalkView {
  const EndWalkView({required this.kind, required this.rail, required this.name, this.operator});

  /// 두 역의 환승 갈래.
  final TransferKind kind;

  /// 열차를 타거나 내린 역의 이름.
  final String rail;

  /// 고른 역의 이름.
  final String name;

  /// 두 이름이 같게 보일 때 고른 역을 가르는 회사 이름. 이름으로 갈리거나 두 역의 회사가 같으면 null이다.
  final String? operator;
}

typedef EndWalks = ({EndWalkView? entry, EndWalkView? exit});

const EndWalks noEndWalks = (entry: null, exit: null);

/// 경로 양 끝의 걷기. 이름은 구간 이름표([legLabelsProvider])와 같은 날의 것이다.
final endWalksProvider = FutureProvider.autoDispose.family<EndWalks, Journey>((ref, journey) {
  if (!journey.walksEnds) return noEndWalks;
  final network = ref.watch(networkProvider);
  final names = ref.watch(nodeNamesOnProvider);
  final book = ref.watch(nameBookOnProvider(journey.dated ? journey.day?.hi : null));
  final days = journeyNameDays(network, journey, createdAt: ref.read(nowProvider)());
  Future<EndWalkView?> view(EndpointWalk? walk, String rail, String? day, String shown) async {
    if (walk == null) return null;
    final name = nameIn(await names([walk.nodeId], date: day), walk.nodeId);
    final company = sameShownName(name, shown) ? _operatorApart(network, walk.nodeId, rail, journey.day) : null;
    return EndWalkView(kind: walk.kind, rail: shown, name: name, operator: book.operators[company]);
  }

  return () async {
    final labels = await ref.watch(legLabelsProvider(journey).future);
    return (
      entry: await view(journey.entry, journey.legs.first.from, days.first, labels.first.from),
      exit: await view(journey.exit, journey.legs.last.to, days.last, labels.last.to),
    );
  }();
});

/// 역 [node]의 회사 가운데 [other]에는 없는 첫 회사(노선 차례).
String? _operatorApart(Network network, String node, String other, DateSpan? day) {
  List<String> of(String node) {
    final lines = {
      for (final route in network.routesAt(node))
        if (network.stopsOn(route, node, day)) network.routes[route]!.lineId,
    }.toList()
      ..sort((a, b) => network.lineRankOf(a) - network.lineRankOf(b));
    return [for (final line in lines) ...network.operatorsAt([node], line, day)];
  }

  final shared = of(other).toSet();
  return of(node).where((id) => !shared.contains(id)).firstOrNull;
}

/// 법적 노선 이름의 한 규칙: 경로 표시(후보 목록·그림·상세·고르기)는 모두 짧은 그날 이름을 쓰고, 한 화면에 이름이 같은 다른 노선이
/// 함께 나올 때만 「노선(계통)」으로 가른다.
final class LineNaming {
  LineNaming(Iterable<({String lineId, String name})> seen) {
    for (final (:lineId, :name) in seen) {
      (_owners[name] ??= {}).add(lineId);
    }
  }

  final _owners = <String, Set<String>>{};

  /// 그날 이름이 [name]인 노선. [route]는 지나는 계통의 이름이다.
  String of(String name, String? route) =>
      route == null || (_owners[name]?.length ?? 0) < 2 ? name : '$name($route)';
}

/// 표시 구간: 경로 구간 [first]..[last](끝 포함)를 이름 하나로 보인다.
final class DisplaySegment {
  const DisplaySegment({
    required this.first,
    required this.last,
    required this.name,
    required this.mark,
    required this.meters,
    required this.hues,
    required this.key,
  });

  final int first;
  final int last;

  /// 계통 이름 또는 법적 노선 이름([LineNaming]).
  final String name;

  /// 첫 구간의 표시(기호·계통).
  final LegMark mark;
  final int meters;

  /// 띠의 색 토막(타는 차례, 하나 이상). 이름·기호는 [mark] 그대로이고 색만 갈린다.
  final List<HueSpan> hues;

  /// 이름 앞 칩의 색([chipHue]).
  int? get color => chipHue(hues, mark.whole);

  /// 1번 대비 열쇠 「역 묶음|계통 또는 노선|역 묶음|칸 열」. 이름과 두 끝이 같아도 다른 선로로 가면 다른 구간이다.
  final String key;
}

/// 화면의 「환승 n회」를 지금 스위치 값 [alight]로 센 것: 표시 구간 사이에서 내리는 경계 수. 한 계통 안의 경계는 세지 않는다.
int shownTransfersOf(List<DisplaySegment> segments, List<bool> alight) =>
    segments.take(segments.length - 1).where((s) => s.last < alight.length && alight[s.last]).length;

/// 표시 구간으로 묶는다. 계통이 정해진 구간은 같은 run끼리, 법적 노선 구간은 같은 노선을 이어 탄 것끼리 묶는다. 같은 노선이라도 방향을 바꾸는 자리
/// ([journeyTurnsAt])는 갈아타는 역이라 나눈다. 합치면 되돌아가는 길이 「노선 1 · 환승 없음」으로 보인다.
List<DisplaySegment> displaySegments(
  Network network,
  Journey journey,
  List<LegMark> marks,
  List<({String line, String from, String to})> labels, {
  Map<String, String> serviceNames = const {},
  LineNaming? naming,
  Map<String, String> routeNames = const {},
  RouteTrains? trains,
}) {
  final legs = journey.legs;
  bool joined(int b) {
    if (trains != null && (trains.nameAt(b) != null || trains.nameAt(b + 1) != null)) return trains.joined(b);
    final a = marks[b];
    final c = marks[b + 1];
    if (a.serviceId != null || c.serviceId != null) return a.serviceId != null && a.serviceId == c.serviceId && a.run == c.run;
    return legs[b].lineId == legs[b + 1].lineId && legs[b].to == legs[b + 1].from && !journeyTurnsAt(network, journey, b);
  }

  final out = <DisplaySegment>[];
  var i = 0;
  while (i < legs.length) {
    var k = i;
    while (k + 1 < legs.length && k + 1 < marks.length && joined(k)) {
      k++;
    }
    final mark = marks[i];
    final service = mark.serviceId;
    final legal = i < labels.length ? labels[i].line : '';
    out.add(DisplaySegment(
      first: i,
      last: k,
      name: shownLineName(
        train: trains?.nameAt(i),
        service: serviceNames[service],
        line: naming?.of(legal, routeNames[legs[i].routeId]) ?? legal,
      ).name,
      mark: mark,
      meters: [for (var j = i; j <= k; j++) legs[j].meters].fold(0, (sum, m) => sum + m),
      hues: joinHues([for (var j = i; j <= k; j++) ...marks[j].stretches.hues]),
      key: '${network.groupOf(legs[i].from)}|${_unitOf(legs[i], service, trains, i)}|${network.groupOf(legs[k].to)}|'
          '${[for (var j = i; j <= k && j < journey.edges.length; j++) ...journey.edges[j]].join(',')}',
    ));
    i = k + 1;
  }
  return out;
}

/// 표시 구간을 견줄 때의 탄 것: 고른 열차, 계통, 노선의 차례다. 화면에 적지 않는다.
String _unitOf(JourneyLeg leg, String? service, RouteTrains? trains, int i) {
  if (trains != null && trains.nameAt(i) != null) return trains.trains[i]!;
  return switch (service) { final id? => id, null => leg.lineId };
}

/// 경로 하나에 사용자가 고른 열차와, 그것으로 다시 판정한 경계 (DESIGN §6.1). 열차를 고르지 않은 경로에는 없다.
final class RouteTrains {
  const RouteTrains({required this.trains, required this.names, required this.alight, required this.calls});

  /// 구간마다의 열차.
  final List<String?> trains;

  /// 열차의 이름. 이 판에 없는 열차는 이름이 없고, 화면은 열차가 없는 것처럼 노선을 적는다.
  final Map<String, String> names;
  final List<bool> alight;
  final List<BoundaryCall> calls;

  String? nameAt(int leg) => leg < trains.length ? names[trains[leg]] : null;

  /// 경계 [b]를 같은 열차로 앉은 채 지난다.
  bool joined(int b) => b + 1 < trains.length && trains[b] != null && trains[b] == trains[b + 1] && b < alight.length && !alight[b];
}

/// 갈아타는 자리에 적는 이름. 다른 역까지 걸어서 갈아타면(간접환승·도보환승) 이름 뒤에 걷는 표시를 그린다. 표시는 글자가 아니라 그림이라 여기에 글자로 넣지 않는다
/// (그리기와 재기는 `walk_text.dart`).
final class StopTitle {
  const StopTitle(this.name) : kind = TransferKind.direct, next = null, end = false;

  const StopTitle._(this.kind, this.name, this.next, {this.end = false});

  /// 고른 출발역·도착역에서 걷는 자리([EndWalkView]). 어느 쪽이 고른 역인지 보여야 하므로 이름이 같아도 둘 다 적고, 같은 역의 환승이라도 걷는 표시를
  /// 단다.
  const StopTitle.end(TransferKind kind, String name, String? next) : this._(kind, name, next, end: true);

  /// 갈래가 [kind]인 자리. 같은 역이면 이름만이다. 다른 역이고 화면에 보이는 두 이름이 같으면([sameShownName]) 내리는 역의 이름을 한 번만 적는다(「산노미야 ⇢」, 사용자 지적 2026-12-23). 이름을 한 번 적을지 두 번
  /// 적을지는 모든 화면이 여기서만 정한다.
  factory StopTitle.change(TransferKind? kind, String name, String? next) =>
      StopTitle._(kind, name, kind == TransferKind.direct || next == null || sameShownName(name, next) ? null : next);

  final String name;

  /// 환승의 갈래. 이어지지 않는 두 역(가운데 기록을 지운 여정)이면 null이고, 두 이름만 적는다.
  final TransferKind? kind;

  /// 걷는 표시를 그린다.
  bool get walk => end || kind != TransferKind.direct;

  /// 출발이나 도착에서 걷는 자리다.
  final bool end;

  /// 표시 뒤에 적는, 걸어 간 쪽 이름.
  final String? next;

  /// 이름 앞에 [lead]를 붙인 것.
  StopTitle after(String lead) => StopTitle._(kind, '$lead$name', next, end: end);

  @override
  bool operator ==(Object other) => other is StopTitle && other.name == name && other.kind == kind && other.next == next && other.end == end;

  @override
  int get hashCode => Object.hash(name, kind, next, end);

  @override
  String toString() => [name, if (walk) '(${kind?.name})', ?next].join(' ');
}

/// 화면에 보이는 두 이름이 같은가. 회사마다 달리 적는 장음 기호·붙임표·빈칸·대소문자(Shin-Ōsaka와 Shin-Osaka, Shin-Nagata와 Shinnagata)는
/// 다른 이름으로 보지 않는다.
bool sameShownName(String a, String b) => a == b || _folded(a) == _folded(b);

const _longVowels = {'ā': 'a', 'ī': 'i', 'ū': 'u', 'ē': 'e', 'ō': 'o', 'â': 'a', 'î': 'i', 'û': 'u', 'ê': 'e', 'ô': 'o'};

String _folded(String name) => name
    .toLowerCase()
    .replaceAll(RegExp(r'[\s\u2060\u0304\u0302\-\u2010-\u2015]'), '')
    .replaceAllMapped(RegExp('[āīūēōâîûêô]'), (m) => _longVowels[m[0]]!);

/// 앞 구간이 [off]에서 끝나고 뒤 구간이 [on]에서 시작하는 경계의 이름. 운행 계통이 두 역에 걸쳐 넘어갔으면([hop]) 걷지 않았으므로 열차가 서는 역의
/// 이름만이다(伊予鉄道 6系統의 本町一丁目).
StopTitle boundaryTitle(ServiceHop? hop, TransferKind? kind, String off, String on) =>
    hop == null ? StopTitle.change(kind, off, on) : StopTitle(hop.atAfter ? on : off);

/// 운행 계통이 두 역에 걸쳐 넘어간 경계에서 서지 않고 지난, [boundaryTitle]이 적지 않은 역의 이름. 없으면 null이다.
String? passingAt(ServiceHop? hop, String off, String on) =>
    hop == null || hop.haltsBefore && hop.haltsAfter ? null : (hop.atAfter ? off : on);

/// 노드 [a]에서 내려 [b]에서 다시 타는 자리의 이름. 갈래는 [day]의 것이다.
StopTitle _changeName(Network network, Map<String, String> names, String a, String b, DateSpan? day) =>
    boundaryTitle(serviceHopBetween(network, a, b, day), network.transferKind(a, b, day), nameIn(names, a), nameIn(names, b));

/// 한 노드에 나란히 적는 역 이름들(「大阪 · 梅田」). 같은 이름은 한 번만 적는다.
StopTitle _together(List<String> names) {
  final out = <String>[];
  for (final name in names) {
    if (!out.any((other) => sameShownName(other, name))) out.add(name);
  }
  return StopTitle(out.join(' · '));
}

/// 접점의 이름. 갈래 열 [path]가 여기를 지나면 그 경로가 쓰는 역(걸으면 둘 다)이고, 지나지 않으면 여기서 쓰는 역을 모두 적는다. 모든 후보가
/// 같은 두 역을 같은 쪽으로 걸으면 그 이름이다.
StopTitle _junctionName(Network network, RouteTree tree, Map<String, String> names, RouteJunction junction, List<int>? path, DateSpan? day) {
  if (junction.places.length < 2) return StopTitle(nameIn(names, junction.node));
  StopTitle? passed(List<int> path) {
    final passes = tree.passesAt(junction, path);
    if (passes.isEmpty) return null;
    if (passes.length == 1) {
      final (:from, :to) = passes.single;
      if (!junction.end || network.sameStation(from, to)) return _changeName(network, names, from, to, day);
      final a = nameIn(names, from), b = nameIn(names, to);
      return StopTitle.end(network.transferKind(from, to, day) ?? TransferKind.indirect, a, sameShownName(a, b) ? null : b);
    }
    return _together([for (final pass in passes) ...[nameIn(names, pass.from), nameIn(names, pass.to)]]);
  }

  if (path != null && passed(path) != null) return passed(path)!;
  final all = {for (final path in tree.paths) ?passed(path)};
  return all.length == 1 ? all.single : _together([for (final node in junction.places) nameIn(names, node)]);
}

Set<StopTitle> _junctionNames(Network network, RouteTree tree, Map<String, String> names, RouteJunction junction, DateSpan? day) => {
      _junctionName(network, tree, names, junction, null, day),
      if (junction.places.length > 1)
        for (final path in tree.paths) _junctionName(network, tree, names, junction, path, day),
    };

/// 경계의 사슬 꼴. [alighted]는 「내려서 환승」의 처음 값([defaultAlightedFlags])이다(목록과 상세 처음 스위치 값이 같게).
/// [transfer]는 환승의 갈래다. 판정이 있으면 걸었다는 판정(W)일 때만 본다: 다른 노드라도 선로가 이어지면(新藤原 会津鬼怒川線→鬼怒川線) 도보가 아니다.
StopMark stopMarkOf(BoundaryCall? call, TransferKind? transfer, {required bool alighted}) {
  if (call == null || call.kind == BoundaryKind.walk) return transfer == TransferKind.direct ? StopMark.alight : StopMark.walk;
  if (call.kind == BoundaryKind.via) return alighted ? StopMark.alight : StopMark.via;
  if (!alighted) return StopMark.stay;
  return call.through ? StopMark.through : StopMark.alight;
}

/// 표시 구간 사이 경계.
List<ChainStop> chainStops(
  Network network,
  Journey journey,
  List<DisplaySegment> segments,
  List<BoundaryCall> calls,
  List<({String line, String from, String to})> labels, {
  Map<String, String> operators = const {},
}) {
  final legs = journey.legs;

  /// 경계 [b]의 두 역이 다른 역인데 이름이 같게 보이면 걸어 간 쪽의 이름과 가르는 말.
  ({String name, String apart})? twinAt(int b, TransferKind? transfer) {
    if (transfer == TransferKind.direct || b + 1 >= labels.length || !sameShownName(labels[b].to, labels[b + 1].from)) return null;
    final off = network.operatorsAt([legs[b].to], legs[b].lineId, journey.day);
    final company = network.operatorsAt([legs[b + 1].from], legs[b + 1].lineId, journey.day).where((id) => !off.contains(id)).firstOrNull;
    return (name: labels[b + 1].from, apart: operators[company] ?? labels[b + 1].line);
  }

  final resting = calls.length == legs.length - 1 ? defaultAlightedFlags(network, journey, calls) : const <bool>[];
  return [
    for (var k = 0; k + 1 < segments.length; k++)
      () {
        final b = segments[k].last;
        final call = b < calls.length ? calls[b] : null;
        final hop = call?.hop;
        // 계통이 이어 달린 두 역은 걸은 자리가 아니라 열차가 서는 한 역이다
        final transfer = hop != null ? TransferKind.direct : network.transferKind(legs[b].to, legs[b + 1].from, journey.day);
        final off = b < labels.length ? labels[b].to : legs[b].to;
        final on = b + 1 < labels.length ? labels[b + 1].from : null;
        final name = boundaryTitle(hop, transfer, off, on ?? off).name;
        return ChainStop(
          node: hop?.atAfter ?? false ? legs[b + 1].from : legs[b].to,
          name: name,
          transfer: transfer,
          walkName: StopTitle.change(transfer, name, on).next,
          twin: twinAt(b, transfer),
          mark: stopMarkOf(call, transfer, alighted: b < resting.length ? resting[b] : call?.defaultAlighted ?? true),
          via: journey.viaAt(b) != null || call?.kind == BoundaryKind.via,
        );
      }(),
  ];
}

/// 두 열의 가장 긴 공통 부분 열에서 짝지은 (a 번호, b 번호).
List<(int, int)> _lcs(List<String> a, List<String> b) {
  final n = a.length;
  final m = b.length;
  final t = List.generate(n + 1, (_) => List<int>.filled(m + 1, 0));
  for (var i = n - 1; i >= 0; i--) {
    for (var j = m - 1; j >= 0; j--) {
      t[i][j] = a[i] == b[j] ? t[i + 1][j + 1] + 1 : (t[i + 1][j] >= t[i][j + 1] ? t[i + 1][j] : t[i][j + 1]);
    }
  }
  final out = <(int, int)>[];
  var i = 0;
  var j = 0;
  while (i < n && j < m) {
    if (a[i] == b[j]) {
      out.add((i, j));
      i++;
      j++;
    } else if (t[i + 1][j] >= t[i][j + 1]) {
      i++;
    } else {
      j++;
    }
  }
  return out;
}

/// 1번 대비: 다른 표시 구간과, 접을 묶음(시작 구간 → 끝(배타)). 묶음은 2구간 이상이고 경유역에서 끊는다 (DESIGN §6.1).
({Set<int> diff, Map<int, int> same}) compareToFirst(List<String> base, List<String> keys, List<ChainStop> stops) {
  final pairs = _lcs(base, keys);
  final matched = {for (final (_, j) in pairs) j};
  final diff = {for (var j = 0; j < keys.length; j++) if (!matched.contains(j)) j};
  final same = <int, int>{};
  var k = 0;
  while (k < pairs.length) {
    var e = k;
    while (e + 1 < pairs.length &&
        pairs[e + 1].$1 == pairs[e].$1 + 1 &&
        pairs[e + 1].$2 == pairs[e].$2 + 1 &&
        !(pairs[e].$2 < stops.length && stops[pairs[e].$2].via)) {
      e++;
    }
    if (e - k + 1 >= 2) same[pairs[k].$2] = pairs[e].$2 + 1;
    k = e + 1;
  }
  return (diff: diff, same: same);
}

/// 칸 걸음 열쇠(역 묶음 → 역 묶음 @ 노선)와 출발 노드, 그 걸음이 든 경로 구간.
typedef RouteStepKey = ({String key, String from, int leg});

List<RouteStepKey> routeStepKeys(Network network, Journey journey) {
  final out = <RouteStepKey>[];
  for (final (i, leg) in journey.legs.indexed) {
    var at = leg.from;
    for (final id in i < journey.edges.length ? journey.edges[i] : const <String>[]) {
      final edge = network.edges[id];
      if (edge == null) continue;
      final next = edge.from == at ? edge.to : edge.from;
      out.add((key: '${network.groupOf(at)}>${network.groupOf(next)}@${leg.lineId}', from: at, leg: i));
      at = next;
    }
  }
  return out;
}

/// 상세의 갈림 자리: 역 줄 번호(0 = 출발, i = 경계 i − 1 뒤) 또는 구간 번호와, 그 자리에서 갈리는 다른 후보 번호들.
final class ForkMarks {
  const ForkMarks(this.atRow, this.atLeg);

  static const none = ForkMarks({}, {});

  final Map<int, Set<int>> atRow;
  final Map<int, Set<int>> atLeg;
}

/// 경로 하나가 화면에 내는 법적 노선 이름들.
Iterable<({String lineId, String name})> seenLines(List<LegMark> marks, List<({String line, String from, String to})> labels) => [
      for (final (i, mark) in marks.indexed)
        if (i < labels.length) (lineId: mark.shownLineId, name: labels[i].line),
    ];

/// 노드 이름이 다 들어가는 캡슐 폭(레인 단위, [figureLaneWidth] 기준). 글자 배율은 레인 폭과 함께 커져 상쇄된다. 배치가 자리를
/// 비우는 데만 쓰고, 그릴 폭은 화면이 다시 잰다.
double figureNameLanes(StopTitle title) =>
    (28 +
        // 걷는 표시와 그 앞 빈칸은 전각 한 글자 반쯤이다
        (title.walk ? 22.4 : 0) +
        [title.name, if (title.next case final next?) ' $next']
            .expand((text) => text.runes)
            .fold(0.0, (sum, rune) => sum + (rune >= 0x1100 ? 14.2 : 8.2))) /
    figureLaneWidth;

/// 그림 칸의 레인 폭(글자 배율 1). 390 dp 폭 폰에서 후보 5개 그림(레인 5개)이 옆으로 넘기지 않고 들어가는 폭이다.
const figureLaneWidth = 70.0;

/// 전체 수정의 저장된 경로와 그 표시.
typedef StoredView = ({Journey journey, List<BoundaryCall> calls, List<LegMark> marks, List<({String line, String from, String to})> labels, int stopCount});

ChoiceView _viewOf(
  Network network, {
  required int index,
  required Journey journey,
  required List<BoundaryCall> calls,
  required List<({String line, String from, String to})> labels,
  required List<LegMark> marks,
  required bool combined,
  required bool estimated,
  required List<RouteStepKey> steps,
  required Map<String, String> serviceNames,
  required LineNaming naming,
  required Map<String, String> routeNames,
  required Map<String, String> operators,
  required EndWalks ends,
  int? stopCount,
  RouteTrains? trains,
}) {
  final segments = displaySegments(network, journey, marks, labels, serviceNames: serviceNames, naming: naming, routeNames: routeNames, trains: trains);
  return ChoiceView(
    index: index,
    journey: journey,
    calls: calls,
    labels: labels,
    marks: marks,
    segments: segments,
    stops: chainStops(network, journey, segments, calls, labels, operators: operators),
    ends: ends,
    combined: combined,
    estimated: estimated,
    steps: steps,
    stopCount: stopCount ?? [for (final stops in stopsOfLegs(network, journey, marks, calls: calls, trains: trains)) stops.stopCount].fold(0, (sum, n) => sum + n),
  );
}

/// 구간마다 열차가 서는 역 ([legStops]). [passes]면 정차역을 아는 애칭 열차의 구간에 지나는 역도 끼운다. 날짜를 모르고 이제 다니지 않는 열차는 언제의
/// 역을 지났는지 몰라 끼우지 않는다. [calls]는 경계마다의 판정이고, 두 역에 걸쳐 넘어간 계통이 어느 역에 서는지 본다. [on]은 날짜를 모르는 저장된 경로의 역을 셀 날([stopDay])이다.
List<LegStops> stopsOfLegs(Network network, Journey journey, List<LegMark> marks, {required List<BoundaryCall> calls, RouteTrains? trains, bool passes = false, DateSpan? on}) {
  final named = NamedTrains.of(network);
  ServiceHop? hop(int b) => b < 0 || b >= calls.length ? null : calls[b].hop;
  // 앉은 채 지나는 구간들을 함께 보아 그 갈래와 방향의 정차역만 쓴다(ひだ의 大阪 발착은 名古屋 발착보다 적게 선다)
  List<JourneyLeg> ridden(int i) {
    var first = i, last = i;
    while (first > 0 && trains!.joined(first - 1)) {
      first--;
    }
    while (last + 1 < journey.legs.length && trains!.joined(last)) {
      last++;
    }
    return journey.legs.sublist(first, last + 1);
  }

  return [
    for (final (i, mark) in marks.indexed)
      if (trains?.nameAt(i) == null)
        legStops(network, journey, i, mark, on: on, before: hop(i - 1), after: hop(i))
      else if (named.stopsOf(trains!.trains[i]!, date: journey.dated ? journey.day : null, legs: rideLegsOf(ridden(i))) case final stops)
        legStops(network, journey, i, mark,
            halts: stops?.groups,
            passes: passes &&
                (stops?.certain ?? false) &&
                (journey.dated || named.train(trains.trains[i]!)?.editions.lastOrNull?.period.ended == false),
            on: on,
            before: hop(i - 1),
            after: hop(i)),
  ];
}

/// 2번부터 1번과 견준 결과를 채운다.
List<ChoiceView> _compared(List<ChoiceView> choices) {
  if (choices.isEmpty) return choices;
  final base = [for (final s in choices.first.segments) s.key];
  for (final choice in choices.skip(1)) {
    final cmp = compareToFirst(base, [for (final s in choice.segments) s.key], choice.stops);
    choice
      ..diff = cmp.diff
      ..same = cmp.same;
  }
  return choices;
}

/// 이름이 같은 후보를 가르는 말. [via]면 그 후보만 서는 역(「무사시코스기 경유」), 아니면 계통의 그날 이름(「도쿄~고베」)이다.
/// [leg]는 그 역·계통이 있는 구간(법적 노선 구간) 번호다.
typedef ChoiceNote = ({String name, bool via, int leg});

/// 노선 이름과 갈아타는 역까지 똑같이 읽히는 후보들에 가르는 말을 붙인다. 앞 후보는 이름 그대로 두고 뒤 후보부터 붙인다:
/// 1. 그 후보만 서는 역이 있으면, 그런 역이 있는 첫 표시 구간에 그 역들의 가운데 역.
/// 2. 뒤 후보에 그런 역이 없으면 앞 후보에 붙인다.
/// 3. 어느 쪽에도 없으면(大阪→新大阪의 東海道本線과 梅田貨物線) 계통이 다른 첫 구간에 계통 이름.
void _tellApart(Network network, List<ChoiceView> choices, Map<String, String> names, Map<String, String> routeNames) {
  for (final choice in choices) {
    choice.notes = const {};
  }
  final same = <String, List<ChoiceView>>{};
  for (final choice in choices) {
    (same[choice.reading] ??= []).add(choice);
  }
  for (final twins in same.values.where((list) => list.length > 1)) {
    ({int segment, ChoiceNote note})? station(ChoiceView choice) {
      final passed = {
        for (final twin in twins)
          if (!identical(twin, choice))
            for (final step in twin.steps) network.groupOf(step.from),
      };
      final ends = {network.groupOf(choice.journey.legs.first.from), network.groupOf(choice.journey.legs.last.to)};
      for (final (k, segment) in choice.segments.indexed) {
        final own = [
          for (final step in choice.steps)
            if (step.leg >= segment.first && step.leg <= segment.last)
              if (!passed.contains(network.groupOf(step.from)) && !ends.contains(network.groupOf(step.from)) && names.containsKey(step.from))
                if (network.stopsOn(choice.journey.legs[step.leg].routeId, step.from, choice.journey.day)) step,
        ];
        if (own.isEmpty) continue;
        final middle = own[own.length ~/ 2];
        return (segment: k, note: (name: names[middle.from]!, via: true, leg: middle.leg));
      }
      return null;
    }

    ({int segment, ChoiceNote note})? route(ChoiceView choice) {
      final others = {for (final twin in twins) if (!identical(twin, choice)) for (final leg in twin.journey.legs) leg.routeId};
      for (final (k, segment) in choice.segments.indexed) {
        for (var i = segment.first; i <= segment.last; i++) {
          final id = choice.journey.legs[i].routeId;
          if (routeNames[id] case final name? when !others.contains(id)) return (segment: k, note: (name: name, via: false, leg: i));
        }
      }
      return null;
    }

    void put(ChoiceView choice, ({int segment, ChoiceNote note})? found) {
      if (found != null) choice.notes = {found.segment: found.note};
    }

    final later = twins.skip(1).toList();
    for (final choice in later) {
      put(choice, station(choice));
    }
    if (later.any((c) => c.notes.isEmpty)) put(twins.first, station(twins.first));
    final bare = twins.where((c) => c.notes.isEmpty).toList();
    if (bare.length < 2) continue;
    for (final choice in bare.skip(1)) {
      put(choice, route(choice));
    }
  }
}

/// 후보마다 다른 후보 모두가 지나지는 않는 정차역. 이름이 같은 후보를 가르는 말([_tellApart])에 쓸 이름을 미리 읽는다.
Set<String> _ownStations(Network network, List<ChoiceView> choices) {
  final passes = <String, int>{};
  for (final choice in choices) {
    for (final node in {for (final step in choice.steps) step.from}) {
      passes[node] = (passes[node] ?? 0) + 1;
    }
  }
  return {
    for (final MapEntry(key: node, value: count) in passes.entries)
      if (count < choices.length && network.isShown(node)) node,
  };
}

/// 후보 하나의 표시 자료.
final class ChoiceView {
  ChoiceView({
    required this.index,
    required this.journey,
    required this.calls,
    required this.labels,
    required this.marks,
    required this.segments,
    required this.stops,
    required this.combined,
    required this.estimated,
    required this.steps,
    required this.stopCount,
    this.ends = noEndWalks,
  });

  final int index;
  final Journey journey;
  final List<BoundaryCall> calls;
  final List<({String line, String from, String to})> labels;

  /// 구간 표시. 처음에는 처음 값(고른 계통 없음, 경계 처음 값)이고 [JourneyDisplay.applied]가 고른 계통을 반영한다.
  final List<LegMark> marks;
  final List<DisplaySegment> segments;
  final List<ChainStop> stops;

  /// 고른 출발역·도착역에서 걷기.
  final EndWalks ends;

  /// 경로 그림에서 갈래를 이어 더한 「조합 경로」다.
  final bool combined;

  /// km가 추정인 구간이 있다.
  final bool estimated;

  /// 칸 걸음(갈림 표시가 쓴다).
  final List<RouteStepKey> steps;

  /// 타고 나서 서는 역의 수(구간마다 더한 것, 걷는 환승은 세지 않음). 화면의 「n개 역」이다.
  final int stopCount;

  /// 1번과 다른 표시 구간(1번은 빈 집합).
  Set<int> diff = const {};

  /// 1번과 같아 접을 수 있는 표시 구간 묶음.
  Map<int, int> same = const {};

  /// 똑같이 읽히는 다른 후보와 가르는 말. 표시 구간 번호가 열쇠다([_tellApart]).
  Map<int, ChoiceNote> notes = const {};

  /// 목록에서 읽히는 글(노선 이름과 갈아타는 역). 가르는 말은 넣지 않는다.
  String get reading => [
        for (final end in [?ends.entry, ?ends.exit]) '${end.rail}→${end.name}',
        for (final (k, segment) in segments.indexed) ...[
          segment.name,
          if (k < stops.length && stops[k].mark != StopMark.stay) '${stops[k].name}→${stops[k].walkName ?? ''}',
        ],
      ].join('\n');

  int get meters => journey.meters;

  /// 화면의 「환승 n회」: 처음 값이 「내려서 환승함」인 표시 구간 경계 수. 지금 스위치 값으로는 [shownTransfersOf]다.
  /// 순위에 쓰는 수([rankingTransfers])와 다르다.
  int get shownTransfers => stops.where((s) => s.mark == StopMark.alight || s.mark == StopMark.through || s.mark == StopMark.walk).length;

  /// 그 가운데 직통 근거가 있는 수.
  int get throughs => stops.where((s) => s.mark == StopMark.through).length;
}

/// 질의의 후보 표시 전부. 조합 경로는 목록 끝이다.
final class JourneyDisplay {
  JourneyDisplay({
    required this.query,
    required this.choices,
    required this.first,
    required this.tree,
    required this.names,
    required this.lines,
    required this.serviceNames,
    required this.routeMarks,
    required this.sameNamed,
    required this.network,
    required this.naming,
    this.routeNames = const {},
    this.operators = const {},
    this.stored,
    this.storedPath,
  });

  /// [current] 자리에 오는, 후보가 아닌 저장된 경로.
  static const storedIndex = -1;

  final JourneyQuery query;
  final List<ChoiceView> choices;

  /// 전체 수정의 저장된 경로가 어느 후보와도 칸 열이 다를 때 그 표시와, 그림의 갈래를 이어 그 경로가 되면 그 갈래 열.
  final ChoiceView? stored;
  final List<int>? storedPath;

  /// 질의의 첫 후보(조합 검증의 날·상한 기준). 길이 없으면 null.
  final Journey? first;
  final RouteTree tree;

  /// 노드의 그날 이름(그림 노드·갈래 안 환승·사슬 경계).
  final Map<String, String> names;

  /// 법적 노선의 그날 이름.
  final Map<String, String> lines;
  final Map<String, String> serviceNames;
  final RouteMarks routeMarks;
  final SameNames sameNamed;
  final Network network;

  /// 법적 노선 이름 규칙과 계통의 그날 이름.
  final LineNaming naming;
  final Map<String, String> routeNames;

  /// 회사의 그날 이름.
  final Map<String, String> operators;

  /// 경로 [current](후보 번호 또는 [storedIndex])가 그림에서 지나는 갈래. 고른 것이 없으면 null이다.
  List<int>? pathOf(int? current) => switch (current) {
        null => null,
        storedIndex => storedPath,
        final c => c < tree.paths.length ? tree.paths[c] : null,
      };

  ChoiceView viewOf(int current) => current == storedIndex ? stored! : choices[current];

  /// 고른 계통·경계를 반영한 표시. [marks]는 칸 열([Journey.pathKey])마다의 구간 표시이고, [stored]는 저장된 경로다. 목록·그림·미니
  /// 그림·상세가 이 하나를 쓰므로 고른 계통의 이름·기호·색이 어디서나 같다.
  JourneyDisplay applied(
    Map<String, List<LegMark>> marks, {
    Map<String, RouteTrains> trains = const {},
    StoredView? stored,
  }) {
    final other = stored != null && indexOf(stored.journey) < 0 ? stored : null;
    if (other == null && !choices.any((c) => marks.containsKey(c.journey.pathKey) || trains.containsKey(c.journey.pathKey))) return this;
    final naming = other == null
        ? this.naming
        : LineNaming([
            for (final c in choices) ...seenLines(c.marks, c.labels),
            ...seenLines(other.marks, other.labels),
          ]);
    ChoiceView view(ChoiceView c, List<LegMark> marks) => _viewOf(
          network,
          index: c.index,
          journey: c.journey,
          calls: trains[c.journey.pathKey]?.calls ?? c.calls,
          trains: trains[c.journey.pathKey],
          labels: c.labels,
          marks: marks,
          combined: c.combined,
          estimated: c.estimated,
          steps: c.steps,
          ends: c.ends,
          stopCount: identical(marks, c.marks) && !trains.containsKey(c.journey.pathKey) ? c.stopCount : null,
          serviceNames: serviceNames,
          naming: naming,
          routeNames: routeNames,
          operators: operators,
        );
    final views = _compared([for (final c in choices) view(c, marks[c.journey.pathKey] ?? c.marks)]);
    _tellApart(network, views, names, routeNames);
    return JourneyDisplay(
      query: query,
      choices: views,
      first: first,
      tree: tree,
      names: names,
      lines: lines,
      serviceNames: serviceNames,
      routeMarks: routeMarks,
      sameNamed: sameNamed,
      network: network,
      naming: naming,
      routeNames: routeNames,
      operators: operators,
      stored: other == null
          ? null
          : _viewOf(
              network,
              index: storedIndex,
              journey: other.journey,
              calls: other.calls,
              trains: trains[other.journey.pathKey],
              labels: other.labels,
              marks: other.marks,
              combined: false,
              estimated: false,
              steps: const [],
              ends: noEndWalks,
              stopCount: other.stopCount,
              serviceNames: serviceNames,
              naming: naming,
              routeNames: routeNames,
              operators: operators,
            ),
      storedPath: other == null ? null : tree.pathOf(routeStepsOf(network, other.journey)),
    );
  }

  String nameOf(String node) => nameIn(names, node);

  /// 노드 [a]에서 내려 [b]에서 다시 타는 자리의 이름. 다른 역이면 걷는 표시를 단다.
  StopTitle changeName(String a, String b) => _changeName(network, names, a, b, _day);

  DateSpan? get _day => choices.firstOrNull?.journey.day;

  /// 접점 [junction]의 이름([_junctionName]). [current]는 지금 경로다.
  StopTitle junctionName(RouteJunction junction, int? current) => _junctionName(network, tree, names, junction, pathOf(current), _day);

  /// [junctionName]이 가질 수 있는 이름 모두. 그림이 이 폭을 비워, 경로를 바꿔도 자리가 그대로다.
  Set<StopTitle> junctionNames(RouteJunction junction) => {
        ..._junctionNames(network, tree, names, junction, _day),
        if (storedPath != null) junctionName(junction, storedIndex),
      };

  /// 경로 [journey]가 몇 번 후보인가(없으면 −1).
  int indexOf(Journey journey) => choices.indexWhere((c) => c.journey.pathKey == journey.pathKey);

  /// 고른 후보 [current]가 다른 후보의 길에서 벗어나는 첫 칸마다 그 자리와 후보를 적는다 (DESIGN §6.1).
  ForkMarks forksOf(int current) {
    final me = choices[current];
    final legs = me.journey.legs;
    final rows = <int, Set<int>>{};
    final atLeg = <int, Set<int>>{};
    for (final other in choices) {
      if (other.index == current) continue;
      final theirs = {for (final step in other.steps) step.key};
      for (var i = 0; i < me.steps.length; i++) {
        final mine = theirs.contains(me.steps[i].key);
        final before = i == 0 || theirs.contains(me.steps[i - 1].key);
        if (mine || !before) continue;
        final node = me.steps[i].from;
        var row = -1;
        if (node == legs.first.from) row = 0;
        for (var b = 0; b + 1 < legs.length && row < 0; b++) {
          if (legs[b].to == node || legs[b + 1].from == node) row = b + 1;
        }
        if (row >= 0) {
          (rows[row] ??= {}).add(other.index);
        } else {
          (atLeg[me.steps[i].leg] ??= {}).add(other.index);
        }
      }
    }
    return ForkMarks(rows, atLeg);
  }

  /// 갈래 [branch]의 계통 묶음 표시(타는 차례). [current]가 이 갈래를 지나면 그 경로의 표시(목록·상세 이름과 같게), 아니면 그 갈래를
  /// 지나는 후보가 모두 같은 계통이면 그 계통, 아니면 법적 노선이다. 이름과 기호·색은 늘 같은 것의 것이다. 이어진 같은 계통 묶음은
  /// 하나로 합친다.
  List<FigureRun> runsOf(int branch, {int? current}) {
    final b = tree.branches[branch];
    final lit = pathOf(current)?.contains(branch) ?? false;
    final owners = lit ? [viewOf(current!)] : [for (final c in b.candidates.toList()..sort()) choices[c]];
    final out = <FigureRun>[];
    for (final run in b.runs) {
      final seen = [
        for (final owner in owners)
          if (_legOf(owner, run) case final leg?) (mark: owner.marks[leg], line: owner.labels.elementAtOrNull(leg)?.line),
      ];
      final head = seen.firstOrNull;
      final service = head?.mark.serviceId;
      final agreed = service != null && seen.every((m) => m.mark.serviceId == service);
      final hues = _hueOf(agreed ? head!.mark.stretches : head?.mark.legalStretches ?? const [], run);
      final whole = agreed ? head!.mark.whole : head?.mark.legalWhole;
      final piece = FigureRun(
        key: agreed ? 's:$service' : 'l:${run.lineId}:${run.routeId}',
        name: shownLineName(
          service: agreed ? serviceNames[service] : null,
          line: naming.of(head?.line ?? nameIn(lines, run.lineId), routeNames[run.routeId]),
        ).name,
        hues: hues,
        whole: whole,
        code: agreed ? head!.mark.code : head?.mark.legalCode,
        shape: agreed ? head!.mark.shape : head?.mark.legalShape,
        emblem: agreed ? head!.mark.emblem : head?.mark.legalEmblem,
        from: run.from,
        to: run.to,
        meters: run.meters,
      );
      if (agreed && out.isNotEmpty && out.last.key == piece.key && network.sameStation(out.last.to, piece.from)) {
        final prev = out.removeLast();
        out.add(prev.joined(piece));
      } else {
        out.add(piece);
      }
    }
    return out;
  }

  /// 구간의 색 토막 [stretches]에서 갈래의 묶음 [run]이 지나는 부분.
  List<HueSpan> _hueOf(List<LegStretch> stretches, RouteRun run) {
    final out = <HueSpan>[];
    var inside = false;
    for (final stretch in stretches) {
      var at = stretch.from;
      for (final id in stretch.edges) {
        final edge = network.edges[id]!;
        if (at == run.from) inside = true;
        if (inside) out.add((meters: edge.meters, color: stretch.color));
        at = edge.from == at ? edge.to : edge.from;
        if (inside && at == run.to) return joinHues(out);
      }
    }
    return [(meters: run.meters, color: chipHue(stretches.hues, null))];
  }

  int? _legOf(ChoiceView choice, RouteRun run) {
    final journey = choice.journey;
    for (var i = 0; i < journey.legs.length; i++) {
      if (journey.legs[i].routeId != run.routeId) continue;
      final edges = i < journey.edges.length ? journey.edges[i] : const <String>[];
      if (edges.isEmpty) continue;
      // 그 묶음의 첫 걸음 노드가 이 구간 안에 있으면 이 구간이다
      if (journey.legs[i].from == run.from || edges.any((id) => network.edges[id]?.from == run.from || network.edges[id]?.to == run.from)) {
        return i;
      }
    }
    return null;
  }
}

/// 경로 그림 갈래의 계통 묶음 하나.
final class FigureRun {
  const FigureRun({
    required this.key,
    required this.name,
    required this.from,
    required this.to,
    required this.meters,
    required this.hues,
    this.whole,
    this.code,
    this.shape,
    this.emblem,
  });

  final String key;
  final String name;
  final String from;
  final String to;
  final int meters;

  /// 막대의 색 토막(타는 차례, 하나 이상).
  final List<HueSpan> hues;

  /// 노선 전체에 준 제 색([LegMark.whole]).
  final int? whole;

  /// 이름 앞 칩의 색([chipHue]).
  int? get color => chipHue(hues, whole);
  final String? code;
  final String? shape;
  final LineEmblem? emblem;

  FigureRun joined(FigureRun next) =>
      FigureRun(
          key: key, name: name, from: from, to: next.to, meters: meters + next.meters, hues: joinHues([...hues, ...next.hues]), whole: whole, code: code, shape: shape, emblem: emblem);
}

/// 경로 그림에서 이어 더한 조합 경로(경계 판정 포함).
typedef ComboRoute = ({Journey journey, List<BoundaryCall> calls});

/// 질의마다 더한 조합 경로. 질의가 바뀌면 새로 시작한다.
final journeyCombosProvider = NotifierProvider.autoDispose.family<JourneyCombos, List<ComboRoute>, JourneyQuery>(JourneyCombos.new);

final class JourneyCombos extends Notifier<List<ComboRoute>> {
  JourneyCombos(this.query);

  final JourneyQuery query;

  @override
  List<ComboRoute> build() => const [];

  /// 조합 경로를 끝에 더한다. 이미 있는 칸 열이면 더하지 않는다.
  void add(ComboRoute route) {
    if (state.any((r) => r.journey.pathKey == route.journey.pathKey)) return;
    state = [...state, route];
  }
}

/// 질의의 후보 표시. 후보를 다 찾을 때까지 기다린다. 낡은 질의면 null이다.
final journeyDisplayProvider = FutureProvider.autoDispose.family<JourneyDisplay?, JourneyQuery>((ref, query) async {
  final answer = await ref.watch(journeyChoicesProvider(query).future);
  if (answer == null) return null;
  final combos = ref.watch(journeyCombosProvider(query));
  final network = ref.watch(networkProvider);
  final book = ref.watch(nameBookOnProvider(query.span?.hi));
  final nodeNames = ref.watch(nodeNamesOnProvider);
  final (marks, sameNamed, serviceNames) =
      await (ref.watch(routeMarksProvider.future), ref.watch(sameNamedProvider.future), ref.watch(serviceNamesProvider.future)).wait;
  final listed = answer.choices.all;
  final journeys = [for (final c in listed) c.journey, for (final c in combos) c.journey];
  final calls = [...answer.calls, for (final c in combos) c.calls];
  final labels = [for (final journey in journeys) await ref.watch(legLabelsProvider(journey).future)];
  final ends = [for (final journey in journeys) await ref.watch(endWalksProvider(journey).future)];
  final summaries = summarizeChoices(network, journeys, calls, viaLabels: answer.choices.viaLabels);
  final marksOf = [
    for (final (c, journey) in journeys.indexed) legMarks(network, journey, calls[c], marks: marks, sameNamed: sameNamed),
  ];
  final naming = LineNaming([for (var c = 0; c < journeys.length; c++) ...seenLines(marksOf[c], labels[c])]);
  final choices = _compared([
    for (final (c, journey) in journeys.indexed)
      _viewOf(
        network,
        index: c,
        journey: journey,
        calls: calls[c],
        labels: labels[c],
        marks: marksOf[c],
        combined: c >= listed.length,
        estimated: summaries[c].estimated,
        steps: routeStepKeys(network, journey),
        ends: ends[c],
        serviceNames: serviceNames,
        naming: naming,
        routeNames: book.routes,
        operators: book.operators,
      ),
  ]);
  final day = journeys.isEmpty ? null : journeys.first.day;
  RouteTree draw([Map<String, double> widths = const {}]) => journeys.length < 2
      ? RouteTree.empty
      : buildRouteTree(network, journeys, from: query.from, to: query.to, via: query.via, day: day, nodeWidths: widths);
  // 갈래와 노드를 먼저 정하고, 노드 이름이 다 들어가게 자리를 다시 푼다
  final shape = draw();
  final nodes = {
    for (final band in shape.bands)
      for (final junction in band) ...[junction.node, ...junction.places],
  };
  final wanted = <String>{
    ...nodes,
    for (final branch in shape.branches)
      for (final run in branch.runs) ...[run.from, run.to],
    if (choices.length > 1) ..._ownStations(network, choices),
  };
  final names = wanted.isEmpty ? const <String, String>{} : await nodeNames(wanted, date: query.span?.hi);
  final tree = draw({
    for (final band in shape.bands)
      for (final junction in band)
        junction.node: _junctionNames(network, shape, names, junction, day).map(figureNameLanes).reduce(math.max),
  });
  _tellApart(network, choices, names, book.routes);
  final first = answer.choices.first;
  return JourneyDisplay(
    query: query,
    choices: choices,
    first: first is Journey ? first : null,
    tree: tree,
    names: names,
    lines: book.lines,
    serviceNames: serviceNames,
    routeMarks: marks,
    sameNamed: sameNamed,
    network: network,
    naming: naming,
    routeNames: book.routes,
    operators: book.operators,
  );
});

/// 후보 밖 조합을 검증한다(작업 isolate, 못 띄웠으면 UI isolate). 낡은 질의·실패면 null이다 (DESIGN §6.1).
final comboVerifierProvider = Provider<Future<ComboAnswer?> Function(JourneyQuery query, List<ComboStep> steps, Journey first)>(
  (ref) => (query, steps, first) async {
    try {
      final worker = ref.read(journeyWorkerProvider).value;
      if (worker != null) return await worker.verify(query, steps, first: first);
      return await computeCombo(ref.read(networkProvider), ref.read(journeyLinksProvider), query, steps, first: first);
    } on Object {
      return null;
    }
  },
);
