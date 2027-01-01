import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/session_providers.dart';

/// 노선의 기호와 색.
typedef LineLook = ({RouteMark? mark, int? hue});

/// 날짜를 고르지 않는 자리(지도에서 누른 노선)의 노선 기호와 색. 끝난 노선은 마지막 것이다. 표를 읽는 동안과 읽지 못하면 둘 다 비어 중립 색 칩이 된다.
final lineLookProvider = Provider.autoDispose.family<LineLook, String>((ref, lineId) {
  final marks = ref.watch(routeMarksProvider).value;
  if (marks == null) return (mark: null, hue: null);
  final network = ref.watch(networkProvider);
  final nodes = {
    for (final route in network.routesOfLine(lineId))
      for (final hop in network.hops(route)) ...[hop.a, hop.b],
  };
  return (mark: marks.line(lineId), hue: stationHue(network, marks.hues, lineId, nodes));
});
