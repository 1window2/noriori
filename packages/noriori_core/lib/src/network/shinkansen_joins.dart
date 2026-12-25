import '../date/date_span.dart';
import '../date/period.dart';
import 'network.dart';

/// 두 新幹線이 한 줄로 이어지는 자리: [node]에서 [from]이 끝나고 [to]가 시작한다. 두 방향이 한 쌍으로 든다.
typedef ShinkansenJoin = ({String node, String from, String to});

/// 그날 이름만 바뀌고 선로는 한 줄인 두 新幹線의 자리(新大阪, 博多, 新青森). 순위의 환승 수가 여기서는 0이다. 역 이름이나 노선 이름은 보지 않고
/// 다음을 모두 만족하는 자리를 센다.
/// 1. 두 노선이 모두 新幹線이다.
/// 2. 선로가 그날 확실히 이어져 있다(`route_link` continue).
/// 3. 두 노선이 모두 그 역에서 끝난다: 그 역에서 나가는 이웃 역이 노선마다 하나다.
/// 4. 진행 방향을 바꾸지 않는다(1982~1985년의 大宮는 두 노선이 끝나고 선로도 이어지지만 되돌아 나간다).
///
/// 新幹線 밖에서는 선로가 이어진다는 것만으로 열차가 이어 다닌다고 말할 수 없다(공장 입장에만 쓰는 접속도 있다). 그쪽의 직통은 운행 계통 표
/// ([NetworkData.services])에 있을 때만 환승이 아니다. 모든 날의 망(null)은 어느 날의 끝인지 말할 수 없어 비어 있다.
Set<ShinkansenJoin> shinkansenJoinsOn(Network network, DateSpan? day) {
  if (day == null) return const {};
  final kept = _kept[network] ??= {};
  final key = (day.lo, day.hi);
  final found = kept.remove(key) ?? _joinsOn(network, day);
  kept[key] = found;
  if (kept.length > _daysKept) kept.remove(kept.keys.first);
  return found;
}

/// 선로망마다 최근에 쓴 날의 답.
final _kept = Expando<Map<(String, String), Set<ShinkansenJoin>>>('shinkansen joins');
const _daysKept = 6;

Set<ShinkansenJoin> _joinsOn(Network network, DateSpan day) {
  final shinkansen = network.data.shinkansenLines;
  bool endsAt(String line, String node) =>
      {
        for (final route in network.routesOfLine(line))
          for (final hop in network.hops(route))
            if (hop.a == node || hop.b == node)
              if (network.edgeOwned(route, hop.edge, day, passSuspended: true).ridable) hop.a == node ? hop.b : hop.a,
      }.length ==
      1;

  final through = <ShinkansenJoin, List<NetPeriod>>{};
  final turned = <ShinkansenJoin>{};
  for (final link in network.data.trackLinks) {
    if (link.fork) continue;
    if (!shinkansen.contains(link.line) || !shinkansen.contains(link.otherLine)) continue;
    if (!stateOfPeriod(day, link.period).possible) continue;
    for (final join in [
      (node: link.node, from: link.line, to: link.otherLine),
      (node: link.node, from: link.otherLine, to: link.line),
    ]) {
      if (link.reverse) {
        turned.add(join);
      } else {
        (through[join] ??= []).add(link.period);
      }
    }
  }
  return {
    for (final MapEntry(key: join, value: periods) in through.entries)
      if (!turned.contains(join) && surelyCovered(day, periods) && endsAt(join.from, join.node) && endsAt(join.to, join.node)) join,
  };
}
