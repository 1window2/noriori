import 'dart:async';
import 'dart:ui' show Display;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// 짧은 변이 이만큼(dp)이면 태블릿·펼친 접이식으로 본다. Android의 큰 화면 기준(sw600dp)과 같다
const largeScreenShortestSide = 600.0;

/// 이 화면에서 허락할 방향. 폰은 세로뿐이고, 큰 화면은 빈 목록(운영체제에 맡김)이다
List<DeviceOrientation> orientationsFor(Size screen) =>
    screen.shortestSide >= largeScreenShortestSide ? const [] : const [DeviceOrientation.portraitUp];

/// 폰에서만 화면을 세로로 고정한다. 지도 위 단추와 시트가 폰을 눕힌 높이(360~430dp)에는 다 들어가지 않는다.
///
/// Android는 매니페스트에 방향을 적지 않고 여기서만 정한다. 매니페스트의 고정은 Android 15까지 태블릿도 세로에 가두고,
/// Android 16은 큰 화면에서 무시하며 Google Play의 큰 화면 검사에 걸린다. iOS는 Info.plist가 iPhone만 세로로 두고 iPad는 네 방향이다.
/// 창이 아니라 화면 전체의 크기로 가린다: 분할 화면의 좁은 창을 폰으로 보지 않는다. 접이식을 펴고 접으면 크기가 바뀔 때 다시 정한다
class PhonePortrait extends StatefulWidget {
  const PhonePortrait({super.key, required this.child});

  final Widget child;

  @override
  State<PhonePortrait> createState() => _PhonePortraitState();
}

class _PhonePortraitState extends State<PhonePortrait> with WidgetsBindingObserver {
  List<DeviceOrientation>? _sent;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _apply();
  }

  @override
  void didChangeMetrics() => _apply();

  void _apply() {
    final Display display;
    try {
      display = View.of(context).display;
    } on Object {
      // 화면을 떼는 중(접는 순간)에는 화면 정보가 없을 수 있다. 다음 알림에서 다시 정한다
      return;
    }
    if (display.size.isEmpty || display.devicePixelRatio <= 0) return;
    final next = orientationsFor(display.size / display.devicePixelRatio);
    if (identical(next, _sent)) return;
    _sent = next;
    unawaited(SystemChrome.setPreferredOrientations(next));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
