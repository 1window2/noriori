import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

/// 경로 표시의 노선 기호 고르기 (DESIGN §2.9·§6.1).
void main() {
  NetPeriod span(String fromLo, String toHi, {String? fromHi, String? toLo}) =>
      NetPeriod.fromRow(fromLo: fromLo, fromHi: fromHi ?? fromLo, toLo: toLo ?? toHi, toHi: toHi);

  group('그날의 행', () {
    // 2018년에 기호를 들인 노선: 앞 기간은 기호 없음, 뒤 기간은 기호 (기간 칸은 고침용, DESIGN §2.9)
    final before = RouteMark(owner: 'l_x', period: span(NetPeriod.minDate, '2018-03-17'));
    final after = RouteMark(owner: 'l_x', period: span('2018-03-17', DateSpan.maxDate), code: 'A');
    final marks = RouteMarks(lines: [before, after]);

    test('그날에 맞는 기간 행', () {
      expect(marks.line('l_x', day: '2000-01-01'), before);
      expect(marks.line('l_x', day: '2018-03-17'), after);
    });

    test('날짜를 모르면 열린 기간 행', () {
      expect(marks.line('l_x'), after);
    });

    test('날짜를 알면 그날의 행만, 모르고 열린 기간 행도 없으면 가장 늦게 시작한 행', () {
      final ended = RouteMarks(lines: [
        RouteMark(owner: 'l_y', period: span('1960-01-01', '1970-01-01'), code: 'A'),
        RouteMark(owner: 'l_y', period: span('1970-01-01', '1980-01-01'), code: 'B'),
      ]);
      expect(ended.line('l_y', day: '1990-01-01'), isNull);
      expect(ended.line('l_y')!.code, 'B');
      expect(ended.line('l_y', day: '1965-01-01')!.code, 'A');
    });

    test('기호·꼴은 그날 행이 맞을 때만', () {
      // 1990년 개업 노선에 2018년부터 기호가 붙음(앞 기간 행 없음). 1985년 날짜는 어느 행에도 맞지 않는다
      final late = RouteMarks(lines: [
        RouteMark(owner: 'l_k', period: span('2018-03-17', DateSpan.maxDate), code: 'JK', shape: '{"frame":"rounded"}'),
      ]);
      expect(late.line('l_k', day: '1985-01-01'), isNull);
      expect(late.line('l_k', day: '2020-01-01')!.code, 'JK');
      expect(late.line('l_k')!.code, 'JK', reason: '날짜를 모르면 열린 기간 행 그대로');
      final codeOnly = RouteMarks(services: [RouteMark(owner: 's_k', period: span('2016-03-26', DateSpan.maxDate), code: 'JU')]);
      expect(codeOnly.service('s_k', day: '2000-01-01'), isNull);
      expect(codeOnly.service('s_k', day: '2017-01-01')!.code, 'JU');
    });

    test('확실한 행이 아마인 행보다 먼저', () {
      final fuzzy = RouteMark(owner: 'l_z', period: span('1960-01-01', '1970-12-31', toLo: '1970-01-01'));
      final sure = RouteMark(owner: 'l_z', period: span('1970-06-01', DateSpan.maxDate));
      expect(RouteMarks(lines: [fuzzy, sure]).line('l_z', day: '1970-07-01'), sure);
    });

    test('아마인 날에는 기호가 없다: 언제 들였는지 확실하지 않으면 기호로 보이지 않는다', () {
      // 시작이 [2016-03-14..2016-03-31]인 기호와, 시작을 모르고 확인한 날만 아는 기호([..2026-12-14])
      final plain = RouteMark(owner: 'l_n', period: span(NetPeriod.minDate, '2016-03-31', toLo: '2016-03-14'));
      final ranged = RouteMark(owner: 'l_n', period: span('2016-03-14', DateSpan.maxDate, fromHi: '2016-03-31'), code: 'TB', shape: '{}');
      final open = RouteMark(owner: 'l_o', period: span(NetPeriod.minDate, DateSpan.maxDate, fromHi: '2026-12-14'), code: 'N', shape: '{}');
      final m = RouteMarks(lines: [plain, ranged, open]);
      expect(m.line('l_n', day: '2016-03-13'), plain);
      expect(m.line('l_n', day: '2016-03-20')?.code, isNull);
      expect(m.line('l_n', day: '2016-03-31'), ranged);
      final maybe = m.line('l_o', day: '2010-01-01');
      expect((maybe?.code, maybe?.shape), (null, null));
      expect(m.line('l_o', day: '2026-12-14')!.code, 'N');
      final bare = RouteMarks(lines: [RouteMark(owner: 'l_b', period: span('2014-02-01', DateSpan.maxDate, fromHi: '2014-02-28'), code: 'SL')]);
      expect(bare.line('l_b', day: '2014-02-10')?.code, isNull);
      expect(bare.line('l_b', day: '2014-03-01')!.code, 'SL');
    });

    test('기호가 없는 구간 행은 노선 전체의 기호를 가린다 (阪和線 鳳–東羽衣)', () {
      final m = RouteMarks(lines: const [
        RouteMark(owner: 'l_h', code: 'R'),
        RouteMark(owner: 'l_h', routeId: 'r_b', fromNode: 'n_otori', toNode: 'n_hagoromo'),
      ], seqs: const {
        'r_b': {'n_otori': [0], 'n_hagoromo': [1]},
      });
      expect(m.lineOver('l_h', routeId: 'r_b', from: 'n_otori', to: 'n_hagoromo', day: '2020-01-01').single.code, isNull);
      expect(m.badgeOver(lineId: 'l_h', routeId: 'r_b', from: 'n_otori', to: 'n_hagoromo', day: '2020-01-01'), isNull);
    });

    test('행이 없으면 없음', () {
      expect(marks.line('l_none'), isNull);
      expect(marks.lineOver('l_none', routeId: 'r', from: 'a', to: 'b'), isEmpty);
      expect(RouteMarks.empty.isEmpty, isTrue);
    });
  });

  group('구간 단위', () {
    // JR西日本 東海道本線처럼 애칭 구간마다 기호가 있는 노선: 米原–京都(A, 琵琶湖線)·京都–大阪(A, JR京都線)은 구간 행, 나머지는 노선 전체 행
    const whole = RouteMark(owner: 'l_t');
    const biwako = RouteMark(owner: 'l_t', routeId: 'r_t', fromNode: 'n_maibara', toNode: 'n_kyoto', code: 'A');
    const kyoto = RouteMark(owner: 'l_t', routeId: 'r_t', fromNode: 'n_kyoto', toNode: 'n_osaka', code: 'A', shape: '{"frame":"square"}');
    final marks = RouteMarks(
      lines: [whole, biwako, kyoto],
      seqs: {
        'r_t': {'n_nagoya': [0], 'n_maibara': [10], 'n_kyoto': [20], 'n_osaka': [30], 'n_kobe': [40]},
      },
    );

    test('구간 행이 그 칸을 덮으면 노선 전체 행보다 먼저', () {
      expect(marks.lineOver('l_t', routeId: 'r_t', from: 'n_maibara', to: 'n_kyoto'), [biwako]);
      expect(marks.lineOver('l_t', routeId: 'r_t', from: 'n_osaka', to: 'n_kyoto'), [kyoto]);
    });

    test('구간에 걸친 행을 구간 순서대로 모두 돌려준다', () {
      expect(marks.lineOver('l_t', routeId: 'r_t', from: 'n_maibara', to: 'n_osaka'), [biwako, kyoto]);
      expect(marks.lineOver('l_t', routeId: 'r_t', from: 'n_nagoya', to: 'n_kyoto'), [whole, biwako]);
      expect(marks.lineOver('l_t', routeId: 'r_t', from: 'n_osaka', to: 'n_kobe'), [whole]);
    });

    test('구간을 못 정하면 노선 전체 행', () {
      expect(marks.lineOver('l_t', routeId: 'r_other', from: 'n_maibara', to: 'n_kyoto'), [whole]);
      expect(marks.lineOver('l_t', routeId: 'r_t', from: 'n_unknown', to: 'n_kyoto'), [whole]);
      expect(marks.lineOver('l_t', routeId: 'r_t', from: 'n_kyoto', to: 'n_kyoto'), [whole]);
    });

    test('노선 전체 행 고르기는 구간 행을 보지 않는다', () {
      expect(marks.line('l_t'), whole);
    });

    test('날짜가 있으면 그날 맞는 구간 행만, 기호 도입 전은 노선 전체 행', () {
      // 宇都宮線 JU처럼 계통 전체에는 기호가 없고, 東京–大宮 구간 행에만 기호(2016-03-26부터)
      const plain = RouteMark(owner: 's_u');
      final ju = RouteMark(owner: 's_u', routeId: 'r_u', fromNode: 'n_tokyo', toNode: 'n_omiya', period: span('2016-03-26', DateSpan.maxDate), code: 'JU');
      final u = RouteMarks(services: [plain, ju], seqs: {
        'r_u': {'n_tokyo': [0], 'n_akabane': [5], 'n_omiya': [10], 'n_utsunomiya': [30]},
      });
      expect(u.serviceOver('s_u', routeId: 'r_u', from: 'n_akabane', to: 'n_omiya', day: '2010-01-01'), [plain]);
      expect(u.serviceOver('s_u', routeId: 'r_u', from: 'n_akabane', to: 'n_omiya', day: '2020-01-01'), [ju]);
      expect(u.serviceOver('s_u', routeId: 'r_u', from: 'n_akabane', to: 'n_omiya'), [ju]);
      expect(u.serviceOver('s_u', routeId: 'r_u', from: 'n_akabane', to: 'n_utsunomiya', day: '2020-01-01'), [ju, plain]);
    });

    test('노선 전체 행 없이 구간 행뿐이면 기호 도입 전은 행이 없다', () {
      // 三河線처럼 知立–猿投 구간 행(MY)만 있고 그 시작이 기호 도입일
      final my = RouteMark(owner: 'l_m', routeId: 'r_m', fromNode: 'n_chiryu', toNode: 'n_sanage', period: span('2016-03-31', DateSpan.maxDate), code: 'MY', shape: '{"frame":"rounded"}');
      final m = RouteMarks(lines: [my], seqs: {
        'r_m': {'n_chiryu': [0], 'n_toyota': [5], 'n_sanage': [8]},
      });
      expect(m.lineOver('l_m', routeId: 'r_m', from: 'n_chiryu', to: 'n_toyota', day: '2000-01-01'), isEmpty);
      expect(m.lineOver('l_m', routeId: 'r_m', from: 'n_chiryu', to: 'n_toyota', day: '2020-01-01'), [my]);
    });

    test('고리 계통은 가장 짧은 범위', () {
      // 山手線처럼 처음 역에 다시 서는 계통: 끝 역(순번 0과 4)에서 한 칸 앞까지
      const loop = RouteMark(owner: 'l_l', routeId: 'r_l', fromNode: 'n_c', toNode: 'n_a', code: 'Y');
      final ring = RouteMarks(lines: [const RouteMark(owner: 'l_l'), loop], seqs: {
        'r_l': {'n_a': [0, 4], 'n_b': [1], 'n_c': [3], 'n_d': [2]},
      });
      expect(ring.lineOver('l_l', routeId: 'r_l', from: 'n_c', to: 'n_a').single.code, 'Y');
      expect(ring.lineOver('l_l', routeId: 'r_l', from: 'n_a', to: 'n_b').single.code, isNull);
    });
  });

  group('안내 구간 행(badge)', () {
    final marks = RouteMarks(
      lines: [
        const RouteMark(owner: 'l_x'),
        RouteMark(owner: 'l_x', routeId: 'r', fromNode: 'b', toNode: 'd', period: span('2006-03-01', DateSpan.maxDate), code: 'S', badge: true),
        const RouteMark(owner: 'l_x', routeId: 'r', fromNode: 'd', toNode: 'e', badge: true),
      ],
      seqs: const {
        'r': {'a': [0], 'b': [1], 'c': [2], 'd': [3], 'e': [4]},
      },
    );
    List<String> at(String node, [String day = '2020-01-01']) => [for (final row in marks.sectionsAt('l_x', [node], day: day)) row.fromNode!];
    List<String?> over(String from, String to) =>
        [for (final row in marks.lineOver('l_x', routeId: 'r', from: from, to: to, day: '2020-01-01')) row.code];

    test('구간 안의 역에만, 양 끝을 넣어 단다', () {
      expect([for (final node in ['a', 'b', 'c', 'd', 'e']) at(node)], [<String>[], ['b'], ['b'], ['b', 'd'], ['d']]);
      expect(at('c', '2006-02-28'), isEmpty);
      expect(marks.sectionsAt('l_y', ['b'], day: '2020-01-01'), isEmpty);
    });

    test('기호는 탄 구간이 통째로 안에 들 때만', () {
      expect(over('b', 'd'), ['S']);
      expect(over('d', 'b'), ['S']);
      expect(over('a', 'c'), [null, null]);
      expect(over('c', 'e'), [null, null]);
      expect(over('d', 'e'), [null]);
      expect(over('a', 'b'), [null]);
    });

    test('기호가 없는 안내 구간은 노선 전체의 기호를 그대로 단다 (近江鉄道 OR)', () {
      final marks = RouteMarks(
        lines: const [
          RouteMark(owner: 'l_x', code: 'OR'),
          RouteMark(owner: 'l_x', routeId: 'r', fromNode: 'a', toNode: 'b', badge: true),
        ],
        seqs: const {
          'r': {'a': [0], 'b': [1], 'c': [2]},
        },
      );
      List<String?> over(String from, String to) =>
          [for (final row in marks.lineOver('l_x', routeId: 'r', from: from, to: to, day: '2020-01-01')) row.code];
      expect(over('a', 'b'), ['OR']);
      expect(over('a', 'c'), ['OR', 'OR']);
      expect([for (final row in marks.sectionsAt('l_x', ['a'], day: '2020-01-01')) row.code], [null]);
    });

    test('노선 전체의 기호가 그림이어도 그대로 단다 (青梅線·香椎線)', () {
      const mark = LineEmblem(id: 'whole', show: EmblemShow.vector, vector: 'o/whole');
      const own = LineEmblem(id: 'own', show: EmblemShow.vector, vector: 'o/own');
      final marks = RouteMarks(
        lines: const [
          RouteMark(owner: 'l_x', code: 'JC', emblem: mark),
          RouteMark(owner: 'l_x', routeId: 'r', fromNode: 'a', toNode: 'b', badge: true),
          RouteMark(owner: 'l_x', routeId: 'r', fromNode: 'b', toNode: 'd', code: 'S', emblem: own, badge: true),
        ],
        seqs: const {
          'r': {'a': [0], 'b': [1], 'c': [2], 'd': [3]},
        },
      );
      ({String? code, String? shape, LineEmblem? emblem})? over(String from, String to) =>
          marks.badgeOver(lineId: 'l_x', routeId: 'r', from: from, to: to, day: '2020-01-01');
      expect(over('a', 'b')?.emblem, mark, reason: '제 기호가 없는 안내 구간');
      expect(over('b', 'd')?.emblem, own);
      expect(over('a', 'c')?.emblem, mark, reason: '한쪽만 덮는 안내 구간의 기호는 붙지 않는다');
    });

    test('구간의 두 끝은 안쪽이 아니다', () {
      final row = marks.sectionsAt('l_x', ['c'], day: '2020-01-01').single;
      expect([for (final node in ['a', 'b', 'c', 'd', 'e']) marks.insideSection(row, [node])], [false, false, true, false, false]);
      expect(marks.insideSection(const RouteMark(owner: 'l_x'), ['c']), isFalse);
    });
  });

  group('글자 없는 그림 기호(신칸센)', () {
    const east = LineEmblem(id: 'east', show: EmblemShow.vector, vector: 'o/east');
    const west = LineEmblem(id: 'west', show: EmblemShow.vector, vector: 'o/west');
    final marks = RouteMarks(
      lines: const [
        RouteMark(owner: 'l_h', routeId: 'r', fromNode: 'a', toNode: 'b', emblem: east),
        RouteMark(owner: 'l_h', routeId: 'r', fromNode: 'b', toNode: 'd', emblem: west),
        RouteMark(owner: 'l_s', emblem: west),
      ],
      seqs: const {
        'r': {'a': [0], 'b': [1], 'c': [2], 'd': [3]},
      },
    );
    ({String? code, String? shape, LineEmblem? emblem})? over(String from, String to) =>
        marks.badgeOver(lineId: 'l_h', routeId: 'r', from: from, to: to, day: '2026-01-01');

    test('기호가 있는 행이다. 글자는 없고, 가리는 값은 그림의 ID다', () {
      final row = marks.line('l_s')!;
      expect((row.code, row.hasMark, row.markKey), (null, true, 'west'));
      expect(const RouteMark(owner: 'l').hasMark, isFalse);
      expect(const RouteMark(owner: 'l', code: 'JY').markKey, 'JY');
    });

    test('구간 전체가 한 그림일 때만 그 그림이고, 두 회사에 걸치면 없다', () {
      expect(over('a', 'b'), (code: null, shape: null, emblem: east));
      expect(over('d', 'c'), (code: null, shape: null, emblem: west));
      expect(over('a', 'c'), isNull);
    });
  });

  test('운행 계통 행과 넓은 계통 표식', () {
    final marks = RouteMarks(services: [
      const RouteMark(owner: 's_chuo_rapid', code: 'JC'),
      const RouteMark(owner: 's_chuo_east', wide: true),
    ]);
    expect(marks.service('s_chuo_rapid')!.code, 'JC');
    expect(marks.wide('s_chuo_east'), isTrue);
    expect(marks.wide('s_chuo_rapid'), isFalse);
    expect(marks.wide('s_none'), isFalse);
    expect(marks.line('s_chuo_rapid'), isNull);
  });
}
