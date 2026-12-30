import '../date/date_span.dart';
import '../date/period.dart';
import '../network/network.dart';
import '../network/network_data.dart';

/// 완주율의 기준 (DESIGN §3.1).
sealed class ScoreBasis {
  const ScoreBasis();
}

final class BasisCurrent extends ScoreBasis {
  const BasisCurrent();
}

final class BasisAllTime extends ScoreBasis {
  const BasisAllTime();
}

final class BasisYear extends ScoreBasis {
  const BasisYear(this.year);

  final int year;

  @override
  bool operator ==(Object other) => other is BasisYear && other.year == year;

  @override
  int get hashCode => year.hashCode;
}

final class Score {
  const Score({
    required this.numMeters,
    required this.denMeters,
    required this.numUnits,
    required this.denUnits,
    this.undecidedUnits = 0,
  });

  final int numMeters;
  final int denMeters;
  final int numUnits;
  final int denUnits;

  /// 특정 연도에서 날짜가 애매해 분모·분자에서 뺀 단위 수 (DESIGN §5.4 판정 불가).
  final int undecidedUnits;

  /// 0.1% 단위. 내림이라 99.95%가 100.0%로 보이지 않고, 전 구간을 탔을 때만 1000이다.
  /// 길이가 0인 구간(나뉜 역의 두 승강장 사이)만 남아 거리가 같아도 다 탄 것이 아니면 999다.
  int get permille {
    if (denMeters == 0) return complete ? 1000 : 0;
    final value = numMeters * 1000 ~/ denMeters;
    return value >= 1000 && !complete ? 999 : value;
  }

  /// 거리가 0이어도 다 탔으면 1이다.
  double get ratio => denMeters == 0 ? (complete ? 1 : 0) : numMeters / denMeters;

  int get remainingMeters => denMeters - numMeters;

  bool get started => numUnits > 0;

  bool get complete => denUnits > 0 && numUnits == denUnits;
}

/// 판정은 여기 하나다. SQL은 탄 단위별 최소 `effective_hi`만 준다 (ARCHITECTURE §3.1).
/// 특정 연도는 그해에 확실히 영업한 단위만 센다. 애매한 단위는 [unitUndecided]이고 분모·분자 모두에서 빠진다 (DESIGN §5.4).
bool unitCounts(NetUnit unit, ScoreBasis basis, {required String today}) {
  if (!unit.normal) return false;
  return switch (basis) {
    BasisAllTime() => true,
    // 오늘 영업하는 단위. 경계가 범위면 넓게 본다
    BasisCurrent() => stateOnDay(today, unit.period).possible,
    BasisYear(:final year) => ranInYear(unit.period, year) == Sure.yes,
  };
}

/// 그해와 겹칠 수 있지만 확실하지 않은 분모 단위. 화면에는 `판정 불가 n구간`으로 따로 센다 (DESIGN §5.4).
bool unitUndecided(NetUnit unit, int year) => unit.normal && ranInYear(unit.period, year) == Sure.maybe;

/// 연도 기준은 유효 날짜 범위가 그해 말까지 끝나는 기록만 센다.
bool hitCounts(String? effectiveHi, ScoreBasis basis) => switch (basis) {
      BasisYear(:final year) =>
        effectiveHi != null && effectiveHi.compareTo('$year-12-31') <= 0,
      _ => true,
    };

/// [hits]는 탄 단위 번호와 그 단위의 최소 `effective_hi`다. 분자는 분모의 부분집합이다 (불변식 3).
///
/// 길이는 지금 km(끝난 단위는 종료 직전)이고 분자와 분모가 같은 값을 쓴다. 특정 연도는 [meters]로 그해의 km를 준다 (DESIGN §2.8 C).
Score computeScore({
  required Iterable<NetUnit> units,
  required Map<int, String?> hits,
  required ScoreBasis basis,
  required String today,
  int Function(NetUnit unit)? meters,
}) {
  var numMeters = 0;
  var denMeters = 0;
  var numUnits = 0;
  var denUnits = 0;
  var undecided = 0;
  for (final unit in units) {
    if (basis case BasisYear(:final year) when unitUndecided(unit, year)) undecided++;
    if (!unitCounts(unit, basis, today: today)) continue;
    final length = meters?.call(unit) ?? unit.meters;
    denMeters += length;
    denUnits++;
    if (hits.containsKey(unit.n) && hitCounts(hits[unit.n], basis)) {
      numMeters += length;
      numUnits++;
    }
  }
  return Score(
    numMeters: numMeters,
    denMeters: denMeters,
    numUnits: numUnits,
    denUnits: denUnits,
    undecidedUnits: undecided,
  );
}

/// 기준에 맞는 단위 길이. 특정 연도만 그해의 km를 따로 쓴다 (DESIGN §2.8 C).
int Function(NetUnit unit)? basisMeters(Network network, ScoreBasis basis) => switch (basis) {
      BasisYear(:final year) => (unit) => network.unitMeters(unit, year),
      _ => null,
    };

/// 전체와 노선별, 사업자별 완주율.
final class ScoreTable {
  const ScoreTable({required this.total, required this.byLine, required this.byOperator});

  final Score total;
  final Map<String, Score> byLine;
  final Map<String, Score> byOperator;
}

/// 묶음별 판정도 [unitCounts] 하나를 쓴다. 현행은 오늘의 소속, 그 밖은 그 기간의 소속으로 묶는다.
ScoreTable scoreTable(
  Network network, {
  required Map<int, String?> hits,
  required ScoreBasis basis,
  required bool carryover,
  required String today,
}) {
  final day = DateSpan.parse(today);
  // 한 단위는 지금(마지막) 노선과 회사의 것으로 한 번만 센다 (DESIGN §2.8 E). 승계를 꺼도 국철→JR·사철→사철은 한 단위다.
  // 노선 상세와 같은 표다 (Network.latestOwnersOf)
  final latest = basis is BasisAllTime ? network.latestOwnersOf(carryover: carryover) : null;
  final byLine = <String, Set<NetUnit>>{};
  final byOperator = <String, Set<NetUnit>>{};
  for (final attr in network.data.attrs) {
    final member = switch (basis) {
      BasisCurrent() => stateOfPeriod(day, attr.period) == PeriodState.yes,
      BasisAllTime() => true,
      BasisYear(:final year) => ranInYear(attr.period, year).possible,
    };
    if (!member) continue;
    final unit = network.unitOf(attr.lineId, attr.edgeId, carryover: carryover);
    if (unit == null || !unitCounts(unit, basis, today: today)) continue;
    if (latest != null && !identical(latest[unit.n], attr)) continue;
    (byLine[attr.lineId] ??= {}).add(unit);
    (byOperator[attr.operatorId] ??= {}).add(unit);
  }
  Score of(Iterable<NetUnit> units) =>
      computeScore(units: units, hits: hits, basis: basis, today: today, meters: basisMeters(network, basis));
  return ScoreTable(
    total: of(network.data.units.where((u) => u.carryover == carryover)),
    byLine: {for (final MapEntry(:key, :value) in byLine.entries) key: of(value)},
    byOperator: {for (final MapEntry(:key, :value) in byOperator.entries) key: of(value)},
  );
}
