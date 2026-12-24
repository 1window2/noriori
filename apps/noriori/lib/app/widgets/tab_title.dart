import 'package:flutter/material.dart';

import 'app_bar_title.dart';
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
    final icon = trailingIsIcon ?? trailing is IconButton;
    final end = icon ? pageGutter - 12 : pageGutter;
    return Padding(
      padding: EdgeInsets.fromLTRB(pageGutter, 6, end, 2),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: minHeight),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                // 오른쪽 단추가 넓어 제목이 한 줄에 안 들면(영어 통계, 폭 320·큰 글자) 낱말 가운데서 끊지 않고 줄인다
                child: DefaultTextStyle.merge(style: Theme.of(context).textTheme.headlineMedium, child: AppBarTitle(title)),
              ),
            ),
            // 아이콘 단추는 제 안쪽 여백이 있다. 그 밖의 단추는 제목에 붙지 않게 띄운다
            if (trailing != null && !icon) const SizedBox(width: 8),
            ?trailing,
          ],
        ),
      ),
    );
  }
}
