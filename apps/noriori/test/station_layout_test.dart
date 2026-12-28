import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/text_rules.dart';
import 'package:noriori/features/record/ui/station_body.dart';
import 'package:noriori/features/record/ui/station_lines.dart' show StationTrackPainter;
import 'package:noriori/features/record/ui/station_number_mark.dart';
import 'package:noriori/i18n/strings.g.dart';

import 'real_pack_rig.dart';
import 'shown_text.dart';
import 'station_rig.dart';
import 'whole_words.dart';

// 역 상세의 머리글·번호 표·노선 줄의 배치 (DESIGN §8.4). 실제 판으로 돈다.

const _gutter = 20.0;

Finder _in(Type type, Finder matching) => find.descendant(of: find.byType(type), matching: matching);

Finder _row(String lineId) => find.byKey(ValueKey('station-line-$lineId'));

/// 줄 [row]의 역명판 띠.
Finder _strip(Finder row) => find.descendant(of: row, matching: find.byWidgetPredicate((w) => w is CustomPaint && w.painter is StationTrackPainter));

StationTrackPainter _painter(WidgetTester tester, Finder row) => tester.widget<CustomPaint>(_strip(row)).painter! as StationTrackPainter;

void main() {
  late RealPack rig;
  setUpAll(() async {
    await loadAppFont();
    if (noPack == null) rig = await RealPack.open();
  });
  tearDownAll(() async {
    if (noPack == null) await rig.close();
  });

  Future<StationApp> open(WidgetTester tester, String node, {double width = 393, AppLocale locale = AppLocale.ko, double scale = 1, Brightness brightness = Brightness.light}) =>
      pumpStationApp(tester, rig, at: '/station/$node', size: Size(width, 4000), locale: locale, scale: scale, brightness: brightness);

  for (final (width, columns, rows) in [(320.0, 4, 3), (375.0, 5, 2), (393.0, 6, 2), (430.0, 6, 2)]) {
    testWidgets('신주쿠의 번호 표: ${width.toInt()}dp에서 $columns칸 × $rows줄이고, 줄의 양 끝이 좌우 여백에 닿는다', skip: noPack != null, (tester) async {
      final app = await open(tester, 'n_shinjuku', width: width);
      final marks = _in(StationNumberGrid, find.byType(StationNumberMark));
      final spots = [for (var i = 0; i < marks.evaluate().length; i++) tester.getTopLeft(marks.at(i))];
      final lines = <double, List<double>>{};
      for (final (i, spot) in spots.indexed) {
        (lines[tester.getCenter(marks.at(i)).dy.roundToDouble()] ??= []).add(spot.dx);
      }
      expect(lines, hasLength(rows));
      expect(lines.values.first, hasLength(columns));
      // 덜 찬 마지막 줄도 윗줄과 같은 칸에 선다
      for (final line in lines.values) {
        for (final (i, x) in line.indexed) {
          expect(x, moreOrLessEquals(lines.values.first[i], epsilon: 0.01));
        }
      }
      expect(lines.values.first.first, _gutter);
      final cells = _in(StationNumberGrid, find.byWidgetPredicate((w) => w is SizedBox && w.child is Align));
      expect(tester.getRect(cells.at(columns - 1)).right, moreOrLessEquals(width - _gutter, epsilon: 0.01));
      expect({for (final mark in tester.widgetList<StationNumberMark>(marks)) mark.size}, {NumberSize.headerGrid});
      await app.close();
    });
  }

  testWidgets('번호가 한 줄에 들면 큰 기호로 왼쪽부터 적는다', skip: noPack != null, (tester) async {
    final app = await open(tester, 'n_asano');
    final marks = _in(StationNumberGrid, find.byType(StationNumberMark));
    expect(tester.widget<StationNumberMark>(marks.first).size, NumberSize.header);
    expect(tester.getTopLeft(marks.first).dx, _gutter);
    await app.close();
  });

  // 텐노지의 다섯은 작은 번호로 한 줄에 들고, 교토의 여섯은 그래도 넘쳐 전처럼 표다
  for (final (node, rows) in [('n_tennoji', 1), ('n_kyoto', 2)]) {
    testWidgets('큰 번호로 넘치면 작은 번호 한 줄을 먼저 본다: $node는 340dp에서 $rows줄', skip: noPack != null, (tester) async {
      final app = await open(tester, node, width: 340 + _gutter * 2);
      final marks = _in(StationNumberGrid, find.byType(StationNumberMark));
      final rects = [for (var i = 0; i < marks.evaluate().length; i++) tester.getRect(marks.at(i))];
      expect(rects, hasLength(rows == 1 ? 5 : 6));
      expect({for (final mark in tester.widgetList<StationNumberMark>(marks)) mark.size}, {NumberSize.headerGrid});
      expect({for (final rect in rects) rect.center.dy.roundToDouble()}, hasLength(rows));
      if (rows == 1) {
        // 칸 폭을 맞추지 않고 사이는 10이다
        for (var i = 1; i < rects.length; i++) {
          expect(rects[i].left - rects[i - 1].right, moreOrLessEquals(10, epsilon: 0.01));
        }
        expect(rects.first.left, _gutter);
        expect(rects.last.right, lessThanOrEqualTo(340 + _gutter));
      }
      expect(tester.takeException(), isNull);
      await app.close();
    });
  }

  testWidgets('머리글 둘째 줄: 읽기는 한자 뒤 괄호에 적고, 가나뿐인 이름에는 적지 않는다', skip: noPack != null, (tester) async {
    final app = await open(tester, 'n_shinjuku');
    expect(_in(StationHeader, findShown('新宿 (しんじゅく)')), findsOneWidget);
    expect(_in(StationHeader, findShown('Shinjuku')), findsOneWidget);
    final spans = <(String, double?, FontWeight?)>[];
    tester.widget<Text>(findShown('新宿 (しんじゅく)')).textSpan!.visitChildren((span) {
      if (span is TextSpan && span.text != null) spans.add((span.text!, span.style?.fontSize, span.style?.fontWeight));
      return true;
    });
    expect(spans, [('新宿', 16.0, FontWeight.w500), (' (しんじゅく)', 13.0, FontWeight.w400)]);
    for (final (node, name) in [
      ('n_sapporo_sapporo_city', 'さっぽろ'),
      ('n_susukino_sapporo_city', 'すすきの'),
      ('n_namba_osaka_metro', 'なんば'),
      ('n_tomamu', 'トマム'),
    ]) {
      app.router.go('/station/$node');
      await app.settle();
      expect(_in(StationHeader, findShown(name)), findsOneWidget, reason: node);
      expect(_in(StationHeader, findShownContaining('(')), findsNothing, reason: node);
    }
    await app.close();
  });

  testWidgets('머리글 둘째 줄: 일본어판은 괄호 없는 읽기, 영어판은 한자와 읽기다', skip: noPack != null, (tester) async {
    var app = await open(tester, 'n_shinjuku', locale: AppLocale.ja);
    expect(_in(StationHeader, findShown('新宿')), findsOneWidget);
    expect(_in(StationHeader, findShown('しんじゅく')), findsOneWidget);
    expect(_in(StationHeader, findShown('Shinjuku')), findsOneWidget);
    app.router.go('/station/n_susukino_sapporo_city');
    await app.settle();
    expect(_in(StationHeader, findShown('すすきの')), findsOneWidget, reason: '이름만 있고 읽기는 되풀이하지 않는다');
    await app.close();

    app = await open(tester, 'n_shinjuku', locale: AppLocale.en);
    expect(_in(StationHeader, findShown('Shinjuku')), findsOneWidget);
    expect(_in(StationHeader, findShown('新宿 (しんじゅく)')), findsOneWidget);
    await app.close();
  });

  for (final (locale, label, pref) in [(AppLocale.ko, '도도부현', '도쿄'), (AppLocale.ja, '都道府県', '東京'), (AppLocale.en, 'Prefecture', 'Tokyo')]) {
    testWidgets('도도부현은 머리글이 아니라 역 정보의 첫 줄이다 (${locale.languageCode})', skip: noPack != null, (tester) async {
      final app = await open(tester, 'n_shinjuku', locale: locale);
      expect(_in(StationHeader, findShownContaining(pref)), findsNothing);
      final title = _in(StationSections, findShown(locale.buildSync().station.info));
      final first = _in(StationSections, findShown(label));
      expect(first, findsOneWidget);
      final below = [
        for (final text in _in(StationSections, find.byType(Text)).evaluate())
          if (tester.getTopLeft(find.byWidget(text.widget)).dy > tester.getBottomLeft(title).dy - 1) tester.getTopLeft(find.byWidget(text.widget)).dy,
      ];
      expect(tester.getTopLeft(first).dy, moreOrLessEquals(below.reduce((a, b) => a < b ? a : b), epsilon: 4));
      expect(_in(StationSections, findShown(pref)), findsOneWidget);
      await app.close();
    });
  }

  testWidgets('역 정보의 운영사가 두 줄로 접히면 첫 줄이 가운뎃점으로 끝나지 않는다', skip: noPack != null, (tester) async {
    for (final locale in AppLocale.values) {
      final app = await open(tester, 'n_shinjuku', locale: locale);
      final row = find.ancestor(of: _in(StationSections, findShown(locale.buildSync().station.operators)), matching: find.byType(Row)).first;
      final p = tester.renderObject<RenderParagraph>(find.descendant(of: find.descendant(of: row, matching: find.byType(NameList)), matching: find.byType(RichText)));
      final lines = spoken(p.text.toPlainText()).split('\n');
      expect(lines.length, greaterThan(1), reason: '$lines');
      for (final line in lines) {
        expect(line, isNot(matches(RegExp(r'(^\s*·|·\s*$)'))), reason: '$lines');
      }
      expect(tester.takeException(), isNull);
      await app.close();
    }
  });

  testWidgets('기호 없는 노선은 노선 색 네모 뒤에 번호를 적는다', skip: noPack != null, (tester) async {
    final app = await open(tester, 'n_shinano_omachi');
    final mark = find.descendant(of: _row('l_oito_line'), matching: find.byType(StationNumberMark)).first;
    final shown = tester.widget<StationNumberMark>(mark);
    expect((shown.number?.text, shown.mark?.code, shown.color != null), ('23', null, true));
    expect(tester.getTopLeft(mark).dx, _gutter);
    expect(tester.getSize(find.descendant(of: mark, matching: find.byType(Container)).first), const Size(22, 22));
    await app.close();
  });

  testWidgets('어느 줄에도 기호와 번호가 없는 역은 첫 칸을 비우지 않고 이름을 왼쪽 여백에 맞춘다', skip: noPack != null, (tester) async {
    final app = await open(tester, 'n_mashike');
    final row = _row('l_rumoi_main_line');
    expect(find.descendant(of: row, matching: find.byType(StationNumberMark)), findsNothing);
    final name = find.descendant(of: row, matching: findShown('루모이 본선'));
    expect(tester.getTopLeft(name).dx, moreOrLessEquals(_gutter, epsilon: 0.5));
    await app.close();
  });

  testWidgets('갈라지는 역: 갈래는 본선 위 18dp로 굽어 올라가고, 갈래의 이름이 위, 본선의 이름이 곧은 선 끝이다', skip: noPack != null, (tester) async {
    final app = await open(tester, 'n_asano');
    final row = _row('l_tsurumi_line');
    final painter = _painter(tester, row);
    expect(painter.track.isForked, isTrue);
    expect(painter.rise, 18);
    final box = tester.getRect(_strip(row));
    final [branch, ...mains] = painter.lines(box.size);
    expect(branch.width, 3);
    expect(mains.map((m) => m.width), everyElement(4));
    final ends = branch.path.computeMetrics().single;
    expect(ends.getTangentForOffset(0)!.position, Offset(box.width / 2, painter.y));
    expect(ends.getTangentForOffset(ends.length)!.position.dy, painter.y - 18);
    for (final main in mains) {
      expect(main.path.getBounds().height, 0, reason: '본선은 곧다');
    }
    // 점은 화면 가운데에 있다
    expect(box.center.dx, moreOrLessEquals(393 / 2, epsilon: 0.01));
    expect(box.width, inInclusiveRange(96, 140));
    // 이웃 역 이름: 갈래(신시바우라)가 위, 본선(안젠)이 아래
    final upper = find.descendant(of: row, matching: findShown('신시바우라')), lower = find.descendant(of: row, matching: findShown('안젠'));
    expect(tester.getCenter(upper).dy, moreOrLessEquals(box.top + painter.y - 18, epsilon: 1));
    expect(tester.getCenter(lower).dy, moreOrLessEquals(box.top + painter.y, epsilon: 1));
    await app.close();
  });

  testWidgets('갈라지지 않는 역의 줄은 높아지지 않는다', skip: noPack != null, (tester) async {
    final app = await open(tester, 'n_hamada');
    final row = _row('l_sanin_main_line');
    final painter = _painter(tester, row);
    expect((painter.track.isForked, painter.rise, painter.y), (false, 0.0, 8.0));
    expect(tester.getSize(_strip(row)), const Size(140, 16));
    await app.close();
  });

  // 가장 긴 두 역 이름의 이웃 역. 이름이 한 줄에 들지 않으면 선이 양쪽에서 똑같이 줄고, 그래도 넘치면 세 줄까지 접는다.
  // 세 줄도 넘는 이름만 끝을 줄인다
  for (final (long, width, scale, locales) in [
    ('n_minamiaso_mizu_no_umareru_sato_hakusui_kogen', 320.0, maxTextScale, [AppLocale.ko, AppLocale.ja]),
    ('n_minamiaso_mizu_no_umareru_sato_hakusui_kogen', 393.0, 1.0, [AppLocale.en]),
    ('n_saidaijicho_okayama_geijutsu_sozo_gekijo_harenowa_mae', 320.0, maxTextScale, [AppLocale.en]),
  ]) {
    for (final locale in locales) {
      testWidgets('긴 이웃 역 이름은 잘리지 않고 접히며 점은 가운데에 남는다: $long (${locale.languageCode})', skip: noPack != null, (tester) async {
        final network = rig.network;
        final next = {
          for (final edge in network.data.edges)
            if (network.attrsOfEdge(edge.id).isNotEmpty)
              if (edge.from == long) edge.to else if (edge.to == long) edge.from,
        }.where(network.isShown).first;
        final app = await open(tester, next, width: width, scale: scale, locale: locale);
        final name = (await tester.runAsync(() => nameOfNode(rig, long, locale)))!;
        final label = width > 320 || locale != AppLocale.en ? findShown(name) : findShownWhere((shown) => shown.endsWith('…') && shown.startsWith(name.substring(0, 20)));
        expect(label, findsWidgets);
        final paragraph = tester.renderObject<RenderParagraph>(find.descendant(of: label.first, matching: find.byType(RichText)));
        expect(paragraph.didExceedMaxLines, isFalse);
        final strips = find.byWidgetPredicate((w) => w is CustomPaint && w.painter is StationTrackPainter);
        for (var i = 0; i < strips.evaluate().length; i++) {
          final box = tester.getRect(strips.at(i));
          expect(box.center.dx, moreOrLessEquals(width / 2, epsilon: 0.01));
          expect(box.width, greaterThanOrEqualTo(71.99));
        }
        expect(tester.getRect(strips.first).width, lessThan(112), reason: '이름이 길어 선이 줄었다');
        // 이름과 점의 높이가 맞는다
        final painter = tester.widget<CustomPaint>(strips.first).painter! as StationTrackPainter;
        expect(tester.getCenter(label.first).dy, moreOrLessEquals(tester.getRect(strips.first).top + painter.y, epsilon: 1));
        expect(tester.takeException(), isNull);
        await app.close();
      });
    }
  }
}
