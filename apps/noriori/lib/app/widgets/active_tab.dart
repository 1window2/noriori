import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 보이는 동안만 값을 구독해 그리는 자리.
///
/// 하단 탭 셸(StatefulShellRoute.indexedStack)은 숨은 탭을 Offstage·TickerMode(꺼짐)로 남겨 둔다. 숨어 있어도 구독한 값이
/// 바뀌면(기록 저장) 다시 그리고, 그때 읽는 값(완주율 표·도도부현 표 등)을 그 프레임에서 바로 다시 구한다. 저장 뒤 지도가
/// 다시 칠해지는 프레임에 숨은 통계 탭의 계산이 끼어든다 (13회차 점검).
///
/// 숨어 있으면(TickerMode 꺼짐) [builder]를 부르지 않고 마지막 그림을 그대로 둔다. 그 빌드에서 아무것도 구독하지 않으므로
/// 구독이 풀려 다음 저장부터는 다시 그리지도 않는다. 다시 보이면 TickerMode가 바뀌어 새 값으로 그린다. 스크롤 자리 같은
/// 안쪽 상태는 같은 그림을 두므로 그대로다.
class ActiveTabBuilder extends ConsumerStatefulWidget {
  const ActiveTabBuilder({super.key, required this.builder});

  final Widget Function(BuildContext context, WidgetRef ref) builder;

  @override
  ConsumerState<ActiveTabBuilder> createState() => _ActiveTabBuilderState();
}

class _ActiveTabBuilderState extends ConsumerState<ActiveTabBuilder> {
  Widget? _last;

  @override
  Widget build(BuildContext context) {
    final last = _last;
    if (!TickerMode.valuesOf(context).enabled && last != null) return last;
    return _last = widget.builder(context, ref);
  }
}
