import 'package:flutter/material.dart';

import 'nav_tile.dart';

/// 맨 아래 탭(기록·통계·설정) 첫 화면의 제목 줄. 세 탭이 같은 자리·크기·높이로 제목을 그린다 (14회차).
///
/// 오른쪽 [trailing]이 아이콘 단추면 단추 자체의 안쪽 여백(12)만큼 덜 띄워 아이콘 끝이 [pageGutter] 선에 맞는다.
class TabTitle extends StatelessWidget {
  const TabTitle(this.title, {super.key, this.trailing, this.trailingIsIcon});

  final String title;
  final Widget? trailing;

  /// [trailing]이 아이콘 단추(들)인가. 없으면 [IconButton]인지로 정한다. 단추 여러 개를 묶은 줄이면 true로 준다.
  final bool? trailingIsIcon;

  /// 아이콘 단추 하나가 들어가도 제목 줄 높이가 바뀌지 않게 한다.
  static const double minHeight = 48;

  @override
  Widget build(BuildContext context) {
    final end = (trailingIsIcon ?? trailing is IconButton) ? pageGutter - 12 : pageGutter;
    return Padding(
      padding: EdgeInsets.fromLTRB(pageGutter, 6, end, 2),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: minHeight),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(title, style: Theme.of(context).textTheme.headlineMedium),
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}
