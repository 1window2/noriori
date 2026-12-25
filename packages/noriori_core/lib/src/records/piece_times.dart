import '../date/date_rules.dart';
import '../ids.dart';
import 'journey_fill.dart' show fillWindowMs;
import 'journey_shape.dart';
import 'record.dart';

// 나눈 조각의 만든 시각 (ARCHITECTURE §3.4, DESIGN §6.1).
//
// 묶음 안에서 같은 차례(`journey_seq`)의 조각과 목록의 같은 날 기록은 만든 시각으로 선다. 나눌 때마다 원래 시각에서 1ms씩 다시
// 매기면 두 번 나눈 조각끼리 시각이 겹치고, 새 조각이 먼저 나눈 뒤 조각보다 뒤에 선다. 그래서 이미 있는 조각([isCutKin])의
// 시각을 보고 다음 조각과의 사이를 고르게 나눠 쓴다. 다른 기록은 건드리지 않으므로 병합에서 다른 기기의 수정을 덮지 않는다.

/// 함께 볼 조각을 찾는 폭(밀리초). 왕복의 두 길 사이(`wayBackGapMs`)보다 좁다.
const cutKinMs = 999;

/// [row]가 [ride]를 나눌 때 시각을 비켜야 할 기록인가. 휴지통의 끈 조각도 든다: 되살리면 제자리에 서야 한다.
///
/// 한 번에 기록의 하위면 같은 묶음 같은 차례의 조각이다. 묶음이 없으면 조각을 가릴 근거가 없어 가까운 시각의 기록을 모두 본다.
/// 이때 만든 시각이 같은 기록은 뺀다(함께 가져온 기록 수천 건 등. 조각끼리는 시각이 겹치지 않는다).
bool isCutKin(Ride ride, Ride row) =>
    row.rideId != ride.rideId &&
    row.deviceId == ride.deviceId &&
    row.journeyId == ride.journeyId &&
    row.journeySeq == ride.journeySeq &&
    (row.createdAt - ride.createdAt).abs() <= cutKinMs &&
    (ride.journeyId != null || row.createdAt != ride.createdAt);

/// [ride]를 [count] 조각으로 나눌 때 경로 차례의 만든 시각([pieces])과, 자리가 모자라 함께 옮길 조각의 새 시각([moved]).
///
/// - 첫 조각은 원래 시각 그대로이고 나머지는 다음 조각([kin])까지의 사이를 고르게 나눈다. 조각 전체의 폭은 [fillWindowMs]를
///   넘지 않는다: 묶음 칸이 없는 파일에서 돌아온 기록도 채움이 한 묶음으로 잇는다.
/// - 뒤에 자리가 없으면(자정 바로 앞 등) 마지막 조각이 원래 시각이고 나머지는 앞이다.
/// - 날짜 없는 기록의 유효 범위 상한은 등록일이라 JST 날을 넘지 않는다.
/// - 앞뒤 모두 자리가 없으면 한 번에 기록의 하위는 같은 차례의 조각을 모두 다시 매긴다. 묶음이 없는 기록은 빈 시각을 쓴다.
({List<int> pieces, Map<RideId, int> moved}) pieceTimes(Ride ride, int count, {List<Ride> kin = const []}) {
  final at = ride.createdAt;
  final dayEnd = at + millisToNextJstDay(at);
  final dayStart = dayEnd - Duration.millisecondsPerDay;
  final taken = {for (final row in kin) row.createdAt};
  if (!taken.contains(at)) {
    var first = at;
    var last = at;
    var hi = dayEnd;
    var lo = dayStart - 1;
    for (final time in taken) {
      if (time < first && at - time <= fillWindowMs) first = time;
      if (time > last && time - at <= fillWindowMs) last = time;
      if (time > at && time < hi) hi = time;
      if (time < at && time > lo) lo = time;
    }
    if (first + fillWindowMs + 1 < hi) hi = first + fillWindowMs + 1;
    if (last - fillWindowMs - 1 > lo) lo = last - fillWindowMs - 1;
    if (hi - at >= count) {
      final step = (hi - at) ~/ count;
      return (pieces: [for (var i = 0; i < count; i++) at + i * step], moved: const {});
    }
    if (at - lo >= count) {
      final step = (at - lo) ~/ count;
      return (pieces: [for (var i = 0; i < count; i++) at - (count - 1 - i) * step], moved: const {});
    }
  }
  if (ride.journeyId == null) {
    final free = [at];
    for (var time = at + 1; time < dayEnd && free.length < count; time++) {
      if (!taken.contains(time)) free.add(time);
    }
    for (var time = at - 1; free.length < count; time--) {
      if (!taken.contains(time)) free.add(time);
    }
    return (pieces: free..sort(), moved: const {});
  }
  final family = [...kin, ride]..sort(compareJourneyMembers);
  final total = kin.length + count;
  final step = total - 1 > fillWindowMs ? 1 : fillWindowMs ~/ (total - 1);
  final span = (total - 1) * step;
  final first = family.first.createdAt;
  var next = first + span < dayEnd ? first : dayEnd - 1 - span;
  final pieces = <int>[];
  final moved = <RideId, int>{};
  for (final row in family) {
    if (row.rideId == ride.rideId) {
      for (var i = 0; i < count; i++, next += step) {
        pieces.add(next);
      }
      continue;
    }
    if (row.createdAt != next) moved[row.rideId] = next;
    next += step;
  }
  return (pieces: pieces, moved: moved);
}
