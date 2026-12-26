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

  test('바꾼 날이 범위면 확실한 줄을 먼저, 둘 다 아마면 둘 다', () {
    final net = network([
      line('l_x', '21', span('2010-01-01', '2016-11-11', null, '2016-11-20')),
      line('l_x', '22', span('2016-11-11', null, '2016-11-20')),
      line('l_x', '30', span('2010-01-01', '2016-11-11', null, '2016-11-20'), platform: '東'),
      line('l_y', '7', span('2000-01-01')),
    ]);
    expect(texts(net.stationNumbers('n_a', day: '2016-11-15')), ['21', '22', '30', '7']);
    expect(texts(net.stationNumbers('n_a', day: '2016-11-20')), ['22', '7']);
    final late = network([line('l_x', '21', span('2010-01-01', '2016-11-20')), line('l_x', '22', span('2016-11-11', null, '2016-11-20'))]);
    expect(texts(late.stationNumbers('n_a', day: '2016-11-15')), ['21']);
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
