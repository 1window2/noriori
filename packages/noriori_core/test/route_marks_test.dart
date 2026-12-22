import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

/// 경로 표시의 식별 색·노선 기호 고르기 (팩 스키마 6, docs/research/v1.1.0-route-display-design.md §6.4, 공통 설계 §3.3).
void main() {
  NetPeriod span(String fromLo, String toHi, {String? fromHi, String? toLo}) =>
      NetPeriod.fromRow(fromLo: fromLo, fromHi: fromHi ?? fromLo, toLo: toLo ?? toHi, toHi: toHi);

  group('그날의 행', () {
    // 2018년에 기호를 들인 노선: 앞 기간 색, 뒤 기간 색·기호 (기간 칸은 고침용, 설계 §7.1)
    final before = RouteMark(owner: 'l_x', period: span(NetPeriod.minDate, '2018-03-17'), color: 0x0072BC);
    final after = RouteMark(owner: 'l_x', period: span('2018-03-17', DateSpan.maxDate), color: 0x0072BC, code: 'A');
    final marks = RouteMarks(lines: [before, after]);

    test('그날에 맞는 기간 행', () {
      expect(marks.line('l_x', day: '2000-01-01'), before);
      expect(marks.line('l_x', day: '2018-03-17'), after);
    });

    test('날짜를 모르면 열린 기간 행', () {
      expect(marks.line('l_x'), after);
    });

    test('맞는 행이 없으면 열린 기간 행, 그것도 없으면 가장 늦게 시작한 행', () {
      final ended = RouteMarks(lines: [
        RouteMark(owner: 'l_y', period: span('1960-01-01', '1970-01-01'), color: 1),
        RouteMark(owner: 'l_y', period: span('1970-01-01', '1980-01-01'), color: 2),
      ]);
      expect(ended.line('l_y', day: '1990-01-01')!.color, 2);
      expect(ended.line('l_y')!.color, 2);
      expect(ended.line('l_y', day: '1965-01-01')!.color, 1);
    });

    test('기호·꼴은 그날 행이 맞을 때만: 맞는 행이 없어 떨어지면 색만', () {
      // 1990년 개업 노선에 2018년부터 기호가 붙음(앞 기간 행 없음). 1985년 날짜는 어느 행에도 맞지 않는다
      final late = RouteMarks(lines: [
        RouteMark(owner: 'l_k', period: span('2018-03-17', DateSpan.maxDate), color: 0x00B2E5, code: 'JK', shape: '{"frame":"rounded"}'),
      ]);
      final old = late.line('l_k', day: '1985-01-01')!;
      expect(old.color, 0x00B2E5);
      expect(old.code, isNull);
      expect(old.shape, isNull);
      expect(late.line('l_k', day: '2020-01-01')!.code, 'JK');
      expect(late.line('l_k')!.code, 'JK', reason: '날짜를 모르면 열린 기간 행 그대로');
      // 색 없이 기호만 있는 행은 떨어지면 아무것도 남지 않는다
      final codeOnly = RouteMarks(services: [RouteMark(owner: 's_k', period: span('2016-03-26', DateSpan.maxDate), code: 'JU')]);
      expect(codeOnly.service('s_k', day: '2000-01-01'), isNull);
      expect(codeOnly.service('s_k', day: '2017-01-01')!.code, 'JU');
    });

    test('확실한 행이 아마인 행보다 먼저', () {
      final fuzzy = RouteMark(owner: 'l_z', period: span('1960-01-01', '1970-12-31', toLo: '1970-01-01'), color: 1);
      final sure = RouteMark(owner: 'l_z', period: span('1970-06-01', DateSpan.maxDate), color: 2);
      expect(RouteMarks(lines: [fuzzy, sure]).line('l_z', day: '1970-07-01'), sure);
    });

    test('아마인 날에는 색만: 기호를 언제 들였는지 확실하지 않으면 기호로 보이지 않는다', () {
      // 시작이 [2016-03-14..2016-03-31]인 기호와, 시작을 모르고 확인한 날만 아는 기호([..2026-12-14])
      final plain = RouteMark(owner: 'l_n', period: span(NetPeriod.minDate, '2016-03-31', toLo: '2016-03-14'), color: 7);
      final ranged = RouteMark(owner: 'l_n', period: span('2016-03-14', DateSpan.maxDate, fromHi: '2016-03-31'), color: 7, code: 'TB', shape: '{}');
      final open = RouteMark(owner: 'l_o', period: span(NetPeriod.minDate, DateSpan.maxDate, fromHi: '2026-12-14'), color: 8, code: 'N', shape: '{}');
      final m = RouteMarks(lines: [plain, ranged, open]);
      expect(m.line('l_n', day: '2016-03-13'), plain);
      expect((m.line('l_n', day: '2016-03-20')!.color, m.line('l_n', day: '2016-03-20')!.code), (7, null));
      expect(m.line('l_n', day: '2016-03-31'), ranged);
      final maybe = m.line('l_o', day: '2010-01-01')!;
      expect((maybe.color, maybe.code, maybe.shape), (8, null, null));
      expect(m.line('l_o', day: '2026-12-14')!.code, 'N');
      // 색 없이 기호만 확인한 노선은 아마인 날에 아무것도 말하지 않는다
      final bare = RouteMarks(lines: [RouteMark(owner: 'l_b', period: span('2014-02-01', DateSpan.maxDate, fromHi: '2014-02-28'), code: 'SL')]);
      expect(bare.line('l_b', day: '2014-02-10'), isNull);
      expect(bare.line('l_b', day: '2014-03-01')!.code, 'SL');
    });

    test('행이 없으면 없음', () {
      expect(marks.line('l_none'), isNull);
      expect(marks.lineOver('l_none', routeId: 'r', from: 'a', to: 'b'), isEmpty);
      expect(RouteMarks.empty.isEmpty, isTrue);
    });
  });

  group('구간 단위', () {
    // JR西日本 東海道本線처럼 애칭 구간마다 기호가 있는 노선: 米原–京都(A, 琵琶湖線)·京都–大阪(A, JR京都線)은 구간 행, 나머지는 노선 전체 행
    const whole = RouteMark(owner: 'l_t', color: 0x0072BC);
    const biwako = RouteMark(owner: 'l_t', routeId: 'r_t', fromNode: 'n_maibara', toNode: 'n_kyoto', color: 0x0072BC, code: 'A');
    const kyoto = RouteMark(owner: 'l_t', routeId: 'r_t', fromNode: 'n_kyoto', toNode: 'n_osaka', color: 0x0072BC, code: 'A', shape: '{"frame":"square"}');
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
      // 宇都宮線 JU처럼 계통 전체는 색만, 東京–大宮 구간 행에만 기호(2016-03-26부터)
      const plain = RouteMark(owner: 's_u', color: 0xF68B1E);
      final ju = RouteMark(owner: 's_u', routeId: 'r_u', fromNode: 'n_tokyo', toNode: 'n_omiya', period: span('2016-03-26', DateSpan.maxDate), color: 0xF68B1E, code: 'JU');
      final u = RouteMarks(services: [plain, ju], seqs: {
        'r_u': {'n_tokyo': [0], 'n_akabane': [5], 'n_omiya': [10], 'n_utsunomiya': [30]},
      });
      expect(u.serviceOver('s_u', routeId: 'r_u', from: 'n_akabane', to: 'n_omiya', day: '2010-01-01'), [plain]);
      expect(u.serviceOver('s_u', routeId: 'r_u', from: 'n_akabane', to: 'n_omiya', day: '2020-01-01'), [ju]);
      expect(u.serviceOver('s_u', routeId: 'r_u', from: 'n_akabane', to: 'n_omiya'), [ju]);
      expect(u.serviceOver('s_u', routeId: 'r_u', from: 'n_akabane', to: 'n_utsunomiya', day: '2020-01-01'), [ju, plain]);
    });

    test('노선 전체 행 없이 구간 행뿐이면 기호 도입 전은 구간 행의 색만', () {
      // 三河線처럼 知立–猿投 구간 행(MY)만 있고 그 시작이 기호 도입일
      final my = RouteMark(owner: 'l_m', routeId: 'r_m', fromNode: 'n_chiryu', toNode: 'n_sanage', period: span('2016-03-31', DateSpan.maxDate), color: 0x9AAB43, code: 'MY', shape: '{"frame":"rounded"}');
      final m = RouteMarks(lines: [my], seqs: {
        'r_m': {'n_chiryu': [0], 'n_toyota': [5], 'n_sanage': [8]},
      });
      final old = m.lineOver('l_m', routeId: 'r_m', from: 'n_chiryu', to: 'n_toyota', day: '2000-01-01').single;
      expect(old.color, 0x9AAB43);
      expect(old.code, isNull);
      expect(old.shape, isNull);
      expect(m.lineOver('l_m', routeId: 'r_m', from: 'n_chiryu', to: 'n_toyota', day: '2020-01-01'), [my]);
    });

    test('고리 계통은 가장 짧은 범위', () {
      // 山手線처럼 처음 역에 다시 서는 계통: 끝 역(순번 0과 4)에서 한 칸 앞까지
      const loop = RouteMark(owner: 'l_l', routeId: 'r_l', fromNode: 'n_c', toNode: 'n_a', code: 'Y');
      final ring = RouteMarks(lines: [const RouteMark(owner: 'l_l', color: 1), loop], seqs: {
        'r_l': {'n_a': [0, 4], 'n_b': [1], 'n_c': [3], 'n_d': [2]},
      });
      expect(ring.lineOver('l_l', routeId: 'r_l', from: 'n_c', to: 'n_a').single.code, 'Y');
      expect(ring.lineOver('l_l', routeId: 'r_l', from: 'n_a', to: 'n_b').single.code, isNull);
    });
  });

  group('안내 구간 행(badge)', () {
    final marks = RouteMarks(
      lines: [
        const RouteMark(owner: 'l_x', color: 1),
        RouteMark(owner: 'l_x', routeId: 'r', fromNode: 'b', toNode: 'd', period: span('2006-03-01', DateSpan.maxDate), color: 2, code: 'S', badge: true),
        const RouteMark(owner: 'l_x', routeId: 'r', fromNode: 'd', toNode: 'e', color: 3, badge: true),
      ],
      seqs: const {
        'r': {'a': [0], 'b': [1], 'c': [2], 'd': [3], 'e': [4]},
      },
    );
    List<int?> at(String node, [String day = '2020-01-01']) => [for (final row in marks.badgesAt('l_x', [node], day: day)) row.color];
    List<(int?, String?)> over(String from, String to) =>
        [for (final row in marks.lineOver('l_x', routeId: 'r', from: from, to: to, day: '2020-01-01')) (row.color, row.code)];

    test('구간 안의 역에만, 양 끝을 넣어 단다', () {
      expect([for (final node in ['a', 'b', 'c', 'd', 'e']) at(node)], [<int>[], [2], [2], [2, 3], [3]]);
      expect(at('c', '2006-02-28'), isEmpty);
      expect(marks.badgesAt('l_y', ['b'], day: '2020-01-01'), isEmpty);
    });

    test('색은 다른 구간 행처럼 그 칸의 색이고, 기호는 탄 구간이 통째로 안에 들 때만', () {
      expect(over('b', 'd'), [(2, 'S')]);
      expect(over('d', 'b'), [(2, 'S')]);
      expect(over('a', 'c'), [(1, null), (2, null)]);
      expect(over('c', 'e'), [(2, null), (3, null)]);
      expect(over('d', 'e'), [(3, null)]);
      expect(over('a', 'b'), [(1, null)]);
    });

    test('기호가 없는 안내 구간은 노선 전체의 기호를 그대로 단다 (近江鉄道 OR)', () {
      final marks = RouteMarks(
        lines: const [
          RouteMark(owner: 'l_x', code: 'OR'),
          RouteMark(owner: 'l_x', routeId: 'r', fromNode: 'a', toNode: 'b', color: 2, badge: true),
        ],
        seqs: const {
          'r': {'a': [0], 'b': [1], 'c': [2]},
        },
      );
      List<(int?, String?)> over(String from, String to) =>
          [for (final row in marks.lineOver('l_x', routeId: 'r', from: from, to: to, day: '2020-01-01')) (row.color, row.code)];
      expect(over('a', 'b'), [(2, 'OR')]);
      expect(over('a', 'c'), [(2, 'OR'), (null, 'OR')]);
      expect([for (final row in marks.badgesAt('l_x', ['a'], day: '2020-01-01')) (row.color, row.code)], [(2, null)]);
    });
  });

  test('운행 계통 행과 넓은 계통 표식', () {
    final marks = RouteMarks(services: [
      const RouteMark(owner: 's_chuo_rapid', color: 0xF15A22, code: 'JC'),
      const RouteMark(owner: 's_chuo_east', wide: true),
    ]);
    expect(marks.service('s_chuo_rapid')!.code, 'JC');
    expect(marks.service('s_chuo_east')!.color, isNull);
    expect(marks.wide('s_chuo_east'), isTrue);
    expect(marks.wide('s_chuo_rapid'), isFalse);
    expect(marks.wide('s_none'), isFalse);
    expect(marks.line('s_chuo_rapid'), isNull);
  });
}
