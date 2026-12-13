import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/features/record/controller/record_session_controller.dart';
import 'package:noriori_core/noriori_core.dart';

SelectorRow _row(String node, StopState state, {String? open, String? reopen}) =>
    SelectorRow(seq: 0, node: node, state: state, selectable: false, kmCum: null, links: const [], openDate: open, reopenDate: reopen);

/// 날짜를 고른 화면에서 그날 아직 열지 않은 역은 연 날의 이름으로 적는다 (10-2회차 C2).
void main() {
  test('그날 뒤에 연 역만 연 날로 읽는다', () {
    expect(
      openingDays([
        _row('a', StopState.beforeOpen, open: '1955-12-01'),
        _row('b', StopState.open, open: '1900-01-01'),
        // 정차 시작을 모르는 역(가장 이른 날)이나 그날 연 역은 그날 이름 그대로다
        _row('c', StopState.beforeOpen, open: NetPeriod.minDate),
        _row('d', StopState.beforeOpen, open: '1952-06-01'),
        _row('e', StopState.beforeOpen),
      ], '1952-06-01'),
      {'a': '1955-12-01'},
    );
  });

  test('정차 공백에 든 역은 다시 서는 날로 읽고, 다시 서지 않는 폐역·운휴 역은 그날 이름이다', () {
    expect(
      openingDays([
        _row('a', StopState.closed, open: '1930-07-01', reopen: '1955-12-01'),
        _row('b', StopState.closed, open: '1930-07-01'),
        _row('c', StopState.suspended, open: '1930-07-01', reopen: '1955-12-01'),
      ], '1952-06-01'),
      {'a': '1955-12-01'},
    );
  });

  test('같은 역이 그날 열지 않은 행이 아닌 행으로도 있으면 그날 이름 그대로다 (접힌 줄과 줄기)', () {
    expect(
      openingDays([
        _row('a', StopState.beforeOpen, open: '1981-04-12'),
        _row('a', StopState.closed, open: '1900-01-01'),
      ], '1970-06-01'),
      isEmpty,
    );
  });

  test('한 역이 연 날이 다른 두 행이면 이른 날이다', () {
    expect(
      openingDays([
        _row('a', StopState.beforeOpen, open: '2016-12-10'),
        _row('a', StopState.beforeOpen, open: '2015-05-30'),
      ], '2011-03-12'),
      {'a': '2015-05-30'},
    );
  });
}
