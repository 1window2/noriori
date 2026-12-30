import 'dart:math' as math;

// 역 상세 패널이 멈추는 자리와, 손을 뗐을 때 갈 자리 (DESIGN §8.4). 화면 없이 셈만 한다.

/// 역 상세 패널이 멈추는 자리.
enum StationPanelDetent {
  /// 요약: 머리글과 내 기록 띠만.
  peek,

  /// 접힘: 노선 줄까지. 지도의 60%를 넘지 않는다.
  half,

  /// 펼침: 내용 전부.
  full,
}

/// 멈추는 자리의 높이(dp). 요약 자리가 없는 역이면 [peek]가 null이고, 더 펼칠 것이 없으면 [full]이 [half]와 같다.
typedef DetentHeights = ({double? peek, double half, double full});

/// 살짝 튕긴 것과 세게 튕긴 것의 빠르기(dp/s).
const detentSoftSpeed = 400.0, detentFastSpeed = 1600.0;

/// 그 빠르기로 치는 데 필요한 손가락의 이동(dp).
const detentSoftTravel = 24.0, detentFastTravel = 56.0;

/// 천천히 끌면 다음 자리까지의 이만큼을 넘어야 넘어간다.
const detentSlowShare = 0.35;

/// 요약과 접힘이 이보다 가까우면 요약 자리를 두지 않는다. 노선이 하나인 역이 그렇다.
const detentPeekReach = 96.0;

/// 펼쳐도 이만큼도 더 보이지 않으면 펼침 자리를 두지 않는다.
const detentFullReach = 48.0;

/// 손을 뗀 패널이 갈 자리. null이면 닫는다.
///
/// [from]은 끌기 전의 자리, [px]는 지금 높이, [velocity](dp/s)와 [travel](dp)은 손가락의 빠르기와 이동이고 아래가 양수다.
/// 살짝 튕기면 그쪽의 다음 자리로, 세게 튕기면 한 자리를 더 간다. 다만 펼친 패널은 한 번에 닫히지 않는다.
/// [scrolled]는 굴러간 목록을 끌어 내리다 패널까지 끌린 것이다. 아무리 세도 한 자리만 내려간다.
StationPanelDetent? resolveDetent({
  required DetentHeights heights,
  required StationPanelDetent from,
  required double px,
  required double velocity,
  required double travel,
  bool scrolled = false,
}) {
  final places = <(StationPanelDetent?, double)>[
    (null, 0),
    if (heights.peek case final peek?) (StationPanelDetent.peek, peek),
    (StationPanelDetent.half, heights.half),
    if (heights.full - heights.half > 0.5) (StationPanelDetent.full, heights.full),
  ];
  final last = places.length - 1;
  final start = switch (places.indexWhere((place) => place.$1 == from)) { -1 => last, final at => at };
  final speed = velocity.abs(), moved = travel.abs();
  final fast = speed >= detentFastSpeed && moved >= detentFastTravel;
  var at = start;
  if (fast || speed >= detentSoftSpeed && moved >= detentSoftTravel) {
    if (velocity > 0) {
      at = math.max(0, places.lastIndexWhere((place) => place.$2 < px - 0.5));
      if (fast) at = math.max(from == StationPanelDetent.full && last > 1 ? 1 : 0, at - 1);
    } else {
      at = fast ? last : places.indexWhere((place) => place.$2 > px + 0.5);
      if (at < 0) at = last;
    }
  } else if (px < places[start].$2) {
    while (at > 0 && px < places[at].$2 - (places[at].$2 - places[at - 1].$2) * detentSlowShare) {
      at--;
    }
  } else {
    while (at < last && px > places[at].$2 + (places[at + 1].$2 - places[at].$2) * detentSlowShare) {
      at++;
    }
  }
  if (scrolled) at = math.max(at, last - 1);
  return places[at].$1;
}
