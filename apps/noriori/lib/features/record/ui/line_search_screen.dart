import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/session_providers.dart';
import '../../../app/widgets/guarded_write.dart';
import '../../../app/widgets/load_error.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../app/widgets/undo_snack.dart';
import '../../../i18n/strings.g.dart';
import '../controller/line_search_controller.dart';
import '../controller/recent_search_controller.dart';
import '../controller/record_session_controller.dart';

/// 노선과 역 검색. 고르면 역 선택기로 간다.
class LineSearchScreen extends ConsumerStatefulWidget {
  const LineSearchScreen({super.key});

  @override
  ConsumerState<LineSearchScreen> createState() => _LineSearchScreenState();
}

class _LineSearchScreenState extends ConsumerState<LineSearchScreen> with GuardedWrite {
  String _text = '';

  /// 검색 입력 칸. 지우기 단추가 쓴다
  final _field = TextEditingController();

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  Future<void> _open(SearchRow row) => guarded(() async {
        final recent = ref.read(recentSearchProvider.notifier);
        final service = row.serviceId;
        if (service != null) {
          unawaited(recent.record(row));
          unawaited(context.push('/service/$service'));
          return;
        }
        await ref.read(recordSessionProvider.notifier).open(
              lineId: row.lineId,
              routeId: row.routeId,
              fromNode: row.fromNode,
              focusNode: row.focusNode,
            );
        // 연 결과만 최근 검색에 남는다. 지도 단추와 여러 노선 기록은 남기지 않는다
        unawaited(recent.record(row));
        if (mounted) unawaited(context.push('/record/session'));
      }, failed: context.t.session.saveFailed);

  void _remove(RecentSearch item) {
    final messenger = ScaffoldMessenger.of(context);
    final t = context.t;
    final recent = ref.read(recentSearchProvider.notifier);
    final previous = recent.remove(item);
    showUndoSnack(messenger, message: t.search.recentRemoved, undoLabel: t.record.undo, onUndo: () => recent.restore(previous));
  }

  void _clearRecent() {
    final messenger = ScaffoldMessenger.of(context);
    final t = context.t;
    final recent = ref.read(recentSearchProvider.notifier);
    final previous = recent.clearAll();
    showUndoSnack(messenger, message: t.search.recentCleared, undoLabel: t.record.undo, onUndo: () => recent.restore(previous));
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t.search;
    final results = _text.trim().isEmpty ? null : ref.watch(lineSearchProvider(_text.trim()));
    final scaler = MediaQuery.textScalerOf(context);
    final theme = Theme.of(context);
    final recent = ref.watch(recentSearchProvider);
    return Scaffold(
      appBar: AppBar(
        // 큰 글자에서 입력 글이 위아래로 잘리지 않게 높인다 (10-2회차 B6)
        toolbarHeight: math.max(kToolbarHeight, scaler.scale(16) * 1.4 + 24),
        title: TextField(
          controller: _field,
          autofocus: true,
          autocorrect: false,
          // enableSuggestions: false는 안드로이드에서 visiblePassword 입력이 되어 Gboard가 한국어·일본어를 끈다
          decoration: InputDecoration(
            hintText: t.hint,
            border: InputBorder.none,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(vertical: 8),
            // 적은 글을 한 번에 지운다 (10-2회차 B6)
            suffixIcon: _text.isEmpty
                ? null
                : IconButton(
                    tooltip: MaterialLocalizations.of(context).clearButtonTooltip,
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      _field.clear();
                      setState(() => _text = '');
                    },
                  ),
          ),
          onChanged: (value) => setState(() => _text = value),
        ),
      ),
      body: switch (results) {
        null => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListTile(
                leading: const Icon(Icons.alt_route),
                title: Text(context.t.journey.title),
                subtitle: Text(context.t.journey.hint),
                onTap: () => context.push('/journey'),
              ),
              if (recent.isEmpty)
                Expanded(child: _Message(t.prompt))
              else ...[
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 16, end: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          t.recent,
                          style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                        ),
                      ),
                      IconButton(
                        tooltip: t.clearRecent,
                        style: _fullTarget,
                        icon: const Icon(Icons.delete_outline),
                        onPressed: _clearRecent,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    itemCount: recent.length,
                    itemBuilder: (context, index) {
                      final item = recent[index];
                      return _ResultTile(
                        key: ValueKey(item.key),
                        row: item.row,
                        leading: Icon(Icons.history, size: 20, color: theme.colorScheme.onSurfaceVariant),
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
              ],
            ],
          ),
        AsyncValue(hasValue: true, value: final rows?) when rows.isEmpty => _Message(t.none),
        AsyncValue(hasValue: true, value: final rows?) => ListView.builder(
            itemCount: rows.length,
            itemBuilder: (context, index) {
              final row = rows[index];
              return _ResultTile(row: row, onTap: () => _open(row));
            },
          ),
        AsyncValue(hasError: true, :final error) => LoadError(error, onRetry: () => ref.invalidate(lineSearchProvider(_text.trim()))),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

/// 작은 아이콘이어도 누르는 자리는 48dp다.
final _fullTarget = IconButton.styleFrom(minimumSize: const Size.square(48), tapTargetSize: MaterialTapTargetSize.padded);

/// 찾기 결과와 최근 검색이 같이 쓰는 한 줄. 역(열람 전용 역은 그 자리)은 지도 단추가 붙는다.
class _ResultTile extends ConsumerWidget {
  const _ResultTile({super.key, required this.row, required this.onTap, this.leading, this.remove});

  final SearchRow row;
  final VoidCallback onTap;
  final Widget? leading;

  /// 최근 검색의 지우기 단추.
  final Widget? remove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t;
    // 역 결과(열람 전용 역은 그 자리)는 지도에서 그 역으로 바로 갈 수 있다 (사용자 요청 2026-11-16)
    final map = switch (row.fromNode ?? row.focusNode) {
      null => null,
      final node => IconButton(
          tooltip: t.search.showOnMap,
          style: _fullTarget,
          icon: const Icon(Icons.map_outlined),
          onPressed: () {
            ref.read(mapFocusProvider.notifier).focus(node);
            context.go('/map');
          },
        ),
    };
    final buttons = [?map, ?remove];
    return ListTile(
      leading: leading,
      title: NoWidowText(row.title),
      subtitle: NoWidowText(
        row.serviceId == null ? row.subtitle : [t.service.kind, if (row.subtitle.isNotEmpty) row.subtitle].join(' · '),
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

class _Message extends StatelessWidget {
  const _Message(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(padding: const EdgeInsets.all(24), child: Text(text)),
      );
}
