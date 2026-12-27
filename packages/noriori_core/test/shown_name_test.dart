import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

void main() {
  test('계통 이름이 있으면 그것, 없으면 노선 이름', () {
    expect(shownLineName(service: '게이힌토호쿠선', line: '도카이도 본선'), (name: '게이힌토호쿠선', service: true));
    expect(shownLineName(service: null, line: '도카이도 본선'), (name: '도카이도 본선', service: false));
  });

  test('사용자가 고른 열차 이름이 계통과 노선보다 먼저다', () {
    expect(shownLineName(train: '하루카', service: '교토선', line: '도카이도 본선'), (name: '하루카', service: true));
    expect(shownLineName(train: '하루카', service: null, line: '도카이도 본선'), (name: '하루카', service: true));
    expect(shownLineName(train: null, service: '교토선', line: '도카이도 본선'), (name: '교토선', service: true));
  });

  test('열차의 종별: 구간으로 부르는 유료 특급은 특급, 공항 열차는 이름에 快速이 있을 때만 쾌속', () {
    expect(trainClass('route_group', const ['大阪難波～賢島']), 'ltd_exp');
    expect(trainClass('airport', const ['はるか', 'Haruka']), 'ltd_exp');
    expect(trainClass('airport', const ['エアポート', '快速エアポート']), 'rapid');
    expect(trainClass('night', const ['はやぶさ']), 'night');
  });
}
