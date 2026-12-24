import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/record/controller/record_session_controller.dart';
import 'package:noriori/features/record/ui/session_save_bar.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';

// 선택기 컨트롤러의 드문 갈래를 작은 선로망으로 본다 (9회차 4차 점검 R4B-06·R4B-19).
// 실제 판에는 넘겨받은 출발역에서 한 방향 이유가 나오는 입력이 없다(지선 174곳을 넘겨 눌러 0건).

const _ongoing = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);

/// 계통 o: a–b–c–d–e. b→c는 한 방향이고 c는 하차전용이다.
Network _network() => Network(
      NetworkData(
        routes: const [NetRoute(id: 'o', lineId: 'l', role: 'main', fromNode: 'a', toNode: 'e', closed: false)],
        edges: const [
          NetEdge(id: 'ab', n: 1, from: 'a', to: 'b', meters: 1000),
          NetEdge(id: 'bc', n: 2, from: 'b', to: 'c', meters: 1000),
          NetEdge(id: 'cd', n: 3, from: 'c', to: 'd', meters: 1000),
          NetEdge(id: 'de', n: 4, from: 'd', to: 'e', meters: 1000),
        ],
        routeEdges: const [
          NetRouteEdge(routeId: 'o', seq: 0, edgeId: 'ab'),
          NetRouteEdge(routeId: 'o', seq: 1, edgeId: 'bc'),
          NetRouteEdge(routeId: 'o', seq: 2, edgeId: 'cd'),
          NetRouteEdge(routeId: 'o', seq: 3, edgeId: 'de'),
        ],
        stops: [
          for (final (seq, node) in ['a', 'b', 'c', 'd', 'e'].indexed)
            NetStop(routeId: 'o', seq: seq, node: node, kmCum: null, isStop: true, period: _ongoing),
        ],
        attrs: [
          for (final edge in ['ab', 'bc', 'cd', 'de'])
            NetAttr(edgeId: edge, lineId: 'l', operatorId: 'o', lineageId: 'lg', carryoverGroup: 'c', period: _ongoing),
        ],
        lives: [for (final edge in ['ab', 'bc', 'cd', 'de']) NetLife(edgeId: edge, suspended: false, period: _ongoing)],
        units: const [],
        publicNodes: const {'a', 'b', 'c', 'd', 'e'},
        nodeGroups: const {},
        oneWays: const [NetOneWay(routeId: 'o', edgeId: 'bc', from: 'b', to: 'c', period: _ongoing)],
        stopDirections: const [
          NetStopDirection(routeId: 'o', node: 'c', direction: seqUp, label: 'down', use: 'alight', period: _ongoing),
        ],
      ),
    );

SelectorRow _row(int seq, String node) =>
    SelectorRow(seq: seq, node: node, state: StopState.open, selectable: true, kmCum: seq.toDouble(), links: const []);

/// 다른 계통에서 넘겨받은 출발역 [from]만 고른 상태. 이 계통의 줄에는 그 역이 없다(seq −1).
ProviderContainer _carried(String from, List<SelectorRow> rows) {
  final container = ProviderContainer(
    overrides: [
      networkProvider.overrideWithValue(_network()),
      recordSessionProvider.overrideWithBuild(
        (ref, notifier) => RecordSessionState(floorDate: defaultFloorDate, lineId: 'l', routeId: 'o', rows: rows, visible: rows, from: StopPick(-1, from)),
      ),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  test('넘겨받은 출발역이 한 방향 정차에 막히면 던지지 않고 그 역을 알린다', () {
    final rows = [_row(0, 'a'), _row(1, 'b'), _row(3, 'd'), _row(4, 'e')];
    final container = _carried('c', rows);
    final session = container.read(recordSessionProvider.notifier);
    // 하차전용 c에서 d로는 떠날 수 없다
    final note = session.tap(rows[2]);
    expect(note?.kind, OneWayKind.stop);
    expect(note?.node, 'c', reason: '막힌 곳은 출발역이다');
    expect(note?.canReverse, isFalse, reason: '줄이 없는 출발역은 뒤집어 고를 수 없다');
    final state = container.read(recordSessionProvider);
    expect((state.from?.seq, state.from?.node, state.to), (-1, 'c', null), reason: '넘겨받은 출발역은 남는다');
  });

  test('넘겨받은 출발역에서 한 방향 구간을 거꾸로 고르면 받지 않고, 방향 바꾸기도 출발역을 지우지 않는다', () {
    final rows = [_row(0, 'a'), _row(1, 'b'), _row(3, 'd'), _row(4, 'e')];
    final container = _carried('c', rows);
    final session = container.read(recordSessionProvider.notifier);
    // c→b는 b→c 한 방향 구간을 거꾸로 간다
    final note = session.tap(rows[1]);
    expect(note?.kind, OneWayKind.section);
    expect(note?.canReverse, isFalse);
    expect(session.reverse(note!), isNull);
    final state = container.read(recordSessionProvider);
    expect((state.from?.seq, state.from?.node, state.to), (-1, 'c', null));
  });

  test('말풍선이 떠 있는 사이 줄이 바뀌었으면 방향 바꾸기는 고른 것을 그대로 둔다', () {
    final rows = [_row(0, 'a'), _row(1, 'b'), _row(2, 'c'), _row(3, 'd')];
    final container = ProviderContainer(
      overrides: [
        networkProvider.overrideWithValue(_network()),
        recordSessionProvider.overrideWithBuild(
          (ref, notifier) => RecordSessionState(floorDate: defaultFloorDate, lineId: 'l', routeId: 'o', rows: rows, visible: rows),
        ),
      ],
    );
    addTearDown(container.dispose);
    final session = container.read(recordSessionProvider.notifier);
    session.tap(rows[3]);
    // 날짜가 바뀌어 순번이 새로 매겨진 뒤의 낡은 안내: 순번 7·9는 지금 줄에 없다
    const stale = OneWayNote.section(down: false, from: StopPick(7, 'x'), to: StopPick(9, 'y'));
    expect(session.reverse(stale), isNull);
    expect(container.read(recordSessionProvider).from?.node, 'd');
  });

  testWidgets('바퀴 수는 한도에서 늘리기 단추가 꺼진다', (tester) async {
    final changes = <int>[];
    Future<void> pump(int laps) => tester.pumpWidget(
          TranslationProvider(
            child: MaterialApp(
              theme: appTheme(Brightness.light),
              home: Scaffold(body: LapCounter(laps: laps, onChanged: changes.add)),
            ),
          ),
        );
    IconButton more() => tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.add));
    await pump(maxLaps - 1);
    expect(more().onPressed, isNotNull);
    await tester.tap(find.byIcon(Icons.add));
    expect(changes, [maxLaps]);
    await pump(maxLaps);
    expect(more().onPressed, isNull, reason: '조용히 잘리지 않고 단추가 꺼진다');
  });

  testWidgets('이설이 여러 번이면 시점을 아래 기간과 같은 날짜 꼴로 적는다', (tester) async {
    const options = [
      RelocationOption(asOf: '1950-01-01', meters: 1000, until: '1968-08-05'),
      RelocationOption(asOf: '1968-08-05', meters: 1100, until: '1980-10-01'),
      RelocationOption(asOf: '1980-10-01', meters: 1200),
    ];
    late String label;
    await tester.pumpWidget(TranslationProvider(
      child: Builder(builder: (context) {
        label = relocationLabel(context, options, options[1]);
        return const SizedBox();
      }),
    ));
    expect(relocationSpan(options, options[1]), '1968.8.5~1980.10.1');
    expect(label, contains('1968.8.5'));
  });
}
