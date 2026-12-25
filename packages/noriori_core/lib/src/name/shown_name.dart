/// 탄 것의 보이는 이름. [service]면 [name]이 운행 계통의 이름이다.
typedef ShownLineName = ({String name, bool service});

/// 「운행 계통 이름이 있으면 그것, 없으면 노선 이름」은 여기 한 곳에서만 정한다. 기록 목록, 이어 탄 기록의 줄, 경로 화면, 기록 수정이
/// 모두 이것을 부른다.
///
/// 무엇이 그 구간의 계통인지는 부르는 쪽이 안다: 기록은 기록에 남긴 계통(`Ride.serviceId`), 경로 구간은 [legMarks]가 정한 계통이다.
/// 계통을 알아도 이름이 없으면 [service]에 null을 주고, 그러면 노선 이름이다.
ShownLineName shownLineName({required String? service, required String line}) =>
    service == null ? (name: line, service: false) : (name: service, service: true);
