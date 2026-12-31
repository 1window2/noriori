import 'date_span.dart';
import 'period.dart';

/// 기준일의 시험 기본값. 법적 폐지일 기준이고 화면에는 쓰지 않는다 (DESIGN §4.6).
/// 앱은 이 상수가 아니라 팩의 `pack_meta.floor_date`를 읽어 `NetworkData.floorDate`로 넘긴다. 손으로 만든 선로망(시험)만 이 값을 쓴다.
const defaultFloorDate = '1950-01-01';

/// 끝난 날(첫 무효일의 상한)이 기준일 이전인가. 1950-01-01에 끝났으면 마지막 날은 1949-12-31이다.
bool endsBeforeFloor(String toHi, {required String floor}) => toHi.compareTo(floor) <= 0;

/// 하루 전 날짜. 기간의 끝은 첫 무효일이다.
String dayBefore(String iso) => _dayFrom(iso, -1);

/// 하루 뒤 날짜.
String dayAfter(String iso) => _dayFrom(iso, 1);

String _dayFrom(String iso, int days) {
  final day = DateTime.parse('${iso}T00:00:00Z').add(Duration(days: days));
  final mm = '${day.month}'.padLeft(2, '0');
  final dd = '${day.day}'.padLeft(2, '0');
  return '${'${day.year}'.padLeft(4, '0')}-$mm-$dd';
}

/// 기준일([floor])보다 이른 날짜는 날짜 모름이다. 범위가 기준일에 걸쳐도 같다.
DateSpan? normalizeRideDate(DateSpan? date, {required String floor}) {
  if (date == null || date.lo.compareTo(floor) < 0) return null;
  return date;
}

final _dateInput = RegExp(r'^\d{4}(-\d{1,2}){0,2}$');

/// 숫자만 이어 쓴 하루(`20150314`)와 달(`201503`).
final _compactInput = RegExp(r'^(\d{4})(\d{2})(\d{2})?$');

/// 연대. `198X`, `1980s`, `1980년대`, `1980年代`를 받는다.
final _decadeInput = RegExp(r'^(\d{3})(?:[xX]|0(?:s|년대|年代))$');

/// UTC 밀리초의 JST 날짜. 앱의 "오늘"은 기기 시간대가 아니라 JST다 (ARCHITECTURE §3.5).
String jstDate(int utcMillis) {
  final jst = DateTime.fromMillisecondsSinceEpoch(utcMillis, isUtc: true)
      .add(const Duration(hours: 9));
  final mm = '${jst.month}'.padLeft(2, '0');
  final dd = '${jst.day}'.padLeft(2, '0');
  return '${jst.year}-$mm-$dd';
}

/// 다음 JST 자정까지 남은 밀리초.
int millisToNextJstDay(int utcMillis) {
  const day = 86400000;
  const jst = 32400000;
  return day - (utcMillis + jst) % day;
}

/// 해가 정해지면 `2017`, 연대까지만 알면 `201?`, 모르면 `?` (DESIGN §8).
String yearLabel(String? lo, String? hi) {
  if (lo == null || hi == null) return '?';
  if (sameYear(lo, hi)) return lo.substring(0, 4);
  if (lo.substring(0, 3) == hi.substring(0, 3)) return '${lo.substring(0, 3)}?';
  return '?';
}

/// 입력란이 만드는 네 꼴: 하루, 달, 해, 연대.
final _storedDate = RegExp(r'^(\d{4}-\d{2}-\d{2}|\d{4}-\d{2}-XX|\d{4}-XX-XX|\d{3}X-XX-XX)$');

/// 파일에서 읽은 날짜. 입력란과 같은 규칙으로 고치고, 읽을 수 없으면 [FormatException].
///
/// 날짜를 쓰는 곳은 많고 파일로 들어오는 입구는 적으므로 입구에서 막는다.
/// 기록의 날짜는 입력란이 만드는 네 꼴뿐이다. 선로 자료가 쓰는 범위(`[A..B]`)·세기(`19XX`)·`ongoing`은
/// [DateSpan]이 읽을 수 있어도 기록의 날짜가 아니다: 연도 쿼리와 날짜 표시가 네 꼴만 안다(9회차 점검 A01)
String? fileDate(String? raw) {
  if (raw == null) return null;
  if (_storedDate.hasMatch(raw)) {
    // 꼴이 맞아도 달력에 없는 날(2015-02-30)과 달(2015-13)은 입력란처럼 받지 않는다
    if (parseDateInput(raw.replaceAll('-XX', '').replaceFirst(RegExp(r'X$'), 'x')) != raw) throw FormatException('없는 날짜다', raw);
    return raw;
  }
  return parseDateInput(raw);
}

/// 사용자가 쓴 날짜를 EDTF로. `2015`, `2015-03`, `2015-03-14`를 받고 비면 날짜 모름이다.
///
/// 붙임표 없이 숫자만 쓴 `20150314`와 `201503`도 받는다. 여섯 자리를 두 자리 해의 날짜로도 읽을 수 있으면(`201211`: 2012-11이거나 2020-12-11) 받지 않는다.
/// 해석할 수 없으면 [FormatException]. 달력에 없는 날짜도 같다.
String? parseDateInput(String text) {
  var value = text.trim().replaceAll('.', '-').replaceAll('/', '-');
  if (value.isEmpty) return null;
  if (_compactInput.firstMatch(value) case final compact?) {
    if (compact[3] == null && _shortDay(value)) throw FormatException('해가 둘로 읽힌다', text);
    value = [compact[1], compact[2], ?compact[3]].join('-');
  }
  final decade = _decadeInput.firstMatch(value);
  if (decade != null) return '${decade[1]}X-XX-XX';
  if (!_dateInput.hasMatch(value)) throw FormatException('날짜 형식이 아니다', text);
  final parts = value.split('-');
  final year = int.parse(parts.first);
  if (parts.length == 1) return '${parts.first}-XX-XX';
  final month = int.parse(parts[1]);
  if (month < 1 || month > 12) throw FormatException('달이 아니다', text);
  final mm = '$month'.padLeft(2, '0');
  if (parts.length == 2) return '${parts.first}-$mm-XX';
  final day = int.parse(parts[2]);
  final date = DateTime.utc(year, month, day);
  if (date.month != month || date.day != day) throw FormatException('없는 날짜다', text);
  return '${parts.first}-$mm-${'$day'.padLeft(2, '0')}';
}

/// 여섯 자리 숫자가 두 자리 해의 날짜(YYMMDD)로도 읽히는가.
bool _shortDay(String digits) {
  final month = int.parse(digits.substring(2, 4)), day = int.parse(digits.substring(4));
  final date = DateTime.utc(2000 + int.parse(digits.substring(0, 2)), month, day);
  return date.month == month && date.day == day;
}

final _typedDecade = RegExp(r'^\s*\d{3}\s*$');

/// 입력란에 손으로 쓴 날짜. [parseDateInput]에 더해 세 자리 숫자(`198`)를 연대(`198X`)로 받는다: 숫자 자판에는 X가 없다.
/// 파일에서 읽는 날짜에는 쓰지 않는다. 파일의 세 자리는 잘린 해일 수 있다.
String? parseTypedDate(String text) => parseDateInput(_typedDecade.hasMatch(text) ? '${text.trim()}X' : text);

/// 사용자가 쓴 탑승일. [parseTypedDate]에 더해 [today] 뒤의 날은 받지 않는다.
///
/// [horizon]을 주면 「곧 탈 구간」(DESIGN §5.5)을 받는다: 그날까지의 앞날을 받고, [exactFutureOnly]이면
/// 앞날은 하루까지 정한 날짜만 받는다. 달·해로 적은 앞날(`2027-01`)은 D-n이 없고 그달 1일에 미리 탄 기록이 되어 버린다.
/// [horizon]이 없으면 예전처럼 오늘까지다(역 방문).
String? parseRideInput(String text, {required String today, String? horizon, bool exactFutureOnly = true}) {
  final value = parseTypedDate(text);
  if (value == null) return null;
  final span = DateSpan.parse(value);
  if (span.lo.compareTo(today) <= 0) return value;
  if (horizon == null) throw FormatException('앞날이다', text);
  if (span.lo.compareTo(horizon) > 0) throw FormatException('너무 먼 앞날이다', text);
  if (exactFutureOnly && !span.isDay) throw FormatException('앞날은 하루까지 적는다', text);
  return value;
}

/// 「곧 탈 구간」으로 적을 수 있는 마지막 날: 오늘부터 1년 뒤. 2월 29일의 1년 뒤는 2월 28일이다.
String futureHorizon(String today) {
  final year = int.parse(today.substring(0, 4)) + 1;
  final mmdd = today.substring(5);
  final day = mmdd == '02-29' ? '02-28' : mmdd;
  return '${'$year'.padLeft(4, '0')}-$day';
}

/// 앞으로 탈 기록(「곧 탈 구간」)인가. 날짜의 하한이 오늘보다 뒤면 예정이다 (DESIGN §5.5).
///
/// DB에 따로 적지 않고 날짜만으로 정한다: 그날 0시(JST)가 되면 저절로 탄 기록이 된다.
/// SQL 쪽의 같은 판정은 `replace(replace(date_input,'XX','01'),'X','0') > ?`이다(RecordQueries, 짝 시험이 지킨다).
bool isPlannedInput(String? dateInput, String today) {
  if (dateInput == null) return false;
  final DateSpan span;
  try {
    span = DateSpan.parse(dateInput);
  } on FormatException {
    return false;
  }
  return span.lo.compareTo(today) > 0;
}

/// 예정 기록이 그날까지 며칠 남았나. 예정이 아니면 null이다. 내일이면 1이다.
int? plannedDaysLeft(String? dateInput, String today) {
  if (!isPlannedInput(dateInput, today)) return null;
  final lo = DateSpan.parse(dateInput!).lo;
  return DateTime.parse('${lo}T00:00:00Z').difference(DateTime.parse('${today}T00:00:00Z')).inDays;
}

/// 예정으로 적었다가 그날이 와서 탄 기록이 된 것 중 아직 사용자가 확인하지 않은 기록인가 (DESIGN §5.5).
///
/// 「예정으로 적었다」는 마지막 저장 시각(JST 날짜)이 탈 날보다 앞인 것으로 안다. 마지막 저장은 만든 시각과 고친 시각 중 늦은 쪽이다:
/// 전체판 CSV로 들어온 기록은 고친 시각이 0이라 고친 시각만 보면 옛 기록이 모두 예정이었던 것처럼 보인다.
/// [ackThrough]는 「그대로 두기」로 확인한 마지막 날(`planned.ack_through`)이고 그날까지의 기록은 다시 묻지 않는다.
bool pendingGraduation({
  required String? dateInput,
  required int createdAt,
  required int updatedAt,
  bool deleted = false,
  required String today,
  required String? ackThrough,
}) {
  if (deleted || dateInput == null) return false;
  final String lo;
  try {
    lo = DateSpan.parse(dateInput).lo;
  } on FormatException {
    return false;
  }
  if (lo.compareTo(today) > 0) return false;
  final saved = jstDate(createdAt > updatedAt ? createdAt : updatedAt);
  if (saved.compareTo(lo) >= 0) return false;
  return ackThrough == null || lo.compareTo(ackThrough) > 0;
}

/// 화면에 보이는 날짜. 저장은 EDTF이고 사용자는 사람의 글로 본다.
///
/// 연대(`198X`)는 화면마다 말이 달라 [decade]로 받는다.
String dateLabel(
  String raw, {
  required String Function(String year) decade,
  String Function(String year, int month)? month,
  String Function(String year, int month, int day)? day,
}) {
  final parts = raw.split('-');
  if (parts.first.contains('X')) return decade(parts.first.replaceAll('X', '0'));
  final known = [for (final part in parts.skip(1)) if (part != 'XX') int.parse(part)];
  if (known.length == 2 && day != null) return day(parts.first, known[0], known[1]);
  if (known.length == 1 && month != null) return month(parts.first, known[0]);
  return [parts.first, ...known].join('.');
}
