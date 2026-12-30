import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori_core/noriori_core.dart' show SpotLine, SpotService, SpotTrain, SpotlightRef;

import '../../../app/session_providers.dart';
import '../../../app/spotlight_provider.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/guarded_write.dart';
import '../../../app/widgets/load_error.dart';
import '../../../app/widgets/pills.dart' show KindTag;
import '../../../app/widgets/text_rules.dart';
import '../../../app/widgets/two_step_clear.dart';
import '../../../app/widgets/undo_snack.dart';
import '../../../i18n/strings.g.dart';
import '../controller/journey_display.dart' show serviceNamesProvider;
import '../controller/line_search_controller.dart';
import '../controller/recent_search_controller.dart';
import '../controller/record_session_controller.dart';
import '../controller/station_detail_controller.dart' show StationTarget, stationPanelProvider;
import 'line_mark.dart';
import 'spotlight_button.dart';
import 'station_actions.dart' show openService, openTrain;

/// 노선과 역 검색. 고르면 역 선택기로 간다.
///
/// [onPick]을 주면 고르기 전용이다(기록 수정의 노선 변경): 여러 노선 기록·지도 단추·운행 계통·열차를 빼고,
/// 역 선택기를 열지 않고 최근 검색에도 남기지 않고 고른 줄만 넘긴다.
class LineSearchScreen extends ConsumerStatefulWidget {
  const LineSearchScreen({super.key, this.onPick});

  final ValueChanged<SearchRow>? onPick;

  @override
  ConsumerState<LineSearchScreen> createState() => _LineSearchScreenState();
}

/// 지도로 떠날 때 뜨는 검색 화면의 상태.
typedef _Left = ({String text, double offset});

class _LineSearchScreenState extends ConsumerState<LineSearchScreen> with GuardedWrite {
  late String _text = _left?.text ?? '';

  /// 검색 입력 칸. 지우기 단추가 쓴다
  late final _field = TextEditingController(text: _left?.text);

  /// 지도에서 돌아왔으면 떠날 때의 검색어와 굴린 자리다. 키보드는 올리지 않는다.
  _Left? _left;
  VoidCallback? _release;

  /// 결과 목록과 최근 검색 목록은 하나만 떠 있다. 검색어가 바뀌면 맨 위부터 본다.
  late ScrollController _list = ScrollController(initialScrollOffset: _left?.offset ?? 0);

  @override
  void initState() {
    super.initState();
    if (widget.onPick != null) return;
    final back = ref.read(spotlightReturnProvider);
    _left = back.take('search');
    _release = back.keep('search', () => (text: _field.text, offset: _list.hasClients ? _list.offset : 0.0));
  }

  void _type(String text) {
    // 옛 목록은 이 프레임까지 붙어 있다
    final before = _list;
    WidgetsBinding.instance.addPostFrameCallback((_) => before.dispose());
    setState(() {
      _text = text;
      _list = ScrollController();
    });
  }

  /// 최근 검색을 모두 비우는 휴지통. 다른 일을 하면 묻던 것을 거둔다
  final _clear = GlobalKey<TwoStepClearState>();

  @override
  void dispose() {
    _release?.call();
    _list.dispose();
    _field.dispose();
    super.dispose();
  }

  Future<void> _open(SearchRow row) {
    _clear.currentState?.cancel();
    if (widget.onPick case final pick?) {
      pick(row);
      return Future.value();
    }
    return _openSession(row);
  }

  Future<void> _openSession(SearchRow row) => guarded(() async {
        final recent = ref.read(recentSearchProvider.notifier);
        final service = row.serviceId, train = row.trainId;
        if (service != null || train != null || row.isolated) {
          unawaited(recent.record(row));
          if (service != null) {
            openService(context, service);
          } else if (train != null) {
            openTrain(context, train);
          } else {
            await showIsolatedArchive(context, row);
          }
          return;
        }
        await ref.read(recordSessionProvider.notifier).open(
              lineId: row.lineId,
              routeId: row.routeId,
              fromNode: row.fromNode,
              focusNode: row.focusNode,
              dateUnknown: row.dim,
            );
        // 연 결과만 최근 검색에 남는다. 지도 단추와 여러 노선 기록은 남기지 않는다
        unawaited(recent.record(row));
        if (mounted) unawaited(context.push('/record/session'));
      }, failed: context.t.app.loadFailed);

  void _remove(RecentSearch item) {
    _clear.currentState?.cancel();
    final messenger = ScaffoldMessenger.of(context);
    final t = context.t;
    final recent = ref.read(recentSearchProvider.notifier);
    final previous = recent.remove(item);
    showUndoSnack(messenger, message: t.search.recentRemoved, undoLabel: t.record.undo, onUndo: () async => recent.restore(previous));
  }

  void _clearRecent() {
    final messenger = ScaffoldMessenger.of(context);
    final t = context.t;
    final recent = ref.read(recentSearchProvider.notifier);
    final previous = recent.clearAll();
    showUndoSnack(messenger, message: t.search.recentCleared, undoLabel: t.record.undo, onUndo: () async => recent.restore(previous));
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t.search;
    final results = _text.trim().isEmpty ? null : ref.watch(lineSearchProvider(_text.trim()));
    final theme = Theme.of(context);
    final picking = widget.onPick != null;
    // 고르기 전용이면 운행 계통·열차 줄은 뺀다. 기록 수정은 노선의 역을 고른다
    final recent = [
      for (final item in ref.watch(recentSearchProvider))
        if (!picking || item.row.picksLine) item,
    ];
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _field,
          autofocus: _left == null,
          autocorrect: false,
          // enableSuggestions: false는 안드로이드에서 visiblePassword 입력이 되어 Gboard가 한국어·일본어를 끈다
          // 글을 치면 지우기 단추가 생겨 칸이 높아진다. 위 정렬(기본)이면 글이 그만큼 위로 튄다
          textAlignVertical: TextAlignVertical.center,
          decoration: InputDecoration(
            hintText: t.hint,
            border: InputBorder.none,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(vertical: 8),
            // 적은 글을 한 번에 지운다
            suffixIcon: _text.isEmpty
                ? null
                : IconButton(
                    tooltip: MaterialLocalizations.of(context).clearButtonTooltip,
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      _field.clear();
                      _type('');
                    },
                  ),
          ),
          onChanged: (value) {
            _clear.currentState?.cancel();
            _type(value);
          },
        ),
      ),
      body: switch (results) {
        null => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!picking)
                ListTile(
                  leading: const Icon(Icons.alt_route),
                  title: Text(context.t.journey.title),
                  subtitle: NoticeText(context.t.journey.hint),
                  onTap: () {
                    _clear.currentState?.cancel();
                    context.push('/journey');
                  },
                ),
              if (recent.isEmpty)
                Expanded(child: _Message(t.prompt))
              else ...[
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 24, end: 12),
                  child: Row(
                    children: [
                      Icon(Icons.history, size: 20, color: theme.colorScheme.onSurfaceVariant),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          t.recent,
                          style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                        ),
                      ),
                      TwoStepClear(key: _clear, label: t.clearRecent, confirmLabel: t.clearRecentConfirm, onClear: _clearRecent),
                    ],
                  ),
                ),
                Expanded(
                  child: NotificationListener<ScrollStartNotification>(
                    onNotification: (_) {
                      _clear.currentState?.cancel();
                      return false;
                    },
                    child: ListView.builder(
                      controller: _list,
                      itemCount: recent.length,
                      itemBuilder: (context, index) {
                        final item = recent[index];
                        return _ResultTile(
                          key: ValueKey(item.key),
                          row: item.row,
                          showMap: !picking,
                          remove: IconButton(
                            tooltip: t.removeRecent,
                            iconSize: 18,
                            style: _fullTarget,
                            icon: const Icon(Icons.close),
                            onPressed: () => _remove(item),
                          ),
                          onTap: () => _open(item.row),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ],
          ),
        AsyncValue(hasValue: true, value: final found?) => switch ([
            for (final row in found)
              if (!picking || row.picksLine) row,
          ]) {
            [] => _Message(t.none),
            final rows => ListView.builder(
                key: ObjectKey(_list),
                controller: _list,
                itemCount: rows.length,
                itemBuilder: (context, index) {
                  final row = rows[index];
                  return _ResultTile(row: row, showMap: !picking, onTap: () => _open(row));
                },
              ),
          },
        AsyncValue(hasError: true, :final error) => LoadError(error, onRetry: () => ref.invalidate(lineSearchProvider(_text.trim()))),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

/// 이름과 그 뒤의 종별 표시(하루카 「특급」). 이름은 낱말 사이에서 접히고 표시는 마지막 낱말 뒤에 붙는다.
class TaggedTitle extends StatelessWidget {
  const TaggedTitle(this.title, {super.key, required this.tag, this.style});

  final String title;
  final String? tag;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Text.rich(
        TextSpan(children: [TextSpan(text: noWidow(title)), if (tag case final label?) KindTag.span(label)]),
        style: style,
      );
}

/// 이어지는 역도 노선도 없는 열람 전용 항목. 갈 화면이 없어 이름·기간·「기록 불가」만 짧은 시트로 보인다.
Future<void> showIsolatedArchive(BuildContext context, SearchRow row) => showModalBottomSheet<void>(
      context: context,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      showDragHandle: true,
      builder: (context) {
        final t = context.t.search;
        final text = Theme.of(context).textTheme;
        final muted = text.bodyMedium?.copyWith(color: context.tokens.textMuted);
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 6,
              children: [
                NoWidowText(row.title, style: text.titleLarge),
                if (row.archivePeriod case final period? when period.isNotEmpty) Text(period, style: muted?.copyWith(fontFeatures: tabularFigures)),
                Text(t.notRecordable, style: muted),
              ],
            ),
          ),
        );
      },
    );

/// 작은 아이콘이어도 누르는 자리는 48dp다.
final _fullTarget = IconButton.styleFrom(minimumSize: const Size.square(48), tapTargetSize: MaterialTapTargetSize.padded);

/// 찾기 결과와 최근 검색이 같이 쓰는 한 줄. 역(열람 전용 역은 그 자리)은 그 역으로 가는 지도 단추가, 노선·운행 계통·열차는 스포트라이트 단추가 붙는다.
class _ResultTile extends ConsumerWidget {
  const _ResultTile({super.key, required this.row, required this.onTap, this.remove, this.showMap = true});

  final SearchRow row;

  /// 지도 단추를 단다. 고르기 전용 검색에서는 달지 않는다(지도로 가면 고르던 화면을 떠난다).
  final bool showMap;
  final VoidCallback onTap;

  /// 최근 검색의 지우기 단추. 있으면 줄 끝 여백을 머리줄과 같게 해 ×가 휴지통과 한 세로줄에 선다.
  final Widget? remove;

  /// 이 줄이 노선·운행 계통·열차면 지도에 비출 대상이다. 지도에 선이 없는 노선에는 단추를 달지 않는다.
  SpotlightRef? _spotOf(WidgetRef ref) {
    if (!showMap || row.isolated) return null;
    if (row.serviceId case final id?) return SpotService(id);
    if (row.trainId case final id?) return SpotTrain(id);
    if (row.fromNode != null || row.focusNode != null || row.lineId.isEmpty) return null;
    return ref.watch(unmappedLinesProvider).value?.contains(row.lineId) ?? true ? null : SpotLine(row.lineId);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t;
    // 역 결과(열람 전용 역은 그 자리)는 지도에서 그 역으로 바로 갈 수 있다 (사용자 요청 2026-11-16). 좌표를 모르는 역은 지도에 점이 없어 단추가 없다
    final spot = _spotOf(ref);
    final map = spot != null
        ? SpotlightButton(
            label: t.spotlight.mapOf(name: row.title),
            size: 24,
            onPressed: () => openSpotlight(context, ref, MapSpotlightTarget(ref: spot)),
          )
        : switch (showMap && row.hasPosition ? row.fromNode ?? row.focusNode : null) {
      null => null,
      final node => IconButton(
          tooltip: t.search.showOnMap,
          style: _fullTarget,
          icon: const Icon(Icons.map_outlined),
          onPressed: () {
            exitSpotlight(ref);
            ref.read(mapFocusProvider.notifier).focus(node);
            // 열람 전용 역은 자리만 가까운 역이고, 상세는 그 역의 것이다
            ref.read(stationPanelProvider.notifier).open(StationTarget(row.kind == 'archive' ? row.id ?? node : node));
            context.go('/map');
          },
        ),
    };
    // 역 줄은 그 역에 서는 운행 계통 기호를 지도 단추 왼쪽에 오른쪽 맞춤으로 단다 (1.1.0 검색 배지)
    final node = row.serviceId == null ? row.fromNode ?? row.focusNode : null;
    final badges = node == null ? null : _StationBadges(node: node, lineId: row.lineId, dim: row.dim, most: remove == null ? 3 : 1);
    final buttons = [?badges, ?map, ?remove];
    // 지금 서지 않는 노선의 역 줄은 흐리게 적는다 (DESIGN §5.4 「그날 원칙」). 누를 수 있는 줄이라 이름은 읽히는 색이다
    final dim = row.dim ? TextStyle(color: context.tokens.textClosed) : null;
    final dimName = row.dim ? TextStyle(color: context.tokens.textMuted) : null;
    return ListTile(
      contentPadding: remove == null ? null : const EdgeInsetsDirectional.only(start: 24, end: 12),
      title: switch (row.tag) {
        null => NoWidowText(row.title, style: dimName),
        final tag => TaggedTitle(row.title, tag: tag),
      },
      subtitle: NamesText(
        [
          if (row.serviceId != null) t.service.kind else if (row.trainId != null) t.train.kind,
          if (row.subtitle.isNotEmpty) row.subtitle,
        ].join(' · '),
        style: dim,
      ),
      trailing: switch (buttons) {
        [] => null,
        [final only] => only,
        _ => Row(mainAxisSize: MainAxisSize.min, children: buttons),
      },
      onTap: onTap,
    );
  }
}

/// 역 줄의 기호(노선 자신의 것 먼저, 다음은 운행 계통): [most]개까지, 넘으면 같은 크기의 중립 「+n」. 좁은 폭·큰 글자에서는 줄 폭의 30% 안에 드는 만큼만 보이고
/// 나머지를 「+n」에 센다. 흐린 줄은 기호도 흐리게 둔다. 읽는 동안·계통이 없으면 아무것도 그리지 않는다.
class _StationBadges extends ConsumerWidget {
  const _StationBadges({required this.node, required this.lineId, required this.dim, required this.most});

  /// 한 줄에 보일 기호의 최대 수. 지우기 단추까지 붙는 최근 검색의 줄은 하나만 보여 역 이름의 자리를 남긴다.
  final int most;

  final String node;
  final String lineId;
  final bool dim;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final badges = ref.watch(stationBadgesProvider((node: node, lineId: lineId, dim: dim))).value ?? const <StationBadge>[];
    if (badges.isEmpty) return const SizedBox.shrink();
    final names = ref.watch(serviceNamesProvider).value ?? const <String, String>{};
    const gap = 4.0;
    final room = MediaQuery.sizeOf(context).width * 0.3;
    final more = MoreMark.widthOf(context, count: badges.length);
    // [i]번째 기호와 다음 기호(또는 「+n」) 사이
    double between(int i) => [badges[i], ?badges.elementAtOrNull(i + 1)].map((b) => LineMark.gapBeside(context, b.emblem, gap)).reduce(math.max);
    final shown = <StationBadge>[];
    var used = 0.0;
    for (final (i, badge) in badges.indexed) {
      if (shown.length == most) break;
      final w = LineMark.widthOf(context, code: badge.code, shape: badge.shape, emblem: badge.emblem) + between(i);
      // 뒤에 더 있으면 「+n」 자리를 남긴다
      final tail = i + 1 < badges.length ? more + gap : 0;
      if (shown.isNotEmpty && used + w + tail > room) break;
      shown.add(badge);
      used += w;
    }
    final rest = badges.length - shown.length;
    return Opacity(
      opacity: dim ? 0.45 : 1,
      child: Padding(
        padding: const EdgeInsets.only(right: 4),
        child: Row(
          key: ValueKey('station-badges-$node-$lineId'),
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, badge) in shown.indexed) ...[
              LineMark(code: badge.code, shape: badge.shape, emblem: badge.emblem, color: badge.color, name: names[badge.id]),
              if (i + 1 < shown.length || rest > 0) SizedBox(width: between(i)),
            ],
            if (rest > 0) MoreMark(count: rest),
          ],
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(padding: const EdgeInsets.all(24), child: NoticeText(text, textAlign: TextAlign.center)),
      );
}
