import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart' show NameBook;

import '../../../app/session_providers.dart';
import '../../../app/shown_name.dart';
import '../../../i18n/strings.g.dart';
import 'journey_display.dart' show sameNamedProvider;
import 'record_session_controller.dart' show DraftBusy, DraftFailed, DraftOutcome, DraftReady, DraftUnridable, RideTicketData;
import 'service_session_controller.dart' show ServiceSaved, ServiceOutcome, ServiceUnridable;
import 'train_catalog.dart';

/// 고른 두 역 사이를 가는 길 하나와 화면에 적을 말.
final class TrainChoice {
  const TrainChoice({required this.way, required this.via});

  final TrainWay way;

  /// 길을 가르는 말(「코세이선 경유」, 다른 길에만 경유지가 있으면 「본선」). 말할 것이 없으면 null이다.
  final String? via;
}

/// 열차로 기록의 상태 (DESIGN §2.13·§8.5). 갈래의 역 목록에서 두 역을 고른다.
final class TrainSessionState {
  const TrainSessionState({
    this.train,
    this.title = '',
    this.tag,
    this.dateInput,
    this.note = TrainDateNote.none,
    this.edition = 0,
    this.notice,
    this.stopsKnown = true,
    this.branches = const [],
    this.branch = 0,
    this.open = const {},
    this.gapEdges = const [],
    this.names = const {},
    this.japanese = const {},
    this.readings = const {},
    this.lines = const {},
    this.from,
    this.to,
    this.away = const {},
    this.choices = const [],
    this.chosen,
    this.stops = const {},
    this.summary = const [],
    this.meters,
    this.missed = const [],
  });

  final NetNamedTrain? train;
  final String title;

  /// 이름 뒤의 종별 표시.
  final String? tag;

  final String? dateInput;

  /// 고른 날짜와 열차 판의 사이.
  final TrainDateNote note;

  /// 펼친 판의 번호.
  final int edition;

  /// 날짜를 바꾸며 고른 것이 달라졌을 때의 말. 다시 고를 때까지 남는다.
  final String? notice;

  /// 그날 다니지 않는 열차라 저장할 수 없다.
  bool get blocked => note.notRunning;

  /// 거짓이면 정차역을 몰라 지나는 역을 모두 적었다.
  final bool stopsKnown;
  final List<TrainBranch> branches;

  /// 보이는 갈래의 자리.
  final int branch;

  /// 그날 영업하는 줄.
  final Set<int> open;

  /// 줄 사이(`rows[g]`–`rows[g + 1]`)마다 지나는 구간(판 안의 정수 키). 이미 탄 칸을 옅게 칠한다. 알 수 없으면 비어 있다.
  final List<Set<int>> gapEdges;
  final Map<String, String> names;
  final Map<String, String> japanese;
  final Map<String, String> readings;
  final Map<String, String> lines;

  /// 고른 두 역의 줄.
  final int? from;
  final int? to;

  /// 출발역만 골랐을 때 도착역으로 고를 수 있는 줄과, 거기까지 서는 역의 수. 길마다 수가 다르면(湖西線과 米原) null이다.
  final Map<int, int?> away;

  /// 고른 두 역 사이의 길. 둘 이상이면 [chosen]을 사용자가 정할 때까지 저장하지 않는다.
  final List<TrainChoice> choices;
  final int? chosen;

  /// 고른 길이 서는 줄(두 끝도 든다).
  final Set<int> stops;

  /// 법적 노선마다의 거리.
  final List<ServiceLegSummary> summary;
  final int? meters;

  /// 단락선으로 지나 타지 않은 선로 (名阪特急의 中川短絡線).
  final List<MissedTrack> missed;

  List<TrainRow> get rows => branches.isEmpty ? const [] : branches[branch].rows;
  TrainChoice? get choice => chosen == null || chosen! >= choices.length ? null : choices[chosen!];
  List<RideLeg>? get legs => choice?.way.legs;

  /// 두 역을 골랐는데 길을 아직 정하지 않았다.
  bool get asksWay => choices.length > 1 && chosen == null;

  /// 위에서 아래로 가는가. 두 역을 고르기 전이면 null이다.
  bool? get down => from == null || to == null ? null : from! < to!;

  /// 고른 길이 달리는 줄 사이(위 줄의 번호). 한 목록에 선로가 다른 길이 겹쳐 있으면(湖西線과 米原) 고른 길의 칸만이다.
  Set<int> get rail => switch (choice?.way) {
        final way? => branches[branch].ridden(way, from!, to!),
        null => const {},
      };

  String nameOf(int row) => nameIn(names, rows[row].node);

  /// 도착역으로 고를 수 있는 줄인가.
  bool reaches(int row) => away.containsKey(row);

  /// 출발역에서 [row]까지 몇 역인가. 그 두 역을 가는 길이 서는 역만 센다. 갈 수 없거나 길마다 다른 줄은 null이다.
  int? stopsAway(int row) => from == null || to != null ? null : away[row];

  /// 줄 [row]에 다는 정차 방식. 방향을 알면(출발역을 골랐거나 두 역을 다 골랐으면) 그 방향의 것이고, 모르면 두 방향이 같을 때만이다.
  TrainStopUse? useAt(int row) {
    final Set<TrainStopUse> uses;
    if (down case final way?) {
      uses = rows[row].uses(down: way);
    } else if (from case final start? when row != start) {
      uses = rows[row].uses(down: start < row);
    } else {
      uses = {...rows[row].ahead, ...rows[row].back};
    }
    if (uses.isEmpty) return null;
    if (uses.contains(TrainStopUse.partial)) return TrainStopUse.partial;
    return uses.length == 1 && uses.single != TrainStopUse.stop ? uses.single : null;
  }

  TrainSessionState copy({
    String? dateInput,
    bool clearDate = false,
    Map<String, String>? names,
    Map<String, String>? japanese,
    Map<String, String>? readings,
    TrainDateNote? note,
    int? edition,
    bool? stopsKnown,
    List<TrainBranch>? branches,
    int? branch,
    Set<int>? open,
    List<Set<int>>? gapEdges,
    Map<String, String>? lines,
  }) =>
      TrainSessionState(
        train: train,
        title: title,
        tag: tag,
        dateInput: clearDate ? null : dateInput ?? this.dateInput,
        note: note ?? this.note,
        edition: edition ?? this.edition,
        stopsKnown: stopsKnown ?? this.stopsKnown,
        branches: branches ?? this.branches,
        branch: branch ?? this.branch,
        open: open ?? this.open,
        gapEdges: gapEdges ?? this.gapEdges,
        names: names ?? this.names,
        japanese: japanese ?? this.japanese,
        readings: readings ?? this.readings,
        lines: lines ?? this.lines,
      );

  /// 고른 것만 바꾼 상태. 주지 않은 것은 비운다.
  TrainSessionState picked({
    int? from,
    int? to,
    Map<int, int?> away = const {},
    List<TrainChoice> choices = const [],
    int? chosen,
    Set<int> stops = const {},
    List<ServiceLegSummary> summary = const [],
    int? meters,
    List<MissedTrack> missed = const [],
    String? notice,
  }) =>
      TrainSessionState(
        train: train,
        title: title,
        tag: tag,
        dateInput: dateInput,
        note: note,
        edition: edition,
        notice: notice,
        stopsKnown: stopsKnown,
        branches: branches,
        branch: branch,
        open: open,
        gapEdges: gapEdges,
        names: names,
        japanese: japanese,
        readings: readings,
        lines: lines,
        from: from,
        to: to,
        away: away,
        choices: choices,
        chosen: chosen,
        stops: stops,
        summary: summary,
        meters: meters,
        missed: missed,
      );

  /// 고른 것은 그대로 두고 알림만 단 상태.
  TrainSessionState noticed(String? notice) => picked(
        from: from,
        to: to,
        away: away,
        choices: choices,
        chosen: chosen,
        stops: stops,
        summary: summary,
        meters: meters,
        missed: missed,
        notice: notice,
      );
}

/// 기록 수정이 열차로 기록을 여는 값. 저장된 구간과 기록 수정 화면의 탑승일이다.
final class TrainEditSeed {
  const TrainEditSeed({required this.legs, required this.dateInput, this.editingRideId});

  final List<RideLeg> legs;
  final String? dateInput;

  /// 고치는 기록. 이미 탄 칸을 칠할 때 이 기록은 뺀다.
  final RideId? editingRideId;
}

/// 줄을 누른 답.
enum TrainTap {
  done,

  /// 그날 영업하지 않는 역이다.
  closed,

  /// 내리기만 하는 역이라 출발역이 될 수 없다.
  alightOnly,

  /// 타기만 하는 역이라 도착역이 될 수 없다.
  boardOnly,

  /// 그 방향의 열차가 서지 않거나 그 사이를 달리는 열차가 없다.
  noWay,
}

final trainSessionProvider = NotifierProvider.autoDispose<TrainSessionController, TrainSessionState>(TrainSessionController.new);

final class TrainSessionController extends Notifier<TrainSessionState> {
  @override
  TrainSessionState build() => const TrainSessionState();

  Network get _network => ref.read(networkProvider);
  NamedTrains get _trains => NamedTrains.of(_network);

  DateSpan? get _raw => state.dateInput == null ? null : DateSpan.parse(state.dateInput!);

  /// 고를 때 쓰는 날짜. 기준일보다 이르면 날짜 모름이다 (DESIGN §4.6). 열차의 판은 적은 날짜([_raw])로 고른다: 첫 판보다 앞인지는 그래야 안다.
  DateSpan? get _date => _network.rideDate(_raw);

  /// 겹쳐 부른 열기 가운데 마지막 것만 상태를 채운다.
  int _opens = 0;

  /// 열차를 연다. 이 판에 없는 ID면(낡은 링크) 거짓이고 화면이 닫는다.
  /// [fromNode]에서 탈 수 있으면 출발역으로 골라 둔다. 오늘 다니지 않는 열차는 날짜 모름으로 연다.
  Future<bool> open(String trainId, {String? fromNode}) async {
    final train = _trains.train(trainId);
    if (train == null || train.editions.isEmpty) return false;
    final today = ref.read(rideDefaultDateProvider);
    final running = !_trains.editionOn(train, DateSpan.parse(today)).note.notRunning;
    if (!await _load(train, running ? today : null)) return true;
    if (fromNode == null) return true;
    // 그 역에서 탈 수 있는 갈래가 먼저다. 처음 갈래에 있으면 그대로 둔다
    final order = [state.branch, for (var i = 0; i < state.branches.length; i++) if (i != state.branch) i];
    for (final i in order) {
      final row = state.branches[i].rowOf(fromNode);
      if (row == null) continue;
      if (i != state.branch) _show(i);
      if (tap(row) == TrainTap.done) return true;
    }
    if (order.isNotEmpty && state.branch != order.first) _show(order.first);
    return true;
  }

  /// 지도에서 돌아온 화면이 떠날 때의 상태 [saved]를 한 번에 되돌린다. 하나씩 고르면 없어진 역을 푸는 규칙이 끼어든다.
  /// 떠 있는 열기([_load])가 뒤늦게 끝나도 이 상태를 덮지 않는다. 그사이 앱 언어가 바뀌었을 수 있어 이름만 다시 읽는다.
  void restoreSnapshot(TrainSessionState saved) {
    _opens++;
    state = saved;
    if (saved.train != null) unawaited(_renaming = _rename());
  }

  /// 기록 수정으로 연다. 탑승일은 기록 수정 화면의 값 그대로이고, 저장된 구간이 되는 두 역과 길을 다시 고른다.
  /// 다시 만들 수 없으면 고르지 않고 까닭을 적어 연다(처음부터 고른다).
  Future<bool> openForEdit(String trainId, TrainEditSeed seed) async {
    final train = _trains.train(trainId);
    if (train == null || train.editions.isEmpty) return false;
    if (!await _load(train, seed.dateInput) || seed.legs.isEmpty) return true;
    final a = seed.legs.first.fromNode.value, b = seed.legs.last.toNode.value;
    final want = storedJourney(_network, seed.legs, date: seed.dateInput, seams: false).edges.expand((edges) => edges).toSet();
    for (var i = 0; i < state.branches.length; i++) {
      final shown = state.branches[i];
      final before = state.branch;
      _show(i);
      // 두 번 서는 역이면 줄의 짝마다 견준다: 저장된 칸을 달리는 짝이 그 기록이다. 드나드는 칸이 같은 역(札幌 앞뒤의 南千歳)은 두 짝이 다
      // 맞으므로 목록의 차례대로 달리는 짝부터 본다
      final pairs = [
        for (final from in shown.rowsAt(a))
          for (final to in shown.rowsAt(b))
            if (from != to) (from, to),
      ];
      for (final (from, to) in [...pairs.where((pair) => pair.$1 < pair.$2), ...pairs.where((pair) => pair.$1 > pair.$2)]) {
        _pick(from, to);
        final at = state.choices.indexWhere((choice) => choice.way.covers(want));
        if (at < 0) continue;
        choose(at);
        return true;
      }
      _show(before);
    }
    state = state.noticed(t.train.routeLost);
    return true;
  }

  /// 이름을 읽고 [dateInput]의 판을 펼친다. 그사이 화면을 떠났거나 다른 열기가 시작됐으면 거짓이다.
  Future<bool> _load(NetNamedTrain train, String? dateInput) async {
    final run = ++_opens;
    final day = _network.rideDate(dateInput == null ? null : DateSpan.parse(dateInput));
    final (cards, texts) = await (ref.read(trainCatalogProvider.future), _names(train, day)).wait;
    // 요약의 경로 띠가 노선 색을 쓴다. 고르기 전에 읽어 둔다
    await (ref.read(routeMarksProvider.future), ref.read(sameNamedProvider.future)).wait;
    if (!ref.mounted || run != _opens) return false;
    final card = cards[train.id];
    state = TrainSessionState(
      train: train,
      title: card?.name ?? nameOr(null, train.id),
      tag: card?.tag,
      dateInput: dateInput,
      names: texts.names,
      japanese: texts.japanese,
      readings: texts.readings,
    );
    _lay(first: true);
    return true;
  }

  /// 모든 판의 역 이름. 날짜를 바꾸면 판이 바뀔 수 있어 함께 읽는다. 구간이 갈리는 역(서지 않는 역)도 기록의 이름표에 쓴다.
  /// 정차역을 모르는 판은 경로의 역을 모두 보이므로, 고른 날짜뿐 아니라 그 판의 첫날과 마지막 날로도 펼친다: 그 뒤에 없어진 역의 이름이 빠지지 않는다.
  Future<({Map<String, String> names, Map<String, String> japanese, Map<String, String> readings})> _names(NetNamedTrain train, DateSpan? date) async {
    final reader = ref.read(packReaderProvider);
    final nodes = {
      for (final edition in train.editions)
        for (final path in edition.paths) ...[
          for (final part in path.parts) ...[part.from, part.to],
          for (final stop in path.stops) stop.node,
          if (!edition.stopsKnown)
            for (final day in {date, _firstDay(edition), _finalDay(edition)})
              for (final edge in _trains.trackOf(edition, path, date: day)?.edges ?? const <String>[])
                if (_network.edges[edge] case final at?) ...[at.from, at.to],
        ],
    };
    final (names, japanese, readings) = await (
      reader.nodeNames(nodes, date: date?.lo),
      reader.nodeNames(nodes, date: date?.lo, languages: const ['ja']),
      reader.languages.first == 'ja' ? reader.nodeReadings(nodes, date: date?.lo) : Future.value(const <String, String>{}),
    ).wait;
    return (names: names, japanese: japanese, readings: readings);
  }

  static DateSpan? _firstDay(NetTrainEdition edition) => edition.period.startUnknown ? null : DateSpan.parse(edition.period.fromHi);
  static DateSpan? _finalDay(NetTrainEdition edition) => edition.period.ended ? DateSpan.parse(dayBefore(edition.period.toLo)) : null;

  /// 탑승일의 판으로 갈래를 다시 만든다. 고른 역은 비운다.
  void _lay({bool first = false}) {
    final train = state.train!;
    final day = _date;
    final (:index, :note) = _trains.editionOn(train, _raw);
    final edition = train.editions[index];
    // 연도나 달만 아는 날짜가 여러 판에 걸치면 그 판들의 경로와 정차역을 모두 편다
    final also = [for (final i in _trains.editionsOn(train, _raw)) if (i != index) train.editions[i]];
    final branches = trainBranches(_trains, edition, date: day, also: also);
    // 앞 날짜에 갈래가 없었으면(그날 선로가 없음) 이어 볼 갈래도 없다
    final kept = first || state.branches.isEmpty ? -1 : _sameBranch(state.branches[state.branch], branches);
    final lead = branches.indexWhere((branch) => branch.paths.any((path) => path.isDefault));
    final lines = ref.read(nameBookOnProvider(day?.lo)).lines;
    state = state.picked().copy(
          note: note,
          edition: index,
          stopsKnown: edition.stopsKnown && also.every((one) => one.stopsKnown),
          branches: branches,
          branch: kept >= 0 ? kept : (lead < 0 ? 0 : lead),
          lines: lines,
        );
    if (branches.isNotEmpty) _show(state.branch);
  }

  /// [branches] 가운데 [shown]과 같은 갈래의 자리. 같은 판이면 경로가 같은 것이고, 판이 바뀌었으면 두 끝이 같은 것이다. 없으면 -1이다.
  int _sameBranch(TrainBranch shown, List<TrainBranch> branches) {
    final same = branches.indexWhere((branch) => branch.paths.any(shown.among.contains));
    return same >= 0
        ? same
        : branches.indexWhere((branch) =>
            _network.sameStation(branch.rows.first.node, shown.rows.first.node) && _network.sameStation(branch.rows.last.node, shown.rows.last.node));
  }

  /// 이름 아래의 둘째 줄: 그날 보이는 갈래를 달리는 회사와 그 갈래의 두 끝. 갈래가 하나면 [_spanOf]다.
  /// 회사 이름은 화면이 지켜보는 이름 책 [book]에서 읽는다.
  String subtitleOf(NameBook book) {
    final train = state.train;
    if (train == null || state.branches.isEmpty) return '';
    final shown = state.branches[state.branch];
    final ends = state.branches.length == 1 ? _spanOf(train, shown) : (from: shown.rows.first.node, to: shown.rows.last.node);
    final span = '${nameIn(state.names, ends.from)}–${nameIn(state.names, ends.to)}';
    return [
      for (final id in _trains.operatorsOf(train.editions[state.edition], date: _raw, paths: shown.paths)) ?book.operators[id],
      if (span != state.title) span,
    ].join(' · ');
  }

  /// 하나뿐인 갈래 [shown]의 구간: 그날 판의 대표 구간이다. 고른 길이 대표 구간의 열차로는 갈 수 없으면(1982년 札幌–釧路 おおぞら의 函館 편) 그 길을 달리는 경로의 두 끝이다.
  /// 차례는 역 목록의 위아래를 따른다.
  ({String from, String to}) _spanOf(NetNamedTrain train, TrainBranch shown) {
    final usual = _trains.spanOf(train, _raw) ?? (from: shown.rows.first.node, to: shown.rows.last.node);
    final taken = [for (final path in state.choice?.way.paths ?? const <NetTrainPath>[]) trainEnds(path)];
    bool same(({String from, String to}) a, ({String from, String to}) b) => _network.sameStation(a.from, b.from) && _network.sameStation(a.to, b.to);
    if (taken.isEmpty || taken.any((ends) => same(ends, usual) || same((from: ends.to, to: ends.from), usual))) return usual;
    final ends = taken.first;
    return (shown.rowOf(ends.from) ?? 0) <= (shown.rowOf(ends.to) ?? 0) ? ends : (from: ends.to, to: ends.from);
  }

  /// [branch]번 갈래를 보인다. 고른 역은 비운다.
  void _show(int branch) {
    final shown = state.branches[branch];
    final day = _date;
    final routes = {for (final path in shown.paths) for (final part in path.parts) part.routeId};
    state = state.picked().copy(
          branch: branch,
          open: {
            for (final (i, row) in shown.rows.indexed)
              if (routes.any((route) => _network.stopsOn(route, row.node, day))) i,
          },
          gapEdges: [
            for (var g = 0; g + 1 < shown.rows.length; g++) {for (final edge in shown.between(g, g + 1)) ?_network.edges[edge]?.n},
          ],
        );
  }

  /// 갈래를 바꾼다. 두 갈래에 다 있는 역은 고른 채로 둔다.
  void showBranch(int branch) {
    if (branch == state.branch) return;
    final from = state.from, to = state.to;
    final a = from == null ? null : state.rows[from].node, b = to == null ? null : state.rows[to].node;
    final before = state;
    _show(branch);
    final x = a == null ? null : _sameRow(before.rows, from!, state.branches[branch]), y = b == null ? null : _sameRow(before.rows, to!, state.branches[branch]);
    if (x == null) return;
    if (y != null && _answer(x, y).ways.isNotEmpty) return _pick(x, y);
    tap(x);
  }

  TrainAnswer _answer(int from, int to) => _trains.resolve(
        state.train!.id,
        state.rows[from].node,
        state.rows[to].node,
        date: _raw,
        among: state.branches[state.branch].among,
        lineName: (id) => nameIn(state.lines, id),
        nodeName: (node) => nameIn(state.names, node),
      );

  /// 첫 탭은 출발역, 둘째 탭은 도착역이다. 두 역을 고른 뒤 다시 누르면 처음부터다.
  TrainTap tap(int row) {
    if (!state.open.contains(row)) return TrainTap.closed;
    final from = state.from;
    if (from == null || state.to != null) {
      if (!state.rows[row].boards(down: true) && !state.rows[row].boards(down: false)) return TrainTap.alightOnly;
      state = state.picked(from: row, away: _awayFrom(row));
      return TrainTap.done;
    }
    if (from == row) {
      state = state.picked();
      return TrainTap.done;
    }
    if (!state.reaches(row)) {
      final target = state.rows[row];
      final down = from < row;
      return target.uses(down: down).isNotEmpty && !target.alights(down: down) ? TrainTap.boardOnly : TrainTap.noWay;
    }
    _pick(from, row);
    return TrainTap.done;
  }

  /// 출발역 [from]에서 고를 수 있는 도착역과 거기까지의 역 수. 방향·정차 방식·그날의 선로를 모두 본다.
  Map<int, int?> _awayFrom(int from) {
    final branch = state.branches[state.branch];
    return {
      for (final row in state.open)
        if (row != from && state.rows[from].boards(down: from < row) && state.rows[row].alights(down: from < row))
          if (_answer(from, row).ways case final ways when ways.isNotEmpty)
            row: switch ({for (final way in ways) branch.stopsOn(way, from, row).length - 1}) {
              final counts when counts.length == 1 => counts.single,
              _ => null,
            },
    };
  }

  /// 이 갈래를 끝에서 끝까지 갈 수 있는가. 갈 수 있으면 그 두 줄이다.
  ({int from, int to})? get whole {
    if (state.branches.isEmpty) return null;
    final ends = state.branches[state.branch].whole;
    return ends == null || !state.open.contains(ends.from) || !state.open.contains(ends.to) || _answer(ends.from, ends.to).ways.isEmpty ? null : ends;
  }

  /// 「전 구간」.
  void pickWhole() {
    if (whole case final ends?) _pick(ends.from, ends.to);
  }

  void clear() => state = state.picked();

  void _pick(int from, int to) {
    final ways = _answer(from, to).ways;
    final choices = _choicesOf(ways, from, to);
    state = state.picked(from: from, to: to, choices: choices);
    if (choices.length == 1) choose(0);
  }

  /// 길을 고른다. 길이 하나면 저절로 고른 것이다.
  void choose(int at) {
    final from = state.from, to = state.to;
    if (from == null || to == null || at < 0 || at >= state.choices.length) return;
    final way = state.choices[at].way;
    final derived = RideInterpreter(_network).ride(Ride.draft(legs: way.legs, dateInput: state.dateInput));
    final ok = derived.status == ResolveStatus.ok;
    // 한 열차가 두 번 서는 역이면 고른 길이 실제로 서는 줄로 옮긴다
    final branch = state.branches[state.branch];
    final rows = branch.placed(way, from, to);
    state = state.picked(
      from: rows.from,
      to: rows.to,
      choices: state.choices,
      chosen: at,
      stops: branch.stopsOn(way, from, to),
      summary: ok ? summarizeLegs(derived) : const [],
      meters: ok ? (derived.km10 ?? 0) * 100 : way.meters,
      missed: missedAtShortcuts(_network, way.legs, _date),
    );
  }

  /// 길마다 화면에 적을 말. 길이 하나면 반대 방향이 다른 선로로 갈 때만 경유지를 적는다(しらさぎ의 新垂井).
  List<TrainChoice> _choicesOf(List<TrainWay> ways, int from, int to) {
    final vias = [for (final way in ways) _viaOf(way)];
    if (ways.length == 1) {
      if (vias.single == null) return [TrainChoice(way: ways.single, via: null)];
      final back = _answer(to, from).ways;
      final here = ways.single.edges.toSet();
      final differs = back.isNotEmpty && back.every((way) => !way.covers(here));
      return [TrainChoice(way: ways.single, via: differs ? vias.single : null)];
    }
    final lines = [for (final way in ways) {for (final leg in way.legs) leg.lineId.value}];
    return [
      for (final (i, way) in ways.indexed)
        TrainChoice(
          way: way,
          via: vias[i] ??
              // 다른 길에만 경유지가 적혀 있으면 이 길이 본선이다(湘南의 東海道本線)
              (vias.any((via) => via != null)
                  ? t.session.main
                  : [
                      for (final line in lines[i])
                        if ([for (final (j, other) in lines.indexed) if (j != i) other].every((other) => !other.contains(line))) nameIn(state.lines, line),
                    ].firstOrNull),
        ),
    ];
  }

  /// 길 [way]의 두 끝 가운데 km가 추정값인 역이 있다 (DESIGN §4.5).
  bool estimatedWay(TrainWay way) => _estimated(way.legs);

  bool _estimated(List<RideLeg> legs) => legsKmEstimated(_network, legs, date: _date);

  String? _viaOf(TrainWay way) => trainVia(way, ref.read(packReaderProvider).languages.first);

  /// 탄 역이나 내린 역의 km가 추정값이다 (DESIGN §4.5).
  bool get kmEstimated {
    final legs = state.legs;
    return legs != null && _estimated(legs);
  }

  /// 날짜를 바꾼 뒤 도는 이름 읽기. 저장은 이것이 끝나기를 기다린다.
  Future<void>? _renaming;
  Future<void> get renamed => _renaming ?? Future.value();

  /// 탑승일을 바꾼다. 고른 구간을 그날 갈 수 없으면 바꾸지 않고 참을 돌려준다(화면이 경고한다, DESIGN §8.0.1).
  /// 날짜가 열차의 다른 판이거나 다니지 않은 때면 바꾸고, 없어진 역과 바뀐 경유는 풀어 [TrainSessionState.notice]로 알린다.
  bool setDate(String? raw) {
    final before = state;
    final from = before.from, to = before.to;
    final a = from == null ? null : before.rows[from].node, b = to == null ? null : before.rows[to].node;
    final picked = before.choice?.way;
    state = state.copy(dateInput: raw, clearDate: raw == null);
    _lay();
    final moved = state.edition != before.edition || state.blocked || before.blocked;
    String? notice;
    if (a != null) {
      // 판이 바뀌면 줄이 새로 만들어지므로 같은 역으로 다시 고른다. 보던 갈래에 없으면 두 역이 다 있는 갈래다
      final order = [state.branch, for (var i = 0; i < state.branches.length; i++) if (i != state.branch) i];
      var done = false;
      for (final i in state.branches.isEmpty ? const <int>[] : order) {
        final x = _sameRow(before.rows, from!, state.branches[i]), y = b == null ? null : _sameRow(before.rows, to!, state.branches[i]);
        if (x == null || b != null && y == null) continue;
        if (i != state.branch) _show(i);
        if (y == null) {
          done = tap(x) == TrainTap.done;
        } else if (_answer(x, y).ways.isNotEmpty) {
          _pick(x, y);
          if (picked != null) notice = _follow(picked);
          done = true;
        }
        if (done) break;
      }
      if (!done) {
        if (!moved) {
          state = before;
          return true;
        }
        notice = _keepStart(before, a, b);
      }
    }
    if (notice != null) state = state.noticed(notice);
    unawaited(_renaming = _rename());
    return false;
  }

  /// 목록 [before]의 줄 [row]와 같은 역의 줄을 [branch]에서 찾는다. 두 번 서는 역(되돌아 나온 南千歳)이면 같은 번째 줄이고, 새 목록에 그 번째가 없으면 마지막
  /// 줄이다. 역이 없으면 null이다.
  int? _sameRow(List<TrainRow> before, int row, TrainBranch branch) {
    final node = before[row].node;
    final found = branch.rowsAt(node);
    if (found.isEmpty) return null;
    final nth = [for (final other in before.take(row)) if (_network.sameStation(other.node, node)) other].length;
    return found[nth < found.length ? nth : found.length - 1];
  }

  /// 두 역을 다시 고른 뒤 전에 고른 길 [picked]를 잇는다. 그날도 있거나 선로만 옮긴 같은 길이면 말이 없고, 다른 길로 바뀌면 그 말을 돌려준다.
  String? _follow(TrainWay picked) {
    String shape(TrainWay way) => [for (final leg in way.legs) '${leg.routeId.value}/${leg.direction}'].join(' ');
    final exact = state.choices.indexWhere((choice) => choice.way.edges.join('\n') == picked.edges.join('\n'));
    final at = exact >= 0 ? exact : state.choices.indexWhere((choice) => shape(choice.way) == shape(picked) && _viaOf(choice.way) == _viaOf(picked));
    if (at >= 0) {
      choose(at);
      return null;
    }
    final only = state.choice?.way;
    return only == null ? t.train.wayGone : t.train.wayChanged(via: _viaOf(only) ?? t.session.main);
  }

  /// 판이 바뀌어 고른 구간을 갈 수 없다. 출발역이라도 남으면 남기고, 없어진 것을 적은 말을 돌려준다.
  String _keepStart(TrainSessionState before, String a, String? b) {
    bool stops(String node) => state.branches.any((branch) => branch.rowOf(node) != null);
    final gone = [a, ?b].where((node) => !stops(node)).firstOrNull;
    for (final i in [if (state.branches.isNotEmpty) state.branch, for (var i = 0; i < state.branches.length; i++) if (i != state.branch) i]) {
      final row = _sameRow(before.rows, before.from!, state.branches[i]);
      if (row == null) continue;
      if (i != state.branch) _show(i);
      if (tap(row) == TrainTap.done) break;
    }
    return gone == null ? t.train.pickAgain : t.train.stopGone(name: nameIn(before.names, gone));
  }

  /// 날짜를 바꾼 뒤 그날의 역 이름으로 바꾼다. 고른 구간의 이름표도 그날 이름으로 다시 만든다.
  Future<void> _rename() async {
    final train = state.train!, input = state.dateInput;
    final texts = await _names(train, _date);
    if (!ref.mounted || state.train != train || state.dateInput != input) return;
    final (:from, :to, :chosen) = (from: state.from, to: state.to, chosen: state.chosen);
    final (:away, :notice) = (away: state.away, notice: state.notice);
    state = state.copy(names: texts.names, japanese: texts.japanese, readings: texts.readings).picked(from: from, away: away);
    if (from != null && to != null) {
      _pick(from, to);
      if (chosen != null) choose(chosen);
    }
    if (notice != null) state = state.noticed(notice);
  }

  /// 기록 수정의 「적용」. 저장하지 않고 고른 구간을 돌려준다.
  Future<DraftOutcome> draft() async {
    await renamed;
    if (!ref.mounted) return const DraftBusy();
    final legs = state.legs;
    if (legs == null || legs.isEmpty) return const DraftFailed(null);
    if (state.blocked || RideInterpreter(_network).unridable(Ride.draft(legs: legs, dateInput: state.dateInput))) return const DraftUnridable();
    return DraftReady(
      legs: legs,
      fromAlighted: true,
      toAlighted: true,
      dateInput: state.dateInput,
      meters: state.meters ?? 0,
      kmEstimated: kmEstimated,
    );
  }

  /// 기록 하나로 저장한다: 구간은 법적 노선마다이고 `named_train_id`에 열차를 적는다. 여정은 만들지 않는다.
  Future<ServiceOutcome?> save() async {
    await renamed;
    if (!ref.mounted) return null;
    final legs = state.legs, train = state.train;
    if (legs == null || train == null) return null;
    if (state.blocked) return const ServiceUnridable();
    final session = ref.read(sessionProvider);
    final now = ref.read(nowProvider)();
    // 상태에서 읽을 것은 DB를 다녀오기 전에 읽는다
    final dateInput = state.dateInput, title = state.title, meters = state.meters ?? 0, estimated = kmEstimated;
    final ride = Ride(
      rideId: RideId(newUuid(now)),
      legs: legs,
      datasetVersion: session.pack.edition,
      createdAt: now,
      updatedAt: now,
      deviceId: await ref.read(deviceIdProvider.future),
      dateInput: dateInput,
      namedTrainId: NamedTrainId(train.id),
    );
    final interpreter = RideInterpreter(_network);
    if (interpreter.unridable(ride)) return const ServiceUnridable();
    final expansions = interpreter.expansions(ride);
    final demoted = expansions.any((expansion) => expansion.demoted);
    // 저장 뒤에는 탄 구간이 이미 들어가 있으니 오르는 값은 먼저 계산한다
    final preview = previewRide(
      _network,
      lineIds: {for (final leg in ride.legs) leg.lineId.value}.toList(),
      expansions: expansions,
      hits: ref.read(unitHitsProvider).value ?? const {},
      today: ref.read(todayProvider),
      carryover: ref.read(carryoverProvider),
    );
    final change = await session.records.apply(Change(before: const [], after: [ride]));
    final daysLeft = plannedDaysLeft(dateInput, ref.read(todayProvider));
    return ServiceSaved(
      change,
      ticket: RideTicketData(
        lineName: title,
        fromName: ride.legs.first.shownFrom,
        toName: ride.legs.last.shownTo,
        dateInput: demoted ? null : dateInput,
        meters: meters,
        kmEstimated: estimated,
        before: daysLeft == null ? preview.before : null,
        after: daysLeft == null ? preview.after : null,
        newMeters: preview.newMeters,
        allTime: daysLeft == null && preview.allTime,
        daysLeft: daysLeft,
      ),
    );
  }
}
