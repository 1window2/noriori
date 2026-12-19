import 'package:flutter/material.dart';

import '../../i18n/strings.g.dart';
import '../log.dart';
import '../theme/tokens.dart';
import 'text_rules.dart';

/// 읽기 실패와 찾는 항목 없음. 영어 예외를 그대로 보이지 않는다. 원인은 로그에 남긴다.
///
/// [onRetry]가 있으면 「다시 시도」 단추를 단다. [LoadError.missing]은 실패가 아니라 지워졌거나 없는 항목이다.
class LoadError extends StatelessWidget {
  const LoadError(this.error, {super.key, this.onRetry}) : _message = null;

  /// 찾는 항목이 없다(지워졌거나 잘못된 주소). 실패 로그는 남기지 않는다
  const LoadError.missing(String message, {super.key})
      : _message = message,
        error = null,
        onRetry = null;

  final Object? error;

  /// 다시 읽기. 보통 그 provider를 invalidate한다
  final VoidCallback? onRetry;

  final String? _message;

  @override
  Widget build(BuildContext context) {
    final missing = _message;
    if (missing == null) logFailure('읽기 실패', error);
    final tokens = _tokensOf(context);
    final text = Theme.of(context).textTheme;
    final retry = onRetry;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            Icon(missing == null ? Icons.error_outline : Icons.info_outline, size: 28, color: tokens.textClosed),
            NoWidowText(
              missing ?? context.t.app.loadFailed,
              textAlign: TextAlign.center,
              style: text.bodyMedium?.copyWith(color: tokens.textMuted),
            ),
            if (retry != null)
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(64, 48), tapTargetSize: MaterialTapTargetSize.padded),
                onPressed: retry,
                child: Text(context.t.start.retry),
              ),
          ],
        ),
      ),
    );
  }
}

/// 테마에 토큰이 없으면(앱 밖에서 그릴 때) 기기 밝기로 고른다.
AppTokens _tokensOf(BuildContext context) =>
    Theme.of(context).extension<AppTokens>() ??
    (MediaQuery.maybePlatformBrightnessOf(context) == Brightness.dark ? AppTokens.dark : AppTokens.light);

/// 릴리스에서 위젯 빌드가 실패한 자리에 그리는 조용한 대체 화면([ErrorWidget.builder]).
///
/// 앱 바깥(Directionality·테마·번역 없음)이나 아주 좁은 칸에서도 넘치지 않고, 예외 글은 보이지 않는다.
class WidgetErrorFallback extends StatelessWidget {
  const WidgetErrorFallback({super.key});

  /// 번역을 읽지 못할 때 쓰는 짧은 말.
  static const fallbackMessage = 'Couldn\'t load';

  static String _message() {
    try {
      return t.app.loadFailed;
    } on Object {
      return fallbackMessage;
    }
  }

  @override
  Widget build(BuildContext context) => Builder(
        builder: (context) {
          final tokens = _tokensOf(context);
          final body = Material(
            type: MaterialType.transparency,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 8,
                    children: [
                      Icon(Icons.error_outline, size: 28, color: tokens.textClosed),
                      Text(
                        _message(),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: tokens.textMuted,
                          fontSize: 14,
                          fontWeight: FontWeight.w400,
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          if (Directionality.maybeOf(context) != null) return body;
          return Directionality(textDirection: TextDirection.ltr, child: body);
        },
      );
}
