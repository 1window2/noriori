import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import 'text_rules.dart';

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
    this.hint,
    this.actions,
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

  /// 이름 뒤에 읽는 설명. 이름(`label`)은 짧게 두고 풀이는 여기에 둔다(iOS VoiceOver는 잠시 뒤 읽는다).
  final String? hint;

  /// 누름 말고 화면 읽기에서 고를 수 있는 동작.
  final Map<CustomSemanticsAction, VoidCallback>? actions;

  @override
  Widget build(BuildContext context) => Semantics(
        container: container,
        button: toggled == null,
        toggled: toggled,
        enabled: enabled,
        selected: selected,
        expanded: expanded,
        inMutuallyExclusiveGroup: inMutuallyExclusiveGroup,
        // 화면 줄바꿈용 이음표·빈칸이 읽기 글에 섞여도 한 곳에서 거른다 ([spoken])
        label: spoken(label),
        hint: switch (hint) {
          final hint? => spoken(hint),
          null => null,
        },
        onTap: onTap,
        customSemanticsActions: actions,
        excludeSemantics: true,
        child: child,
      );
}
