import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import 'log.dart';

/// 옛 기록의 한 번에 기록 묶음 채움을 돌린다 (docs/research/v1.1.0-design.md §4.2, DESIGN §6.1).
///
/// 세션을 연 직후 한 번, 병합·되돌리기로 기록을 쓴 뒤 한 번(`BackupRestore.afterWrite`) 부른다. 묶음은 목록의 묶음 줄에만
/// 쓰이므로 실패해도 시작과 복원을 막지 않고 남기기만 한다. 다음에 돌면 같은 답을 다시 찾는다.
Future<void> runJourneyFill(RecordStore records, Network network) async {
  try {
    await records.fillOldJourneys((node) => journeyGroupOf(network, node));
  } on Object catch (error) {
    logFailure('한 번에 기록 묶음을 채우지 못함', error);
  }
}

/// 채움이 잇는 역 묶음. 옛 ID는 이 판의 ID로 옮긴 뒤 환승역 묶음을 찾고, 묶음이 없으면 그 역 하나다.
String journeyGroupOf(Network network, String node) {
  final id = network.resolveId(node).id;
  return network.data.nodeGroups[id] ?? id;
}
