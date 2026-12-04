import 'package:flutter/material.dart';

import '../../../app/widgets/tap_semantics.dart';
import '../../../i18n/strings.g.dart';

enum _Blocked { update, retry, noSpace, restoreOnly }

/// 앱 본체로 들어갈 수 없을 때의 화면. 어떤 경우에도 기록을 지우는 길을 두지 않는다.
///
/// 예외 원문은 번역되지 않은 개발 문구라 본문에 두지 않는다. 짧은 분류 코드와 함께 「자세히」 안에 접어 둔다
/// (9회차 점검 B06).
class BlockedStartScreen extends StatelessWidget {
  const BlockedStartScreen.update({super.key})
      : _kind = _Blocked.update,
        reason = null,
        code = null,
        onAction = null;

  const BlockedStartScreen.retry({super.key, required this.reason, this.code, this.onAction})
      : _kind = _Blocked.retry;

  const BlockedStartScreen.noSpace({super.key, required this.reason, this.code, this.onAction})
      : _kind = _Blocked.noSpace;

  const BlockedStartScreen.restoreOnly({super.key, this.onAction})
      : _kind = _Blocked.restoreOnly,
        reason = null,
        code = null;

  final _Blocked _kind;

  /// 예외 원문.
  final String? reason;

  /// 멈춘 단계의 분류 코드. 문의할 때 원문 없이도 자리를 알 수 있다.
  final String? code;

  /// 다시 시도하거나 복원을 시작한다.
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final start = context.t.start;
    final (title, body, action) = switch (_kind) {
      _Blocked.update => (start.updateTitle, start.updateBody, null),
      _Blocked.retry => (start.retryTitle, start.retryBody, start.retry),
      _Blocked.noSpace => (start.noSpaceTitle, start.noSpaceBody, start.retry),
      _Blocked.restoreOnly => (start.restoreTitle, start.restoreBody, start.restoreAction),
    };
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        // 큰 글자에서도 단추가 화면 밖으로 나가면 안 된다. 여기서는 다른 길이 없다
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Text(title, style: text.headlineSmall),
              Text(body, style: text.bodyLarge),
              // 같은 길을 다시 가는 재시도라 되풀이될 수 있다. 다음에 할 일을 적는다
              if (_kind == _Blocked.retry) Text(start.retryHint, style: text.bodyMedium),
              if (action != null && onAction != null)
                FilledButton(onPressed: onAction, child: Text(action)),
              if (reason != null || code != null) _Details(code: code, reason: reason),
            ],
          ),
        ),
      ),
    );
  }
}

/// 접어 둔 분류 코드와 예외 원문. 눌러야 펴진다.
class _Details extends StatefulWidget {
  const _Details({required this.code, required this.reason});

  final String? code;
  final String? reason;

  @override
  State<_Details> createState() => _DetailsState();
}

class _DetailsState extends State<_Details> {
  bool _open = false;

  void _toggle() => setState(() => _open = !_open);

  @override
  Widget build(BuildContext context) {
    final start = context.t.start;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TapSemantics(
          label: start.details,
          expanded: _open,
          onTap: _toggle,
          child: TextButton.icon(
            onPressed: _toggle,
            icon: Icon(_open ? Icons.expand_less : Icons.expand_more),
            label: Text(start.details),
          ),
        ),
        if (_open)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            // 길게 눌러 복사할 수 있다
            child: SelectableText(
              [
                if (widget.code case final code?) start.errorCode(code: code),
                ?widget.reason,
              ].join('\n'),
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }
}
