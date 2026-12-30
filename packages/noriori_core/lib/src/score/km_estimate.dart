import '../date/date_span.dart';
import '../network/network.dart';
import '../records/record.dart';

/// 기록의 km에 `?`를 붙이는가 (DESIGN §4.5). 탄 역이나 내린 역의 km가 추정값이면 붙인다.
///
/// 탄 역은 첫 구간의 노선에서, 내린 역은 끝 구간의 노선에서 본다. 여러 노선에 걸친 기록은 두 노선이 다르다:
/// 내린 역을 첫 구간의 노선에서 찾으면 그 노선의 역이 아니라 늘 「추정 아님」이 된다.
/// 기록 목록, 활동 달력, 운행 계통 입력이 함께 쓴다.
bool rideKmEstimated(
  Network network, {
  required String? fromLine,
  required String? from,
  required String? toLine,
  required String? to,
  DateSpan? date,
}) =>
    network.kmEstimatedOn(fromLine, from, date: date) || network.kmEstimatedOn(toLine ?? fromLine, to, date: date);

/// 구간 여럿으로 된 기록의 [rideKmEstimated]. 구간이 없으면 거짓이다.
bool legsKmEstimated(Network network, List<RideLeg> legs, {DateSpan? date}) =>
    legs.isNotEmpty &&
    rideKmEstimated(
      network,
      fromLine: legs.first.lineId.value,
      from: legs.first.fromNode.value,
      toLine: legs.last.lineId.value,
      to: legs.last.toNode.value,
      date: date,
    );
