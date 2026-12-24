import 'package:noriori_core/noriori_core.dart';

import 'pack_reader.dart';

/// 역 선택기 화면 하나 (DESIGN §8.0.1, §8.1, §8.3). 기록 화면과 그림 시험이 같은 것을 쓴다.
final class SessionScreen {
  const SessionScreen({
    required this.mainRoute,
    required this.chip,
    required this.chips,
    required this.stitched,
    required this.lines,
    required this.parallels,
    required this.stops,
    required this.branches,
    required this.tempWindows,
    required this.tempRoutes,
  });

  final String mainRoute;

  /// 보이는 칩의 계통과, 본선 말고 따로 보일 계통 칩들.
  final String chip;
  final List<String> chips;
  final StitchedLine stitched;
  final List<SelectorLine> lines;
  final List<ParallelRun> parallels;
  final List<ArchiveStop> stops;
  final List<ArchiveBranch> branches;

  /// 임시 운행만 있는 계통이면 그 운행 토막.
  final List<({String from, String to})> tempWindows;
  final Set<String> tempRoutes;

  /// 줄기에 서는 행.
  List<SelectorRow> get visible => stitched.main.rows;

  /// 접힌 줄의 행까지 모두.
  List<SelectorRow> get rows => [...visible, for (final f in stitched.folds) ...f.rows.rows];
}

/// 팩을 읽어 그날의 한 화면을 만든다. 규칙은 core가 정하고 여기서는 읽고 잇는 순서만 정한다.
final class SessionScreenBuilder {
  SessionScreenBuilder(this.network, this.reader, this.rules);

  final Network network;
  final PackReader reader;
  final DisplayRules rules;

  /// 그날 화면의 줄기가 되는 계통. 본선 계통이 보기 설정으로 한 줄도 안 남으면(폐선을 숨긴 筑肥線: 본선 계통이 博多까지 가던 옛 선형) 행이 남은
  /// 첫 계통이다. 임시 운행만 있는 계통은 줄기가 되지 않는다.
  String _mainOn(String lineId, Set<String> tempRoutes, bool Function(String route) hasRows) {
    final main = network.mainRouteOf(lineId);
    if (hasRows(main)) return main;
    return network.routesOfLineMainFirst(lineId).firstWhere((r) => !tempRoutes.contains(r) && hasRows(r), orElse: () => main);
  }

  /// [routeId]는 고른 칩이다. 그날 따로 보일 계통이 아니면 본선 화면이다. [date]는 정규화한 탑승일이고 null이면 날짜 모름이다.
  Future<SessionScreen> build(String lineId, {String? routeId, DateSpan? date, required DisplayOptions options}) async {
    final builder = SelectorBuilder(network);
    final today = DateSpan.parse(rules.today);
    final tempRoutes = await reader.tempRouteIds();
    // 같은 노선의 계통마다 그날·오늘·날짜 모름 행을 만들고 그날의 한 줄로 잇는다 (DESIGN §8.3)
    final screens = <(String, String?), RouteRows>{};
    // 연결은 날짜와 무관하다. 계통마다 한 번만 읽어 그날·오늘·날짜 모름 화면이 함께 쓴다.
    // 같은 계통을 이관 채우기와 병주 상대에서 또 물어도 다시 읽지 않는다 (9회차 앱 2차 점검 B01)
    final linksRead = <(String, bool), Future<List<SelectorLink>>>{};
    Future<List<SelectorLink>> linksOf(String route, {bool carryover = false}) =>
        linksRead[(route, carryover)] ??= reader.routeLinks(route, carryover: carryover);
    for (final r in LineStitcher.routesFor(network, lineId)) {
      final links = await linksOf(r, carryover: options.carryover);
      final carryoverStops = options.carryover ? network.data.carryoverStops[r] ?? const <int, NetPeriod>{} : const <int, NetPeriod>{};
      final handLinks = {for (final other in builder.handRoutes(r)) other: await linksOf(other)};
      for (final d in {date, today, null}) {
        // 이관 구간 안은 이어받은 노선의 그날 역·환승·분기로 채운다 (DESIGN §8.0.1 B안)
        final all = builder.fillHanded(
          r,
          builder.build(r, d, links: links, carryoverStops: carryoverStops),
          d,
          links: handLinks,
        );
        final shown = rules.visible(all, options);
        screens[(r, d?.raw)] = RouteRows(
          routeId: r,
          rows: shown,
          openGaps: builder.openBetween(r, shown, d),
          // 날짜를 모르면 줄기는 1단계로 두고 괄호만 오늘 기준으로 그린다
          sectionGaps: d == null ? builder.openBetween(r, shown, today, offSeasonOpen: true) : builder.openBetween(r, shown, d),
          sectionEnds: builder.sectionEnds(r, shown, today, date: d),
        );
      }
    }
    final mainRoute = _mainOn(lineId, tempRoutes, (r) => screens[(r, date?.raw)]?.rows.isNotEmpty ?? false);
    final stitcher = LineStitcher(network,
        today: today, screen: (r, d) => screens[(r, d?.raw)], extra: {for (final r in tempRoutes) if (r != mainRoute) r});
    final mainLine = stitcher.stitch(lineId, mainRoute, date);
    // 보기 설정으로 그날 행이 하나도 안 남는 계통(폐역·폐선을 숨길 때 그 전에 끝난 옛 선형 계통)은 칩도 두지 않는다
    final chips = [
      for (final r in network.routesOfLineMainFirst(lineId))
        if (r != mainRoute && !mainLine.used.contains(r) && (screens[(r, date?.raw)]?.rows.isNotEmpty ?? false)) r
    ];
    final chip = chips.contains(routeId) ? routeId! : mainRoute;
    final stitched = chip == mainRoute
        ? mainLine
        : stitcher.stitch(lineId, chip, date, exclude: {mainRoute, for (final r in chips) if (r != chip) r});
    final visible = stitched.main.rows;
    final rows = [...visible, for (final f in stitched.folds) ...f.rows.rows];
    final tempWindows = await reader.tempWindows(chip);
    // 열람 전용 역은 이은 계통 것을 모두, 병주(행 seq를 쓴다)는 새 seq로 옮긴다
    final stops = <ArchiveStop>[];
    final parallels = <ParallelRun>[];
    for (final r in stitched.used) {
      // 열람 전용 역 km는 그 계통 기준이다. 그 계통 역 하나의 그날 km와 공식 km의 차만큼 옮긴다 (DESIGN §8.3)
      double? shift;
      for (final row in visible) {
        if (stitched.origin[row.seq]?.routeId != r || row.kmCum == null) continue;
        final official = network.stops(r).where((st) => st.node == row.node && st.kmCum != null).firstOrNull?.kmCum;
        if (official == null) continue;
        shift = row.kmCum! - official;
        break;
      }
      for (final st in await reader.archiveStops(r)) {
        if (!stops.any((x) => x.id == st.id)) stops.add(shift == null || shift == 0 ? st : st.shifted(shift));
      }
      parallels.addAll(stitched.parallelsOf(network, r, await reader.routeParallels(r)));
    }
    // 열람 전용 노선은 이 화면 계통(이관 구간을 채운 계통 포함)에서 갈라지던 것만 붙인다 (archive_branch, 5회차 2026-11-25)
    final branchRoutes = {for (final k in screens.keys) k.$1, for (final k in screens.keys) ...builder.handRoutes(k.$1)};
    final branches = [
      ...await reader.archiveBranches(rows.map((row) => row.node), routes: branchRoutes),
      // 같은 자리이거나 계승한 열람 전용 역 가운데 이 화면 계통과 운행이 겹친 것은 환승처럼 단다 (5회차 2026-11-26)
      ...await reader.archiveTransfers(rows.map((row) => row.node), branchRoutes),
    ];
    final partnerLinks = {
      for (final line in {for (final run in parallels) run.otherLineId})
        for (final r in network.routesOfLine(line)) r: await linksOf(r, carryover: options.carryover),
    };
    List<SelectorLine> linesOf(RouteRows rr, {bool main = false}) => rules.lines(
          lineId: lineId,
          rows: rr.rows,
          openGaps: rr.openGaps,
          options: options,
          closedRoute: main && network.routes[chip]!.closed,
          archiveStops: main ? stops : const [],
          archiveBranches: branches,
          sectionGaps: rr.sectionGaps,
          sectionEnds: rr.sectionEnds,
          undated: date == null,
          parallels: main ? parallels : const [],
          partnerLinks: main ? partnerLinks : const {},
          date: date,
          // 제목이 그날의 노선(같은 사슬의 뒤 노선)이면 그 노선으로의 이관 괄호는 그리지 않는다
          shownLineId: network.lineOnDate(chip, date),
          tempWindows: tempWindows,
          tempRoutes: tempRoutes,
        );
    final lines = withFolds(linesOf(stitched.main, main: true), [
      for (final f in stitched.folds)
        FoldLine(
          fold: f,
          at: visible.firstWhere((row) => row.seq == f.anchor),
          lines: foldInner(linesOf(f.frame ?? f.rows), period: f.period, edges: {f.anchor, ?f.rejoin}),
        ),
    ]);
    return SessionScreen(
      mainRoute: mainRoute,
      chip: chip,
      chips: chips,
      stitched: stitched,
      lines: lines,
      parallels: parallels,
      stops: stops,
      branches: branches,
      tempWindows: tempWindows,
      tempRoutes: tempRoutes,
    );
  }
}
