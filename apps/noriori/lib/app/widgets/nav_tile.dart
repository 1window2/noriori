import 'package:flutter/material.dart';

import 'text_rules.dart';

/// 화면 단위 좌우 여백. 목록 줄(테마의 ListTile contentPadding)과 같은 선이다 (14회차).
/// 모달 대화 상자는 따로 둔다.
const double pageGutter = 24.0;

/// 다른 화면으로 가는 줄. 오른쪽 꺾쇠가 「눌러서 들어간다」는 표시다.
/// 그 자리에서 바로 일하는 줄(내보내기, 지금 백업)은 꺾쇠 없는 ListTile로 둔다.
class NavTile extends StatelessWidget {
  const NavTile({super.key, required this.title, required this.onTap, this.subtitle, this.value, this.enabled = true});

  final String title;
  final String? subtitle;

  /// 꺾쇠 앞에 붙는 짧은 값.
  final String? value;
  final VoidCallback onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) => ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: pageGutter),
        title: Text(title),
        subtitle: subtitle == null ? null : NoticeText(subtitle!),
        enabled: enabled,
        trailing: value == null
            ? const Icon(Icons.chevron_right)
            : Row(mainAxisSize: MainAxisSize.min, children: [Text(value!), const Icon(Icons.chevron_right)]),
        onTap: onTap,
      );
}
