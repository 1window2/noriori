import '../date/date_rules.dart';
import '../date/date_span.dart';
import '../network/network_data.dart' show seqDown, seqUp;
import 'record.dart';

// 파일로 들어오는 구간의 검사. 전체판 CSV와 백업 파일이 같은 규칙을 쓴다: 틀린 값을 그대로 넣으면 저장은 되고 뒤의 해석·내보내기가 그 값을
// 날짜로 읽다 던지거나, 겹친 번호가 병합 도중 DB의 제약에 걸린다.

/// 구간 하나의 칸을 읽는다: 차례 번호는 0 이상, 방향은 두 값이나 없음, 경로 기준일은 하루나 없음. 어긋나면 [FormatException].
/// 돌려주는 값은 저장 꼴로 고친 경로 기준일이다. [where]는 오류에 적을 자리(파일의 몇째 행, 기록 ID)다.
String? checkLegCells({required int seq, required String? direction, required String? resolveAsOf, required String where}) {
  if (seq < 0) throw FormatException('leg_seq가 음수다: $where');
  if (direction != null && direction != seqUp && direction != seqDown) throw FormatException('direction을 읽을 수 없다: $where', direction);
  final String? asOf;
  try {
    asOf = fileDate(resolveAsOf);
  } on FormatException catch (error) {
    throw FormatException('resolve_as_of를 읽을 수 없다: $where', error.source);
  }
  if (asOf != null && !DateSpan.parse(asOf).isDay) throw FormatException('resolve_as_of가 하루가 아니다: $where', asOf);
  return asOf;
}

/// 기록 하나의 구간들을 차례 번호 순으로 세운다. 겹치는 번호나 빈 ID가 있으면 [FormatException].
/// 표 계산 앱에서 행을 정렬해 저장한 파일도 구간 순서는 차례 번호다.
List<RideLeg> checkedLegs(List<RideLeg> legs, {required String where}) {
  final sorted = [...legs]..sort((a, b) => a.seq.compareTo(b.seq));
  for (final (i, leg) in sorted.indexed) {
    if (i > 0 && leg.seq == sorted[i - 1].seq) throw FormatException('leg_seq가 겹친다: $where');
    if ([leg.lineId.value, leg.routeId.value, leg.fromNode.value, leg.toNode.value].any((id) => id.isEmpty)) {
      throw FormatException('구간의 ID가 비었다: $where');
    }
  }
  return sorted;
}
