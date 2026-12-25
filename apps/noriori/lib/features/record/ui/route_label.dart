import 'package:flutter/widgets.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/shown_name.dart';
import '../../../i18n/strings.g.dart';

/// 계통의 이름. 본선은 「본선」이고, 나머지는 이름표의 계통 이름(없으면 「이름 없음」)이다.
///
/// 계통 칩·이어짐 단추(「본선 →」)·계통 진행률 줄·역 선택기 칩이 모두 이 하나를 쓴다. 칩과 단추의 이름이 어긋나지 않는다
String routeLabel(BuildContext context, Network network, Map<String, String> routeNames, String routeId) {
  if (network.routes[routeId]?.role == 'main') return context.t.session.main;
  return nameIn(routeNames, routeId);
}
