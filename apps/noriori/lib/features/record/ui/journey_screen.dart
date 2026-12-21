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
import 'session_date.dart';

typedef _Station = ({String node, String name});

/// 여러 노선 한 번에 기록. 환승이 많은 여행을 노선마다 따로 넣지 않게 한다.
class JourneyScreen extends ConsumerStatefulWidget {
  const JourneyScreen({super.key, @visibleForTesting this.initialFrom, @visibleForTesting this.initialTo});

  /// 처음부터 고른 출발역·도착역. 시험이 역 찾기 대화상자를 거치지 않고 경로 화면을 연다.
  final ({String node, String name})? initialFrom;
  final ({String node, String name})? initialTo;

  @override
  ConsumerState<JourneyScreen> createState() => _JourneyScreenState();
}

class _JourneyScreenState extends ConsumerState<JourneyScreen> with GuardedWrite {
  late _Station? _from = widget.initialFrom;
  late _Station? _to = widget.initialTo;

  /// 기본 탑승일은 04:00에 바뀐다(막차 기준, DESIGN §8.0)
  late String? _date = ref.read(rideDefaultDateProvider);

  /// 사용자가 바꾼 경계 스위치. 열쇠는 (앞 구간 끝, 뒤 구간 처음, 앞 계통, 뒤 계통)이다. 날짜를 바꿔 경로가 다시 나오면
  /// 같은 열쇠만 이어 쓰고 나머지는 버린다 (v1.0.5 설계 §3.4)
  final _alight = <_BoundaryKey, bool>{};

  Future<void> _pick(bool start) async {
    final picked = await showDialog<_Station>(
      context: context,
      useSafeArea: false,
      builder: (context) => const _StationPicker(),
    );
    if (picked == null) return;
    setState(() => start ? _from = picked : _to = picked);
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
    final change = await commands.save(journey, title: '${_from!.name} → ${_to!.name}', date: _date, alight: alight);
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

  @override
  Widget build(BuildContext context) {
    final t = context.t.journey;
    final text = Theme.of(context).textTheme;
    final book = ref.watch(nameBookProvider);
    final from = _from;
    final to = _to;
    final date = _date;
    final journey = from == null || to == null || from.node == to.node
        ? null
        : ref.watch(journeyProvider((from: from.node, to: to.node, date: date)));
    // 경계마다의 판정과 스위치 값. 읽는 중인 경계가 있으면 저장하지 않는다
    final legs = journey?.legs ?? const <JourneyLeg>[];
    final states = [
      for (var i = 0; i + 1 < legs.length; i++) ref.watch(boundaryCallProvider((journey: journey!, index: i))),
    ];
    final keys = [for (var i = 0; i + 1 < legs.length; i++) _keyOf(legs[i], legs[i + 1])];
    // 경로가 바뀌면 지금 경로에 없는 열쇠는 버린다. 화면에 보이는 값에는 영향이 없어 그리기 중에 지운다
    _alight.removeWhere((key, _) => !keys.contains(key));
    bool valueOf(int i) {
      final call = states[i].call;
      if (call == null) return true;
      return call.toggle ? (_alight[keys[i]] ?? call.defaultAlighted) : call.defaultAlighted;
    }

    final loading = states.any((state) => state.loading);
    return Scaffold(
      appBar: AppBar(title: Text(t.title)),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(t.hint, style: text.bodySmall),
          ),
          _PickRow(label: t.from, value: from?.name, placeholder: t.choose, onTap: () => _pick(true)),
          _PickRow(label: t.to, value: to?.name, placeholder: t.choose, onTap: () => _pick(false)),
          _PickRow(
            label: context.t.session.dateTitle,
            value: date == null ? context.t.session.dateUnknown : dateText(context.t, date),
            placeholder: context.t.session.dateUnknown,
            onTap: _editDate,
          ),
          LastTrainDayNote(dateInput: date, padding: const EdgeInsets.fromLTRB(24, 0, 24, 8)),
          const Divider(height: 1),
          if (journey != null) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 4),
              child: Text('${kmLabel(journey.meters)} km', style: text.titleLarge),
            ),
            // 줄은 구간마다, 경계 줄은 모든 구간 사이에 둔다(같은 노선 계통 변경도, v1.0.5 설계 §12.2)
            for (final (i, leg) in legs.indexed) ...[
              _LegRow(line: book.lines[leg.lineId] ?? leg.lineId, leg: leg),
              if (i + 1 < legs.length)
                _BoundaryRow(
                  from: leg.to,
                  to: legs[i + 1].from,
                  state: states[i],
                  value: valueOf(i),
                  onChanged: (value) => setState(() => _alight[keys[i]] = value),
                ),
            ],
            Padding(
              padding: const EdgeInsets.all(24),
              child: FilledButton(
                onPressed: writing || loading
                    ? null
                    : () => guarded(
                          () => _save(journey, [for (var i = 0; i < states.length; i++) valueOf(i)]),
                          failed: context.t.session.saveFailed,
                        ),
                child: Text(t.save),
              ),
            ),
          ] else if (from != null && to != null)
            Padding(padding: const EdgeInsets.all(24), child: Center(child: Text(t.none))),
        ],
      ),
    );
  }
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

class _LegRow extends ConsumerWidget {
  const _LegRow({required this.line, required this.leg});

  final String line;
  final JourneyLeg leg;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final names = ref.watch(legNamesProvider((leg.from, leg.to))).value ?? const <String, String>{};
    final estimated = ref.watch(networkProvider).kmEstimatedBetween(leg.lineId, leg.from, leg.to);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 24),
      title: Text(line),
      subtitle: Text('${names[leg.from] ?? ''} → ${names[leg.to] ?? ''}'),
      trailing: Text('${kmLabelOf(leg.meters, estimated: estimated)} km'),
    );
  }
}

/// 두 구간 사이의 경계 줄 (v1.0.5 설계 §3.4). 왼쪽은 역 이름(이름이 다른 두 노드면 「앞 역 → 뒤 역」), 오른쪽은 판정이다.
/// 고를 수 있으면 「내려서 환승」 스위치(직통 근거가 있으면 「직통 가능」을 곁들임), 통과 고정은 「통과」, 환승 고정은 「환승」이다.
/// 큰 글자·좁은 폭에서는 역 이름과 판정 글이 줄을 바꾸고 스위치는 오른쪽에 붙박는다.
class _BoundaryRow extends ConsumerWidget {
  const _BoundaryRow({required this.from, required this.to, required this.state, required this.value, required this.onChanged});

  final String from;
  final String to;
  final BoundaryState state;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.journey;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final names = ref.watch(legNamesProvider((from, to))).value ?? const <String, String>{};
    final fromName = names[from] ?? '';
    final toName = names[to] ?? '';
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
                          Text(t.boundaryAlight, style: text.bodyMedium),
                          if (call.through) Text(t.boundaryThrough, style: text.labelSmall?.copyWith(color: tokens.textMuted)),
                        ],
                      ),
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

class _StationPicker extends ConsumerStatefulWidget {
  const _StationPicker();

  @override
  ConsumerState<_StationPicker> createState() => _StationPickerState();
}

class _StationPickerState extends ConsumerState<_StationPicker> {
  String _text = '';

  @override
  Widget build(BuildContext context) {
    final t = context.t.journey;
    final value = _text.trim();
    final rows = value.isEmpty ? const <SearchRow>[] : ref.watch(lineSearchProvider(value)).value ?? const <SearchRow>[];
    // 같은 역이 회사마다 따로 있어도 한 줄이다. 이름만 같은 다른 역은 노선으로 구분한다
    final groups = ref.watch(networkProvider).data.nodeGroups;
    final seen = <String>{};
    final stations = [
      for (final row in rows)
        if (row.fromNode case final node? when seen.add(groups[node] ?? node))
          (node: node, name: row.title, line: row.subtitle),
    ];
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
          itemBuilder: (context, index) => ListTile(
            title: Text(stations[index].name),
            subtitle: Text(stations[index].line),
            onTap: () => Navigator.pop(
              context,
              (node: stations[index].node, name: stations[index].name),
            ),
          ),
        ),
      ),
    );
  }
}
