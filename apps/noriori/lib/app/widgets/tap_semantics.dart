import 'package:flutter/widgets.dart';

/// 읽는 글을 따로 주고 안쪽을 가리는 누름 자리 (DESIGN §8.1 접근성).
///
/// 안쪽을 가리면(`excludeSemantics`) 안쪽 InkWell·GestureDetector가 내던 누름 동작도 함께 빠진다.
/// 그러면 「버튼」이라 읽히지만 스위치 제어·음성 제어·키보드가 실행할 동작이 없다.
/// 같은 콜백을 여기에 한 번 더 걸어 화면 읽기의 실행이 손가락 누름과 같은 일을 하게 한다.
/// 안쪽을 가리면서 누를 수 있는 자리는 모두 이 위젯을 쓴다(시험이 `excludeSemantics`를 직접 쓴 곳이 없는지 본다).
class TapSemantics extends StatelessWidget {
  const TapSemantics({
    super.key,
    required this.label,
    required this.onTap,
    required this.child,
    this.container = false,
    this.enabled,
    this.selected,
    this.expanded,
    this.inMutuallyExclusiveGroup,
    this.toggled,
  });

  final String label;

  /// 안쪽 누름 자리와 같은 콜백.
  final VoidCallback? onTap;
  final Widget child;
  final bool container;

  /// 거짓이면 「사용 안 함」으로 읽힌다. 눌러도 되는 자리면 동작은 그대로 건다.
  final bool? enabled;
  final bool? selected;
  final bool? expanded;

  /// 여럿 중 하나만 고르는 칸(라디오처럼 읽힌다).
  final bool? inMutuallyExclusiveGroup;

  /// 켜고 끄는 칸(스위치). 주면 「버튼」이 아니라 켬·끔 상태로 읽힌다.
  final bool? toggled;

  @override
  Widget build(BuildContext context) => Semantics(
        container: container,
        button: toggled == null,
        toggled: toggled,
        enabled: enabled,
        selected: selected,
        expanded: expanded,
        inMutuallyExclusiveGroup: inMutuallyExclusiveGroup,
        label: label,
        onTap: onTap,
        excludeSemantics: true,
        child: child,
      );
}
