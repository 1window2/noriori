import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/session_providers.dart';
import '../../../app/shown_name.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/confirm_delete.dart';
import '../../../app/widgets/guarded_write.dart';
import '../../../app/widgets/load_error.dart';
import '../../../app/widgets/undo_snack.dart';
import '../../../i18n/strings.g.dart';
import '../controller/line_look.dart';
import '../controller/record_list_controller.dart';
import 'line_mark.dart';
import 'session_lines.dart' show closedNote;
import '../../../app/widgets/nav_tile.dart';
import '../../../app/widgets/notice_snack.dart';
import '../../../app/widgets/text_rules.dart';
import 'record_layout.dart';
import 'station_actions.dart';
import 'station_visits.dart';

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
                onPressed: () => openLine(context, marker.lineId, onLeave: () => Navigator.pop(context)),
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
  const LineSheet({super.key, required this.lineIds});

  final List<String> lineIds;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final book = ref.watch(nameBookProvider);
    final scores = ref.watch(scoreTableProvider(const BasisCurrent())).value?.byLine;
    void leave() => Navigator.pop(context);
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(vertical: 16),
        children: [
          for (final lineId in lineIds)
            ListTile(
              minLeadingWidth: LineMarkSlot.width,
              horizontalTitleGap: 12,
              leading: () {
                final look = ref.watch(lineLookProvider(lineId));
                return LineMarkSlot.of(look.mark, look.hue);
              }(),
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
                onPressed: () => openLine(context, lineId, onLeave: leave),
              ),
              onTap: () => recordLine(context, ref, lineId: lineId, onLeave: leave),
            ),
        ],
      ),
    );
  }
}

/// 겹친 노선 고르기 (DESIGN §7.4). 화면을 바꾸지 않고 누른 자리 근처에 작은 카드를 띄운다.
Future<void> showLinePicker(
  BuildContext context, {
  required Offset at,
  required List<TappedLine> lines,
}) {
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
        // 카드가 떠 있는 동안 이름이 늦게 읽히거나 언어가 바뀌어도 따라간다
        names: ref.watch(nameBookProvider).lines,
        looks: {for (final line in lines) line.lineId: ref.watch(lineLookProvider(line.lineId))},
        onPick: (lineId) => recordLine(context, ref, lineId: lineId, onLeave: () => Navigator.pop(context)),
        onInfo: (lineId) => openLine(context, lineId, onLeave: () => Navigator.pop(context)),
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
    this.looks = const {},
    required this.onPick,
    required this.onInfo,
  });

  /// 누른 자리. 화면 좌표(논리 픽셀)다.
  final Offset at;
  final List<TappedLine> lines;
  final Map<String, String> names;

  /// 노선마다의 기호와 색. 없는 노선은 중립 색 칩이다.
  final Map<String, LineLook> looks;

  /// 줄을 눌렀다. 그 노선의 기록 화면으로 간다.
  final void Function(String lineId) onPick;

  /// 줄 끝의 정보 단추. 노선 상세로 간다.
  final void Function(String lineId) onInfo;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final t = context.t.mapSheet;
    return NoticeInset(
      builder: (context, inset) => CustomSingleChildLayout(
        delegate: _PickerLayout(at: at, padding: MediaQuery.paddingOf(context), notice: inset),
        child: Semantics(
          scopesRoute: true,
          namesRoute: true,
          explicitChildNodes: true,
          label: t.pickerLabel,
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
                    for (final line in lines)
                      _PickerRow(
                        name: nameIn(names, line.lineId),
                        look: looks[line.lineId],
                        note: switch (line.kind) {
                          TappedLineKind.current => null,
                          TappedLineKind.partlyClosed => t.partlyClosed,
                          TappedLineKind.closed => t.closed,
                        },
                        color: line.kind == TappedLineKind.current ? tokens.text : tokens.textMuted,
                        infoColor: line.kind == TappedLineKind.current ? tokens.textMuted : tokens.textClosed,
                        style: text.bodyLarge,
                        noteStyle: text.bodySmall,
                        onTap: () => onPick(line.lineId),
                        onInfo: () => onInfo(line.lineId),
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

class _PickerRow extends StatelessWidget {
  const _PickerRow({
    required this.name,
    required this.look,
    required this.note,
    required this.color,
    required this.infoColor,
    required this.style,
    required this.noteStyle,
    required this.onTap,
    required this.onInfo,
  });

  final String name;
  final LineLook? look;
  final String? note;
  final Color color;
  final Color infoColor;
  final TextStyle? style;
  final TextStyle? noteStyle;
  final VoidCallback onTap;
  final VoidCallback onInfo;

  /// 카드 안 글자의 왼쪽 여백.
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
                LineMarkSlot.of(look?.mark, look?.hue),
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

  Future<void> _delete(BuildContext context, WidgetRef ref, VisitSummary visit) async {
    final t = context.t.lineDetail;
    final messenger = ScaffoldMessenger.of(context);
    final commands = ref.read(recordCommandsProvider);
    if (!await confirmDelete(context, title: context.t.confirmDelete.visit, lines: [
      '${visit.label} · ${visitDateText(context, visit)}',
      context.t.deleted.keep(days: restoreDays),
    ])) {
      return;
    }
    if (!context.mounted) return;
    Change? change;
    await guardWrite(messenger, () async => change = await commands.deleteVisit(visit.visitId), failed: context.t.confirmDelete.failed);
    final done = change;
    if (done == null) return;
    showUndoSnack(
      messenger,
      message: t.visitRemoved,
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
              onTap: () => openStation(context, ref, visit.node),
              subtitle: Text(visitDateText(context, visit)),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: context.t.record.visitEdit(name: visit.label),
                    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                    icon: Icon(Icons.edit_calendar_outlined, color: context.tokens.textMuted),
                    onPressed: () => editVisitDate(context, ref, visit),
                  ),
                  IconButton(
                    tooltip: context.t.record.visitDelete(name: visit.label),
                    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                    icon: Icon(Icons.delete_outline, color: context.tokens.textMuted),
                    onPressed: () => _delete(context, ref, visit),
                  ),
                ],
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
