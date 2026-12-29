import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart' show LineSection, RideNodeIndex, RideSummary;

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

/// 내 기록에 나온 역·노선·운행 계통의 모든 이름 (실시간 찾기의 색인). 판의 찾기(상한 60건)를 거치지 않고 앱 안에서 견준다.
final class RideSearchIndex {
  const RideSearchIndex({
    this.nodes = const {},
    this.nodeNames = const {},
    this.lineNames = const {},
    this.services = const {},
    this.serviceNames = const {},
    this.trainNames = const {},
    this.sections = const [],
  });

  /// 기록마다 탄 역·내린 역·구간 안의 역.
  final Map<RideId, RideNodeIndex> nodes;

  /// 표시 역(신호장·분기점 제외)마다 모든 언어의 이름·읽기·옛 이름·별칭.
  final Map<String, List<String>> nodeNames;

  /// 노선마다 모든 언어의 이름·옛 이름·별칭.
  final Map<String, List<String>> lineNames;

  /// 기록마다 그 기록이 탄 것으로 보이는 운행 계통([rideServices]).
  final Map<RideId, Set<String>> services;

  /// 운행 계통마다 모든 언어의 이름·읽기·옛 이름·별칭.
  final Map<String, List<String>> serviceNames;

  /// 기록에 적힌 애칭 열차(`Ride.namedTrainId` 그대로)마다 모든 언어의 이름·별칭(「로망스카」).
  final Map<String, List<String>> trainNames;

  /// 기록에 나온 노선의 구간 애칭(찾는 말). 그 구간을 탄 기록이 맞는다.
  final List<LineSection> sections;
}

/// 검색어에 맞은 역·노선·운행 계통. 검색어 하나에 한 번 만들어 기록마다 견준다.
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
    services = {
      for (final MapEntry(key: service, value: names) in index.serviceNames.entries)
        if (names.any(matcher.matches)) service,
    };
    trains = {
      for (final MapEntry(key: train, value: names) in index.trainNames.entries)
        if (names.any(matcher.matches)) train,
    };
    sections = [for (final section in index.sections) if (section.texts.any(matcher.matches)) section];
  }

  final SearchMatcher matcher;
  final RideSearchIndex _index;
  late final Set<String> nodes;
  late final Set<String> lines;
  late final Set<String> services;
  late final Set<String> trains;
  late final List<LineSection> sections;

  /// 역 하나(노드 [node], 저장 이름표 [label])가 검색어에 맞는가. 연결 역 강조가 쓴다.
  bool nodeMatches(String? node, String label) => matcher.matches(label) || (node != null && nodes.contains(node));

  /// 기록 [ride]의 도착 역(또는 [toEnd]가 거짓이면 출발 역)이 검색어에 맞는가.
  bool endMatches(RideSummary ride, {required bool toEnd}) {
    final at = _index.nodes[ride.rideId];
    return toEnd
        ? nodeMatches(at?.toNode ?? ride.toNode, ride.toLabel)
        : nodeMatches(at?.fromNode ?? ride.fromNode, ride.fromLabel);
  }

  /// 기록 하나가 검색어에 맞는가. 노선·운행 계통·열차 이름은 늘 보고, 역은 [filter]가 고른 범위만 본다.
  /// 이름을 다시 읽지 못한(판에 없는) 기록은 저장 당시 라벨로 견준다.
  bool matches(RideSummary ride, RideFilter filter) {
    if (matcher.matches(ride.lineLabel)) return true;
    if (ride.serviceName case final name? when matcher.matches(name)) return true;
    if (ride.namedTrainName case final name? when matcher.matches(name)) return true;
    if (trains.contains(ride.namedTrainId?.value)) return true;
    if (ride.lineIds.any(lines.contains)) return true;
    if (_index.services[ride.rideId]?.any(services.contains) ?? false) return true;
    final at = _index.nodes[ride.rideId];
    // 구간 애칭: 그 노선을 지났고 그 구간의 역을 둘 넘게 지났으면 그 구간을 탄 것이다(끝 역 하나만 닿은 기록은 아님)
    if (at != null && sections.any((s) => ride.lineIds.contains(s.lineId) && at.all.where(s.nodes.contains).length > 1)) return true;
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

/// 단위 하나의 정렬 값. 기록이면 그 값, 이어 탄 기록 묶음이면 묶음 줄 값이다 (DESIGN §6.1).
final class _SortKey {
  const _SortKey({required this.date, required this.km10, required this.created, required this.updated, required this.id});

  _SortKey.ofRide(RideSummary ride)
      : this(date: ride.shownDate, km10: ride.km10, created: ride.createdAtMs, updated: ride.updatedAtMs, id: ride.rideId.value);

  _SortKey.ofJourney(RideJourney journey)
      : this(
          date: journey.sortDate,
          km10: journey.km10,
          created: journey.createdAtMs,
          updated: journey.updatedAtMs,
          id: journey.key.value,
        );

  final String? date;
  final int? km10;
  final int created;
  final int updated;
  final String id;

  /// 탑승일자를 모르는 단위와 거리가 없는 단위는 그 기준으로 정렬할 때 방향과 상관없이 늘 맨 아래다.
  ///
  /// 같은 값이면 정해진 차례로 가른다: 탑승일자 내림차순(모름은 아래) → 추가일자 내림차순 → 수정일자 내림차순 →
  /// 거리 내림차순(없음은 아래) → ID 오름차순. 그래서 같은 목록은 늘 같은 차례다.
  static int compare(_SortKey a, _SortKey b, RideSort sort) {
    int first() {
      final order = switch (sort.key) {
        RideSortKey.rideDate => _nullsLast(a.date, b.date, descending: sort.descending),
        RideSortKey.distance => _nullsLast(a.km10, b.km10, descending: sort.descending),
        RideSortKey.added => a.created.compareTo(b.created),
        RideSortKey.updated => a.updated.compareTo(b.updated),
      };
      // 모름·없음은 [_nullsLast]가 이미 방향을 넣었다
      return switch (sort.key) {
        RideSortKey.rideDate || RideSortKey.distance => order,
        _ => sort.descending ? -order : order,
      };
    }

    final steps = <int Function()>[
      first,
      () => _nullsLast(a.date, b.date, descending: true),
      () => b.created.compareTo(a.created),
      () => b.updated.compareTo(a.updated),
      () => _nullsLast(a.km10, b.km10, descending: true),
      () => a.id.compareTo(b.id),
    ];
    for (final step in steps) {
      final order = step();
      if (order != 0) return order;
    }
    return 0;
  }
}

/// 값이 없는 쪽이 방향과 상관없이 뒤다.
int _nullsLast(Comparable<dynamic>? a, Comparable<dynamic>? b, {required bool descending}) {
  if (a == null || b == null) return a == null ? (b == null ? 0 : 1) : -1;
  final order = a.compareTo(b);
  return descending ? -order : order;
}

/// 이어 탄 기록 묶음의 열쇠(`journey_id`). 기록 ID와 같은 집합에 넣지 않는다 (DESIGN §6.1).
/// 전체 수정으로 하위 ID가 바뀌어도 묶음 ID는 그대로라 펼침이 남는다.
extension type const JourneyKey(String value) {}

/// 상태가 나쁜 차례. 묶음 줄은 하위 가운데 가장 나쁜 것을 보인다.
int _statusRank(ResolveStatus status) => switch (status) {
      ResolveStatus.ok => 0,
      ResolveStatus.partial => 1,
      ResolveStatus.needsInput => 2,
      ResolveStatus.unknownRef => 3,
      ResolveStatus.invalid => 4,
      ResolveStatus.error => 5,
    };

/// 이어 탄 기록 묶음 하나: 같은 `journey_id`에서 살아 있는 기록 2건 이상과 묶음 줄 값 (DESIGN §6.1).
/// 값은 늘 묶음 전체다(검색·거르기·자리와 상관없이).
final class RideJourney {
  RideJourney(this.key, List<RideSummary> members, {this.shape = JourneyShape.ok})
      : members = List.unmodifiable(members),
        assert(members.length >= 2);

  final JourneyKey key;

  /// 묶음 차례(`journey_seq`, 만든 시각, ID)로 선 하위.
  final List<RideSummary> members;

  /// 묶음 모양(§7.2). ok가 아니면 묶음 줄에 「확인 필요」.
  final JourneyShape shape;

  RideSummary get first => members.first;
  RideSummary get last => members.last;

  /// 하위 차례의 노선 이름에서 이웃한 같은 노선을 접은 열. 山手線→中央線→山手線은 셋이다.
  late final List<String> lines = () {
    final out = <String>[];
    for (final ride in members) {
      final name = shownLineName(train: ride.namedTrainName, service: ride.serviceName, line: ride.lineLabel).name;
      if (out.isEmpty || out.last != name) out.add(name);
    }
    return out;
  }();

  /// 하위 거리의 합(km × 10). 모두 모르면 null이다.
  late final int? km10 = members.every((ride) => ride.km10 == null)
      ? null
      : members.fold<int>(0, (sum, ride) => sum + (ride.km10 ?? 0));

  /// 거리를 모르는 하위가 섞였다. 아는 것의 합에 「?」를 붙인다.
  bool get kmPartial => km10 != null && members.any((ride) => ride.km10 == null);

  /// 날짜가 가장 이른·늦은 하위의 날짜 원문(하위 `shownDate`를 펼친 lo 최소·hi 최대). 모두 모르면 null이다.
  late final String? dateFrom = _dateEnd(lo: true);
  late final String? dateTo = _dateEnd(lo: false);

  /// 하위마다 날짜가 같다(모르는 하위 없음).
  bool get sameDate => members.every((ride) => ride.shownDate != null && ride.shownDate == first.shownDate);

  /// 날짜를 모르는 하위가 섞였다(전부 모름은 아님).
  bool get dateMixed => dateFrom != null && members.any((ride) => ride.shownDate == null);

  /// 정렬 값: lo가 가장 이른 하위의 날짜 원문. 모두 모르면 null(맨 아래)이다.
  String? get sortDate => dateFrom;

  /// 예정 기록인지 볼 날짜 원문(가장 이른 하위의 입력).
  String? get dateInput {
    for (final ride in members) {
      if (ride.shownDate == dateFrom) return ride.dateInput;
    }
    return first.dateInput;
  }

  late final int createdAtMs = members.map((ride) => ride.createdAtMs).reduce((a, b) => a < b ? a : b);
  late final int updatedAtMs = members.map((ride) => ride.updatedAtMs).reduce((a, b) => a > b ? a : b);

  /// 하위 가운데 가장 나쁜 상태.
  late final ResolveStatus status =
      members.map((ride) => ride.status).reduce((a, b) => _statusRank(a) >= _statusRank(b) ? a : b);

  String? _dateEnd({required bool lo}) {
    String? best;
    String? bestKey;
    for (final ride in members) {
      final raw = ride.shownDate;
      if (raw == null) continue;
      final DateSpan span;
      try {
        span = DateSpan.parse(raw);
      } on FormatException {
        continue;
      }
      final key = lo ? span.lo : span.hi;
      if (bestKey == null || (lo ? key.compareTo(bestKey) < 0 : key.compareTo(bestKey) > 0)) {
        best = raw;
        bestKey = key;
      }
    }
    return best;
  }
}

/// 목록 한 단위: 기록 하나이거나 이어 탄 기록 묶음 하나 (DESIGN §6.1).
sealed class RideListUnit {
  const RideListUnit();
}

final class SingleUnit extends RideListUnit {
  const SingleUnit(this.ride);

  final RideSummary ride;
}

/// 이어 탄 기록 묶음 단위. [matched]는 검색·거르기·자리에 맞은 하위, [highlight]는 펼쳤을 때 강조할 하위다.
/// [autoExpand]면 사용자가 접지 않은 한 펼쳐 보이고(검색어·노선/역 자리가 일부에만 맞음), [partial]이면 거르기만으로 일부만 맞아
/// 접힌 줄에 「k/n 구간」을 단다 (§3.1).
final class JourneyUnit extends RideListUnit {
  const JourneyUnit(
    this.journey, {
    required this.matched,
    this.highlight = const {},
    this.autoExpand = false,
    this.partial = false,
  });

  final RideJourney journey;
  final Set<RideId> matched;
  final Set<RideId> highlight;
  final bool autoExpand;
  final bool partial;

  JourneyKey get key => journey.key;
}

/// 거르고 찾은 뒤 단위로 세운 목록. [rides]는 맞은 기록(단위 차례, 묶음 안은 묶음 차례)이다. 「모두 선택」과 빈 목록 판정이 쓴다.
typedef ArrangedRides = ({List<RideListUnit> units, List<RideSummary> rides});

/// 목록을 단위로 세운다 (DESIGN §6.1).
///
/// 1. [all](자리 밖 형제까지, 살아 있는 모든 기록)을 묶음으로 모은다. 살아 있는 형제가 없는 묶음 기록은 기록 하나다.
/// 2. 기록마다 거르기·검색어·자리([within], null이면 자리 없음)에 맞는지 본다. 하나도 맞지 않은 단위는 숨긴다.
/// 3. 검색어나 자리가 묶음의 일부에만 맞으면 저절로 펼치고 맞은 하위를 강조한다. 검색어에 맞은 역이 두 하위의 경계(앞 하위 도착
///    역 묶음 = 뒤 하위 출발 역 묶음)면 두 하위 모두 맞은 것으로 본다(두 하위가 다른 거르기를 지날 때만). 거르기만으로 일부만 맞으면
///    접힌 채 「k/n 구간」이다.
/// 4. 단위를 정렬한다. 묶음은 묶음 줄 값으로 선다.
///
/// [groupOf]는 역 묶음, [walks]는 걸어서 갈아타는 두 역, [hops]는 운행 계통이 넘어 이어 달리는 두 역인가다. 묶음 모양 판정(§7.2)과 연결 역 강조가 쓴다.
ArrangedRides arrangeRides(
  List<RideSummary> all,
  RideQuery query, {
  required Set<RailTone> Function(RideSummary ride) tonesOf,
  RideSearchIndex index = const RideSearchIndex(),
  String? today,
  Set<RideId>? within,
  String Function(String node)? groupOf,
  StationWalk? walks,
  StationWalk? hops,
}) {
  final group = groupOf ?? (node) => node;
  final text = query.text.trim();
  final hits = text.isEmpty ? null : RideTextHits(text, index);
  final filter = query.filter;
  bool passes(RideSummary ride) => ridePasses(ride, filter, tonesOf(ride), today: today) && (within == null || within.contains(ride.rideId));
  bool hit(RideSummary ride) => passes(ride) && (hits == null || hits.matches(ride, filter));
  final units = <RideListUnit>[];
  for (final bucket in _buckets(all, (ride) => ride.journeyId)) {
    if (bucket.length < 2) {
      if (hit(bucket.single)) units.add(SingleUnit(bucket.single));
      continue;
    }
    final matched = {for (final ride in bucket) if (hit(ride)) ride.rideId};
    // 연결 역: 검색어에 맞은 역이 두 하위의 경계면 두 하위 모두
    if (hits != null && (filter.matchFrom || filter.matchTo)) {
      for (var b = 0; b + 1 < bucket.length; b++) {
        final a = bucket[b];
        final c = bucket[b + 1];
        final x = a.toNode;
        final y = c.fromNode;
        if (x == null || y == null) continue;
        if (group(x) != group(y) && !(walks?.call(x, y) ?? false) && !(hops?.call(x, y) ?? false)) continue;
        if (!hits.endMatches(a, toEnd: true) && !hits.endMatches(c, toEnd: false)) continue;
        if (!passes(a) || !passes(c)) continue;
        matched
          ..add(a.rideId)
          ..add(c.rideId);
      }
    }
    if (matched.isEmpty) continue;
    final journey = RideJourney(
      JourneyKey(bucket.first.journeyId!.value),
      bucket,
      shape: journeyShape([
        for (final ride in bucket)
          (seq: ride.journeySeq, createdAt: ride.createdAtMs, from: ride.fromNode, to: ride.toNode, fromAlighted: ride.fromAlighted, toAlighted: ride.toAlighted),
      ], group, walks: walks, hops: hops),
    );
    final some = matched.length < bucket.length;
    final narrow = hits != null || within != null;
    units.add(JourneyUnit(
      journey,
      matched: matched,
      highlight: some ? matched : const {},
      autoExpand: some && narrow,
      partial: some && !narrow,
    ));
  }
  _SortKey keyOf(RideListUnit unit) => switch (unit) {
        SingleUnit(:final ride) => _SortKey.ofRide(ride),
        JourneyUnit(:final journey) => _SortKey.ofJourney(journey),
      };
  final keyed = [for (final unit in units) (unit: unit, key: keyOf(unit))];
  keyed.sort((a, b) => _SortKey.compare(a.key, b.key, query.sort));
  final sorted = [for (final item in keyed) item.unit];
  return (
    units: sorted,
    rides: [
      for (final unit in sorted)
        ...switch (unit) {
          SingleUnit(:final ride) => [ride],
          JourneyUnit(:final journey, :final matched) => [for (final ride in journey.members) if (matched.contains(ride.rideId)) ride],
        },
    ],
  );
}

/// 한 번에 기록 묶음 안의 기록을 출발 노선부터 세운다. 묶음은 첫 기록이 선 자리에 선다. 여정 화면이 쓴다
/// (여정 안은 이미 한 묶음이라 묶음 줄은 그리지 않는다).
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

/// 탄 날짜가 이른 것부터. 날짜를 모르는 기록은 늘 맨 뒤다. 날짜는 될 수 있는 첫날, 끝날로 견주고(`2026-05-XX`는 5월 1일부터) 같으면 만든 차례다.
List<RideSummary> oldestFirst(List<RideSummary> rides) {
  final spans = {for (final ride in rides) if (ride.shownDate case final raw?) ride.rideId: DateSpan.parse(raw)};
  return [...rides]..sort((a, b) {
      final (x, y) = (spans[a.rideId], spans[b.rideId]);
      for (final order in [
        _nullsLast(x?.lo, y?.lo, descending: false),
        _nullsLast(x?.hi, y?.hi, descending: false),
        a.createdAtMs.compareTo(b.createdAtMs),
      ]) {
        if (order != 0) return order;
      }
      return a.rideId.value.compareTo(b.rideId.value);
    });
}

int _inJourney(RideSummary a, RideSummary b) {
  final seq = (a.journeySeq ?? 0).compareTo(b.journeySeq ?? 0);
  if (seq != 0) return seq;
  final created = a.createdAtMs.compareTo(b.createdAtMs);
  return created != 0 ? created : a.rideId.value.compareTo(b.rideId.value);
}
