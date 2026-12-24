import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/shown_name.dart';
import '../../../app/widgets/nav_tile.dart';
import '../../../app/session_providers.dart';
import '../../../app/widgets/app_bar_title.dart';
import '../../../app/widgets/load_error.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../app/theme/app_theme.dart';
import '../../../i18n/strings.g.dart';
import '../controller/import_controller.dart';

/// 못 맞춘 행을 노선 → 출발역 → 도착역 차례로 직접 고른다 (DESIGN §10.2). 고른 길은 [RowMatched]로 돌려준다.
///
/// 맞추기는 [CsvMatcher.manual]이 한다: 순환 방향과 이설 선로는 자동 맞추기처럼 파일의 거리로 고르고, 갈 수 없는 구간이면
/// 단추를 끈다. 역은 행의 날짜에 선 역을 먼저 보이고, 날짜가 틀렸거나 지금 없는 역을 위해 모든 시기의 역으로 넓힐 수 있다.
class ManualMatchScreen extends ConsumerStatefulWidget {
  const ManualMatchScreen({super.key, required this.index});

  static const path = '/settings/data/import/match';

  /// 계획의 행 번호.
  final int index;

  @override
  ConsumerState<ManualMatchScreen> createState() => _ManualMatchScreenState();
}

enum _Step { line, from, to }

class _ManualMatchScreenState extends ConsumerState<ManualMatchScreen> {
  _Step _step = _Step.line;
  String? _routeId;
  String? _from;
  String? _to;
  String _query = '';
  bool _allEras = false;
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  CsvMatcher _matcher() =>
      ref.read(importControllerProvider.notifier).matcher ??
      CsvMatcher(ref.read(networkProvider), const ImportNames(routes: {}, lines: {}, nodes: {}));

  void _pickRoute(String id) => setState(() {
        _routeId = id;
        _from = null;
        _to = null;
        _step = _Step.from;
      });

  void _pickStop(String node) => setState(() {
        if (_step == _Step.from) {
          _from = node;
          _to = null;
          _step = _Step.to;
        } else {
          _to = node;
        }
      });

  void _back(_Step step) => setState(() {
        _step = step;
        if (step == _Step.line) {
          _from = null;
          _to = null;
        } else if (step == _Step.from) {
          _to = null;
        }
      });

  @override
  Widget build(BuildContext context) {
    final t = context.t.importing;
    final ready = ref.watch(importControllerProvider);
    if (ready is! ImportReady || widget.index >= ready.plan.rows.length) {
      return Scaffold(appBar: AppBar(title: AppBarTitle(t.manualTitle)), body: LoadError.missing(t.manualMissing));
    }
    final row = ready.original.rows[widget.index];
    final network = ref.watch(networkProvider);
    final routeNames = ref.watch(importRouteNamesProvider(_day(row.row)));
    String routeName(String id) => nameIn(routeNames, id);
    final matcher = _matcher();
    final routeId = _routeId;
    final names = routeId == null ? const <String, String>{} : ref.watch(importStopNamesProvider((routeId, _day(row.row)))).value ?? const {};
    final result = routeId != null && _from != null && _to != null
        ? matcher.manual(row.row, routeId: routeId, from: _from!, to: _to!)
        : null;
    final top = [
      _Original(row: row),
      _Steps(
        step: _step,
        labels: [
          routeId == null ? t.stepLine : routeName(routeId),
          _from == null ? t.stepFrom : nameIn(names, _from),
          _to == null ? t.stepTo : nameIn(names, _to),
        ],
        onTap: _back,
      ),
      const Divider(height: 1),
    ];
    final content = switch (_step) {
      _Step.line => _lines(context, matcher, row.row, routeName, network),
      _ => _stops(context, row.row, network, names),
    };
    return Scaffold(
      appBar: AppBar(title: AppBarTitle(t.manualTitle)),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            // 원문 카드와 단계는 위에 고정한다. 높이가 모자라면(좁은 화면·큰 글자) 목록이 한 줄도 남지 않으므로
            // 그때는 둘도 목록과 함께 밀린다
            child: LayoutBuilder(
              builder: (context, box) {
                final tight = box.maxHeight < 420 * MediaQuery.textScalerOf(context).scale(1);
                final list = CustomScrollView(
                  slivers: [
                    if (tight) SliverList.list(children: top),
                    ...content,
                  ],
                );
                return tight
                    ? list
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [...top, Expanded(child: list)],
                      );
              },
            ),
          ),
          _Bar(
            summary: _from == null
                ? t.manualNone
                : '${nameIn(names, _from)} → ${_to == null ? '…' : nameIn(names, _to)}'
                    '${result is RowMatched ? ' · ${kmLabel(result.meters)} km' : ''}',
            blocked: result is RowMissed ? t.manualNoPath : null,
            onConfirm: result is RowMatched ? () => context.pop(result) : null,
          ),
        ],
      ),
    );
  }

  static String? _day(CsvRide row) => row.dateInput == null ? null : DateSpan.parse(row.dateInput!).lo;

  List<Widget> _lines(BuildContext context, CsvMatcher matcher, CsvRide row, String Function(String) routeName, Network network) {
    final t = context.t.importing;
    final query = _query.trim();
    final candidates = matcher.routeCandidates(row);
    final List<String> shown;
    if (query.isEmpty) {
      shown = candidates;
    } else {
      final hits = [
        for (final id in network.routes.keys)
          // 다른 찾기와 같이 장음 기호(Ō)·가나·대소문자를 같게 본다
          if (matchesStationQuery(query, [routeName(id)])) id,
      ];
      // 후보가 앞이다
      shown = [...candidates.where(hits.contains), ...hits.where((id) => !candidates.contains(id))];
    }
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(pageGutter, 8, pageGutter, 4),
          child: TextField(
            controller: _search,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: t.searchHint,
              border: const OutlineInputBorder(),
              isDense: true,
            ),
            onChanged: (value) => setState(() => _query = value),
          ),
        ),
      ),
      if (query.isEmpty && candidates.isNotEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(pageGutter, 8, pageGutter, 0),
            child: Text(t.candidates, style: Theme.of(context).textTheme.labelLarge),
          ),
        ),
      if (shown.isEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: NoticeText(query.isEmpty ? t.searchHint : t.noLines, textAlign: TextAlign.center),
          ),
        )
      else
        SliverList.builder(
          itemCount: shown.length,
          itemBuilder: (context, at) {
            final id = shown[at];
            return ListTile(
              title: NoWidowText(routeName(id)),
              trailing: const Icon(Icons.chevron_right),
              selected: id == _routeId,
              onTap: () => _pickRoute(id),
            );
          },
        ),
    ];
  }

  List<Widget> _stops(BuildContext context, CsvRide row, Network network, Map<String, String> names) {
    final t = context.t.importing;
    final routeId = _routeId!;
    final date = row.dateInput == null ? null : DateSpan.parse(row.dateInput!);
    bool open(NetStop stop) => date == null
        ? !stop.period.ended
        : const {PeriodState.yes, PeriodState.maybe}.contains(stateOfPeriod(date, stop.period));
    final seen = <String>{};
    final all = [
      for (final stop in network.stops(routeId))
        if (seen.add(stop.node)) stop,
    ];
    final dated = all.where(open).toList();
    // 그날 선 역이 하나도 없으면 막다른 길이 되지 않게 모든 시기로 보인다
    final wide = _allEras || dated.length < 2;
    final stops = wide ? all : dated;
    // 시기 전환은 목록의 첫 줄이다: 좁은 화면에서 고정 영역을 늘리지 않는다
    return [
      SliverToBoxAdapter(
        child: SwitchListTile(
          title: Text(t.allEras),
          subtitle: NoticeText(t.allErasHint),
          value: wide,
          onChanged: dated.length < 2 ? null : (value) => setState(() => _allEras = value),
        ),
      ),
      SliverList.builder(
        itemCount: stops.length,
        itemBuilder: (context, at) {
          final stop = stops[at];
          final node = stop.node;
          final chosen = node == _from || node == _to;
          return ListTile(
            title: NoWidowText(nameIn(names, node)),
            subtitle: stop.kmCum == null ? null : Text('${stop.kmCum!.toStringAsFixed(1)} km'),
            trailing: chosen ? const Icon(Icons.check) : null,
            selected: chosen,
            onTap: () => _pickStop(node),
          );
        },
      ),
    ];
  }
}

/// 위에 고정한 파일 원문. 길게 눌러 복사할 수 있고, 못 맞춘 까닭을 글과 아이콘으로 붙인다.
class _Original extends StatelessWidget {
  const _Original({required this.row});

  final ImportRow row;

  @override
  Widget build(BuildContext context) {
    final t = context.t.importing;
    final theme = Theme.of(context);
    final result = row.result;
    final reason = switch (result) {
      RowMissed(reason: MissReason.line) => t.missLine,
      RowMissed(reason: MissReason.station) => t.missStation,
      RowMissed(reason: MissReason.path) => t.missPath,
      _ => null,
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(pageGutter, 8, pageGutter, 4),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(t.manualOriginal, style: theme.textTheme.labelMedium),
                  if (reason != null)
                    Chip(
                      avatar: const Icon(Icons.help_outline, size: 18),
                      label: Text(reason),
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                ],
              ),
              // 긴 행도 두 줄까지만 차지한다(좁은 화면·큰 글자에서 목록 자리를 남긴다). 길게 눌러 고르거나 밀어서 나머지를 본다
              SelectableText(row.row.raw, style: theme.textTheme.bodyMedium, maxLines: 2),
            ],
          ),
        ),
      ),
    );
  }
}

/// 단계 표시: 노선 › 출발역 › 도착역. 지난 단계를 누르면 그 단계로 돌아간다.
class _Steps extends StatelessWidget {
  const _Steps({required this.step, required this.labels, required this.onTap});

  final _Step step;
  final List<String> labels;
  final void Function(_Step step) onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final (at, value) in _Step.values.indexed) ...[
            if (at > 0) Text('›', style: theme.textTheme.titleMedium),
            // 지금 단계는 옅은 바탕의 진한 글, 지난 단계는 누를 수 있는 파란 글, 남은 단계는 흐린 글이다. 지금 단계도 누를 것은 없어
            // 꺼진 단추지만 꺼진 색(회색)으로 두면 남은 단계와 가려지지 않는다
            Semantics(
              selected: value == step,
              child: TextButton(
                style: value == step
                    ? TextButton.styleFrom(disabledForegroundColor: context.tokens.text, disabledBackgroundColor: context.tokens.lineRiddenSoft)
                    : null,
                onPressed: value.index < step.index ? () => onTap(value) : null,
                child: Text(
                  labels[at],
                  style: TextStyle(fontWeight: value == step ? FontWeight.bold : FontWeight.normal),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 아래 고정 막대: 고른 구간 요약과 「이 구간으로」. 갈 수 없는 구간이면 까닭을 적고 단추를 끈다.
class _Bar extends StatelessWidget {
  const _Bar({required this.summary, required this.blocked, required this.onConfirm});

  final String summary;
  final String? blocked;
  final VoidCallback? onConfirm;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // 목록과 막대의 경계는 그림자만으로는 흐리다. 위에 1px 선을 긋는다(시뮬레이터 화면 점검 2026-12-16)
    return Material(
      elevation: 3,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Divider(height: 1),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(pageGutter, 8, pageGutter, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  NoWidowText(summary, style: theme.textTheme.bodyLarge),
                  if (blocked != null)
                    Row(
                      spacing: 6,
                      children: [
                        Icon(Icons.block, size: 18, color: theme.colorScheme.error),
                        Expanded(
                            child: NoticeText(blocked!, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.error))),
                      ],
                    ),
                  FilledButton(onPressed: onConfirm, child: Text(context.t.importing.manualConfirm)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
