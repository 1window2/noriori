import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/record/ui/emblem_art.dart';
import 'package:noriori/features/record/ui/line_mark.dart';
import 'package:noriori/features/record/ui/station_number_mark.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart' show PackReader;

import 'real_pack_rig.dart';
import 'whole_words.dart';

// 역 번호 표시의 네 꼴 (DESIGN §8.4). 기호 그림은 앱에 실린 것과 실제 판의 표를 쓴다.

StationNumber _number(String text, {String? lead, String? symbol, required String body, String line = 'l'}) =>
    StationNumber(node: 'n', lineId: line, text: text, lead: lead, symbol: symbol, body: body, ord: int.tryParse(body) ?? 0, period: NetPeriod.always);

const _plain = RouteMark(owner: 'l', code: 'JY');

Future<void> _pump(WidgetTester tester, Widget child, {double scale = 1, bool bold = false, Brightness brightness = Brightness.light}) async {
  await tester.runAsync(EmblemArts.instance.load);
  await tester.pumpWidget(TranslationProvider(
    child: MaterialApp(
      key: UniqueKey(),
      theme: appTheme(brightness),
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale), boldText: bold),
        child: Material(child: Center(child: child)),
      ),
    ),
  ));
  expect(tester.takeException(), isNull);
}

List<String> _texts(WidgetTester tester) => [
      for (final text in tester.widgetList<Text>(find.descendant(of: find.byType(StationNumberMark), matching: find.byType(Text))))
        if (find.ancestor(of: find.byWidget(text), matching: find.byType(LineMark)).evaluate().isEmpty) text.data!,
    ];

/// 노선 색 네모.
Finder get _tile => find.descendant(of: find.byType(StationNumberMark), matching: find.byType(Container)).first;

/// 오늘 쓰는 노선·운행 계통의 기호 전부.
Future<List<RouteMark>> _marks(RealPack rig) async {
  final table = await PackReader(rig.session.db).routeMarks();
  const day = '2026-12-21';
  return [
    for (final id in rig.network.data.lineOrder) ?table.line(id, day: day),
    for (final service in rig.network.data.services) ?table.service(service.id, day: day),
  ];
}

void main() {
  setUpAll(loadAppFont);

  testWidgets('A 이은 꼴: 기호 뒤에 숫자만 적고 숫자는 기호 높이의 5/6이다', (tester) async {
    await _pump(tester, StationNumberMark(number: _number('JY17', symbol: 'JY', body: '17'), mark: _plain, color: 0x80C241, size: NumberSize.header));
    expect(find.byType(LineMark), findsOneWidget);
    expect(_texts(tester), ['17']);
    expect(tester.widget<Text>(find.text('17')).style!.fontSize, closeTo(24 * 5 / 6, 0.01));
  });

  testWidgets('A JR西日本: 기호가 맨 왼쪽이고 그 뒤에 작고 흐린 JR-와 굵은 A47을 붙인다', (tester) async {
    await _pump(tester, StationNumberMark(number: _number('JR-A47', lead: 'JR', symbol: 'A', body: '47'), mark: const RouteMark(owner: 'l', code: 'A'), color: 0x0072BC, label: '비와코선, 역 번호 JR-A47'));
    expect(_texts(tester), ['JR-', 'A47']);
    final tokens = tester.element(find.text('JR-')).tokens;
    final lead = tester.widget<Text>(find.text('JR-')).style!, code = tester.widget<Text>(find.text('A47')).style!;
    expect((lead.fontSize, lead.fontWeight, lead.color), (22 * 0.50, FontWeight.w700, tokens.textMuted));
    expect((code.fontSize, code.fontWeight, code.color), (22 * 0.76, FontWeight.w700, tokens.text));
    expect(lead.letterSpacing, lessThan(0));
    expect(code.letterSpacing, lessThan(0));
    final (whole, mark) = (tester.getRect(find.byType(StationNumberMark)), tester.getRect(find.byType(LineMark)));
    expect(mark.left, closeTo(whole.left, 0.01), reason: '번호가 없는 노선의 기호와 같은 세로줄이다');
    expect(tester.getRect(find.text('JR-')).left, greaterThan(mark.right));
    expect(tester.getRect(find.text('A47')).left, closeTo(tester.getRect(find.text('JR-')).right, 0.01));
    expect(find.bySemanticsLabel('비와코선, 역 번호 JR-A47'), findsOneWidget);
  });

  testWidgets('JR-가 붙는 번호만 넓어진다', (tester) async {
    await _pump(tester, const SizedBox());
    final context = tester.element(find.byType(SizedBox).last);
    double width(StationNumber number, String code) => StationNumberMark.widthOf(context, number: number, mark: RouteMark(owner: 'l', code: code));
    expect(width(_number('B01', symbol: 'B', body: '01'), 'B'), lessThanOrEqualTo(64));
    expect(width(_number('JR-A31', lead: 'JR', symbol: 'A', body: '31'), 'A'), inInclusiveRange(66, 84));
  });

  testWidgets('B 색 네모: 기호와 맞지 않는 번호는 기호와 같은 크기의 네모 뒤에 회사가 적는 글자 그대로다', (tester) async {
    await _pump(tester, StationNumberMark(number: _number('12', body: '12'), color: 0x00A650));
    expect(find.byType(LineMark), findsNothing);
    expect(_texts(tester), ['12']);
    final tile = tester.getRect(_tile);
    expect(tile.size, const Size(22, 22));
    expect(tester.getTopLeft(find.text('12')).dx - tile.right, closeTo(22 * 0.2, 0.01));
  });

  testWidgets('C 기호만: 번호 자리를 줄표로 채우지 않는다', (tester) async {
    await _pump(tester, const StationNumberMark(mark: _plain, color: 0x80C241));
    expect(find.byType(LineMark), findsOneWidget);
    expect(_texts(tester), isEmpty);
  });

  testWidgets('C 기호도 번호도 없으면 노선 색으로 채운 네모다. 바탕에 묻히는 색만 테두리를 두르고, 어두운 화면에서는 기호처럼 흰 띠를 두른다', (tester) async {
    Future<BoxDecoration> tile(int? color, Brightness brightness) async {
      await _pump(tester, StationNumberMark(color: color), brightness: brightness);
      expect(find.byType(LineMark), findsNothing);
      expect(tester.getSize(find.byType(StationNumberMark)), const Size(22, 22));
      return tester.widget<Container>(_tile).decoration! as BoxDecoration;
    }

    final teal = await tile(0x006B54, Brightness.light);
    expect((teal.color, teal.borderRadius, teal.border, teal.boxShadow), (const Color(0xFF006B54), BorderRadius.circular(2.2), null, null));
    final yellow = await tile(0xFFF200, Brightness.light);
    expect((yellow.border! as Border).top.width, 1);
    final dark = await tile(0x006B54, Brightness.dark);
    expect((dark.border, dark.boxShadow!.single.color, dark.boxShadow!.single.spreadRadius), (null, Colors.white, 11 * emblemRim));
    final bare = await tile(null, Brightness.light);
    expect(bare.color, routeNeutral(tester.element(find.byType(StationNumberMark)), 0), reason: '색도 모르면 회색이다');
  });

  testWidgets('D 옛 번호: 기호 그림 없이 흐린 글자이고 높이는 기호보다 4 낮다', (tester) async {
    await _pump(tester, StationNumberMark(number: _number('N69', symbol: 'N', body: '69'), mark: _plain, color: 0x80C241, former: true, until: '~2022'));
    expect(find.byType(LineMark), findsNothing);
    expect(_texts(tester), ['N69', '~2022']);
    final style = tester.widget<Text>(find.text('N69')).style!;
    final context = tester.element(find.text('N69'));
    expect((style.fontSize, style.fontWeight, style.color), (14, FontWeight.w500, context.tokens.textMuted));
    expect(tester.getSize(find.ancestor(of: find.text('N69'), matching: find.byType(Container)).first).height, 18);
  });

  testWidgets('화면 읽기는 한 덩이다', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, StationNumberMark(number: _number('JY17', symbol: 'JY', body: '17'), mark: _plain, color: 0x80C241, label: '야마노테선, 역 번호 JY17'));
    expect(find.bySemanticsLabel('야마노테선, 역 번호 JY17'), findsOneWidget);
    expect(find.bySemanticsLabel('17'), findsNothing);
    handle.dispose();
  });

  testWidgets('어느 꼴이든 잰 폭이 그린 폭과 같다', (tester) async {
    final marks = [
      StationNumberMark(number: _number('JY17', symbol: 'JY', body: '17'), mark: _plain, color: 1),
      StationNumberMark(number: _number('JR-A47', lead: 'JR', symbol: 'A', body: '47'), mark: const RouteMark(owner: 'l', code: 'A'), color: 1),
      StationNumberMark(number: _number('12', body: '12'), color: 1),
      const StationNumberMark(mark: _plain, color: 1),
      const StationNumberMark(color: 1),
      StationNumberMark(number: _number('N69', symbol: 'N', body: '69'), former: true),
    ];
    for (final (scale, bold) in [(0.85, false), (0.94, false), (1.0, false), (maxTextScale, false), (1.0, true), (maxTextScale, true)]) {
      for (final mark in marks) {
        await _pump(tester, mark, scale: scale, bold: bold);
        final context = tester.element(find.byType(StationNumberMark));
        final width = StationNumberMark.widthOf(context, number: mark.number, mark: mark.mark, former: mark.former, size: mark.size);
        expect(tester.getSize(find.byType(StationNumberMark)).width, inInclusiveRange(width - 2.1, width + 0.1), reason: '${mark.number?.text} × $scale $bold');
      }
    }
  });

  group('실제 판', skip: noPack, () {
    late RealPack rig;
    setUpAll(() async => rig = await RealPack.open());
    tearDownAll(() => rig.close());

    testWidgets('견본 번호가 든 기호(메이테츠): 번호와 이을 때는 00이 없는 그림이고, 그 그림이 앱에 다 있다', (tester) async {
      await tester.runAsync(EmblemArts.instance.load);
      final marks = (await tester.runAsync(() => _marks(rig)))!;
      final sampled = [for (final mark in marks) if (mark.emblem?.combineVector != null) mark];
      expect({for (final mark in sampled) mark.code}, containsAll(['NH', 'TB', 'MU']));
      for (final mark in sampled) {
        final emblem = mark.emblem!;
        final shown = StationNumberMark.numbered(emblem);
        expect(shown, isNotNull, reason: mark.owner);
        expect(shown!.vector, emblem.combineVector, reason: mark.owner);
        expect(shown.vector, isNot(emblem.vector), reason: mark.owner);
        expect(EmblemArts.instance[shown.vector], isNotNull, reason: mark.owner);
        await _pump(tester, StationNumberMark(number: _number('${mark.code}36', symbol: mark.code, body: '36'), mark: mark, color: 0xD7193F));
        expect(tester.widget<LineMark>(find.byType(LineMark)).emblem!.vector, emblem.combineVector, reason: mark.owner);
        // 번호 없이 기호만 다는 자리(C)도 00이 없는 그림이다. TB 00은 역 번호 TB00으로 읽힌다
        await _pump(tester, StationNumberMark(mark: mark, color: 0xD7193F));
        expect(tester.widget<LineMark>(find.byType(LineMark)).emblem!.vector, emblem.combineVector, reason: mark.owner);
      }
    });

    testWidgets('글자를 작게 쓰는 설정: 번호의 꼴이 기본 크기와 같다', (tester) async {
      await tester.runAsync(EmblemArts.instance.load);
      final marks = [for (final mark in (await tester.runAsync(() => _marks(rig)))!) if (mark.emblem != null) mark];
      expect(marks, isNotEmpty);
      Future<List<NumberForm>> forms(double scale) async {
        await _pump(tester, const SizedBox(), scale: scale);
        final context = tester.element(find.byType(SizedBox).last);
        return [
          for (final size in const [NumberSize.header, NumberSize.row, NumberSize.headerGrid, NumberSize.transfer])
            for (final mark in marks) StationNumberMark.formOf(context, number: _number('${mark.code}01', symbol: mark.code, body: '01'), mark: mark, size: size),
        ];
      }

      final usual = await forms(1);
      expect(usual, contains(NumberForm.combined));
      for (final scale in const [0.85, 0.94]) {
        expect(await forms(scale), usual, reason: '$scale');
      }
    });

    testWidgets('번호 칸 없는 짝이 앱에 없으면 00이 든 그림으로 내려가지 않고 색 네모로 적는다', (tester) async {
      await tester.runAsync(EmblemArts.instance.load);
      final marks = (await tester.runAsync(() => _marks(rig)))!;
      final emblem = marks.firstWhere((mark) => mark.code == 'NH' && mark.emblem?.combineVector != null).emblem!;
      final gone = LineEmblem(id: emblem.id, show: emblem.show, vector: emblem.vector, combineVector: '${emblem.combineVector}_none', aspect: emblem.aspect, minSize: emblem.minSize);
      expect(StationNumberMark.numbered(gone), isNull);
      expect(StationNumberMark.unnumbered(gone), isNull);
      await _pump(tester, StationNumberMark(number: _number('NH36', symbol: 'NH', body: '36'), mark: RouteMark(owner: 'l', code: 'NH', emblem: gone), color: 0xD7193F));
      expect(find.byType(LineMark), findsNothing);
      expect(_texts(tester), ['NH36']);
      // 기호만 다는 자리는 글자 배지로 내려간다
      await _pump(tester, StationNumberMark(mark: RouteMark(owner: 'l', code: 'NH', emblem: gone), color: 0xD7193F));
      expect(tester.widget<LineMark>(find.byType(LineMark)).emblem, isNull);
      expect(find.text('NH'), findsOneWidget);
    });
  });

  testWidgets('0폭·1화소 미만에서도 던지지 않는다', (tester) async {
    await _pump(tester, SizedBox(width: 0, height: 0, child: OverflowBox(maxWidth: 200, maxHeight: 50, child: StationNumberMark(number: _number('N69', body: '69'), former: true))));
    final seen = <String>[];
    final print = debugPrint;
    debugPrint = (text, {wrapWidth}) => seen.add(text ?? '');
    addTearDown(() => debugPrint = print);
    final image = await tester.runAsync(() => EmblemPhotos.instance.load('assets/emblems/official/none.png', 0, (x: 1, y: 1, radius: 1)));
    debugPrint = print;
    expect(image, isNull);
    expect(seen.single, contains('pixels'), reason: '파일을 읽기 전에 거른다');
  });
}
