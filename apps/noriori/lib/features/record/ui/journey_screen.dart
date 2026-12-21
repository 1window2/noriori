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
  const JourneyScreen({super.key});

  @override
  ConsumerState<JourneyScreen> createState() => _JourneyScreenState();
}

class _JourneyScreenState extends ConsumerState<JourneyScreen> with GuardedWrite {
  _Station? _from;
  _Station? _to;
  late String? _date = ref.read(todayProvider);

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

  Future<void> _save(Journey journey) async {
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final t = context.t;
    final commands = ref.read(journeyCommandsProvider);
    final change = await commands.save(journey, title: '${_from!.name} → ${_to!.name}', date: _date);
    if (change == null) {
      if (mounted) await showUnridable(context, t.session.unridableSave);
      return;
    }
    if (mounted) router.go('/record');
    showUndoSnack(
      messenger,
      message: t.journey.saved(n: journey.legs.length),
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
          const Divider(height: 1),
          if (journey != null) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 4),
              child: Text('${kmLabel(journey.meters)} km', style: text.titleLarge),
            ),
            for (final leg in journey.legs)
              _LegRow(line: book.lines[leg.lineId] ?? leg.lineId, leg: leg),
            Padding(
              padding: const EdgeInsets.all(24),
              child: FilledButton(onPressed: writing ? null : () => guarded(() => _save(journey), failed: context.t.session.saveFailed), child: Text(t.save)),
            ),
          ] else if (from != null && to != null)
            Padding(padding: const EdgeInsets.all(24), child: Center(child: Text(t.none))),
        ],
      ),
    );
  }
}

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
