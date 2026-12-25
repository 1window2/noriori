import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderProxyBox;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/date_text.dart';
import '../../../app/session_providers.dart';
import '../../../app/shown_name.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/confirm_delete.dart';
import '../../../app/widgets/guarded_write.dart';
import '../../../app/widgets/load_error.dart';
import '../../../app/widgets/pills.dart';
import '../../../app/widgets/undo_snack.dart';
import '../../../i18n/strings.g.dart';
import '../controller/hub_visit_controller.dart';
import '../controller/record_list_controller.dart';
import '../controller/record_session_controller.dart';
import '../controller/ride_query_controller.dart' show rideRolesAtStationProvider, ridesLocation;
import 'session_date.dart';
import 'session_lines.dart' show closedNote;
import '../../../app/widgets/nav_tile.dart';
import '../../../app/widgets/notice_snack.dart';
import '../../../app/widgets/tap_semantics.dart';
import '../../../app/widgets/text_rules.dart';
import 'record_layout.dart';

/// 시트를 닫고 그 노선의 역 선택기를 연다. 줄을 읽지 못하면 열지 않고 알린다.
Future<void> _record(
  BuildContext context,
  WidgetRef ref, {
  required String lineId,
  String? routeId,
  String? fromNode,
  bool dateUnknown = false,
}) async {
  final router = GoRouter.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final failed = context.t.app.loadFailed;
  final session = ref.read(recordSessionProvider.notifier);
  Navigator.pop(context);
  final opened = await guardWrite(
    messenger,
    () => session.open(lineId: lineId, routeId: routeId, fromNode: fromNode, dateUnknown: dateUnknown),
    failed: failed,
  );
  if (opened) await router.push('/record/session?back=1');
}

/// 시트를 닫고 노선 상세로 간다.
void _showLine(BuildContext context, String lineId) {
  final router = GoRouter.of(context);
  Navigator.pop(context);
  router.push('/line/$lineId');
}

/// 「승하차 기록으로 표시된 역」 안내와 그 역을 지난 기록으로 가는 「기록 보기」 (DESIGN §8.2).
/// 갈 곳을 알리는 안내라 떠 있는 시트·카드를 먼저 닫는다(시트·카드는 탭 안의 내비게이터에 뜬다). 라우터가 없는 자리(시험 화면)에서는 안내만 띄운다.
void showVisitByRide(BuildContext context, {required String station, String? title}) {
  final router = GoRouter.maybeOf(context);
  final messenger = ScaffoldMessenger.of(context);
  final t = context.t;
  Navigator.of(context).popUntil((route) => route is! PopupRoute);
  showNotice(
    messenger,
    t.lineDetail.visitByRide,
    action: router == null
        ? null
        : SnackBarAction(
            label: t.record.showRides,
            onPressed: () => router.push(ridesLocation(station: station, title: title)),
          ),
  );
}

/// 방문 토글을 저장 중인 역·환승역. 시트·카드가 열린 채라 저장이 끝나기 전에 또 누를 수 있는데,
/// 그때의 화면 상태는 아직 옛것이라 같은 방문을 두 번 남기게 된다. 끝날 때까지 거듭 누름을 무시한다.
final _visitsInFlight = <String, Completer<void>>{};

/// 저장하지 못하면 알린다.
Future<void> _guardVisit(ScaffoldMessengerState messenger, String key, Future<void> Function() save) async {
  if (_visitsInFlight.containsKey(key)) return;
  final done = _visitsInFlight[key] = Completer<void>();
  await guardWrite(messenger, save);
  _visitsInFlight.remove(key);
  done.complete();
}

/// 되돌릴 수 있는 방문 끄기 하나. 알림이 떠 있는 동안만 산다.
final class _VisitOff {
  _VisitOff(this.change, this.tone);

  final Change change;

  /// 끈 갈래. null이면 역 전체 스위치다.
  final RailTone? tone;

  /// 알림이 뜬 채 같은 스위치를 다시 켜서 생긴 방문. 되돌리면 옛 방문과 겹치므로 함께 지운다.
  final again = <VisitId>[];
}

final _visitOffs = <String, _VisitOff>{};

/// 방문 스위치를 저장한다. 끈 방문은 되돌리기를 띄우고, 켤 때는 띄우지 않는다 (DESIGN §8.2).
///
/// 시트·카드는 연 채 저장하고, 닫거나 다른 역을 연 뒤에도 되돌릴 수 있게 필요한 것은 먼저 다 읽어 둔다.
Future<void> _saveVisits(
  BuildContext context,
  WidgetRef ref,
  String key, {
  required bool on,
  RailTone? tone,
  required Future<Change?> Function(RecordCommands commands) save,
}) {
  final messenger = ScaffoldMessenger.of(context);
  final t = context.t.lineDetail;
  final commands = ref.read(recordCommandsProvider);
  final before = _visitOffs[key];
  return _guardVisit(messenger, key, () async {
    final change = await save(commands);
    if (change == null) return;
    if (on) {
      if (before != null && before.tone == tone) before.again.addAll([for (final visit in change.after.whereType<Visit>()) visit.visitId]);
      return;
    }
    if (!messenger.mounted) return;
    final off = _visitOffs[key] = _VisitOff(change, tone);
    final snack = showUndoSnack(
      messenger,
      message: t.visitRemoved,
      undoLabel: t.undo,
      onUndo: () => _undoVisits(messenger, commands, key, off),
    );
    unawaited(snack.closed.then((_) {
      if (identical(_visitOffs[key], off)) _visitOffs.remove(key);
    }));
  });
}

/// 끈 방문을 되살린다. 같은 역의 저장이 끝나기를 기다린 뒤 한 변경으로 쓴다.
Future<void> _undoVisits(ScaffoldMessengerState messenger, RecordCommands commands, String key, _VisitOff off) async {
  for (var saving = _visitsInFlight[key]; saving != null; saving = _visitsInFlight[key]) {
    await saving.future;
  }
  await _guardVisit(messenger, key, () => commands.undoVisits(off.change, again: off.again));
}

/// 「이 역을 지난 기록 · n건」 (DESIGN §7.5). 역 시트·노선 시트·노선 고르기 카드가 함께 쓴다.
///
/// [station]의 역 묶음·환승역 전체를 지난 기록을 세고, 탄 기록과 예정 기록을 나눠 적는다(「… n건 · +예정 m」, DESIGN §5.5).
/// 0건이면 아무것도 그리지 않는다. 누르면 떠 있는 시트·카드를 닫고 그 역의 기록 목록(`/rides?station=`)으로 간다.
class StationRidesTile extends ConsumerWidget {
  const StationRidesTile({super.key, required this.station, required this.title, this.dense = false});

  /// 노드 ID나 환승역 ID(`sh_` + 노드 ID).
  final String station;

  /// 기록 목록의 앱 바 제목(역 이름).
  final String title;

  /// 노선 고르기 카드 안이다. 줄을 조이고 위에 구분선을 그어 노선 줄과 가른다.
  final bool dense;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rideIds = ref.watch(rideRolesAtStationProvider(station)).value?.keys.toSet() ?? const <RideId>{};
    if (rideIds.isEmpty) return const SizedBox.shrink();
    final plannedIds = rideIds.intersection(ref.watch(plannedRideIdsProvider));
    final tile = ListTile(
      dense: dense,
      title: Text([
        context.t.record.stationRides(n: rideIds.length - plannedIds.length),
        if (plannedIds.isNotEmpty) context.t.planned.plus(n: plannedIds.length),
      ].join(' · ')),
      trailing: const Icon(Icons.chevron_right),
      onTap: () {
        final router = GoRouter.of(context);
        Navigator.pop(context);
        router.push(ridesLocation(station: station, title: title));
      },
    );
    if (!dense) return tile;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [const Divider(height: 1), tile],
    );
  }
}

/// 지도에서 역을 눌렀을 때의 시트. 노선을 고르거나 방문을 남긴다.
class StationSheet extends ConsumerWidget {
  const StationSheet({super.key, required this.node, required this.name});

  final String node;
  final String name;

  /// 시트는 열어 둔 채 저장한다. 스위치가 곧 바뀌고 지도 점도 그 자리에서 갱신된다. 끄면 날짜까지 지워지므로 되돌리기를
  /// 띄운다 (DESIGN §8.2). 저장이 끝나기 전의 거듭 누름은 무시한다.
  Future<void> _toggleVisit(BuildContext context, WidgetRef ref, List<VisitSummary> visits) {
    if (_visitsInFlight.containsKey(node)) return Future.value();
    final deviceId = ref.read(deviceIdProvider.future);
    return _saveVisits(
      context,
      ref,
      node,
      on: visits.isEmpty,
      save: (commands) => visits.isEmpty
          ? commands.addVisitNow(node: node, label: name, deviceId: deviceId)
          : commands.deleteVisits(visits.map((visit) => visit.visitId)),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.mapSheet;
    final network = ref.watch(networkProvider);
    final book = ref.watch(nameBookProvider);
    final text = Theme.of(context).textTheme;
    // 묶음의 다른 node로 남긴 방문도 같은 역이다 (DESIGN §2.8 B)
    final visits = [
      for (final visit in ref.watch(visitsProvider).value ?? const <VisitSummary>[])
        if (network.sameStation(visit.node, node)) visit,
    ];
    final alighted = (ref.watch(alightedNodesProvider).value ?? const <String>{})
        .any((other) => network.sameStation(other, node));
    // 노선은 오늘 상태로 줄 세운다: 서는 노선·운휴 → 지금 안 서는 노선 → 폐선. 뒤의 둘은 흐리게 적고 날짜 모름으로 연다
    // (DESIGN §5.4 「그날 원칙」)
    final lines = stationLinesOn(network, node, DateSpan.parse(ref.watch(todayProvider)));
    final state = context.t.session.state;
    final closed = context.tokens.textClosed;
    return _NoticeAwareSheet(
      builder: (context, keep) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(vertical: 16),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(name, style: text.titleLarge),
          ),
          for (final line in lines)
            () {
              final dim = line.kind == StationLineKind.notHere || line.kind == StationLineKind.closed;
              final note = switch (line.kind) {
                StationLineKind.stops => null,
                StationLineKind.suspended => line.offSeason ? state.offSeason : state.suspended,
                StationLineKind.notHere => context.t.search.stationIdleNow,
                StationLineKind.closed => t.closed,
              };
              return ListTile(
                title: NamesText(nameIn(book.lines, line.lineId), style: dim ? TextStyle(color: closed) : null),
                subtitle: note == null ? null : NamesText(note, style: dim ? TextStyle(color: closed) : null),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _record(
                  context,
                  ref,
                  lineId: line.lineId,
                  routeId: line.routeId,
                  fromNode: node,
                  dateUnknown: dim,
                ),
              );
            }(),
          StationRidesTile(station: node, title: name),
          SwitchListTile(
            key: keep,
            title: Text(t.visited),
            subtitle: NoticeText(t.visitedHint),
            value: visits.isNotEmpty || alighted,
            onChanged: (_) {
              if (visits.isNotEmpty || !alighted) return unawaited(_toggleVisit(context, ref, visits));
              showVisitByRide(context, station: node, title: name);
            },
          ),
        ],
      ),
    );
  }
}

/// 맨 아래에 방문 스위치가 있는 시트의 틀. 알림(되돌리기)은 시트 아래 끝에 겹쳐 뜨므로 그 높이만큼 시트를 키워 스위치를 가리지
/// 않는다. 시트가 이미 화면을 채웠으면 목록이 줄고, `keep`을 단 스위치가 보이게 민다.
class _NoticeAwareSheet extends StatelessWidget {
  const _NoticeAwareSheet({required this.builder});

  final Widget Function(BuildContext context, Key keep) builder;

  @override
  Widget build(BuildContext context) => SafeArea(
        child: NoticeInset(
          builder: (context, inset, keep) => Padding(padding: EdgeInsets.only(bottom: inset), child: builder(context, keep)),
        ),
      );
}

/// 위치 미확인 표식의 시트 (DESIGN §7.3).
class MarkerSheet extends ConsumerWidget {
  const MarkerSheet({super.key, required this.marker});

  final MapMarker marker;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.mapSheet;
    final text = Theme.of(context).textTheme;
    final facts = ref.watch(markerFactsProvider(marker)).value;
    final names = facts?.$1 ?? const <String, String>{};
    final year = marker.abolished?.substring(0, 4);
    final line = nameIn(ref.watch(nameBookProvider).lines, marker.lineId);
    // 끝 역의 km가 추정값이면 구간 길이도 보이지 않는다 (DESIGN §4.5)
    final network = ref.watch(networkProvider);
    final estimated = network.kmEstimatedBetween(marker.lineId, marker.anchorNode, marker.toNode);
    return SafeArea(
      // 가로 화면에서는 시트가 낮아 내용이 다 안 들어간다. 단추까지 굴려 닿게 한다
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Text(t.beyond, style: text.titleLarge),
            NoWidowText(
              [
                line,
                '${names[marker.anchorNode] ?? ''}–${names[marker.toNode] ?? ''}',
                '${marker.km.toStringAsFixed(1)}${estimated ? '?' : ''}\u00a0km',
                if (year != null) closedNote(context, year),
                t.unlocated,
                if (facts != null && facts.$2 > 0) t.rideCount(count: facts.$2),
              ].join(' · '),
              style: text.bodyMedium,
            ),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => _showLine(context, marker.lineId),
                child: Text(t.viewSection),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 지도에서 선로를 눌렀을 때의 시트. 그 구간을 지나는 노선과 완주율을 보여 준다.
class LineSheet extends ConsumerWidget {
  const LineSheet({super.key, required this.lineIds, this.hub, this.station, this.stationName});

  final List<String> lineIds;

  /// 환승역 통합 노드를 눌러 연 시트면 그 환승역 ID. 아래에 「이 역에 가 봤음」을 단다.
  final String? hub;

  /// 역(승강장 노드·통합 노드)을 눌러 연 시트면 그 노드. 노선 줄 아래에 「이 역을 지난 기록」([StationRidesTile])을 단다.
  final String? station;

  /// [station]의 역 이름. 기록 목록의 제목이다.
  final String? stationName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final book = ref.watch(nameBookProvider);
    final scores = ref.watch(scoreTableProvider(const BasisCurrent())).value?.byLine;
    return _NoticeAwareSheet(
      builder: (context, keep) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(vertical: 16),
        children: [
          for (final lineId in lineIds)
            ListTile(
              title: Text(nameIn(book.lines, lineId)),
              subtitle: scores?[lineId] == null
                  ? null
                  : NoWidowText(
                      '${kmLabel(scores![lineId]!.numMeters)} / '
                      '${kmLabel(scores[lineId]!.denMeters)} km · ${percentLabel(scores[lineId]!)}',
                    ),
              trailing: IconButton(
                tooltip: context.t.mapSheet.lineInfo(line: nameIn(book.lines, lineId)),
                icon: const Icon(Icons.info_outline),
                onPressed: () => _showLine(context, lineId),
              ),
              onTap: () => _record(context, ref, lineId: lineId),
            ),
          if (station case final station?) StationRidesTile(station: station, title: nameOr(stationName, station)),
          if (hub case final hub?) HubVisitPanel(key: keep, hub: hub),
        ],
      ),
    );
  }
}

/// 겹친 노선 고르기 (DESIGN §7.4). 화면을 바꾸지 않고 누른 자리 근처에 작은 카드를 띄운다.
Future<void> showLinePicker(
  BuildContext context,
  WidgetRef ref, {
  required Offset at,
  required List<TappedLine> lines,
  String? title,
  String? hub,
  String? station,
  String? stationName,
}) {
  final names = ref.read(nameBookProvider).lines;
  return showGeneralDialog<void>(
    context: context,
    // 시트처럼 탭 안에 띄운다. 맨 위 내비게이터에 띄우면 셸의 알림(되돌리기)이 카드의 막 아래에 깔려 눌리지 않는다
    useRootNavigator: false,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 150),
    transitionBuilder: (context, animation, _, child) => FadeTransition(opacity: animation, child: child),
    pageBuilder: (context, _, _) => Consumer(
      builder: (context, ref, _) => LinePicker(
        at: at,
        lines: lines,
        names: names,
        title: title,
        onPick: (lineId) => _record(context, ref, lineId: lineId),
        onInfo: (lineId) => _showLine(context, lineId),
        // 역을 눌러 연 카드면 「이 역을 지난 기록」, 환승역 통합 노드면 그 아래에 「이 역에 가 봤음」을 단다
        footer: station == null && hub == null
            ? null
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (station != null) StationRidesTile(station: station, title: nameOr(stationName, station), dense: true),
                  if (hub != null) HubVisitPanel(hub: hub),
                ],
              ),
      ),
    ),
  );
}

/// 겹친 노선 팝업의 카드. 현행, 일부 폐지, 전체 폐선 순으로 받은 줄을 그대로 그린다.
class LinePicker extends StatelessWidget {
  const LinePicker({
    super.key,
    required this.at,
    required this.lines,
    required this.names,
    required this.onPick,
    required this.onInfo,
    this.title,
    this.footer,
  });

  /// 누른 자리. 화면 좌표(논리 픽셀)다.
  final Offset at;
  final List<TappedLine> lines;
  final Map<String, String> names;

  /// 줄을 눌렀다. 그 노선의 기록 화면으로 간다.
  final void Function(String lineId) onPick;

  /// 줄 끝의 정보 단추. 노선 상세로 간다.
  final void Function(String lineId) onInfo;

  /// 환승역 통합 노드를 눌러 연 팝업의 역 이름. 맨 위 한 줄로 단다(노선 수는 목록이 보여 주므로 적지 않는다)
  final String? title;

  /// 목록 아래에 다는 것. 역을 눌러 열었으면 「이 역을 지난 기록」([StationRidesTile]),
  /// 환승역 통합 노드면 그 아래에 「이 역에 가 봤음」([HubVisitPanel])이다.
  /// 카드 폭은 노선 목록이 정하고 이것은 그 폭에 맞춘다.
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final t = context.t.mapSheet;
    return NoticeInset(
      builder: (context, inset, keep) => CustomSingleChildLayout(
        delegate: _PickerLayout(at: at, padding: MediaQuery.paddingOf(context), notice: inset),
        child: Semantics(
          scopesRoute: true,
          namesRoute: true,
          explicitChildNodes: true,
          label: switch (title) {
            final station? => t.stationPickerLabel(station: station),
            null => t.pickerLabel,
          },
          child: Material(
            color: tokens.paper,
            surfaceTintColor: Colors.transparent,
            elevation: 6,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: tokens.hairline),
            ),
            clipBehavior: Clip.antiAlias,
            child: IntrinsicWidth(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (title case final station?)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(_PickerRow.inset, 8, _PickerRow.inset, 4),
                        child: ExcludeSemantics(
                          child: Text(station, style: text.titleSmall?.copyWith(color: tokens.text)),
                        ),
                      ),
                    for (final line in lines)
                      _PickerRow(
                        name: nameIn(names, line.lineId),
                        note: switch (line.kind) {
                          TappedLineKind.current => null,
                          TappedLineKind.partlyClosed => t.partlyClosed,
                          TappedLineKind.closed => t.closed,
                        },
                        color: line.kind == TappedLineKind.current ? tokens.text : tokens.textClosed,
                        infoColor: line.kind == TappedLineKind.current ? tokens.textMuted : tokens.textClosed,
                        style: text.bodyLarge,
                        noteStyle: text.bodySmall,
                        onTap: () => onPick(line.lineId),
                        onInfo: () => onInfo(line.lineId),
                      ),
                    // 아래 줄(이 역을 지난 기록·가 봤음 스위치)의 글자도 노선 줄과 같은 자리에서 시작한다. 앱 기본(24dp)이 아니라 카드 안쪽 여백이다
                    if (footer case final footer?)
                      _NoIntrinsicWidth(
                        child: ListTileTheme.merge(
                          key: keep,
                          contentPadding: const EdgeInsets.symmetric(horizontal: _PickerRow.inset),
                          child: footer,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 크기를 물으면 폭 0이라 답한다. 노선 고르기 카드는 [IntrinsicWidth]로 노선 목록 폭에 맞춰지는데,
/// 아래의 토글과 안내 글이 카드를 넓히지 않고 목록이 정한 폭 안에서 줄을 바꾸게 한다.
class _NoIntrinsicWidth extends SingleChildRenderObjectWidget {
  const _NoIntrinsicWidth({required Widget super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderNoIntrinsicWidth();
}

class _RenderNoIntrinsicWidth extends RenderProxyBox {
  @override
  double computeMinIntrinsicWidth(double height) => 0;

  @override
  double computeMaxIntrinsicWidth(double height) => 0;
}

/// 환승역의 「이 역에 가 봤음」 (DESIGN §5.2·§7.5). 노선 고르기 카드와 노선 시트의 맨 아래에 단다.
///
/// JR과 JR 외가 함께 서는 역은 갈래마다 토글 두 개, 한 갈래만 서거나 폐선만 닿는 역은 스위치 한 줄이다.
/// 승하차한 갈래는 켜진 채 자물쇠를 달고, 누르면 [onLocked]를 부른다(기본은 안내).
class HubVisitPanel extends ConsumerWidget {
  const HubVisitPanel({super.key, required this.hub, this.onLocked});

  /// 환승역 ID(`sh_` + 노드 ID).
  final String hub;

  /// 승하차로 켜진 갈래를 눌렀다. [tone]이 null이면 한 줄 스위치다. 없으면 「기록에서 직접 수정」 안내와
  /// 그 환승역을 지난 기록으로 가는 「기록 보기」를 띄운다.
  final void Function(BuildContext context, RailTone? tone)? onLocked;

  void _locked(BuildContext context, RailTone? tone) {
    if (onLocked case final handler?) return handler(context, tone);
    showVisitByRide(context, station: hub);
  }

  /// 카드(시트)는 열어 둔 채 저장한다. 토글이 곧 바뀌고 지도 점도 그 자리에서 갱신된다. 끄면 날짜까지 지워지므로
  /// 되돌리기를 띄운다 (DESIGN §8.2).
  Future<void> _toggle(BuildContext context, WidgetRef ref, HubVisitState state, RailTone? tone, bool on) {
    final edit = hubVisitToggle(state, tone: tone, on: on);
    if (edit.isEmpty || _visitsInFlight.containsKey(hub)) return Future.value();
    final stationName = ref.read(stationNameProvider);
    final deviceId = ref.read(deviceIdProvider.future);
    return _saveVisits(context, ref, hub, on: on, tone: tone, save: (commands) async {
      final add = edit.add;
      final label = add == null ? null : await stationName(add.node);
      return commands.editVisitsNow(
        remove: [for (final id in edit.remove) VisitId(id)],
        add: add == null ? null : (node: add.node, label: nameOr(label, add.node), tone: add.tone),
        deviceId: deviceId,
      );
    });
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(hubVisitProvider(hub));
    if (state == null) return const SizedBox.shrink();
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final t = context.t.mapSheet;
    Color colorOf(RailTone tone) => tone == RailTone.jr ? tokens.lineRiddenJr : tokens.lineRiddenOther;
    String labelOf(RailTone tone) => tone == RailTone.jr ? context.t.common.jr : context.t.common.nonJr;
    if (!state.split) {
      final tone = state.tones.firstOrNull;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Divider(height: 1),
          SwitchListTile(
            title: Text(t.visited),
            subtitle: NoticeText(t.visitedHint),
            value: state.anyOn,
            activeTrackColor: tone == null ? null : colorOf(tone),
            onChanged: (_) {
              if (state.visits.isNotEmpty) return unawaited(_toggle(context, ref, state, null, false));
              if (state.locked.isEmpty) return unawaited(_toggle(context, ref, state, null, true));
              _locked(context, null);
            },
          ),
        ],
      );
    }
    final order = [RailTone.jr, RailTone.other];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t.visited, style: text.titleSmall?.copyWith(color: tokens.text)),
              const SizedBox(height: 2),
              NoticeText(t.visitedHint, style: text.bodySmall?.copyWith(color: tokens.textMuted)),
              const SizedBox(height: 10),
              Row(
                children: [
                  for (final (i, tone) in order.indexed) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(
                      child: _ToneToggle(
                        label: labelOf(tone),
                        semantics: t.visitedTone(tone: labelOf(tone)),
                        color: colorOf(tone),
                        on: state.isOn(tone),
                        locked: state.locked.contains(tone),
                        onTap: () {
                          if (state.locked.contains(tone)) return _locked(context, tone);
                          unawaited(_toggle(context, ref, state, tone, !state.visitedAs(tone)));
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 갈래 하나의 토글 단추. 켜지면 그 갈래 색의 옅은 바탕·테·꽉 찬 점과 체크(승하차면 자물쇠),
/// 꺼지면 바탕색·얇은 테·빈 원과 흐린 글자다. 가장 좁은 카드(안쪽 188dp, 단추 90dp)에도
/// 「JR」·「JR 외」·「JR以外」·「Non-JR」이 체크와 함께 들어가도록 안쪽을 조인다.
class _ToneToggle extends StatelessWidget {
  const _ToneToggle({
    required this.label,
    required this.semantics,
    required this.color,
    required this.on,
    required this.locked,
    required this.onTap,
  });

  final String label;
  final String semantics;
  final Color color;
  final bool on;
  final bool locked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final style = Theme.of(context).textTheme.bodyMedium?.copyWith(
          fontSize: 13,
          height: 1.2,
          color: on ? tokens.text : tokens.textMuted,
          fontWeight: on ? FontWeight.w700 : FontWeight.w400,
        );
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
      side: BorderSide(color: on ? color : tokens.hairline, width: on ? 1.5 : 1),
    );
    return TapSemantics(
      label: semantics,
      toggled: on,
      enabled: true,
      onTap: onTap,
      child: Material(
        color: on ? color.withValues(alpha: .12) : tokens.surface,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          customBorder: shape,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: on ? color : null,
                      border: Border.all(color: color, width: 1.5),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: SegmentLabel(label, style: style),
                  ),
                  if (on) ...[
                    const SizedBox(width: 3),
                    Icon(locked ? Icons.lock_outline : Icons.check, size: locked ? 13 : 14, color: color),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PickerRow extends StatelessWidget {
  const _PickerRow({
    required this.name,
    required this.note,
    required this.color,
    required this.infoColor,
    required this.style,
    required this.noteStyle,
    required this.onTap,
    required this.onInfo,
  });

  final String name;
  final String? note;
  final Color color;
  final Color infoColor;
  final TextStyle? style;
  final TextStyle? noteStyle;
  final VoidCallback onTap;
  final VoidCallback onInfo;

  /// 카드 안 글자의 왼쪽 여백. 제목·노선 줄·아래 줄이 같은 자리에서 시작한다.
  static const inset = 16.0;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.only(left: inset),
            child: Row(
              spacing: 8,
              children: [
                Expanded(child: NamesText(name, style: style?.copyWith(color: color))),
                if (note case final note?) NamesText(note, style: noteStyle?.copyWith(color: color)),
                IconButton(
                  tooltip: context.t.mapSheet.lineInfo(line: name),
                  constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                  icon: Icon(Icons.info_outline, color: infoColor),
                  onPressed: onInfo,
                ),
              ],
            ),
          ),
        ),
      );
}

/// 카드를 누른 자리 바로 아래에 둔다. 아래가 모자라면 위로 올리고, 화면 가장자리에서 16dp 띄운다.
final class _PickerLayout extends SingleChildLayoutDelegate {
  const _PickerLayout({required this.at, required this.padding, this.notice = 0});

  final Offset at;
  final EdgeInsets padding;

  /// 아래에 떠 있는 알림의 높이. 카드가 겹칠 때만 그 위로 올라가고, 위아래를 바꾸어 뛰지는 않는다.
  final double notice;

  static const _margin = 16.0;
  static const _gap = 12.0;
  static const _minWidth = 220.0;
  static const _maxWidth = 320.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final size = constraints.biggest;
    final width = (size.width - padding.horizontal - _margin * 2).clamp(0.0, _maxWidth).toDouble();
    final height = math.max(0.0, size.height - padding.vertical - notice - _margin * 2);
    return BoxConstraints(minWidth: math.min(_minWidth, width), maxWidth: width, maxHeight: height);
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final left = (at.dx - childSize.width / 2)
        .clamp(padding.left + _margin, math.max(padding.left + _margin, size.width - padding.right - childSize.width - _margin))
        .toDouble();
    final top = padding.top + _margin;
    final bottom = size.height - padding.bottom - _margin - childSize.height;
    final below = at.dy + _gap;
    final above = at.dy - _gap - childSize.height;
    final y = below <= bottom ? below : above >= top ? above : bottom;
    return Offset(left, math.max(top, math.min(y, bottom - notice)));
  }

  @override
  bool shouldRelayout(_PickerLayout old) => old.at != at || old.padding != padding || old.notice != notice;
}

/// 역 방문 목록 (DESIGN §5.2). 기록 탭의 셋째 목록이다.
class VisitListView extends ConsumerWidget {
  const VisitListView({super.key});

  static String _visitDate(BuildContext context, VisitSummary visit) =>
      visit.date == null ? context.t.record.dateUnknown : dateText(context.t, visit.dateInput!);

  Future<void> _delete(BuildContext context, WidgetRef ref, VisitSummary visit) async {
    final t = context.t.lineDetail;
    final messenger = ScaffoldMessenger.of(context);
    final commands = ref.read(recordCommandsProvider);
    if (!await confirmDelete(context, title: context.t.confirmDelete.visit, lines: [
      '${visit.label} · ${_visitDate(context, visit)}',
      context.t.deleted.keep(days: restoreDays),
    ])) {
      return;
    }
    if (!context.mounted) return;
    Change? change;
    await guardWrite(messenger, () async => change = await commands.deleteVisit(visit.visitId));
    final done = change;
    if (done == null) return;
    showUndoSnack(
      messenger,
      message: t.visitRemoved,
      undoLabel: t.undo,
      onUndo: () => commands.undo(done),
    );
  }

  Future<void> _editDate(BuildContext context, WidgetRef ref, VisitSummary visit) async {
    final commands = ref.read(recordCommandsProvider);
    final result = await showDialog<DateAnswer>(
      context: context,
      builder: (context) => SessionDateDialog(current: visit.dateInput, today: ref.read(todayProvider), firstYear: ref.read(floorYearProvider), visit: true),
    );
    if (result == null || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    Change? change;
    await guardWrite(messenger, () async => change = await commands.setVisitDate(visit.visitId, result.value));
    final done = change;
    if (done == null || !context.mounted) return;
    final t = context.t.lineDetail;
    showUndoSnack(
      messenger,
      message: t.visitDated,
      undoLabel: t.undo,
      onUndo: () => commands.undo(done),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visits = ref.watch(visitsProvider);
    final t = context.t.mapSheet;
    return switch (visits) {
      AsyncValue(hasValue: true, value: final list?) when list.isEmpty => Center(child: Text(t.noVisits)),
      // 마지막 줄이 셸의 「+」 단추에 가리지 않게 아래를 띄운다. 기록 탭의 다른 세 목록과 같다
      AsyncValue(hasValue: true, value: final list?) => ListView.separated(
          padding: const EdgeInsets.only(bottom: fabClearance),
          itemCount: list.length,
          separatorBuilder: (context, index) => const Divider(height: 1),
          itemBuilder: (context, index) {
            final visit = list[index];
            // 밀어서 지우기 대신 줄 끝의 휴지통(48dp)이다. 탑승 기록 목록과 같다 (DESIGN §8.2)
            return ListTile(
              key: ValueKey(visit.visitId),
              // 다른 세 목록과 같은 선이다. 오른쪽은 아이콘 단추의 안쪽 여백(12)만큼 덜 띄워 아이콘 끝이 맞는다
              contentPadding: const EdgeInsets.only(left: pageGutter, right: pageGutter - 12),
              title: switch (visit.tone) {
                null => Text(visit.label),
                final tone => Row(
                    children: [
                      Flexible(child: Text(visit.label, overflow: TextOverflow.ellipsis)),
                      const SizedBox(width: 8),
                      _ToneTag(tone: tone),
                    ],
                  ),
              },
              onTap: () => _editDate(context, ref, visit),
              subtitle: Text(_visitDate(context, visit)),
              trailing: IconButton(
                tooltip: context.t.record.visitDelete(name: visit.label),
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                icon: Icon(Icons.delete_outline, color: context.tokens.textMuted),
                onPressed: () => _delete(context, ref, visit),
              ),
            );
          },
        ),
      AsyncValue(hasError: true, :final error) => LoadError(error, onRetry: () => ref.invalidate(visitsProvider)),
      _ => const Center(child: CircularProgressIndicator()),
    };
  }
}

/// 방문 목록에서 갈래를 고른 방문의 짧은 꼬리표(JR·JR 외).
class _ToneTag extends StatelessWidget {
  const _ToneTag({required this.tone});

  final RailTone tone;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final color = tone == RailTone.jr ? tokens.lineRiddenJr : tokens.lineRiddenOther;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color),
      ),
      child: Text(
        tone == RailTone.jr ? context.t.common.jr : context.t.common.nonJr,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color),
        maxLines: 1,
      ),
    );
  }
}
