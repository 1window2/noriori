part of 'journey_finder.dart';

// 한 번에 기록의 경로 후보 (DESIGN §6.1). 첫 후보([planJourney]) 위에, 같은 그날 망·같은 규칙으로
// 비용 종류(alt·trunk)와 뺀 칸만 바꿔 찾은 다른 길을 고른다. 문턱·상수는 이 파일 맨 위 한 곳에만 둔다.

/// 후보 수 상한(첫 후보·형제 포함).
const choiceLimit = 5;

/// 경유역 수 상한. 경유 3곳이면 후보를 다시 찾는 데 400~480 ms가 들고, 더 넣으면 길이 하나로 굳는다.
const maxVia = 3;

/// 다른 후보를 찾을 때 찾기 수 상한(뿌리 두 번 포함). 경유가 많을수록 찾기 한 번이 무거워 줄인다.
/// 경유 3곳 장거리에서 16·12·8번이 983·725·459 ms였다. 16을 8로 줄이면 표본 가운데 東京>名古屋>新大阪에서 후보 1개,
/// 東京>長野>金沢>京都>博多에서 2개를 잃는다.
int choiceBudget(int viaCount) => switch (viaCount) {
      0 => 16,
      1 => 12,
      _ => 8,
    };

/// 근소한 변형: 이미 고른 후보와 겹치지 않는 자기 거리가 이 비율보다 작으면 버린다. 수의 까닭은 기록에 없다.
const nearMinShare = 0.10;

/// 근소한 변형: 겹치지 않는 자기 거리가 이 거리보다 짧고 [nearOwnShare]보다 작으면 버린다. 수의 까닭은 기록에 없다.
const nearOwnMeters = 3000;
const nearOwnShare = 0.25;

/// 거리 상한: 첫 후보 `C_alt`에 min(max([capMeters], `C_alt` × [capShare]), [capMax])를 더한 값. 수의 까닭은 기록에 없다.
const capMeters = 6000;
const capShare = 0.5;
const capMax = 100000;

/// 新幹線 줄기 자리: 新幹線 거리가 전체의 이 비율 이상이어야 한다. 수의 까닭은 기록에 없다.
const trunkShare = 0.5;

// ── 新幹線 규칙 (DESIGN §6.1 「1번 고르기」, 사용자 결정 2026-12-22) ──

/// 新幹線 없는 길의 실제 거리가 이보다 짧으면 新幹線 길은 환승이 늘지 않을 때만 1번이다(사용자 결정: 100 km).
const preferMinMeters = 100000;

/// 新幹線 길은 新幹線 없는 길보다 G가 이만큼(분) 이상 작아야 1번이다. 단축 비율과 돌아가는 거리는 보지 않는다. 비율(40%)을 두면 横浜→福島처럼
/// 끝을 재래선으로 가는 길이 100분을 줄이고도 2번에 남고, 거리 상한을 두면 仙台→新潟(大宮 경유)처럼 돌아가도 빠른 길이 빠진다.
const preferMinutes = 30;

/// 1번으로 올리지 않는 新幹線 줄기의 거리 상한(뿌리 찾기와 줄기 자리): 첫 후보 `C_alt`에 max([capMeters], `C_alt` × 이 비율)을 더한다.
/// 다른 후보의 상한([capMax] 머리)과 달리 머리가 없다. 장거리에서 東京·大阪를 돌아가는 新幹線 줄기도 후보가 된다. 머리를 두면
/// 장거리 59쌍 가운데 15쌍에 줄기 후보가 없었다.
const trunkCapShare = 0.5;

/// G의 종별 속도(km/h). 시각표가 없어 두 길의 큰 차이만 보는 근사다. 출처가 있는 값이 아니다.
const shinkansenKmh = 200;
const railKmh = 50;
const subwayKmh = 37;
const transitKmh = 30;
const tramKmh = 15;
const cableKmh = 10;
const otherKmh = 20;

/// 일반화 시간 G에서 구조 환승 한 번과 다른 역까지 걷는 1분의 무게(분). 国土交通省 「鉄道プロジェクトの評価手法マニュアル」 2026년판 139쪽. 환승의 10분은
/// 걸리는 시간이 아니라 갈아타기를 꺼리는 정도다.
const transferMinutes = 10;
const walkWeight = 2;

/// 1번이 아닌 후보의 짧은 新幹線 토막([_ShortRuns])을 다시 찾는 횟수. 토막이 둘씩 걸린 길도 세 번이면 풀린다.
const shortRunRetries = 3;

/// 이보다 긴 新幹線 토막은 재래선 길을 찾지 않고 둔다. 100 km면 재래선보다 한 시간 넘게 빨라 견줄 것이 없다.
const shortRunMeters = 100000;

/// 두 끝을 모두 열차로 잇는 길은, 끝에서 걷는 길([EndpointWalk])에 1번을 내줘도 G가 이만큼(분)까지만 크면 목록에 남긴다. 그 역의 열차를 타려던
/// 사람이 고를 자리다. 상한이 없으면 上今市→日光에 小山을 도는 124 km 길이 붙는다.
const exactMinutes = 60;

/// 고리 계통의 선로를 환승 없이 한쪽으로 도는 후보는, 같은 고리를 반대쪽으로 도는 열차의 거리보다 이 배수를 넘게 길면 목록에 두지 않는다. 이 안이면 자리 하나를
/// 보장한다. 경유역이 있으면 이 규칙을 보지 않는다: 먼 쪽의 역을 골랐으면 먼 쪽으로 가려는 것이다.
const loopFarShare = 1.5;

/// 후보가 목록에 든 까닭.
enum ChoiceSlot {
  /// 첫 후보(기본 길).
  first,

  /// 운행계통 이음을 환승으로 세지 않는 기준의 가장 짧은 길.
  alt,

  /// 新幹線 밖에서 탄 거리가 가장 적은 길(新幹線 줄기).
  trunk,

  /// 환승이 첫 후보보다 적은 길 가운데 가장 나은 것.
  minT,

  /// 같은 역 사이를 新幹線과 재래선이 나란히 잇는 다른 판.
  sibling,

  /// 그 밖의 서로 다른 길.
  plain,
}

/// 후보 하나.
final class JourneyChoice {
  const JourneyChoice(this.journey, this.slot);

  final Journey journey;
  final ChoiceSlot slot;
}

/// 질의 하나의 후보들.
final class JourneyChoices {
  const JourneyChoices({required this.first, this.others = const [], this.viaLabels = const {}, this.promoted = false});

  /// 첫 후보 또는 길이 없는 까닭.
  final JourneyResult first;

  /// 다른 후보. 목록 차례다. [promoted]면 맨 앞이 1번으로 올린 新幹線 줄기다.
  final List<JourneyChoice> others;

  /// 화면에서 같아 보이는 후보와, 한 고리를 서로 반대쪽으로 도는 후보를 가를 「갈림 역」 노드. 열쇠는 [Journey.pathKey]다.
  final Map<String, String> viaLabels;

  /// 新幹線 줄기를 1번(기본 후보)으로 올렸다 ([planJourneyDefault]와 같은 판정). 첫 후보는 2번이 된다.
  final bool promoted;

  /// 목록 차례의 모든 후보: 기본 후보가 맨 앞이다. 올리지 않았으면 첫 후보, 올렸으면 新幹線 줄기 다음에 첫 후보다.
  /// 길이 없으면 비어 있다.
  List<JourneyChoice> get all => [
        if (promoted && others.isNotEmpty) others.first,
        if (first case final Journey journey) JourneyChoice(journey, ChoiceSlot.first),
        ...(promoted ? others.skip(1) : others),
      ];

  /// 기본 후보(목록 1번). 길이 없으면 null이다.
  Journey? get preferred {
    final list = all;
    return list.isEmpty ? null : list.first.journey;
  }

  /// [choice]의 갈아타는 역을 곧장 넘어가는 길 [way]를 넣는다. 자리가 있으면 바로 뒤에, 없으면 그 자리에 둔다: 같은 선로를 덜 갈아타고 더 짧게 간다.
  /// 1번은 바꾸지 않는다.
  JourneyChoices straightened(JourneyChoice choice, Journey way) {
    if (all.any((other) => other.journey.pathKey == way.pathKey || other.journey.savedKey == way.savedKey)) return this;
    final room = all.length < choiceLimit;
    if (!room && promoted && identical(others.first, choice)) return this;
    return JourneyChoices(
      first: first,
      others: [
        for (final other in others)
          if (!identical(other, choice)) other else ...[if (room) other, JourneyChoice(way, room ? ChoiceSlot.plain : other.slot)],
      ],
      viaLabels: viaLabels,
      promoted: promoted,
    );
  }
}

/// 기본 후보 고르기의 결과 (DESIGN §6.1). 화면 isolate가 첫 후보를 바로 보일 때와 작업 isolate의 목록이 같은 답을 내게
/// 둘 다 이 판정을 쓴다.
final class JourneyDefault {
  const JourneyDefault({required this.first, this.trunk, this.promoted = false});

  /// 첫 후보([planJourney]와 같음). 新幹線 길이 G로 이겼으면 新幹線 없는 길이다.
  final JourneyResult first;

  /// 첫 후보보다 G가 작은 新幹線 길. 없으면 null이다.
  final Journey? trunk;

  /// [trunk]가 1번이다.
  final bool promoted;

  /// 기본 후보: 올렸으면 新幹線 길, 아니면 첫 후보(또는 길이 없는 까닭).
  JourneyResult get preferred => promoted ? trunk! : first;
}

/// 기본 후보를 고른다. G가 가장 작은 길이 1번이고, 그것이 新幹線을 타면 新幹線 없는 길과 견주는 규칙([_worthShinkansen])을 지나야 한다.
/// [JourneyChoiceRun]이 같은 판정([_planFirst])을 쓰므로 목록의 1번과 같다.
JourneyDefault planJourneyDefault(
  Network network,
  String from,
  String to, {
  DateSpan? date,
  required String today,
  List<String> via = const [],
  List<bool> viaChange = const [],
}) {
  final plan = _planFirst(network, from, to, date: date, today: today, via: via, viaChange: viaChange);
  return JourneyDefault(first: plan.result, trunk: plan.fast, promoted: plan.promoted);
}

/// 일반화 시간 G(분): 타는 시간(구간 거리 ÷ 종별 속도) + 구조 환승 × [transferMinutes] + 다른 역까지 걷는 시간([Network.walkMinutes]) × [walkWeight].
/// 같은 역 안에서 걷는 시간과 요금은 자료가 없어 넣지 않는다.
double estimatedMinutes(Network network, Journey journey) {
  // 속도마다 거리를 모아 한 번에 나눈다: 같은 거리를 같은 속도로 가는 두 길은 구간이 어떻게 나뉘어도 값이 똑같다
  final metersAt = SplayTreeMap<int, int>();
  final ends = [?journey.entry, ?journey.exit];
  var walked = ends.fold(0, (sum, walk) => sum + walk.minutes);
  for (final (i, leg) in journey.legs.indexed) {
    if (i > 0) walked += network.walkMinutes(journey.legs[i - 1].to, leg.from) ?? 0;
    // 노선과 다른 속도로 달리는 칸(福武線의 鉄道 구간)은 따로 잰다. 나머지는 구간 거리 그대로다
    var rest = leg.meters;
    for (final edge in i < journey.edges.length ? journey.edges[i] : const <String>[]) {
      if (network.data.edgeTypes[edge] == null) continue;
      final whole = network.edges[edge]!.meters;
      final meters = whole < rest ? whole : rest;
      rest -= meters;
      metersAt.update(_kmhOf(network, leg.lineId, edge), (sum) => sum + meters, ifAbsent: () => meters);
    }
    if (rest > 0) metersAt.update(_kmhOf(network, leg.lineId), (sum) => sum + rest, ifAbsent: () => rest);
  }
  final minutes = metersAt.entries.fold(0.0, (sum, at) => sum + at.value / 1000 / at.key * 60);
  return minutes + rankingTransfers(network, journey) * transferMinutes + walked * walkWeight;
}

/// 노선 종별 속도. [edge]가 노선과 다른 종별로 적힌 칸([NetworkData.edgeTypes])이면 그 종별이다. 종별을 모르는 노선(손으로 만든 선로망)은
/// 재래선으로 본다.
int _kmhOf(Network network, String lineId, [String? edge]) {
  if (network.data.shinkansenLines.contains(lineId)) return shinkansenKmh;
  return switch (network.data.edgeTypes[edge] ?? network.data.lineTypes[lineId]) {
    null || 'rail' => railKmh,
    'subway' => subwayKmh,
    'monorail' || 'agt' || 'guideway_bus' || 'maglev' => transitKmh,
    'tram' || 'trolley' => tramKmh,
    'cable' => cableKmh,
    _ => otherKmh,
  };
}

/// 단계형 후보 찾기. [step]마다 찾기 하나를 돈다. 작업 isolate가 step 사이에 세대 번호로 취소를 본다 (DESIGN §6.1).
final class JourneyChoiceRun {
  JourneyChoiceRun(
    Network network,
    String from,
    String to, {
    DateSpan? date,
    required String today,
    List<String> via = const [],
    List<bool> viaChange = const [],
  }) : this._(network, from, to, date, today, via, viaChange, _Ask.of(network, via, viaChange),
            _planFirst(network, from, to, date: date, today: today, via: via, viaChange: viaChange));

  JourneyChoiceRun._(this.network, this.from, this.to, this.date, this.today, this.via, this.viaChange, this._ask, _First plan)
      : first = plan.result,
        _fast = plan.fast,
        _promoted = plan.promoted,
        _pushed = plan.pushed {
    _steps = _run().iterator;
  }

  final Network network;
  final String from;
  final String to;
  final DateSpan? date;
  final String today;
  final List<String> via;
  final List<bool> viaChange;
  final _Ask _ask;

  /// 첫 후보. [planJourney]와 같다.
  final JourneyResult first;

  /// 첫 후보보다 G가 작은 新幹線 길과, 그것이 1번인지.
  final Journey? _fast;
  final bool _promoted;

  /// 1번 자리를 내준 길들.
  final List<Journey> _pushed;

  late final Iterator<void> _steps;
  JourneyChoices? _result;

  /// 다른 후보를 찾는 데 쓴 찾기 수.
  int searches = 0;

  /// 찾기 하나를 돈다. 더 할 것이 없으면(끝났으면) false다.
  bool step() {
    if (_result != null) return false;
    _steps.moveNext();
    return _result == null;
  }

  /// 끝까지 돈 뒤의 후보.
  JourneyChoices get result {
    final result = _result;
    if (result == null) throw StateError('후보 찾기가 끝나지 않았다');
    return result;
  }

  Iterable<void> _run() sync* {
    final first = this.first;
    // 길이 없거나 모든 날의 망(②)으로 넓혀 찾았으면 다른 후보는 없다
    if (first is! Journey || first.day == null) {
      _result = JourneyChoices(first: first);
      return;
    }
    final day = first.day;
    // 날짜가 있으면 다른 후보는 운휴를 뺀 망만 본다. 날짜 모름(①·①½)은 첫 후보처럼 운휴도 지난다 (H5)
    final allow = !first.dated;
    _Found? search(_Ask ask) {
      searches++;
      return _search(network, from, to, day, date, dated: first.dated, allowSuspended: allow, ask: ask);
    }

    final short = _ShortRuns(
      network,
      chosen: {for (final node in [from, to, ...via]) network.groupOf(node)},
      search: (a, b, ask) => _search(network, a, b, day, date, dated: first.dated, allowSuspended: allow, ask: ask),
    );
    final lead = _promoted ? _fast : null;
    final loops = via.isEmpty ? _Loops(network, day!) : null;
    final pick = _Pick(network, first, lead: lead, short: short, exact: _exactOf(lead ?? first), loops: loops);
    // 짧은 新幹線 토막이 걸리면 길째 버리지 않고 그 칸만 빼고 다시 찾는다. 긴 토막은 남는다(中山→上野의 新横浜–東京)
    Journey? firm(Journey? way, _Ask ask) {
      final cut = <String>{};
      for (var again = 0; way != null; again++) {
        final weak = short.weakIn(way);
        if (weak.isEmpty) return way;
        if (again == shortRunRetries) return null;
        cut.addAll(weak);
        way = _once(network, ask.copy(banned: {...cut}), search);
      }
      return null;
    }

    final budget = choiceBudget(via.length);
    final altAsk = _ask.copy(kind: _CostKind.alt);
    final rawAlt = _once(network, altAsk, search);
    final alt = firm(rawAlt, altAsk);
    yield null;
    final trunkAsk = _ask.copy(kind: _CostKind.trunk, cap: pick.trunkCap);
    final rawTrunk = lead ?? _fast ?? _once(network, trunkAsk, search);
    final trunk = lead ?? firm(rawTrunk, trunkAsk);
    yield null;
    final found = <Journey>[];
    final queue = <(Journey, Set<String>)>[];
    final queued = <String>{};
    // 토막이 걸린 길도 뿌리로는 쓴다. 목록에는 오르지 못하지만([_Pick.choose]) 그 칸을 빼야 나오는 길이 있다(東京→鶴見의 品鶴線)
    for (final root in [alt, trunk, rawAlt, rawTrunk]) {
      if (root == null || !pick.sane(root) || !queued.add(root.pathKey)) continue;
      found.add(root);
      queue.add((root, const {}));
    }
    final tried = <String>{};
    String keyOf(Set<String> edges) => (edges.toList()..sort()).join(',');
    // 이미 찾은 길을 되가져온 찾기 수
    var again = 0;
    Iterable<void> widen(int most) sync* {
      while (queue.isNotEmpty && searches < most) {
        queue.sort((x, y) => _byCost(x.$1, y.$1));
        final item = queue.first;
        for (final leg in _runsOf(network, item.$1)) {
          var banned = {...item.$2, ...leg.edges};
          if (tried.contains(keyOf(banned))) continue;
          if (searches >= most) return;
          tried.add(keyOf(banned));
          var next = search(altAsk.copy(banned: banned))?.journey;
          yield null;
          for (var cut = 0; next != null && cut < shortRunRetries && searches < most; cut++) {
            final weak = short.weakIn(next);
            if (weak.isEmpty) break;
            banned = {...banned, ...weak};
            next = tried.add(keyOf(banned)) ? search(altAsk.copy(banned: banned))?.journey : null;
            yield null;
          }
          final way = next;
          if (way == null || !pick.sane(way)) continue;
          if (found.any((other) => other.pathKey == way.pathKey)) again++;
          queue.add((way, banned));
          found.add(way);
        }
        queue.remove(item);
      }
    }

    // 첫 자리를 내준 길은 환승·거리 상한으로 빼지 않는다: 그 상한은 바뀐 첫 후보에서 잰 것이다
    final pushed = _pushed.where((journey) => !_revisits(network, journey));
    yield* widen(budget);
    // 고리의 한쪽만 찾았으면 반대쪽도 찾는다. 노면전차처럼 갈림목이 많은 곳에서는 넓혀 찾기가 닿기 전에 찾기 수가 끝난다
    if (loops != null) {
      // 가까운 쪽을 아직 찾지 못했으면 그것부터 찾는다. 갈아타는 길이 많은 도심에서는 넓혀 찾기의 차례가 방향마다 달라, 한 방향에서만 찾기 수가 먼저 끝난다
      for (final near in loops.missing(from, to, [first, ...found])) {
        if (loops.metersOf(near) > pick.cap) continue;
        final way = search(altAsk.copy(only: {for (final step in near) _onlyKey(step.edge, step.route)}))?.journey;
        yield null;
        if (way != null && pick.sane(way) && loops.rideOf(way) != null && !found.any((other) => other.pathKey == way.pathKey)) found.add(way);
      }
      for (final near in {first, ...found}.toList()) {
        final ride = loops.rideOf(near);
        final far = ride?.opposite;
        if (ride == null || far == null || loops.metersOf(far) < ride.meters || loops.metersOf(far) > ride.meters * loopFarShare) continue;
        final way = search(altAsk.copy(only: {for (final step in far) _onlyKey(step.edge, step.route)}))?.journey;
        yield null;
        if (way != null && pick.sane(way) && loops.rideOf(way) != null && !found.any((other) => other.pathKey == way.pathKey)) found.add(way);
        break;
      }
    }
    final one = [...found, ...pushed];
    var result = pick.choose(alt, trunk, [one]);
    // 자리가 남으면 아는 길만 되가져온 찾기만큼 더 찾는다. 앞에서 찾은 길이 자리를 먼저 받는다. 다만 新幹線 거리가 더 긴 형제가 새로 나오면
    // 형제 자리가 바뀌고, 화면에서 새 길과 가를 수 없는 길은 싼 쪽만 남는다
    if (result.all.length < choiceLimit) {
      final before = found.length;
      yield* widen(searches + again);
      if (found.length > before) result = pick.choose(alt, trunk, [one, found.sublist(before)]);
    }
    // 구간을 통째로 빼면 앞뒤의 함께 쓰는 선로까지 빠져, 가운데에서 갈라졌다 같은 노선으로 돌아오는 길을 찾지 못한다(松山→宇和島의 内子).
    // 후보가 첫 후보 하나뿐이면 갈림목 사이 토막만 하나씩 빼 본다. 찾기 수 상한은 그대로이고, 걷는 거리까지 쳐서 첫 후보보다 짧은
    // 길만 더한다. 긴 길까지 받으면 노면전차처럼 갈림목이 많은 곳에서 돌아가는 길이 목록에 쏟아진다
    if (result.all.length == 1) {
      final shorter = <Journey>[];
      for (final section in _sectionsOf(network, first)) {
        if (searches >= budget) break;
        if (!tried.add(keyOf(section))) continue;
        final next = search(_ask.copy(kind: _CostKind.alt, cap: pick.cap, banned: section))?.journey;
        yield null;
        if (next != null && _metersWithWalks(network, next) < _metersWithWalks(network, first) && pick.sane(next)) shorter.add(next);
      }
      if (shorter.isNotEmpty) result = pick.choose(alt, trunk, [one, shorter]);
    }
    // 삼각선 꼴의 역에서 갈아타는 후보에는, 그 역에 들르지 않고 곧장 넘어가는 길도 있다(伊勢中川의 中川短絡線). 넓혀 찾기는 서지 않는 분기점도 갈아타기로
    // 쳐서 곧장 가는 길이 더 비싸 놓친다. 그 후보의 선로와 두 분기점을 잇는 계통만으로 다시 찾는다
    for (final choice in result.others) {
      for (final corner in _cornersOf(network, choice.journey)) {
        final way = search(altAsk.copy(only: corner))?.journey;
        yield null;
        if (way != null && pick.straightens(way, choice.journey)) result = result.straightened(choice, way);
      }
    }
    _result = result;
  }

  /// 1번 [lead]가 끝에서 걸으면, 걷지 않고 두 끝을 열차로 잇는 가장 나은 길. [exactMinutes]보다 더 걸리면 null이다.
  Journey? _exactOf(Journey lead) {
    if (!lead.walksEnds) return null;
    final found = _planFirst(network, from, to, date: date, today: today, via: via, viaChange: viaChange, ends: false).lead;
    if (found is! Journey || found.day != lead.day || _revisits(network, found)) return null;
    return estimatedMinutes(network, found) - estimatedMinutes(network, lead) <= exactMinutes ? found : null;
  }
}

/// 1번이 아닌 후보의 짧은 新幹線 토막 (DESIGN §6.1). 내리지 않고 잇달아 탄 新幹線이 한 토막이다. 토막마다, 그 두 역을 新幹線 없이 가장 빨리 잇는
/// 길로 바꾼 것보다 G가 [transferMinutes]를 넘게 작아야 한다. 新幹線 없이는 갈 수 없는 토막과, 두 끝을 모두 사용자가 고른 토막은 보지 않는다.
final class _ShortRuns {
  _ShortRuns(this.network, {required this.chosen, required this.search});

  final Network network;

  /// 고른 역(출발·도착·경유)의 묶음.
  final Set<String> chosen;
  final _Found? Function(String from, String to, _Ask ask) search;
  final _plain = <(String, String), Journey?>{};
  final _weak = <String, Set<String>>{};

  /// 걸리는 토막들의 칸. 비어 있으면 후보로 둘 수 있다.
  Set<String> weakIn(Journey journey) => _weak.putIfAbsent(journey.pathKey, () => {
        for (final (:first, :last) in _runs(journey))
          if (!_earns(journey, first, last))
            for (var i = first; i <= last; i++) ...journey.edges[i],
      });

  List<({int first, int last})> _runs(Journey journey) {
    final shinkansen = network.data.shinkansenLines;
    final out = <({int first, int last})>[];
    for (final (i, leg) in journey.legs.indexed) {
      if (!shinkansen.contains(leg.lineId)) continue;
      if (out.isNotEmpty && out.last.last == i - 1 && !_changesAt(network, journey, i - 1)) {
        out.add((first: out.removeLast().first, last: i));
      } else {
        out.add((first: i, last: i));
      }
    }
    return out;
  }

  bool _earns(Journey journey, int first, int last) {
    final from = journey.legs[first].from;
    final to = journey.legs[last].to;
    if (chosen.contains(network.groupOf(from)) && chosen.contains(network.groupOf(to))) return true;
    if ([for (var i = first; i <= last; i++) journey.legs[i].meters].fold(0, (sum, m) => sum + m) >= shortRunMeters) return true;
    final plain = _plain.putIfAbsent(
        (from, to),
        () => _once(network, const _Ask(kind: _CostKind.timed, shinkansen: false, walk: _joinedWalks),
            (ask) => search(from, to, ask)));
    if (plain == null) return true;
    return estimatedMinutes(network, _replaced(journey, first, last, plain)) - estimatedMinutes(network, journey) > transferMinutes;
  }

  /// 구간 [first]부터 [last]까지를 [plain]으로 바꾼 길. G를 재는 데만 쓴다.
  Journey _replaced(Journey journey, int first, int last, Journey plain) {
    final legs = [...journey.legs.take(first), ...plain.legs, ...journey.legs.skip(last + 1)];
    final tail = first + plain.legs.length;
    // 새 경계가 어느 길의 몇째 경계였는가. 바꾼 토막의 두 끝은 새로 생긴 경계다
    (Journey, int)? was(int i) => i < first - 1
        ? (journey, i)
        : i >= tail
            ? (journey, i - tail + last + 1)
            : i >= first && i < tail - 1
                ? (plain, i - first)
                : null;
    return Journey(
      legs,
      day: journey.day,
      dated: journey.dated,
      seams: [
        for (var i = 0; i + 1 < legs.length; i++)
          switch (was(i)) { null => null, (final of, final at) => of.seamAt(at) },
      ],
      viaSplits: [
        for (var i = 0; i + 1 < legs.length; i++)
          if (was(i) case (final of, final at))
            if (of.viaAt(at) case final split?) ViaSplit(i, glue: split.glue, change: split.change, turned: split.turned),
      ],
      edges: [...journey.edges.take(first), ...plain.edges, ...journey.edges.skip(last + 1)],
      entry: journey.entry,
      exit: journey.exit,
    );
  }
}

/// 후보를 끝까지 찾는다. 시험·스윕용이다.
JourneyChoices planJourneyChoices(
  Network network,
  String from,
  String to, {
  DateSpan? date,
  required String today,
  List<String> via = const [],
  List<bool> viaChange = const [],
}) {
  final run = JourneyChoiceRun(network, from, to, date: date, today: today, via: via, viaChange: viaChange);
  while (run.step()) {}
  return run.result;
}

/// 조합 경로의 한 걸음: 칸 [edge]를 계통 [routeId]로 지난다. 경로 그림의 갈래가 이 열을 든다.
typedef ComboStep = ({String edge, String routeId});

/// 경로의 칸 열(구간 차례, 구간 안 칸 차례).
List<ComboStep> journeySteps(Journey journey) => [
      for (final (i, leg) in journey.legs.indexed)
        for (final edge in i < journey.edges.length ? journey.edges[i] : const <String>[]) (edge: edge, routeId: leg.routeId),
    ];

/// 조합 경로 검증이 실패한 사유 (DESIGN §6.1 「경로 그림」). 화면 동작은 사유와 무관하게 같고(누른 갈래를
/// 품은 후보로 감), 사유는 안내 문구와 회귀 집계에 쓴다.
enum ComboFailure {
  /// 첫 후보에 날이 없음(모든 날의 망).
  undated,

  /// 칸 열이 출발→도착으로 이어지지 않음.
  gap,

  /// 그날 없는(폐지·개업 전·운휴) 칸.
  closed,

  /// 갈아타는 역에 그날 서지 않는 계통.
  noStop,

  /// 같은 역 묶음을 두 번 지남.
  revisit,

  /// 경유역을 지나지 않거나 차례가 다름.
  via,

  /// 엔진이 다른 칸 차례로만 길을 냄.
  rerouted,

  /// 첫 후보 기준 우회 상한 밖.
  detour,

  /// 저장해 다시 펼치면 다른 칸(왕복 불일치).
  unsaved,

  /// 진단을 모두 통과했는데 찾기가 실패(이음매 등 엔진 규칙).
  engine,
}

/// 조합 경로 검증 결과. [journey]가 있으면 통과, 없으면 [failure]와 걸린 역 [at](있으면).
final class ComboCheck {
  const ComboCheck.ok(Journey this.journey)
      : failure = null,
        at = null;

  const ComboCheck.failed(ComboFailure this.failure, [this.at]) : journey = null;

  final Journey? journey;
  final ComboFailure? failure;
  final String? at;

  bool get ok => journey != null;
}

/// 경로 그림에서 고른 갈래를 이은 조합 경로를 검증한다 (DESIGN §6.1).
///
/// 조합의 칸 열 [steps]만 허용한 찾기 한 번이다. 엔진이 그날 정차(갈아타는 접점)·한 방향·운휴·걷기 이음·이음매·경유 차례·경유
/// 쪼갬을 그대로 검사하고, 통과하면 그 칸 열 그대로의 [Journey](비용·이음매·경유 쪼갬·칸 열 포함)를 낸다. 그다음 칸 열이 요청과
/// 칸 단위로 같은지, 역 묶음을 두 번 지나지 않는지, 新幹線 줄기 상한 안인지, 구간마다 저장 해석으로 다시 펼쳐도 같은 칸인지
/// (왕복 일치) 본다. 경계 판정은 다른 후보와 같은 함수(`judgeBoundaryEarly`·`judgeBoundary`)로 화면이 붙인다.
///
/// [first]는 이 질의의 첫 후보([JourneyChoices.first])다. 날·날짜 있음·상한을 거기서 받는다. 날짜가 있으면 다른 후보처럼 운휴 칸을
/// 지나지 않는다. [date]는 사용자가 넣은 날짜(저장 해석이 쓰는 값)다.
ComboCheck verifyJourneyCombo(
  Network network,
  String from,
  String to,
  List<ComboStep> steps, {
  required Journey first,
  DateSpan? date,
  List<String> via = const [],
  List<bool> viaChange = const [],
}) {
  final day = first.day;
  if (day == null) return const ComboCheck.failed(ComboFailure.undated);
  if (steps.isEmpty) return const ComboCheck.failed(ComboFailure.gap);
  // 이어짐은 찾기 전에 본다(칸 열이 끊기거나 차례가 틀리면 엔진이 허용 칸 안 다른 차례로 길을 내기 때문)
  final walk = _walkCombo(network, from, to, steps, day);
  if (walk.failure != null) return ComboCheck.failed(walk.failure!, walk.at);
  final shape = _comboShape(network, walk.groups, via);
  if (shape != null) return shape;
  final only = {for (final step in steps) _onlyKey(step.edge, step.routeId)};
  final found = _search(network, from, to, day, date,
          dated: first.dated,
          allowSuspended: !first.dated,
          ask: _Ask.of(network, via, viaChange).copy(kind: _CostKind.alt, only: only, fixed: (entry: walk.entry, exit: walk.exit)))
      ?.journey;
  if (found == null) return _diagnoseCombo(network, steps, walk, day: day, dated: first.dated);
  final made = journeySteps(found);
  if (made.length != steps.length) return const ComboCheck.failed(ComboFailure.rerouted);
  for (var i = 0; i < made.length; i++) {
    if (made[i] != steps[i]) return ComboCheck.failed(ComboFailure.rerouted, network.edges[steps[i].edge]?.from);
  }
  if (_revisits(network, found)) return const ComboCheck.failed(ComboFailure.revisit);
  if (found.cost > _Pick(network, first).trunkCap) return const ComboCheck.failed(ComboFailure.detour);
  // 왕복 일치: 저장 기록(노선 계통·양 끝·방향·사용자 날짜)을 다시 펼친 칸이 이 구간의 칸과 같아야 한다
  final resolver = RouteResolver(network);
  for (final (i, leg) in found.legs.indexed) {
    final walked = resolver.record(leg.routeId, leg.from, leg.to, date: date, direction: leg.direction);
    if (!walked.saved || !_sameEdges(walked.edges, found.edges[i])) return ComboCheck.failed(ComboFailure.unsaved, leg.from);
  }
  return ComboCheck.ok(found);
}

/// [verifyJourneyCombo]의 통과 경로만.
Journey? planJourneyCombo(
  Network network,
  String from,
  String to,
  List<ComboStep> steps, {
  required Journey first,
  DateSpan? date,
  List<String> via = const [],
  List<bool> viaChange = const [],
}) =>
    verifyJourneyCombo(network, from, to, steps, first: first, date: date, via: via, viaChange: viaChange).journey;

/// [entry]·[exit]는 출발역에서 걸어가 탄 노드와 도착역까지 걸으려고 내린 노드다(걷지 않으면 null).
typedef _ComboWalk = ({ComboFailure? failure, String? at, List<String> groups, List<_ComboTurn> turns, String? entry, String? exit});

/// 계통이 바뀌는 자리: 내린 노드와 다시 탄 노드, 앞뒤 계통, 온 쪽과 나가는 쪽의 이웃 노드.
typedef _ComboTurn = ({String node, String onto, String before, String after, String came, String next});

/// 칸 열을 출발부터 걸어 본다: 이어지지 않으면 [ComboFailure.gap], 아니면 지난 역 묶음 차례와 계통이 바뀌는 자리.
_ComboWalk _walkCombo(Network network, String from, String to, List<ComboStep> steps, DateSpan day) {
  String group(String node) => network.groupOf(node);
  var at = from;
  final walk = <String>[group(from)];
  _OneRide? ride;
  var came = from;
  String? entry;
  final turns = <_ComboTurn>[];
  // 고른 역 [end]의 어느 노드에서든 [node]까지 걸어갈 수 있다
  bool beside(String end, String node) => network.stationNodes(end).any((n) => network.walkable(n, node, day));
  _ComboWalk gap(String node) => (failure: ComboFailure.gap, at: node, groups: walk, turns: turns, entry: null, exit: null);
  for (final (k, step) in steps.indexed) {
    final edge = network.edges[step.edge];
    if (edge == null || !network.routes.containsKey(step.routeId)) return gap(at);
    final String onto;
    final String next;
    if (group(edge.from) == group(at)) {
      (onto, next) = (edge.from, edge.to);
    } else if (group(edge.to) == group(at)) {
      (onto, next) = (edge.to, edge.from);
    } else {
      // 걸어서 갈아타는 다른 역에서 탄다. 출발역이면 끝에서 걷기다
      bool near(String node) => k > 0 ? network.walkable(at, node, day) : beside(from, node);
      // 두 끝 모두 걸어갈 수 있으면 다음 칸과 맞닿는 쪽으로 나간다. 마지막 칸이면 도착역 쪽, 도착역이 아니면 거기까지 걸어갈 수 있는 쪽이다
      final after = k + 1 < steps.length ? network.edges[steps[k + 1].edge] : null;
      int leads(String node) {
        if (after != null) return [after.from, after.to].any((n) => group(n) == group(node)) ? 1 : 0;
        return group(node) == group(to) ? 2 : (beside(to, node) ? 1 : 0);
      }

      if (near(edge.from) && (!near(edge.to) || leads(edge.to) > leads(edge.from) || (leads(edge.to) > 0 && leads(edge.to) == leads(edge.from)))) {
        (onto, next) = (edge.from, edge.to);
      } else if (near(edge.to)) {
        (onto, next) = (edge.to, edge.from);
      } else {
        return gap(at);
      }
      if (k == 0) entry = onto;
      walk.add(group(onto));
    }
    if (k > 0 && steps[k - 1].routeId != step.routeId) {
      turns.add((node: at, onto: onto, before: steps[k - 1].routeId, after: step.routeId, came: came, next: next));
    }
    came = onto;
    at = next;
    if (ride?.route != step.routeId) ride = _OneRide(network, step.routeId, day)..again(group(onto), onto);
    if (!ride!.again(group(at), at) && walk.last != group(at)) walk.add(group(at));
  }
  if (group(at) == group(to)) return (failure: null, at: null, groups: walk, turns: turns, entry: entry, exit: null);
  if (!beside(to, at)) return gap(at);
  walk.add(group(to));
  return (failure: null, at: null, groups: walk, turns: turns, entry: entry, exit: at);
}

/// 걸은 역 묶음 차례로 보는 꼴: 같은 역 두 번(경유가 없을 때만, 경유 되짚기는 엔진 규칙에 맡김), 경유역 차례.
ComboCheck? _comboShape(Network network, List<String> walk, List<String> via) {
  if (via.isEmpty) {
    final seen = <String>{};
    for (final g in walk) {
      if (network.isShownGroup(g) && !seen.add(g)) return ComboCheck.failed(ComboFailure.revisit, g);
    }
  }
  var cursor = 0;
  for (final node in via) {
    final i = walk.indexOf(network.groupOf(node), cursor);
    if (i < 0) return ComboCheck.failed(ComboFailure.via, node);
    cursor = i;
  }
  return null;
}

/// 찾기가 실패한 조합의 사유를 가린다(차례: 이어짐·같은 역 두 번·경유는 찾기 전 → 그날 칸 → 그날 정차 → 엔진).
ComboCheck _diagnoseCombo(Network network, List<ComboStep> steps, _ComboWalk walked,
    {required DateSpan day, required bool dated}) {
  final turns = walked.turns;
  for (final step in steps) {
    final usable = network.edgeOwned(step.routeId, step.edge, day, passSuspended: !dated);
    if (usable == Usable.no || usable == Usable.suspended || usable == Usable.offSeason) {
      return ComboCheck.failed(ComboFailure.closed, network.edges[step.edge]!.from);
    }
  }
  // 엔진의 갈아타기 규칙과 같다: 다른 노드로 걸어 갈아타면 두 끝 모두 그날 서야 하고, 같은 노드(분기점에서 노선이 바뀌는 직통 등)면
  // 둘 다 그날 그 노드를 지나거나 서야 한다(정차 공백이 아님). 하나라도 서지 않으면 다른 노선으로 넘어갈 선로가 있어야 한다
  for (final turn in turns) {
    bool ok(String route, String node) =>
        network.stopsOn(route, node, day) || (turn.node == turn.onto && network.passesOn(route, node, day));
    bool passes(String route, String node) => !network.stopsOn(route, node, dated ? day : null);
    final apart = turn.node == turn.onto &&
        network.routes[turn.before]!.lineId != network.routes[turn.after]!.lineId &&
        (passes(turn.before, turn.node) || passes(turn.after, turn.node)) &&
        !runsAcross(network,
            a: turn.before, b: turn.after, node: turn.node, day: day, dated: dated, before: turn.came, after: turn.next);
    if (apart || !ok(turn.before, turn.node) || !ok(turn.after, turn.onto)) return ComboCheck.failed(ComboFailure.noStop, turn.node);
  }
  return const ComboCheck.failed(ComboFailure.engine);
}

/// (C_alt, 칸 열) 차례.
int _byCost(Journey a, Journey b) => a.cost != b.cost ? a.cost - b.cost : a.pathKey.compareTo(b.pathKey);

/// 칸을 뺄 구간: 계통이 바뀔 때마다 끊고(경유 쪼갬은 잇는다) 거리 내림차순, 같으면 계통 ID 차례.
List<({String route, Set<String> edges, int meters})> _runsOf(Network network, Journey journey) {
  final runs = <({String route, Set<String> edges, int meters})>[];
  for (final (i, leg) in journey.legs.indexed) {
    final edges = journey.edges[i];
    final meters = edges.fold(0, (sum, edge) => sum + network.edges[edge]!.meters);
    if (runs.isNotEmpty && runs.last.route == leg.routeId && journey.viaAt(i - 1) != null) {
      final last = runs.removeLast();
      runs.add((route: last.route, edges: {...last.edges, ...edges}, meters: last.meters + meters));
      continue;
    }
    runs.add((route: leg.routeId, edges: edges.toSet(), meters: meters));
  }
  runs.sort((x, y) => x.meters != y.meters ? y.meters - x.meters : x.route.compareTo(y.route));
  return runs;
}

/// 탄 거리에 다른 역까지 걷는 거리([Network.walkMinutes])를 더한 것.
int _metersWithWalks(Network network, Journey journey) => [
      journey.meters,
      for (var i = 1; i < journey.legs.length; i++)
        (network.walkMinutes(journey.legs[i - 1].to, journey.legs[i].from) ?? 0) * walkMetersPerMinute,
      for (final walk in [?journey.entry, ?journey.exit]) walk.minutes * walkMetersPerMinute,
    ].fold(0, (sum, meters) => sum + meters);

/// 길의 구간을 갈림목마다 나눈 토막의 칸들. 거리 내림차순, 같으면 지나는 차례다. 갈림목은 그날 이 길이 지나지 않는 칸으로 나가거나 들어올 수
/// 있는 역, 다른 역으로 걸어서 갈아탈 수 있는 역이다.
List<Set<String>> _sectionsOf(Network network, Journey journey) {
  final graph = _graphOf(network, journey.day);
  final own = {for (final edges in journey.edges) ...edges};
  final nodes = _legNodes(network, journey);
  final passed = {for (final leg in nodes) ...leg};
  bool forks(String node) => network.stationNodes(node).any((n) {
        final place = graph.places[n];
        if (place == null) return false;
        return place.near.isNotEmpty ||
            place.boards.any((seat) => seat.hops.any((hop) => !own.contains(hop.edge))) ||
            place.into.any((way) => !passed.contains(way.from.node));
      });
  final out = <({Set<String> edges, int meters, int at})>[];
  for (final (i, edges) in journey.edges.indexed) {
    var section = <String>{};
    var meters = 0;
    for (final (k, edge) in edges.indexed) {
      section.add(edge);
      meters += network.edges[edge]!.meters;
      if (k + 1 < edges.length && !forks(nodes[i][k + 1])) continue;
      out.add((edges: section, meters: meters, at: out.length));
      section = {};
      meters = 0;
    }
  }
  out.sort((x, y) => x.meters != y.meters ? y.meters - x.meters : x.at - y.at);
  return [for (final section in out) section.edges];
}

/// 갈아타는 역마다, 그 역이 삼각선의 꼭짓점이면 거기 들르지 않고 가는 데 쓸 칸([_Ask.only]). 들어온 노선과 나가는 노선이 모두 그 역 바로 옆의
/// 서지 않는 분기점에서 갈라지고, 한 계통이 두 분기점을 잇는 자리다. 길의 나머지 칸에 그 계통의 칸을 더하고 그 역에 닿는 두 칸을 뺀다.
List<Set<String>> _cornersOf(Network network, Journey journey) {
  final day = journey.dated ? journey.day : null;
  final nodes = _legNodes(network, journey);
  final graph = _graphOf(network, journey.day);
  Set<String> routesAt(String node) => {for (final seat in graph.places[node]?.boards ?? const <_Seat>[]) seat.routeId};
  final out = <Set<String>>[];
  for (var i = 0; i + 1 < journey.legs.length; i++) {
    if (nodes[i].length < 3 || nodes[i + 1].length < 3 || !_changesAt(network, journey, i)) continue;
    final before = nodes[i][nodes[i].length - 2];
    final after = nodes[i + 1][1];
    if (before == after || network.stopsOn(journey.legs[i].routeId, before, day) || network.stopsOn(journey.legs[i + 1].routeId, after, day)) continue;
    final joining = routesAt(before).intersection(routesAt(after)).difference({journey.legs[i].routeId, journey.legs[i + 1].routeId});
    if (joining.isEmpty) continue;
    out.add({
      for (final (k, leg) in journey.legs.indexed)
        for (final edge in journey.edges[k])
          if (edge != journey.edges[i].last && edge != journey.edges[i + 1].first) _onlyKey(edge, leg.routeId),
      for (final route in joining)
        for (final hop in network.hops(route)) _onlyKey(hop.edge, route),
    });
  }
  return out;
}

/// 첫 후보를 기준으로 한 거르기·고르기.
final class _Pick {
  _Pick(this.network, this.first, {this.lead, this.short, this.exact, this.loops})
      : t0 = rankingTransfers(network, first),
        cap = first.cost + _capOf(first.cost),
        trunkCap = first.cost + _trunkCapOf(first.cost);

  final Network network;
  final Journey first;

  /// 첫 후보를 두고 1번이 된 新幹線 길.
  final Journey? lead;

  /// 1번이 아닌 후보의 짧은 新幹線 토막을 거른다.
  final _ShortRuns? short;

  /// 1번이 끝에서 걸을 때, 목록에 남길 걷지 않는 길.
  final Journey? exact;

  /// 고리의 두 방향을 견준다. 경유역이 있으면 null이다.
  final _Loops? loops;

  /// 첫 후보의 구조 환승 수.
  final int t0;

  /// 거리 상한(`C_alt`).
  final int cap;

  /// 新幹線 줄기의 거리 상한(`C_alt`, 머리 없음).
  final int trunkCap;

  final _transfers = <String, int>{};

  static int _capOf(int c0) {
    final half = (c0 * capShare).floor();
    final wide = half > capMeters ? half : capMeters;
    return wide < capMax ? wide : capMax;
  }

  static int _trunkCapOf(int c0) {
    final half = (c0 * trunkCapShare).floor();
    return half > capMeters ? half : capMeters;
  }

  /// 新幹線 줄기 자리: 新幹線 거리 비중, 구조 환승 ≤ 첫 후보 + 1, 역 묶음 두 번 없음, 줄기 상한 안.
  bool trunkSlot(Journey trunk) {
    if (_shinkansenMeters(trunk) < _edgeMeters(trunk) * trunkShare) return false;
    if (transfersOf(trunk) > t0 + 1) return false;
    return !_revisits(network, trunk) && trunk.cost <= trunkCap;
  }

  int transfersOf(Journey journey) => _transfers.putIfAbsent(journey.pathKey, () => rankingTransfers(network, journey));

  /// 자동 후보로 둘 만한가: 역 묶음을 두 번 지나지 않고, 거리 상한 안이고, 환승이 max(첫 후보 + 1, 3) 이하다.
  bool sane(Journey journey) {
    if (_revisits(network, journey)) return false;
    if (journey.cost > cap) return false;
    final most = t0 + 1 > 3 ? t0 + 1 : 3;
    return transfersOf(journey) <= most;
  }

  int _shinkansenMeters(Journey journey) {
    final shinkansen = network.data.shinkansenLines;
    var sum = 0;
    for (final (i, leg) in journey.legs.indexed) {
      if (!shinkansen.contains(leg.lineId)) continue;
      for (final edge in journey.edges[i]) {
        sum += network.edges[edge]!.meters;
      }
    }
    return sum;
  }

  int _edgeMeters(Journey journey) => [
        for (final edges in journey.edges)
          for (final edge in edges) network.edges[edge]!.meters,
      ].fold(0, (sum, meters) => sum + meters);

  /// 이미 고른 후보들이 보여 주지 않은 칸·노선을 지난다. 형제에만 묻는다: 형제는 같은 역들에서 갈아타므로 새 칸이 없으면 다른 길이 아니다. 형제가 아닌 길은
  /// 보인 칸만 지나도 갈아타는 자리가 달라 다른 길이다(新宿→東京의 市ケ谷에서 中央線).
  bool _shows(Journey journey, List<JourneyChoice> kept) {
    Iterable<(String, String)> ways(Journey journey) sync* {
      for (final (i, leg) in journey.legs.indexed) {
        for (final edge in journey.edges[i]) {
          yield (edge, leg.lineId);
        }
      }
    }

    final shown = {for (final choice in kept) ...ways(choice.journey)};
    return !ways(journey).every(shown.contains);
  }

  /// [way]가 [journey]와 거의 같은 선로로, 덜 갈아타고 더 짧게 간다.
  bool straightens(Journey way, Journey journey) {
    final theirs = {for (final edges in journey.edges) ...edges};
    final total = _edgeMeters(way);
    final own = [for (final edges in way.edges) for (final edge in edges) if (!theirs.contains(edge)) network.edges[edge]!.meters].fold(0, (sum, m) => sum + m);
    return sane(way) && transfersOf(way) < transfersOf(journey) && total <= _edgeMeters(journey) && own < total * nearMinShare;
  }

  /// 이미 고른 후보 어느 것과도 근소한 변형이 아니다.
  bool _diverse(Journey journey, List<JourneyChoice> kept) {
    final total = _edgeMeters(journey);
    final mine = [for (final edges in journey.edges) ...edges];
    for (final other in kept) {
      final theirs = {for (final edges in other.journey.edges) ...edges};
      final own = mine.where((edge) => !theirs.contains(edge)).fold(0, (sum, edge) => sum + network.edges[edge]!.meters);
      if (own < total * nearMinShare) return false;
      if (own < nearOwnMeters && own < total * nearOwnShare) return false;
    }
    return true;
  }

  /// [rounds]는 찾은 차례의 묶음들이다. 앞 묶음의 길이 먼저 자리를 받고, 묶음 안에서는 싼 길이 먼저다.
  JourneyChoices choose(Journey? alt, Journey? trunk, List<List<Journey>> all) {
    // 1번 말고는 짧은 新幹線 토막이 걸리거나 고리를 멀리 도는 길이면 어느 자리도 받지 못한다. 그 자리는 다른 길이 받는다
    bool firm(Journey journey) =>
        journey.pathKey == lead?.pathKey || ((short?.weakIn(journey).isEmpty ?? true) && !(loops?.rideOf(journey)?.far ?? false));
    if (alt != null && !firm(alt)) alt = null;
    if (trunk != null && !firm(trunk)) trunk = null;
    final rounds = [for (final found in all) found.where(firm).toList()];
    final exact = this.exact != null && firm(this.exact!) ? this.exact : null;
    final kept = <JourneyChoice>[JourneyChoice(first, ChoiceSlot.first)];
    // 지나는 칸이 같거나, 칸이 달라도 저장하면 같은 기록이 되는 길은 한 후보다
    bool has(Journey journey) =>
        kept.any((choice) => choice.journey.pathKey == journey.pathKey || choice.journey.savedKey == journey.savedKey);
    // 자리 보장(근소한 변형 거르기 없음): alt, 新幹線 줄기, 환승이 더 적은 길
    if (alt != null && !has(alt)) kept.add(JourneyChoice(alt, ChoiceSlot.alt));
    // 기본 후보 고르기: 줄기를 1번으로 올리면 늘 목록에 있고, 「갈림 역」 거르기에서도 빼지 않는다(화면 isolate의 기본 후보와 같아야 한다)
    final promote = lead?.pathKey;
    if (trunk != null && !has(trunk) && (promote != null || trunkSlot(trunk))) kept.add(JourneyChoice(trunk, ChoiceSlot.trunk));
    // 비용이 같으면 덜 갈아타는 길이 먼저다. 칸 열로만 가르면 거꾸로 가는 질의에서 차례가 뒤집혀, 앉아서 가는 山手線이 두 번 갈아타는 길에 마지막 자리를
    // 내준다(新大久保→東京, 둘 다 15.8 km)
    int byCost(Journey x, Journey y) => x.cost != y.cost || transfersOf(x) == transfersOf(y) ? _byCost(x, y) : transfersOf(x) - transfersOf(y);
    final sorted = [for (final found in rounds) ...[...found]..sort(byCost)];
    final fewer = [...rounds.first]..sort((x, y) {
        final by = transfersOf(x) - transfersOf(y);
        return by != 0 ? by : _byCost(x, y);
      });
    if (fewer.isNotEmpty && transfersOf(fewer.first) < t0 && !has(fewer.first) && kept.length < choiceLimit) {
      kept.add(JourneyChoice(fewer.first, ChoiceSlot.minT));
    }
    final withSibling = <String>{};
    // 걷지 않는 길이 아직 없으면 그 자리 하나를 남겨 둔다
    bool waits() => exact != null && kept.every((choice) => choice.journey.walksEnds);
    for (final journey in sorted) {
      if (kept.length >= choiceLimit - (waits() && journey.walksEnds ? 1 : 0)) continue;
      if (has(journey)) continue;
      final base = kept.indexWhere((choice) => _siblings(network, choice.journey, journey));
      if (base >= 0) {
        // 바꾼 新幹線 칸을 다른 후보가 이미 보이면 같은 우회를 한 번 더 적는 것이라 자리를 주지 않는다
        if (!_shows(journey, kept)) continue;
        // 형제는 기준 후보당 하나: 新幹線 거리가 가장 큰 것을 기준 바로 뒤에
        final key = kept[base].journey.pathKey;
        if (withSibling.contains(key)) continue;
        final all = [
          for (final other in sorted)
            if (!has(other) && _shows(other, kept) && _siblings(network, kept[base].journey, other)) other,
        ]..sort((x, y) => _shinkansenMeters(y) - _shinkansenMeters(x));
        if (all.first.pathKey != journey.pathKey) continue;
        withSibling.add(key);
        kept.insert(base + 1, JourneyChoice(journey, ChoiceSlot.sibling));
        continue;
      }
      if (_diverse(journey, kept)) kept.add(JourneyChoice(journey, ChoiceSlot.plain));
    }
    if (waits()) kept.add(JourneyChoice(exact!, ChoiceSlot.plain));
    _keepOtherWay(kept, sorted.where((journey) => !has(journey)));
    final labels = _split(kept, keep: promote);
    _labelLoops(kept, labels);
    final others = kept.skip(1).toList();
    if (promote != null) {
      // 목록 차례 [줄기, 첫 후보, (첫 후보의 형제), 나머지…]: 줄기를 others 맨 앞으로 옮긴다
      final at = others.indexWhere((choice) => choice.journey.pathKey == promote);
      if (at >= 0) others.insert(0, others.removeAt(at));
    }
    return JourneyChoices(
      first: first,
      others: others,
      viaLabels: labels,
      promoted: promote != null && others.isNotEmpty && others.first.journey.pathKey == promote,
    );
  }

  /// 고리의 한쪽으로 도는 후보가 있는데 반대쪽 길 [left]가 자리를 받지 못했으면 자리 하나를 준다. 자리가 없으면 맨 뒤의 다른 후보를 뺀다.
  void _keepOtherWay(List<JourneyChoice> kept, Iterable<Journey> left) {
    final loops = this.loops;
    if (loops == null) return;
    for (final journey in left) {
      final ride = loops.rideOf(journey);
      if (ride?.opposite == null || !kept.any((choice) => ride!.loop.turnsBack(journey, choice.journey))) continue;
      if (kept.length >= choiceLimit) {
        final out = kept.lastIndexWhere((choice) =>
            choice.slot != ChoiceSlot.first &&
            choice.journey.pathKey != lead?.pathKey &&
            choice.journey.pathKey != exact?.pathKey &&
            !ride!.loop.turnsBack(journey, choice.journey));
        if (out < 0) return;
        kept.removeAt(out);
      }
      kept.add(JourneyChoice(journey, ChoiceSlot.plain));
      return;
    }
  }

  /// 한 고리를 서로 반대쪽으로 도는 후보에 「갈림 역」을 단다. 지나는 노선이 달라도 두 끝이 같아 어느 쪽으로 도는지 이름만으로는 알기 어렵다.
  void _labelLoops(List<JourneyChoice> kept, Map<String, String> labels) {
    for (final JourneyChoice(:journey) in kept) {
      final ride = loops?.rideOf(journey);
      if (ride?.opposite == null) continue;
      for (final JourneyChoice(journey: other) in kept) {
        if (!ride!.loop.turnsBack(journey, other)) continue;
        for (final (a, b) in [(journey, other), (other, journey)]) {
          if (_forkNode(network, a, b) case final node?) labels.putIfAbsent(a.pathKey, () => node);
        }
      }
    }
  }

  /// 화면에서 같은 후보(합친 노선 열·경계 역 묶음·구간 계통이 같음)를 「갈림 역」으로 가른다. 갈림 역까지 같으면 싼 쪽만 남긴다
  /// (DESIGN §6.1). [kept]에서 뺄 것은 빼고 갈림 역 노드를 돌려준다.
  Map<String, String> _split(List<JourneyChoice> kept, {String? keep}) {
    final labels = <String, String>{};
    String keyOf(Journey journey) => [
          for (final leg in _merged(journey))
            '${network.groupOf(leg.from)}|${leg.lineId}|${leg.routes.join('+')}|${network.groupOf(leg.to)}',
        ].join('>');
    final groups = <String, List<JourneyChoice>>{};
    for (final choice in kept) {
      (groups[keyOf(choice.journey)] ??= []).add(choice);
    }
    for (final same in groups.values) {
      if (same.length < 2) continue;
      final dropped = <JourneyChoice>{};
      for (var i = 0; i < same.length; i++) {
        for (var k = i + 1; k < same.length; k++) {
          final a = same[i];
          final b = same[k];
          if (dropped.contains(a) || dropped.contains(b)) continue;
          final la = _forkNode(network, a.journey, b.journey);
          final lb = _forkNode(network, b.journey, a.journey);
          // 한쪽에만 갈림 역이 있으면 그것으로 갈린다. 둘 다 없거나 같은 역이면 화면에서 가를 수 없다
          if ((la == null && lb == null) || (la != null && lb != null && network.groupOf(la) == network.groupOf(lb))) {
            // 첫 후보와 1번으로 올린 줄기는 늘 남긴다. 그 밖은 싼 쪽
            bool held(JourneyChoice c) => c.slot == ChoiceSlot.first || c.journey.pathKey == keep;
            final drop = held(a) || (!held(b) && _byCost(a.journey, b.journey) <= 0) ? b : a;
            dropped.add(drop);
            continue;
          }
          if (la != null) labels.putIfAbsent(a.journey.pathKey, () => la);
          if (lb != null) labels.putIfAbsent(b.journey.pathKey, () => lb);
        }
      }
      kept.removeWhere(dropped.contains);
    }
    return labels;
  }
}

/// 선로 하나를 도는 고리 계통들이 달리는 방향마다의 칸 열.
final class _Loop {
  _Loop(this.cells, this.courses);

  /// 고리의 칸.
  final Set<String> cells;
  final List<ServiceCourse> courses;

  /// [other]가 이 고리의 칸만으로, 고리를 도는 [journey]의 반대쪽으로 가는가. 같은 두 끝을 잇는 다른 길이면 반대쪽이다.
  bool turnsBack(Journey journey, Journey other) =>
      other.pathKey != journey.pathKey && other.edges.every((edges) => edges.every(cells.contains)) && !_nested(journey, other);

  /// 한쪽의 칸이 다른 쪽의 칸을 품는다: 고리 밖 줄기에 들렀는지만 다르다.
  static bool _nested(Journey a, Journey b) {
    final x = {for (final edges in a.edges) ...edges};
    final y = {for (final edges in b.edges) ...edges};
    return x.containsAll(y) || y.containsAll(x);
  }
}

/// 고리 계통의 선로를 한쪽으로만 도는 길. 그 열차가 들르는 줄기(伊予鉄 1号線의 松山市駅)를 건너뛴 길도 도는 쪽은 같다.
final class _LoopRide {
  const _LoopRide(this.loop, this.meters, this.opposite, {required this.far});

  final _Loop loop;
  final int meters;

  /// 같은 고리를 반대쪽으로 도는 열차가 같은 두 역 사이를 가는 칸. 그런 열차가 없으면(富山 3系統) null이다.
  final List<CourseStep>? opposite;

  /// 반대쪽보다 [loopFarShare]배를 넘게 멀다.
  final bool far;
}

/// 그날 다닌 것이 확실한 고리 계통들. 같은 칸을 도는 계통은 한 고리로 묶는다(伊予鉄 1号線·2号線). 두 방향으로 다니는 계통은 방향마다 칸 열이 있다.
final class _Loops {
  _Loops(this.network, DateSpan day) : _all = _on(network, day);

  final Network network;
  final List<_Loop> _all;

  /// 질의 하나의 길마다의 답. 두 끝이 같으므로 칸 열이 열쇠다.
  final _rides = <String, _LoopRide?>{};

  static final _memo = Expando<({DateSpan day, List<_Loop> loops})>('loop services');

  static List<_Loop> _on(Network network, DateSpan day) {
    if (_memo[network] case final kept? when kept.day == day) return kept.loops;
    final out = <String, _Loop>{};
    for (final service in network.data.services) {
      if (!service.closed) continue;
      for (final edition in service.editions) {
        if (stateOfPeriod(day, edition.period) != PeriodState.yes) continue;
        final course = ServiceCourse.of(network, edition, day, closed: true);
        if (!course.loops) continue;
        final cells = {for (final step in course.steps) step.edge};
        (out[(cells.toList()..sort()).join(',')] ??= _Loop(cells, []))
            .courses
            .addAll([course, if (!edition.isForward) course.reversed(network)]);
      }
    }
    final loops = out.values.toList();
    _memo[network] = (day: day, loops: loops);
    return loops;
  }

  int metersOf(Iterable<CourseStep> steps) => steps.fold(0, (sum, step) => sum + network.edges[step.edge]!.meters);

  /// 두 역이 함께 놓인 고리마다, [found]에 가까운 쪽으로 도는 길이 없으면 그 칸 열. 환승 없이 같은 역들을 지나는 길이 있으면 나란한 선로일 뿐이라
  /// 없는 것으로 치지 않는다(天王寺–今宮의 関西本線).
  List<List<CourseStep>> missing(String from, String to, List<Journey> found) {
    final out = <List<CourseStep>>[];
    for (final loop in _all) {
      final ways = [for (final course in loop.courses) ?course.between(network, from, to)]..sort((a, b) => metersOf(a) - metersOf(b));
      if (ways.isEmpty) continue;
      final known = found.map(rideOf).nonNulls.any((ride) => ride.loop == loop && (ride.opposite == null || ride.meters <= metersOf(ride.opposite!)));
      if (known) continue;
      final near = {
        for (final step in ways.first)
          for (final node in [network.edges[step.edge]!.from, network.edges[step.edge]!.to]) network.groupOf(node),
      }.where(network.isShownGroup).toSet();
      final beside = found.where((journey) => rankingTransfers(network, journey) == 0).any((journey) {
        final passed = {for (final nodes in _legNodes(network, journey)) ...nodes.map(network.groupOf)}.where(network.isShownGroup).toSet();
        return passed.length == near.length && passed.containsAll(near);
      });
      if (!beside) out.add(ways.first);
    }
    return out;
  }

  /// [journey]가 고리 하나를 환승 없이 한쪽으로 도는 길이면 그것, 아니면 null이다.
  _LoopRide? rideOf(Journey journey) => _rides.putIfAbsent(journey.pathKey, () {
        if (journey.walksEnds || _all.isEmpty || rankingTransfers(network, journey) > 0) return null;
        final steps = [
          for (final (i, leg) in journey.legs.indexed) ...courseSteps(network, leg.routeId, leg.from, journey.edges[i]),
        ];
        final meters = metersOf(steps);
        for (final loop in _all) {
          bool along(ServiceCourse course) => steps.every(course.steps.contains);
          if (!steps.every((step) => loop.cells.contains(step.edge)) || !loop.courses.any(along)) continue;
          List<CourseStep>? opposite;
          for (final course in loop.courses) {
            if (along(course)) continue;
            final way = course.between(network, journey.legs.first.from, journey.legs.last.to);
            if (way != null && (opposite == null || metersOf(way) < metersOf(opposite))) opposite = way;
          }
          return _LoopRide(loop, meters, opposite, far: opposite != null && meters > metersOf(opposite) * loopFarShare);
        }
        return null;
      });
}

/// 같은 노선을 이어 탄(같은 노드에서 맞닿은) 구간을 합친 노선 열.
List<({String lineId, String from, String to, List<String> routes, List<int> legs})> _merged(Journey journey) {
  final out = <({String lineId, String from, String to, List<String> routes, List<int> legs})>[];
  for (final (i, leg) in journey.legs.indexed) {
    if (out.isNotEmpty && out.last.lineId == leg.lineId && out.last.to == leg.from) {
      final last = out.removeLast();
      out.add((
        lineId: last.lineId,
        from: last.from,
        to: leg.to,
        routes: [...last.routes, if (last.routes.last != leg.routeId) leg.routeId],
        legs: [...last.legs, i],
      ));
      continue;
    }
    out.add((lineId: leg.lineId, from: leg.from, to: leg.to, routes: [leg.routeId], legs: [i]));
  }
  return out;
}

/// 형제: 합친 구간 끝 역 묶음 열이 같고, 노선이 다른 구간은 모두 「한쪽 新幹線, 다른 쪽 재래선」이다.
bool _siblings(Network network, Journey a, Journey b) {
  final x = _merged(a);
  final y = _merged(b);
  if (x.length != y.length) return false;
  final shinkansen = network.data.shinkansenLines;
  var differ = 0;
  for (var i = 0; i < x.length; i++) {
    if (network.groupOf(x[i].from) != network.groupOf(y[i].from) || network.groupOf(x[i].to) != network.groupOf(y[i].to)) {
      return false;
    }
    if (x[i].lineId == y[i].lineId) continue;
    if (shinkansen.contains(x[i].lineId) == shinkansen.contains(y[i].lineId)) return false;
    differ++;
  }
  return differ > 0;
}

/// 길이 지나는 노드 차례(구간마다 칸을 따라 걷는다).
List<List<String>> _legNodes(Network network, Journey journey) => [
      for (final (i, leg) in journey.legs.indexed)
        () {
          final nodes = [leg.from];
          for (final edge in journey.edges[i]) {
            final row = network.edges[edge]!;
            nodes.add(row.from == nodes.last ? row.to : row.from);
          }
          return nodes;
        }(),
    ];

/// 한 계통을 타고 가며 지난 역 묶음. 역이 자리를 옮긴 노선을 곧장 타면 옛 자리와 새 자리가 같은 묶음으로 두 번 나온다(信越本線 松井田).
/// 둘 가운데 하나가 그날 서는 역이 아니면 되돌아온 것이 아니다. 고리를 돌아 같은 역에 다시 온 것은 둘 다 그날 선다.
final class _OneRide {
  _OneRide(this.network, this.route, this.day);

  final Network network;
  final String route;
  final DateSpan? day;
  final _nodes = <String, String>{};

  /// 이미 지난 [group]의 옛 자리·새 자리다.
  bool again(String group, String node) {
    final before = _nodes[group];
    _nodes[group] = node;
    return before != null && before != node && (network.passesOn(route, before, day) || network.passesOn(route, node, day));
  }
}

/// 같은 역을 두 번 지나지 않는 가장 싼 길. 가장 싼 길이 역 G에 두 번 들어가면, 두 번 지나지 않는 길은 그 두 칸 가운데 많아야 하나로 G에
/// 들어가므로 한쪽씩 뺀 두 찾기에 다음 길이 있다. 비용 차례로 [_onceSearches]번까지 찾고, 그래도 없으면 null이다.
Journey? _once(Network network, _Ask ask, _Found? Function(_Ask ask) search) {
  final open = <(_Found, Set<_Way>)>[];
  void add(Set<_Way> without) {
    if (search(ask.copy(bannedWays: without)) case final found?) open.add((found, without));
  }

  add(const {});
  for (var searches = 1; open.isNotEmpty;) {
    open.sort((x, y) => x.$1.weighted != y.$1.weighted ? x.$1.weighted - y.$1.weighted : x.$1.real - y.$1.real);
    final (found, without) = open.removeAt(0);
    final again = _revisit(network, found.journey);
    if (again == null) return found.journey;
    for (final way in [again.first, again.second].nonNulls) {
      if (searches++ < _onceSearches) add({...without, way});
    }
  }
  return null;
}

/// 다시 찾기의 상한([_once]).
const _onceSearches = 9;

bool _revisits(Network network, Journey journey) => _revisit(network, journey) != null;

/// 역 묶음을 두 번 지나면 그 역에 처음 들어간 칸과 다시 들어간 칸(걸어 들어가거나 출발역이면 null), 아니면 null이다. 잇닿은 같은 묶음은
/// 하나로 보고, 경유역 바로 앞뒤 되짚기(A→경유→A)와 역이 아닌 분기점·신호장은 세지 않는다(東新潟→新潟→越後石山은 上沼垂信号場을 두 번 지난다). 한 구간 안에서 옛 자리와 새 자리를 지난 것도 하나다([_OneRide]).
({_Way? first, _Way? second})? _revisit(Network network, Journey journey) {
  final groups = <String>[];
  final ways = <_Way?>[];
  final vias = <int>[];
  // 끝에서 걷기도 역에 들어가는 길이다: 걸어 떠난 출발역이나 걸어갈 도착역을 열차로 지나지 않는다
  final boarded = switch (journey.entry) {
    null => null,
    final walk => _walkWay(network, walk.nodeId, journey.legs.first.from),
  };
  if (journey.entry case final walk?) {
    groups.add(network.groupOf(walk.nodeId));
    ways.add(boarded);
  }
  for (final (i, nodes) in _legNodes(network, journey).indexed) {
    final ride = _OneRide(network, journey.legs[i].routeId, journey.day);
    for (final (k, node) in nodes.indexed) {
      final group = network.groupOf(node);
      if (!ride.again(group, node) && (groups.isEmpty || groups.last != group)) {
        groups.add(group);
        ways.add(k == 0 ? (i == 0 ? boarded : null) : (edge: journey.edges[i][k - 1], to: node));
      }
    }
    if (journey.viaAt(i) != null) vias.add(groups.length - 1);
  }
  if (journey.exit case final walk?) {
    groups.add(network.groupOf(walk.nodeId));
    ways.add(_walkWay(network, journey.legs.last.to, walk.nodeId));
  }
  final mirrored = <int>{};
  for (final at in vias) {
    for (var back = at - 1, ahead = at + 1; back >= 0 && ahead < groups.length && groups[back] == groups[ahead]; back--, ahead++) {
      mirrored.add(ahead);
    }
  }
  final seen = <String, int>{};
  for (final (i, group) in groups.indexed) {
    if (mirrored.contains(i) || !network.isShownGroup(group)) continue;
    if (seen[group] case final before?) return (first: ways[before], second: ways[i]);
    seen[group] = i;
  }
  return null;
}

/// [a]가 [b]와 갈리는 곳의 노드: [a]가 [b]에 없는 칸만으로 지나는 노드 가운데 차례 가운데 것. 없으면 [b]가 지나지 않는
/// 노드 가운데 가운데 것, 그것도 없으면 null이다.
String? _forkNode(Network network, Journey a, Journey b) {
  final theirs = {for (final edges in b.edges) ...edges};
  final theirNodes = {for (final nodes in _legNodes(network, b)) ...nodes.map((node) => network.groupOf(node))};
  final inner = <String>[];
  final outside = <String>[];
  for (final (i, nodes) in _legNodes(network, a).indexed) {
    final edges = a.edges[i];
    for (var k = 1; k + 1 < nodes.length; k++) {
      if (!theirs.contains(edges[k - 1]) && !theirs.contains(edges[k])) inner.add(nodes[k]);
    }
    for (final node in nodes) {
      if (!theirNodes.contains(network.groupOf(node))) outside.add(node);
    }
  }
  final pool = inner.isNotEmpty ? inner : outside;
  return pool.isEmpty ? null : pool[pool.length ~/ 2];
}

/// 순위에 쓰는 환승 수 T (DESIGN §6.1의 구조 환승): 경계 가운데 같은 노선의 계통을 이어 달림([journeyTurnsAt]이 아님)·이관 이음매·운행계통 이음·통과 고정(P)·경유 쪼갬(V)이
/// 아닌 것의 수. 두 新幹線이 한 줄로 이어지는 자리([shinkansenJoinsOn])도 아니다. 앉은 채 지나는 경계는 세지 않는다. 후보 생성·거르기·차례에만 쓰고 화면에 내지 않는다: 화면의 「환승 n회」는
/// 「내려서 환승함」이 켜진 경계 수라 이 수와 다를 수 있다.
int rankingTransfers(Network network, Journey journey) {
  if (_ranked[journey] case (final of, final count) when identical(of, network)) return count;
  var count = 0;
  for (var i = 0; i + 1 < journey.legs.length; i++) {
    if (_changesAt(network, journey, i)) count++;
  }
  _ranked[journey] = (network, count);
  return count;
}

/// 경계 [i]가 구조 환승이다([rankingTransfers]).
bool _changesAt(Network network, Journey journey, int i) {
  final a = journey.legs[i];
  final b = journey.legs[i + 1];
  if (journey.viaAt(i) case final split?) return split.turned;
  if (journey.seamAt(i) != null) return false;
  if (a.to == b.from && a.lineId == b.lineId) return journeyTurnsAt(network, journey, i);
  final early = judgeBoundaryEarly(network, a, b, day: journey.day, dated: journey.dated);
  if (early != null && early.kind != BoundaryKind.walk) return false;
  return a.to != b.from || !shinkansenJoinsOn(network, journey.day).contains((node: a.to, from: a.lineId, to: b.lineId));
}

/// 경로마다 세어 둔 [rankingTransfers]. 첫 후보를 고르는 견줌이 같은 길을 여러 번 묻는다.
final _ranked = Expando<(Network, int)>('ranking transfers');

// ── 후보 요약 ────────────────────────────────────────────────────────────

/// 후보 요약의 한 구간: 같은 노선을 이어 탄 구간을 합친 것 (DESIGN §6.1).
final class SummaryLeg {
  const SummaryLeg({
    required this.lineId,
    required this.shownLineId,
    required this.routeIds,
    required this.showRoute,
    required this.from,
    required this.to,
    required this.meters,
    required this.shinkansen,
  });

  /// 저장될 노선.
  final String lineId;

  /// 그날 표시 노선(구간 한정 소속이면 그 노선). 이름·색·엠블럼의 열쇠다.
  final String shownLineId;
  final List<String> routeIds;

  /// 목록 안에서 계통 이름을 보여야 다른 후보와 갈린다.
  final bool showRoute;
  final String from;
  final String to;
  final int meters;
  final bool shinkansen;
}

/// 후보 요약의 노선 사이 경계.
final class SummaryStop {
  const SummaryStop({required this.node});

  final String node;
}

/// 후보 요약. 판정·이름 읽기 없이 만들 수 있는 것만 core가 만든다. 화면의 표시 방식은 이 모델만 본다.
final class JourneySummary {
  const JourneySummary({
    required this.legs,
    required this.changes,
    required this.meters,
    required this.alights,
    required this.throughs,
    required this.estimated,
    this.viaLabel,
    this.entry,
    this.exit,
  });

  /// 같은 노선을 합친 구간.
  final List<SummaryLeg> legs;

  /// [legs] 사이 경계.
  final List<SummaryStop> changes;
  final int meters;

  /// 처음 값이 「내림」인 경계 수. 상세 화면의 처음 스위치 값과 같은 셈이다 (N7).
  final int alights;

  /// 그 가운데 직통 근거(S·C·R)가 있는 수.
  final int throughs;

  /// km가 추정인 구간이 있다.
  final bool estimated;

  /// 화면에서 같은 후보를 가를 「갈림 역」 노드. 없으면 null이다.
  final String? viaLabel;

  /// 고른 출발역·도착역에서 걷기. [legs]·[meters]에 들지 않는다.
  final EndpointWalk? entry;
  final EndpointWalk? exit;
}

/// 후보 하나의 요약. [calls]는 경계마다의 판정이다(길이 = 구간 수 − 1).
JourneySummary summarize(Network network, Journey journey, {required List<BoundaryCall> calls, String? viaLabel}) {
  final day = journey.dated ? journey.day : null;
  final resolver = RouteResolver(network);
  final shinkansen = network.data.shinkansenLines;
  final merged = _merged(journey);
  final legs = [
    for (final run in merged)
      () {
        final head = journey.legs[run.legs.first];
        final line = legLineOf(network, resolver.record(head.routeId, head.from, head.to, date: day, direction: head.direction),
            head.routeId, day);
        return SummaryLeg(
          lineId: run.lineId,
          shownLineId: line.shown,
          routeIds: run.routes,
          showRoute: false,
          from: run.from,
          to: run.to,
          meters: run.legs.fold(0, (sum, i) => sum + journey.legs[i].meters),
          shinkansen: shinkansen.contains(run.lineId),
        );
      }(),
  ];
  final changes = [
    for (var k = 0; k + 1 < merged.length; k++) SummaryStop(node: journey.legs[merged[k].legs.last].to),
  ];
  var alights = 0;
  var throughs = 0;
  final alighted = defaultAlightedFlags(network, journey, calls);
  for (final (i, call) in calls.indexed) {
    if (!alighted[i]) continue;
    alights++;
    if (call.through) throughs++;
  }
  return JourneySummary(
    legs: legs,
    changes: changes,
    meters: journey.meters,
    alights: alights,
    throughs: throughs,
    estimated: journey.legs.any((leg) => network.kmEstimatedBetween(leg.lineId, leg.from, leg.to, date: day)),
    viaLabel: viaLabel,
    entry: journey.entry,
    exit: journey.exit,
  );
}

/// 후보 목록의 요약. 목록 안에 합친 노선 열과 경계 역 묶음이 같은 후보가 둘 이상이면 서로 다른 구간에 계통 이름을 보인다(H4).
List<JourneySummary> summarizeChoices(Network network, List<Journey> journeys, List<List<BoundaryCall>> calls,
    {Map<String, String> viaLabels = const {}}) {
  final plain = [
    for (final (i, journey) in journeys.indexed)
      summarize(network, journey, calls: calls[i], viaLabel: viaLabels[journey.pathKey]),
  ];
  String keyOf(JourneySummary summary) => [
        for (final leg in summary.legs) '${network.groupOf(leg.from)}|${leg.lineId}|${network.groupOf(leg.to)}',
      ].join('>');
  final keys = [for (final summary in plain) keyOf(summary)];
  return [
    for (final (i, summary) in plain.indexed)
      () {
        final same = [
          for (final (k, other) in plain.indexed)
            if (k != i && keys[k] == keys[i]) other,
        ];
        if (same.isEmpty) return summary;
        return JourneySummary(
          legs: [
            for (final (n, leg) in summary.legs.indexed)
              SummaryLeg(
                lineId: leg.lineId,
                shownLineId: leg.shownLineId,
                routeIds: leg.routeIds,
                showRoute: same.any((other) => other.legs[n].routeIds.join('+') != leg.routeIds.join('+')),
                from: leg.from,
                to: leg.to,
                meters: leg.meters,
                shinkansen: leg.shinkansen,
              ),
          ],
          changes: summary.changes,
          meters: summary.meters,
          alights: summary.alights,
          throughs: summary.throughs,
          estimated: summary.estimated,
          viaLabel: summary.viaLabel,
          entry: summary.entry,
          exit: summary.exit,
        );
      }(),
  ];
}
