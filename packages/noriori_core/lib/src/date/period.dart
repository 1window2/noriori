import 'date_span.dart';

/// 기간과 그 판정. 「그날 유효한가」「잇닿는가」「겹치는가」는 모두 이 파일의 함수로 묻는다
/// (ARCHITECTURE §3.3, 표의 열은 DESIGN §14). 이 파일 밖의 날짜 비교는 tools/check_boundaries.py가 센다.
///
/// 팩의 기간 표는 모두 같은 4열을 가진다: 시작의 가장 이른 날·가장 늦은 날, 끝(처음으로 유효하지 않은 날)의
/// 가장 이른 날·가장 늦은 날. 넷 다 비지 않는다. 모르는 시작은 [NetPeriod.minDate], 열린 끝은 [DateSpan.maxDate]다.
/// ISO 날짜 문자열은 사전순이 곧 날짜순이라 비교에 문자열을 그대로 쓴다.
final class NetPeriod {
  /// 팩의 4열 그대로. 원문(EDTF)은 표시가 필요한 자료형이 따로 든다.
  const NetPeriod.fromRow({required this.fromLo, required this.fromHi, required this.toLo, required this.toHi});

  /// 모르는 시작의 가장 이른 날.
  static const minDate = '0000-01-01';

  /// 처음부터 지금까지. 기간을 적지 않은 연결처럼 「늘 있음」을 뜻한다.
  static const always = NetPeriod.fromRow(fromLo: minDate, fromHi: minDate, toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);

  final String fromLo;
  final String fromHi;
  final String toLo;
  final String toHi;

  /// 끝이 있는가. 열린 끝은 가장 늦은 날이다
  bool get ended => _lt(toHi, DateSpan.maxDate);

  /// 시작을 모르는가(가장 이른 날이 표식).
  bool get startUnknown => fromLo == minDate;

  @override
  bool operator ==(Object other) =>
      other is NetPeriod && other.fromLo == fromLo && other.fromHi == fromHi && other.toLo == toLo && other.toHi == toHi;

  @override
  int get hashCode => Object.hash(fromLo, fromHi, toLo, toHi);

  @override
  String toString() => '[$fromLo..$fromHi, $toLo..$toHi)';
}

/// 기간에 대한 날짜의 상태. 범위 날짜는 겹치면 탈 수 있고, 다 들어가야 [yes]다.
enum PeriodState {
  yes,
  maybe,
  before,
  after,
  unknown;

  /// 그날 있었을 수 있다(확실·아마).
  bool get possible => this == yes || this == maybe;
}

/// 두 기간 사이의 답: 아님, 아마(경계가 범위라 가릴 수 없음), 확실.
enum Sure {
  no,
  maybe,
  yes;

  bool get possible => this != no;
}

bool _lt(String a, String b) => a.compareTo(b) < 0;
bool _le(String a, String b) => a.compareTo(b) <= 0;

/// [date]가 기간 [p]에 대해 어떤 상태인가. 날짜를 모르면 [PeriodState.unknown]이다.
PeriodState stateOfPeriod(DateSpan? date, NetPeriod p) => date == null ? PeriodState.unknown : stateOfSpan(date.lo, date.hi, p);

/// [lo]부터 [hi]까지(양 끝 포함)의 날짜 범위가 기간 [p]에 대해 어떤 상태인가.
PeriodState stateOfSpan(String lo, String hi, NetPeriod p) {
  if (_lt(hi, p.fromLo)) return PeriodState.before;
  if (_le(p.toHi, lo)) return PeriodState.after;
  if (_lt(lo, p.fromHi) || _le(p.toLo, hi)) return PeriodState.maybe;
  return PeriodState.yes;
}

/// 하루 [day]가 기간에 대해 어떤 상태인가.
PeriodState stateOnDay(String day, NetPeriod p) => stateOfSpan(day, day, p);

/// [a]의 끝과 [b]의 시작이 잇닿는가. 두 경계가 같은 하루면 확실, 경계가 범위이고 그 범위가 겹치면 아마다.
/// 「끝 상한 == 시작 하한」으로 견주면 같은 범위를 함께 쓰는 잇닿은 두 행(끝 `1965-XX-XX`, 시작 `1965-XX-XX`)을 놓친다 (R4B-21).
/// 끝이 없는 기간 뒤나 시작을 모르는 기간 앞은 잇닿지 않는다: 모르는 것이지 이어받은 것이 아니다.
Sure follows(NetPeriod a, NetPeriod b) {
  if (!a.ended || b.startUnknown) return Sure.no;
  if (a.toLo == a.toHi && b.fromLo == b.fromHi) return a.toHi == b.fromLo ? Sure.yes : Sure.no;
  return _le(a.toLo, b.fromHi) && _le(b.fromLo, a.toHi) ? Sure.maybe : Sure.no;
}

/// [a]가 끝난 뒤(끝나는 날 포함)에 [b]가 시작하는가. 넓게 보아도 그러면 확실, 경계가 범위라 그럴 수 있으면 아마다.
/// [follows]와 같이 끝이 없는 기간 뒤나 시작을 모르는 기간 앞은 아니다.
Sure precedes(NetPeriod a, NetPeriod b) {
  if (!a.ended || b.startUnknown) return Sure.no;
  if (_le(a.toHi, b.fromLo)) return Sure.yes;
  return _le(a.toLo, b.fromHi) ? Sure.maybe : Sure.no;
}

/// 차례로 바뀐 두 기간에서 [b]가 [a]의 뒤인가. 잇닿을 수 있고([follows]) 더 늦게 시작한 쪽이다. 시작을 모르는 [b]는 [follows]로 가릴 수 없으므로,
/// 끝을 아는 [a]보다 늦게 끝나고 [a]가 끝날 때 이미 시작했을 수 있으면 이어받은 것으로 본다.
bool succeeds(NetPeriod a, NetPeriod b) {
  if (b.startUnknown) return a.ended && _lt(a.toHi, b.toHi) && _le(a.toLo, b.fromHi);
  return follows(a, b).possible && (_lt(a.fromLo, b.fromLo) || a.fromLo == b.fromLo && _lt(a.toHi, b.toHi));
}

/// 두 기간이 겹치는가. 좁게 보아도 겹치면 확실, 넓게 보아야 겹치면 아마다.
Sure overlap(NetPeriod a, NetPeriod b) {
  if (!(_lt(a.fromLo, b.toHi) && _lt(b.fromLo, a.toHi))) return Sure.no;
  return _lt(a.fromHi, b.toLo) && _lt(b.fromHi, a.toLo) ? Sure.yes : Sure.maybe;
}

/// [cover] 기간들을 이으면 [life]의 처음부터 끝까지를 모두 덮는가. 덮는 쪽의 범위 경계는 좁은 쪽으로 본다.
bool coversAll(Iterable<NetPeriod> cover, Iterable<NetPeriod> life) {
  if (life.isEmpty) return false;
  final start = life.map((p) => p.fromLo).reduce(earlier);
  final end = life.map((p) => p.toHi).reduce(later);
  final spans = [for (final p in cover) (p.fromHi, p.toLo)]..sort((a, b) => a.$1.compareTo(b.$1));
  var reached = start;
  for (final (from, to) in spans) {
    if (_lt(reached, from)) return false;
    if (_lt(reached, to)) reached = to;
    if (_le(end, reached)) return true;
  }
  return _le(end, reached);
}

/// 기간 [rows](차례대로)를 이으면 [date]를 확실히 덮는가. 하나가 확실히 덮거나, 끝과 시작이 같은 하루인 이웃 기간(그날 판이 바뀜)을 이은 것이
/// 덮으면 그렇다. 바뀐 날이 범위면 잇지 않는다: 두 표 사이에 쉬었는지는 자료가 말하지 않는다.
/// 날짜를 모르면 확실히 있던 날이 하루라도 있는 기간([everSure])이 있을 때 그렇다고 본다.
bool surelyCovered(DateSpan? date, Iterable<NetPeriod> rows) {
  if (date == null) return rows.any(everSure);
  NetPeriod? run;
  for (final p in rows) {
    final joined = run != null && follows(run, p) == Sure.yes;
    run = joined ? NetPeriod.fromRow(fromLo: run.fromLo, fromHi: run.fromHi, toLo: p.toLo, toHi: p.toHi) : p;
    if (stateOfPeriod(date, run) == PeriodState.yes) return true;
  }
  return false;
}

/// 확실히 있던 날이 하루라도 있는가. 시작의 가장 늦은 날이 끝의 가장 이른 날보다 앞이어야 한다.
bool everSure(NetPeriod p) => _lt(p.fromHi, p.toLo);

/// 그해에 영업했는가. 개업이 늦어도 그해 안이고 폐지가 이르러도 그해 첫날 이후면 확실하다: 폐지 연도만 아는 구간은 그해에 영업한 것으로 친다.
/// 그해와 겹칠 수는 있지만 그렇게 말할 수 없으면 아마다 (DESIGN §5.4).
Sure ranInYear(NetPeriod p, int year) {
  final first = '$year-01-01';
  final next = '${year + 1}-01-01';
  if (!(_lt(p.fromLo, next) && _lt(first, p.toHi))) return Sure.no;
  return _lt(p.fromHi, next) && _le(first, p.toLo) ? Sure.yes : Sure.maybe;
}

/// 범위가 한 해 안인가. 다음 해 1월 1일에서 끝나도 그 해 안이다. 1월 1일 하루 가능성으로 연도를 버리지 않는다
/// (DESIGN §5.4 「1월 1일 폐지 가능성 하나로 빼지 않음」. 열람 전용 武田 [1949-09-01..1950-01-01] → 1949)
bool sameYear(String lo, String hi) {
  if (lo.substring(0, 4) == hi.substring(0, 4)) return true;
  final year = int.tryParse(lo.substring(0, 4));
  return year != null && hi == '${(year + 1).toString().padLeft(4, '0')}-01-01';
}

/// 범위 경계가 「정해진 것」인가: 범위가 한 해 안이거나 기준일([floor]) 전에 끝난다. 정해진 경계는 그 해로 말할 수 있고,
/// 정해지지 않은 넓은 범위(`[1965-01-01..2026-11-20]`: 1965년 뒤 언젠가)는 그럴 수 없다.
bool settledRange(String lo, String hi, {required String floor}) => sameYear(lo, hi) || _le(hi, floor);

/// 옛 이름을 그 전날까지 쓴 것으로 보는 날(첫 무효일). 끝이 정해진 범위면 가장 늦은 날까지 옛 이름이고,
/// 정해지지 않은 넓은 범위면 가장 이른 날부터 뒤 이름이다 (사용자 결정 2026-12-04).
/// 「언제인지 모르지만 바뀐 것은 확실한」 이름이 기준일까지 옛 이름으로 보이지 않게 한다. 판정은 이 함수 한 곳이다.
String nameEndDay(NetPeriod p, {required String floor}) => settledRange(p.toLo, p.toHi, floor: floor) ? p.toHi : p.toLo;

/// 이름 행 [p]가 [day]에 쓰이는 이름인가: 시작(가장 이른 날)부터 [nameEndDay] 전날까지다. 역·노선 이름 고르기와 노선 소속 이름이 함께 쓴다.
bool nameOnDay(String day, NetPeriod p, {required String floor}) => !_lt(day, p.fromLo) && _lt(day, nameEndDay(p, floor: floor));

/// 기간의 차례: 시작(가장 이른 날)이 이른 것이 먼저, 같으면 끝(가장 늦은 날)이 이른 것이 먼저다. 팩의 기간 표를 읽는 차례와 같다.
int comparePeriods(NetPeriod a, NetPeriod b) {
  final from = a.fromLo.compareTo(b.fromLo);
  return from != 0 ? from : a.toHi.compareTo(b.toHi);
}

/// [rows]를 기간 순([comparePeriods])으로 세운다. 기간이 같은 행끼리는 들어온 차례 그대로다.
void sortByPeriod<T>(List<T> rows, NetPeriod Function(T row) of) {
  for (var i = 1; i < rows.length; i++) {
    final row = rows[i];
    var at = i - 1;
    while (at >= 0 && comparePeriods(of(rows[at]), of(row)) > 0) {
      rows[at + 1] = rows[at];
      at--;
    }
    rows[at + 1] = row;
  }
}

/// 두 날 가운데 이른 날·늦은 날.
String earlier(String a, String b) => _le(a, b) ? a : b;
String later(String a, String b) => _le(a, b) ? b : a;

/// 확실한 구간 [처음, 끝)들. 비면(처음 ≥ 끝) 없는 구간이다.
typedef DaySpan = (String lo, String hi);

/// 하루 [day]가 운행 토막 [from, to)에 드는가(임시 운행만 있는 계통, `route_temp_window`). 날짜를 모르면(null) 들지 않는다.
bool inWindow(String? day, ({String from, String to}) window) => day != null && _le(window.from, day) && _lt(day, window.to);

/// 구간 [span]에서 기간 [gap]의 넓은 쪽(처음 하한 ~ 끝 상한)을 뺀 나머지 구간들 (한 번에 기록 ①½, DESIGN §6.1).
List<DaySpan> spanWithout(DaySpan span, NetPeriod gap) {
  final (lo, hi) = span;
  return [
    if (_lt(lo, earlier(hi, gap.fromLo))) (lo, earlier(hi, gap.fromLo)),
    if (_lt(later(lo, gap.toHi), hi)) (later(lo, gap.toHi), hi),
  ];
}

/// 두 구간 묶음이 함께 있는 마지막 날의 다음 날(겹친 구간의 끝 가운데 가장 늦은 것). 겹치지 않으면 null이다.
String? lastSharedEnd(Iterable<DaySpan> a, Iterable<DaySpan> b) {
  String? best;
  for (final (aLo, aHi) in a) {
    for (final (bLo, bHi) in b) {
      final hi = earlier(aHi, bHi);
      if (!_lt(later(aLo, bLo), hi)) continue;
      if (best == null || _lt(best, hi)) best = hi;
    }
  }
  return best;
}
