import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/features/record/ui/session_painters.dart';
import 'package:noriori_core/noriori_core.dart';

void main() {
  test('끝난 상대의 점은 현행 상대가 있는 자리를 덮지 않는다', () {
    const gone = LaneMark(0, LaneRole.stop, gone: true);
    const live = LaneMark(0, LaneRole.stop);
    expect(laneDots(const [gone]), const [gone]);
    expect(laneDots(const [live, gone]), const [live]);
    // 현행 상대가 그 역에서 꺾여 끝나면 점을 찍지 않는다
    expect(laneDots(const [LaneMark(0, LaneRole.endNode), gone]), isEmpty);
    // 다른 자리의 점은 그대로다
    expect(laneDots(const [LaneMark(1, LaneRole.pass), gone]), const [gone]);
  });
}
