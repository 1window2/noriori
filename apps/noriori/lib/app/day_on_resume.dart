import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'settings_providers.dart';

/// 앱으로 돌아오면 날짜부터 다시 센다: 오늘([todayProvider], 자정)과 새 기록의 기본 탑승일([rideDefaultDateProvider], 04:00).
///
/// 잠든 동안에는 타이머가 돌지 않는다. 자정을 넘긴 뒤 켜 둔 채 잠들어 04:00을 넘기면 오늘은 그대로인데 기본 탑승일만 바뀌므로
/// 둘을 따로 본다. 타이머도 남은 시간만큼 새로 건다. 값이 그대로면 보는 화면은 다시 그리지 않는다.
class DayOnResume extends ConsumerStatefulWidget {
  const DayOnResume({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<DayOnResume> createState() => _DayOnResumeState();
}

class _DayOnResumeState extends ConsumerState<DayOnResume> {
  late final AppLifecycleListener _lifecycle = AppLifecycleListener(onResume: () {
    ref
      ..invalidate(todayProvider)
      ..invalidate(rideDefaultDateProvider);
  });

  @override
  void initState() {
    super.initState();
    _lifecycle;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
