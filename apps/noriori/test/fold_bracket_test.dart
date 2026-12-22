import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/record/ui/fold_view.dart';
import 'package:noriori/features/record/ui/session_lines.dart';
import 'package:noriori_core/noriori_core.dart';

// 접힌 선형의 괄호 갈고리는 줄을 그리는 쪽과 같은 높이에 걸린다 (9회차 4차 점검 R4B-10).

SelectorRow _row(int seq, {bool selectable = true, bool viewOnly = false}) =>
    SelectorRow(seq: seq, node: 'n$seq', state: selectable ? StopState.open : StopState.closed, selectable: selectable, viewOnly: viewOnly, kmCum: null, links: const []);

StopLine _stop(SelectorRow row, {bool small = false}) =>
    StopLine(index: row.seq, row: row, transfers: const [], branchUp: false, branchDown: false, small: small);

Future<BuildContext> _context(WidgetTester tester, double scale) async {
  late BuildContext found;
  await tester.pumpWidget(
    MaterialApp(
      theme: appTheme(Brightness.light),
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: Builder(builder: (context) {
          found = context;
          return const SizedBox();
        }),
      ),
    ),
  );
  return found;
}

void main() {
  testWidgets('역 줄의 원 높이는 줄 종류마다 줄 가운데다', (tester) async {
    for (final scale in [1.0, maxTextScale]) {
      final context = await _context(tester, scale);
      ({double height, double top, double centerY, bool big}) of(StopLine line, {bool temporary = false}) =>
          stopRowGeometry(context, line, temporary: temporary);
      expect((of(_stop(_row(1))).centerY, of(_stop(_row(1))).big), (24, true), reason: '고를 수 있는 역 ($scale)');
      expect((of(_stop(_row(1, selectable: false))).centerY, of(_stop(_row(1, selectable: false))).big), (20, false), reason: '폐역 ($scale)');
      // 보이기만 하는 행은 고를 수 없어도 영업 역 크기다
      expect((of(_stop(_row(1, selectable: false, viewOnly: true))).centerY, of(_stop(_row(1, selectable: false, viewOnly: true))).big), (24, true), reason: '보이기만 하는 행 ($scale)');
      // 작은 줄(32)도 글자가 줄보다 높아지지 않는다
      expect(of(_stop(_row(1), small: true)).centerY, closeTo(16, 0.001), reason: '작은 줄 ($scale)');
      // 임시 운행만 있는 계통의 운행일 아닌 날: 영업 역 크기의 흐린 원
      expect((of(_stop(_row(1, selectable: false)), temporary: true).centerY, of(_stop(_row(1, selectable: false)), temporary: true).big), (24, true), reason: '임시 ($scale)');
    }
  });

  testWidgets('접힌 줄 머리의 원은 24이고, 가장 큰 글자에서도 첫 줄 가운데가 그보다 낮지 않다', (tester) async {
    expect(foldHeadCenterY, 24);
    final context = await _context(tester, maxTextScale);
    final style = Theme.of(context).textTheme.bodyMedium!;
    expect(MediaQuery.textScalerOf(context).scale(style.fontSize! * style.height!) / 2 + 12, lessThanOrEqualTo(foldHeadCenterY));
  });

  test('괄호 갈고리의 높이와 물러서는 거리는 줄을 그리는 쪽에서 받은 값이다', () {
    // 본선 0번 역 아래로 붙은 접힌 선형: 10(영업)·11(보이기만 하는 행)·12(폐역), 폐지 괄호가 머리부터 12까지 걸친다
    final rows = [_row(10), _row(11, selectable: false, viewOnly: true), _row(12, selectable: false)];
    final inner = [for (final row in rows) _stop(row)];
    const notice = NoticeLine(kind: NoticeKind.closed, top: BracketAnchor(seq: 0), bottom: BracketAnchor(seq: 12), year: '1983');
    final fold = FoldLine(
      fold: StitchFold(
        anchor: 0,
        up: false,
        rows: RouteRows(routeId: 'r', rows: rows, openGaps: const [], sectionGaps: const [], sectionEnds: const []),
        period: '~1983',
        count: 3,
      ),
      at: _row(0),
      lines: [notice, ...inner],
    );
    final shown = <SelectorLine>[_stop(_row(0)), fold, ...inner];
    final nodes = {10: (centerY: 24.0, big: true), 11: (centerY: 23.0, big: true), 12: (centerY: 20.0, big: false)};
    final out = foldBrackets(shown, [fold], (kind) => Colors.black, headY: 30, stopNode: (line) => nodes[line.row.seq]!);
    expect((out[fold]!.nodeY, out[fold]!.reach), (35, 6), reason: '머리에서 시작하는 괄호는 원 아래 가장자리에서 시작한다');
    expect((out[inner[0]]!.nodeY, out[inner[0]]!.reach), (24, 11));
    expect((out[inner[1]]!.nodeY, out[inner[1]]!.reach), (23, 11), reason: '보이기만 하는 행은 큰 원이라 그만큼 물러선다');
    expect((out[inner[2]]!.nodeY, out[inner[2]]!.reach), (20, 6.5));
  });
}
