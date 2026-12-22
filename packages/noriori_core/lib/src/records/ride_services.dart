import '../ids.dart';
import '../network/journey_boundary.dart';
import '../network/journey_finder.dart';
import '../network/leg_marks.dart';
import '../network/network.dart';
import '../network/route_marks.dart';
import 'journey_shape.dart';
import 'record.dart';

// 기록이 어느 운행 계통으로 탄 것인가 (DESIGN §6.1 이름 규칙).
//
// 저장값은 법적 노선 구간이라, 한 번에 타기에서 운행 계통 이름으로 보인 구간(大宮→横浜의 京浜東北線)도 기록 목록에는 노선 이름으로
// 나온다. 그 계통 이름으로 기록을 찾을 때의 기준은 하나다: 기록이나 그 묶음의 화면이 그 구간을 그 계통 이름으로 부르는가.
// 1. 운행 계통으로 적은 기록의 계통([Ride.serviceId]).
// 2. 구간에 사용자가 고른 계통([RideLeg.shownServiceId]). 그 뒤 판에서 계통이 바뀌어도 고른 것은 고른 것이다.
// 3. 저장된 구간을 이어 봤을 때 화면이 스스로 붙이는 계통([legMarks]의 자동). 저장하지 않으므로 다시 정한다.
// 그 계통이 지나는 선로일 뿐인 기록은 들지 않는다. 법적 노선과 이름이 같은 계통은 노선 이름으로 찾는다.

/// 이어 탄 묶음 [members](묶음 차례)를 한 줄로 폈을 때 이웃 구간 사이마다의 「내려서 환승함」.
///
/// 하위 사이에서 두 끝의 값이 어긋났으면 어느 한쪽이라도 내렸으면 내린 것이다.
List<bool> storedAlights(List<Ride> members) => [
      for (final (m, ride) in members.indexed)
        for (final (j, leg) in ride.legs.indexed)
          if (j + 1 < ride.legs.length)
            ride.transferNodes.contains(leg.toNode)
          else if (m + 1 < members.length)
            ride.toAlighted || members[m + 1].fromAlighted,
    ];

/// [rides]를 이어 볼 묶음으로 나눈다: 한 번에 기록 묶음이나 따로 남긴 기록 하나. 하위는 묶음 차례이고, 묶음은 날짜 차례다(같은 날의
/// 묶음이 이어져야 그날 계통을 펼친 것을 다시 쓴다).
List<List<Ride>> rideGroups(Iterable<Ride> rides) {
  final groups = <RideId, List<Ride>>{};
  for (final ride in rides) {
    (groups[ride.journeyId ?? ride.rideId] ??= []).add(ride);
  }
  return [for (final group in groups.values) group..sort(compareJourneyMembers)]
    ..sort((a, b) => (a.first.dateInput ?? '').compareTo(b.first.dateInput ?? ''));
}

/// 묶음 하나([rideGroups])의 기록마다 그 기록이 탄 것으로 보이는 운행 계통. 없는 기록은 답에 없다.
Map<RideId, Set<String>> rideServices(
  Network network,
  List<Ride> group, {
  required RouteMarks marks,
  required Map<String, String> sameNamed,
}) {
  final out = <RideId, Set<String>>{};
  for (final ride in group) {
    final own = {?ride.serviceId?.value, for (final leg in ride.legs) ?leg.shownServiceId};
    if (own.isNotEmpty) out[ride.rideId] = own;
  }
  for (final (ride, service) in _autoServices(network, group, marks, sameNamed)) {
    (out[ride.rideId] ??= {}).add(service);
  }
  return out;
}

/// 전체 수정 화면이 묶음 [group]의 구간에 스스로 붙이는 계통. 날짜는 화면처럼 첫 하위의 것이다.
Iterable<(Ride, String)> _autoServices(
  Network network,
  List<Ride> group,
  RouteMarks marks,
  Map<String, String> sameNamed,
) sync* {
  final legs = [for (final ride in group) ...ride.legs];
  // 스스로 붙는 계통은 이은 두 구간부터다. 이 판에 없는 선로가 든 기록은 이어 볼 수 없다
  if (legs.length < 2 || legs.any((leg) => !network.routes.containsKey(leg.routeId.value))) return;
  final journey = storedJourney(network, legs, date: group.first.dateInput, seams: false);
  // 이음매는 「내려서 환승함」의 처음 값만 바꾸는데 여기서는 저장된 값을 쓴다. 이음(S·V)은 선로 연결을 읽지 않고 정해진다. 나머지 경계는 계통 묶음을 끊을 뿐이라 까닭을 가리지 않는다
  final calls = [
    for (var i = 0; i + 1 < legs.length; i++)
      judgeBoundaryEarly(network, journey.legs[i], journey.legs[i + 1],
              day: journey.day, dated: journey.dated, via: journey.viaAt(i)) ??
          const BoundaryCall(BoundaryKind.unknown),
  ];
  if (!calls.any((call) => call.kind == BoundaryKind.service || call.kind == BoundaryKind.via)) return;
  final stored = storedAlights(group);
  final shown = legMarks(
    network,
    journey,
    calls,
    alighted: [for (final (i, call) in calls.indexed) call.toggle ? stored[i] : call.defaultAlighted],
    picks: [for (final leg in legs) leg.shownServiceId],
    marks: marks,
    sameNamed: sameNamed,
  );
  var i = 0;
  for (final ride in group) {
    for (var j = 0; j < ride.legs.length; j++, i++) {
      if (shown[i] case LegMark(source: LegMarkSource.auto, :final serviceId?) when !sameNamed.containsKey(serviceId)) {
        yield (ride, serviceId);
      }
    }
  }
}
