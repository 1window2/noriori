import '../date/period.dart';

/// 역 번호 한 줄 (팩 `station_number`, DESIGN §2.7 「역 번호」): 한 역에 한 노선이나 한 운행 계통이 매긴 번호와 그 기간.
///
/// [text]는 회사가 적는 글자 그대로다(`JR-A47`, `E3`, `06`). 기호 그림과 이어 그릴 때는 [symbol]과 [body]를 나눠 쓴다.
final class StationNumber {
  const StationNumber({
    required this.node,
    this.lineId,
    this.serviceId,
    required this.text,
    this.lead,
    this.symbol,
    required this.body,
    required this.ord,
    this.suffix,
    this.platform,
    required this.period,
  }) : assert((lineId == null) != (serviceId == null), '번호의 주인은 노선과 운행 계통 가운데 하나다');

  final String node;

  /// 번호를 매긴 노선. 운행 계통의 번호면 없다.
  final String? lineId;

  /// 번호를 매긴 운행 계통(山手線 JY). 노선의 번호면 없다.
  final String? serviceId;

  /// 회사가 적는 글자 그대로.
  final String text;

  /// 기호 앞에 붙는 글자(JR西日本의 `JR`).
  final String? lead;

  /// 노선 기호 글자. 숫자만 적는 번호에는 없다.
  final String? symbol;

  /// 숫자와 접미(`08`, `06-1`, `13A`). 앞의 0은 회사가 적는 대로다.
  final String body;

  /// 차례를 셈할 때 쓰는 숫자.
  final int ord;

  /// 접미(`-1`, `A`).
  final String? suffix;

  /// 승강장마다 번호가 다를 때의 승강장(東·西·南側·5号系統).
  final String? platform;
  final NetPeriod period;

  /// 번호의 주인(노선이나 운행 계통)의 ID.
  String get owner => lineId ?? serviceId!;

  @override
  String toString() => 'StationNumber($node $owner $text $period)';
}

/// 한 역의 번호 [rows](팩의 차례) 가운데 [day]에 쓰던 것. 날짜가 없으면 지금 쓰는 것이다.
///
/// 바꾸거나 붙인 날이 범위여서 그날 쓰던 번호를 가릴 수 없으면 세 갈래로 고른다 (DESIGN §2.7 「역 번호」).
/// - 확실히 쓰던 줄은 늘 보인다. 같은 주인·승강장에 확실한 줄이 있으면 아마인 줄은 뺀다.
/// - 처음 쓴 날의 하한을 아는 아마인 줄은 보이되, 차례로 바뀐 옛 번호와 새 번호가 함께 걸리면 새 번호만이다. 서로 이어받지 않은 번호는 함께 남는다.
/// - 언제부터인지 모르는 아마인 줄은 보이지 않는다. 끝을 아는 옛 번호를 이어받았고 그 옛 번호가 확실하지 않은 날만 보인다.
List<StationNumber> numbersOn(Iterable<StationNumber> rows, String? day) {
  if (day == null) return [for (final row in rows) if (!row.period.ended) row];
  final states = {for (final row in rows) row: stateOnDay(day, row.period)};
  Iterable<MapEntry<StationNumber, PeriodState>> beside(StationNumber row) =>
      states.entries.where((other) => !identical(other.key, row) && other.key.owner == row.owner && other.key.platform == row.platform);
  bool shown(StationNumber row) {
    final others = beside(row);
    if (others.any((other) => other.value == PeriodState.yes)) return false;
    if (others.any((other) => other.value == PeriodState.maybe && succeeds(row.period, other.key.period))) return false;
    if (!row.period.startUnknown) return true;
    return others.any((other) => (other.value == PeriodState.maybe || other.value == PeriodState.after) && succeeds(other.key.period, row.period));
  }

  return [
    for (final MapEntry(key: row, value: state) in states.entries)
      if (state == PeriodState.yes || state == PeriodState.maybe && shown(row)) row,
  ];
}
