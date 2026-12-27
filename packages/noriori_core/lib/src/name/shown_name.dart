/// 탄 것의 보이는 이름. [service]면 [name]이 노선이 아니라 탄 것(애칭 열차·운행 계통)의 이름이다.
typedef ShownLineName = ({String name, bool service});

/// 「사용자가 고른 애칭 열차 이름, 없으면 운행 계통 이름, 그것도 없으면 노선 이름」은 여기 한 곳에서만 정한다. 기록 목록, 이어 탄 기록의 줄, 경로 화면, 기록 수정이
/// 모두 이것을 부른다.
///
/// 무엇이 그 구간의 계통인지는 부르는 쪽이 안다: 기록은 기록에 남긴 계통(`Ride.serviceId`), 경로 구간은 [legMarks]가 정한 계통이다.
/// 열차는 사용자가 직접 고른 것(`Ride.namedTrainId`)만이다. 알아도 이름이 없으면 [train]·[service]에 null을 주고, 그러면 노선 이름이다.
ShownLineName shownLineName({String? train, required String? service, required String line}) => switch (train ?? service) {
      final name? => (name: name, service: true),
      null => (name: line, service: false),
    };
