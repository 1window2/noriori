import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

/// 기간 판정은 `date/period.dart` 한 파일이다 (10회차). 표마다 따로 견주던 「끝 상한 == 시작 하한」과 그날 판정을 여기 함수가 대신한다.
void main() {
  /// EDTF 값 둘로 기간을 만든다. 시작이 null이면 모름, 끝이 null이면 영업 중.
  NetPeriod period(String? from, [String? to]) {
    final a = from == null ? null : DateSpan.parse(from), b = to == null ? null : DateSpan.parse(to);
    return NetPeriod.fromRow(
      fromLo: a?.lo ?? NetPeriod.minDate,
      fromHi: a?.hi ?? NetPeriod.minDate,
      toLo: b?.lo ?? DateSpan.maxDate,
      toHi: b?.hi ?? DateSpan.maxDate,
    );
  }

  group('follows: 앞 기간의 끝과 뒤 기간의 시작이 잇닿는가 (R4B-21)', () {
    test('같은 하루면 확실, 하루라도 다르면 아니다', () {
      expect(follows(period('1950-01-01', '1987-04-01'), period('1987-04-01')), Sure.yes);
      expect(follows(period('1950-01-01', '1987-03-31'), period('1987-04-01')), Sure.no);
    });

    test('같은 범위를 함께 쓰는 두 행은 잇닿을 수 있다. 끝 상한과 시작 하한이 달라도 놓치지 않는다', () {
      final old = period('1950-01-01', '1965-XX-XX'), next = period('1965-XX-XX');
      expect(old.toHi == next.fromLo, isFalse);
      expect(follows(old, next), Sure.maybe);
      // 범위가 서로 닿지 않으면 아니다
      expect(follows(period('1950-01-01', '1965-XX-XX'), period('1967-XX-XX')), Sure.no);
      // 하루와 범위: 그 하루가 범위 안이면 아마
      expect(follows(period('1950-01-01', '1965-06-01'), period('1965-XX-XX')), Sure.maybe);
      expect(follows(period('1950-01-01', '1966-06-01'), period('1965-XX-XX')), Sure.no);
    });

    test('끝이 없는 기간 뒤, 시작을 모르는 기간 앞은 잇닿지 않는다', () {
      expect(follows(period('1950-01-01'), period('1987-04-01')), Sure.no);
      expect(follows(period('1950-01-01', '1987-04-01'), period(null)), Sure.no);
    });
  });

  test('succeeds: 차례로 바뀐 두 기간에서 어느 쪽이 뒤인가', () {
    final old = period('2010-01-01', '2016-XX-XX'), next = period('2016-XX-XX');
    expect((succeeds(old, next), succeeds(next, old)), (true, false));
    expect(succeeds(period('2010-01-01', '2016-04-01'), period('2016-04-01')), isTrue);
    expect(succeeds(period('2010-01-01', '2015-XX-XX'), next), isFalse, reason: '사이가 비면 이어받은 것이 아니다');
    // 시작을 모르는 뒤는 끝을 아는 앞보다 늦게 끝나고, 앞이 끝날 때 이미 시작했을 수 있을 때만이다
    NetPeriod from(String hi, [String? to]) =>
        NetPeriod.fromRow(fromLo: NetPeriod.minDate, fromHi: hi, toLo: to ?? DateSpan.maxDate, toHi: to ?? DateSpan.maxDate);
    expect(succeeds(old, from('2018-03-18')), isTrue);
    expect(succeeds(old, from('2015-12-31')), isFalse);
    expect(succeeds(old, from('2018-03-18', '2016-12-31')), isFalse);
    expect(succeeds(period('2010-01-01'), from('2018-03-18')), isFalse);
  });

  test('precedes: 앞 기간이 끝난 뒤에 뒤 기간이 시작하는가', () {
    expect(precedes(period('1950-01-01', '1960-01-01'), period('1987-04-01')), Sure.yes);
    expect(precedes(period('1950-01-01', '1987-04-01'), period('1987-04-01')), Sure.yes);
    expect(precedes(period('1950-01-01', '1965-XX-XX'), period('1965-XX-XX')), Sure.maybe);
    expect(precedes(period('1950-01-01', '1990-01-01'), period('1987-04-01')), Sure.no);
    expect(precedes(period('1950-01-01'), period('1987-04-01')), Sure.no);
  });

  test('overlap: 좁게 보아도 겹치면 확실, 넓게 보아야 겹치면 아마', () {
    expect(overlap(period('1950-01-01', '1970-01-01'), period('1960-01-01', '1980-01-01')), Sure.yes);
    expect(overlap(period('1950-01-01', '1970-01-01'), period('1970-01-01')), Sure.no);
    expect(overlap(period('1950-01-01', '1965-XX-XX'), period('1965-XX-XX')), Sure.maybe);
    expect(overlap(period(null, '1970-01-01'), period('1960-01-01')), Sure.yes);
  });

  test('ranInYear: 폐지 연도만 아는 구간은 그해에 영업한 것으로 친다', () {
    expect(ranInYear(period('1950-01-01', '1987-04-01'), 1987), Sure.yes);
    expect(ranInYear(period('1950-01-01', '1987-01-01'), 1987), Sure.no);
    expect(ranInYear(period('1950-01-01', '1987-XX-XX'), 1987), Sure.yes);
    expect(ranInYear(period('198X-XX-XX'), 1985), Sure.maybe);
    expect(ranInYear(period('1990-06-01'), 1989), Sure.no);
  });

  test('coversAll: 이은 기간이 처음부터 끝까지 덮는가', () {
    final life = [period('1950-01-01', '2000-01-01')];
    expect(coversAll([period('1950-01-01', '1970-01-01'), period('1970-01-01', '2000-01-01')], life), isTrue);
    expect(coversAll([period('1950-01-01', '1970-01-01'), period('1971-01-01', '2000-01-01')], life), isFalse);
    expect(coversAll(const [], life), isFalse);
  });

  group('이름이 끝나는 날 (사용자 결정 2026-12-04)', () {
    const floor = '1950-01-01';

    test('끝이 정해진 범위(한 해 안, 기준일 전)는 가장 늦은 날까지 옛 이름이다', () {
      expect(settledRange('1964-01-01', '1964-12-31', floor: floor), isTrue);
      expect(settledRange('1949-09-01', '1950-01-01', floor: floor), isTrue);
      expect(settledRange('1930-01-01', '1945-12-31', floor: floor), isTrue);
      expect(nameEndDay(period('1930-01-01', '1964-XX-XX'), floor: floor), '1964-12-31');
      expect(nameEndDay(period('1930-01-01', '1964-04-12'), floor: floor), '1964-04-12');
    });

    test('정해지지 않은 넓은 범위는 가장 이른 날부터 뒤 이름이다', () {
      expect(settledRange('1965-01-01', '2026-11-20', floor: floor), isFalse);
      expect(nameEndDay(period('1930-01-01', '[1965-01-01..2026-11-20]'), floor: floor), '1965-01-01');
      // 판정은 그 팩이 적은 기준일로 한다
      expect(nameEndDay(period('1930-01-01', '[1940-01-01..1955-12-31]'), floor: floor), '1940-01-01');
      expect(nameEndDay(period('1930-01-01', '[1940-01-01..1955-12-31]'), floor: '1960-01-01'), '1955-12-31');
    });

    test('그날 이름: 넓은 범위로 끝난 옛 이름은 가장 이른 날부터 지금 이름에 자리를 내준다', () {
      final rows = [
        const NameRow(text: '井口'),
        NameRow(text: '井ノ口', period: period('1930-01-01', '[1965-01-01..2026-11-20]')),
      ];
      expect(pickName(rows, date: '1964-12-31', floor: floor), '井ノ口');
      expect(pickName(rows, date: '1965-01-01', floor: floor), '井口');
      expect(pickName(rows, date: '2000-06-15', floor: floor), '井口');
      // 한 해 안에서 끝난 이름은 그해 끝까지 옛 이름이다
      final settled = [const NameRow(text: '新'), NameRow(text: '旧', period: period('1930-01-01', '1964-XX-XX'))];
      expect(pickName(settled, date: '1964-10-01', floor: floor), '旧');
      expect(pickName(settled, date: '1965-01-01', floor: floor), '新');
    });
  });

  test('sortByPeriod: 시작이 이른 것, 같으면 끝이 이른 것이 먼저이고 같은 기간은 들어온 차례다', () {
    final rows = [
      ('c', period('1987-04-01')),
      ('a', period('1950-01-01', '1987-04-01')),
      ('d', period('1987-04-01')),
      ('b', period('1950-01-01')),
      ('z', period(null, '1940-01-01')),
    ];
    sortByPeriod(rows, (row) => row.$2);
    expect([for (final row in rows) row.$1], ['z', 'a', 'b', 'c', 'd']);
  });

  group('계절 운행: 비시즌 행이 만들어진 범위 뒤의 날 (9회차 결정 3-10c)', () {
    NetPeriod days(String from, String to) => NetPeriod.fromRow(fromLo: from, fromHi: from, toLo: to, toHi: to);
    const open = NetPeriod.fromRow(fromLo: '1950-01-01', fromHi: '1950-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);
    // 칸 ab는 4월~11월 운행이고 비시즌 행이 2027년까지 있다. 칸 bc는 2018년에 계절 운행이 끝났다. 칸 cd는 12월~5월 운행이다
    Network network({String? asOf = '2026-11-20'}) => Network(NetworkData(
          routes: const [NetRoute(id: 'r', lineId: 'l', role: 'main', fromNode: 'a', toNode: 'd', closed: false)],
          edges: const [
            NetEdge(id: 'ab', n: 1, from: 'a', to: 'b', meters: 1000),
            NetEdge(id: 'bc', n: 2, from: 'b', to: 'c', meters: 1000),
            NetEdge(id: 'cd', n: 3, from: 'c', to: 'd', meters: 1000),
          ],
          routeEdges: const [
            NetRouteEdge(routeId: 'r', seq: 1, edgeId: 'ab'),
            NetRouteEdge(routeId: 'r', seq: 2, edgeId: 'bc'),
            NetRouteEdge(routeId: 'r', seq: 3, edgeId: 'cd'),
          ],
          stops: [
            for (final (i, node) in ['a', 'b', 'c', 'd'].indexed) NetStop(routeId: 'r', seq: i, node: node, kmCum: i * 1.0, isStop: true, period: open),
          ],
          attrs: [
            for (final edge in ['ab', 'bc', 'cd']) NetAttr(edgeId: edge, lineId: 'l', operatorId: 'o', lineageId: 'x', carryoverGroup: 'x', period: open),
          ],
          lives: [for (final edge in ['ab', 'bc', 'cd']) NetLife(edgeId: edge, suspended: false, period: open)],
          units: const [],
          publicNodes: const {'a', 'b', 'c', 'd'},
          nodeGroups: const {},
          seasonOff: [
            NetSeasonOff(lineId: 'l', edge: 'ab', period: days('2026-12-01', '2027-04-15')),
            NetSeasonOff(lineId: 'l', edge: 'ab', period: days('2027-12-01', '2028-01-01')),
            NetSeasonOff(lineId: 'l', edge: 'bc', period: days('2017-12-01', '2018-04-15')),
            NetSeasonOff(lineId: 'l', routeId: 'r2', edge: 'cd', period: days('2027-05-10', '2027-12-20')),
          ],
          seasonRules: const [
            NetSeasonRule(lineId: 'l', fromMonth: 4, toMonth: 11),
            NetSeasonRule(lineId: 'l', routeId: 'r2', fromMonth: 12, toMonth: 5),
          ],
          asOf: asOf,
        ));
    LifeState on(Network network, String edge, String date) => network.lifeOn(edge, DateSpan.parse(date));

    test('범위 안은 행 그대로다', () {
      final n = network();
      expect(on(n, 'ab', '2027-02-01'), LifeState.offSeason);
      expect(on(n, 'ab', '2027-04-15'), LifeState.open);
      expect(on(n, 'ab', '2027-12-15'), LifeState.offSeason);
    });

    test('범위 뒤는 보통 운행 달로 본다: 그 날짜의 달이 모두 운행 달 밖일 때만 비시즌이다', () {
      final n = network();
      expect(on(n, 'ab', '2028-01-15'), LifeState.offSeason);
      expect(on(n, 'ab', '2028-03-31'), LifeState.offSeason);
      // 운행 달 안의 며칠은 해마다 달라 알 수 없다: 영업으로 둔다
      expect(on(n, 'ab', '2028-04-01'), LifeState.open);
      expect(on(n, 'ab', '2029-11-30'), LifeState.open);
      expect(on(n, 'ab', '2029-12-01'), LifeState.offSeason);
      // 달·해로만 아는 날짜
      expect(on(n, 'ab', '2029-02-XX'), LifeState.offSeason);
      expect(on(n, 'ab', '[2029-12-20..2030-01-10]'), LifeState.offSeason);
      expect(on(n, 'ab', '[2029-03-20..2030-04-10]'), LifeState.open);
      expect(on(n, 'ab', '2029-XX-XX'), LifeState.open);
    });

    test('해를 넘기는 운행 달(12월~5월)과 계통에 붙은 규칙', () {
      final n = network();
      expect(on(n, 'cd', '2028-01-15'), LifeState.open);
      expect(on(n, 'cd', '2028-08-15'), LifeState.offSeason);
      expect(on(n, 'cd', '2028-12-01'), LifeState.open);
    });

    test('마지막 해에 비시즌이 없는 칸(계절 운행이 끝난 칸)과 기준 시점을 모르는 판은 그대로 영업이다', () {
      expect(on(network(), 'bc', '2028-01-15'), LifeState.open);
      expect(on(network(asOf: null), 'ab', '2028-01-15'), LifeState.open);
    });
  });

  test('운행 토막은 시작일이 들고 끝날은 들지 않는다', () {
    const window = (from: '1985-10-10', to: '1985-10-12');
    expect({for (final day in ['1985-10-09', '1985-10-10', '1985-10-11', '1985-10-12', null]) day: inWindow(day, window)},
        {'1985-10-09': false, '1985-10-10': true, '1985-10-11': true, '1985-10-12': false, null: false});
  });
}
