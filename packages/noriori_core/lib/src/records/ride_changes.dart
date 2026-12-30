import 'dart:convert';

/// 판이 바뀌기 전후의 해석 결과 한 건.
final class RideOutcome {
  const RideOutcome({required this.lineId, required this.label, required this.status, this.km10, this.date, this.broken, this.demoted});

  final String lineId;
  final String label;
  final String status;
  final int? km10;
  final String? date;

  /// 풀지 못한 구간의 노선(차례대로). null이면 옛 캐시라 구간마다의 값을 모른다.
  final List<String>? broken;

  /// 날짜가 맞지 않아 날짜 모름으로 세는 구간의 노선(차례대로). null이면 모른다.
  final List<String>? demoted;
}

/// 두 목록이 다른가. 한쪽을 모르면 견주지 않는다.
bool _differs(List<String>? a, List<String>? b) => a != null && b != null && a.join('\n') != b.join('\n');

/// 데이터 정정으로 달라진 기록 (DESIGN §2.8 I).
final class RideChange {
  const RideChange({
    required this.lineId,
    required this.label,
    this.before,
    this.after,
    this.statusChanged = false,
    this.dateChanged = false,
  });

  factory RideChange.fromJson(Map<String, Object?> json) => RideChange(
        lineId: json['line'] as String? ?? '',
        label: json['label']! as String,
        before: json['before'] as int?,
        after: json['after'] as int?,
        statusChanged: json['status'] == true,
        dateChanged: json['date'] == true,
      );

  /// 화면은 이 ID로 지금 언어의 이름을 찾는다. [label]은 저장 당시 이름이다.
  final String lineId;
  final String label;
  final int? before;
  final int? after;

  /// 거리가 아니라 상태가 바뀌었다. 답이 새로 필요할 수 있다.
  final bool statusChanged;

  /// 정지 기간이 정정되어 날짜가 사라지거나 되살아났다.
  final bool dateChanged;

  Map<String, Object?> toJson() => {
        'line': lineId,
        'label': label,
        'before': before,
        'after': after,
        if (statusChanged) 'status': true,
        if (dateChanged) 'date': true,
      };
}

/// 두 해석을 비교한다. 양쪽에 다 있는 기록만 본다. 여러 구간의 기록은 한 구간만 날짜를 잃거나 풀리지 않아도 기록의 상태·날짜·거리가 그대로일 수
/// 있어 구간마다도 본다.
List<RideChange> diffRides(Map<String, RideOutcome> before, Map<String, RideOutcome> after) => [
      for (final MapEntry(key: id, value: old) in before.entries)
        if (after[id] case final now?)
          if ((
            status: now.status != old.status || _differs(old.broken, now.broken),
            date: now.date != old.date || _differs(old.demoted, now.demoted),
          )
              case final changed when changed.status || changed.date || now.km10 != old.km10)
            RideChange(
              lineId: now.lineId,
              label: now.label,
              before: old.km10,
              after: now.km10,
              statusChanged: changed.status,
              dateChanged: changed.date,
            ),
    ];

String encodeRideChanges(List<RideChange> changes) =>
    jsonEncode([for (final change in changes) change.toJson()]);

List<RideChange> decodeRideChanges(String body) => [
      for (final item in jsonDecode(body) as List<Object?>)
        RideChange.fromJson((item! as Map<Object?, Object?>).cast<String, Object?>()),
    ];
