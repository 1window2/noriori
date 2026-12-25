import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

void main() {
  test('계통 이름이 있으면 그것, 없으면 노선 이름', () {
    expect(shownLineName(service: '게이힌토호쿠선', line: '도카이도 본선'), (name: '게이힌토호쿠선', service: true));
    expect(shownLineName(service: null, line: '도카이도 본선'), (name: '도카이도 본선', service: false));
  });
}
