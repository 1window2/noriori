import 'package:flutter/material.dart';

import '../../../app/widgets/tap_semantics.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';
import '../../../app/widgets/notice_snack.dart';

enum _Blocked { update, retry, noSpace, restoreOnly }

/// 기록 파일 내보내기의 결과.
enum RescueShown {
  /// 백업 JSON으로 내보냈다.
  exported,

  /// 백업으로 읽지 못해 원본(또는 원본의 사본)을 내보냈다.
  raw,

  /// 내보낼 기록 파일이 없다.
  none,
}

/// 앱 본체로 들어갈 수 없을 때의 화면. 어떤 경우에도 기록을 지우는 길을 두지 않는다.
///
/// 예외 원문은 번역되지 않은 개발 문구라 본문에 두지 않는다. 짧은 분류 코드와 함께 「자세히」 안에 접어 둔다.
class BlockedStartScreen extends StatelessWidget {
  const BlockedStartScreen.update({super.key, this.onRescue})
      : _kind = _Blocked.update,
        reason = null,
        code = null,
        onAction = null;

  const BlockedStartScreen.retry({super.key, required this.reason, this.code, this.onAction, this.onRescue})
      : _kind = _Blocked.retry;

  const BlockedStartScreen.noSpace({super.key, required this.reason, this.code, this.onAction, this.onRescue})
      : _kind = _Blocked.noSpace;

  const BlockedStartScreen.restoreOnly({super.key, this.onAction})
      : _kind = _Blocked.restoreOnly,
        reason = null,
        code = null,
        onRescue = null;

  final _Blocked _kind;

  /// 예외 원문.
  final String? reason;

  /// 멈춘 단계의 분류 코드. 문의할 때 원문 없이도 자리를 알 수 있다.
  final String? code;

  /// 다시 시도하거나 복원을 시작한다.
  final VoidCallback? onAction;

  /// 기록 파일을 내보낸다 (ARCHITECTURE §3.6 S9). 앱에 들어가지 못해도 기록을 다른 기기로 옮길 수 있다.
  final Future<RescueShown> Function()? onRescue;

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
              NoticeText(title, style: text.headlineSmall),
              NoticeText(body, style: text.bodyLarge),
              // 같은 길을 다시 가는 재시도라 되풀이될 수 있다. 다음에 할 일을 적는다
              if (_kind == _Blocked.retry) NoticeText(start.retryHint, style: text.bodyMedium),
              if (action != null && onAction != null)
                FilledButton(onPressed: onAction, child: Text(action)),
              if (onRescue case final rescue?) _RescueButton(rescue: rescue, original: _kind == _Blocked.noSpace),
              if (reason != null || code != null) _Details(code: code, reason: reason),
            ],
          ),
        ),
      ),
    );
  }
}

/// 「기록 파일 내보내기」와 한 줄 설명. 도는 동안 단추를 끄고 돌림 표시를 둔다. 결과는 아래 알림으로 알린다.
class _RescueButton extends StatefulWidget {
  const _RescueButton({required this.rescue, required this.original});

  final Future<RescueShown> Function() rescue;

  /// 공간이 모자라 백업 파일을 만들지 못하고 원본(본체와 덧파일)을 그대로 넘긴다. 설명과 결과 글이 다르다
  final bool original;

  @override
  State<_RescueButton> createState() => _RescueButtonState();
}

class _RescueButtonState extends State<_RescueButton> {
  bool _busy = false;

  Future<void> _run() async {
    final messenger = ScaffoldMessenger.of(context);
    final start = context.t.start;
    setState(() => _busy = true);
    String message;
    try {
      message = switch (await widget.rescue()) {
        RescueShown.exported => start.rescued,
        RescueShown.raw => widget.original ? start.rescuedOriginal : start.rescuedRaw,
        RescueShown.none => start.rescueNone,
      };
    } on Object {
      message = start.rescueFailed;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    showNotice(messenger, message);
  }

  @override
  Widget build(BuildContext context) {
    final start = context.t.start;
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        OutlinedButton.icon(
          onPressed: _busy ? null : _run,
          icon: _busy
              ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.ios_share),
          label: Text(start.rescue),
        ),
        NoticeText(widget.original ? start.rescueOriginalHint : start.rescueHint, style: text.bodySmall),
      ],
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
