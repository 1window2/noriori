import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import '../../../app/session_providers.dart';
import '../../../app/shown_name.dart';

const _seenKey = 'news_seen';
const _reportKey = 'news_report_seen';

/// 변경 소식 한 번치. 이름은 화면에 바로 쓴다.
final class NewsData {
  const NewsData({required this.items, required this.names, this.changes = const [], this.capped = false});

  final List<NewsItem> items;
  final Map<String, String> names;

  /// 철도망 변경이 [newsHistoryLimit]건을 넘어 최근 것만 담았다.
  final bool capped;

  /// 데이터 정정으로 달라진 기록.
  final List<RideChange> changes;

  bool get isEmpty => items.isEmpty && changes.isEmpty;
}

/// 역 이름은 그 사건 날의 이름이다. 폐역은 마지막 날 이름, 개업은 그날 이름이다.
/// 지금 이름을 쓰면 신호장으로 격하된 역이 「산기아사케 신호장역 폐역」으로 나온다.
Future<NewsData> _named(Ref ref, List<NewsItem> items, List<RideChange> changes, {bool capped = false}) async {
  final reader = ref.watch(packReaderProvider);
  // 역마다 첫 소식이 이름을 정한다. 그날 이름이 없으면 지금 이름이다
  final firsts = <String, NewsItem>{};
  for (final item in items) {
    if (item.node case final node?) firsts.putIfAbsent(node, () => item);
  }
  final answers = await reader.nodeNamesFor([
    for (final MapEntry(key: node, value: item) in firsts.entries)
      (
        ids: [node],
        lineId: item.lineId,
        date: item.kind == NewsKind.stationClosed && DateTime.tryParse(item.date) != null ? dayBefore(item.date) : item.date,
      ),
    (ids: firsts.keys, lineId: null, date: null),
  ]);
  final names = {
    for (final (i, node) in firsts.keys.indexed) node: nameOr(answers[i][node] ?? answers.last[node], node),
  };
  return NewsData(items: items, changes: changes, names: names, capped: capped);
}

/// 설정의 변경 내역이 보이는 철도망 변경의 최대 건수.
const newsHistoryLimit = 200;

/// 지금까지의 소식 전체. 설정의 변경 내역이 쓴다. 철도망 변경은 최근 [newsHistoryLimit]건만 보인다.
/// 기록 변경은 정리가 [keepDays]일 지난 것을 지우므로 따로 자르지 않는다 (ARCHITECTURE §3.4)
final newsHistoryProvider = FutureProvider.autoDispose<NewsData>((ref) async {
  final items = networkNews(ref.watch(networkProvider), ref.watch(todayProvider));
  final reports = await ref.watch(recordQueriesProvider).watchChangeReports().first;
  return _named(
    ref,
    items.take(newsHistoryLimit).toList(),
    [for (final report in reports) ...report.changes],
    capped: items.length > newsHistoryLimit,
  );
});

/// 아직 안 본 소식. 처음 켠 사람에게는 과거 전체가 소식이 아니므로 기준만 남긴다.
final unseenNewsProvider = FutureProvider<NewsData>((ref) async {
  final items = networkNews(ref.watch(networkProvider), ref.watch(todayProvider));
  final store = SettingStore(ref.watch(sessionProvider).db);
  final reports = await ref.watch(recordQueriesProvider).watchChangeReports().first;
  final after = int.tryParse(await store.read(_reportKey) ?? '') ?? 0;
  final changes = [
    for (final report in reports)
      if (report.createdAt > after) ...report.changes,
  ];
  final raw = await store.read(_seenKey);
  if (raw == null) {
    await store.write(_seenKey, _encode(items));
    return NewsData(items: const [], names: const {}, changes: changes);
  }
  final seen = {
    for (final hash in raw.split(','))
      if (hash.isNotEmpty) int.parse(hash, radix: 16),
  };
  return _named(ref, [
    for (final item in items)
      if (!seen.contains(newsHash(item.key))) item,
  ], changes);
});

String _encode(Iterable<NewsItem> items) =>
    [for (final item in items) newsHash(item.key).toRadixString(16)].join(',');

/// 소식을 본 것으로 남긴다. 다음부터 다시 띄우지 않는다.
Future<void> markNewsSeen(WidgetRef ref) async {
  final items = networkNews(ref.read(networkProvider), ref.read(todayProvider));
  final store = SettingStore(ref.read(sessionProvider).db);
  await store.write(_seenKey, _encode(items));
  await store.write(_reportKey, '${ref.read(nowProvider)()}');
}
