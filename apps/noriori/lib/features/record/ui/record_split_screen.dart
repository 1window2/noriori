import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/log.dart';
import '../../../app/session_providers.dart';
import '../../../app/shown_name.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/app_bar_title.dart';
import '../../../app/widgets/notice_snack.dart';
import '../../../app/widgets/pills.dart';
import '../../../app/widgets/tap_semantics.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../app/widgets/undo_snack.dart';
import '../../../i18n/strings.g.dart';
import '../controller/record_list_controller.dart';
import '../controller/train_catalog.dart';
import 'line_stem.dart';
import 'session_body.dart';

/// 기록 나누기 (DESIGN §8.2 기록 나누기, ARCHITECTURE §3.4 `splitRide`).
///
/// 저장된 기록의 경로를 세로 노선도 한 줄로 보이고, 안쪽 역을 눌러 끊는 자리를 고른다. 「노선 경계」·「환승한 역」 칩은
/// 그 자리를 한 번에 고른다. 나누면 원래 기록과 조각을 한 변경으로 쓰고 `true`를 돌려주며 닫는다(부른 기록 수정도 닫는다).
/// 확인 대화상자는 없고 되돌리기 알림을 띄운다.
class RecordSplitScreen extends ConsumerStatefulWidget {
  const RecordSplitScreen({super.key, required this.ride});

  final Ride ride;

  @override
  ConsumerState<RecordSplitScreen> createState() => _RecordSplitScreenState();
}

class _RecordSplitScreenState extends ConsumerState<RecordSplitScreen> {
  late final Network _network = ref.read(networkProvider);
  late final SplitCandidates _candidates = splittableStops(widget.ride, _network);

  /// 고른 끊는 자리([SplitStop.index]).
  final _cuts = <int>{};

  /// 나눈 역에서 내렸는가. 원래 기록이 두 끝 모두 통과(노리츠부시 가져오기 등)면 꺼 두고 시작한다.
  late bool _alight = widget.ride.fromAlighted || widget.ride.toAlighted;
  bool _saving = false;

  ({Set<int> cuts, bool alight, SplitPreview preview})? _previewCache;

  /// 탑승일(범위면 첫날). 날짜를 모르면 null.
  String? get _day => _network.rideDayOf(widget.ride.dateInput);

  /// 탑승일의 역 이름. 읽기 전에는 저장된 이름표나 빈 글이다.
  String _nameOf(Map<String, String> names, String node) {
    final legs = widget.ride.legs;
    if (node == legs.first.fromNode.value) return names[node] ?? legs.first.shownFrom;
    if (node == legs.last.toNode.value) return names[node] ?? legs.last.shownTo;
    return nameIn(names, node);
  }

  SplitPreview get _preview {
    final cached = _previewCache;
    if (cached != null && cached.alight == _alight && cached.cuts.length == _cuts.length && cached.cuts.containsAll(_cuts)) {
      return cached.preview;
    }
    final preview = _cuts.isEmpty
        ? const SplitPreview()
        : previewSplit(widget.ride, _network, cutAt: _cuts, alightAtCuts: _alight);
    _previewCache = (cuts: {..._cuts}, alight: _alight, preview: preview);
    return preview;
  }

  /// 나누면 떨어지는 열차의 말. 떨어지지 않으면 null이다.
  String? _trainOff(BuildContext context, {required bool drops}) {
    final id = widget.ride.namedTrainId;
    if (!drops || id == null) return null;
    final card = ref.read(trainCatalogProvider).value?[_network.resolveId(id.value).id];
    return context.t.train.labelOff(name: card?.name ?? context.t.train.kind);
  }

  /// 칩 하나가 고르는 자리들. 끊을 수 있는 자리만이다.
  void _toggleAll(Iterable<SplitStop> stops) {
    final at = {for (final stop in stops) if (stop.canCut) stop.index};
    if (at.isEmpty) return;
    setState(() => _cuts.containsAll(at) ? _cuts.removeAll(at) : _cuts.addAll(at));
  }

  void _toggle(SplitStop stop) {
    if (!stop.canCut) {
      showNotice(ScaffoldMessenger.of(context), _why(stop.block!), noWidow: true);
      return;
    }
    setState(() => _cuts.contains(stop.index) ? _cuts.remove(stop.index) : _cuts.add(stop.index));
  }

  String _why(CutBlock block) {
    final t = context.t.split;
    return switch (block) {
      CutBlock.noStop => t.whyNoStop,
      CutBlock.changesPath || CutBlock.hiddenNode => t.whyChangesPath,
    };
  }

  Future<void> _apply() async {
    final t = context.t;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() => _saving = true);
    try {
      final ride = widget.ride;
      final day = _day;
      final commands = ref.read(recordCommandsProvider);
      final names = await ref.read(rideNodeNamesProvider(ride).future);
      final kin = await commands.cutKin(ride);
      if (!mounted) return;
      final book = ref.read(nameBookOnProvider(day));
      final now = ref.read(nowProvider)();
      var next = 0;
      // 나눈 조각은 원래 기록 뒤로 차례대로 새 ID를 받는다(시각을 1ms씩 늘린 UUIDv7)
      final outcome = splitRide(
        ride,
        _network,
        cutAt: _cuts,
        alightAtCuts: _alight,
        nameOf: (node) => nameIn(names, node),
        lineNameOf: (line) => nameIn(book.lines, line),
        newId: () => newUuid(now + ++next),
        now: now,
        kin: kin,
      );
      if (outcome is! CutDone) {
        showNotice(messenger, outcome is CutBlocked ? _why(outcome.reason) : t.split.failed, noWidow: true);
        if (mounted) setState(() => _saving = false);
        return;
      }
      final off = mounted ? _trainOff(context, drops: ride.namedTrainId != null && outcome.after.any((piece) => piece.namedTrainId == null)) : null;
      final change = await commands.split(outcome);
      navigator.pop(true);
      showUndoSnack(
        messenger,
        message: [t.split.done(n: outcome.after.length), ?off].join(' · '),
        undoLabel: t.record.undo,
        onUndo: () => commands.undo(change),
      );
    } on Object catch (error) {
      logFailure('기록 나누기 실패', error);
      showNotice(messenger, t.split.failed);
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t.split;
    final text = Theme.of(context).textTheme;
    final tokens = context.tokens;
    final ride = widget.ride;
    final names = ref.watch(rideNodeNamesProvider(ride)).value ?? const <String, String>{};
    String nameOf(String node) => _nameOf(names, node);
    final stops = _candidates.stops;
    if (ride.namedTrainId != null) ref.watch(trainCatalogProvider);
    final preview = _preview;
    final boundaries = [for (final stop in stops) if (stop.isLineBoundary && stop.canCut) stop];
    final transfers = [for (final stop in stops) if (stop.isTransfer && stop.canCut) stop];
    bool all(List<SplitStop> group) => group.isNotEmpty && group.every((stop) => _cuts.contains(stop.index));
    final hidden = _candidates.hiddenLineBoundaries;
    final count = _cuts.length + 1;
    String km(int meters, {bool estimated = false}) => context.t.record.km(km: kmLabelOf(meters, estimated: estimated));
    final first = ride.legs.first, last = ride.legs.last;
    // 줄: 출발역, 안쪽 역, 도착역. 끝 역은 누를 수 없다
    final rows = <_Row>[
      _Row(node: first.fromNode.value, meters: 0, end: true),
      for (final stop in stops) _Row(node: stop.node, meters: stop.meters, stop: stop),
      _Row(node: last.toNode.value, meters: _candidates.meters, end: true),
    ];
    // 나누는 사이에는 뒤로 가기를 받지 않는다. 끝나면 스스로 닫히므로 그사이 닫으면 아래의 기록 수정까지 닫힌다
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
      appBar: AppBar(title: AppBarTitle(t.title)),
      body: SessionBody(
        chrome: [
          // 미리 보기: 조각 수와 조각마다 「출발 → 도착 · km」. 끊는 자리를 고를 때마다 자라면 아래 역 줄이 밀려 잘못 누르므로
          // 높이를 못 박고 넘치면 그 안에서 굴린다. 마지막 줄이 반쯤 걸쳐 더 있음을 알린다
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
            child: SizedBox(
              height: MediaQuery.textScalerOf(context).scale(96),
              child: SingleChildScrollView(
                child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                if (_cuts.isEmpty) ...[
                  NoticeText(t.pickHint, style: text.titleSmall),
                  NoWidowText(
                    '${nameOf(first.fromNode.value)} → ${nameOf(last.toNode.value)} · ${km(_candidates.meters)}',
                    style: text.bodyMedium?.copyWith(fontFeatures: tabularFigures),
                  ),
                ] else ...[
                  Text(t.pieces(n: count), style: text.titleSmall),
                  if (preview.block case final block?)
                    NoWidowText(_why(block), style: text.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error)),
                  // 예정 기록(「곧 탈 구간」)은 아직 통계에 들지 않으므로 「내린 역 +n」을 보이지 않는다 (DESIGN §5.5)
                  if (preview.addedAlighted > 0 && !isPlannedInput(ride.dateInput, ref.watch(todayProvider)))
                    Text(t.alightedAdded(n: preview.addedAlighted), style: text.bodySmall),
                  if (_trainOff(context, drops: preview.dropsTrain) case final off?)
                    NoticeText(off, key: const ValueKey('split-train-off'), style: text.bodySmall?.copyWith(color: tokens.noticeSuspended.title)),
                  for (final piece in preview.pieces)
                    NoWidowText(
                      [
                        '${nameOf(piece.from)} → ${nameOf(piece.to)}',
                        if (piece.meters case final meters?) km(meters, estimated: piece.kmEstimated),
                      ].join(' · '),
                      style: text.bodyMedium?.copyWith(fontFeatures: tabularFigures),
                    ),
                ],
              ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
            child: NoticeText(t.copied, style: text.bodySmall?.copyWith(color: tokens.textMuted)),
          ),
          if (boundaries.isNotEmpty || transfers.isNotEmpty)
            FilterPillRow(
              left: 20,
              pills: [
                if (boundaries.isNotEmpty)
                  FilterPill(label: t.lineBoundaries, selected: all(boundaries), onTap: () => _toggleAll(boundaries)),
                if (transfers.isNotEmpty)
                  FilterPill(label: t.transfers, selected: all(transfers), onTap: () => _toggleAll(transfers)),
              ],
            ),
          if (hidden > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 2, 20, 0),
              child: NoWidowText(t.hiddenSkipped(n: hidden), style: text.bodySmall?.copyWith(color: tokens.textMuted)),
            ),
          SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 20),
            title: Text(t.alightAtCuts),
            value: _alight,
            onChanged: _saving ? null : (value) => setState(() => _alight = value),
          ),
          Divider(height: 1, color: tokens.hairline),
        ],
        list: ListView.builder(
              itemCount: rows.length,
              itemBuilder: (context, index) {
                final row = rows[index];
                final stop = row.stop;
                final cut = stop != null && _cuts.contains(stop.index);
                final occurrence = stop != null && stop.occurrence > 1 ? t.occurrence(n: stop.occurrence) : null;
                return _StopRow(
                  name: nameOf(row.node),
                  note: [?occurrence, if (stop?.passes ?? false) context.t.journey.boundaryPassed].join(' · '),
                  passes: stop?.passes ?? false,
                  km: kmLabel(row.meters),
                  end: row.end,
                  enabled: row.end || (stop?.canCut ?? false),
                  cut: cut,
                  above: index > 0,
                  below: index + 1 < rows.length,
                  onTap: stop == null || _saving ? null : () => _toggle(stop),
                );
              },
            ),
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(color: tokens.paper, border: Border(top: BorderSide(color: tokens.hairline))),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 16, 10),
            // 막대 높이는 단추 높이다(Align은 높이를 다 차지해 몸통을 덮는다)
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              heightFactor: 1,
              child: FilledButton.icon(
                onPressed: _cuts.isEmpty || _saving || preview.block != null ? null : _apply,
                icon: const Icon(Icons.content_cut, size: 18),
                // 고르기 전에 「1개로 나누기」라고 적지 않는다
                label: Text(_cuts.isEmpty ? t.applyNone : t.apply(n: count)),
              ),
            ),
          ),
        ),
      ),
      ),
    );
  }
}

final class _Row {
  const _Row({required this.node, required this.meters, this.stop, this.end = false});

  final String node;
  final int meters;
  final SplitStop? stop;
  final bool end;
}

/// 경로의 역 한 줄. 끊는 자리로 고르면 가위 표식과 아래 점선이 붙는다.
class _StopRow extends StatelessWidget {
  const _StopRow({
    required this.name,
    required this.note,
    required this.passes,
    required this.km,
    required this.end,
    required this.enabled,
    required this.cut,
    required this.above,
    required this.below,
    required this.onTap,
  });

  final String name;

  /// 같은 역을 다시 지난 자리의 「n번째」와, 서지 않고 지난 역의 「통과」. 없으면 빈 글이다.
  final String note;

  /// 열차나 계통이 서지 않고 지난 역이라 이름을 한 단계 작고 흐리게 적는다. 끊는 자리로 고르면 서는 역과 같은 글자다.
  final bool passes;
  final String km;
  final bool end;
  final bool enabled;
  final bool cut;
  final bool above;
  final bool below;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.t.split;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final passing = passes && !cut;
    final color = !enabled ? tokens.textClosed : passing ? tokens.textPassing : tokens.text;
    final spoken = [
      name,
      if (note.isNotEmpty) note,
      context.t.record.km(km: km),
      if (cut) t.cutOn,
    ].join(', ');
    return TapSemantics(
      container: true,
      label: spoken,
      hint: onTap == null || !enabled ? null : t.cutHere,
      enabled: enabled,
      selected: cut,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: CustomPaint(
          painter: LineNodePainter(
            above: above ? tokens.lineRidden : null,
            aboveWidth: 6,
            below: below ? tokens.lineRidden : null,
            belowWidth: 6,
            ring: enabled ? tokens.lineRidden : tokens.textClosed,
            fill: end || cut ? tokens.lineRidden : tokens.surface,
          ),
          foregroundPainter: cut ? _CutPainter(tokens.text) : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Row(
              spacing: 8,
              children: [
                const SizedBox(width: lineStemColumn - 8),
                Expanded(
                  child: Text.rich(
                    TextSpan(children: [
                      TextSpan(text: name),
                      if (note.isNotEmpty)
                        TextSpan(text: '  $note', style: text.bodySmall?.copyWith(color: passing ? tokens.textPassing : tokens.textMuted)),
                    ]),
                    style: text.titleMedium?.copyWith(
                      fontSize: passing ? 14 : null,
                      fontWeight: end || cut ? FontWeight.w700 : FontWeight.w500,
                      color: color,
                    ),
                  ),
                ),
                if (cut) Icon(Icons.content_cut, size: 18, color: tokens.lineRidden),
                Padding(
                  padding: const EdgeInsets.only(right: 16),
                  child: Text(km, style: text.bodySmall?.copyWith(color: enabled ? tokens.textMuted : tokens.textClosed, fontFeatures: tabularFigures)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 끊는 자리 아래의 점선. 조각이 여기서 갈린다.
class _CutPainter extends CustomPainter {
  const _CutPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5;
    const dash = 6.0, gap = 4.0;
    final y = size.height - 1;
    for (var x = 8.0; x < size.width - 8; x += dash + gap) {
      canvas.drawLine(Offset(x, y), Offset((x + dash).clamp(0, size.width - 8), y), paint);
    }
  }

  @override
  bool shouldRepaint(_CutPainter old) => old.color != color;
}
