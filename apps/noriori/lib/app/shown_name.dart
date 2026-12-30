import 'package:flutter/widgets.dart' show BuildContext;
import 'package:noriori_core/noriori_core.dart' show RideLeg, shownLineName;
import 'package:noriori_store/noriori_store.dart' show RideSummary;

import '../i18n/strings.g.dart';
import 'log.dart';

/// 이름표 [names]에서 [id]의 이름을 꺼낸다. 이름이 없으면 [nameOr]와 같다.
///
/// 표가 비었으면 아직 읽는 중이라 빈 글이다(화면이 처음 뜰 때 「이름 없음」이 스치지 않게). 가리키는 것이 없어도([id]가 null) 빈 글이다.
String nameIn(Map<String, String> names, String? id) => id == null || names.isEmpty ? '' : nameOr(names[id], id);

/// 항목 [id]의 이름 [name]. 이름이 없으면 앱 언어의 「이름 없음」이고, 그 ID는 개발 로그에만 남긴다.
///
/// 내부 ID는 묶고 찾는 데만 쓰고 화면에 내지 않는다(DESIGN §9.1.0). 이름이 없을 때의 글은 이 파일만 정한다.
/// `이름 ?? ID` 꼴은 test/no_internal_id_test.dart가 막는다.
String nameOr(String? name, String id) {
  if (name != null) return name;
  logMissingName(id);
  return t.common.unnamed;
}

/// 기록에 저장된 이름표 [label]. 이름을 모를 때 적은 이름표면 지금 언어의 이름 없음이다. 기록은 고치지 않는다.
String savedName(String label, String? id) => _namelessLabel(label, id) ? nameOr(null, id ?? label) : label;

/// 이름을 모를 때 적은 이름표인가: 옛 기록은 ID를, 지금은 적을 때 언어의 「이름 없음」을 적었다.
bool _namelessLabel(String label, String? id) => label == id || _unnamed.contains(label);

final _unnamed = {for (final locale in AppLocale.values) locale.buildSync().common.unnamed};

/// 기록 구간에 저장된 이름표를 화면에 낼 때 ([savedName]).
extension SavedLegNames on RideLeg {
  String get shownLine => savedName(lineLabel, lineId.value);
  String get shownFrom => savedName(fromLabel, fromNode.value);
  String get shownTo => savedName(toLabel, toNode.value);
}

/// 기록 목록 한 줄에 남은 저장 이름표를 화면에 낼 때 ([savedName]). 고칠 것이 없으면 그대로다.
RideSummary shownRide(RideSummary ride) {
  final line = _namelessLabel(ride.lineLabel, ride.lineId) || ride.lineLabel == ride.shownLineId;
  if (!line && !_namelessLabel(ride.fromLabel, ride.fromNode) && !_namelessLabel(ride.toLabel, ride.toNode)) return ride;
  return ride.named(
    line: line ? nameOr(null, ride.lineId ?? ride.lineLabel) : null,
    from: savedName(ride.fromLabel, ride.fromNode),
    to: savedName(ride.toLabel, ride.toNode),
  );
}

/// 열차 이름 뒤에 다는 종별 (DESIGN §2.13). [kind]는 [trainClass]의 값이다. 모르는 값이거나 이름에 이미 있으면(홀리데이 쾌속 오쿠타마) 없다.
String? trainTag(String? kind, String name) {
  final kinds = t.train.kinds;
  final tag = switch (kind) {
    'shinkansen' => kinds.shinkansen,
    'ltd_exp' => kinds.ltdExp,
    'express' => kinds.express,
    'rapid' => kinds.rapid,
    'local' => kinds.local,
    'liner' => kinds.liner,
    'sightseeing' => kinds.sightseeing,
    'night' => kinds.night,
    _ => null,
  };
  if (tag == null) return null;
  final shown = name.toLowerCase();
  return [tag.toLowerCase(), ...?_kindWords[kind]].any(shown.contains) ? null : tag;
}

/// 영어 이름에 종별이 태그와 다른 말로 적힌 꼴(μSKY Limited Express, Kyushu Odan Tokkyu, Holiday-Kaisoku-Okutama).
/// 특급의 이름에 있는 Express(Fujisan Express)도 그 특급의 종별이다
const _kindWords = {
  'ltd_exp': ['tokkyu', 'express'],
  'express': ['kyuko'],
  'rapid': ['kaisoku'],
};

/// 기록 한 줄의 노선 자리: 고른 열차나 계통이 있으면 「이름 탑승」, 아니면 노선 이름이다.
String rideLineText(BuildContext context, RideSummary ride) {
  final shown = shownLineName(train: ride.namedTrainName, service: ride.serviceName, line: ride.lineLabel);
  return shown.service ? context.t.record.viaService(name: shown.name) : shown.name;
}
