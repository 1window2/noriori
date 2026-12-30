import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';

/// 이 노선·운행 계통·열차를 지도 스포트라이트로 보는 단추 (DESIGN §7.2). 누르는 자리는 48dp다.
/// [label]은 화면 읽기가 읽는 글이다. 없으면 「지도에서 보기」다.
class SpotlightButton extends StatelessWidget {
  const SpotlightButton({super.key, required this.onPressed, this.label, this.size = 22, this.color});

  /// 아직 읽는 중이면 null이다. 자리는 그대로 지킨다.
  final VoidCallback? onPressed;
  final String? label;
  final double size;
  final Color? color;

  static const side = 48.0;

  /// 날짜 칩을 뺀 머리글의 자리 [room]에 이 단추와 이름의 앞 글자가 함께 드는가.
  static bool fits(BuildContext context, double room) => room - side >= MediaQuery.textScalerOf(context).scale(86);

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: label ?? context.t.search.showOnMap,
        constraints: const BoxConstraints.tightFor(width: side, height: side),
        padding: EdgeInsets.zero,
        iconSize: size,
        icon: Icon(Icons.map_outlined, color: color),
        onPressed: onPressed,
      );
}

/// 머리글이 좁아 지도 단추를 둘 수 없을 때의 줄: 단추가 오른쪽 끝에 서고 [beside]가 나머지 자리다.
class SpotlightButtonRow extends StatelessWidget {
  const SpotlightButtonRow({super.key, required this.button, this.beside});

  final Widget button;
  final Widget? beside;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: Row(children: [Expanded(child: beside ?? const SizedBox.shrink()), button]),
      );
}
