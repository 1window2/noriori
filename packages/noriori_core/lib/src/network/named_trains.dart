import '../date/date_rules.dart';
import '../date/date_span.dart';
import '../date/period.dart';
import '../ids.dart';
import '../records/derived.dart';
import '../records/record.dart';
import 'journey_finder.dart';
import 'leg_line.dart';
import 'network.dart';
import 'network_data.dart';
import 'ride_interpreter.dart';
import 'route_resolver.dart';

// 애칭 열차를 법적 노선 구간으로 푼다 (DESIGN §2.13).
//
// 열차는 이름표다. 여기서 만든 구간은 손으로 고른 구간과 같은 [RideLeg]이고, 칸·거리·완주율은 그 구간만 본다. 열차의 판(기간)과 경로,
// 방향, 정차역을 아는 곳은 이 파일 하나다: 입력, 역 상세, 왕복, 기록 수정이 모두 여기에 묻는다.

/// 고른 날짜와 열차 판의 사이. [none]이 아니면 화면이 함께 알린다. 저장을 막는 것은 그날 다니지 않은 것이 확실할 때([notRunning])뿐이다.
enum TrainDateNote {
  none,

  /// 날짜를 모른다. 마지막 판(다니는 열차면 지금 판)으로 풀었다.
  undated,

  /// 판의 시작이나 끝이 범위라 그날 다녔는지 가릴 수 없다.
  maybe,

  /// 다닌 것이 확인된 첫날보다 앞이다. 그 앞의 시작은 모른다.
  beforeConfirmed,

  /// 다니기 시작한 날을 전혀 모르는 열차의, 자료 기준일보다 앞의 날이다.
  startUnknown,

  /// 다니기 전이다.
  beforeStart,

  /// 판과 판 사이의 쉰 때다(운휴, 없앴다가 되살린 이름).
  betweenEditions,

  /// 다니지 않게 된 뒤다.
  afterEnd;

  /// 그날 다니지 않은 것이 확실하다. 이 열차로는 기록할 수 없다.
  bool get notRunning => this == beforeStart || this == betweenEditions || this == afterEnd;
}

/// 두 역 사이를 그 열차로 탈 수 없는 까닭.
enum TrainBlock {
  /// 이 판에 없는 열차다.
  unknownTrain,

  /// 두 역이 같다.
  sameStation,

  /// 한 역이라도 경로에 없다.
  offPath,

  /// 그 방향으로는 다니지 않는다.
  wrongWay,

  /// 경로에는 있지만 타는 역에 서지 않거나 내리기만 한다.
  noBoarding,

  /// 경로에는 있지만 내리는 역에 서지 않거나 타기만 한다.
  noAlighting,

  /// 그날 그 선로를 탈 수 없다(개업 전·폐지·운휴).
  notOnDate,
}

/// 경로의 운행일 조건. 원문([NetTrainPath.condition])의 첫머리에서 읽는다.
enum TrainDays {
  any,
  weekday,
  holiday,

  /// 요일로 말할 수 없는 조건(冬季, 特定日).
  other;

  /// 경로의 조건 [condition]이 비어 있으면 열차의 운행 꼴 [cadence](`weekend`·`seasonal`)로 읽는다.
  static TrainDays of(String? condition, {String? cadence}) => switch (condition) {
        null || '' => switch (cadence) { 'weekend' => holiday, 'seasonal' => other, _ => any },
        final text when text.startsWith('平日') => weekday,
        final text when text.contains('休日のみ') => holiday,
        _ => other,
      };

  /// 그날 다니는 요일인가. 공휴일 표가 없어 월~금의 「休日」은 가릴 수 없다. 하루가 아닌 날짜와 요일이 아닌 조건도 그렇다.
  Sure fits(DateSpan? day) {
    if (this == any) return Sure.yes;
    if (this == other || day == null || !day.isDay) return Sure.maybe;
    final weekend = DateTime.parse('${day.lo}T00:00:00Z').weekday >= DateTime.saturday;
    if (weekend) return this == holiday ? Sure.yes : Sure.no;
    return this == weekday ? Sure.yes : Sure.maybe;
  }
}

/// 열차 [train]의 경로 [path]가 그날 다니는가. 조건에 날짜가 섞여 있으면(「12月1日〜4月14日の休日」) 요일이 맞아도 확실하지 않다.
Sure trainRunsOn(NetNamedTrain train, NetTrainPath path, DateSpan? day) {
  final fits = TrainDays.of(path.condition, cadence: train.cadence).fits(day);
  return fits == Sure.yes && _datedCondition.hasMatch(path.condition ?? '') ? Sure.maybe : fits;
}

final _datedCondition = RegExp(r'\d+[年月日]');

/// 고른 두 역 사이를 가는 길 하나. 그 사이의 선로가 같은 경로들은 하나로 합쳤다.
final class TrainWay {
  const TrainWay({required this.paths, required this.legs, required this.edges, required this.meters, required this.fits, required this.isDefault});

  /// 이 길로 가는 경로들. 판의 차례다.
  final List<NetTrainPath> paths;

  /// 법적 노선 구간. 구간 사이는 모두 같은 열차로 직통이라 환승한 역이 없다. 한 기록의 [Ride.legs]로 그대로 쓴다.
  final List<RideLeg> legs;

  /// 지나는 칸(타는 차례).
  final List<String> edges;
  final int meters;

  /// 운행일 조건이 그날에 맞는가. 맞지 않는 길은 맞는 길이 하나도 없을 때만 후보로 남는다.
  final Sure fits;

  /// 처음 보일 길이다.
  final bool isDefault;

  /// 이 길이 칸 [want]를 빠짐없이, 그것만 지나는가. 되돌아가는 열차(函館에서 방향을 바꾼 北斗星)는 같은 칸을 두 번 지나 [edges]에 두 번 있으므로
  /// 수가 아니라 집합으로 견준다.
  bool covers(Set<String> want) {
    final mine = edges.toSet();
    return mine.length == want.length && want.containsAll(mine);
  }

  /// 한 번에 기록의 구간 꼴. 구간마다의 거리는 [network]의 [day] 값이다.
  List<JourneyLeg> journeyLegs(Network network, {DateSpan? day}) {
    final resolver = RouteResolver(network);
    return [
      for (final leg in legs)
        JourneyLeg(
          lineId: leg.lineId.value,
          routeId: leg.routeId.value,
          from: leg.fromNode.value,
          to: leg.toNode.value,
          meters: resolver.record(leg.routeId.value, leg.fromNode.value, leg.toNode.value, date: day, direction: leg.direction).meters ?? 0,
          direction: leg.direction,
        ),
    ];
  }
}

/// [NamedTrains.resolve]의 답.
final class TrainAnswer {
  const TrainAnswer({this.train, this.edition, this.note = TrainDateNote.none, this.ways = const [], this.block});

  final NetNamedTrain? train;

  /// 푼 판의 번호.
  final int? edition;
  final TrainDateNote note;

  /// 고를 길. 둘 이상이면 그 사이의 법적 선로가 다르다.
  final List<TrainWay> ways;

  /// [ways]가 빈 까닭.
  final TrainBlock? block;

  /// 묻지 않고 쓸 길: 하나뿐이거나 기본 길이다. null이면 사용자가 고른다.
  TrainWay? get initial => ways.length == 1 ? ways.single : ways.where((way) => way.isDefault).firstOrNull;
}

/// 화면에 적는 열차의 종별: `kind`이되, 등급이 아닌 두 값만 등급으로 바꾼다 (DESIGN §2.13). 구간으로 부르는 유료 특급(`route_group`)은 특급이다.
/// 공항 열차(`airport`)는 이름이나 다른 표기 [texts]에 快速이 있으면 쾌속(快速エアポート), 없으면 특급(はるか·スカイライナー)이다.
String trainClass(String kind, Iterable<String> texts) => switch (kind) {
      'route_group' => 'ltd_exp',
      'airport' => texts.any((text) => text.contains('快速')) ? 'rapid' : 'ltd_exp',
      _ => kind,
    };

/// 경로 [path]의 두 끝 역. 정차역을 알면 처음과 마지막에 서는 역이다.
({String from, String to}) trainEnds(NetTrainPath path) => path.stops.length > 1
    ? (from: path.stops.first.node, to: path.stops.last.node)
    : (from: path.parts.first.from, to: path.parts.last.to);

/// 경로의 역 하나.
final class TrainStation {
  const TrainStation({required this.node, required this.use});

  final String node;

  /// 앞에서 뒤로 갈 때의 것이다. 정차역을 모르는 판은 모두 보통 정차다.
  final TrainStopUse use;
}

/// 경로가 서는 자리 하나. `cell`은 앞에서부터 지난 칸의 수이고, `use`는 앞에서 뒤로 갈 때의 것이다.
typedef TrainHalt = ({int cell, String node, TrainStopUse use});

/// 어느 날로 펼친 경로 ([NamedTrains.trackOf]).
final class TrainTrack {
  const TrainTrack({required this.halts, required this.edges, required this.lines});

  /// 서는 역(차례대로).
  final List<TrainHalt> halts;

  /// 지나는 칸(차례대로).
  final List<String> edges;

  /// 칸마다 그날 맡은 노선. 길이를 그 노선 시대의 것으로 잰다(`edges`와 나란하다).
  final List<String?> lines;
}

/// 한 열차로 이어진 두 구간의 경계에서 그 열차가 하는 일 ([NamedTrains.seamOf]).
enum TrainSeam {
  /// 그 열차의 경로가 두 구간을 덮지 않는다.
  apart,

  /// 덮지만 거기서 내렸다가 다시 탈 수 없다: 서지 않거나, 타기만 하거나 내리기만 한다.
  passes,

  /// 서서 타고 내릴 수 있다. 정차역을 모르는 판도 그렇게 본다.
  calls,
}

/// 역에 서는 열차 하나 ([NamedTrains.trainsAtStation]).
final class TrainAtStation {
  const TrainAtStation({required this.train, required this.uses, required this.note, required this.fits, required this.days});

  /// 그날 다니는 날인가. 날짜를 모르면 아마다. 맞지 않는 것이 확실한 열차는 목록에 없다.
  final Sure fits;

  /// 운행일의 꼴. 경로마다 다르면 그날에 가장 맞는 것이다.
  final TrainDays days;

  final NetNamedTrain train;

  /// 그 역에 서는 방식들. 양방향으로 다니는 경로면 두 방향의 것이 다 있다.
  final Set<TrainStopUse> uses;
  final TrainDateNote note;
}

/// 고친 기록에서 열차를 떼는 까닭. null이면 지킨다 ([NamedTrains.keeps]).
enum TrainRelease {
  /// 이 판에 없는 열차다.
  unknownTrain,

  /// 그날 다니지 않은 열차다.
  notRunning,

  /// 구간이 그 열차의 경로를 벗어난다.
  offPath,

  /// 그 방향으로는 다니지 않는 경로다.
  wrongWay,

  /// 타거나 내린 역에 서지 않는다.
  notAStop,
}

/// 애칭 열차 해석기. 선로망마다 하나를 두고 쓴다([NamedTrains.of]).
final class NamedTrains {
  NamedTrains._(this.network)
      : _resolver = RouteResolver(network),
        _interpreter = RideInterpreter(network),
        _byId = {for (final train in network.data.trains) train.id: train};

  static final _kept = Expando<NamedTrains>('named trains');

  static NamedTrains of(Network network) => _kept[network] ??= NamedTrains._(network);

  final Network network;
  final RouteResolver _resolver;
  final RideInterpreter _interpreter;
  final Map<String, NetNamedTrain> _byId;

  /// 기록에 저장된 ID의 열차. 은퇴한 ID는 읽을 때만 옮긴다(`id_redirect`). 판에 없으면 null이다.
  NetNamedTrain? train(String id) => _byId[network.resolveId(id).id];

  /// 그날의 판. 확실한 판이 먼저이고, 없으면 그날일 수 있는 판 가운데 가장 늦은 것이다. 날짜를 모르면 마지막 판이다.
  /// 판 밖의 날은 가장 가까운 판(다니기 전이면 첫 판, 다니지 않게 된 뒤면 마지막 판, 쉰 때면 앞뒤 가운데 가까운 판)이고 까닭이 함께 있다.
  ///
  /// [date]는 적은 그대로의 날짜다. 기준일보다 이르면 날짜 모름이지만(DESIGN §4.6), 통째로 첫 판보다 앞이면 다니기 전인 것은 안다: 1949년의 のぞみ다.
  /// 미리 [Network.rideDate]를 거친 값을 주면 그 앞의 날이 날짜 모름으로 바뀌어 저장을 막지 못한다.
  ({int index, TrainDateNote note}) editionOn(NetNamedTrain train, DateSpan? date) {
    final last = train.editions.length - 1;
    if (date != null && stateOfPeriod(date, train.editions.first.period) == PeriodState.before) {
      return (index: 0, note: train.editions.first.startKnown ? TrainDateNote.beforeStart : TrainDateNote.beforeConfirmed);
    }
    final day = network.rideDate(date);
    if (day == null) return (index: last, note: TrainDateNote.undated);
    int? maybe;
    for (var i = last; i >= 0; i--) {
      final period = _periodOf(train, i);
      switch (stateOfPeriod(day, period)) {
        case PeriodState.yes:
          final asOf = network.data.asOf;
          final unsure = period.startUnknown && asOf != null && earlier(day.hi, asOf) == day.hi && day.hi != asOf;
          return (index: i, note: unsure ? TrainDateNote.startUnknown : TrainDateNote.none);
        case PeriodState.maybe:
          maybe ??= i;
        default:
          break;
      }
    }
    if (maybe != null) return (index: maybe, note: TrainDateNote.maybe);
    if (stateOfPeriod(day, _periodOf(train, last)) == PeriodState.after) return (index: last, note: TrainDateNote.afterEnd);
    // 앞뒤 판 사이의 쉰 때다. 뒤 판의 시작을 모르면 그 전에 다시 다녔을 수 있다
    final next = train.editions.indexWhere((edition) => stateOfPeriod(day, edition.period) == PeriodState.before);
    if (!train.editions[next].startKnown) return (index: next, note: TrainDateNote.beforeConfirmed);
    final since = _daysBetween(train.editions[next - 1].period.toHi, day.lo), until = _daysBetween(day.hi, train.editions[next].period.fromLo);
    return (index: until < since ? next : next - 1, note: TrainDateNote.betweenEditions);
  }

  /// 판 [i]의 열차를 탈 수 있는 기간. 밤을 새워 가는 열차는 마지막으로 떠난 다음 날 아침에 닿으므로, 뒤를 잇는 판이 없으면 하루를 더한다.
  NetPeriod _periodOf(NetNamedTrain train, int i) {
    final period = train.editions[i].period;
    if (train.kind != 'night' || !period.ended) return period;
    if (i + 1 < train.editions.length && follows(period, train.editions[i + 1].period).possible) return period;
    return NetPeriod.fromRow(fromLo: period.fromLo, fromHi: period.fromHi, toLo: dayAfter(period.toLo), toHi: dayAfter(period.toHi));
  }

  static int _daysBetween(String from, String to) => DateTime.parse('${to}T00:00:00Z').difference(DateTime.parse('${from}T00:00:00Z')).inDays;

  /// 그날일 수 있는 판의 번호. [editionOn]의 판이 먼저이고, 그날일 수만 있는 다른 판이 최근 것부터 뒤따른다. 연도만 아는 날짜(1961년의 名阪特急)는
  /// 경로가 바뀐 해의 앞뒤 판이 모두 후보다. 날짜를 모르거나 판 밖의 날이면 [editionOn]의 판 하나다.
  List<int> editionsOn(NetNamedTrain train, DateSpan? date) {
    final (:index, note: _) = editionOn(train, date);
    final day = network.rideDate(date);
    return [
      index,
      if (day != null && stateOfPeriod(day, _periodOf(train, index)).possible)
        for (var i = train.editions.length - 1; i >= 0; i--)
          if (i != index && stateOfPeriod(day, _periodOf(train, i)).possible) i,
    ];
  }

  /// 이름 곁에 적는 대표 구간: 그날 판의 기본 경로(없으면 첫 경로)의 두 끝이다. 한 갈래를 보이는 화면은 그 갈래의 두 끝을 적는다.
  ({String from, String to})? spanOf(NetNamedTrain train, DateSpan? date) {
    if (train.editions.isEmpty) return null;
    final paths = train.editions[editionOn(train, date).index].paths;
    final path = paths.where((path) => path.isDefault).firstOrNull ?? paths.firstOrNull;
    return path == null || path.parts.isEmpty ? null : trainEnds(path);
  }

  /// 열차로 [from]에서 [to]까지 가는 길 (DESIGN §2.13).
  ///
  /// 두 역은 같은 역 묶음의 어느 노드여도 된다. [date]는 기록에 적을 날짜이고 기준일보다 이르면 날짜 모름으로 본다(첫 판보다 앞이면 다니기 전이다, [editionOn]). [path]를 주면 그 번호의
  /// 경로만, [among]을 주면 그 경로들만 본다. [lineName]·[nodeName]은 저장할 이름표다.
  ///
  /// 연도나 달만 아는 날짜가 여러 판에 걸치면 그 판들의 길을 모두 모은다: 어느 판으로 탔는지는 날짜가 말하지 않는다. 판의 번호는 길이 있는 첫 판의 것이다.
  TrainAnswer resolve(
    String trainId,
    String from,
    String to, {
    DateSpan? date,
    int? path,
    Set<NetTrainPath>? among,
    String Function(String lineId)? lineName,
    String Function(String node)? nodeName,
  }) {
    final train = this.train(trainId);
    if (train == null || train.editions.isEmpty) return const TrainAnswer(block: TrainBlock.unknownTrain);
    final day = network.rideDate(date);
    final note = editionOn(train, date).note;
    final editions = editionsOn(train, date);
    TrainAnswer refuse(TrainBlock block) => TrainAnswer(train: train, edition: editions.first, note: note, block: block);
    if (network.sameStation(from, to)) return refuse(TrainBlock.sameStation);

    // 까닭은 가장 멀리까지 간 것을 알린다: 경로에 없음 < 방향 < 타는 역 < 내리는 역 < 그날
    var block = TrainBlock.offPath;
    void miss(TrainBlock found) {
      if (found.index > block.index) block = found;
    }

    final ways = <_FoundWay>[];
    int? found;
    for (final index in editions) {
      ways.addAll(_waysIn(train, train.editions[index], from, to, day, miss, date: date, path: path, among: among, lineName: lineName, nodeName: nodeName));
      if (ways.isNotEmpty) found ??= index;
    }
    if (ways.isEmpty) return refuse(block);
    // 요일이 맞지 않는 길은 맞는 길이 있으면 뺀다(S-TRAIN의 평일 길과 토휴일 길)
    final open = ways.any((way) => way.fits.possible) ? [for (final way in ways) if (way.fits.possible) way] : ways;
    final merged = <String, List<_FoundWay>>{};
    for (final way in open) {
      (merged[way.edges.join('\u0000')] ??= []).add(way);
    }
    return TrainAnswer(
      train: train,
      edition: found,
      note: note,
      ways: [
        for (final group in merged.values)
          TrainWay(
            paths: [for (final way in group) way.path],
            legs: group.first.legs,
            edges: group.first.edges,
            meters: group.first.meters,
            fits: group.map((way) => way.fits).reduce((a, b) => a.index >= b.index ? a : b),
            isDefault: group.any((way) => way.path.isDefault),
          ),
      ],
    );
  }

  /// 판 하나에서 [from]부터 [to]까지 가는 경로마다의 길. 갈 수 없는 경로의 까닭은 [miss]에 알린다.
  List<_FoundWay> _waysIn(NetNamedTrain train, NetTrainEdition edition, String from, String to, DateSpan? day, void Function(TrainBlock) miss,
      {DateSpan? date, int? path, Set<NetTrainPath>? among, String Function(String lineId)? lineName, String Function(String node)? nodeName}) {
    final ways = <_FoundWay>[];
    for (final candidate in edition.paths) {
      if (path != null && candidate.index != path || among != null && !among.contains(candidate)) continue;
      final shape = _shapeOf(edition, candidate, day);
      if (shape == null) {
        miss(TrainBlock.notOnDate);
        continue;
      }
      final span = _spanOf(edition, shape, from, to, miss);
      if (span == null) continue;
      final legs = _legsOf(shape, span, day, lineName: lineName, nodeName: nodeName);
      final ride = Ride.draft(legs: legs, dateInput: date?.raw);
      final expansions = _interpreter.expansions(ride);
      if (expansions.any((e) => !e.saved && e.status != ResolveStatus.needsInput) || _interpreter.unridable(ride)) {
        miss(TrainBlock.notOnDate);
        continue;
      }
      final edges = [
        for (final (i, e) in expansions.indexed) ..._ridden(e.saved ? e.edges : _edgesIn(shape, span, i), legs[i].fromNode.value),
      ];
      ways.add((
        path: candidate,
        legs: legs,
        edges: edges,
        meters: expansions.fold(0, (sum, e) => sum + (e.meters ?? 0)),
        fits: trainRunsOn(train, candidate, day),
      ));
    }
    return ways;
  }

  /// 판 [edition]의 경로 [path]에서 고를 수 있는 역. 앞에서 뒤로 가는 차례다. 정차역을 모르는 판은 그날 그 노선이 서는 역 모두다.
  List<TrainStation> stationsOf(NetTrainEdition edition, NetTrainPath path, {DateSpan? date}) =>
      [for (final halt in trackOf(edition, path, date: date)?.halts ?? const <TrainHalt>[]) TrainStation(node: halt.node, use: halt.use)];

  /// 판 [edition]의 경로 [path]를 그날의 선로로 펼친 것. 어느 날로도 이어지지 않으면 null이다.
  TrainTrack? trackOf(NetTrainEdition edition, NetTrainPath path, {DateSpan? date}) {
    final shape = _shapeOf(edition, path, network.rideDate(date));
    if (shape == null) return null;
    final lines = [
      for (final (k, part) in shape.parts.indexed)
        if (network.routes[path.parts[k].routeId]?.lineId case final line)
          for (final edge in part.edges) line == null ? null : _resolver.lineOn(edge, line, network.rideDate(date)),
    ];
    if (shape.uses != null) return TrainTrack(halts: shape.stops, edges: shape.edges, lines: lines);
    final halts = <TrainHalt>[];
    var before = 0;
    for (final (k, part) in shape.parts.indexed) {
      for (final (i, node) in part.nodes.indexed) {
        if (halts.isNotEmpty && network.sameStation(halts.last.node, node)) continue;
        if (network.stopsOn(path.parts[k].routeId, node, shape.day)) halts.add((cell: before + i, node: node, use: TrainStopUse.stop));
      }
      before += part.edges.length;
    }
    return TrainTrack(halts: halts, edges: shape.edges, lines: lines);
  }

  /// 판 [edition]의 경로가 지나는 칸을 맡은 회사들(지나는 차례). 긴 노선을 여러 회사가 나눠 맡으면 달리는 구간의 회사만이다.
  /// 날짜를 모르면 지금(끝난 판이면 마지막) 회사다. [paths]를 주면 그 경로들의 회사만이다: 갈래마다 회사가 다르다(踊り子의 伊豆急下田과 修善寺).
  List<String> operatorsOf(NetTrainEdition edition, {DateSpan? date, Iterable<NetTrainPath>? paths}) {
    final day = network.rideDate(date);
    final asOf = network.data.asOf;
    final on = day ?? (edition.period.ended || asOf == null ? null : DateSpan.parse(asOf));
    return {
      for (final path in paths ?? edition.paths)
        if ({for (final part in path.parts) ?network.routes[part.routeId]?.lineId} case final lines)
          for (final edge in trackOf(edition, path, date: date)?.edges ?? const <String>[]) ...network.operatorsOfEdge(edge, on, among: lines),
    }.toList();
  }

  /// 두 역을 잇는 열차 (한 번에 기록). 정차역을 아는 판만, 그날 다니지 않은 열차는 뺀다. 팩의 차례다. 날짜를 모르면 지금 다니는 열차다.
  List<TrainAnswer> trainsBetween(String from, String to, {DateSpan? date}) {
    final there = {for (final train in _byStation[network.groupOf(to)] ?? const <NetNamedTrain>[]) train.id};
    return [
      for (final train in _byStation[network.groupOf(from)] ?? const <NetNamedTrain>[])
        if (there.contains(train.id) && _runs(train, date))
          if (resolve(train.id, from, to, date: date) case final answer when answer.ways.isNotEmpty) answer,
    ];
  }

  /// 열차 [trainId]가 그날 서는 역 묶음. 이 판에 없는 열차이거나 정차역을 아는 판이 없으면 null이다.
  ///
  /// - [legs]를 주면 그 구간을 달리는 경로의 역만이다. 갈래와 상·하행의 정차역이 다르다(ひだ의 大阪 발착). 그런 경로가 없으면 모든 경로의 것이다.
  /// - 그날일 수 있는 판이 여럿이면 합친 것이다. 날짜를 모르면 모든 판을 합친다: 옛 정차역을 지나쳤다고 말하지 않는다.
  /// - `certain`이 거짓이면 그 가운데 정차역을 모르는 판이 있다. 목록에 없는 역이라도 지나쳤다고 말할 수 없다.
  ({Set<String> groups, bool certain})? stopsOf(String trainId, {DateSpan? date, List<RideLeg>? legs}) {
    final train = this.train(trainId);
    if (train == null || train.editions.isEmpty) return null;
    final day = network.rideDate(date);
    var paths = [for (final edition in day == null ? train.editions : [for (final index in editionsOn(train, date)) train.editions[index]]) for (final path in edition.paths) (edition: edition, path: path)];
    if (legs != null) {
      final (:runs, wrongWay: _) = _runsOf(legs, date);
      final placed = [for (final place in runs.isEmpty ? const <_Place>[] : _placesOf(train, runs, day)) if (!place.backwards) place];
      final halting = placed.where((place) => place.stops);
      final along = {for (final place in halting.isEmpty ? placed : halting) place.path};
      if (along.isNotEmpty) paths = [for (final item in paths) if (along.contains(item.path)) item];
    }
    if (paths.every((item) => !item.edition.stopsKnown)) return null;
    return (
      groups: {for (final item in paths) if (item.edition.stopsKnown) for (final stop in item.path.stops) network.groupOf(stop.node)},
      certain: paths.every((item) => item.edition.stopsKnown),
    );
  }

  /// 열차 [trainId]로 탄 구간 [legs]에서 그 열차가 지나치는 것이 확실한 역인가. 정차역을 모르면 아무 역도 아니다.
  bool Function(String node) passingOf(String trainId, List<RideLeg> legs, {DateSpan? date}) {
    final stops = stopsOf(trainId, date: date, legs: legs);
    return stops == null || !stops.certain ? (_) => false : (node) => !stops.groups.contains(network.groupOf(node));
  }

  /// 노선 [lineId]를 달리는 열차 (노선 상세). 그날 다니지 않은 열차는 뺀다. 날짜를 모르면 지금 다니는 열차다.
  List<NetNamedTrain> trainsOnLine(String lineId, {DateSpan? date}) {
    final day = network.rideDate(date);
    final routes = network.routesOfLine(lineId).toSet();
    return [
      for (final train in network.data.trains)
        if (train.editions.isNotEmpty)
          if (editionOn(train, date) case (:final index, :final note)
              when !note.notRunning &&
                  !(day == null && train.editions[index].period.ended) &&
                  train.editions[index].paths.any((path) => path.parts.any((part) => routes.contains(part.routeId))))
            train,
    ];
  }

  /// 정차역을 아는 판으로 그날 다녔는가. 그날일 수 있는 판이 여럿이면 하나라도 알면 된다.
  bool _runs(NetNamedTrain train, DateSpan? date) {
    if (editionOn(train, date).note.notRunning) return false;
    final day = network.rideDate(date);
    return editionsOn(train, date).any((index) => train.editions[index].stopsKnown && !(day == null && train.editions[index].period.ended));
  }

  /// 역 [node]에 서는 열차 (역 상세). 정차역을 모르는 판은 싣지 않는다. 그날 다니지 않은 열차도 뺀다. 팩의 차례다.
  /// 날짜를 모르면 지금 다니는 열차다.
  ///
  /// 그날 그 역의 그 노선에 서고, 역 곁의 칸을 그날 지날 수 있고, 운행일 조건이 맞는 경로만 센다. 시작을 모르는 열차가 선로가 없던 날(1955년 京都의
  /// 新幹線)에 서지 않는다. 요일이 맞지 않는 열차는 빼고, 가릴 수 없는 것(휴일 운행 열차의 평일)은 남기고 [TrainAtStation.fits]로 알린다.
  List<TrainAtStation> trainsAtStation(String node, {DateSpan? date}) {
    final day = network.rideDate(date);
    final out = <TrainAtStation>[];
    final group = network.groupOf(node);
    for (final train in _byStation[group] ?? const <NetNamedTrain>[]) {
      final note = editionOn(train, date).note;
      if (note.notRunning) continue;
      var best = (fits: Sure.no, days: TrainDays.any);
      bool runs(NetTrainPath path) {
        final fits = trainRunsOn(train, path, day);
        if (fits.index > best.fits.index) best = (fits: fits, days: TrainDays.of(path.condition, cadence: train.cadence));
        return fits.possible;
      }

      final uses = <TrainStopUse>{
        for (final index in editionsOn(train, date))
          if (train.editions[index] case final edition when edition.stopsKnown && !(day == null && edition.period.ended))
            for (final path in edition.paths)
              for (final stop in path.stops)
                if (network.groupOf(stop.node) == group && _callsOn(path, stop, day) && runs(path)) ...[stop.use, if (!path.forward) stop.use.reversed],
      };
      if (uses.isNotEmpty) out.add(TrainAtStation(train: train, uses: uses, note: note, fits: best.fits, days: best.days));
    }
    return out;
  }

  /// 역 [node]에 서는 열차 [train]을 어느 회사 아래에 적는가 (역 상세의 묶음, DESIGN §8.5). 그 역에 서는 경로를 모르면 null이다.
  ///
  /// 1. 그 역에서 열차가 지나는 칸을 맡은 회사다.
  /// 2. 회사의 경계역이라 둘이면 경로의 앞쪽 회사다. 경로는 기본 경로이고, 기본 경로가 이 역에 서지 않으면 서는 것 가운데 첫 경로다.
  /// 3. 그 회사가 JR이 아니고 열차가 달리는 거리의 절반이 안 되면, 가장 긴 거리를 맡은 회사다. 남의 선로를 잠깐 빌려 지나는 열차(가나자와의
  ///    能登かがり火, 伊豆急行 구간의 踊り子)가 선로 주인의 열차로 보이지 않는다.
  String? operatorAtStation(NetNamedTrain train, String node, {DateSpan? date}) {
    final day = network.rideDate(date);
    final asOf = network.data.asOf;
    final group = network.groupOf(node);
    final calling = [
      for (final index in editionsOn(train, date))
        if (train.editions[index] case final edition when edition.stopsKnown && !(day == null && edition.period.ended))
          for (final path in edition.paths)
            if (path.stops.any((stop) => network.groupOf(stop.node) == group && _callsOn(path, stop, day)) && trainRunsOn(train, path, day).possible)
              (edition: edition, path: path),
    ];
    for (final (:edition, :path) in [...calling.where((at) => at.path.isDefault), ...calling.where((at) => !at.path.isDefault)]) {
      final track = trackOf(edition, path, date: date);
      final cell = track?.halts.where((halt) => network.groupOf(halt.node) == group).firstOrNull?.cell;
      if (track == null || cell == null || track.edges.isEmpty) continue;
      final on = day ?? (asOf == null ? null : DateSpan.parse(asOf));
      final lines = {for (final part in path.parts) ?network.routes[part.routeId]?.lineId};
      String? holder(String edge) => network.operatorsOfEdge(edge, on, among: lines).firstOrNull;
      final here = holder(track.edges[cell > 0 ? cell - 1 : 0]);
      if (here != null && _jr.contains(here)) return here;
      final meters = <String, int>{};
      var all = 0;
      for (final edge in track.edges) {
        final length = network.edges[edge]?.meters ?? 0;
        all += length;
        if (holder(edge) case final id?) meters[id] = (meters[id] ?? 0) + length;
      }
      if (here != null && meters[here]! * 2 >= all) return here;
      // 같은 거리면 앞쪽 회사다
      return meters.entries.fold<MapEntry<String, int>?>(null, (best, at) => best == null || at.value > best.value ? at : best)?.key;
    }
    return null;
  }

  late final Set<String> _jr = {for (final operator in network.data.operators) if (operator.category == 'jr') operator.id};

  /// 경로 [path]의 열차가 정차역 [stop]에 그날 설 수 있는가. 날짜를 모르면 보지 않는다.
  bool _callsOn(NetTrainPath path, NetTrainStop stop, DateSpan? day) {
    if (day == null) return true;
    final part = path.parts[stop.part];
    if (!network.stopsOn(part.routeId, stop.node, day)) return false;
    // 부분이 바뀌는 역은 이웃 부분의 칸으로 들고 난다
    for (final k in {stop.part, if (stop.node == part.from) stop.part - 1, if (stop.node == part.to) stop.part + 1}) {
      if (k < 0 || k >= path.parts.length) continue;
      final route = path.parts[k].routeId;
      final at = k == stop.part ? stop.node : (k < stop.part ? path.parts[k].to : path.parts[k].from);
      if (network.hops(route).any((hop) => (hop.a == at || hop.b == at) && network.edgeUsable(route, hop.edge, day).ridable)) return true;
    }
    return false;
  }

  /// 서는 역이 하나도 없고 애칭 열차만 지나는 선로의 칸 → 그 선로.
  late final Map<String, String> _bypasses = {
    for (final route in {
      for (final train in network.data.trains)
        for (final edition in train.editions)
          for (final path in edition.paths)
            for (final part in path.parts) part.routeId,
    })
      if (network.stops(route).every((stop) => !stop.isStop))
        for (final hop in network.hops(route)) hop.edge: route,
  };

  /// 그 선로를 지나는 열차. 나머지 열차는 볼 것이 없다.
  late final List<NetNamedTrain> _bypassing = [
    for (final train in network.data.trains)
      if (train.editions.any((edition) => edition.paths.any((path) => _bypassRoutes(path).isNotEmpty))) train,
  ];

  Set<String> _bypassRoutes(NetTrainPath path) => {for (final part in path.parts) if (_bypasses.containsValue(part.routeId)) part.routeId};

  final _closed = <String, Set<String>>{};

  /// [from]에서 [to]까지 갈 때 지날 수 없는 애칭 열차 전용 선로의 칸. 그날(모르면 지금) 다니며 그 선로를 지나는 열차가 두 역에 모두 서면 지날 수
  /// 있다. 정차역을 모르는 판은 경로의 두 끝에만 서는 것으로 본다. 다니기 전·쉰 때·없어진 뒤의 날에는 [editionsOn]이 가까운 판을 주므로 먼저 거른다.
  Set<String> closedBypasses(String from, String to, DateSpan? day) {
    if (_bypasses.isEmpty) return const {};
    final a = network.groupOf(from);
    final b = network.groupOf(to);
    final key = '$a\u0000$b\u0000${day?.lo}\u0000${day?.hi}';
    if (_closed[key] case final found?) return found;
    if (_closed.length >= _bypassesKept) _closed.clear();
    final open = <String>{
      for (final train in _bypassing)
        if (!editionOn(train, day).note.notRunning)
          for (final index in editionsOn(train, day))
            if (!(day == null && train.editions[index].period.ended))
              for (final path in train.editions[index].paths)
                if (_groupsOf(train.editions[index], path) case final groups when groups.contains(a) && groups.contains(b)) ..._bypassRoutes(path),
    };
    return _closed[key] = {
      for (final MapEntry(key: edge, value: route) in _bypasses.entries)
        if (!open.contains(route)) edge,
    };
  }

  /// 기억하는 두 역 쌍의 수.
  static const _bypassesKept = 64;

  Set<String> _groupsOf(NetTrainEdition edition, NetTrainPath path) {
    if (edition.stopsKnown) return {for (final stop in path.stops) network.groupOf(stop.node)};
    final (:from, :to) = trainEnds(path);
    return {network.groupOf(from), network.groupOf(to)};
  }

  late final Map<String, List<NetNamedTrain>> _byStation = () {
    final out = <String, List<NetNamedTrain>>{};
    for (final train in network.data.trains) {
      final groups = {
        for (final edition in train.editions)
          for (final path in edition.paths)
            for (final stop in path.stops) network.groupOf(stop.node),
      };
      for (final group in groups) {
        (out[group] ??= []).add(train);
      }
    }
    return out;
  }();

  /// 고친 기록이 여전히 그 열차로 탄 것인가. 지키면 null, 아니면 떼는 까닭이다. 구간·날짜 수정과 나누기, 이어 탄 기록의 재구성이 모두 이
  /// 하나로 정한다 (DESIGN §2.13).
  ///
  /// - 구간들이 그날 그 열차의 한 경로 안에서 다니는 방향으로 끊김 없이 이어져야 한다.
  /// - 내렸거나 탄 끝([fromAlighted]·[toAlighted])은 그 열차가 서는 역이어야 한다. 통과로 적힌 끝(나눈 자리)은 보지 않는다.
  /// - 그날 다니지 않은 것이 확실하면 뗀다. 시작을 모르는 앞날과 범위 날짜는 지킨다. 날짜를 모르면 어느 판이든 맞으면 지킨다.
  /// - 풀지 못한 구간이 섞였으면 푼 구간만 본다: 자료의 고장이 열차를 떼지 않는다.
  TrainRelease? keeps(String trainId, List<RideLeg> legs, {DateSpan? date, bool fromAlighted = true, bool toAlighted = true}) {
    final train = this.train(trainId);
    if (train == null || train.editions.isEmpty) return TrainRelease.unknownTrain;
    if (editionOn(train, date).note.notRunning) return TrainRelease.notRunning;
    return onPath(trainId, legs, date: date, fromAlighted: fromAlighted, toAlighted: toAlighted);
  }

  /// 구간들이 그 열차의 경로인가. [keeps]에서 그날 다녔는지만 뺀 판정이다: 다니지 않게 된 뒤의 날로 적은 기록(2012년의 富士)은 가장 가까운 판의
  /// 경로로 본다. 연도만 아는 날짜면 그해일 수 있는 판을 모두 견준다([editionsOn]).
  TrainRelease? onPath(String trainId, List<RideLeg> legs, {DateSpan? date, bool fromAlighted = true, bool toAlighted = true}) {
    final train = this.train(trainId);
    if (train == null || train.editions.isEmpty) return TrainRelease.unknownTrain;
    final (:runs, :wrongWay) = _runsOf(legs, date);
    if (wrongWay) return TrainRelease.wrongWay;
    if (runs.isEmpty) return null;
    var release = TrainRelease.offPath;
    for (final place in _placesOf(train, runs, network.rideDate(date), fromAlighted: fromAlighted, toAlighted: toAlighted)) {
      if (place.backwards) {
        if (release == TrainRelease.offPath) release = TrainRelease.wrongWay;
      } else if (place.stops) {
        return null;
      } else {
        release = TrainRelease.notAStop;
      }
    }
    return release;
  }

  /// 구간들이 지나는 칸을 이어진 토막으로 묶은 것. 풀지 못한 구간에서 끊긴다. 한 방향 칸을 거슬렀으면 `wrongWay`다.
  ({List<_Run> runs, bool wrongWay}) _runsOf(List<RideLeg> legs, DateSpan? date) {
    final expansions = _interpreter.expansions(Ride.draft(legs: legs, dateInput: date?.raw));
    final runs = <_Run>[];
    var open = false;
    for (final (i, e) in expansions.indexed) {
      if (e.reason == ExpandReason.oneWay) return (runs: const [], wrongWay: true);
      if (!e.saved || e.edges.isEmpty) {
        open = false;
        continue;
      }
      final edges = _ridden(e.edges, network.resolveId(legs[i].fromNode).id);
      if (open) {
        runs.last.edges.addAll(edges);
        runs[runs.length - 1] = (edges: runs.last.edges, first: runs.last.first, last: i == expansions.length - 1);
      } else {
        runs.add((edges: [...edges], first: i == 0, last: i == expansions.length - 1));
      }
      open = true;
    }
    return (runs: runs, wrongWay: false);
  }

  /// 토막들 [runs]이 놓이는 경로와 방향. 그날일 수 있는 판의 것이고, 날짜를 모르면 모든 판이다(마지막 판부터). [cut]은 [_follow]와 같다.
  Iterable<_Place> _placesOf(NetNamedTrain train, List<_Run> runs, DateSpan? day, {bool fromAlighted = true, bool toAlighted = true, int? cut}) sync* {
    final editions = day == null ? train.editions.reversed : [for (final index in editionsOn(train, day)) train.editions[index]];
    for (final edition in editions) {
      for (final path in edition.paths) {
        final shape = _shapeOf(edition, path, day);
        if (shape == null) continue;
        for (final back in [false, true]) {
          final stops = _follow(shape, runs, back: back, fromAlighted: fromAlighted, toAlighted: toAlighted, cut: cut);
          if (stops != null) yield (path: path, backwards: back && path.forward, stops: stops);
        }
      }
    }
  }

  /// [before]를 고친 [after]. 고친 뒤에도 그 열차로 탄 것이면 그대로, 아니면 열차를 뗀 것이다([keeps]). 구간·날짜·두 끝의 승하차가 그대로면 보지
  /// 않는다: 메모만 고쳤다고 사용자가 고른 열차를 떼지 않는다. 이 판에 없는 열차는 견줄 경로가 없어, 구간을 고쳤을 때만 뗀다(DESIGN §2.13).
  /// [moved]는 사용자가 구간을 고쳤는가다. 주지 않으면 두 기록을 견준다(날짜를 고쳐 그날 계통으로 바뀐 구간은 고친 것이 아니다).
  Ride settle(Ride before, Ride after, {bool? moved}) {
    final train = after.namedTrainId;
    if (train == null) return after;
    bool same(RideLeg a, RideLeg b) =>
        a.routeId == b.routeId && a.fromNode == b.fromNode && a.toNode == b.toNode && a.direction == b.direction;
    final still = before.legs.length == after.legs.length && after.legs.indexed.every((e) => same(before.legs[e.$1], e.$2));
    final kept = before.namedTrainId == train &&
        before.dateInput == after.dateInput &&
        before.fromAlighted == after.fromAlighted &&
        before.toAlighted == after.toAlighted &&
        still;
    if (kept) return after;
    final date = after.dateInput;
    final why = keeps(train.value, after.legs,
        date: date == null ? null : DateSpan.parse(date), fromAlighted: after.fromAlighted, toAlighted: after.toAlighted);
    if (why == null) return after;
    if (why == TrainRelease.unknownTrain && before.namedTrainId == train && !(moved ?? !still)) return after;
    return after.withoutTrain();
  }

  /// [before]에서 나온 [after](나눈 조각, 승하차만 바꾼 이웃)의 열차. [before]가 그 열차로 탄 것인데 [after]는 아니면 뗀다: のぞみ가 서지 않는 静岡에서
  /// 내린 조각은 のぞみ가 아니다. [before]부터 맞지 않았으면(이 판에 없는 열차, 자료가 바뀐 기록) 견줄 근거가 없어 그대로 둔다.
  Ride carried(Ride before, Ride after) {
    TrainRelease? why(Ride ride) => keeps(ride.namedTrainId!.value, ride.legs,
        date: ride.dateInput == null ? null : DateSpan.parse(ride.dateInput!), fromAlighted: ride.fromAlighted, toAlighted: ride.toAlighted);
    if (before.namedTrainId == null || after.namedTrainId == null) return after;
    return why(before) == null && why(after) != null ? after.withoutTrain() : after;
  }

  /// 그 열차가 구간 [a]와 [b]의 경계에서 하는 일. 갈아타지 않고 잇는가는 경계 판정의 직통 근거다 (DESIGN §6.1). 방향까지 본다. 경계를 덮는 경로 가운데 하나라도 거기 서서 타고 내릴 수 있으면 [TrainSeam.calls]다.
  TrainSeam seamOf(String trainId, JourneyLeg a, JourneyLeg b, DateSpan? day) {
    final train = this.train(trainId);
    if (train == null || train.editions.isEmpty || editionOn(train, day).note.notRunning) return TrainSeam.apart;
    final legs = rideLegsOf([a, b]);
    final (:runs, :wrongWay) = _runsOf(legs, day);
    if (wrongWay) return TrainSeam.apart;
    // 한쪽을 풀지 못했으면 경계가 경로의 어디인지 몰라 막지 않는다
    if (runs.isEmpty) return TrainSeam.calls;
    final cut = runs.length == 1 && runs.single.first && runs.single.last ? _runsOf([legs.first], day).runs.single.edges.length : null;
    var seam = TrainSeam.apart;
    for (final place in _placesOf(train, runs, network.rideDate(day), fromAlighted: false, toAlighted: false, cut: cut)) {
      if (place.backwards) continue;
      if (place.stops) return TrainSeam.calls;
      seam = TrainSeam.passes;
    }
    return seam;
  }

  /// 칸 토막들이 경로 위에 차례대로 놓이는가. 놓이지 않으면 null, 놓이면 탄 역과 내린 역에 서는가이다. [cut]을 주면 첫 토막에서 칸을 그만큼 지난
  /// 역에 서서 내리고 다시 탈 수 있는가도 본다.
  bool? _follow(_Shape shape, List<_Run> runs, {required bool back, required bool fromAlighted, required bool toAlighted, int? cut}) {
    final track = back ? shape.edges.reversed.toList() : shape.edges;
    final n = track.length;
    bool halts(int at, {required bool boarding}) {
      final uses = shape.uses;
      if (uses == null) return true;
      final use = uses[back ? n - at : at];
      if (use == null) return false;
      final facing = back ? use.reversed : use;
      return boarding ? facing.boards : facing.alights;
    }

    bool? best;
    void place(int run, int after, bool stops) {
      if (run == runs.length) {
        best = (best ?? false) || stops;
        return;
      }
      final (:edges, :first, :last) = runs[run];
      for (var at = after; at + edges.length <= n; at++) {
        var same = true;
        for (var k = 0; k < edges.length && same; k++) {
          same = track[at + k] == edges[k];
        }
        if (!same) continue;
        final end = at + edges.length;
        place(
          run + 1,
          end,
          stops &&
              (!first || !fromAlighted || halts(at, boarding: true)) &&
              (!last || !toAlighted || halts(end, boarding: false)) &&
              (cut == null || run > 0 || halts(at + cut, boarding: false) && halts(at + cut, boarding: true)),
        );
        if (best ?? false) return;
      }
    }

    place(0, 0, true);
    return best;
  }

  // ── 경로의 꼴 ─────────────────────────────────────────────────────────

  final _shapes = <NetTrainPath, Map<String, _Shape?>>{};

  /// 기억하는 날 수(경로마다).
  static const _daysKept = 4;

  /// 경로를 칸으로 펼친 것. 그날 다닐 수 있던 선로로 펼치고, 그날 이어지지 않으면 판의 마지막 날(다니는 판이면 기준일)로 펼친다: 타는 구간만
  /// 그날 있으면 탈 수 있다. 어느 날로도 이어지지 않으면 null이다.
  _Shape? _shapeOf(NetTrainEdition edition, NetTrainPath path, DateSpan? day) {
    final kept = _shapes[path] ??= {};
    final key = day == null ? '' : '${day.lo}\u0000${day.hi}';
    if (kept.containsKey(key)) return kept[key];
    final home = _lastDay(edition);
    _Shape? found;
    for (final on in {?day, home}) {
      found = _expand(path, on, stopsKnown: edition.stopsKnown);
      if (found != null) break;
    }
    if (kept.length >= _daysKept) kept.remove(kept.keys.first);
    return kept[key] = found;
  }

  DateSpan _lastDay(NetTrainEdition edition) {
    final asOf = network.data.asOf;
    if (!edition.period.ended) return DateSpan.parse(asOf ?? later(edition.period.fromHi, network.floorDate));
    final last = dayBefore(edition.period.toLo);
    return DateSpan.parse(asOf == null ? last : earlier(last, asOf));
  }

  _Shape? _expand(NetTrainPath path, DateSpan day, {required bool stopsKnown}) {
    final parts = <({List<String> nodes, List<String> edges})>[];
    for (final part in path.parts) {
      final walked = _walk(part, day);
      if (walked == null) return null;
      parts.add(walked);
    }
    if (parts.isEmpty) return null;
    final stops = <({int cell, String node, TrainStopUse use})>[];
    var last = (0, -1);
    for (final stop in path.stops) {
      if (stop.part >= parts.length) continue;
      final nodes = parts[stop.part].nodes;
      // 정차역은 경로 차례로 적혀 있다. 되돌아 같은 역을 두 번 지나면 뒤의 자리다
      final at = nodes.indexOf(stop.node, stop.part == last.$1 ? last.$2 + 1 : 0);
      if (at < 0) continue;
      last = (stop.part, at);
      final before = parts.take(stop.part).fold(0, (sum, part) => sum + part.edges.length);
      stops.add((cell: before + at, node: stop.node, use: stop.use));
    }
    return _Shape(path: path, day: day, parts: parts, stops: stops, stopsKnown: stopsKnown);
  }

  /// 부분을 그날의 칸으로 잇는다. 다니는 칸으로 먼저 잇고, 안 되면 운휴한 칸도 지난다. 고리에서는 칸이 적은 쪽이다.
  ({List<String> nodes, List<String> edges})? _walk(NetServicePart part, DateSpan day) {
    if (!network.routes.containsKey(part.routeId)) return null;
    for (final suspended in [false, true]) {
      final next = <String, List<({String node, String edge})>>{};
      for (final hop in network.hops(part.routeId)) {
        final open = suspended
            ? network.edgeOwned(part.routeId, hop.edge, day, passSuspended: true).ridable
            : network.edgeUsable(part.routeId, hop.edge, day).ridable;
        if (!open) continue;
        (next[hop.a] ??= []).add((node: hop.b, edge: hop.edge));
        (next[hop.b] ??= []).add((node: hop.a, edge: hop.edge));
      }
      final back = <String, ({String node, String edge})?>{part.from: null};
      final queue = [part.from];
      for (var at = 0; at < queue.length && !back.containsKey(part.to); at++) {
        for (final (:node, :edge) in next[queue[at]] ?? const <({String node, String edge})>[]) {
          if (back.containsKey(node)) continue;
          back[node] = (node: queue[at], edge: edge);
          queue.add(node);
        }
      }
      if (part.from == part.to || !back.containsKey(part.to)) continue;
      final nodes = [part.to];
      final edges = <String>[];
      for (var step = back[part.to]; step != null; step = back[step.node]) {
        nodes.add(step.node);
        edges.add(step.edge);
      }
      return (nodes: nodes.reversed.toList(), edges: edges.reversed.toList());
    }
    return null;
  }

  /// 타는 자리와 내리는 자리. 같은 역을 두 번 지나는 경로면 가장 짧은 쪽이다. 없으면 까닭을 [miss]에 알린다.
  ({int from, int to})? _spanOf(NetTrainEdition edition, _Shape shape, String from, String to, void Function(TrainBlock) miss) {
    final starts = shape.cellsOf(network, from);
    final ends = shape.cellsOf(network, to);
    if (starts.isEmpty || ends.isEmpty) {
      miss(TrainBlock.offPath);
      return null;
    }
    final uses = shape.uses;
    ({int from, int to})? best;
    for (final a in starts) {
      for (final b in ends) {
        final back = b < a;
        if (back && shape.path.forward) {
          miss(TrainBlock.wrongWay);
          continue;
        }
        if (uses != null) {
          TrainStopUse? at(int cell) => back ? uses[cell]?.reversed : uses[cell];
          if (!(at(a)?.boards ?? false)) {
            miss(TrainBlock.noBoarding);
            continue;
          }
          if (!(at(b)?.alights ?? false)) {
            miss(TrainBlock.noAlighting);
            continue;
          }
        }
        if (best == null || (b - a).abs() < (best.to - best.from).abs()) best = (from: a, to: b);
      }
    }
    return best;
  }

  /// 구간 [i]의 칸(경로 차례).
  List<String> _edgesIn(_Shape shape, ({int from, int to}) span, int i) {
    final slice = shape.slices(span)[i];
    return shape.parts[slice.part].edges.sublist(slice.lo, slice.hi);
  }

  List<RideLeg> _legsOf(_Shape shape, ({int from, int to}) span, DateSpan? day,
      {String Function(String lineId)? lineName, String Function(String node)? nodeName}) {
    final back = span.to < span.from;
    final legs = <RideLeg>[];
    for (final slice in shape.slices(span)) {
      final part = shape.parts[slice.part];
      final route = network.routes[shape.path.parts[slice.part].routeId]!;
      final from = part.nodes[back ? slice.hi : slice.lo];
      final to = part.nodes[back ? slice.lo : slice.hi];
      final edges = part.edges.sublist(slice.lo, slice.hi).toSet();
      final direction = _directionOf(route, from, to, edges, day);
      legs.add(RideLeg(
        seq: legs.length,
        lineId: LineId(route.lineId),
        routeId: RouteId(route.id),
        fromNode: NodeId(from),
        toNode: NodeId(to),
        direction: direction,
        // 이름표만 그날 화면 노선이다. 저장 ID는 계통의 노선 그대로다 (DESIGN §6.1)
        lineLabel: lineName == null
            ? ''
            : lineName(legLineOf(network, _resolver.record(route.id, from, to, date: day, direction: direction), route.id, day).shown),
        fromLabel: nodeName?.call(from) ?? '',
        toLabel: nodeName?.call(to) ?? '',
      ));
    }
    return legs;
  }

  /// 고리에서 열차가 도는 쪽. 고리가 아니면 null이다: 이설 앞뒤 선형이 갈리는 날짜면 손으로 고른 구간처럼 사용자가 답한다.
  String? _directionOf(NetRoute route, String from, String to, Set<String> edges, DateSpan? day) {
    if (!route.closed) return null;
    for (final direction in const [seqUp, seqDown]) {
      final found = _resolver.record(route.id, from, to, date: day, direction: direction);
      if (found.saved && found.edges.length == edges.length && edges.containsAll(found.edges)) return direction;
    }
    return null;
  }

  /// 칸들을 [from]에서 타는 차례로.
  List<String> _ridden(List<String> edges, String from) {
    if (edges.length < 2) return edges;
    final first = network.edges[edges.first]!;
    if (first.from != from && first.to != from) return edges.reversed.toList();
    if (network.edges[edges.last] case final last? when last.from == from || last.to == from) {
      // 고리를 한 바퀴 돌거나 두 끝이 모두 닿으면 이웃한 칸으로 가린다
      final second = network.edges[edges[1]]!;
      final onward = first.from == from ? first.to : first.from;
      if (second.from != onward && second.to != onward) return edges.reversed.toList();
    }
    return edges;
  }
}

/// 경로 하나로 가는 길.
typedef _FoundWay = ({NetTrainPath path, List<RideLeg> legs, List<String> edges, int meters, Sure fits});

/// 이어진 칸의 토막. 기록의 출발과 도착이 든 토막인가를 함께 적는다.
typedef _Run = ({List<String> edges, bool first, bool last});

/// 토막들이 놓인 경로. `backwards`면 한쪽으로만 다니는 경로를 거슬렀다. `stops`는 [NamedTrains._follow]의 답이다.
typedef _Place = ({NetTrainPath path, bool backwards, bool stops});

/// 경로 구간을 이름표 없는 기록 구간으로 바꾼 것. 열차의 경로와 견줄 때 쓴다.
List<RideLeg> rideLegsOf(Iterable<JourneyLeg> legs) => [
      for (final (seq, leg) in legs.indexed)
        RideLeg(
          seq: seq,
          lineId: LineId(leg.lineId),
          routeId: RouteId(leg.routeId),
          fromNode: NodeId(leg.from),
          toNode: NodeId(leg.to),
          direction: leg.direction,
          resolveAsOf: leg.resolveAsOf,
          resolveUnknown: leg.resolveUnknown,
          lineLabel: '',
          fromLabel: '',
          toLabel: '',
        ),
    ];

/// 어느 날로 펼친 경로. 자리는 앞에서부터 지난 칸의 수다. 부분이 맞닿는 역의 두 노드는 같은 자리다.
final class _Shape {
  _Shape({required this.path, required this.day, required this.parts, required this.stops, required bool stopsKnown})
      : uses = stopsKnown ? {for (final stop in stops) stop.cell: stop.use} : null,
        edges = [for (final part in parts) ...part.edges];

  final NetTrainPath path;
  final DateSpan day;
  final List<({List<String> nodes, List<String> edges})> parts;
  final List<({int cell, String node, TrainStopUse use})> stops;

  /// 자리마다 서는 방식. 정차역을 모르면 null이다.
  final Map<int, TrainStopUse>? uses;
  final List<String> edges;

  /// 역 [node]에 닿는 자리들. 노드가 그대로 있으면 그 노드, 없으면 같은 역 묶음의 노드다.
  List<int> cellsOf(Network network, String node) {
    List<int> where(bool Function(String other) same) {
      final out = <int>{};
      var before = 0;
      for (final part in parts) {
        for (final (i, other) in part.nodes.indexed) {
          if (same(other)) out.add(before + i);
        }
        before += part.edges.length;
      }
      return out.toList();
    }

    final exact = where((other) => other == node);
    // 같은 역의 다른 노드에 서는 열차도 그 역에서 탄다. 정확한 노드가 정차 자리가 아니면 묶음으로 넓힌다
    final stopsHere = uses == null ? exact.isNotEmpty : exact.any(uses!.containsKey);
    return stopsHere ? exact : where((other) => network.sameStation(other, node));
  }

  /// 타는 구간이 부분마다 차지하는 칸의 범위(부분 안의 번호). 타는 차례다.
  List<({int part, int lo, int hi})> slices(({int from, int to}) span) {
    final back = span.to < span.from;
    final (lo, hi) = back ? (span.to, span.from) : (span.from, span.to);
    final out = <({int part, int lo, int hi})>[];
    var before = 0;
    for (final (k, part) in parts.indexed) {
      final from = lo > before ? lo - before : 0;
      final to = hi - before < part.edges.length ? hi - before : part.edges.length;
      if (from < to) out.add((part: k, lo: from, hi: to));
      before += part.edges.length;
    }
    return back ? out.reversed.toList() : out;
  }
}
