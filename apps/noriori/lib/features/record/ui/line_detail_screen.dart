import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/session_providers.dart';
import '../../../app/spotlight_provider.dart';
import '../../../app/shown_name.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../app/widgets/app_bar_title.dart';
import '../../../app/widgets/confirm_delete.dart';
import '../../../app/widgets/guarded_write.dart';
import '../../../app/widgets/line_strip_bar.dart';
import '../../../app/widgets/load_error.dart';
import '../../../app/widgets/long_word.dart';
import '../../../app/widgets/meter.dart';
import '../../../app/widgets/nav_tile.dart' show pageGutter;
import '../../../app/widgets/pills.dart';
import '../../../app/widgets/tap_semantics.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';
import '../controller/line_detail_controller.dart';
import '../controller/record_list_controller.dart';
import '../controller/record_session_controller.dart';
import '../controller/ride_query_controller.dart' show rideIdsForLineProvider, ridesLocation;
import 'line_stem.dart';
import 'route_label.dart';
import 'session_lines.dart' show closedNote;
import 'station_actions.dart';
import 'train_list.dart' show LineTrainsLink;
import '../../../app/widgets/notice_snack.dart';
import '../../../app/widgets/undo_snack.dart';

/// 노선 상세 (DESIGN §3.3, §8.2). 세로 노선도에서 그 자리에서 고친다.
class LineDetailScreen extends ConsumerStatefulWidget {
  const LineDetailScreen({super.key, required this.lineId});

  final String lineId;

  @override
  ConsumerState<LineDetailScreen> createState() => _LineDetailScreenState();
}

class _LineDetailScreenState extends ConsumerState<LineDetailScreen> with GuardedWrite {
  final _scroll = ScrollController();
  final _sectionKeys = <int, GlobalKey>{};
  String? _routeId;
  int? _dragFrom;
  int? _dragTo;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _say(String message, {Change? undo, SnackBarAction? action}) {
    final messenger = ScaffoldMessenger.of(context);
    final commands = ref.read(recordCommandsProvider);
    if (undo == null) {
      showNotice(messenger, message, action: action);
    } else {
      showUndoSnack(messenger, message: message, undoLabel: context.t.lineDetail.undo, onUndo: () => commands.undo(undo));
    }
  }

  /// [cleared]는 노선 전체 삭제다. 잘린 기록도 이 노선에서는 지워졌으므로 확인 창의 건수와 같은 「n건 삭제됨」이다
  void _report(SectionEdit edit, {bool cleared = false}) {
    if (!mounted) return;
    final t = context.t.lineDetail;
    switch (edit) {
      case SectionOff(:final change, :final rides):
        _say(cleared ? context.t.record.deletedCount(n: rides) : t.turnedOff(n: rides), undo: change);
      case SectionOn(:final change, :final restored):
        _say(restored ? t.restored : t.turnedOn, undo: change);
      case SectionRefused(reason: CutBlock.hiddenNode):
        _say(t.blockedHidden);
      case SectionRefused(reason: CutBlock.changesPath):
        _say(t.blockedPath);
      case SectionRefused(reason: CutBlock.noStop):
        _say(t.blockedNoStop);
      case SectionRefused():
        _say(t.blockedOn);
      case SectionUntouched():
        break;
    }
  }

  Future<void> _toggle(List<DiagramSection> sections, {required bool off}) =>
      guarded(() => _write(sections, off: off), failed: context.t.session.saveFailed);

  Future<void> _write(List<DiagramSection> sections, {required bool off}) async {
    final commands = ref.read(sectionCommandsProvider);
    final targets = [
      for (final section in sections)
        if (section.editable && section.ridden == off) section,
    ];
    if (targets.isEmpty) return;
    _report(off ? await commands.turnOff(widget.lineId, targets) : await commands.turnOn(widget.lineId, targets));
  }

  /// 이 노선의 탄 구간을 모두 지운다. 한 번에 가장 많이 지우는 동작이라 먼저 묻는다 (DESIGN §8.2 삭제 확인).
  /// 다른 노선까지 이어진 기록은 이 노선 구간만 잘리므로 그 건수를 밝힌다. 지울 수 없으면 묻지 않고 까닭만 알린다.
  Future<void> _clear(LineDiagram diagram, String name) => guarded(() async {
        final t = context.t;
        final commands = ref.read(sectionCommandsProvider);
        // 일부만 탄 구간(숨은 분기점까지만 지난 名古屋–東枇杷島)은 탄 구간으로 그리지 않지만 그 기록도 이 노선의 것이다
        final targets = [
          for (final route in diagram.routes)
            for (final section in route.sections)
              if (section.editable) section,
        ];
        final preview = await commands.previewOff(widget.lineId, targets, whole: true);
        if (!mounted) return;
        if (preview.stopped case final stopped?) return _report(stopped);
        if (!await confirmDelete(context, title: t.confirmDelete.line, lines: [
          '$name · ${t.trip.rides(n: preview.rides.length)}',
          if (preview.trimmed > 0) t.confirmDelete.lineTrimmed(n: preview.trimmed),
          t.deleted.keep(days: restoreDays),
        ])) {
          return;
        }
        if (!mounted) return;
        _report(await commands.turnOff(widget.lineId, targets, only: preview.rides, whole: true), cleared: true);
      }, failed: context.t.confirmDelete.failed);

  Future<void> _toggleVisit(DiagramStop stop, String name) =>
      guarded(() => _writeVisit(stop, name), failed: context.t.session.saveFailed);

  Future<void> _writeVisit(DiagramStop stop, String name) async {
    final t = context.t.lineDetail;
    final commands = ref.read(recordCommandsProvider);
    final network = ref.read(networkProvider);
    // 떨어진 옛 자리와 지금 역은 점이 따로라 서로의 방문을 지우지 않는다 (DESIGN §8.4)
    bool same(String node) => network.sameStation(node, stop.node) && network.siteOf(node) == network.siteOf(stop.node);
    final visits = [
      for (final visit in ref.read(visitsProvider).value ?? const <VisitSummary>[])
        if (same(visit.node)) visit,
    ];
    if (visits.isNotEmpty) {
      final change = await commands.deleteVisits(visits.map((v) => v.visitId));
      if (mounted && change != null) _say(t.visitRemoved, undo: change);
      return;
    }
    if ((ref.read(alightedNodesProvider).value ?? const {}).any(same)) {
      // 승하차 기록으로 칠한 역은 그 역을 지난 기록 목록으로 바로 간다 (DESIGN §8.2)
      final router = GoRouter.of(context);
      _say(
        t.visitByRide,
        action: SnackBarAction(
          label: context.t.record.showRides,
          onPressed: () => router.push(ridesLocation(station: stop.node, title: name)),
        ),
      );
      return;
    }
    final change = await commands.addVisitNow(node: stop.node, label: name, deviceId: ref.read(deviceIdProvider.future));
    if (mounted) _say(t.visitAdded, undo: change);
  }

  Future<void> _record(String routeId) => guarded(() async {
        final router = GoRouter.of(context);
        await ref.read(recordSessionProvider.notifier).open(lineId: widget.lineId, routeId: routeId);
        // 줄을 읽는 사이 떠났으면 다른 화면 위에 띄우지 않는다
        if (!mounted) return;
        unawaited(router.push('/record/session?back=1'));
      }, failed: context.t.app.loadFailed);

  /// 길게 눌러 끄는 동안 손가락 아래의 구간. 행 높이가 글자 크기를 따라가므로 실제 상자를 본다.
  int? _sectionAt(Offset global) {
    for (final MapEntry(:key, :value) in _sectionKeys.entries) {
      final box = value.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached) continue;
      final top = box.localToGlobal(Offset.zero).dy;
      if (global.dy >= top && global.dy < top + box.size.height) return key;
    }
    return null;
  }

  void _dragMoved(Offset global) {
    // 켜고 끌 수 없는 자리(머리글, 역 줄, 다른 노선으로 넘어간 구간)에서 누르기 시작했다. 고르는 것이 없으니 목록도 옮기지 않는다
    if (_dragFrom == null) return;
    final at = _sectionAt(global);
    if (at != null && at != _dragTo) setState(() => _dragTo = at);
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !_scroll.hasClients) return;
    final y = box.globalToLocal(global).dy;
    const edge = 72.0;
    final step = y < edge ? -24.0 : (y > box.size.height - edge ? 24.0 : 0.0);
    if (step != 0) {
      _scroll.jumpTo((_scroll.offset + step).clamp(0.0, _scroll.position.maxScrollExtent));
    }
  }

  void _dragCleared() {
    if (_dragFrom == null && _dragTo == null) return;
    setState(() {
      _dragFrom = null;
      _dragTo = null;
    });
  }

  /// 보이는 계통을 바꾼다. 끌던 구간은 앞 계통의 것이라 푼다
  void _showRoute(String id) => setState(() {
        _routeId = id;
        _sectionKeys.clear();
        _dragFrom = _dragTo = null;
      });

  Future<void> _dragEnded(RouteDiagram route) async {
    final from = _dragFrom;
    final to = _dragTo ?? from;
    _dragCleared();
    if (from == null || to == null) return;
    // 끄는 사이 판이나 기록이 바뀌어 구간이 줄었을 수 있다
    final last = route.sections.length - 1;
    if (from > last) return;
    final lo = math.min(from, to);
    final hi = math.min(math.max(from, to), last);
    await _toggle(route.sections.sublist(lo, hi + 1), off: route.sections[from].ridden);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t.lineDetail;
    final book = ref.watch(nameBookProvider);
    final diagramValue = ref.watch(lineDiagramProvider(widget.lineId));
    final names = ref.watch(lineStopNamesProvider(widget.lineId)).value ?? const {};
    final marks = ref.watch(stationMarksProvider);
    final network = ref.watch(networkProvider);
    // 두 줄 제목의 둘째 줄이 「선」 한 글자만 남지 않게 묶는다(「나고야 시영 지하철 메이죠/선」, F4 2026-12-07). 잴 때도 같은 글이다
    final titleRoom = appBarTitleWidth(context, actions: 2, extra: NavigationToolbar.kMiddleSpacing * 2);
    final titleStyle = Theme.of(context).appBarTheme.titleTextStyle ?? Theme.of(context).textTheme.titleLarge;
    final title = noWidowWithin(context, nameIn(book.lines, widget.lineId), titleStyle, titleRoom);
    // 읽는 중·실패·없는 노선을 빈 화면으로 두지 않는다. 노선도는 탄 단위(unitHitsProvider)에서 나오므로 재시도는 그것을 다시 읽는다
    final LineDiagram diagram;
    switch (diagramValue) {
      case AsyncValue(hasValue: true, value: final found?) when found.routes.isNotEmpty:
        diagram = found;
      case AsyncValue(hasValue: true):
        return Scaffold(appBar: AppBar(title: Text(title)), body: LoadError.missing(t.missing));
      case AsyncValue(hasError: true, :final error):
        return Scaffold(
          appBar: AppBar(title: Text(title)),
          body: LoadError(error, onRetry: () => ref.invalidate(unitHitsProvider)),
        );
      default:
        return Scaffold(appBar: AppBar(title: Text(title)), body: const Center(child: CircularProgressIndicator()));
    }
    final route = diagram.routes.firstWhere(
      (r) => r.routeId == _routeId,
      orElse: () => diagram.routes.first,
    );
    final lo = _dragFrom == null ? null : (_dragFrom! < (_dragTo ?? _dragFrom!) ? _dragFrom : _dragTo);
    final hi = _dragFrom == null ? null : (_dragFrom! < (_dragTo ?? _dragFrom!) ? _dragTo ?? _dragFrom : _dragFrom);
    final titleFit = fitAppBarTitle(context, title, titleStyle, titleRoom,
        // 노선 쪽은 회사 이름까지 붙은 영어 이름(「Tenryu Hamanako Railroad Tenryu Hamanako Line」)이 큰 글자에서 세 줄에도 안 들어가 네 줄까지 접는다 (기기 순회 2026-11-26)
        maxLines: 4);
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: titleFit.toolbarHeight,
        title: Text(title, maxLines: titleFit.lines, overflow: TextOverflow.ellipsis, style: titleFit.style),
        actions: [
          IconButton(
            tooltip: t.soloMap,
            icon: const Icon(Icons.map_outlined),
            onPressed: () {
              exitSpotlight(ref);
              ref.read(soloLineIdProvider.notifier).set(widget.lineId);
              context.go('/map');
            },
          ),
          PopupMenuButton<void>(
            itemBuilder: (context) => [
              PopupMenuItem(
                onTap: () => _clear(diagram, nameIn(book.lines, widget.lineId)),
                child: Text(t.clear),
              ),
            ],
          ),
        ],
      ),
      // 가로 화면에서 노치 쪽 옆을 비운다
      body: SafeArea(
        top: false,
        bottom: false,
        child: GestureDetector(
        onLongPressStart: (details) {
          final at = _sectionAt(details.globalPosition);
          // 켜고 끌 수 없는 구간(다른 노선으로 넘어간 구간 등)에서는 고르기를 시작하지 않는다
          if (at == null || at >= route.sections.length || !route.sections[at].editable) return;
          setState(() {
            _dragFrom = at;
            _dragTo = at;
          });
        },
        onLongPressMoveUpdate: (details) => _dragMoved(details.globalPosition),
        onLongPressEnd: (_) => _dragEnded(route),
        // 전화나 알림 창이 누르기를 끊었다. 고르던 구간을 풀고 아무것도 바꾸지 않는다
        onLongPressCancel: _dragCleared,
        child: CustomScrollView(
          controller: _scroll,
          slivers: [
            SliverToBoxAdapter(
              child: _Header(
                lineId: widget.lineId,
                diagram: diagram,
                routeId: route.routeId,
                names: names,
                onRecord: () => _record(route.routeId),
                onRoute: _showRoute,
              ),
            ),
            SliverList.builder(
              itemCount: route.stops.length * 2 - 1,
              itemBuilder: (context, index) {
                final at = index ~/ 2;
                if (index.isOdd) {
                  final section = route.sections[at];
                  // 폐지 단계나 운휴가 시작되는 칸에만 적는다
                  final before = at == 0 ? null : route.sections[at - 1];
                  final starts = section.gone && (before == null || before.closed != section.closed || before.suspended != section.suspended || before.endYear != section.endYear);
                  return _SectionRow(
                    key: _sectionKeys[at] ??= GlobalKey(),
                    section: section,
                    note: !starts
                        ? null
                        : section.suspended
                            ? context.t.session.suspendedSection
                            : closedNote(context, section.endYear ?? '?'),
                    from: names[route.sections[at].from] ?? '',
                    to: names[route.sections[at].to] ?? '',
                    picked: lo != null && at >= lo && at <= hi!,
                    onTap: () => _toggle([route.sections[at]], off: route.sections[at].ridden),
                  );
                }
                final stop = route.stops[at];
                return _StopRow(
                  stop: stop,
                  above: at == 0 ? null : route.sections[at - 1],
                  below: at == route.sections.length ? null : route.sections[at],
                  name: names[stop.node] ?? '',
                  mark: marks.of(network, stop.node),
                  onNode: () => _toggleVisit(stop, nameIn(names, stop.node)),
                  // 신호장·분기점은 역이 아니라 상세가 없다
                  onName: network.isShown(stop.node) ? () => openStation(context, ref, stop.node) : null,
                  onRoute: _showRoute,
                );
              },
            ),
            SliverToBoxAdapter(child: SizedBox(height: 32 + MediaQuery.paddingOf(context).bottom)),
          ],
        ),
        ),
      ),
    );
  }
}

/// 맨 위의 큰 %와 현행·역대 두 줄, 가로 띠, 계통 칩.
class _Header extends ConsumerWidget {
  const _Header({
    required this.lineId,
    required this.diagram,
    required this.routeId,
    required this.names,
    required this.onRecord,
    required this.onRoute,
  });

  final String lineId;
  final LineDiagram diagram;
  final String routeId;
  final Map<String, String> names;
  final VoidCallback onRecord;
  final ValueChanged<String> onRoute;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.lineDetail;
    final text = Theme.of(context).textTheme;
    final tokens = context.tokens;
    final network = ref.watch(networkProvider);
    final book = ref.watch(nameBookProvider);
    final current = ref.watch(scoreTableProvider(const BasisCurrent())).value?.byLine[lineId];
    final allTime = ref.watch(scoreTableProvider(const BasisAllTime())).value?.byLine[lineId];
    final outside = (allTime?.denMeters ?? 0) == 0;
    final big = outside ? diagram.selfScore : (current?.denMeters ?? 0) > 0 ? current! : allTime!;
    final strip = diagramStrip(network, diagram);
    final route = diagram.routes.firstWhere((r) => r.routeId == routeId);
    final rideIds = ref.watch(rideIdsForLineProvider(lineId)).value ?? const <RideId>{};
    final rideCount = rideIds.length;
    final plannedCount = rideIds.intersection(ref.watch(plannedRideIdsProvider)).length;
    // 승계 켬에서 이 노선의 구간이 모두 뒤 노선으로 넘어갔으면(能登線 → のと鉄道能登線) 0 / 0 대신 그 노선으로 가는 안내다 (10-2회차 D2)
    final handedAll = outside && diagram.selfScore.denMeters == 0
        ? diagram.routes.map((r) => r.successorLineId).nonNulls.firstOrNull
        : null;
    String label(String id) => routeLabel(context, network, book.routes, id);
    // 폐지 구간이 없는 노선은 「폐지 구간 포함」 줄이 현행 줄과 숫자가 같다. 같은 줄을 두 번 보이지 않는다.
    // 현행 분모가 없는(모두 폐지된) 노선은 이 줄이 유일한 진행률이라 남긴다
    final sameAsCurrent = current != null &&
        current.denMeters > 0 &&
        allTime != null &&
        allTime.denMeters == current.denMeters &&
        allTime.numMeters == current.numMeters;
    // 칩 줄은 제 여백이 화면 여백이다. 다른 줄만 여백을 두고 칩 줄은 그대로 둔다(겹친다)
    Widget inset(Widget child) => Padding(padding: const EdgeInsets.symmetric(horizontal: pageGutter), child: child);
    TextStyle? endStyle(String? node) => text.labelSmall?.copyWith(color: node != null && network.isClosedStation(node) ? tokens.textClosed : null);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          for (final child in <Widget>[
          if (handedAll != null)
            _SuccessorLink(lineId: handedAll)
          else ...[
            Text(percentLabel(big), style: text.displaySmall?.copyWith(fontFeatures: tabularFigures)),
            if (outside)
              Text(t.selfScore, style: text.bodySmall?.copyWith(color: tokens.textMuted))
            else ...[
              if (current != null && current.denMeters > 0)
                _ScoreRow(
                  label: t.current,
                  score: current,
                  badge: t.completeCurrent,
                  // 한 번 얻은 현행 완주 배지는 새 역이 생겨도 남는다 (DESIGN §3.3)
                  held: ref.watch(heldBadgesProvider).value?.contains(lineBadge(lineId)) ?? false,
                ),
              // 역대 완주 배지는 없다. 폐선 포함 진행률은 숫자로만 보인다 (DESIGN §3.3)
              if (allTime != null && !sameAsCurrent) _ScoreRow(label: t.allTime, score: allTime),
            ],
          ],
          if (ref.watch(unmappedLinesProvider).value?.contains(lineId) ?? false)
            Text(context.t.mapSheet.unmapped, style: text.labelMedium?.copyWith(color: tokens.textMuted)),
          LineStripBar(strip: strip),
          // 양 끝 역 이름은 칸을 반씩 쓰고 넘치면 두 줄로 접는다(영어 이름이 길다, 세 언어 전수 점검 2026-11-12).
          // 한 줄 말줄임이면 「Akihabara-eki-higashigu…」처럼 끝 역을 알 수 없었다 (기기 순회 2026-11-26)
          Row(
            children: [
              Expanded(
                child: NoWidowText(
                  names[strip.startNode] ?? '',
                  style: endStyle(strip.startNode),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              // 끝 역도 칸 반을 다 쓴다. Flexible이면 글 폭만큼만 차지해 짧은 이름이 오른쪽 끝이 아니라 가운데 가까이에서 시작했다
              Expanded(
                child: NoWidowText(
                  names[strip.endNode] ?? '',
                  style: endStyle(strip.endNode),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                ),
              ),
            ],
          ),
          SizedBox(
            width: double.infinity,
            child: FilledButton(onPressed: onRecord, child: Text(t.record)),
          ),
          ]) inset(child),
          // 기록이 없어도 자리를 지킨다. 첫 구간을 누를 때 줄이 생기면 아래 노선도가 통째로 밀려 다음에 누를 자리가 어긋난다
          _LineRidesLink(lineId: lineId, count: rideCount - plannedCount, planned: plannedCount),
          LineTrainsLink(lineId: lineId),
          if (diagram.routes.length > 1) ...[
            FilterPillRow(
              pills: [
                for (final item in diagram.routes)
                  FilterPill(
                    label: label(item.routeId),
                    selected: item.routeId == routeId,
                    onTap: () => onRoute(item.routeId),
                  ),
              ],
            ),
            inset(
              // 구간이 모두 뒤 노선 것인 계통(足尾線 桐生–間藤 → わたらせ渓谷線)은 0 / 44.1 대신 그 노선으로 가는 안내다 (10-2회차 D2)
              switch (route.successorLineId) {
                final next? => _SuccessorLink(lineId: next),
                // 다 폐지된 계통은 현행 분모가 없다
                _ when route.current.denMeters > 0 => _ScoreRow(label: label(routeId), score: route.current, badge: t.completeCurrent),
                // 구간이 모두 분모 밖인 계통은 역대 분모도 없다. 0 / 0 대신 계통 자체의 거리로 센다. 노선째 분모 밖이면 까닭은 위에 이미 적혀 있다
                _ when route.outside => _ScoreRow(label: label(routeId), score: route.selfScore, note: outside ? null : t.selfScoreRoute),
                _ => _ScoreRow(label: label(routeId), score: route.allTime),
              },
            ),
          ],
          inset(NoticeText(t.hint, style: text.bodySmall?.copyWith(color: tokens.textMuted))),
        ],
      ),
    );
  }
}

/// 「이 노선의 기록 · n건 ›」. 누르면 이 노선을 지난 기록만 모은 목록으로 간다. 기록이 없으면 0건이고 누를 수 없다 (DESIGN §8.2)
class _LineRidesLink extends ConsumerWidget {
  const _LineRidesLink({required this.lineId, required this.count, this.planned = 0});

  final String lineId;

  /// 탄 기록 수. 예정 기록([planned])은 따로 센다 (DESIGN §5.5)
  final int count;
  final int planned;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = nameIn(ref.watch(nameBookProvider).lines, lineId);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: pageGutter),
      enabled: count + planned > 0,
      title: Text([
        context.t.record.lineRides(n: count),
        if (planned > 0) context.t.planned.plus(n: planned),
      ].join(' · ')),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(ridesLocation(lineId: lineId, title: name)),
    );
  }
}

/// 구간이 모두 뒤 노선으로 넘어간 노선·계통의 안내. 누르면 그 노선의 상세로 간다
class _SuccessorLink extends ConsumerWidget {
  const _SuccessorLink({required this.lineId});

  final String lineId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final name = nameIn(ref.watch(nameBookProvider).lines, lineId);
    return Wrap(
      spacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        NoticeText(context.t.session.handNote, style: text.bodyMedium?.copyWith(color: context.tokens.textMuted)),
        TextButton(
          onPressed: () => context.push('/line/$lineId'),
          style: TextButton.styleFrom(
            padding: const EdgeInsetsDirectional.only(end: 8),
            minimumSize: const Size(48, 48),
            alignment: AlignmentDirectional.centerStart,
          ),
          child: NoWidowText(context.t.lineDetail.joinsTo(name: name)),
        ),
      ],
    );
  }
}

class _ScoreRow extends StatelessWidget {
  const _ScoreRow({required this.label, required this.score, this.badge, this.held = false, this.note});

  final String label;
  final Score score;

  /// 완주 배지 글자. 있으면 완주하기 전에도 배지 자리를 비워 둔다. 마지막 구간을 누를 때 배지가 줄을 늘려 노선도가 밀리지 않게 한다.
  final String? badge;

  /// 전에 얻은 배지라 100%가 아니어도 보인다.
  final bool held;

  /// 줄 아래의 작은 설명.
  final String? note;

  @override
  Widget build(BuildContext context) {
    final t = context.t.lineDetail;
    final text = Theme.of(context).textTheme;
    final tokens = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(label, style: text.labelLarge),
            NoWidowText(
              '${t.km(num: kmLabel(score.numMeters), den: kmLabel(score.denMeters))}  ${percentLabel(score)}',
              style: text.bodyMedium?.copyWith(fontFeatures: tabularFigures),
            ),
            if (badge case final badge?)
              Visibility(
                visible: score.complete || held,
                maintainSize: true,
                maintainAnimation: true,
                maintainState: true,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: tokens.lineRiddenSoft,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  // 옅은 파랑 바탕에 흐린 글자는 꺼진 단추처럼 보이고 대비도 모자란다
                  child: Text(badge, style: text.labelSmall?.copyWith(color: tokens.text)),
                ),
              ),
          ],
        ),
        Meter(ratio: score.ratio),
        if (note case final note?) NoticeText(note, style: text.bodySmall?.copyWith(color: tokens.textMuted)),
      ],
    );
  }
}

/// 역 한 줄. 점을 누르면 방문이 바뀌고, 이름을 누르면 역 상세로 간다.
/// 역 줄 첫 줄의 높이(역 점·이름·km를 이 높이 가운데에 맞춘다)
const _rowHeight = 48.0;

class _StopRow extends StatelessWidget {
  const _StopRow({
    required this.stop,
    required this.above,
    required this.below,
    required this.name,
    required this.mark,
    required this.onNode,
    required this.onName,
    required this.onRoute,
  });

  final DiagramStop stop;
  final DiagramSection? above;
  final DiagramSection? below;
  final String name;
  final StationMark mark;
  final VoidCallback onNode;

  /// 역 이름을 눌러 역 상세로 간다. 역이 아니면 null이다.
  final VoidCallback? onName;
  final ValueChanged<String> onRoute;

  Widget _named(BuildContext context, Widget child) => onName == null
      ? child
      : TapSemantics(
          label: name,
          hint: context.t.station.open,
          onTap: onName,
          child: InkWell(borderRadius: BorderRadius.circular(8), onTap: onName, child: child),
        );

  @override
  Widget build(BuildContext context) {
    final t = context.t.lineDetail;
    final text = Theme.of(context).textTheme;
    final tokens = context.tokens;
    final color = mark != StationMark.none
        ? tokens.lineRidden
        : (stop.gone ? tokens.lineClosedUnridden : tokens.lineUnridden);
    return CustomPaint(
      painter: LineNodePainter(
        above: above == null ? null : _stemColor(above!, tokens),
        aboveWidth: above == null ? 0 : _stemWidth(above!),
        below: below == null ? null : _stemColor(below!, tokens),
        belowWidth: below == null ? 0 : _stemWidth(below!),
        ring: color,
        fill: mark == StationMark.stepped ? tokens.lineRidden : tokens.surface,
        // 역 점·이름·km는 첫 줄(높이 48) 가운데에 맞춘다. 이어짐 단추가 다음 줄로 접혀도 km가 아래로 밀리지 않는다
        nodeY: _rowHeight / 2,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            button: true,
            // 방문했거나 승하차한 역이 켜진 것이다. 색으로만 보이던 상태를 읽는다
            toggled: mark != StationMark.none,
            label: t.stopNode(name: name),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onNode,
              child: const SizedBox(width: lineStemColumn, height: _rowHeight),
            ),
          ),
          Expanded(
            child: LayoutBuilder(builder: (context, box) => Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                // 한 줄 이름도 첫 줄 높이(48)의 가운데에 둔다
                _named(
                  context,
                  ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: _rowHeight, minWidth: 48),
                    child: Align(
                      widthFactor: 1,
                      alignment: AlignmentDirectional.centerStart,
                      child: NoWidowText(
                        name,
                        // 긴 로마자 낱말은 낱말 가운데서 끊지 않게 줄인다 (fitLongWord)
                        style: fitLongWord(context, name, text.bodyLarge?.copyWith(color: stop.gone ? tokens.textClosed : tokens.text), box.maxWidth),
                      ),
                    ),
                  ),
                ),
                for (final other in stop.others)
                  Consumer(
                    builder: (context, ref, _) => TextButton(
                      onPressed: () => onRoute(other),
                      // 왼쪽 안쪽 여백을 없애 다음 줄로 접힌 단추 글이 역 이름 칸 왼쪽 끝에 맞는다. 눌림 영역은 높이 48 그대로다
                      style: TextButton.styleFrom(
                        padding: const EdgeInsetsDirectional.only(end: 8),
                        minimumSize: const Size(48, _rowHeight),
                        alignment: AlignmentDirectional.centerStart,
                      ),
                      // 계통 이름의 「~」 뒤에서 줄을 바꿀 수 있게 한다. 영어 이름은 그 자리 말고는 끊을 곳이 없어 「Hamayoshid/a」처럼 낱말 가운데서 끊겼다 (기기 순회 2026-11-26).
                      // 이름은 계통 칩과 같은 규칙이다(본선은 「본선 →」)
                      child: NoWidowText(t.joinsTo(
                          name: routeLabel(context, ref.watch(networkProvider), ref.watch(nameBookProvider).routes, other)
                              .replaceAllMapped(RegExp('[~～〜]'), (m) => '${m[0]}\u200B'))),
                    ),
                  ),
              ],
            )),
          ),
          if (stop.kmCum != null)
            Container(
              constraints: const BoxConstraints(minHeight: _rowHeight),
              alignment: AlignmentDirectional.centerEnd,
              padding: const EdgeInsets.only(left: 8, right: 16),
              child: Text(
                // 営業キロ를 몰라 추정한 역은 숫자 뒤에 `?` (54.1?, DESIGN §4.5)
                '${stop.kmCum!.toStringAsFixed(1)}${stop.kmEstimated ? '?' : ''}',
                style: text.labelSmall?.copyWith(color: tokens.textMuted, fontFeatures: tabularFigures),
              ),
            ),
        ],
      ),
    );
  }
}

Color _stemColor(DiagramSection section, AppTokens tokens) => section.ridden
    ? tokens.lineRidden
    : (section.gone ? tokens.lineClosedUnridden : tokens.lineUnridden);

double _stemWidth(DiagramSection section) => section.ridden ? 6 : 4;

/// 역 사이 한 칸. 누르면 탑승과 미승이 바뀐다.
class _SectionRow extends StatelessWidget {
  const _SectionRow({
    super.key,
    required this.section,
    this.note,
    required this.from,
    required this.to,
    required this.picked,
    required this.onTap,
  });

  final DiagramSection section;

  /// 폐지·운휴 구간이 여기서 시작하면 그 글이다 (DESIGN §8).
  final String? note;
  final String from;
  final String to;
  final bool picked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.t.lineDetail;
    final text = Theme.of(context).textTheme;
    final tokens = context.tokens;
    return Semantics(
      button: section.editable,
      label: section.ridden ? t.sectionRidden(from: from, to: to) : t.sectionOpen(from: from, to: to),
      child: InkWell(
        key: ValueKey('line-section-${section.from}-${section.to}'),
        onTap: section.editable ? onTap : null,
        child: ColoredBox(
          color: picked ? tokens.lineRiddenSoft : Colors.transparent,
          // 글이 길면(영어·큰 글자) 줄을 늘려 두 줄로 쓴다. 줄기는 줄 높이를 따라간다 (세 언어 전수 점검 2026-11-12)
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: lineStemColumn,
                    child: Center(
                      child: Container(width: _stemWidth(section), color: _stemColor(section, tokens)),
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: NoWidowText(
                          [
                            '${kmLabel(section.meters)} km',
                            ?note,
                          ].join(' · '),
                          style: text.labelSmall?.copyWith(
                            color: tokens.textMuted,
                            fontFeatures: tabularFigures,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
