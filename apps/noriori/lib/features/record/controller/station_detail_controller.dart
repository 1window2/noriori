import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import '../../../app/session_providers.dart';
import '../../../app/shown_name.dart';
import 'hub_visit_controller.dart';
import 'journey_display.dart' show sameNamedProvider, serviceNamesProvider;

// 역 상세의 자료 (DESIGN §8.4). 지도의 패널과 `/station/:id` 화면이 같은 것을 본다.
// 접힌 패널에 보이는 것([stationDetailProvider])과 아래 절([stationMoreProvider])을 나눠 읽는다: 패널은 첫 것이 오면 바로 올라오고,
// 둘째 것은 끌어 올리기 전에 이미 와 있도록 함께 부른다.

/// 열 역. [id]는 노드(`n_…`)·환승역(`sh_…`)·열람 전용 역(`a_…`)이고, [lines]는 지도에서 누른 승강장의 노선이다(없으면 비어 있다).
final class StationTarget {
  StationTarget(this.id, {Iterable<String> lines = const {}, this.picked}) : lines = lines.toSet().toList()..sort();

  final String id;
  final List<String> lines;

  /// 환승역([id])을 그 안의 한 역을 눌러 열었으면 그 노드. 내용은 같고 지도의 고리만 여기에 선다
  final String? picked;

  @override
  bool operator ==(Object other) => other is StationTarget && other.id == id && other.picked == picked && other.lines.join('|') == lines.join('|');

  @override
  int get hashCode => Object.hash(id, lines.join('|'), picked);

  @override
  String toString() => 'StationTarget($id${lines.isEmpty ? '' : ' $lines'})';
}

/// 지도에 떠 있는 역 상세 패널의 역. 없으면 닫혀 있다.
final stationPanelProvider = NotifierProvider<StationPanelTarget, StationTarget?>(StationPanelTarget.new);

final class StationPanelTarget extends Notifier<StationTarget?> {
  @override
  StationTarget? build() => null;

  void open(StationTarget target) => state = target;

  void close() => state = null;
}

/// 번호 하나와 그것을 그리는 데 쓰는 기호·색·주인 이름.
typedef StationNumberFace = ({StationNumber number, RouteMark? mark, int? color, String owner});

/// 접힌 패널에 보이는 것: 머리글과 노선 줄.
final class StationDetail {
  const StationDetail({
    required this.target,
    required this.unit,
    required this.day,
    required this.rows,
    required this.numbers,
    required this.former,
    required this.status,
    required this.name,
    required this.japanese,
    required this.reading,
    required this.english,
    required this.pref,
    required this.nodeNames,
    required this.lineNames,
    required this.serviceNames,
    required this.operatorNotes,
    required this.faces,
    required this.marks,
    required this.hues,
    this.archive,
    this.hasPosition = true,
  });

  final StationTarget target;
  final StationUnit unit;

  /// 오늘.
  final String day;
  final List<StationLineRow> rows;

  /// 머리글의 번호. [former]면 옛 번호다.
  final List<StationNumberFace> numbers;
  final bool former;
  final StationStatus status;
  final String name;

  /// 일본어 이름. 화면 이름과 같으면 null이다.
  final String? japanese;

  /// 히라가나 읽기. 한자가 든 이름만 있다.
  final String? reading;

  /// 영어 이름. 화면 이름과 같으면 null이다.
  final String? english;

  /// 도도부현(JIS 코드). 모르면 null이다.
  final int? pref;

  /// 이웃 역 이름.
  final Map<String, String> nodeNames;
  final Map<String, String> lineNames;
  final Map<String, String> serviceNames;

  /// 이 역에서 이름이 겹치는 노선 → 회사 이름.
  final Map<String, String> operatorNotes;

  /// 노선 줄에 나오는 번호의 그림. 머리글의 번호와 같은 규칙이다.
  final Map<StationNumber, StationNumberFace> faces;

  /// 노선·계통(주인 ID) → 그날 이 역에서 쓰는 기호. 구간 기호가 만나는 역(岡山의 S와 W)은 여럿이다.
  final Map<String, List<StationSymbol>> marks;

  /// 노선·계통(주인 ID) → 이 역에서의 색.
  final Map<String, int> hues;

  /// 열람 전용 역이면 그 역.
  final ArchiveStation? archive;

  /// 지도로 보낼 역(대표 노드, 열람 전용 역은 그 자리의 역)에 좌표가 있는가. 없으면 지도에 점이 없다.
  final bool hasPosition;
}

/// 노선 줄에 다는 기호 하나. 구간 기호는 그 구간의 색이다.
typedef StationSymbol = ({RouteMark mark, int? color});

/// 간접환승 한 줄.
typedef StationTransferView = ({String node, String name, List<StationNumberFace> numbers});

/// 노선마다 다른 역 이름 한 줄.
typedef StationLineName = ({String line, String name});

/// 접힌 패널 아래의 절.
final class StationMore {
  const StationMore({
    this.transfers = const [],
    this.history = const [],
    this.nodeNames = const {},
    this.operators = const [],
    this.categories = const [],
    this.lineNames = const [],
    this.aliases = const [],
    this.formerNames = const [],
  });

  static const none = StationMore();

  final List<StationTransferView> transfers;
  final List<StationHistoryRow> history;

  /// 이설 전·뒤 역 이름.
  final Map<String, String> nodeNames;
  final List<String> operators;

  /// 운영사 갈래(`operator.category`).
  final List<String> categories;
  final List<StationLineName> lineNames;
  final List<String> aliases;
  final List<String> formerNames;

  bool get hasInfo => operators.isNotEmpty || categories.isNotEmpty || lineNames.isNotEmpty || aliases.isNotEmpty || formerNames.isNotEmpty;
}

/// 역 상세의 머리글과 노선 줄. 이 판에 없는 역이면 null이다.
final stationDetailProvider = FutureProvider.autoDispose.family<StationDetail?, StationTarget>((ref, target) async {
  final network = ref.watch(networkProvider);
  final reader = ref.watch(packReaderProvider);
  final stations = StationReader(ref.watch(sessionProvider).db);
  final day = ref.watch(todayProvider);
  final book = ref.watch(nameBookProvider);
  final unit = stationUnitOf(network, target.id);
  if (unit == null) return null;
  final (marks, sameNamed, services) = await (
    ref.watch(routeMarksProvider.future),
    ref.watch(sameNamedProvider.future),
    ref.watch(serviceNamesProvider.future),
  ).wait;
  if (unit.archive case final id?) {
    final archive = await stations.archive(id);
    return archive == null ? null : _archiveDetail(network, reader, target, unit, archive, marks: marks, book: book, services: services, day: day);
  }
  final on = DateSpan.parse(day);
  final rows = stationLineRows(network, unit, on, marks: marks, sameNamed: sameNamed, hereLines: target.lines.toSet());
  final header = stationHeaderNumbers(network, unit, rows, on);
  final look = _Look(network, unit.nodes, marks, day, lineNames: book.lines, serviceNames: services);
  for (final row in rows) {
    look.see(row);
  }
  final neighbours = {
    for (final row in rows)
      for (final track in [row.track, for (final child in row.children) child.track])
        for (final side in [track.before, track.after]) ...[?side?.node, for (final other in side?.others ?? const <TrackBranch>[]) other.node],
  };
  final main = unit.main;
  final (names, japanese, readings, english, prefs, at) = await (
    reader.nodeNames({main, ...neighbours}),
    reader.nodeNames([main], languages: const ['ja']),
    reader.nodeReadings([main]),
    reader.nodeNames([main], languages: const ['en']),
    stations.prefs([main]),
    reader.nodePositions([main]),
  ).wait;
  final name = nameOr(names[main], main);
  final shared = linesSharingName([for (final row in rows) row.lineId], (id) => book.lines[id]);
  return StationDetail(
    target: target,
    unit: unit,
    day: day,
    rows: rows,
    numbers: [for (final number in header.numbers) look.face(number)],
    former: header.former,
    status: stationStatusOf(network, unit, rows, on),
    name: name,
    japanese: _unless(name, japanese[main]),
    reading: readings[main],
    english: _unless(name, english[main]),
    pref: prefs[main],
    nodeNames: names,
    lineNames: book.lines,
    serviceNames: services,
    operatorNotes: {
      for (final row in rows)
        if (shared.contains(row.lineId))
          row.lineId: [for (final id in network.operatorsAt(unit.nodes, row.lineId, DateSpan.parse(row.lastDay ?? day))) ?book.operators[id]].join(' · '),
    },
    faces: {
      for (final row in rows) ...{
        for (final number in [...row.numbers, for (final child in row.children) ...child.numbers]) number: look.face(number),
        // 옛 번호는 그림 없이 글자만 적는다
        for (final number in row.former) number: (number: number, mark: null, color: null, owner: nameIn(book.lines, row.lineId)),
      },
    },
    marks: look.marks,
    hues: look.hues,
    hasPosition: at.containsKey(main),
  );
});

String? _unless(String name, String? other) => other == null || other == name ? null : other;

/// 열람 전용 역: 노선 한 줄과 앞뒤 역만 안다.
Future<StationDetail> _archiveDetail(
  Network network,
  PackReader reader,
  StationTarget target,
  StationUnit unit,
  ArchiveStation archive, {
  required RouteMarks marks,
  required NameBook book,
  required Map<String, String> services,
  required String day,
}) async {
  final id = archive.id;
  final routeId = archive.routeId;
  final lineId = archive.lineId ?? network.routes[routeId]?.lineId;
  final sides = {?archive.after, ?archive.before};
  final (own, japanese, readings, english, nodes, others, at) = await (
    reader.archiveNames([id]),
    reader.archiveNames([id], languages: const ['ja']),
    reader.archiveReadings([id]),
    reader.archiveNames([id], languages: const ['en']),
    reader.nodeNames(sides),
    reader.archiveNames(sides),
    reader.nodePositions([?archive.node]),
  ).wait;
  final name = nameOr(own[id], id);
  final look = _Look(network, {?archive.after, ?archive.before}, marks, day, lineNames: book.lines, serviceNames: services);
  final row = lineId == null || network.routesOfLine(lineId).isEmpty
      ? null
      : StationLineRow(
          line: StationLine(lineId: lineId, routeId: routeId ?? network.routesOfLineMainFirst(lineId).first, kind: StationLineKind.closed),
          node: archive.node ?? archive.after ?? archive.before ?? id,
          track: StationTrack(
            before: archive.after == null ? null : TrackSide(node: archive.after!),
            after: archive.before == null ? null : TrackSide(node: archive.before!),
          ),
        );
  if (row != null) look.see(row);
  return StationDetail(
    target: target,
    unit: unit,
    day: day,
    rows: [?row],
    numbers: const [],
    former: false,
    status: archive.period.ended ? StationStatus.closed : StationStatus.open,
    name: name,
    japanese: _unless(name, japanese[id]),
    reading: readings[id],
    english: _unless(name, english[id]),
    pref: null,
    nodeNames: {...others, ...nodes},
    lineNames: book.lines,
    serviceNames: services,
    operatorNotes: const {},
    faces: const {},
    marks: look.marks,
    hues: look.hues,
    archive: archive,
    hasPosition: at.containsKey(archive.node),
  );
}

/// 접힌 패널 아래의 절. 노선 줄과 따로 읽는다.
final stationMoreProvider = FutureProvider.autoDispose.family<StationMore, StationTarget>((ref, target) async {
  final detail = await ref.watch(stationDetailProvider(target).future);
  if (detail == null) return StationMore.none;
  final archive = detail.archive;
  if (archive != null) return StationMore(history: archiveHistory(archive.period));
  final network = ref.watch(networkProvider);
  final reader = ref.watch(packReaderProvider);
  final stations = StationReader(ref.watch(sessionProvider).db);
  final book = ref.watch(nameBookProvider);
  final (marks, sameNamed) = await (ref.watch(routeMarksProvider.future), ref.watch(sameNamedProvider.future)).wait;
  final unit = detail.unit;
  final day = DateSpan.parse(detail.day);
  final transfers = stationTransfers(network, unit, day);
  final (nameRows, aliases) = await (reader.nodeNameRows(stationHistoryNodes(network, unit)), stations.aliases(unit.nodes)).wait;
  final history = stationHistory(network, unit, names: nameRows, languages: reader.languages);
  final moved = {for (final row in history) for (final event in row.events) ?event.other};
  final names = await reader.nodeNames({for (final transfer in transfers) transfer.node, ...moved});
  final lineNames = await _namesByLine(reader, detail);
  final running = [for (final row in detail.rows) if (row.running) row];
  final shown = running.isEmpty ? detail.rows : running;
  final operators = {
    for (final row in shown) ...network.operatorsAt(unit.nodes, row.lineId, DateSpan.parse(row.lastDay ?? detail.day)),
  };
  final categories = {for (final item in network.data.operators) item.id: item.category};
  final known = {detail.name, ?detail.japanese, ?detail.english, for (final item in lineNames) item.name};
  List<String> texts(List<({String lang, String text})> rows) => {
        for (final lang in {reader.languages.first, 'ja'})
          for (final row in rows)
            if (row.lang == lang && !known.contains(row.text)) row.text,
      }.toList();
  return StationMore(
    transfers: [
      for (final transfer in transfers) (node: transfer.node, name: nameOr(names[transfer.node], transfer.node), numbers: _numbersAt(network, transfer.node, day, detail, marks: marks, sameNamed: sameNamed)),
    ],
    history: history,
    nodeNames: names,
    operators: [for (final id in operators) ?book.operators[id]],
    categories: {for (final id in operators) ?categories[id]}.toList(),
    lineNames: lineNames,
    aliases: texts(aliases.other),
    formerNames: texts(aliases.old),
  );
});

/// 간접환승 상대 역의 번호.
List<StationNumberFace> _numbersAt(Network network, String node, DateSpan day, StationDetail detail, {required RouteMarks marks, required SameNames sameNamed}) {
  final unit = stationUnitOf(network, node);
  if (unit == null) return const [];
  final rows = stationLineRows(network, unit, day, marks: marks, sameNamed: sameNamed);
  final header = stationHeaderNumbers(network, unit, rows, day);
  if (header.former) return const [];
  final look = _Look(network, unit.nodes, marks, detail.day, lineNames: detail.lineNames, serviceNames: detail.serviceNames);
  return [for (final number in header.numbers) look.face(number)];
}

/// 머리글과 다른 역 이름을 쓰는 노선.
Future<List<StationLineName>> _namesByLine(PackReader reader, StationDetail detail) async {
  final rows = [for (final row in detail.rows) if (row.running) row];
  if (rows.length < 2 && detail.unit.nodes.length < 2) return const [];
  final found = await reader.nodeNamesFor([for (final row in rows) (ids: [row.node], lineId: row.lineId, date: detail.day)]);
  return [
    for (final (i, row) in rows.indexed)
      if (found[i][row.node] case final name? when name != detail.name) (line: nameIn(detail.lineNames, row.lineId), name: name),
  ];
}

/// 한 역의 기호와 색을 찾는다.
final class _Look {
  _Look(this.network, this.nodes, this.table, this.day, {required this.lineNames, required this.serviceNames});

  final Network network;
  final Set<String> nodes;
  final RouteMarks table;
  final String day;
  final Map<String, String> lineNames;
  final Map<String, String> serviceNames;

  final marks = <String, List<StationSymbol>>{};
  final hues = <String, int>{};

  void see(StationLineRow row) {
    final on = row.lastDay ?? day;
    final own = stationHue(network, table.hues, row.lineId, nodes, day: on);
    if (table.marksAt(row.lineId, nodes, day: on) case final rows when rows.isNotEmpty) {
      marks[row.lineId] = [
        for (final mark in rows) (mark: mark, color: stationHue(network, table.hues, row.lineId, nodes, day: on, section: _sectionOf(mark)) ?? own),
      ];
    }
    if (own != null) hues[row.lineId] = own;
    for (final id in [?row.merged, for (final child in row.children) child.serviceId]) {
      if (table.hues.service(id, day: on) ?? hues[row.lineId] case final hue?) hues[id] = hue;
      if (table.marksAt(id, nodes, day: on) case final rows when rows.isNotEmpty) {
        marks[id] = [for (final mark in rows) (mark: mark, color: hues[id])];
      }
    }
  }

  static ({String routeId, String from, String to})? _sectionOf(RouteMark? mark) =>
      mark == null || !mark.isSection ? null : (routeId: mark.routeId!, from: mark.fromNode!, to: mark.toNode!);

  StationNumberFace face(StationNumber number) {
    final mark = numberMark(table, number, nodes, day: day);
    // 구간 기호의 번호(山陽本線 S·W)는 그 구간의 색이다
    final color = number.serviceId == null
        ? stationHue(network, table.hues, number.lineId!, nodes,
            day: day, section: _sectionOf(mark))
        : table.hues.service(number.serviceId!, day: day) ?? hues[number.serviceId!];
    return (
      number: number,
      mark: mark,
      color: color ?? (number.lineId == null ? null : hues[number.lineId!]),
      owner: number.lineId == null ? nameIn(serviceNames, number.serviceId) : nameIn(lineNames, number.lineId),
    );
  }
}

/// 역에 남긴 방문과 승하차 (DESIGN §5.2). 머리글 아래의 띠, 노선 줄의 역 점, 방문 기록 절이 같은 값을 본다.
/// 떨어진 옛 자리와 지금 역은 서로의 방문·승하차를 보지 않는다([visitNodesOf], DESIGN §8.4).
final class StationVisits {
  const StationVisits({required this.visits, required this.tones, required this.whole, required this.toned, required this.locked, this.hub});

  static const none = StationVisits(visits: [], tones: {}, whole: false, toned: {}, locked: {});

  /// 이 역의 방문.
  final List<VisitSummary> visits;

  /// 지금 서는 갈래. 비면 폐선만 닿는 역이다.
  final Set<RailTone> tones;

  /// 역 전체 방문이 있다.
  final bool whole;
  final Set<RailTone> toned;

  /// 승하차가 찍힌 갈래. 갈래가 없는 역은 [RailTone.other]로 적는다.
  final Set<RailTone> locked;

  /// 환승역이면 그 상태. 토글이 갈래마다 저장할 때 쓴다.
  final HubVisitState? hub;

  /// 갈래마다 토글을 둔다.
  bool get split => hub?.split ?? false;

  bool get anyOn => visits.isNotEmpty || locked.isNotEmpty;

  bool isOn(RailTone tone) => whole || toned.contains(tone) || locked.contains(tone);

  /// 노선 갈래 [line]의 역 점이 찼는가. 갈래마다 따로 남기는 역이면 그 갈래만 본다.
  bool stepped(Set<RailTone> line) => split && line.isNotEmpty ? line.any(isOn) : anyOn;
}

final stationVisitsProvider = Provider.autoDispose.family<StationVisits, StationUnit>((ref, unit) {
  if (unit.viewOnly) return StationVisits.none;
  final network = ref.watch(networkProvider);
  final day = ref.watch(todayProvider);
  final all = ref.watch(visitsProvider).value ?? const <VisitSummary>[];
  // 환승역에 든 떨어진 옛 자리는 환승역 상태가 아니라 그 자리만 본다. 옛 자리에는 한 갈래의 선만 닿아 토글이 하나다(old_site_test)
  final hub = unit.hub == null || unit.site.isNotEmpty ? null : ref.watch(hubVisitProvider(unit.hub!));
  if (hub != null) {
    final ids = {for (final visit in hub.visits) visit.id};
    return StationVisits(
      visits: [for (final visit in all) if (ids.contains(visit.visitId.value)) visit],
      tones: hub.tones,
      whole: hub.whole,
      toned: hub.toned,
      locked: hub.locked,
      hub: hub,
    );
  }
  final nodes = visitNodesOf(network, unit);
  final visits = [for (final visit in all) if (nodes.contains(visit.node)) visit];
  final alighted = (ref.watch(alightedNodesProvider).value ?? const <String>{}).any(nodes.contains);
  final tones = {for (final node in nodes) ...servingTones(network, node, day: day)};
  return StationVisits(
    visits: visits,
    tones: tones,
    whole: visits.any((visit) => visit.tone == null),
    toned: {for (final visit in visits) ?visit.tone},
    locked: alighted ? (tones.isEmpty ? const {RailTone.other} : tones) : const {},
  );
});
