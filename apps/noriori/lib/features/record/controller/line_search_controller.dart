import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import '../../../app/session_providers.dart';
import '../../../app/shown_name.dart';
import '../../../i18n/strings.g.dart';
import 'journey_display.dart' show routeMarksProvider, sameNamedProvider;

/// 검색 결과 한 줄. 역을 찾으면 그 역을 지나는 노선마다 한 줄이다.
final class SearchRow {
  const SearchRow({
    required this.title,
    required this.subtitle,
    required this.lineId,
    this.routeId,
    this.fromNode,
    this.focusNode,
    this.serviceId,
    this.trainId,
    this.tag,
    this.archivePeriod,
    this.kind,
    this.id,
    this.dim = false,
    this.plainSubtitle,
    this.hasPosition = true,
  });

  final String title;
  final String subtitle;

  /// 부제가 찾은 말에 따라 달라진 줄(구간 애칭으로 찾은 노선)의 평소 부제. 최근 검색은 이것으로 적는다([plain]).
  final String? plainSubtitle;

  /// 찾은 말과 상관없는 평소의 줄. 최근 검색에 이 꼴로 남는다.
  SearchRow get plain => plainSubtitle == null
      ? this
      : SearchRow(
          title: title,
          subtitle: plainSubtitle!,
          lineId: lineId,
          routeId: routeId,
          fromNode: fromNode,
          focusNode: focusNode,
          serviceId: serviceId,
          kind: kind,
          id: id,
          dim: dim,
          hasPosition: hasPosition,
        );
  final String lineId;
  final String? routeId;
  final String? fromNode;

  /// 열람 전용이면 고르지 않고 그 자리(앞 역)로만 옮겨 간다.
  final String? focusNode;

  /// 운행 계통이면 한 줄 노선도로 간다.
  final String? serviceId;

  /// 애칭 열차면 열차로 기록하는 화면으로 간다 (DESIGN §2.13).
  final String? trainId;

  /// 제목 뒤의 종별 표시(「특급」).
  final String? tag;

  /// 이어지는 역도 노선도 없는 열람 전용 항목의 기간(`1929~1933`). 다른 줄은 null이다.
  final String? archivePeriod;

  /// 갈 화면이 없는 열람 전용 항목이다. 이름과 기간만 짧은 시트로 보인다.
  bool get isolated => archivePeriod != null;

  /// 기록할 노선의 역을 고르는 줄인가. 운행 계통·열차·갈 곳 없는 열람 전용은 아니다.
  bool get picksLine => serviceId == null && trainId == null && !isolated;

  /// 이 줄을 낸 찾기 결과의 종류(`line`·`node`·`archive`·`service`·`train`)와 ID. 최근 검색이 이것으로 다시 찾는다.
  /// 시험이 손으로 만든 줄은 비어 있을 수 있다([RecentSearchKey.of]가 나머지 칸에서 고른다)
  final String? kind;
  final String? id;

  /// 지금 이 역에 서지 않는 노선(폐역·폐선)의 역 줄. 흐리게 아래에 두고, 누르면 날짜 모름으로 연다 (DESIGN §5.4 「그날 원칙」).
  final bool dim;

  /// 이 줄의 역([fromNode]·[focusNode])에 좌표가 있는가. 없으면 지도에 점이 없어 「지도에서 보기」를 달지 않는다.
  final bool hasPosition;
}

/// 찾기 결과를 줄로 바꿀 때 쓰는 것들. 찾기와 최근 검색이 같은 규칙으로 줄을 만든다.
final class SearchRowSources {
  const SearchRowSources({required this.reader, required this.network, required this.book, required this.today});

  final PackReader reader;
  final Network network;
  final NameBook book;
  final DateSpan today;
}

final searchRowSourcesProvider = Provider<SearchRowSources>(
  (ref) => SearchRowSources(
    reader: ref.watch(packReaderProvider),
    network: ref.watch(networkProvider),
    book: ref.watch(nameBookProvider),
    today: DateSpan.parse(ref.watch(todayProvider)),
  ),
);

/// 찾기 DB 조회(색인·이름 행). 글자마다 기다리지 않고 바로 묻는다: 조회가 건당 수 ms라 기다리는 시간이 그대로 지연이 되던 것 (13회차 재검증).
/// 시험이 바꿔 끼운다
final searchHitsProvider = Provider<Future<List<SearchHit>> Function(String text)>(
  (ref) {
    final reader = ref.watch(packReaderProvider);
    return (text) => reader.search(text, trains: true);
  },
);

/// 역만 찾는 조회. 노선·열차·운행 계통이 앞자리를 차지해 역이 상한([stationSearchLimit]) 밖으로 밀리지 않게 한다. 시험이 바꿔 끼운다
final stationHitsProvider = Provider<Future<List<SearchHit>> Function(String text)>(
  (ref) {
    final reader = ref.watch(packReaderProvider);
    return (text) => reader.search(text, kind: 'node', limit: stationSearchLimit);
  },
);

/// 역만 찾을 때의 상한. 목록은 역 묶음마다 한 줄로 줄고 그날 서지 않는 역은 아래로 내려가므로 노선 찾기보다 넉넉히 읽는다
const stationSearchLimit = 200;

/// 마지막으로 시작한 검색의 차례.
var _searchTurn = 0;

/// 검색어가 바뀌면 화면이 앞 검색어를 더는 보지 않아 그 검색은 버려진다(autoDispose). 버려졌고 뒤에 새 검색이 시작된 검색은
/// 다음 DB 쿼리(끝 역 이름·열람 전용 자리)를 내지 않고 빈 결과로 끝낸다: 앞 검색어의 쿼리가 읽기 풀(2개)에 쌓여 새 검색어를 기다리게 하지 않는다 (13회차).
/// 듣는 이 없이 한 번 읽기만 하는 곳(`read(...future)`)도 바로 버려지므로, 새 검색이 없으면 끝까지 찾는다
final lineSearchProvider = FutureProvider.autoDispose.family<List<SearchRow>, String>(
  (ref, text) => _searchRows(ref, text, ref.watch(searchHitsProvider)),
);

/// 역만 찾는 [lineSearchProvider]. 한 번에 기록의 역 고르기가 쓴다.
final stationSearchProvider = FutureProvider.autoDispose.family<List<SearchRow>, String>(
  (ref, text) => _searchRows(ref, text, ref.watch(stationHitsProvider)),
);

Future<List<SearchRow>> _searchRows(Ref ref, String text, Future<List<SearchHit>> Function(String text) search) async {
  final turn = ++_searchTurn;
  var disposed = false;
  ref.onDispose(() => disposed = true);
  bool cancelled() => disposed && turn != _searchTurn;

  final sources = ref.watch(searchRowSourcesProvider);
  final hits = await search(text);
  if (cancelled()) return const [];
  return searchRowsFor(sources, hits, matcher: SearchMatcher(text), cancelled: cancelled);
}

bool _never() => false;

/// 찾기 결과를 화면 줄로 바꾼다. 역은 그 역을 지나는 노선마다 한 줄이다.
/// [matcher]가 없으면(최근 검색) 맞은 까닭(「옛 이름 …」)을 붙이지 않고 기본 부제만 쓴다.
/// [cancelled]가 참이 되면 다음 DB 쿼리를 내지 않고 빈 결과로 끝낸다.
Future<List<SearchRow>> searchRowsFor(
  SearchRowSources sources,
  List<SearchHit> hits, {
  SearchMatcher? matcher,
  bool Function() cancelled = _never,
}) async {
  final SearchRowSources(:reader, :network, :book, :today) = sources;
  // 역은 노선마다 이름이 다를 수 있다(名鉄一宮은 起線에서 新一宮). 노선별 이름을 한 번에 읽는다
  final stationLines = <String, List<(String, String)>>{};
  for (final hit in hits) {
    if (hit.kind != 'node') continue;
    final seen = <String>{};
    for (final routeId in network.routesAt(hit.id)) {
      // 그 역에 서지 않고 지나기만 하는 계통은 그 역의 노선이 아니다 (筑豊電鉄 계통의 黒崎車庫前: 北九州線 시절 1999 폐지, 7회차 2026-11-14)
      if (!network.stops(routeId).any((stop) => stop.node == hit.id && stop.isStop)) continue;
      final route = network.routes[routeId]!;
      if (!seen.add(route.lineId)) continue;
      (stationLines[hit.id] ??= []).add((route.lineId, routeId));
    }
  }
  final byLine = <String, Set<String>>{};
  for (final MapEntry(key: node, value: pairs) in stationLines.entries) {
    for (final (lineId, _) in pairs) {
      (byLine[lineId] ??= {}).add(node);
    }
  }
  // 역·운행 계통·열람 전용 항목의 이름은 찾을 때 읽은 이름 행에서 고른다(DB를 다시 읽지 않는다, 13회차)
  final nodeHits = {for (final hit in hits) if (hit.kind == 'node') hit.id: hit};
  final stationTitle = <(String, String), String?>{
    for (final MapEntry(key: lineId, value: nodes) in byLine.entries)
      for (final node in nodes) (node, lineId): nodeHits[node]!.name(lineId: lineId),
  };
  final services = {for (final hit in hits) if (hit.kind == 'service') hit.id: hit.name()};
  final archiveNames = {for (final hit in hits) if (hit.kind == 'archive') hit.id: hit.name()};
  NetService? service(String id) {
    for (final item in network.data.services) {
      if (item.id == id) return item;
    }
    return null;
  }

  final trains = NamedTrains.of(network);
  final trainNames = {for (final hit in hits) if (hit.kind == 'named_train') hit.id: hit.name()};
  final spans = {
    for (final id in trainNames.keys)
      if (trains.train(id) case final train?) id: ?trains.spanOf(train, today),
  };
  // 운행 계통·구간의 끝 역 이름과 열람 전용 항목의 자리는 함께 읽는다. 없으면 묻지 않는다
  final endNodes = [
    for (final hit in hits)
      if (hit.kind == 'service')
        if (service(hit.id) case final item? when item.parts.isNotEmpty) ...[
          item.parts.first.from,
          item.parts.last.to,
        ],
    // 구간 애칭으로 찾은 노선의 구간
    for (final hit in hits) if (hit.section case final section?) ...[section.from, section.to],
    for (final span in spans.values) ...[span.from, span.to],
  ];
  final (ends, places, trainTexts) = await (
    endNodes.isEmpty ? Future.value(const <String, String>{}) : reader.nodeNames(endNodes),
    archiveNames.isEmpty ? Future.value(const <String, ArchivePlace>{}) : reader.archivePlaces(archiveNames.keys),
    trainNames.isEmpty ? Future.value(const <String, List<String>>{}) : reader.nameTexts('named_train', trainNames.keys),
  ).wait;
  if (cancelled()) return const [];
  // 역 줄이 지도로 보내는 역의 좌표 유무
  final spots = {...nodeHits.keys, for (final place in places.values) ?place.node};
  final located = spots.isEmpty ? const <String, (double, double)>{} : await reader.nodePositions(spots);
  if (cancelled()) return const [];
  final lineNames = book.lines.values.toSet();
  final rows = <SearchRow>[];
  for (final hit in hits) {
    switch (hit.kind) {
      case 'line':
        // 계통이 하나도 없는 노선(ゆとりーとライン의 일반 도로 구간)은 열 화면이 없다. 끝 이어짐에만 이름이 나온다 (DESIGN §8.1)
        if (network.routesOfLine(hit.id).isEmpty) continue;
        final title = nameIn(book.lines, hit.id);
        final operators = [for (final id in network.operatorsOn(hit.id, today)) ?book.operators[id]].join(' · ');
        // 구간 애칭으로 찾았으면 애칭 대신 그 구간을 적는다. 누르면 평소처럼 노선 전체가 열린다 (DESIGN §2.7 「운행 계통」)
        final span = switch (hit.section) {
          final section? => '${nameIn(ends, section.from)}–${nameIn(ends, section.to)}',
          null => null,
        };
        rows.add(SearchRow(
          title: title,
          subtitle: span == null ? _withReason(operators, hit, title, matcher) : [if (operators.isNotEmpty) operators, span].join(' · '),
          plainSubtitle: span == null ? null : operators,
          lineId: hit.id,
          kind: hit.kind,
          id: hit.id,
        ));
      case 'service':
        final name = nameOr(services[hit.id], hit.id);
        // 고리는 처음과 끝이 같아 구간을 적지 않는다
        final span = switch (service(hit.id)) {
          final item? when item.parts.isNotEmpty && !item.closed =>
            (nameIn(ends, item.parts.first.from), nameIn(ends, item.parts.last.to)),
          _ => null,
        };
        // 이름이 공식 노선과 같은 운행 계통(高崎線, 常磐線 등)은 범위를 붙여 노선과 구분한다
        final twin = span != null && lineNames.contains(name);
        rows.add(SearchRow(
          title: twin ? _withSpan(name, span.$1, span.$2) : name,
          subtitle: _withReason(span == null || twin ? '' : '${span.$1}–${span.$2}', hit, name, matcher),
          lineId: '',
          serviceId: hit.id,
          kind: hit.kind,
          id: hit.id,
        ));
      // 애칭 열차는 대표 구간을 둘째 줄에 적는다. 끝난 열차는 마지막 해까지 적어 같은 이름의 지금 열차와 가른다(桜)
      case 'named_train':
        final train = trains.train(hit.id);
        if (train == null) continue;
        final name = nameOr(trainNames[hit.id], hit.id);
        final span = switch (spans[hit.id]) {
          final at? => '${nameIn(ends, at.from)}–${nameIn(ends, at.to)}',
          null => '',
        };
        final sub = [
          // 이름이 곧 구간인 유료 특급(오사카난바–킨테츠나라)은 되풀이하지 않는다
          if (span.isNotEmpty && span != name) span,
          if (train.period.ended) t.session.state.until(year: yearLabel(train.period.toLo, train.period.toHi)),
        ].join(' · ');
        rows.add(SearchRow(
          title: name,
          subtitle: _withReason(sub, hit, name, matcher),
          lineId: '',
          trainId: train.id,
          tag: trainTag(trainClass(train.kind, trainTexts[hit.id] ?? const []), name),
          kind: 'train',
          id: train.id,
        ));
      // 열람 전용 역은 그 계통, 열람 전용 노선은 갈라지는 역을 지나는 노선마다 한 줄이다 (사용자 결정 2026-11-08)
      case 'archive':
        final place = places[hit.id];
        final node = place?.node;
        final routeIds = [
          if (place?.routeId case final route? when network.routes.containsKey(route)) route
          else if (node != null) ...network.routesAt(node),
        ];
        final title = nameOr(archiveNames[hit.id], hit.id);
        // 이어지는 역도 노선도 없으면(沖縄県営鉄道, 善光寺白馬電鉄) 갈 화면이 없다. 기간을 적은 한 줄이고 누르면 짧은 시트다
        if (routeIds.isEmpty) {
          final period = '${place?.openYear ?? ''}~${place?.closeYear ?? ''}';
          rows.add(SearchRow(
            title: title,
            subtitle: _withReason([t.search.archive, if (period != '~') period].join(' · '), hit, title, matcher),
            lineId: '',
            archivePeriod: period == '~' ? '' : period,
            kind: hit.kind,
            id: hit.id,
          ));
          continue;
        }
        final seen = <String>{};
        for (final routeId in routeIds) {
          final route = network.routes[routeId]!;
          if (!seen.add(route.lineId)) continue;
          rows.add(SearchRow(
            title: title,
            subtitle: _withReason('${nameIn(book.lines, route.lineId)} · ${t.search.archive}', hit, title, matcher),
            lineId: route.lineId,
            routeId: routeId,
            focusNode: node,
            kind: hit.kind,
            id: hit.id,
            hasPosition: node == null || located.containsKey(node),
          ));
        }
      case 'node':
        // 노선마다 한 줄이다. 차례는 검색어 직접 맞음 → 오늘 상태(서는 노선·운휴 → 지금 안 섬 → 폐선) → 노선 표 차례다
        // 상태는 역 묶음이 아니라 이 노드의 것이다: 옮긴 역의 옛 노드를 새 역처럼 지금 서는 줄로 적지 않는다
        final kinds = {for (final line in stationLinesOn(network, hit.id, today, nodes: [hit.id])) line.lineId: line};
        int rankOf((String, String, String) line) => kinds[line.$1]?.kind.index ?? StationLineKind.values.length;
        final lines = [
          for (final (lineId, routeId) in stationLines[hit.id] ?? const <(String, String)>[])
            (lineId, routeId, nameOr(stationTitle[(hit.id, lineId)], hit.id)),
        ]..sort((a, b) {
            final kind = rankOf(a).compareTo(rankOf(b));
            return kind != 0 ? kind : network.lineRankOf(a.$1).compareTo(network.lineRankOf(b.$1));
          });
        // 그 노선의 역 이름이 검색어에 맞는 줄이 먼저다(新一宮로 찾으면 다른 언어 UI에서도 起線 줄이 名古屋本線 줄 위)
        final direct = [for (final line in lines) if (hit.matchedLines.contains(line.$1) || (matcher?.matches(line.$3) ?? false)) line];
        for (final (lineId, routeId, title) in [...direct, for (final line in lines) if (!direct.contains(line)) line]) {
          final state = kinds[lineId];
          final note = switch (state?.kind) {
            StationLineKind.suspended => state!.offSeason ? t.session.state.offSeason : t.session.state.suspended,
            StationLineKind.notHere => t.search.stationIdleNow,
            StationLineKind.closed => t.mapSheet.closed,
            _ => null,
          };
          final name = nameIn(book.lines, lineId);
          rows.add(SearchRow(
            title: title,
            subtitle: _withReason(note == null ? name : '$name · $note', hit, title, matcher),
            lineId: lineId,
            routeId: routeId,
            fromNode: hit.id,
            kind: hit.kind,
            id: hit.id,
            hasPosition: located.containsKey(hit.id),
            dim: state?.kind == StationLineKind.notHere || state?.kind == StationLineKind.closed,
          ));
        }
    }
  }
  return rows;
}

/// 화면 이름과 다른 이름으로 맞았으면 그 이름을 부제에 붙인다 (E2). 옛 이름은 「옛 이름 …」, 별칭과 다른 노선의 역 이름은 그 이름이다.
/// 지금 이름이나 그 읽기(おおぞね, Ozone)로 맞았거나 줄 제목이 검색어에 맞으면 붙이지 않는다.
String _withReason(String subtitle, SearchHit hit, String title, SearchMatcher? matcher) {
  final matched = hit.matchedText;
  if (matcher == null || matched == null || matched == title) return subtitle;
  final String reason;
  switch (hit.match) {
    case SearchMatchKind.old:
      reason = t.search.formerly(name: matched);
    case SearchMatchKind.alias || SearchMatchKind.current:
      if (matcher.matches(title)) return subtitle;
      reason = matched;
  }
  return subtitle.isEmpty ? reason : '$subtitle · $reason';
}

/// 운행 계통 이름에 범위를 붙인다. 일본어 이름은 「高崎線（東京～高崎）」, 그 밖은 `Takasaki Line (Tokyo~Takasaki)`이다.
String _withSpan(String name, String from, String to) {
  final cjk = RegExp(r'[\u3040-\u30ff\u4e00-\u9fff]').hasMatch(name);
  return cjk ? '$name（$from～$to）' : '$name ($from~$to)';
}

/// 역 줄의 기호 하나(배지 또는 색 칩). [id]는 운행 계통이나, 법적 노선 자체의 기호면 그 노선이다.
typedef StationBadge = ({String id, String? code, String? shape, LineEmblem? emblem, int? color});

/// 검색 역 줄(역 · 법적 노선)에 다는 운행 계통 기호 (DESIGN §2.9 「노선 기호」). 지금 노선 줄은 오늘 그 역에 서는 계통,
/// 흐린 줄(지금 서지 않는 노선)은 그 노선이 그 역에서 마지막으로 영업한 날의 계통이다. 기호·색 행이 없는 계통은 뺀다
/// (회색 칩은 뜻이 없음). 차례는 [stationServices]: 노선과 이름이 같은 계통, 그 노선에서 서는 역이 많은 계통 순이다.
/// 노선과 계통 모두 그 역을 덮는 구간 행([RouteMarks.sectionsAt])의 기호를 함께 단다: 予讃線 向井原–伊予大洲의 S, 岡山에서 만나는 山陽本線의 S와 W. 계통이 이미 낸 것과 같은 기호·색은 되풀이하지 않는다.
///
/// 맨 앞은 늘 그 줄의 노선 자신의 기호다(阪急宝塚本線 줄은 주황 HK, 그다음이 같은 역에 서는 京都線의 초록 HK). 노선 기호가 없으면
/// 新幹線이거나 줄에 보일 계통이 하나도 없을 때만 노선 색 칩을 단다. 같은 기호는 한 번만 단다. 같은 기호인지는 기호 그림의 ID로 보고
/// (글자가 같아도 색이 다르면 다른 기호), 그림이 없으면 글자·꼴·색이 모두 같을 때다. 노선과 같은 기호의 계통이 있으면 그 계통을 앞으로 옮긴다.
final stationBadgesProvider =
    FutureProvider.autoDispose.family<List<StationBadge>, ({String node, String lineId, bool dim})>((ref, key) async {
  final network = ref.watch(networkProvider);
  final (marks, sameNamed) = await (ref.watch(routeMarksProvider.future), ref.watch(sameNamedProvider.future)).wait;
  // 흐린 줄은 그 노드만 본다. 묶음으로 보면 옮긴 역의 옛 노드가 지금도 서는 새 역의 계통을 단다
  final nodes = key.dim ? {key.node} : network.stationNodes(key.node);
  final String? day = key.dim ? stationLineLastDay(network, key.node, key.lineId, nodes: nodes) : ref.watch(todayProvider);
  if (day == null) return const [];
  final services = stationServices(network, key.node, key.lineId, day: DateSpan.parse(day), marks: marks, sameNamed: sameNamed, nodes: nodes);
  final lineHue = stationHue(network, marks.hues, key.lineId, nodes, day: day);
  StationBadge badge(String id, RouteMark? row, int? color) =>
      (id: id, code: row?.code, shape: row?.code == null ? null : row?.shape, emblem: row?.emblem, color: color);
  final badges = [
    for (final id in services)
      if ((rows: marks.marksAt(id, nodes, day: day), hue: marks.hues.service(id, day: day)) case (:final rows, :final hue))
        if (rows.isNotEmpty) for (final row in rows) badge(row.isSection ? '$id:${row.fromNode}' : id, row, hue ?? lineHue) else if (hue != null) badge(id, null, hue),
  ];
  Object mark(StationBadge b) => b.emblem?.id ?? (b.code == null ? b.id : (b.code, b.shape, b.color));
  final ownRows = marks.marksAt(key.lineId, nodes, day: day);
  // 구간 기호도 그 역의 기호다. 노선 자체의 기호가 필요한지 보기 전에 넣는다
  for (final row in ownRows) {
    if (!row.isSection) continue;
    badges.add(badge('${row.owner}:${row.fromNode}', row,
        stationHue(network, marks.hues, key.lineId, nodes, day: day, section: (routeId: row.routeId!, from: row.fromNode!, to: row.toNode!))));
  }
  final own = ownRows.where((row) => !row.isSection).firstOrNull;
  final named = badges.any((b) => sameNamed.exact[b.id.split(':').first] == key.lineId);
  if ((own?.hasMark ?? false) || (!named && lineHue != null && (network.data.shinkansenLines.contains(key.lineId) || badges.isEmpty))) {
    final first = badge(key.lineId, own, lineHue);
    final twin = badges.indexWhere((b) => mark(b) == mark(first));
    badges.insert(0, twin < 0 ? first : badges.removeAt(twin));
  }
  final seen = <Object>{};
  return [
    for (final b in badges)
      if (seen.add(mark(b))) b,
  ];
});
