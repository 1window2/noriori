import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/date_text.dart';
import '../../../app/session_providers.dart';
import '../../../app/shown_name.dart';
import '../../../app/widgets/app_bar_title.dart';
import '../../../app/widgets/load_error.dart';
import '../../../app/widgets/nav_tile.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';
import '../controller/news_controller.dart';

String _describe(BuildContext context, WidgetRef ref, NewsItem item, NewsData data) {
  final t = context.t.news;
  final line = nameIn(ref.watch(nameBookProvider).lines, item.lineId);
  final station = nameIn(data.names, item.node);
  final km = kmLabel(item.meters);
  // 다 탔던 노선이 연장되면 남은 거리가 새 구간과 같다
  final score = ref.watch(scoreTableProvider(const BasisCurrent())).value?.byLine[item.lineId];
  final reopened = score != null && score.started && score.remainingMeters == item.meters;
  return switch (item.kind) {
    NewsKind.lineOpened when reopened => t.lineReopened(line: line, km: km),
    NewsKind.lineOpened => t.lineOpened(line: line, km: km),
    NewsKind.lineClosed => t.lineClosed(line: line, km: km),
    NewsKind.stationOpened => t.stationOpened(station: station, line: line),
    NewsKind.stationClosed => t.stationClosed(station: station, line: line),
  };
}

/// 노선이나 역이 새로 생기거나 없어졌으면 앱을 열 때 한 번 보여 준다 (사용자 결정, 2026-11-03).
class NewsGate extends ConsumerStatefulWidget {
  const NewsGate({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<NewsGate> createState() => _NewsGateState();
}

class _NewsGateState extends ConsumerState<NewsGate> {
  bool _asked = false;

  Future<void> _show(NewsData data) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _NewsDialog(data: data),
    );
    if (!mounted) return;
    await markNewsSeen(ref);
    if (mounted) ref.invalidate(unseenNewsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(unseenNewsProvider).value;
    if (data != null && !data.isEmpty && !_asked) {
      _asked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _show(data);
      });
    }
    return widget.child;
  }
}

String _changed(BuildContext context, WidgetRef ref, RideChange change) {
  final t = context.t.news;
  // 이 판에서 사라진 노선은 저장된 이름이다. 그것도 내부 ID나 다른 언어의 「이름 없음」이면 지금 언어의 「이름 없음」이다
  final line = ref.watch(nameBookProvider).lines[change.lineId] ?? savedName(change.label, change.lineId);
  final before = change.before;
  final after = change.after;
  if (change.statusChanged || change.dateChanged || before == null || after == null) {
    return t.rideReview(line: line);
  }
  return t.rideDistance(line: line, before: kmLabel(before * 100), after: kmLabel(after * 100));
}

class _NewsDialog extends ConsumerWidget {
  const _NewsDialog({required this.data});

  final NewsData data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.news;
    final changes = data.changes.take(4).toList();
    final items = data.items.take(6).toList();
    final more = data.changes.length - changes.length + data.items.length - items.length;
    final text = Theme.of(context).textTheme;
    return AlertDialog(
      scrollable: true,
      title: Text(t.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          for (final change in changes) NoWidowText(_changed(context, ref, change), style: text.bodyMedium),
          for (final item in items)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                NoWidowText(_describe(context, ref, item, data), style: text.bodyMedium),
                Text(dateText(context.t, item.date), style: text.bodySmall),
              ],
            ),
          if (more > 0) Text(t.more(n: more), style: text.bodySmall),
        ],
      ),
      actions: [FilledButton(onPressed: () => Navigator.pop(context), child: Text(t.ok))],
    );
  }
}

/// 설정의 변경 내역. 기록 변경과 철도망 변경을 두 갈래로 나눈다.
/// 보관 기간(최근 [keepDays]일)은 기록 변경에만 해당한다. 철도망 변경은 데이터에서 다시 만들므로 기간이 없고 건수만 자른다.
class NewsHistoryScreen extends ConsumerWidget {
  const NewsHistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.news;
    final text = Theme.of(context).textTheme;
    Widget head(String title, String? caption) => Padding(
          padding: const EdgeInsets.fromLTRB(pageGutter, 16, pageGutter, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 2,
            children: [
              Semantics(header: true, child: Text(title, style: text.titleSmall)),
              if (caption != null) Text(caption, style: text.bodySmall),
            ],
          ),
        );
    List<Widget> rows(Iterable<Widget> tiles) => [
          for (final (i, tile) in tiles.indexed) ...[
            if (i > 0) const Divider(height: 1),
            tile,
          ],
        ];
    return Scaffold(
      appBar: AppBar(title: AppBarTitle(t.history)),
      body: switch (ref.watch(newsHistoryProvider)) {
        AsyncValue(hasValue: true, value: final data?) => ListView(
            padding: EdgeInsets.only(bottom: 24 + MediaQuery.paddingOf(context).bottom),
            children: [
              // 기록 변경이 없으면 갈래째 숨긴다
              if (data.changes.isNotEmpty) ...[
                head(t.recordChanges, t.keep(days: keepDays)),
                ...rows([for (final change in data.changes) ListTile(title: NoWidowText(_changed(context, ref, change)))]),
                const SizedBox(height: 8),
              ],
              head(t.networkChanges, data.capped ? t.latest(n: newsHistoryLimit) : null),
              ...rows([
                for (final item in data.items)
                  ListTile(
                    title: NoWidowText(_describe(context, ref, item, data)),
                    subtitle: Text(dateText(context.t, item.date)),
                  ),
              ]),
            ],
          ),
        AsyncValue(hasError: true, :final error) => LoadError(error, onRetry: () => ref.invalidate(newsHistoryProvider)),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}
