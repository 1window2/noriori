import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

SelectorRow row(
  int seq,
  String node, {
  List<SelectorLink> links = const [],
  List<SelectorLink> gone = const [],
  StopState state = StopState.open,
  bool selectable = true,
  double? km,
  String? closeYear,
  String? savedAs,
  String? handedTo,
  String? handedOn,
  String? closedOn,
  bool handedEnded = false,
}) =>
    SelectorRow(
      seq: seq,
      node: node,
      state: state,
      selectable: selectable,
      
      kmCum: km,
      links: links,
      goneLinks: gone,
      closeYear: closeYear,
      savedAs: savedAs,
      handedTo: handedTo,
      handedOn: handedOn,
      closedOn: closedOn ?? handedOn,
      handedEnded: handedEnded,
    );

SelectorLink link(
  String kind,
  String line, {
  int seq = 1,
  String? flow,
  String? side,
  String? from,
  String? to,
  String? other,
  String? next,
  String? terminal,
  bool midway = false,
}) =>
    SelectorLink(
      seq: seq,
      kind: kind,
      otherLineId: line,
      otherRouteId: null,
      validFromLo: from,
      validToHi: to,
      flow: flow,
      side: side,
      otherNode: other,
      nextStop: next,
      terminal: terminal,
      midway: midway,
    );

Network companies() => Network(
      NetworkData(
        routes: const [],
        edges: const [],
        routeEdges: const [],
        stops: const [],
        attrs: [
          for (final (line, operator) in const [
            ('me', 'jr-east'),
            ('other-jr', 'jr-west'),
            ('private', 'keio'),
          ])
            NetAttr(
              edgeId: 'e',
              lineId: line,
              operatorId: operator,
              lineageId: line,
              carryoverGroup: line,
              period: const NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate),
            ),
        ],
        lives: const [],
        units: const [],
        publicNodes: const {},
        nodeGroups: const {},
        operators: const [
          NetOperator(id: 'jr-east', category: 'jr'),
          NetOperator(id: 'jr-west', category: 'jr'),
          NetOperator(id: 'keio', category: 'major'),
        ],
      ),
    );

/// 괄호(안내 줄)마다 (상태, 맨 위 줄, 맨 아래 줄, 해 또는 이어받은 노선)
List<(NoticeKind, String, String, String?)> spans(List<SelectorLine> out) {
  String name(BracketAnchor a) => switch (out.firstWhere(a.matches)) {
        StopLine(:final row) => row.node,
        ArchiveLine(:final stop) => stop.id,
        _ => '?',
      };
  return [for (final n in out.whereType<NoticeLine>()) (n.kind, name(n.top), name(n.bottom), n.year ?? n.lineId)];
}

void main() {
  final rules = DisplayRules(companies(), today: '2026-11-02');
  const all = DisplayOptions();

  List<SelectorLine> lines(
    List<SelectorRow> rows, {
    List<bool>? open,
    DisplayOptions options = all,
    List<ArchiveStop> stops = const [],
    List<ArchiveBranch> branches = const [],
    bool loop = false,
  }) =>
      rules.lines(
        lineId: 'me',
        rows: rows,
        openGaps: open ?? List.filled(rows.length - 1, true),
        options: options,
        closedRoute: loop,
        archiveStops: stops,
        archiveBranches: branches,
      );

  test('같은 회사인지는 그날 맡은 회사로 본다', () {
    // 神戸高速線: 1988-04-01까지 면허는 神戸高速鉄道 하나, 그 뒤는 회사마다 (§17 면허 사업자)
    NetAttr attr(String line, String operator, String from, [String? to]) => NetAttr(
          edgeId: 'e_$line',
          lineId: line,
          operatorId: operator,
          lineageId: line,
          carryoverGroup: line,
          period: NetPeriod.fromRow(fromLo: from, fromHi: from, toLo: to ?? DateSpan.maxDate, toHi: to ?? DateSpan.maxDate),
        );
    final kobe = DisplayRules(
      Network(
        NetworkData(
          routes: const [],
          edges: const [],
          routeEdges: const [],
          stops: const [],
          attrs: [
            attr('hankyu', 'kosoku', '1968-04-07', '1988-04-01'),
            attr('hankyu', 'hankyu', '1988-04-01'),
            attr('hanshin', 'kosoku', '1968-04-07', '1988-04-01'),
            attr('hanshin', 'hanshin', '1988-04-01'),
            attr('closed', 'kosoku', '1968-04-07', '1980-01-01'),
          ],
          lives: const [],
          units: const [],
          publicNodes: const {},
          nodeGroups: const {},
        ),
      ),
      today: '2026-11-30',
    );
    expect(kobe.sameCompany('hankyu', 'hanshin'), isFalse);
    expect(kobe.sameCompany('hankyu', 'hanshin', day: '1988-03-31'), isTrue);
    expect(kobe.sameCompany('hankyu', 'hanshin', day: '1988-04-01'), isFalse);
    // 폐선은 마지막 회사로 본다
    expect(kobe.sameCompany('closed', 'hankyu'), isFalse);
    expect(kobe.sameCompany('closed', 'hankyu', day: '1985-01-01'), isTrue);
    expect(kobe.sameCompany(null, 'hankyu'), isFalse);
  });

  group('환승', () {
    test('세로선 모양이 같으면 한 점이고 번호는 묶음이 둘 이상일 때만 붙는다', () {
      final one = rules.transfers(
        row(1, 'a', links: [link('transfer', 'private', flow: 'through')]),
        'me',
        all,
      );
      expect(one.single.number, isNull);
      final three = rules.transfers(
        row(
          1,
          'a',
          links: [
            link('transfer', 'private', flow: 'down'),
            link('transfer', 'other-jr', flow: 'through'),
            link('transfer', 'x', flow: 'up'),
          ],
        ),
        'me',
        all,
      );
      expect(three.map((g) => g.flow), [TransferFlow.through, TransferFlow.up, TransferFlow.down]);
      expect(three.map((g) => g.number), [1, 2, 3]);
    });

    test('번호는 그 역에 있는 묶음의 차례이고 없는 종류를 건너뛰지 않는다 (10-2회차 D5)', () {
      List<int?> numbers(List<String?> flows) => rules
          .transfers(
            row(1, 'a', links: [
              for (final (i, flow) in flows.indexed) link('transfer', 'l$i', flow: flow),
            ]),
            'me',
            all,
          )
          .map((g) => g.number)
          .toList();
      // 지나감과 아래에서 끝남만 있으면 ①② (DESIGN §2.9 환승 번호). 종류에 고정한 번호는 ①③이었다
      expect(numbers(['down', 'through']), [1, 2]);
      expect(numbers(['down', 'up']), [1, 2]);
      // 방향 모름은 번호를 따로 차지하지 않고 있는 묶음 뒤에 이어 붙는다(②④가 아니다)
      expect(numbers(['unknown', 'up']), [1, 2]);
      expect(numbers(['unknown', 'through']), [1, 2]);
      expect(numbers([null, 'through', 'up', 'down']), [1, 2, 3, 4]);
      expect(numbers(['down', 'unknown', 'through']), [1, 2, 3]);
      // 묶음이 하나면 번호가 없다 (DESIGN §8.1)
      expect(numbers(['down']), [null]);
      expect(numbers(['unknown']), [null]);
      expect(numbers(['up', 'up']), [null]);
    });

    test('같은 회사 → 현행 → 폐선 순이고 JR 각사는 하나로 본다', () {
      final groups = rules.transfers(
        row(
          1,
          'a',
          links: [
            link('transfer', 'private', flow: 'through'),
            link('transfer', 'gone', flow: 'through', to: '1980-01-01'),
            link('transfer', 'other-jr', flow: 'through'),
          ],
        ),
        'me',
        all,
      );
      expect(groups.single.items.map((i) => i.link.otherLineId), ['other-jr', 'private', 'gone']);
    });

    test('같은 노선이 방향별로 두 번 있어도 한 번만 적는다', () {
      final groups = rules.transfers(
        row(
          1,
          'a',
          links: [
            link('transfer', 'private', flow: 'through', next: 'x'),
            link('transfer', 'private', flow: 'through', next: 'y'),
          ],
        ),
        'me',
        all,
      );
      expect(groups.single.items, hasLength(1));
    });

    test('같은 노선이 모두 끝났으면 가장 늦게 끝난 연결을 남긴다 (枝光線 枝光駅前)', () {
      final groups = rules.transfers(
        row(1, 'a', gone: [
          link('transfer', 'private', flow: 'up', to: '1966-10-01', next: 'old'),
          link('transfer', 'private', flow: 'through', from: '1966-10-01', to: '1985-10-20'),
        ]),
        'me',
        all,
      );
      expect(groups.single.items.single.link.validToHi, '1985-10-20');
    });

    test('기록 하한 전에 끝난 연결은 옛 노선도 표시를 켰을 때만 흐리게 보인다 (감사 3회차 hokkaido_1-007)', () {
      final stop = row(1, 'a', links: [link('transfer', 'private', flow: 'through', to: '1944-10-16')]);
      expect(rules.transfers(stop, 'me', const DisplayOptions(showArchive: false)), isEmpty);
      expect(rules.transfers(stop, 'me', all).single.items.single.gone, isTrue);
    });

    test('지금 선로로 이어진 노선의 옛 환승은 끝난 환승으로 적지 않는다 (감사 3회차 kinki_1-07)', () {
      final groups = rules.transfers(
        row(
          1,
          'a',
          links: [link('continue', 'private', next: 'b'), link('transfer', 'x', flow: 'through')],
          gone: [link('transfer', 'private', flow: 'through', to: '1986-11-01')],
        ),
        'me',
        all,
      );
      expect([for (final group in groups) for (final item in group.items) item.link.otherLineId], ['x']);
    });

    test('이어받은 노선은 앞 노선을 이름으로만 둔다', () {
      final groups = rules.transfers(
        row(
          1,
          'a',
          links: [link('transfer', 'next', flow: 'down', from: '1987-03-15', terminal: 't')],
          gone: [link('transfer', 'old', flow: 'down', to: '1987-03-15', terminal: 't')],
        ),
        'me',
        all,
      );
      final item = groups.single.items.single;
      expect(item.link.otherLineId, 'next');
      expect(item.before.single.otherLineId, 'old');
    });

    test('앞 노선 연결이 운휴로 기간만 나뉘었어도 앞 노선 이름 하나로 묶는다 (十和田観光電鉄線 三沢)', () {
      final groups = rules.transfers(
        row(
          1,
          'a',
          links: [link('transfer', 'next', flow: 'down', from: '2010-12-04', terminal: 't')],
          gone: [
            link('transfer', 'old', flow: 'down', from: '1968-07-01', to: '2010-12-04', terminal: 't'),
            link('transfer', 'old', flow: 'down', to: '1968-05-16', terminal: 't'),
          ],
        ),
        'me',
        all,
      );
      final item = groups.single.items.single;
      expect(item.link.otherLineId, 'next');
      expect(item.before.map((link) => link.otherLineId), ['old']);
    });

    test('같은 노선이 다음 역만 바뀌어 기간이 나뉜 환승은 한 줄이다 (近鉄志摩線 鳥羽의 参宮線)', () {
      final groups = rules.transfers(
        row(
          1,
          'a',
          links: [link('transfer', 'jr', flow: 'up', from: '2020-03-14', next: 'm', terminal: 't')],
          gone: [
            link('transfer', 'jr', flow: 'up', from: '1989-07-16', to: '2020-03-14', next: 'i', terminal: 't'),
            link('transfer', 'jr', flow: 'up', from: '1970-03-01', to: '1989-07-16', next: 'm', terminal: 't'),
          ],
        ),
        'me',
        all,
      );
      final item = groups.single.items.single;
      expect(item.link.validFromLo, '2020-03-14');
      expect(item.before, isEmpty);
    });

    test('같은 사슬이 아닌 노선은 끝 역이 같아도 앞 노선으로 묶지 않는다 (札幌市電 西4丁目線 › 地下鉄南北線, 長野 信越本線 › 北陸新幹線)', () {
      final groups = rules.transfers(
        row(
          1,
          'a',
          links: [link('transfer', 'private', flow: 'through', from: '2015-03-14')],
          gone: [link('transfer', 'other-jr', flow: 'through', to: '2015-03-14')],
        ),
        'me',
        all,
      );
      final items = [for (final g in groups) ...g.items];
      expect([for (final i in items) i.link.otherLineId]..sort(), ['other-jr', 'private']);
      expect(items.every((i) => i.before.isEmpty), isTrue);
    });

    test('그날 없던 노선은 체크박스를 끄면 빠지고 켜면 3단계다', () {
      final stop = row(1, 'a', gone: [link('transfer', 'old', flow: 'through')]);
      expect(rules.transfers(stop, 'me', const DisplayOptions(showClosed: false)), isEmpty);
      expect(rules.transfers(stop, 'me', all).single.gone, isTrue);
    });
  });

  group('줄', () {
    test('분기는 역 위아래의 독립된 줄이고 side가 비면 아래다', () {
      final out = lines([
        row(0, 'a'),
        row(1, 'b', links: [
          link('branch', 'up', side: 'up'),
          link('branch', 'plain'),
        ]),
        row(2, 'c'),
      ]);
      expect(out.map((line) => line.runtimeType), [
        StopLine,
        BranchLine,
        StopLine,
        BranchLine,
        StopLine,
      ]);
      expect((out[1] as BranchLine).up, isTrue);
      expect((out[1] as BranchLine).gap, 0);
      expect((out[3] as BranchLine).up, isFalse);
      expect((out[3] as BranchLine).gap, 1);
      expect((out[2] as StopLine).branchUp, isTrue);
      expect((out[2] as StopLine).branchDown, isTrue);
    });

    test('같은 쪽에 여럿이면 줄이 쌓인다', () {
      final out = lines([
        row(0, 'a'),
        row(1, 'b', links: [link('branch', 'x'), link('branch', 'y')]),
        row(2, 'c'),
      ]);
      final branches = out.whereType<BranchLine>().toList();
      expect(branches.map((b) => b.stacked), [true, false]);
    });

    test('같은 상대의 같은 쪽 분기가 기간만 나뉘었으면 한 줄이다 (감사 3회차 kanto_1-002)', () {
      final out = lines([
        row(0, 'a'),
        row(1, 'b', links: [
          link('branch', 'x', side: 'up', to: '1963-12-01', terminal: 'old'),
          link('branch', 'x', side: 'up', from: '1963-12-01', terminal: 'new'),
        ]),
        row(2, 'c'),
      ]);
      final branches = out.whereType<BranchLine>().toList();
      expect(branches, hasLength(1));
      expect(branches.single.item.link.terminal, 'new');
    });

    test('줄기 끝의 이어짐은 노선마다 한 줄이고 방면을 모은다', () {
      final out = lines([
        row(0, 'a', links: [
          link('continue', 'x', seq: 0, next: 'p'),
          link('continue', 'x', seq: 0, next: 'q'),
          link('continue', 'y', seq: 0, next: 'r'),
        ]),
        row(1, 'b', links: [link('continue', 'z', next: 's')]),
      ]);
      final ends = out.whereType<EndLine>().toList();
      expect(ends, hasLength(3));
      expect(ends[0].items, hasLength(2));
      expect(ends[0].up, isTrue);
      expect(ends.last.up, isFalse);
      expect(out.first, isA<EndLine>());
      expect(out.last, isA<EndLine>());
    });

    test('같은 끝 직통 묶음은 현행을 역 가까이 두고, 현행이 하나라도 있으면 선은 현행색이다 (網走, 사용자 결정 2026-11-20)', () {
      final out = lines([
        row(0, 'a'),
        row(1, 'b', links: [
          link('continue', 'old', next: 'p', to: '1987-03-20'),
          link('continue', 'now', next: 'q'),
        ]),
      ]);
      final ends = out.whereType<EndLine>().toList();
      expect([for (final e in ends) e.items.first.link.otherLineId], ['now', 'old']);
      expect(ends.every((e) => e.stackLive), isTrue);
      expect(ends.map((e) => e.stackAt), [0, 1]);
    });

    test('역 사이 분기는 그 칸에 놓이고 역의 어깨를 만들지 않는다', () {
      final out = lines([
        row(0, 'a', links: [link('branch', 'x', seq: 0, midway: true)]),
        row(1, 'b'),
      ]);
      expect((out[0] as StopLine).branchDown, isFalse);
      expect((out[1] as BranchLine).item.link.midway, isTrue);
    });

    test('폐역은 끄면 숨고 현행 분기가 있으면 작은 노드로 남는다', () {
      final rows = [
        row(0, 'a'),
        row(1, 'x', state: StopState.closed, selectable: false),
        row(2, 'y', state: StopState.closed, selectable: false, links: [link('branch', 'l', seq: 2)]),
        row(3, 'b'),
      ];
      const off = DisplayOptions(showClosed: false);
      final visible = rules.visible(rows, off);
      expect(visible.map((r) => r.node), ['a', 'y', 'b']);
      final stop = lines(visible, options: off).whereType<StopLine>().firstWhere((s) => s.row.node == 'y');
      expect(stop.small, isTrue);
      expect(rules.visible(rows, all), hasLength(4));
    });

    test('분기선을 끄면 분기 줄이 없다', () {
      final out = lines(
        [row(0, 'a'), row(1, 'b', links: [link('branch', 'x')]), row(2, 'c')],
        options: const DisplayOptions(showBranches: false),
      );
      expect(out.whereType<BranchLine>(), isEmpty);
    });

    // 끝 역 너머 폐지 구간이 한 역뿐이면 그 역 줄에 폐지 해를 보인다 (사용자 결정 2026-11-18, 京王線 東八王子·宗谷本線 稚内桟橋)
    test('끝 역 너머 폐역이 한 역뿐이면 괄호로 묶고 그 역의 폐지 해를 보인다', () {
      final bottom = lines(
        [row(0, 'a'), row(1, 'b'), row(2, 'c', closeYear: '1963')],
        open: const [true, false],
      );
      // 한 역뿐인 폐지 구간도 괄호로 묶는다 (사용자 확인 2026-11-19)
      expect(spans(bottom), [(NoticeKind.closed, 'b', 'c', '1963')]);
      expect(bottom.whereType<StopLine>().firstWhere((l) => l.row.node == 'c').quiet, isFalse);
      final top = lines(
        [row(0, 'z', closeYear: '1950'), row(1, 'a'), row(2, 'b')],
        open: const [false, true],
      );
      expect(spans(top), [(NoticeKind.closed, 'z', 'a', '1950')]);
      expect(top.whereType<StopLine>().firstWhere((l) => l.row.node == 'z').quiet, isFalse);
    });

    test('영업 구간과 폐지 구간: 폐지 칸을 괄호 하나로 묶고 안내는 괄호 맨 위 역 바로 아래에 둔다', () {
      final out = lines(
        [row(0, 'a'), row(1, 'b'), row(2, 'c', closeYear: '2020'), row(3, 'd', closeYear: '2020')],
        open: const [true, false, false],
      );
      expect(spans(out), [(NoticeKind.closed, 'b', 'd', '2020')]);
      final b = out.indexWhere((line) => line is StopLine && line.row.node == 'b');
      expect(out[b + 1], isA<NoticeLine>());
    });

    test('이설로 폐지된 구간은 앞뒤 지금 역까지 괄호로 묶는다', () {
      // 駒ヶ嶺 · 新地 · 新地(旧) · 山下(旧) · 山下 · 浜吉田
      final out = lines(
        [row(0, 'z'), row(1, 'a'), row(2, 'a_old', closeYear: '2016'), row(3, 'b_old', closeYear: '2016'), row(4, 'b'), row(5, 'c')],
        open: const [true, false, false, false, true],
      );
      expect(spans(out), [(NoticeKind.closed, 'a', 'b', '2016')]);
      final a = out.indexWhere((line) => line is StopLine && line.row.node == 'a');
      expect(out[a + 1], isA<NoticeLine>());
    });

    test('없어진 역에서 끝나는 폐지 구간은 그 역에서 괄호를 닫는다', () {
      final out = lines(
        [row(0, 'z'), row(1, 'a'), row(2, 'b', closeYear: '2020'), row(3, 'c')],
        open: const [true, false, true],
      );
      expect(spans(out), [(NoticeKind.closed, 'a', 'b', '2020')]);
    });

    test('지금 역 사이 한 칸만 탈 수 없으면 괄호는 그 칸 하나다', () {
      final out = lines(
        [row(0, 'z'), row(1, 'a'), row(2, 'b'), row(3, 'c')],
        open: const [true, false, true],
      );
      expect(spans(out), [(NoticeKind.closed, 'a', 'b', '?')]);
    });

    test('첫 칸부터 끝 칸까지 폐지면 첫 역부터 끝 역까지 괄호 하나다', () {
      final out = lines(
        [row(0, 'a'), row(1, 'b', closeYear: '2016'), row(2, 'c', closeYear: '2016'), row(3, 'd')],
        open: const [false, false, false],
      );
      expect(spans(out), [(NoticeKind.closed, 'a', 'd', '2016')]);
    });

    test('이관 뒤 폐지된 칸은 이관보다 폐지가 앞선다 (神岡線 神岡, 信越本線 横川–軽井沢)', () {
      SelectorRow handed(int seq, String node, {bool ended = true}) => row(seq, node,
          closeYear: '1984', handedTo: 'x', handedOn: '1984-10-01', handedEnded: ended, state: StopState.closed, selectable: false);
      final gone = lines([handed(0, 'a'), handed(1, 'b'), handed(2, 'c')], open: const [false, false]);
      // 폐지 해는 구간 수명(sectionEnds)에서 읽는다. 이관으로 끝난 역의 폐역 해는 쓰지 않아 여기서는 모른다
  expect(spans(gone), [(NoticeKind.closed, 'a', 'c', '?')]);
      final kept = lines([row(0, 'a0', closeYear: '1997', state: StopState.closed), row(1, 'a', closeYear: '1997', state: StopState.closed), handed(2, 'b', ended: false)], open: const [false, false]);
      expect(spans(kept), [(NoticeKind.closed, 'a0', 'b', '1997')]);
    });

    test('맨 끝 역의 직통은 그 역이 폐역이어도 끝 이어짐이다 (信越本線 新潟（旧）)', () {
      final out = lines(
        [row(0, 'old', closeYear: '1958', links: [link('continue', 'x', seq: 0)]), row(1, 'b'), row(2, 'c')],
        open: const [false, true],
      );
      expect(out.whereType<EndLine>().single.at.node, 'old');
      expect(out.whereType<BranchLine>(), isEmpty);
    });

    test('첫 구간부터 폐지됐으면 첫 역 바로 아래에 안내가 한 번만 온다', () {
      final out = lines(
        [row(0, 'a', closeYear: '1989'), row(1, 'b', closeYear: '1989'), row(2, 'c', closeYear: '1989')],
        open: const [false, false],
      );
      expect(spans(out), [(NoticeKind.closed, 'a', 'c', '1989')]);
      expect(out.indexWhere((line) => line is NoticeLine), out.indexWhere((line) => line is StopLine) + 1);
    });

    test('노선 위쪽 끝의 개업 전 구간 안내는 그날 탈 수 있는 첫 역 바로 위다 (京急本線 1952 泉岳寺–品川, 10-2회차 F2)', () {
      final out = lines(
        [row(0, 'top', state: StopState.closed), row(1, 'mid', state: StopState.closed), row(2, 'open1'), row(3, 'open2')],
        open: const [false, false, true],
      );
      final notice = out.indexWhere((line) => line is NoticeLine);
      final firstOpen = out.indexWhere((line) => line is StopLine && line.row.node == 'open1');
      expect(notice, firstOpen - 1);
    });

    test('노선 전체가 폐지면 안내는 그대로 첫 역 바로 아래다', () {
      final out = lines(
        [row(0, 'a', closeYear: '1989'), row(1, 'b', closeYear: '1989')],
        open: const [false],
      );
      expect(out.indexWhere((line) => line is NoticeLine), out.indexWhere((line) => line is StopLine) + 1);
    });

    test('첫 구간이 폐지여도 끝 이어짐 줄은 첫 역 바로 위이고 안내는 첫 역 아래다 (肥前吉井)', () {
      final out = lines(
        [
          row(0, 'a', closeYear: '1971', links: [link('continue', 'x', seq: 0, next: 'p')]),
          row(1, 'b', closeYear: '1971'),
        ],
        open: const [false],
      );
      final end = out.indexWhere((line) => line is EndLine);
      final stop = out.indexWhere((line) => line is StopLine);
      expect(end + 1, stop);
      expect(out[stop + 1], isA<NoticeLine>());
      expect(spans(out), [(NoticeKind.closed, 'a', 'b', '1971')]);
    });

    test('끝 구간이 폐지고 아래로 이어지는 노선이 있으면 그 줄은 끝 역 바로 아래다', () {
      final out = lines(
        [
          row(0, 'a', closeYear: '2016'),
          row(1, 'b', closeYear: '2016', links: [link('continue', 'y', seq: 1, next: 'q')]),
        ],
        open: const [false],
      );
      final stop = out.lastIndexWhere((line) => line is StopLine);
      final end = out.indexWhere((line) => line is EndLine && !line.up);
      expect(stop + 1, end);
      expect(spans(out), [(NoticeKind.closed, 'a', 'b', '2016')]);
    });

    test('끝 구간이 폐지고 아래로 이어지는 노선이 없으면 끝 역이 마지막 줄이다 (白糠線 北進)', () {
      final out = lines(
        [
          row(0, 'a', closeYear: '1983'),
          row(1, 'b', closeYear: '1983'),
        ],
        open: const [false],
      );
      expect(out.last, isA<StopLine>());
      expect(spans(out), [(NoticeKind.closed, 'a', 'b', '1983')]);
    });

    test('안내 줄은 역과 그 역의 끝 이어짐 사이에 끼지 않는다', () {
      final out = lines(
        [
          row(0, 'a0', closeYear: '1980'),
          row(1, 'a', closeYear: '1980'),
          row(2, 'b', links: [link('continue', 'x', seq: 2, next: 'p')]),
          row(3, 'c'),
        ],
        open: const [false, false, true],
      );
      final end = out.indexWhere((line) => line is EndLine && line.up);
      final stop = out.indexWhere((line) => line is StopLine && line.row.node == 'b');
      expect(end + 1, stop);
      expect(spans(out), [(NoticeKind.closed, 'a0', 'b', '1980')]);
      expect(out.indexWhere((line) => line is NoticeLine), lessThan(end));
    });

    test('분기선을 끄면 그 노선이 캡슐로 온다', () {
      final out = lines(
        [row(0, 'a'), row(1, 'b', links: [link('branch', 'x')]), row(2, 'c')],
        options: const DisplayOptions(showBranches: false),
      );
      final stop = out.whereType<StopLine>().firstWhere((line) => line.row.node == 'b');
      expect(stop.transfers.single.items.single.link.otherLineId, 'x');
    });

    test('올가미의 두 번째 줄은 돌아온 역이다', () {
      final out = lines([row(0, 'a'), row(1, 'b'), row(2, 'c'), row(3, 'b')], loop: true);
      final stops = out.whereType<StopLine>().toList();
      expect(stops[1].returnsTo, isNull);
      expect(stops[3].returnsTo, 'b');
    });

    test('순환의 마지막 줄은 첫 역으로 돌아온다', () {
      final out = lines([row(0, 'a'), row(1, 'b'), row(2, 'a')], loop: true);
      expect((out.last as StopLine).returnsTo, 'a');
    });
  });

  group('열람 전용', () {
    const pier = ArchiveStop(
      id: 'pier',
      afterNode: 'z',
      beforeNode: null,
      closedYear: '1945',
      km: null,
    );

    test('끝역 뒤에 놓이고, 한 역뿐이면 괄호로 묶지 않는다', () {
      final out = lines([row(0, 'a'), row(1, 'z')], stops: const [pier]);
      expect(out.last, isA<ArchiveLine>());
      expect((out.last as ArchiveLine).gap, 1);
      expect(spans(out), isEmpty);
    });

    test('끝역 뒤 여러 역 묶음은 끝 역부터 묶음 끝까지 폐지 괄호이고 안내는 끝 역 바로 아래다', () {
      final out = lines([row(0, 'a'), row(1, 'z')], stops: const [
        pier,
        ArchiveStop(id: 'pier2', afterNode: 'pier', beforeNode: null, closedYear: '1950', km: null),
      ]);
      expect(out.last, isA<ArchiveLine>());
      expect(spans(out), [(NoticeKind.closed, 'z', 'pier2', '1950')]);
      final z = out.indexWhere((l) => l is StopLine && l.row.node == 'z');
      expect(out[z + 1], isA<NoticeLine>());
    });

    test('앞 역을 모르면 뒤 역 앞에, 둘 다 모르면 km로 찾고 km순으로 놓는다', () {
      const before = ArchiveStop(
        id: 'b',
        afterNode: null,
        beforeNode: 'c',
        closedYear: '1950',
        km: 5,
      );
      const byKm = ArchiveStop(id: 'k', afterNode: null, beforeNode: null, closedYear: '1950', km: 4);
      final out = lines(
        [row(0, 'a', km: 0), row(1, 'b', km: 3), row(2, 'c', km: 9)],
        stops: const [before, byKm],
      );
      final found = out.whereType<ArchiveLine>().toList();
      expect(found.map((a) => a.stop.id), ['k', 'b']);
      expect(found.every((a) => a.gap == 1), isTrue);
    });

    test('체크박스를 끄면 숨고 폐역을 꺼도 숨는다', () {
      final rows = [row(0, 'a'), row(1, 'z')];
      expect(
        lines(rows, stops: const [pier], options: const DisplayOptions(showArchive: false))
            .whereType<ArchiveLine>(),
        isEmpty,
      );
      expect(
        lines(rows, stops: const [pier], options: const DisplayOptions(showClosed: false))
            .whereType<ArchiveLine>(),
        isEmpty,
      );
    });

    test('열람 전용 노선은 그 역의 분기 줄이다', () {
      const old = ArchiveBranch(id: 'old', atNode: 'a', closedYear: '1950');
      final out = lines([row(0, 'a'), row(1, 'b')], branches: const [old]);
      final branch = out.whereType<BranchLine>().single;
      expect(branch.archive, old);
      expect(branch.item.gone, isTrue);
      expect((out.first as StopLine).branchDown, isTrue);
    });
  });

  group('폐지 구간 표시', () {
    test('폐선과 현행 분기가 겹치면 바깥 줄로 가는 줄기는 현행색이다', () {
      final rows = [
        row(0, 'a', links: [
          link('branch', 'gone', side: 'down', to: '1990-01-01'),
          link('branch', 'open', side: 'down'),
        ]),
        row(1, 'b'),
      ];
      final branches = DisplayRules(companies(), today: '2026-01-01')
          .lines(lineId: 'l', rows: rows, openGaps: const [true], options: const DisplayOptions(showClosed: true))
          .whereType<BranchLine>()
          .toList();
      expect(branches, hasLength(2));
      final inner = branches.first;
      final outer = branches.last;
      expect(inner.stacked, isTrue);
      expect(inner.stemGone || outer.stemGone, isFalse, reason: '역에서 바깥 현행 분기까지 줄기는 현행색이다');
      expect(inner.throughGone, outer.item.gone);
    });

    final rules = DisplayRules(companies(), today: '2026-01-01');
    const options = DisplayOptions();

    test('폐지 단계마다 괄호를 두고 같은 해에 폐역된 역은 연도를 또 적지 않는다', () {
      final rows = [
        row(0, 'a'),
        row(1, 'b', closeYear: '1990', state: StopState.closed, selectable: false),
        row(2, 'c', closeYear: '1990', state: StopState.closed, selectable: false),
        row(3, 'd', closeYear: '2000', state: StopState.closed, selectable: false),
      ];
      final lines = rules.lines(
        lineId: 'l',
        rows: rows,
        openGaps: const [false, false, false],
        options: options,
      );
      expect([for (final s in spans(lines)) s.$4], ['1990', '2000']);
      final stops = lines.whereType<StopLine>().toList();
      expect(stops[2].quiet, isTrue);
    });

    test('날짜를 모르면 줄기는 그대로 두고 괄호만 오늘 기준으로 그린다', () {
      final rows = [row(0, 'a'), row(1, 'b', closeYear: '1990', state: StopState.unknown), row(2, 'c', closeYear: '1990', state: StopState.unknown)];
      final lines = rules.lines(
        lineId: 'l',
        rows: rows,
        openGaps: const [true, true],
        sectionGaps: const [false, false],
        options: options,
        undated: true,
      );
      expect(spans(lines), [(NoticeKind.closed, 'a', 'c', '1990')]);
    });

    test('날짜를 모르면 체크박스를 꺼도 지금 없는 노선은 숨긴다', () {
      final rows = [
        row(0, 'a', links: [link('transfer', 'l2', to: '1990-01-01')]),
        row(1, 'b'),
      ];
      final shown = rules.transfers(rows.first, 'l', const DisplayOptions(showClosed: false), undated: true);
      expect(shown, isEmpty);
      final dated = rules.transfers(rows.first, 'l', const DisplayOptions(showClosed: false));
      expect(dated, isNotEmpty, reason: '그날 있던 노선은 그대로다');
    });

    test('끝 이어짐은 뒤에 폐역이 있어도 마지막 현행 역에 붙는다', () {
      final rows = [
        row(0, 'a'),
        row(1, 'b', links: [link('continue', 'l2', seq: 1)]),
        row(2, 'c', closeYear: '1990', state: StopState.closed, selectable: false),
      ];
      final lines = rules.lines(lineId: 'l', rows: rows, openGaps: const [true, false], options: options);
      final end = lines.whereType<EndLine>().single;
      expect(end.at.node, 'b');
    });

    test('끝에 분기와 끝 이어짐이 함께 있으면 분기 줄을 이어짐 선이 곧게 지나간다 (倶利伽羅)', () {
      final rows = [
        row(0, 'a'),
        row(1, 'b', links: [
          link('branch', 'l_old', seq: 1, side: 'down', to: '2015-03-14'),
          link('continue', 'l_next', seq: 1, side: 'down'),
        ]),
      ];
      final lines = rules.lines(lineId: 'l', rows: rows, openGaps: const [true], options: options, undated: true);
      final branch = lines.whereType<BranchLine>().single;
      expect(branch.endThrough, isFalse, reason: '이어짐이 현행이라 선은 현행색');
      final end = lines.whereType<EndLine>().single;
      expect(lines.indexOf(branch), lessThan(lines.indexOf(end)));
    });

    test('끝이던 때의 이어짐과 뒤의 분기가 같은 노선·같은 쪽이면 한 줄이다 (青い森鉄道 八戸의 八戸線)', () {
      final rows = [
        row(0, 'a'),
        row(1, 'b', links: [link('branch', 'l2', seq: 1, side: 'down', from: '2010-12-04')], gone: [
          link('continue', 'l2', seq: 1, side: 'down', from: '2002-12-01', to: '2010-12-04'),
          link('continue', 'l3', seq: 1, from: '2002-12-01', to: '2010-12-04'),
        ]),
        row(2, 'c'),
      ];
      final lines = rules.lines(lineId: 'l', rows: rows, openGaps: const [true, true], options: options, date: DateSpan.parse('2026-01-01'));
      expect([for (final b in lines.whereType<BranchLine>()) (b.item.link.otherLineId, b.item.link.kind)], [('l2', 'branch'), ('l3', 'continue')]);
    });

    test('끝 역의 옛 분기와 뒤의 끝 이어짐이 같은 노선·같은 쪽이면 끝 이어짐 하나다 (播但線 姫路의 山陽本線)', () {
      final rows = [
        row(0, 'a', links: [link('continue', 'l2', seq: 0, from: '1986-11-01')], gone: [
          link('branch', 'l2', seq: 0, side: 'up', to: '1986-11-01'),
        ]),
        row(1, 'b'),
      ];
      final lines = rules.lines(lineId: 'l', rows: rows, openGaps: const [true], options: options, undated: true);
      expect(lines.whereType<BranchLine>(), isEmpty);
      expect(lines.whereType<EndLine>().single.items.single.link.kind, 'continue');
    });

    test('같은 노선이 분기에서 끝 이어짐으로 바뀌었으면 그 날 맞는 것 하나만 남는다 (弥彦線 東三条, 사용자 결정 2026-11-19)', () {
      final rows = [
        row(0, 'a'),
        row(1, 'b', links: [link('continue', 'l2', seq: 1, from: '1985-04-01')], gone: [
          link('branch', 'l2', seq: 1, side: 'up', to: '1985-04-01'),
        ]),
      ];
      final lines = rules.lines(lineId: 'l', rows: rows, openGaps: const [true], options: options, undated: true);
      expect(lines.whereType<BranchLine>(), isEmpty);
      expect(lines.whereType<EndLine>().single.up, isFalse);
    });

    test('같은 끝의 끝 이어짐 여럿은 한 묶음이고 역에 가까운 줄이 stackAt 0이다 (A안)', () {
      final rows = [
        row(0, 'a', links: [link('continue', 'l2', seq: 0, side: 'up'), link('continue', 'l3', seq: 0, side: 'up')]),
        row(1, 'b', links: [link('continue', 'l4', seq: 1, side: 'down'), link('continue', 'l5', seq: 1, side: 'down')]),
      ];
      final lines = rules.lines(lineId: 'l', rows: rows, openGaps: const [true], options: options);
      final ends = lines.whereType<EndLine>().toList();
      expect([for (final e in ends) (e.up, e.stackAt, e.stackOf)], [(true, 1, 2), (true, 0, 2), (false, 0, 2), (false, 1, 2)]);
    });

    test('이관 구간이 이어지면 앞 역의 이어짐은 분기이고, 이어받은 노선으로 가는 줄은 없다 (敦賀)', () {
      final rows = [
        row(0, 'a'),
        row(1, 'b', links: [link('continue', 'l2', seq: 1, side: 'down'), link('continue', 'l_x', seq: 1, side: 'down')]),
        row(2, 'c', closeYear: '2024', savedAs: 'l_x', handedTo: 'l_x', handedOn: '2024-03-16'),
      ];
      final lines = rules.lines(lineId: 'l', rows: rows, openGaps: const [true, true], options: options);
      expect(lines.whereType<EndLine>(), isEmpty);
      expect([for (final b in lines.whereType<BranchLine>()) b.item.link.otherLineId], ['l2']);
      expect(spans(lines), [(NoticeKind.hand, 'b', 'c', 'l_x')]);
    });

    // 날짜를 고른 화면도 그날의 끝 역이 기준이다. 끝 역 너머 구간이 보여도 직통은 분기가 아니라 끝 이어짐(어깨로 비켜 곧게)이다.
    // 예전에는 날짜 화면이 오늘 기준 끝 역을 써서 분기로 그렸다(名鉄岐阜市内線 1990 徹明町의 美濃町線, 사용자 규칙 2026-11-18)
    test('시기별 끝 역의 직통은 뒤 구간이 보여도 숨어도 끝 이어짐이다 (金沢 2015–2024)', () {
      final rows = [
        row(0, 'a'),
        row(1, 'b', closeYear: '2024', handedTo: 'l_x', handedOn: '2024-03-16', links: [
          link('continue', 'l_x', seq: 1, side: 'down', from: '2015-03-14', to: '2024-03-16'),
        ]),
        row(2, 'c', closeYear: '2015', state: StopState.closed, selectable: false, handedTo: 'l_y', handedOn: '2015-03-14'),
      ];
      final date = DateSpan.parse('2020-01-01');
      final shown = rules.lines(lineId: 'l', rows: rows, openGaps: const [true, false], options: options, date: date);
      expect(shown.whereType<BranchLine>(), isEmpty);
      expect([for (final e in shown.whereType<EndLine>()) (e.at.node, e.up)], [('b', false)]);
      const hide = DisplayOptions(showClosed: false);
      final kept = rules.visible(rows, hide);
      expect([for (final r in kept) r.node], ['a', 'b']);
      final hidden = rules.lines(lineId: 'l', rows: kept, openGaps: const [true], options: hide, date: date);
      expect(hidden.whereType<BranchLine>(), isEmpty);
      expect(hidden.whereType<EndLine>().single.at.node, 'b');
    });

    test('이관 구간 경계 역은 이어받은 노선을 환승 캡슐로 다시 적지 않는다 (長野)', () {
      final rows = [
        row(0, 'a'),
        row(1, 'b', links: [link('transfer', 'l_x', seq: 1), link('transfer', 'l_y', seq: 1)]),
        row(2, 'c', closeYear: '2015', savedAs: 'l_x', handedTo: 'l_x', handedOn: '2015-03-14'),
      ];
      final lines = rules.lines(lineId: 'l', rows: rows, openGaps: const [true, true], options: options);
      final b = lines.whereType<StopLine>().firstWhere((line) => line.row.node == 'b');
      expect([for (final g in b.transfers) for (final i in g.items) i.link.otherLineId], ['l_y']);
    });
  });

  group('병주 (DESIGN §8.1)', () {
    List<SelectorLine> run(List<SelectorRow> rows, List<ParallelRun> runs, {DateSpan? date}) => rules.lines(
          lineId: 'me',
          rows: rows,
          openGaps: List.filled(rows.length - 1, true),
          options: all,
          parallels: runs,
          date: date,
        );

    test('중간에서 들어와 나가면 위·아래 분기 줄이고, 그 구간의 환승 캡슐에서 상대가 빠진다', () {
      final rows = [
        row(0, 'a'),
        row(1, 'b', links: [link('transfer', 'private', seq: 1, flow: 'through')]),
        row(2, 'c', links: [link('transfer', 'private', seq: 2, flow: 'through')]),
        row(3, 'd'),
      ];
      final out = run(rows, const [
        ParallelRun(otherLineId: 'private', fromSeq: 1, toSeq: 2, stopSeqs: {1, 2}, inNext: 'x', outNext: 'y'),
      ]);
      final stops = out.whereType<StopLine>().toList();
      expect(stops[1].transfers, isEmpty);
      expect(stops[2].transfers, isEmpty);
      final par = out.whereType<BranchLine>().where((line) => line.parallel).toList();
      expect(par.map((line) => line.up), [true, false]);
      expect(par.map((line) => line.item.link.nextStop), ['x', 'y']);
      expect(stops[1].lanes.single.role, LaneRole.stop);
      expect(stops[2].lanes.single.role, LaneRole.stop);
      expect(stops[0].lanes, isEmpty);
      expect(stops[3].lanes, isEmpty);
      // 들고 나는 줄이 있으면 이름표가 없다
      expect(stops.every((stop) => stop.laneEnds.isEmpty), isTrue);
    });

    test('상대의 기점·종점이면 역 노드에서 나오고 들어간다', () {
      final rows = [row(0, 'a'), row(1, 'b'), row(2, 'c'), row(3, 'd')];
      final out = run(rows, const [ParallelRun(otherLineId: 'private', fromSeq: 1, toSeq: 2)]);
      final stops = out.whereType<StopLine>().toList();
      expect(stops[1].lanes.single.role, LaneRole.startNode);
      expect(stops[2].lanes.single.role, LaneRole.endNode);
      expect(out.whereType<BranchLine>(), isEmpty);
      // 꺾여 닫히는 두 역에만 이름표가 있다 (사용자 결정 2026-12-01)
      expect([for (final stop in stops) [for (final end in stop.laneEnds) end.start]], [<bool>[], [true], [false], <bool>[]]);
      expect(stops[1].laneEnds.single.item.link.otherLineId, 'private');
    });

    test('끝 너머에서 들어오면 끝 이어짐 줄이고, 직통 이어짐은 그 바깥에 그대로 남는다 (B′, 끝 줄 3안)', () {
      final rows = [
        row(0, 'a', links: [
          link('continue', 'other-jr', seq: 0, next: 'z'),
          link('continue', 'private', seq: 0, next: 'x'),
        ]),
        row(1, 'b'),
        row(2, 'c'),
      ];
      final out = run(rows, const [
        ParallelRun(otherLineId: 'private', fromSeq: 0, toSeq: 1, inNext: 'x', outNext: 'y'),
      ]);
      final ends = out.whereType<EndLine>().toList();
      expect(ends.map((line) => line.items.single.link.otherLineId), ['other-jr', 'private']);
      expect(ends.last.parallel, isTrue);
      expect(ends.last.trunkThrough, isTrue);
      expect(out.indexOf(ends.last), lessThan(out.indexWhere((line) => line is StopLine)));
    });

    test('그날 없던 토막은 그리지 않고 상대는 환승으로 남는다', () {
      final rows = [
        row(0, 'a', links: [link('transfer', 'private', seq: 0, flow: 'through')]),
        row(1, 'b', links: [link('transfer', 'private', seq: 1, flow: 'through')]),
      ];
      final out = run(
        rows,
        const [ParallelRun(otherLineId: 'private', fromSeq: 0, toSeq: 1, validFromLo: '2010-01-01')],
        date: DateSpan.parse('2000-06-01'),
      );
      expect(out.whereType<StopLine>().every((line) => line.lanes.isEmpty), isTrue);
      expect(out.whereType<StopLine>().first.transfers, isNotEmpty);
    });

    test('그날 이미 끝난 토막은 흐린 병주 선이고, 그 칸 연결이 더 늦게 끝나면 그 연결이 남는다 (北5条線, 西野田線)', () {
      List<SelectorRow> rows(String to) => [
            row(0, 'a', gone: [link('transfer', 'private', seq: 0, flow: 'through', to: to)]),
            row(1, 'b', gone: [link('transfer', 'private', seq: 1, flow: 'through', to: to)]),
          ];
      const runs = [ParallelRun(otherLineId: 'private', fromSeq: 0, toSeq: 1, validToHi: '1971-10-01')];
      final date = DateSpan.parse('2026-11-02');
      final drawn = run(rows('1971-10-01'), runs, date: date);
      expect(drawn.whereType<StopLine>().expand((line) => line.lanes).every((mark) => mark.gone), isTrue);
      expect(drawn.whereType<StopLine>().first.lanes, isNotEmpty);
      expect(drawn.whereType<StopLine>().every((line) => line.transfers.isEmpty), isTrue);
      final later = run(rows('1990-01-01'), runs, date: date);
      expect(later.whereType<StopLine>().every((line) => line.lanes.isEmpty), isTrue);
      expect(later.whereType<StopLine>().first.transfers, isNotEmpty);
    });

    test('겹치는 두 토막은 겹치는 칸에서 선 하나다 (사용자 결정 2026-11-20 成田空港)', () {
      final rows = [row(0, 'a'), row(1, 'b'), row(2, 'c'), row(3, 'd')];
      final out = run(rows, const [
        ParallelRun(otherLineId: 'private', fromSeq: 0, toSeq: 2),
        ParallelRun(otherLineId: 'other-jr', fromSeq: 1, toSeq: 3),
      ]);
      final middle = out.whereType<StopLine>().toList()[2];
      // 선은 하나이고 상대마다 표시 하나다
      expect(middle.lanes.length, 2);
    });

    test('면허가 하나뿐이던 때의 같은 노선은 병주 선이 없고 갈래만 줄기에서 나간다 (東西線 1968~88)', () {
      final rows = [
        row(0, 'a', links: [link('transfer', 'private', seq: 0, flow: 'through')]),
        row(1, 'b', links: [link('transfer', 'private', seq: 1, flow: 'through')]),
        row(2, 'c'),
      ];
      const runs = [
        ParallelRun(otherLineId: 'private', fromSeq: 1, toSeq: 2, stopSeqs: {1, 2}, inNext: 'x', inTerminal: 'y', validFromLo: '1968-04-07', validToHi: '1988-04-01', same: true),
        ParallelRun(otherLineId: 'private', fromSeq: 1, toSeq: 2, stopSeqs: {1, 2}, inNext: 'x', inTerminal: 'y', validFromLo: '1988-04-01', validToHi: '2010-10-01'),
      ];
      final one = run(rows, runs, date: DateSpan.parse('1975-06-01'));
      expect(one.whereType<StopLine>().every((line) => line.lanes.isEmpty), isTrue);
      expect(one.whereType<StopLine>().toList()[1].transfers, isEmpty);
      final branch = one.whereType<BranchLine>().single;
      expect((branch.parallel, branch.up, branch.item.link.nextStop), (false, true, 'x'));
      expect(one.whereType<StopLine>().toList()[1].branchUp, isTrue);
      // 회사마다 면허가 있으면 병주 선이다
      final two = run(rows, runs, date: DateSpan.parse('1995-12-01'));
      expect(two.whereType<BranchLine>().single.parallel, isTrue);
      expect(two.whereType<StopLine>().toList()[1].lanes, isNotEmpty);
      // 이 노선 자신의 갈래와 같은 쪽이면 한 번만 그린다
      final own = run(
        [rows[0], row(1, 'b', links: [link('branch', 'me', seq: 1, side: 'up', next: 'x')]), rows[2]],
        runs,
        date: DateSpan.parse('1975-06-01'),
      );
      expect(own.whereType<BranchLine>().single.item.link.otherLineId, 'me');
    });

    test('병주 상대가 나가는 줄 바깥에 분기가 있으면 분기 줄기가 그 줄을 지나간다 (高速神戸, 사용자 지적 2026-11-30)', () {
      final rows = [row(0, 'a'), row(1, 'b', links: [link('branch', 'other-jr', seq: 1, side: 'down', next: 'z')]), row(2, 'c')];
      final out = run(rows, const [ParallelRun(otherLineId: 'private', fromSeq: 0, toSeq: 1, outNext: 'y')]);
      final lines = out.whereType<BranchLine>().toList();
      expect(lines.map((line) => line.stemPast), [false, null]);
      final up = run(
        [row(0, 'a'), row(1, 'b', links: [link('branch', 'other-jr', seq: 1, side: 'up', next: 'z')]), row(2, 'c')],
        const [ParallelRun(otherLineId: 'private', fromSeq: 1, toSeq: 2, inNext: 'y')],
      ).whereType<BranchLine>().toList();
      expect(up.map((line) => line.stemPast), [null, false]);
    });

    test('같은 상대의 지금 토막이 있으면 그와 겹치는 끝난 토막은 그리지 않는다 (阪急神戸高速線 高速神戸)', () {
      final rows = [row(0, 'a'), row(1, 'b'), row(2, 'c'), row(3, 'd')];
      final out = run(rows, const [
        ParallelRun(otherLineId: 'private', fromSeq: 1, toSeq: 3, inNext: 'x', validToHi: '2010-10-01'),
        ParallelRun(otherLineId: 'private', fromSeq: 1, toSeq: 2, inNext: 'x', validFromLo: '2010-10-01'),
      ], date: DateSpan.parse('2026-11-01'));
      expect(out.whereType<BranchLine>().length, 1);
      expect(out.whereType<BranchLine>().single.item.gone, isFalse);
    });

    test('같은 역으로 위에서 들어오는 상대 둘은 아래 줄이 위 줄로 가는 병주 선을 지나 보낸다', () {
      final rows = [row(0, 'a'), row(1, 'b'), row(2, 'c')];
      final out = run(rows, const [
        ParallelRun(otherLineId: 'jr', fromSeq: 1, toSeq: 2, inNext: 'x', inTerminal: 'x'),
        ParallelRun(otherLineId: 'access', fromSeq: 1, toSeq: 2, inNext: 'y', inTerminal: 'y'),
      ]);
      final ins = out.whereType<BranchLine>().where((line) => line.parallel).toList();
      expect(ins.length, 2);
      expect([for (final line in ins) line.stacked], [false, true]);
    });
  });

  group('병주 끝 이름표 (사용자 결정 2026-12-01)', () {
    // 상대 노선 p: 계통 rp의 x–a–b, 이 노선 me는 a–b–c를 지난다
    Network net({String? pEnd, List<NetLife>? lives}) {
      NetPeriod from(String lo, [String? to]) => NetPeriod.fromRow(fromLo: lo, fromHi: lo, toLo: to ?? DateSpan.maxDate, toHi: to ?? DateSpan.maxDate);
      return Network(NetworkData(
        routes: const [NetRoute(id: 'rp', lineId: 'p', role: 'main', fromNode: 'a', toNode: 'b', closed: false)],
        edges: const [NetEdge(id: 'ab', n: 1, from: 'a', to: 'b', meters: 1000)],
        routeEdges: const [NetRouteEdge(routeId: 'rp', seq: 1, edgeId: 'ab')],
        stops: [
          for (final (i, node) in ['a', 'b'].indexed)
            NetStop(routeId: 'rp', seq: i + 1, node: node, kmCum: i.toDouble(), isStop: true, period: from('1950-01-01', pEnd)),
        ],
        attrs: [
          NetAttr(edgeId: 'ab', lineId: 'p', operatorId: 'o', lineageId: 'p', carryoverGroup: 'p', period: from('1950-01-01', pEnd)),
        ],
        lives: lives ?? [NetLife(edgeId: 'ab', suspended: false, period: from('1950-01-01'))],
        units: const [],
        publicNodes: const {'a', 'b', 'c'},
        nodeGroups: const {},
        operators: const [NetOperator(id: 'o', category: 'major')],
      ));
    }

    SelectorLink next(String line, {int seq = 2, String? from, String? to}) => link('continue', line, seq: seq, from: from, to: to);
    List<LaneEnd> ends(Network network, List<SelectorLink> links, {String? date, ParallelRun? run, List<SelectorRow>? rows}) => [
          for (final stop in DisplayRules(network, today: '2026-11-02').lines(
            lineId: 'me',
            rows: rows ?? [row(0, 'a'), row(1, 'b'), row(2, 'c')],
            openGaps: const [true, true],
            options: all,
            parallels: [run ?? const ParallelRun(otherLineId: 'p', otherRouteId: 'rp', fromSeq: 0, toSeq: 1, inNext: 'x')],
            partnerLinks: {'rp': links},
            date: date == null ? null : DateSpan.parse(date),
            undated: date == null,
          ).whereType<StopLine>())
            ...stop.laneEnds,
        ];
    String names(LaneEnd end) => [for (final link in end.nexts) link.otherLineId].join(' ');

    test('이어짐이 없으면 종점이다. 위에서 시작해도 같다', () {
      final bottom = ends(net(), const [], date: '2026-11-02').single;
      expect((bottom.start, bottom.terminus, bottom.nexts.length), (false, true, 0));
      final top = ends(net(), const [], date: '2026-11-02', run: const ParallelRun(otherLineId: 'p', otherRouteId: 'rp', fromSeq: 0, toSeq: 1, outNext: 'x')).single;
      expect((top.start, top.terminus), (true, true));
    });

    test('그날 그 역의 이어짐을 적는다. 여럿이면 모두, 다른 역·다른 날의 것은 아니다', () {
      final one = ends(net(), [next('q'), next('old', to: '2000-01-01'), next('far', seq: 1)], date: '2026-11-02').single;
      expect((names(one), one.terminus), ('q', false));
      expect(names(ends(net(), [next('q'), next('old', to: '2000-01-01')], date: '1990-06-01').single), 'q old');
      // 날짜 모름은 오늘이다
      expect(names(ends(net(), [next('q'), next('old', to: '2000-01-01')]).single), 'q');
    });

    test('이 화면의 노선으로만 이어지면 종점이고, 같은 노선의 다른 계통으로 이어지면 종점이라 적지 않는다', () {
      final me = ends(net(), [next('me')], date: '2026-11-02').single;
      expect((names(me), me.terminus), ('', true));
      expect(names(ends(net(), [next('me'), next('q')], date: '2026-11-02').single), 'q');
      final on = ends(net(), [next('p')], date: '2026-11-02').single;
      expect((on.nexts.length, on.goesOn, on.terminus), (0, true, false));
    });

    test('끝난 상대는 병주가 끝난 날 전날의 이어짐이고 끝난 해를 적는다', () {
      const run = ParallelRun(otherLineId: 'p', otherRouteId: 'rp', fromSeq: 0, toSeq: 1, inNext: 'x', validToHi: '2010-10-01');
      final rows = [
        row(0, 'a', gone: [link('transfer', 'p', seq: 0, to: '2010-10-01')]),
        row(1, 'b', gone: [link('transfer', 'p', seq: 1, to: '2010-10-01')]),
        row(2, 'c'),
      ];
      final end = ends(net(pEnd: '2010-10-01', lives: const []), [next('q', to: '2010-10-01'), next('r', from: '2010-10-01')], date: '2026-11-02', run: run, rows: rows).single;
      expect((names(end), end.item.gone, end.ownEnded, end.faded, end.item.link.validToHi), ('q', true, false, true, '2010-10-01'));
    });

    test('상대는 그 칸을 다니고 이 노선이 접은 것이면 끝난 해를 적지 않는다 (阪急 西代의 阪神)', () {
      const run = ParallelRun(otherLineId: 'p', otherRouteId: 'rp', fromSeq: 0, toSeq: 1, inNext: 'x', validToHi: '2010-10-01');
      final rows = [
        row(0, 'a', gone: [link('transfer', 'p', seq: 0, to: '2010-10-01')]),
        row(1, 'b', gone: [link('transfer', 'p', seq: 1, to: '2010-10-01')]),
        row(2, 'c'),
      ];
      final end = ends(net(), [next('q', to: '2010-10-01'), next('r', from: '2010-10-01')], date: '2026-11-02', run: run, rows: rows).single;
      expect((names(end), end.item.gone, end.ownEnded, end.faded, end.item.link.validToHi), ('r', false, true, true, null));
    });

    test('운휴 상대는 운휴에 들어가기 전날의 이어짐이다', () {
      const lives = [
        NetLife(edgeId: 'ab', suspended: false, period: NetPeriod.fromRow(fromLo: '1950-01-01', fromHi: '1950-01-01', toLo: '1995-01-17', toHi: '1995-01-17')),
        NetLife(edgeId: 'ab', suspended: true, period: NetPeriod.fromRow(fromLo: '1995-01-17', fromHi: '1995-01-17', toLo: '1995-08-13', toHi: '1995-08-13')),
        NetLife(edgeId: 'ab', suspended: false, period: NetPeriod.fromRow(fromLo: '1995-08-13', fromHi: '1995-08-13', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate)),
      ];
      final end = ends(net(lives: lives), [next('q', to: '1995-01-17'), next('q', from: '1995-08-13')], date: '1995-05-15').single;
      expect((names(end), end.item.gone, end.item.suspended), ('q', true, true));
    });

    test('둘 이상이 함께 닫혀도 노선마다 하나이고, 같은 노선의 두 갈래는 한 번이다', () {
      final out = [
        for (final stop in DisplayRules(net(), today: '2026-11-02').lines(
          lineId: 'me',
          rows: [row(0, 'a'), row(1, 'b'), row(2, 'c')],
          openGaps: const [true, true],
          options: all,
          parallels: const [
            ParallelRun(otherLineId: 'p', otherRouteId: 'rp', fromSeq: 0, toSeq: 1, inNext: 'x'),
            ParallelRun(otherLineId: 'p', otherRouteId: 'rp', fromSeq: 0, toSeq: 1, inNext: 'y', validFromLo: '1960-01-01'),
            ParallelRun(otherLineId: 'private', fromSeq: 0, toSeq: 1, inNext: 'z'),
          ],
          partnerLinks: {'rp': [next('q')], 'other': const []},
          date: DateSpan.parse('2026-11-02'),
        ).whereType<StopLine>())
          ...stop.laneEnds,
      ];
      expect([for (final end in out) end.item.link.otherLineId], ['p', 'private']);
    });
  });

  group('이관 구간 괄호 (DESIGN §8.0.1)', () {
    SelectorRow hand(int seq, String to, String on, {bool saved = true}) =>
        row(seq, 'n$seq', closeYear: on.substring(0, 4), savedAs: saved ? to : null, handedTo: to, handedOn: on);
    List<(NoticeKind, String, String, String?)> brackets(List<SelectorRow> rows, {bool undated = false, DateSpan? date}) => spans(rules.lines(
          lineId: 'l_me',
          rows: rows,
          openGaps: List.filled(rows.length - 1, true),
          options: all,
          undated: undated,
          date: date,
        ));

    test('넘어간 단계마다 괄호 하나이고 돌아오면 닫힌다', () {
      expect(
        brackets([row(1, 'a'), hand(2, 'l_x', '2024-03-16'), hand(3, 'l_x', '2024-03-16'), hand(4, 'l_y', '2015-03-14'), row(5, 'b')]),
        [(NoticeKind.hand, 'a', 'n4', 'l_x'), (NoticeKind.hand, 'n4', 'b', 'l_y')],
      );
    });

    test('이관 전 날짜면 괄호가 없고, 날짜를 모르면 있다', () {
      final rows = [row(1, 'a'), hand(2, 'l_x', '2024-03-16', saved: false)];
      expect(brackets(rows, date: DateSpan.parse('2020-05-01')), isEmpty);
      expect(brackets(rows, undated: true), [(NoticeKind.hand, 'a', 'n2', 'l_x')]);
    });

    test('노선 전체가 넘어가도 괄호 하나다 (二俣線, 사용자 결정 2026-12-01)', () {
      expect(brackets([hand(1, 'l_x', '1988-04-01'), hand(2, 'l_x', '1988-04-01')]), [(NoticeKind.hand, 'n1', 'n2', 'l_x')]);
    });

    test('이관일 뒤 날짜면 이어받은 노선이 그날 서지 않아도 이관 구간이다 (湯前線 川村, 高千穂線)', () {
      expect(
        brackets([hand(1, 'l_x', '1989-10-01'), hand(2, 'l_x', '1989-10-01', saved: false), hand(3, 'l_x', '1989-10-01')], date: DateSpan.parse('2026-11-11')),
        [(NoticeKind.hand, 'n1', 'n3', 'l_x')],
      );
      expect(DisplayRules.bandOf(hand(2, 'l_x', '1989-10-01', saved: false), date: DateSpan.parse('1980-01-01')), isNull);
    });

    test('이관 전에 폐역된 역은 구간을 끊지 않는다 (野内（旧）, 北福井)', () {
      for (final undated in [false, true]) {
        expect(
          brackets([
            row(1, 'a'),
            hand(2, 'l_x', '2010-12-04'),
            row(3, 'old', closeYear: '1968', closedOn: '1968-07-21', state: StopState.unknown),
            hand(4, 'l_x', '2010-12-04'),
          ], undated: undated),
          [(NoticeKind.hand, 'a', 'n4', 'l_x')],
          reason: '$undated',
        );
      }
    });

    test('안내는 괄호 맨 위 역 아래이고 접힌 줄에도 병주 선을 넘긴다', () {
      final out = rules.lines(
        lineId: 'me',
        rows: [row(0, 'a'), row(1, 'b'), row(2, 'c')],
        openGaps: const [true, true],
        options: all,
        parallels: const [ParallelRun(otherLineId: 'private', fromSeq: 0, toSeq: 2)],
      );
      final frame = RouteRows(routeId: 'r', rows: [row(9, 'x')], openGaps: const [], sectionGaps: const [], sectionEnds: const []);
      final fold = FoldLine(fold: StitchFold(anchor: 1, up: false, rows: frame, period: '', count: 2), at: row(1, 'b'), lines: const []);
      final drawn = withFolds(out, [fold]).whereType<FoldLine>().single;
      expect(drawn.lanes.single.role, LaneRole.pass);
    });
  });

  group('접힌 줄 자리 (DESIGN §8.3, 13회차)', () {
    StopLine stop(int seq, {bool down = false, bool up = false, bool downGone = false, bool upGone = false}) => StopLine(
          index: seq,
          row: row(seq, 'n$seq'),
          transfers: const [],
          branchUp: up,
          branchDown: down,
          small: false,
          branchUpGone: upGone,
          branchDownGone: downGone,
        );
    BranchLine branch(int seq, {bool up = false, bool gone = true, bool stacked = false, bool midway = false, bool parallel = false, ArchiveBranch? archive}) =>
        BranchLine(
          gap: seq,
          at: row(seq, 'n$seq'),
          item: DisplayLink(link: link(archive == null ? 'branch' : 'archive', 'x', seq: seq, side: up ? 'up' : 'down', midway: midway), gone: gone),
          up: up,
          stacked: stacked,
          stemGone: gone,
          throughGone: gone,
          parallel: parallel,
          archive: archive,
        );
    FoldLine fold(int anchor, {bool up = false, required bool live}) => FoldLine(
          fold: StitchFold(
            anchor: anchor,
            up: up,
            rows: RouteRows(routeId: 'r', rows: [row(90, 'f', selectable: live)], openGaps: const [], sectionGaps: const [], sectionEnds: const []),
            period: '~1960',
            count: 2,
          ),
          at: row(anchor, 'n$anchor'),
          lines: const [],
        );

    test('아래로 붙으면 같은 역의 분기(일반·열람 전용) 다음, 역 아닌 곳의 분기·끝 이어짐보다 안쪽이다', () {
      const old = ArchiveBranch(id: 'old', atNode: 'n1', closedYear: '1950');
      final main = [
        stop(0),
        stop(1, down: true, downGone: true),
        branch(1, stacked: true),
        branch(1, archive: old),
        branch(1, midway: true),
        EndLine(gap: 1, at: row(1, 'n1'), items: const [], up: false),
        stop(2),
      ];
      final f = fold(1, live: true);
      final out = withFolds(main, [f]);
      expect([for (final l in out) l.runtimeType], [StopLine, StopLine, BranchLine, BranchLine, FoldLine, BranchLine, EndLine, StopLine]);
      final regular = out[2] as BranchLine, archive = out[3] as BranchLine, midway = out[5] as BranchLine;
      // 살아 있는 접힌 선형으로 가는 줄기는 현행색이고 맨 바깥 분기 줄도 그 머리까지 잇는다
      expect((regular.stacked, regular.stemGone, regular.throughGone), (true, false, false));
      expect((archive.stacked, archive.stemGone, archive.throughGone), (true, false, false));
      expect(archive.archive, same(old));
      expect((midway.stacked, midway.stemGone), (false, true), reason: '역 아닌 곳의 분기는 그대로다');
      expect((out[1] as StopLine).branchDownGone, isFalse, reason: '어깨도 현행색');
    });

    test('그날 고를 수 없는 접힌 선형이면 줄기는 잇되 폐선색 그대로다', () {
      final out = withFolds([stop(1, down: true, downGone: true), branch(1)], [fold(1, live: false)]);
      expect([for (final l in out) l.runtimeType], [StopLine, BranchLine, FoldLine]);
      final b = out[1] as BranchLine;
      expect((b.stacked, b.stemGone, b.throughGone), (true, true, true));
      expect((out[0] as StopLine).branchDownGone, isTrue);
    });

    test('위로 붙으면 맨 위 분기 줄 앞이고 맨 위 분기 줄이 머리까지 잇는다', () {
      final main = [stop(0), branch(1, up: true), branch(1, up: true, stacked: true), stop(1, up: true, upGone: true), stop(2)];
      final out = withFolds(main, [fold(1, up: true, live: true)]);
      expect([for (final l in out) l.runtimeType], [StopLine, FoldLine, BranchLine, BranchLine, StopLine, StopLine]);
      final top = out[2] as BranchLine;
      expect((top.stacked, top.stemGone, top.throughGone), (true, false, false));
      expect((out[4] as StopLine).branchUpGone, isFalse);
    });

    test('병주 줄 바깥이면 분기 줄기가 병주 줄을 지나 머리까지 간다(stemPast)', () {
      for (final live in [true, false]) {
        final out = withFolds([stop(1), branch(1, parallel: true)], [fold(1, live: live)]);
        expect([for (final l in out) l.runtimeType], [StopLine, BranchLine, FoldLine]);
        expect((out[1] as BranchLine).stemPast, !live, reason: '$live');
        expect((out[1] as BranchLine).stacked, isFalse, reason: '병주 선 자체는 그대로다');
      }
    });

    test('같은 쪽 분기 줄이 없으면 전처럼 붙는 역 바로 곁이고 다른 줄은 그대로다', () {
      final end = EndLine(gap: 1, at: row(1, 'n1'), items: const [], up: false);
      final upBranch = branch(1, up: true);
      final main = [stop(0), upBranch, stop(1, up: true), end, stop(2)];
      final out = withFolds(main, [fold(1, live: true)]);
      expect([for (final l in out) l.runtimeType], [StopLine, BranchLine, StopLine, FoldLine, EndLine, StopLine]);
      expect(out[1], same(upBranch), reason: '반대쪽 분기 줄은 바꾸지 않는다');
      expect(out[2], same(main[2]));
      expect(withFolds(main, const []), same(main));
    });
  });

  group('범위 날짜 (DESIGN §5.4)', () {
    test('범위와 겹치는 연결은 있고, 겹치지 않으면 없다', () {
      final rows = [
        row(0, 'a', links: [
          link('transfer', 'private', seq: 0, flow: 'through', from: '1987-04-01'),
          link('transfer', 'other-jr', seq: 0, flow: 'through', to: '1987-03-01'),
        ], gone: [link('transfer', 'later', seq: 0, flow: 'through', from: '1988-01-01')]),
        row(1, 'b'),
      ];
      final out = rules.lines(lineId: 'me', rows: rows, openGaps: const [true], options: all, date: DateSpan.parse('1987-XX-XX'));
      final items = [for (final g in out.whereType<StopLine>().first.transfers) ...g.items];
      expect({for (final item in items) item.link.otherLineId: item.gone}, {'private': false, 'other-jr': false});
    });

    test('병주 토막도 범위와 겹치면 그린다', () {
      final out = rules.lines(
        lineId: 'me',
        rows: [row(0, 'a'), row(1, 'b')],
        openGaps: const [true],
        options: all,
        date: DateSpan.parse('1988-XX-XX'),
        parallels: const [ParallelRun(otherLineId: 'private', fromSeq: 0, toSeq: 1, validFromLo: '1988-04-01')],
      );
      expect(out.whereType<StopLine>().first.lanes.single.gone, isFalse);
    });
  });

  group('10회차 G1 (전수 점검 4회차)', () {
    test('운휴로 비었다가 다시 이은 같은 노선 앞 토막 너머 이관 앞 노선도 잇는다 (上田 信越本線 ~1997 › しなの鉄道線)', () {
      final network = Network(NetworkData(
        routes: const [],
        edges: const [],
        routeEdges: const [],
        stops: const [],
        attrs: [
          for (final line in const ['me', 'old', 'new'])
            NetAttr(
              edgeId: 'e',
              lineId: line,
              operatorId: line == 'me' ? 'a' : 'b',
              lineageId: line == 'me' ? 'me' : 'shared',
              carryoverGroup: line,
              period: const NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate),
            ),
        ],
        lives: const [],
        units: const [],
        publicNodes: const {},
        nodeGroups: const {},
        operators: const [NetOperator(id: 'a', category: 'major'), NetOperator(id: 'b', category: 'major')],
      ));
      final r = DisplayRules(network, today: '2026-11-16');
      final row0 = row(0, 'x', links: [
        link('transfer', 'old', seq: 0, flow: 'through', from: '1924-08-15', to: '1997-10-01'),
        link('transfer', 'new', seq: 0, flow: 'through', from: '1997-10-01', to: '2019-10-12'),
        link('transfer', 'new', seq: 0, flow: 'through', from: '2021-03-28'),
      ]);
      final groups = r.transfers(row0, 'me', all, undated: true);
      final items = [for (final g in groups) ...g.items];
      // 그 날(오늘) 있는 연결 하나만 보인다(사용자 결정 2026-11-19). 앞 노선 이름은 날짜 칩으로 그 시절을 볼 때 그 노선으로 나온다
      expect(items.map((i) => i.link.otherLineId), ['new']);
      expect(items.single.before, isEmpty);
    });

    test('같은 사슬을 이어받은 노선은 그 날 맞는 연결 하나만 보이고, 사슬이 다르면 따로 둔다 (佐世保 松浦線 ~1988 · 松浦鉄道西九州線 직통 ~2020)', () {
      Network net(String oldLineage) => Network(NetworkData(
            routes: const [],
            edges: const [],
            routeEdges: const [],
            stops: const [],
            attrs: [
              for (final line in const ['me', 'old', 'new'])
                NetAttr(
                  edgeId: 'e',
                  lineId: line,
                  operatorId: line == 'me' ? 'a' : 'b',
                  lineageId: line == 'me' ? 'me' : (line == 'old' ? oldLineage : 'shared'),
                  carryoverGroup: line,
                  period: const NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate),
                ),
            ],
            lives: const [],
            units: const [],
            publicNodes: const {},
            nodeGroups: const {},
            operators: const [NetOperator(id: 'a', category: 'major'), NetOperator(id: 'b', category: 'major')],
          ));
      final rows = [
        row(0, 'a'),
        row(1, 'x', links: [
          link('continue', 'old', seq: 1, next: 'p', from: '1935-11-09', to: '1988-04-01', terminal: 't'),
          link('continue', 'new', seq: 1, next: 'q', from: '2009-03-14', to: '2020-03-14', terminal: 't'),
        ]),
      ];
      List<DisplayLink> items(Network n) => [
            for (final end in DisplayRules(n, today: '2026-11-19')
                .lines(lineId: 'me', rows: rows, openGaps: const [true], options: all, closedRoute: false, archiveStops: const [], archiveBranches: const [])
                .whereType<EndLine>())
              ...end.items,
          ];
      // 그 날(오늘)에는 둘 다 끝났으니 가장 늦게 끝난 것 하나만 보인다(사용자 결정 2026-11-19: 그 날 맞는 연결 하나만)
      final chained = items(net('shared'));
      expect(chained.map((i) => i.link.otherLineId), ['new']);
      expect(chained.single.before, isEmpty);
      // 사슬이 다르면 날짜가 떨어진 두 노선은 따로 둔다
      final apart = items(net('other'));
      expect(apart.map((i) => i.link.otherLineId).toSet(), {'old', 'new'});
      expect(apart.every((i) => i.before.isEmpty), isTrue);
    });

    test('같은 쪽 같은 노선 분기가 기간이 엇갈려 겹치면(옮겨 간 방면) 하나만 남는다 (東村山 西武園線)', () {
      final rows = [
        row(0, 'a'),
        row(1, 'b', links: [
          link('branch', 'private', seq: 1, side: 'down', next: 'new', terminal: 'new', from: '1950-05-23'),
        ], gone: [
          link('branch', 'private', seq: 1, side: 'down', next: 'old', terminal: 'old', from: '1948-04-01', to: '1951-03-01'),
        ]),
        row(2, 'c'),
      ];
      final out = lines(rows);
      final branches = out.whereType<BranchLine>().toList();
      expect(branches.map((b) => b.item.link.nextStop), ['new']);
    });

    test('같은 쪽 같은 노선의 두 방면(기간 같음)은 둘 다 남는다', () {
      final rows = [
        row(0, 'a'),
        row(1, 'b', links: [
          link('branch', 'private', seq: 1, side: 'down', next: 'p', terminal: 'p', from: '1950-01-01'),
          link('branch', 'private', seq: 1, side: 'down', next: 'q', terminal: 'q', from: '1950-01-01'),
        ]),
        row(2, 'c'),
      ];
      expect(lines(rows).whereType<BranchLine>(), hasLength(2));
    });

    test('첫 역 앞의 열람 전용 역은 첫 역 위(-1)에 놓이고, 앞 역이 열람 전용 역이면 그 옆이다', () {
      final rows = [row(0, 'a', km: 0), row(1, 'b', km: 1)];
      final out = lines(rows, stops: const [
        ArchiveStop(id: 'x1', afterNode: null, beforeNode: 'a', closedYear: '1945', km: null),
        ArchiveStop(id: 'x2', afterNode: 'x1', beforeNode: null, closedYear: '1945', km: null),
      ]);
      // 첫 역 앞 없어진 구간: 묶음 맨 위 역부터 첫 역까지 폐지 괄호, 안내는 맨 위 역 바로 아래 (志度線 瓦町 앞)
      expect(out.first, isA<ArchiveLine>());
      expect(out[1], isA<NoticeLine>());
      expect(spans(out), [(NoticeKind.closed, 'x1', 'a', '1945')]);
      final archives = out.whereType<ArchiveLine>().toList();
      expect(archives.map((a) => a.stop.id).toSet(), {'x1', 'x2'});
      expect(archives.every((a) => a.gap == -1), isTrue);
      expect(out.indexWhere((l) => l is StopLine), greaterThan(out.lastIndexWhere((l) => l is ArchiveLine)));
    });

    test('같은 자리의 여러 열람 전용 역은 계통 순번(seq) 순으로 놓이고, 순번이 없으면 예전처럼 km 순이다 (志度線 瓦町 앞)', () {
      final rows = [row(0, 'a', km: 0), row(1, 'b', km: 1)];
      // 받은 순서(DB에 들어간 순서)와 다른 순번. km를 모르는 역(손 행)과 아는 역이 섞여도 순번이 이긴다
      final out = lines(rows, stops: const [
        ArchiveStop(id: 'koen', afterNode: null, beforeNode: 'a', closedYear: '1945', km: null, seq: 1),
        ArchiveStop(id: 'higashida', afterNode: null, beforeNode: 'a', closedYear: '1937', km: 0.5, seq: 4),
        ArchiveStop(id: 'nakano', afterNode: null, beforeNode: 'a', closedYear: '1945', km: null, seq: 2),
        ArchiveStop(id: 'fujitsuka', afterNode: null, beforeNode: 'a', closedYear: '1945', km: null, seq: 3),
      ]);
      expect(out.whereType<ArchiveLine>().map((a) => a.stop.id), ['koen', 'nakano', 'fujitsuka', 'higashida']);
      expect(out.indexWhere((l) => l is StopLine), greaterThan(out.lastIndexWhere((l) => l is ArchiveLine)));
      // 옛 팩(순번 없음)은 km 순, 모르는 km는 뒤
      final old = lines(rows, stops: const [
        ArchiveStop(id: 'p', afterNode: 'a', beforeNode: 'b', closedYear: '1940', km: null),
        ArchiveStop(id: 'q', afterNode: 'a', beforeNode: 'b', closedYear: '1940', km: 0.7),
        ArchiveStop(id: 'r', afterNode: 'a', beforeNode: 'b', closedYear: '1940', km: 0.3),
      ]);
      expect(old.whereType<ArchiveLine>().map((a) => a.stop.id), ['r', 'q', 'p']);
    });

    test('병주 토막이 기간만 나뉘면 그날 토막 하나만 그린다 (のと鉄道七尾線 끝 輪島 ~2001 → 穴水)', () {
      final rows = [row(0, 'a'), row(1, 'b'), row(2, 'c')];
      const runs = [
        ParallelRun(otherLineId: 'private', fromSeq: 1, toSeq: 2, outNext: 'n', outTerminal: 'old', validFromLo: '1991-09-01', validToHi: '2001-04-01'),
        ParallelRun(otherLineId: 'private', fromSeq: 1, toSeq: 2, outNext: 'n', outTerminal: 'new', validFromLo: '2001-04-01'),
      ];
      for (final (date, want) in [(null, 'new'), (DateSpan.parse('1995-05-05'), 'old'), (DateSpan.parse('2026-01-01'), 'new')]) {
        final out = rules.lines(lineId: 'me', rows: rows, openGaps: const [true, true], options: all, parallels: runs, date: date);
        final ends = [
          for (final l in out.whereType<EndLine>())
            if (l.parallel) ...l.items.map((i) => i.link.terminal),
          for (final l in out.whereType<BranchLine>())
            if (l.parallel) l.item.link.terminal,
        ];
        expect(ends, [want], reason: '$date');
      }
    });

    test('날짜 모름 화면의 병주 시작은 이어진 토막의 첫 시작이다 (日豊本線 小倉 → 鹿児島本線, 11회차 F1)', () {
      final rows = [row(0, 'a'), row(1, 'b'), row(2, 'c')];
      const runs = [
        ParallelRun(otherLineId: 'private', fromSeq: 1, toSeq: 2, outNext: 'n', outTerminal: 'old', validFromLo: '1902-12-27', validToHi: '1970-07-01'),
        ParallelRun(otherLineId: 'private', fromSeq: 1, toSeq: 2, outNext: 'n', outTerminal: 'mid', validFromLo: '1970-07-01', validToHi: '2004-03-13'),
        ParallelRun(otherLineId: 'private', fromSeq: 1, toSeq: 2, outNext: 'n', outTerminal: 'new', validFromLo: '2004-03-13'),
        // 끊긴 뒤 다시 시작한 다른 칸 토막은 이어지지 않는다
        ParallelRun(otherLineId: 'other', fromSeq: 1, toSeq: 2, outNext: 'n', outTerminal: 'x', validFromLo: '1960-01-01', validToHi: '1970-01-01'),
        ParallelRun(otherLineId: 'other', fromSeq: 1, toSeq: 2, outNext: 'n', outTerminal: 'y', validFromLo: '1980-01-01'),
      ];
      for (final (date, want) in [
        (null, {'private': ('new', '1902-12-27'), 'other': ('y', '1980-01-01')}),
        (DateSpan.parse('1990-05-05'), {'private': ('mid', '1970-07-01'), 'other': ('y', '1980-01-01')}),
        (DateSpan.parse('2026-01-01'), {'private': ('new', '2004-03-13'), 'other': ('y', '1980-01-01')}),
      ]) {
        final out = rules.lines(lineId: 'me', rows: rows, openGaps: const [true, true], options: all, parallels: runs, date: date);
        final got = {
          for (final l in out.whereType<EndLine>())
            if (l.parallel)
              for (final i in l.items) i.link.otherLineId!: (i.link.terminal!, i.link.validFromLo!),
          for (final l in out.whereType<BranchLine>())
            if (l.parallel) l.item.link.otherLineId!: (l.item.link.terminal!, l.item.link.validFromLo!),
        };
        expect(got, want, reason: '$date');
      }
    });

    test('상대 노선 칸이 운휴에 들어가 끝난 연결은 운휴 중이다 (外房線 大原 いすみ線)', () {
      final network = Network(const NetworkData(
        routes: [],
        edges: [NetEdge(id: 'e1', n: 1, from: 'ohara', to: 'next', meters: 1000)],
        routeEdges: [],
        stops: [],
        attrs: [
          NetAttr(edgeId: 'e1', lineId: 'isumi', operatorId: 'o', lineageId: 'isumi', carryoverGroup: 'isumi', period: NetPeriod.fromRow(fromLo: '1988-03-24', fromHi: '1988-03-24', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate)),
        ],
        lives: [
          NetLife(edgeId: 'e1', suspended: false, period: NetPeriod.fromRow(fromLo: '1988-03-24', fromHi: '1988-03-24', toLo: '2024-10-05', toHi: '2024-10-05')),
          NetLife(edgeId: 'e1', suspended: true, period: NetPeriod.fromRow(fromLo: '2024-10-05', fromHi: '2024-10-05', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate)),
        ],
        units: [],
        publicNodes: {},
        nodeGroups: {},
        operators: [NetOperator(id: 'o', category: 'third')],
      ));
      final r = DisplayRules(network, today: '2026-11-16');
      final rows = [
        row(0, 'a'),
        row(1, 'ohara', gone: [link('branch', 'isumi', seq: 1, side: 'up', next: 'next', terminal: 'next', from: '1988-03-24', to: '2024-10-05')]),
        row(2, 'c'),
      ];
      final out = r.lines(lineId: 'me', rows: rows, openGaps: const [true, true], options: all);
      final b = out.whereType<BranchLine>().single;
      expect(b.item.gone, isTrue);
      expect(b.item.suspended, isTrue);
      // 폐지로 끝난 연결은 운휴가 아니다
      final closed = rules.lines(lineId: 'me', rows: rows, openGaps: const [true, true], options: all);
      expect(closed.whereType<BranchLine>().single.item.suspended, isFalse);
    });
  });
}

