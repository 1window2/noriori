import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/date_text.dart';
import '../../../app/session_providers.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/guarded_write.dart';
import '../../../app/widgets/undo_snack.dart';
import '../../../i18n/strings.g.dart';
import '../controller/journey_controller.dart';
import '../controller/line_search_controller.dart';
import 'journey_choice_tile.dart';
import 'session_date.dart';

typedef _Station = ({String node, String name});

/// 여러 노선 한 번에 기록. 환승이 많은 여행을 노선마다 따로 넣지 않게 한다.
class JourneyScreen extends ConsumerStatefulWidget {
  const JourneyScreen({
    super.key,
    @visibleForTesting this.initialFrom,
    @visibleForTesting this.initialTo,
    @visibleForTesting this.initialVia = const [],
  });

  /// 처음부터 고른 출발역·도착역·경유역. 시험이 역 찾기 대화상자를 거치지 않고 경로 화면을 연다.
  final ({String node, String name})? initialFrom;
  final ({String node, String name})? initialTo;
  final List<({String node, String name})> initialVia;

  @override
  ConsumerState<JourneyScreen> createState() => _JourneyScreenState();
}

class _JourneyScreenState extends ConsumerState<JourneyScreen> with GuardedWrite {
  late _Station? _from = widget.initialFrom;
  late _Station? _to = widget.initialTo;

  /// 경유역(넣은 차례)과 경유마다의 「여기서 갈아탐」 (v1.0.5 경로 후보 설계 §2)
  late final _via = <_Station>[...widget.initialVia];
  late final _viaChange = [for (final _ in widget.initialVia) false];

  /// 기본 탑승일은 04:00에 바뀐다(막차 기준, DESIGN §8.0)
  late String? _date = ref.read(rideDefaultDateProvider);

  /// 사용자가 바꾼 경계 스위치. 열쇠는 (앞 구간 끝, 뒤 구간 처음, 앞 계통, 뒤 계통)이다. 질의가 바뀌어 경로가 다시 나오면
  /// 고른 후보에 있는 열쇠만 이어 쓰고 나머지는 버린다. 후보를 바꿀 때는 지우지 않는다 (v1.0.5 설계 §3.4, 경로 후보 설계 §3.4)
  final _alight = <_BoundaryKey, bool>{};

  /// 고른 후보의 칸 열. 질의가 바뀌어도 같은 칸 열이 다시 나오면 그것을 고른다. null이면 첫 후보다
  String? _chosen;

  /// [_alight]를 마지막으로 정리한 질의
  JourneyQuery? _tidied;

  Future<_Station?> _ask() => showDialog<_Station>(
        context: context,
        useSafeArea: false,
        builder: (context) => _StationPicker(date: _date),
      );

  Future<void> _pick(bool start) async {
    final picked = await _ask();
    if (picked == null) return;
    final network = ref.read(networkProvider);
    setState(() {
      start ? _from = picked : _to = picked;
      // 출발·도착을 바꿔 경유와 겹치면 그 경유를 지운다
      for (var i = _via.length - 1; i >= 0; i--) {
        if (network.sameStation(_via[i].node, picked.node)) {
          _via.removeAt(i);
          _viaChange.removeAt(i);
        }
      }
    });
  }

  Future<void> _addVia() async {
    final messenger = ScaffoldMessenger.of(context);
    final same = context.t.journey.viaSame;
    final picked = await _ask();
    if (picked == null || !mounted) return;
    final network = ref.read(networkProvider);
    final taken = [?_from, ?_to, ..._via];
    if (taken.any((station) => network.sameStation(station.node, picked.node))) {
      messenger.showSnackBar(SnackBar(content: Text(same)));
      return;
    }
    setState(() {
      _via.add(picked);
      _viaChange.add(false);
    });
  }

  Future<void> _editDate() async {
    final result = await showDialog<DateAnswer>(
      context: context,
      builder: (context) => SessionDateDialog(current: _date, today: ref.read(todayProvider), firstYear: ref.read(floorYearProvider), allowFuture: true),
    );
    if (result != null) setState(() => _date = result.value);
  }

  Future<void> _save(Journey journey, List<bool> alight) async {
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final t = context.t;
    final commands = ref.read(journeyCommandsProvider);
    // 여정 제목은 첫 구간 출발·끝 구간 도착의 그날 이름이다
    final labels = await ref.read(legLabelsProvider(journey).future);
    final change = await commands.save(journey, title: '${labels.first.from} → ${labels.last.to}', date: _date, alight: alight);
    if (change == null) {
      if (mounted) await showUnridable(context, t.session.unridableSave);
      return;
    }
    if (mounted) router.go('/record');
    showUndoSnack(
      messenger,
      message: t.journey.saved(n: change.after.whereType<Ride>().length),
      undoLabel: t.record.undo,
      onUndo: () => commands.undo(change),
    );
  }

  Future<void> _openChoices(List<JourneyChoiceView> views, String selected) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (context) => _ChoiceSheet(views: views, selected: selected),
    );
    if (picked != null && mounted) setState(() => _chosen = picked);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t.journey;
    final text = Theme.of(context).textTheme;
    final from = _from;
    final to = _to;
    final date = _date;
    // 작업 isolate는 이 화면이 보는 동안 살아 있다
    ref.watch(journeyWorkerProvider);
    final query = from == null || to == null || from.node == to.node
        ? null
        : JourneyQuery(from: from.node, to: to.node, date: date, via: [for (final via in _via) via.node], viaChange: _viaChange);
    // 경유가 없으면 첫 후보는 UI isolate에서 바로 찾는다. 경유가 있으면 첫 후보도 작업 isolate에서 온다
    final direct = query == null || query.via.isNotEmpty ? null : ref.watch(journeyProvider((from: query.from, to: query.to, date: date)));
    final answer = query == null ? null : ref.watch(journeyChoicesProvider(query)).value;
    final views = query == null ? null : ref.watch(journeyChoiceViewsProvider(query)).value;
    final result = direct ?? answer?.choices.first;
    final first = result is Journey ? result : null;
    final listed = views != null && answer != null;
    // 고른 후보: 목록이 오면 기억한 칸 열, 없으면 첫 후보
    final chosen = listed ? views.where((view) => view.journey.pathKey == _chosen).firstOrNull : null;
    final journey = chosen?.journey ?? first;
    // 기억한 선택이 첫 후보가 아니면 목록이 올 때까지 저장하지 않는다(고른 적 없는 길이 저장되지 않게, 설계 §3.1)
    final waiting = !listed && _chosen != null && _chosen != first?.pathKey;
    final labels = journey == null ? null : ref.watch(legLabelsProvider(journey)).value;
    // 운휴·우회 안내의 노선 이름은 입력한 날 이름이다
    final dayBook = ref.watch(nameBookOnProvider(date == null ? null : DateSpan.parse(date).hi));
    String lineNames(List<String> lines) => lines.map((line) => dayBook.lines[line] ?? line).join(' · ');
    // 경계마다의 판정과 스위치 값. 읽는 중인 경계가 있으면 저장하지 않는다
    final legs = journey?.legs ?? const <JourneyLeg>[];
    final states = [
      for (var i = 0; i + 1 < legs.length; i++) ref.watch(boundaryCallProvider((journey: journey!, index: i))),
    ];
    final keys = [for (var i = 0; i + 1 < legs.length; i++) _keyOf(legs[i], legs[i + 1])];
    // 질의가 바뀌고 고른 후보가 정해지면 그 후보에 없는 열쇠는 버린다. 화면에 보이는 값에는 영향이 없어 그리기 중에 지운다
    if (query != _tidied && journey != null && !waiting && (listed || query?.via.isEmpty == true)) {
      _tidied = query;
      _alight.removeWhere((key, _) => !keys.contains(key));
    }
    bool valueOf(int i) {
      final call = states[i].call;
      if (call == null) return true;
      return call.toggle ? (_alight[keys[i]] ?? call.defaultAlighted) : call.defaultAlighted;
    }

    final loading = states.any((state) => state.loading);
    final selected = journey == null || !listed ? 0 : views.indexWhere((view) => view.journey.pathKey == journey.pathKey);
    final network = ref.watch(networkProvider);
    return Scaffold(
      appBar: AppBar(title: Text(t.title)),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(t.hint, style: text.bodySmall),
          ),
          _PickRow(label: t.from, value: from?.name, placeholder: t.choose, onTap: () => _pick(true)),
          for (final (i, via) in _via.indexed)
            _ViaRow(
              label: _via.length > 1 ? t.viaN(n: i + 1) : t.via,
              name: via.name,
              change: _viaChange[i],
              onChange: (value) => setState(() => _viaChange[i] = value),
              onRemove: () => setState(() {
                _via.removeAt(i);
                _viaChange.removeAt(i);
              }),
            ),
          if (from != null && to != null && _via.length < maxVia)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              leading: const Icon(Icons.add),
              title: Text(t.viaAdd),
              onTap: _addVia,
            ),
          _PickRow(label: t.to, value: to?.name, placeholder: t.choose, onTap: () => _pick(false)),
          _PickRow(
            label: context.t.session.dateTitle,
            value: date == null ? context.t.session.dateUnknown : dateText(context.t, date),
            placeholder: context.t.session.dateUnknown,
            onTap: _editDate,
          ),
          LastTrainDayNote(dateInput: date, padding: const EdgeInsets.fromLTRB(24, 0, 24, 8)),
          const Divider(height: 1),
          if (query != null && result == null)
            // 경유가 있어 첫 후보도 작업 isolate에서 오는 동안
            Padding(
              padding: const EdgeInsets.all(24),
              child: Center(
                child: Semantics(
                  label: t.routesLoading,
                  child: const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2)),
                ),
              ),
            ),
          if (journey != null) ...[
            // 운휴·우회 안내는 질의 단위로 한 번이다(첫 후보의 것)
            if (first != null && first.detour.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                child: Text(t.detour(lines: lineNames(first.detour)), style: text.bodySmall?.copyWith(color: context.tokens.textMuted)),
              ),
            _ChoiceRow(
              label: t.route,
              summary: _summaryText(context.t, network, journey, labels),
              count: listed ? views.length : null,
              index: selected < 0 ? 0 : selected,
              onTap: listed && views.length > 1 ? () => _openChoices(views, journey.pathKey) : null,
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 4),
              child: Text('${kmLabel(journey.meters)} km', style: text.titleLarge),
            ),
            // 줄은 구간마다, 경계 줄은 모든 구간 사이에 둔다(같은 노선 계통 변경도, v1.0.5 설계 §12.2)
            for (final (i, leg) in legs.indexed) ...[
              _LegRow(label: labels?[i], leg: leg, day: journey.dated ? journey.day : null),
              if (i + 1 < legs.length)
                _BoundaryRow(
                  from: leg.to,
                  to: legs[i + 1].from,
                  fromName: labels?[i].to ?? '',
                  toName: labels?[i + 1].from ?? '',
                  state: states[i],
                  value: valueOf(i),
                  onChanged: (value) => setState(() => _alight[keys[i]] = value),
                ),
            ],
            Padding(
              padding: const EdgeInsets.all(24),
              child: FilledButton(
                onPressed: writing || loading || waiting
                    ? null
                    : () => guarded(
                          () => _save(journey, [for (var i = 0; i < states.length; i++) valueOf(i)]),
                          failed: context.t.session.saveFailed,
                        ),
                child: Text(t.save),
              ),
            ),
          ] else if (result case final JourneyMiss miss)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Center(child: Text(_missText(context.t, miss, lineNames), textAlign: TextAlign.center)),
            ),
        ],
      ),
    );
  }
}

/// 후보 고르기 줄의 요약: 고른 후보의 첫 노선 이름(노선이 둘 이상이면 「외 n」)과 km.
String _summaryText(Translations t, Network network, Journey journey, List<({String line, String from, String to})>? labels) {
  final names = <String>[];
  String? last;
  for (final (i, leg) in journey.legs.indexed) {
    if (leg.lineId == last) continue;
    last = leg.lineId;
    names.add(labels == null || i >= labels.length ? '' : labels[i].line);
  }
  final head = names.isEmpty ? '' : names.first;
  final more = names.length > 1 ? ' ${t.journey.linesMore(n: names.length - 1)}' : '';
  return '$head$more · ${kmLabel(journey.meters)} km';
}

/// 길이 없을 때의 안내 (v1.0.5 그날 설계 §2.5). 운휴 칸을 지나면 길이 나오면 그 노선, 끝 역에 그날 서는 노선이 없으면
/// 그 역, 그 밖은 「이어지는 경로 없음」이다.
String _missText(Translations t, JourneyMiss miss, String Function(List<String>) lineNames) {
  if (miss.via) return t.journey.viaNone;
  if (miss.suspendedLines.isNotEmpty) return t.journey.suspendedMiss(lines: lineNames(miss.suspendedLines));
  if (miss.from == JourneyMissReason.noStop) return t.journey.noStopFrom;
  if (miss.to == JourneyMissReason.noStop) return t.journey.noStopTo;
  return t.journey.none;
}

typedef _BoundaryKey = (String x, String y, String routeA, String routeB);

_BoundaryKey _keyOf(JourneyLeg a, JourneyLeg b) => (a.to, b.from, a.routeId, b.routeId);

/// 고르는 줄 하나(출발역·도착역·날짜). 고른 값은 본문 색, 아직 고르지 않았으면 흐린 「선택」이고 오른쪽에 화살표가 있다.
/// 세 줄이 같은 꼴이라 어느 것이 눌리는 줄인지 한눈에 보인다
class _PickRow extends StatelessWidget {
  const _PickRow({required this.label, required this.value, required this.placeholder, required this.onTap});

  final String label;

  /// 고른 값. null이면 아직 고르지 않았다
  final String? value;
  final String placeholder;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    return ListTile(
      title: Text(label),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          // 긴 역 이름이 줄 이름을 밀어내지 않게 줄 폭의 절반까지만 쓴다
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .5),
            child: Text(
              value ?? placeholder,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.bodyMedium?.copyWith(color: value == null ? tokens.textMuted : tokens.text),
            ),
          ),
          Icon(Icons.chevron_right, color: tokens.textMuted),
        ],
      ),
      onTap: onTap,
    );
  }
}

/// 경유 줄 (경로 후보 설계 §3.1). 역 이름(폭 40%까지), 「여기서 갈아탐」 작은 스위치, 빼기 단추. 큰 글자·좁은 폭에서는 스위치와
/// 그 이름이 다음 줄로 내려간다.
class _ViaRow extends StatelessWidget {
  const _ViaRow({required this.label, required this.name, required this.change, required this.onChange, required this.onRemove});

  final String label;
  final String name;
  final bool change;
  final ValueChanged<bool> onChange;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final t = context.t.journey;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 4, 8, 4),
      child: Row(
        spacing: 8,
        children: [
          Text(label, style: text.bodyLarge),
          Expanded(
            child: Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .4),
                  child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.bodyMedium?.copyWith(color: tokens.text)),
                ),
                MergeSemantics(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 4,
                    children: [
                      Flexible(child: Text(t.viaChange, style: text.labelSmall?.copyWith(color: tokens.textMuted))),
                      Switch(value: change, onChanged: onChange, materialTapTargetSize: MaterialTapTargetSize.shrinkWrap),
                    ],
                  ),
                ),
              ],
            ),
          ),
          IconButton(icon: const Icon(Icons.close), tooltip: t.viaRemove, onPressed: onRemove),
        ],
      ),
    );
  }
}

/// 후보 고르기 줄 (경로 후보 설계 §3.1). 경로가 있으면 처음부터 있고, 찾는 동안·찾은 뒤 높이가 같다.
/// 찾는 중이면 오른쪽에 작은 진행 표시이고 누를 수 없다. 다 찾으면 「i/n >」이고, 후보가 하나면 누를 수 없다.
class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({required this.label, required this.summary, required this.count, required this.index, required this.onTap});

  final String label;
  final String summary;

  /// 후보 수. null이면 찾는 중이다.
  final int? count;
  final int index;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.t.journey;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final count = this.count;
    final end = count == null
        ? Semantics(
            label: t.routesLoading,
            child: const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)),
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 4,
            children: [
              Text(t.routeOf(i: index + 1, n: count), style: text.bodyMedium?.copyWith(color: tokens.textMuted)),
              if (onTap != null) Icon(Icons.chevron_right, color: tokens.textMuted),
            ],
          );
    // 끝의 「i/n >」도 제목 줄 안에 둔다. 이름표가 폭의 절반을 넘는 큰 글자에서는 요약을 빼고 이름표가 줄을 바꾼다
    // (요약은 아래 구간 줄에 그대로 있다)
    return ListTile(
      contentPadding: const EdgeInsets.fromLTRB(24, 0, 16, 0),
      title: LayoutBuilder(builder: (context, box) {
        final painter = TextPainter(
          text: TextSpan(text: label, style: DefaultTextStyle.of(context).style),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final roomy = painter.width < box.maxWidth / 2;
        painter.dispose();
        return Row(
          spacing: 12,
          children: [
            if (roomy) ...[
              Text(label),
              Expanded(
                child: Text(summary,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: text.bodyMedium?.copyWith(color: tokens.text)),
              ),
            ] else
              Expanded(child: Text(label)),
            end,
          ],
        );
      }),
      onTap: onTap,
    );
  }
}

/// 후보 목록 시트. 고르면 그 후보의 칸 열을 돌려주고 닫힌다.
class _ChoiceSheet extends StatelessWidget {
  const _ChoiceSheet({required this.views, required this.selected});

  final List<JourneyChoiceView> views;
  final String selected;

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
              child: Text(context.t.journey.routesTitle, style: Theme.of(context).textTheme.titleMedium),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final view in views)
                    JourneyChoiceTile(
                      view: view,
                      selected: view.journey.pathKey == selected,
                      onTap: () => Navigator.pop(context, view.journey.pathKey),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
}

/// 구간 줄. 노선·역 이름은 그날 이름표([legLabelsProvider])다. 읽는 동안은 비워 둔다.
class _LegRow extends ConsumerWidget {
  const _LegRow({required this.label, required this.leg, required this.day});

  final ({String line, String from, String to})? label;
  final JourneyLeg leg;
  final DateSpan? day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final estimated = ref.watch(networkProvider).kmEstimatedBetween(leg.lineId, leg.from, leg.to, date: day);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 24),
      title: Text(label?.line ?? ''),
      subtitle: Text('${label?.from ?? ''} → ${label?.to ?? ''}'),
      trailing: Text('${kmLabelOf(leg.meters, estimated: estimated)} km'),
    );
  }
}

/// 두 구간 사이의 경계 줄 (v1.0.5 설계 §3.4). 왼쪽은 역 이름(이름이 다른 두 노드면 「앞 역 → 뒤 역」), 오른쪽은 판정이다.
/// 고를 수 있으면 「내려서 환승」 스위치(직통 근거가 있으면 「직통 가능」을 곁들임), 통과 고정은 「통과」, 환승 고정은 「환승」이다.
/// 큰 글자·좁은 폭에서는 역 이름과 판정 글이 줄을 바꾸고 스위치는 오른쪽에 붙박는다.
class _BoundaryRow extends ConsumerWidget {
  const _BoundaryRow({
    required this.from,
    required this.to,
    required this.fromName,
    required this.toName,
    required this.state,
    required this.value,
    required this.onChanged,
  });

  final String from;
  final String to;

  /// 앞 구간 도착·뒤 구간 출발의 그날 이름.
  final String fromName;
  final String toName;
  final BoundaryState state;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.journey;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    // 다른 노드라도 이름이 같으면(같은 역의 다른 회사·다른 승강장 노드) 한 번만 적는다
    final station = from == to || fromName == toName ? fromName : '$fromName → $toName';
    final call = state.call;
    final muted = text.bodySmall?.copyWith(color: tokens.textMuted);
    final Widget? side;
    final String? fixed;
    if (state.loading || call == null) {
      side = Semantics(
        label: t.boundaryLoading,
        child: const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)),
      );
      fixed = null;
    } else if (call.toggle) {
      side = Switch(
        value: value,
        onChanged: onChanged,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      );
      fixed = null;
    } else {
      side = null;
      fixed = call.kind == BoundaryKind.passed ? t.boundaryPassed : t.boundaryTransfer;
    }
    // V 경계(경유역이 한 계통 구간 가운데): 스위치 이름은 「내림」, 작은 글은 「경유」다 (경로 후보 설계 §3.2)
    final via = call?.kind == BoundaryKind.via;
    // 이관 이음매의 작은 글: 스위치 경계는 「{날짜} 이관 · 이후 직통」(「직통 가능」을 대신함), 고정 경계는 「{날짜} 이관」 (§3)
    final seam = call?.seam;
    final seamDate = seam?.raw == null ? null : dateText(context.t, seam!.raw!);
    final String? note = switch (call) {
      null => null,
      _ when via => t.boundaryVia,
      _ when seam != null && call.toggle => seamDate == null ? t.seamThroughUndated : t.seamThrough(date: seamDate),
      _ when seam != null => seamDate == null ? t.seamUndated : t.seam(date: seamDate),
      _ when call.toggle && call.through => t.boundaryThrough,
      _ => null,
    };
    final small = text.labelSmall?.copyWith(color: tokens.textMuted);
    return MergeSemantics(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 36),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 2, 24, 2),
          child: Row(
            spacing: 12,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(station, style: muted),
                    if (call != null && call.toggle)
                      Wrap(
                        spacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(via ? t.boundaryStop : t.boundaryAlight, style: text.bodyMedium),
                          if (note != null) Text(note, style: small),
                        ],
                      )
                    else if (note != null)
                      Text(note, style: small),
                  ],
                ),
              ),
              if (fixed != null)
                // 고정 글은 짧다. 큰 글자에서 역 이름 칸을 다 빼앗지 않게 폭의 절반까지만 쓴다
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .4),
                  child: Text(fixed, style: text.bodyMedium, textAlign: TextAlign.end),
                ),
              ?side,
            ],
          ),
        ),
      ),
    );
  }
}

/// 한 번에 기록의 역 고르기 (v1.0.5 그날 설계 §5.3·§13). 역 묶음(같은 역)당 한 줄이고, 부제는 판정일에 그 역에 서는 노선을
/// 노선 표 차례로 「 · 」로 잇는다(두 줄을 넘으면 「외 n」). 서는 노선이 없고 운휴만 있으면 그 노선과 「운휴」·「휴무」,
/// 둘 다 없으면 흐리게 목록 아래로 내리고 「그날 정차 없음」을 붙인다. 흐린 줄도 고를 수 있다(길찾기가 까닭을 안내).
///
/// 판정일은 하루·범위 날짜면 그 날, 날짜 모름이면 오늘, 기준일 이전 원문이면 기준일이다.
class _StationPicker extends ConsumerStatefulWidget {
  const _StationPicker({required this.date});

  /// 한 번에 기록 화면의 탑승일 원문. null이면 날짜 모름이다.
  final String? date;

  @override
  ConsumerState<_StationPicker> createState() => _StationPickerState();
}

class _StationPickerState extends ConsumerState<_StationPicker> {
  String _text = '';

  @override
  Widget build(BuildContext context) {
    final t = context.t.journey;
    final tokens = context.tokens;
    final value = _text.trim();
    final rows = value.isEmpty ? const <SearchRow>[] : ref.watch(lineSearchProvider(value)).value ?? const <SearchRow>[];
    final network = ref.watch(networkProvider);
    final raw = widget.date;
    final dated = raw == null ? null : network.rideDate(DateSpan.parse(raw));
    final day = dated ?? DateSpan.parse(raw == null ? ref.watch(todayProvider) : network.floorDate);
    final book = ref.watch(nameBookOnProvider(dated?.hi));
    final session = context.t.session.state;
    final idle = dated == null ? t.stationIdleNow : (dated.isDay ? t.stationIdleDay : t.stationIdlePeriod);
    // 같은 역이 회사·승강장마다 따로 있어도 한 줄이다. 이름만 같은 다른 역은 노선으로 구분한다
    final groups = network.data.nodeGroups;
    final seen = <String>{};
    final standing = <({String node, String name, List<String> lines, String? tail, bool dim})>[];
    final idleRows = <({String node, String name, List<String> lines, String? tail, bool dim})>[];
    for (final row in rows) {
      final node = row.fromNode;
      if (node == null || !seen.add(groups[node] ?? node)) continue;
      final lines = stationLinesOn(network, node, day);
      String name(StationLine line) => book.lines[line.lineId] ?? line.lineId;
      final stops = [for (final line in lines) if (line.kind == StationLineKind.stops) name(line)];
      final suspended = [for (final line in lines) if (line.kind == StationLineKind.suspended) line];
      if (stops.isNotEmpty) {
        standing.add((node: node, name: row.title, lines: stops, tail: null, dim: false));
      } else if (suspended.isNotEmpty) {
        final off = suspended.every((line) => line.offSeason);
        standing.add((
          node: node,
          name: row.title,
          lines: [for (final line in suspended) name(line)],
          tail: off ? session.offSeason : session.suspended,
          dim: false,
        ));
      } else {
        idleRows.add((node: node, name: row.title, lines: [for (final line in lines) name(line)], tail: idle, dim: true));
      }
    }
    final stations = [...standing, ...idleRows];
    return Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(
          title: TextField(
            autofocus: true,
            autocorrect: false,
            // enableSuggestions: false는 안드로이드에서 visiblePassword 입력이 되어 Gboard가 한국어·일본어를 끈다
            decoration: InputDecoration(hintText: t.stationHint, border: InputBorder.none),
            onChanged: (value) => setState(() => _text = value),
          ),
        ),
        body: ListView.builder(
          itemCount: stations.length,
          itemBuilder: (context, index) {
            final station = stations[index];
            final color = station.dim ? tokens.textClosed : null;
            return ListTile(
              title: Text(station.name, style: TextStyle(color: color)),
              subtitle: LineNamesText(
                names: station.lines,
                tail: station.tail,
                more: (n) => t.linesMore(n: n),
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: color ?? tokens.textMuted),
              ),
              onTap: () => Navigator.pop(context, (node: station.node, name: station.name)),
            );
          },
        ),
      ),
    );
  }
}

/// 노선 이름들을 「 · 」로 잇고 [maxLines]줄을 넘으면 뒤를 「외 n」으로 줄인다. [tail]은 줄이지 않고 끝에 붙인다.
@visibleForTesting
class LineNamesText extends StatelessWidget {
  const LineNamesText({super.key, required this.names, required this.more, this.tail, this.style, this.maxLines = 2});

  final List<String> names;
  final String? tail;
  final String Function(int n) more;
  final TextStyle? style;
  final int maxLines;

  static const separator = ' · ';

  /// [count]개를 보이고 나머지를 줄인 글.
  String _text(int count) => [
        ...names.take(count),
        if (count < names.length) more(names.length - count),
        ?tail,
      ].join(separator);

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, constraints) {
        final scaler = MediaQuery.textScalerOf(context);
        final direction = Directionality.of(context);
        bool fits(String text) {
          final painter = TextPainter(
            text: TextSpan(text: text, style: style ?? DefaultTextStyle.of(context).style),
            textDirection: direction,
            textScaler: scaler,
            maxLines: maxLines,
          )..layout(maxWidth: constraints.maxWidth);
          final over = painter.didExceedMaxLines;
          painter.dispose();
          return !over;
        }

        var count = names.length;
        // 다 들어가지 않으면 「외 n」을 붙이고 들어갈 때까지 줄인다. 하나도 못 넣으면 하나에 말줄임이다
        while (count > 1 && !fits(_text(count))) {
          count--;
        }
        return Text(_text(count), style: style, maxLines: maxLines, overflow: TextOverflow.ellipsis);
      });
}
