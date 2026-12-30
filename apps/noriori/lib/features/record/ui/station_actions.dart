import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori_core/noriori_core.dart' show sameStationUnit;

import '../../../app/session_providers.dart';
import '../../../app/widgets/guarded_write.dart';
import '../../../i18n/strings.g.dart';
import '../controller/record_session_controller.dart';

// 역 상세·노선 시트에서 다른 화면으로 가는 길. 떠 있는 시트와 카드는 가기 전에 닫아야 하고 지도의 패널과 역 화면은 그대로 두어야 하므로,
// 닫는 일은 부르는 쪽이 [onLeave]로 준다. 여기서 스스로 닫으면 패널을 든 지도 화면이 닫힌다.

/// 그 노선의 역 선택기를 연다. 줄을 읽지 못하면 열지 않고 알린다.
Future<void> recordLine(
  BuildContext context,
  WidgetRef ref, {
  required String lineId,
  String? routeId,
  String? fromNode,
  String? focusNode,
  bool dateUnknown = false,
  VoidCallback? onLeave,
}) async {
  final router = GoRouter.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final failed = context.t.app.loadFailed;
  final session = ref.read(recordSessionProvider.notifier);
  onLeave?.call();
  final opened = await guardWrite(
    messenger,
    () => session.open(lineId: lineId, routeId: routeId, fromNode: fromNode, focusNode: focusNode, dateUnknown: dateUnknown),
    failed: failed,
  );
  if (opened) await router.push('/record/session?back=1');
}

/// 노선 상세로 간다.
void openLine(BuildContext context, String lineId, {VoidCallback? onLeave}) {
  final router = GoRouter.of(context);
  onLeave?.call();
  unawaited(router.push('/line/$lineId'));
}

/// 운행 계통 입력을 [from] 역이 출발역으로 골라진 채로 연다.
void openService(BuildContext context, String serviceId, {String? from}) => unawaited(
      GoRouter.of(context).push(Uri(path: '/service/$serviceId', queryParameters: from == null ? null : {'from': from}).toString()),
    );

/// 열차로 기록하는 화면을 연다. [from] 역에 서면 출발역으로 골라 둔다 (DESIGN §2.13).
void openTrain(BuildContext context, String trainId, {String? from}) => unawaited(
      GoRouter.of(context).push(Uri(path: '/train/$trainId', queryParameters: from == null ? null : {'from': from}).toString()),
    );

/// 역 상세 화면의 주소.
String stationLocation(String id) => '/station/$id';

/// 역 상세 화면을 연다. 바로 아래에 깔린 화면이 같은 역이면 새로 쌓지 않고 그리로 돌아간다: 역 → 역 → 처음 역(간접환승을 오감)과
/// 역 → 노선 상세 → 그 역에서 뒤로를 여러 번 누르지 않게.
void openStation(BuildContext context, WidgetRef ref, String id) {
  final router = GoRouter.of(context);
  final matches = router.routerDelegate.currentConfiguration.matches;
  if (matches.length >= 2 && router.canPop()) {
    final below = matches[matches.length - 2].matchedLocation;
    if (below.startsWith(stationLocation('')) && sameStationUnit(ref.read(networkProvider), below.substring(stationLocation('').length), id)) {
      router.pop();
      return;
    }
  }
  unawaited(router.push(stationLocation(id)));
}
