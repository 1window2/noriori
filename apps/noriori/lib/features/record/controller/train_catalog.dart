import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart' show RideSummary;

import '../../../app/session_providers.dart';
import '../../../app/shown_name.dart';
import '../../../i18n/strings.g.dart';

/// 애칭 열차 한 줄에 적는 것 (DESIGN §2.13): 이름, 종별, 대표 구간.
final class TrainCard {
  const TrainCard({required this.id, required this.name, required this.kind, required this.tag, required this.span});

  final String id;
  final String name;

  /// 종별 값([trainClass]). 목록을 종별로 거를 때 쓴다.
  final String kind;

  /// 이름 뒤의 종별 표시(「특급」). 이름에 이미 있으면 null이다.
  final String? tag;

  /// 대표 구간(「교토–간사이공항」). 이름이 곧 구간이면 비어 있다.
  final String span;
}

/// 이 판의 모든 애칭 열차. 팩의 차례다.
final trainCatalogProvider = FutureProvider<Map<String, TrainCard>>((ref) async {
  final network = ref.watch(networkProvider);
  final reader = ref.watch(packReaderProvider);
  final today = DateSpan.parse(ref.watch(todayProvider));
  final trains = NamedTrains.of(network);
  final all = network.data.trains;
  final ids = [for (final train in all) train.id];
  final spans = {for (final train in all) train.id: ?trains.spanOf(train, today)};
  final (names, texts, nodes) = await (
    reader.namedTrainNames(ids),
    reader.nameTexts('named_train', ids),
    reader.nodeNames({for (final span in spans.values) ...[span.from, span.to]}),
  ).wait;
  return {
    for (final train in all)
      train.id: () {
        final name = nameOr(names[train.id], train.id);
        final kind = trainClass(train.kind, texts[train.id] ?? const []);
        final span = switch (spans[train.id]) {
          final at? => '${nameIn(nodes, at.from)}–${nameIn(nodes, at.to)}',
          null => '',
        };
        return TrainCard(id: train.id, name: name, kind: kind, tag: trainTag(kind, name), span: span == name ? '' : span);
      }(),
  };
});

/// 종별 값의 이름. 종별 칩에 적는다.
String trainKindName(String kind) => trainTag(kind, '') ?? t.train.kind;

/// 열차 목록의 한 줄. [node]는 이 역에서 그 열차가 서는 승강장이다(환승역은 회사마다 다르다). 역이 없는 목록이면 null이다. [days]는 오늘 다니는지 확실하지
/// 않은 열차의 운행일이다(평일의 주말 열차). 확실하면 null이다.
typedef ListedTrain = ({TrainCard card, String? node, TrainDays? days});

/// 운행일의 말(「주말·휴일 운행」).
String? trainDaysText(TrainDays? days) => switch (days) {
      TrainDays.holiday => t.train.holidays,
      TrainDays.weekday => t.train.weekdays,
      TrainDays.other => t.train.someDays,
      TrainDays.any || null => null,
    };

/// 칩 안에 적는 짧은 운행일(「휴일」).
String? trainDaysTag(TrainDays? days) => switch (days) {
      TrainDays.holiday => t.train.holidaysTag,
      TrainDays.weekday => t.train.weekdaysTag,
      TrainDays.other => t.train.someDaysTag,
      TrainDays.any || null => null,
    };

/// 역에 서는 열차를 회사로 묶은 것. [operator]는 회사의 이름이고, 회사를 모르면 null이다.
typedef StationTrainGroup = ({String? operator, List<ListedTrain> trains});

/// 역 [unit]에 오늘 서는 열차를 회사로 묶은 것 (DESIGN §8.5). 묶음의 차례는 묶음의 첫 열차가 팩에 나오는 차례이고, 묶음 안은 신칸센이 먼저, 나머지는
/// 팩의 차례다. 정차역을 모르는 열차는 없다. 오늘 요일에 다니지 않는 열차도 없고, 다닐 수도 있는 열차(휴일일지 모르는 평일의 주말 열차)는 운행일을 적어 둔다.
/// 걸어서 갈아타는 다른 역(간접환승)의 열차는 넣지 않는다.
///
/// 떨어진 옛 자리의 폐역(塩尻（旧）)에는 오늘 서는 열차가 없다. 정차역은 역 묶음으로 견주므로 그대로 물으면 옮겨 간 역의 열차가 나온다.
final stationTrainsProvider = FutureProvider.autoDispose.family<List<StationTrainGroup>, StationUnit>((ref, unit) async {
  final network = ref.watch(networkProvider);
  if (network.data.trains.isEmpty || unit.viewOnly || unit.site.isNotEmpty) return const [];
  final trains = NamedTrains.of(network);
  final today = DateSpan.parse(ref.watch(todayProvider));
  final here = <String, ({String node, TrainDays? days})>{};
  for (final node in {for (final node in [unit.main, ...unit.nodes]) network.groupOf(node): node}.values) {
    for (final stop in trains.trainsAtStation(node, date: today)) {
      final sure = stop.fits == Sure.yes, held = here[stop.train.id];
      // 환승역의 여러 승강장에 서면 확실히 다니는 쪽이다
      if (held == null || held.days != null && sure) here[stop.train.id] = (node: node, days: sure ? null : stop.days);
    }
  }
  if (here.isEmpty) return const [];
  final book = ref.watch(nameBookProvider);
  final cards = await ref.watch(trainCatalogProvider.future);
  final groups = <String?, List<ListedTrain>>{};
  for (final train in network.data.trains) {
    final (at, card) = (here[train.id], cards[train.id]);
    if (at == null || card == null) continue;
    groups.putIfAbsent(trains.operatorAtStation(train, at.node, date: today), () => []).add((card: card, node: at.node, days: at.days));
  }
  bool bullet(ListedTrain train) => train.card.kind == 'shinkansen';
  return [
    for (final MapEntry(key: id, value: trains) in groups.entries)
      (operator: id == null ? null : nameIn(book.operators, id), trains: [...trains.where(bullet), ...trains.where((train) => !bullet(train))]),
  ];
});

/// 내가 탄 것을 앞에 두고 나머지는 차례 그대로.
List<String> _mineFirst(Iterable<String> ids, Set<String> ridden) => [...ids.where(ridden.contains), ...ids.where((id) => !ridden.contains(id))];

/// 노선 [lineId]를 지금 달리는 열차의 ID. 팩의 차례다. 이름을 읽지 않아 노선 상세가 첫 그림부터 줄의 자리를 안다.
final lineTrainIdsProvider = Provider.autoDispose.family<List<String>, String>(
  (ref, lineId) => [for (final train in NamedTrains.of(ref.watch(networkProvider)).trainsOnLine(lineId)) train.id],
);

/// 노선 [lineId]를 지금 달리는 열차. 내가 탄 열차가 먼저다.
final lineTrainsProvider = FutureProvider.autoDispose.family<List<TrainCard>, String>((ref, lineId) async {
  final found = ref.watch(lineTrainIdsProvider(lineId));
  if (found.isEmpty) return const [];
  final cards = await ref.watch(trainCatalogProvider.future);
  final ridden = ref.watch(riddenTrainsProvider);
  return [for (final id in _mineFirst(found, ridden)) ?cards[id]];
});

/// 기록에 적힌 열차. 은퇴한 ID는 지금 ID로 읽는다. 앞날의 예정 기록은 탄 것이 아니다.
final riddenTrainsProvider = Provider<Set<String>>((ref) {
  final network = ref.watch(networkProvider);
  final today = ref.watch(todayProvider);
  return {
    for (final ride in ref.watch(rideSummariesProvider).value ?? const <RideSummary>[])
      if (ride.namedTrainId case final id? when !isPlannedInput(ride.dateInput, today)) network.resolveId(id.value).id,
  };
});

/// 경로 이름표에서 경유지를 적은 마디(「나고야 방면(타루이 경유)」의 「타루이 경유」). 없으면 null이다.
String? trainVia(TrainWay way, String language) {
  for (final path in way.paths) {
    final label = switch (language) { 'ko' => path.labelKo, 'en' => path.labelEn, _ => path.labelJa };
    for (final piece in (label ?? '').split(_labelBreak)) {
      final words = piece.trim();
      if (_viaWord.hasMatch(words)) return words;
    }
  }
  return null;
}

final _labelBreak = RegExp(r'[()（）·・,]');
final _viaWord = RegExp(r'경유$|経由$|^via ', caseSensitive: false);
