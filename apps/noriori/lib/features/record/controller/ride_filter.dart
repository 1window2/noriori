import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart' show RideNodeIndex, RideSummary;

/// 탑승 기록 목록의 찾기·거르기·정렬 (DESIGN §8.2). 화면과 저장소를 모르는 순수 함수다.

/// 정렬 기준.
enum RideSortKey { rideDate, distance, added, updated }

/// 정렬 기준과 방향. 기본은 탑승일자 내림차순(최근 탄 기록이 먼저)이다.
final class RideSort {
  const RideSort({this.key = RideSortKey.rideDate, this.descending = true});

  final RideSortKey key;
  final bool descending;

  bool get isDefault => key == RideSortKey.rideDate && descending;

  RideSort copyWith({RideSortKey? key, bool? descending}) =>
      RideSort(key: key ?? this.key, descending: descending ?? this.descending);

  @override
  bool operator ==(Object other) => other is RideSort && other.key == key && other.descending == descending;

  @override
  int get hashCode => Object.hash(key, descending);
}

/// 거르기. 기본은 모두 켬(거르지 않음)이다.
///
/// [matchFrom]·[matchTo]·[matchVia]는 검색어가 견줄 역의 범위(탄 역·내린 역·구간 안의 역)다. 노선·운행 계통 이름은 늘 견준다.
/// [jr]·[nonJr]는 기록이 지난 노선의 회사 갈래, [manual]·[imported]는 출처(앱에서 남김·가져옴)다.
/// [ridden]·[planned]는 탄 기록과 예정 기록(「곧 탈 구간」, DESIGN §5.5)이다.
final class RideFilter {
  const RideFilter({
    this.matchFrom = true,
    this.matchTo = true,
    this.matchVia = true,
    this.jr = true,
    this.nonJr = true,
    this.manual = true,
    this.imported = true,
    this.ridden = true,
    this.planned = true,
  });

  final bool matchFrom;
  final bool matchTo;
  final bool matchVia;
  final bool jr;
  final bool nonJr;
  final bool manual;
  final bool imported;
  final bool ridden;
  final bool planned;

  /// 기본값에서 벗어난 것이 있는가. 깔때기 아이콘을 채운다.
  bool get isDefault => this == const RideFilter();

  /// 목록을 줄이는 거르기(노선 갈래·출처)가 걸렸는가. 검색어 범위는 검색어가 있을 때만 목록을 바꾼다.
  bool get narrows => !(jr && nonJr && manual && imported && ridden && planned);

  RideFilter copyWith({
    bool? matchFrom,
    bool? matchTo,
    bool? matchVia,
    bool? jr,
    bool? nonJr,
    bool? manual,
    bool? imported,
    bool? ridden,
    bool? planned,
  }) =>
      RideFilter(
        matchFrom: matchFrom ?? this.matchFrom,
        matchTo: matchTo ?? this.matchTo,
        matchVia: matchVia ?? this.matchVia,
        jr: jr ?? this.jr,
        nonJr: nonJr ?? this.nonJr,
        manual: manual ?? this.manual,
        imported: imported ?? this.imported,
        ridden: ridden ?? this.ridden,
        planned: planned ?? this.planned,
      );

  @override
  bool operator ==(Object other) =>
      other is RideFilter &&
      other.matchFrom == matchFrom &&
      other.matchTo == matchTo &&
      other.matchVia == matchVia &&
      other.jr == jr &&
      other.nonJr == nonJr &&
      other.manual == manual &&
      other.imported == imported &&
      other.ridden == ridden &&
      other.planned == planned;

  @override
  int get hashCode => Object.hash(matchFrom, matchTo, matchVia, jr, nonJr, manual, imported, ridden, planned);
}

/// 목록 하나의 찾기 상태. 검색 입력 줄이 열렸는가, 검색어, 거르기, 정렬.
final class RideQuery {
  const RideQuery({this.searchOpen = false, this.text = '', this.filter = const RideFilter(), this.sort = const RideSort()});

  final bool searchOpen;
  final String text;
  final RideFilter filter;
  final RideSort sort;

  /// 검색어나 거르기로 목록이 줄어들 수 있다. 0건이면 「조건에 맞는 기록 없음」을 보인다.
  bool get narrowing => text.trim().isNotEmpty || filter.narrows;

  RideQuery copyWith({bool? searchOpen, String? text, RideFilter? filter, RideSort? sort}) => RideQuery(
        searchOpen: searchOpen ?? this.searchOpen,
        text: text ?? this.text,
        filter: filter ?? this.filter,
        sort: sort ?? this.sort,
      );
}

/// 내 기록에 나온 역·노선의 모든 이름 (실시간 찾기의 색인). 판의 찾기(상한 60건)를 거치지 않고 앱 안에서 견준다.
final class RideSearchIndex {
  const RideSearchIndex({this.nodes = const {}, this.nodeNames = const {}, this.lineNames = const {}});

  /// 기록마다 탄 역·내린 역·구간 안의 역.
  final Map<RideId, RideNodeIndex> nodes;

  /// 표시 역(신호장·분기점 제외)마다 모든 언어의 이름·읽기·옛 이름·별칭.
  final Map<String, List<String>> nodeNames;

  /// 노선마다 모든 언어의 이름·옛 이름·별칭.
  final Map<String, List<String>> lineNames;
}

/// 검색어에 맞은 역과 노선. 검색어 하나에 한 번 만들어 기록마다 견준다.
final class RideTextHits {
  RideTextHits(String text, RideSearchIndex index)
      : matcher = SearchMatcher(text.trim()),
        _index = index {
    nodes = {
      for (final MapEntry(key: node, value: names) in index.nodeNames.entries)
        if (names.any(matcher.matches)) node,
    };
    lines = {
      for (final MapEntry(key: line, value: names) in index.lineNames.entries)
        if (names.any(matcher.matches)) line,
    };
  }

  final SearchMatcher matcher;
  final RideSearchIndex _index;
  late final Set<String> nodes;
  late final Set<String> lines;

  /// 기록 하나가 검색어에 맞는가. 노선·운행 계통 이름은 늘 보고, 역은 [filter]가 고른 범위만 본다.
  /// 이름을 다시 읽지 못한(판에 없는) 기록은 저장 당시 라벨로 견준다.
  bool matches(RideSummary ride, RideFilter filter) {
    if (matcher.matches(ride.lineLabel)) return true;
    if (ride.serviceName case final name? when matcher.matches(name)) return true;
    if (ride.lineIds.any(lines.contains)) return true;
    final at = _index.nodes[ride.rideId];
    if (filter.matchFrom && (matcher.matches(ride.fromLabel) || nodes.contains(at?.fromNode ?? ride.fromNode))) return true;
    if (filter.matchTo && (matcher.matches(ride.toLabel) || nodes.contains(at?.toNode ?? ride.toNode))) return true;
    if (filter.matchVia && at != null) {
      for (final node in {...at.passed, ...at.alighted}) {
        if (node == at.fromNode || node == at.toNode) continue;
        if (nodes.contains(node)) return true;
      }
    }
    return false;
  }
}

/// 거르기를 지나는가. [tones]는 기록이 지난 노선의 회사 갈래다(직통으로 둘 다면 양쪽에 맞는다).
/// 갈래를 모르는 기록(판에 없는 노선)은 갈래 거르기를 걸었을 때만 빠진다.
/// [today]를 주면 예정 기록(그날이 오지 않은 기록)을 [RideFilter.planned]로, 나머지를 [RideFilter.ridden]으로 거른다.
bool ridePasses(RideSummary ride, RideFilter filter, Set<RailTone> tones, {String? today}) {
  if (!(ride.imported ? filter.imported : filter.manual)) return false;
  if (today != null && !(isPlannedInput(ride.dateInput, today) ? filter.planned : filter.ridden)) return false;
  if (filter.jr && filter.nonJr) return true;
  return (filter.jr && tones.contains(RailTone.jr)) || (filter.nonJr && tones.contains(RailTone.other));
}

/// 거르고 찾은 뒤 정렬한 목록.
List<RideSummary> applyRideQuery(
  List<RideSummary> rides,
  RideQuery query, {
  required Set<RailTone> Function(RideSummary ride) tonesOf,
  RideSearchIndex index = const RideSearchIndex(),
  String? today,
}) {
  final text = query.text.trim();
  final hits = text.isEmpty ? null : RideTextHits(text, index);
  final kept = [
    for (final ride in rides)
      if (ridePasses(ride, query.filter, tonesOf(ride), today: today) && (hits == null || hits.matches(ride, query.filter))) ride,
  ];
  return sortRides(kept, query.sort);
}

/// 정렬한다. 탑승일자를 모르는 기록과 거리가 없는 기록은 그 기준으로 정렬할 때 방향과 상관없이 늘 맨 아래다.
///
/// 같은 값이면 정해진 차례로 가른다: 탑승일자 내림차순(모름은 아래) → 추가일자 내림차순 → 수정일자 내림차순 →
/// 거리 내림차순(없음은 아래) → 기록 ID 오름차순. 그래서 같은 목록은 늘 같은 차례다.
List<RideSummary> sortRides(Iterable<RideSummary> rides, RideSort sort) {
  int first(RideSummary a, RideSummary b) {
    final order = switch (sort.key) {
      RideSortKey.rideDate => _nullsLast(a.shownDate, b.shownDate, descending: sort.descending),
      RideSortKey.distance => _nullsLast(a.km10, b.km10, descending: sort.descending),
      RideSortKey.added => a.createdAtMs.compareTo(b.createdAtMs),
      RideSortKey.updated => a.updatedAtMs.compareTo(b.updatedAtMs),
    };
    // 모름·없음은 [_nullsLast]가 이미 방향을 넣었다
    return switch (sort.key) {
      RideSortKey.rideDate || RideSortKey.distance => order,
      _ => sort.descending ? -order : order,
    };
  }

  int chain(RideSummary a, RideSummary b) {
    final steps = <int Function()>[
      () => first(a, b),
      () => _nullsLast(a.shownDate, b.shownDate, descending: true),
      () => b.createdAtMs.compareTo(a.createdAtMs),
      () => b.updatedAtMs.compareTo(a.updatedAtMs),
      () => _nullsLast(a.km10, b.km10, descending: true),
      () => a.rideId.value.compareTo(b.rideId.value),
    ];
    for (final step in steps) {
      final order = step();
      if (order != 0) return order;
    }
    return 0;
  }

  return rides.toList()..sort(chain);
}

/// 값이 없는 쪽이 방향과 상관없이 뒤다.
int _nullsLast(Comparable<dynamic>? a, Comparable<dynamic>? b, {required bool descending}) {
  if (a == null || b == null) return a == null ? (b == null ? 0 : 1) : -1;
  final order = a.compareTo(b);
  return descending ? -order : order;
}

/// 목록 한 줄이 한 번에 기록 괄호의 어디에 있는가 (DESIGN §6.1).
enum BracketPart { none, first, middle, last }

/// 목록 한 줄: 기록과 괄호 자리.
typedef RideRow = ({RideSummary ride, BracketPart part});

/// 정렬한 목록에서 한 번에 기록 묶음을 붙여 세운다 (docs/research/v1.1.0-design.md §4.3).
///
/// 탑승일자·추가일자 정렬에서만 묶는다. 거리·수정일자 정렬은 묶음이 흩어지는 것이 정렬의 뜻이라 묶지 않는다.
/// 묶음은 첫 기록이 선 자리에 서고, 오름·내림은 묶음 사이 차례에만 듣는다. 묶음 안은 늘 출발 노선 → 도착 노선
/// (`journeySeq`, 만든 시각, ID)이다. 탑승일자 정렬에서는 날짜를 따로 고친 기록이 묶음에서 빠져 자기 날짜에 선다.
/// 거르기·검색 뒤 남은 것끼리 묶으므로 하나만 남으면 괄호가 없다.
List<RideRow> groupRides(List<RideSummary> sorted, RideSort sort) {
  if (sort.key != RideSortKey.rideDate && sort.key != RideSortKey.added) {
    return [for (final ride in sorted) (ride: ride, part: BracketPart.none)];
  }
  Object? key(RideSummary ride) => switch (ride.journeyId) {
        null => null,
        final id => sort.key == RideSortKey.rideDate ? (id, ride.dateInput) : id,
      };
  return [
    for (final bucket in _buckets(sorted, key))
      if (bucket.length < 2)
        (ride: bucket.single, part: BracketPart.none)
      else
        for (final (i, ride) in bucket.indexed)
          (
            ride: ride,
            part: i == 0 ? BracketPart.first : (i == bucket.length - 1 ? BracketPart.last : BracketPart.middle),
          ),
  ];
}

/// 한 번에 기록 묶음 안의 기록을 출발 노선부터 세운다. 묶음은 첫 기록이 선 자리에 선다. 여정 화면이 쓴다
/// (여정 안은 이미 한 묶음이라 괄호는 그리지 않는다).
List<RideSummary> orderJourneys(List<RideSummary> rides) => [
      for (final bucket in _buckets(rides, (ride) => ride.journeyId)) ...bucket,
    ];

/// [key]가 같은 기록을 첫 등장 자리에 모으고 묶음 안을 차례대로 세운다. 키가 null이면 혼자다.
List<List<RideSummary>> _buckets(List<RideSummary> rides, Object? Function(RideSummary ride) key) {
  final buckets = <List<RideSummary>>[];
  final at = <Object, List<RideSummary>>{};
  for (final ride in rides) {
    final k = key(ride);
    if (k == null) {
      buckets.add([ride]);
      continue;
    }
    final bucket = at[k];
    if (bucket != null) {
      bucket.add(ride);
    } else {
      buckets.add(at[k] = [ride]);
    }
  }
  for (final bucket in buckets) {
    if (bucket.length > 1) bucket.sort(_inJourney);
  }
  return buckets;
}

int _inJourney(RideSummary a, RideSummary b) {
  final seq = (a.journeySeq ?? 0).compareTo(b.journeySeq ?? 0);
  if (seq != 0) return seq;
  final created = a.createdAtMs.compareTo(b.createdAtMs);
  return created != 0 ? created : a.rideId.value.compareTo(b.rideId.value);
}
