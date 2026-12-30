import 'package:flutter/widgets.dart';
import 'package:noriori_core/noriori_core.dart' show LimitWatch;

/// 게으르게 그리는 목록에서 [target]번째 줄이 보일 때까지 옮긴다. 역 선택기와 운행 계통 입력이 함께 쓴다.
///
/// 목록은 [target]번째 줄에 [rowKey]를 달고, 줄을 그릴 때마다 그 번호를 [lastBuilt]로 알려 준다. 줄 높이가 제각각이라 그 줄이 그려질 때까지
/// 다가간 뒤 화면 위에서 [alignment] 자리에 맞춘다. 기다리는 사이 [alive]가 거짓이 되면(화면을 떠남, 다른 옮기기가 시작됨) 그만둔다.
Future<void> revealRow({
  required ScrollController scroll,
  required GlobalKey rowKey,
  required int target,
  required int Function() lastBuilt,
  required bool Function() alive,
  double alignment = 0.3,
}) async {
  for (var step = 0; step < revealSteps; step++) {
    await WidgetsBinding.instance.endOfFrame;
    if (!alive() || !scroll.hasClients) return;
    final found = rowKey.currentContext;
    if (found != null && found.mounted) {
      await Scrollable.ensureVisible(found, alignment: alignment, duration: Duration.zero);
      return;
    }
    // 줄 높이는 그려 본 줄의 평균으로 어림한다(역 줄·분기 줄·안내 상자의 높이가 다르다). 아직 재지 못했으면 역 줄 높이다
    final position = scroll.position;
    final last = lastBuilt();
    final row = last > 0 ? (position.pixels + position.viewportDimension) / (last + 1) : 56.0;
    scroll.jumpTo((scroll.offset + (target - last) * row).clamp(0.0, position.maxScrollExtent));
  }
  // 다가가기를 다 쓰고도 그 줄을 그리지 못했다. 조용히 끝내지 않고 남긴다 (9회차 앱 2차 점검 B11과 같은 꼴)
  LimitWatch.hit('역으로 옮기기: $revealSteps번 안에 줄 $target을 그리지 못함');
}

/// 옮기기가 다가가는 횟수의 한도. 닿으면 [LimitWatch]에 남는다.
const revealSteps = 12;
