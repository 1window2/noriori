import 'package:flutter/material.dart';

import '../../i18n/strings.g.dart';
import 'text_rules.dart';

/// 지금 묻고 있는 화면 자리. 빠르게 두 번 눌러도 창이 둘 뜨지 않게 한다.
final _asking = Expando<bool>('confirmDelete');

/// 지우기 전에 묻는 창 (DESIGN §8.2, 사용자 결정 2026-12-22). 기록·이어 탄 기록·여정·역 방문·노선 기록 전체의 삭제가 이것을 쓴다.
///
/// [title]은 지울 것의 이름, [lines]는 무엇이 지워지는지 한 줄씩이다. 「취소」와 빨간 「삭제」이고, 바깥을 누르거나 뒤로 가면 취소다.
/// 「삭제」를 눌렀을 때만 참이다. 이미 묻고 있으면 새로 묻지 않고 거짓이다. 부르는 쪽은 묻기 전에 지울 ID를 정해 두고, 돌아온 뒤
/// 화면이 아직 있는지 본다: 창이 떠 있는 동안 목록이 바뀌어도 보여 준 것만 지운다.
Future<bool> confirmDelete(BuildContext context, {required String title, required List<String> lines}) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  if (_asking[navigator] ?? false) return false;
  _asking[navigator] = true;
  try {
    final answer = await showDialog<bool>(
      context: context,
      builder: (context) {
        final theme = Theme.of(context);
        final t = context.t.record;
        final korean = Localizations.localeOf(context).languageCode == 'ko';
        // 한국어는 낱말 단위로, 그 밖은 끝 두 글자를 묶어 접는다(「2건 / 도 삭제」·「削 / 除」 방지)
        Widget wrapped(String line) => Text(korean ? keepKoreanWords(line) : noWidow(line), semanticsLabel: spoken(line));
        // 같은 프레임에 두 번 눌리면 둘째 닫기가 아래 화면을 닫는다. 이 창이 맨 위일 때만 닫는다
        void close(bool answer) {
          if (ModalRoute.of(context)?.isCurrent ?? false) Navigator.pop(context, answer);
        }

        return AlertDialog(
          scrollable: true,
          title: wrapped(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [for (final line in lines) wrapped(line)],
          ),
          actions: [
            TextButton(onPressed: () => close(false), child: Text(t.cancel)),
            FilledButton(
              key: const ValueKey('confirm-delete'),
              style: FilledButton.styleFrom(backgroundColor: theme.colorScheme.error, foregroundColor: theme.colorScheme.onError),
              onPressed: () => close(true),
              child: Text(t.delete),
            ),
          ],
        );
      },
    );
    return answer ?? false;
  } finally {
    _asking[navigator] = null;
  }
}
