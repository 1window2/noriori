import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

/// 역 번호 고르기 (DESIGN §2.7 「역 번호」): 날짜, 주인, 바꾼 날이 범위인 번호.
NetPeriod span(String from, [String? to, String? fromHi, String? toHi]) => NetPeriod.fromRow(
      fromLo: from,
      fromHi: fromHi ?? from,
      toLo: to ?? DateSpan.maxDate,
      toHi: toHi ?? to ?? DateSpan.maxDate,
    );

StationNumber line(String line, String text, NetPeriod period, {String? platform}) =>
    StationNumber(node: 'n_a', lineId: line, text: text, body: text, ord: 1, platform: platform, period: period);

Network network(List<StationNumber> numbers) => Network(NetworkData(
      routes: const [],
      edges: const [],
      routeEdges: const [],
      stops: const [],
      attrs: const [],
      lives: const [],
      units: const [],
      publicNodes: const {},
      nodeGroups: const {},
      stationNumbers: numbers,
    ));

void main() {
  List<String> texts(List<StationNumber> rows) => [for (final row in rows) row.text];

  test('번호를 바꾼 역은 그날의 번호, 날짜가 없으면 지금 번호', () {
    final net = network([line('l_x', '21', span('2010-01-01', '2018-04-01')), line('l_x', '22', span('2018-04-01'))]);
    expect(texts(net.stationNumbers('n_a', day: '2018-03-31')), ['21']);
    expect(texts(net.stationNumbers('n_a', day: '2018-04-01')), ['22']);
    expect(texts(net.stationNumbers('n_a')), ['22']);
    expect(net.stationNumbers('n_a', day: '2009-12-31'), isEmpty);
    expect(net.stationNumbers('n_none'), isEmpty);
  });

  test('바꾼 날이 범위면 확실한 줄을 먼저, 둘 다 아마면 새 번호만', () {
    final net = network([
      line('l_x', '21', span('2010-01-01', '2016-11-11', null, '2016-11-20')),
      line('l_x', '22', span('2016-11-11', null, '2016-11-20')),
      line('l_x', '30', span('2010-01-01', '2016-11-11', null, '2016-11-20'), platform: '東'),
      line('l_y', '7', span('2000-01-01')),
    ]);
    expect(texts(net.stationNumbers('n_a', day: '2016-11-15')), ['22', '30', '7']);
    expect(texts(net.stationNumbers('n_a', day: '2016-11-20')), ['22', '7']);
    final late = network([line('l_x', '21', span('2010-01-01', '2016-11-20')), line('l_x', '22', span('2016-11-11', null, '2016-11-20'))]);
    expect(texts(late.stationNumbers('n_a', day: '2016-11-15')), ['21']);
  });

  test('이어받지 않은 두 번호는 둘 다 아마여도 함께 보인다', () {
    final net = network([
      line('l_x', '5', span('2012-12-18', null, '2012-12-25')),
      line('l_x', '6', span('2012-12-18', null, '2012-12-25')),
    ]);
    expect(texts(net.stationNumbers('n_a', day: '2012-12-17')), isEmpty);
    expect(texts(net.stationNumbers('n_a', day: '2012-12-20')), ['5', '6']);
  });

  test('세 번 바뀐 번호가 모두 아마면 가장 늦은 것만', () {
    final net = network([
      line('l_x', '1', span('2010-01-01', '2016-01-01', null, '2016-12-31')),
      line('l_x', '2', span('2016-01-01', '2016-06-01', '2016-12-31', '2017-12-31')),
      line('l_x', '3', span('2016-06-01', null, '2017-12-31')),
    ]);
    expect(texts(net.stationNumbers('n_a', day: '2016-07-01')), ['3']);
  });

  test('언제부터인지 모르는 번호는 확실한 날부터 보이고, 끝을 아는 옛 번호를 이어받았으면 그 옛 번호가 끝날 수 있는 날부터 보인다', () {
    final alone = network([line('l_x', 'S01', span(NetPeriod.minDate, null, '2024-04-28'))]);
    expect(texts(alone.stationNumbers('n_a', day: '1960-01-01')), isEmpty);
    expect(texts(alone.stationNumbers('n_a', day: '2024-04-27')), isEmpty);
    expect(texts(alone.stationNumbers('n_a', day: '2024-04-28')), ['S01']);
    expect(texts(alone.stationNumbers('n_a')), ['S01']);

    final heir = network([
      line('l_x', '21', span('2010-01-01', '2015-01-01', null, '2015-12-31')),
      line('l_x', '22', span(NetPeriod.minDate, null, '2018-03-18')),
    ]);
    expect(texts(heir.stationNumbers('n_a', day: '2009-12-31')), isEmpty);
    expect(texts(heir.stationNumbers('n_a', day: '2012-01-01')), ['21']);
    expect(texts(heir.stationNumbers('n_a', day: '2015-06-01')), ['22']);
    expect(texts(heir.stationNumbers('n_a', day: '2017-01-01')), ['22']);

    // 다른 승강장이나 다른 노선의 옛 번호는 이어받은 것이 아니다
    final apart = network([
      line('l_x', '21', span('2010-01-01', '2015-01-01'), platform: '東'),
      line('l_y', '9', span('2010-01-01', '2015-01-01')),
      line('l_x', '22', span(NetPeriod.minDate, null, '2018-03-18')),
    ]);
    expect(texts(apart.stationNumbers('n_a', day: '2017-01-01')), isEmpty);
  });

  test('주인으로 고르기: 노선과 운행 계통', () {
    final net = network([
      line('l_x', '1', span('2000-01-01')),
      line('l_y', '2', span('2000-01-01')),
      StationNumber(node: 'n_a', serviceId: 's_x', text: 'JY01', symbol: 'JY', body: '01', ord: 1, period: span('2016-10-01')),
    ]);
    expect(texts(net.stationNumbers('n_a', lineId: 'l_x')), ['1']);
    expect(texts(net.stationNumbers('n_a', serviceId: 's_x')), ['JY01']);
    expect(texts(net.stationNumbers('n_a', lineId: 'l_y', serviceId: 's_x')), ['2', 'JY01']);
    expect(net.stationNumbers('n_a').last.owner, 's_x');
  });

  test('역 번호와 이어 그리는 기호: 견본 번호가 든 그림만 다른 벡터를 쓴다', () {
    const sample = LineEmblem(id: 'a', show: EmblemShow.vector, vector: 'real/a', combineVector: 'a/a');
    const plain = LineEmblem(id: 'b', show: EmblemShow.vector, vector: 'b');
    expect((sample.vector, sample.numberVector), ('real/a', 'a/a'));
    expect(plain.numberVector, 'b');
    expect(sample == const LineEmblem(id: 'a', show: EmblemShow.vector, vector: 'real/a'), isFalse);
  });
}
