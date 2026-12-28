import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/theme/tokens.dart';
import 'package:noriori/features/record/ui/emblem_art.dart';
import 'package:noriori/features/record/ui/journey_detail.dart';
import 'package:noriori/features/record/ui/line_mark.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';

import 'shown_text.dart';

/// 노선 기호 그림 (docs/research/v1.1.0-line-emblems.md). 파일·비율은 모두 자료(data/overrides/emblems.json)에서 읽는다.
/// 그림을 바꿔 끼워도 이 시험은 고치지 않는다.
void main() {
  List<Map<String, dynamic>> read(String file) =>
      ((jsonDecode(File('../../data/overrides/$file').readAsStringSync()) as Map<String, dynamic>)['rows'] as List).cast();
  final policy = {for (final r in read('badge_policy.json')) r['operator']: r};

  /// 꼴이 여럿인 기호는 고른 꼴(운영사 방침 > 행)의 칸을 덮는다 (tools/emblems.py chosen)
  Map<String, dynamic> chosen(Map<String, dynamic> r) {
    final variants = {for (final v in (r['variants'] as List? ?? const []).cast<Map<String, dynamic>>()) v['name']: v};
    if (variants.isEmpty) return r;
    return {...r, ...?(variants[policy[r['operator']]?['variant']] ?? variants[r['variant']])};
  }

  final data = {for (final r in read('emblems.json')) r['id'] as String: chosen(r)};

  /// 앱에 싣는 벡터가 있는 기호: 쓰는 곳이 있고 공통 배지가 아닌 것
  final drawn = [for (final r in data.values) if (r['uses'] != null && r['show'] != 'common_badge') r];
  String? combineOf(Map<String, dynamic> r) => (r['variants'] as List? ?? const [])
      .cast<Map<String, dynamic>>()
      .where((v) => v['name'] == r['combine'])
      .firstOrNull?['vector'] as String?;
  final widest = drawn.reduce((a, b) => (a['aspect'] as num) >= (b['aspect'] as num) ? a : b)['id'] as String;

  LineEmblem of(String id, {EmblemShow? show, String? official, String? vector, double clear = 0, double rim = 0, double? min}) {
    final r = data[id]!;
    return LineEmblem(
      id: id,
      show: show ?? EmblemShow.parse(r['show'] as String),
      official: official ?? (r['official'] as Map<String, dynamic>?)?['file'] as String?,
      vector: vector ?? r['vector'] as String?,
      aspect: (r['aspect'] as num).toDouble(),
      circle: switch ((r['official'] as Map<String, dynamic>?)?['circle']) {
        [final num x, final num y, final num radius] => (x: x.toDouble(), y: y.toDouble(), radius: radius.toDouble()),
        _ => null,
      },
      rim: rim,
      clear: clear,
      minSize: min ?? (r['min_dp'] as num?)?.toDouble() ?? 16,
    );
  }

  final metro = of('tokyo_metro_G', clear: 0.3, rim: 0.054);

  Future<void> load(WidgetTester tester) => tester.runAsync(EmblemArts.instance.load);

  Finder photo() => find.byType(RawImage);

  Future<GlobalKey> pump(WidgetTester tester, Widget mark, {Brightness brightness = Brightness.light, double scale = 1, double opacity = 1}) async {
    final key = GlobalKey();
    await load(tester);
    await tester.pumpWidget(MaterialApp(
      key: UniqueKey(),
      theme: appTheme(brightness),
      builder: (context, child) =>
          MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
      home: Builder(
        builder: (context) => Material(
          color: context.tokens.paper,
          child: Center(
            child: RepaintBoundary(
              key: key,
              child: ColoredBox(
                color: context.tokens.paper,
                child: Padding(padding: const EdgeInsets.all(4), child: Opacity(opacity: opacity, child: mark)),
              ),
            ),
          ),
        ),
      ),
    ));
    // 운영사 파일은 읽어서 오린 다음에 보인다
    for (var i = 0; i < 60 && tester.widgetList<RawImage>(photo()).any((w) => w.image == null); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    return key;
  }

  Future<Uint8List> pixels(WidgetTester tester, GlobalKey key) async => (await tester.runAsync(() async {
        final image = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 3);
        return (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!.buffer.asUint8List();
      }))!;

  Finder art() => find.byWidgetPredicate((w) => w is CustomPaint && '${w.painter.runtimeType}' == '_EmblemPainter');

  testWidgets('화면에 쓰는 벡터는 모두 묶음에 있고 비율이 같다', (tester) async {
    await load(tester);
    expect(drawn.length, greaterThan(200));
    for (final r in drawn) {
      final art = EmblemArts.instance[r['vector'] as String];
      expect(art, isNotNull, reason: '${r['id']}');
      if (r['show'] == 'vector') expect(art!.aspect, closeTo(r['aspect'] as num, 0.005), reason: '${r['id']}');
    }
    // 견본 번호가 든 꼴은 역 번호와 이어 그릴 꼴(combine)도 싣는다
    for (final r in drawn) {
      final combine = combineOf(r);
      if (combine == null) continue;
      expect(EmblemArts.instance[combine]?.aspect, closeTo(r['aspect'] as num, 0.02), reason: '${r['id']}');
    }
    expect(drawn.where((r) => r['layout'] == 'sample_00').every((r) => combineOf(r) != null), isTrue);
    expect(EmblemArts.instance.names.toSet(), {for (final r in drawn) ...[r['vector'], ?combineOf(r)]}, reason: '쓰지 않는 그림은 앱에 싣지 않는다');
  });

  testWidgets('차례: 운영사 파일 → 벡터 → 공통 글자 배지', (tester) async {
    await pump(tester, LineMark(code: 'G', emblem: metro, color: 0xFF9500));
    // 운영사 파일은 실려 있을 때만 보인다. 없으면 같은 기호의 벡터다
    final supplied = metro.official != null;
    expect(photo(), supplied ? findsOneWidget : findsNothing);
    expect(art(), supplied ? findsNothing : findsOneWidget);
    expect(find.text('G'), findsNothing);

    await pump(tester, LineMark(code: 'JY', emblem: of('jr_east_JY', show: EmblemShow.vector), color: 0x80C241));
    expect(art(), findsOneWidget);
    expect(find.text('JY'), findsNothing);

    await pump(tester, LineMark(code: 'JY', emblem: of('jr_east_JY', show: EmblemShow.common), color: 0x80C241));
    expect(art(), findsNothing);
    expect(find.text('JY'), findsOneWidget);
  });

  testWidgets('앱에 없는 그림이면 다음 갈래로 내려간다', (tester) async {
    await pump(tester, LineMark(code: 'G', emblem: of('tokyo_metro_G', show: EmblemShow.official, official: 'o_x/none.jpg'), color: 0xFF9500));
    expect(art(), findsOneWidget, reason: '운영사 파일이 없으면 벡터');
    await pump(tester, LineMark(code: 'JY', emblem: of('jr_east_JY', show: EmblemShow.vector, vector: 'o_x/none'), color: 0x80C241));
    expect(find.text('JY'), findsOneWidget, reason: '벡터가 없으면 글자 배지');
  });

  /// [paint]를 [w]×[h] 화소의 빈 판에 그린 화소(RGBA).
  Future<Uint8List> raster(WidgetTester tester, int w, int h, void Function(Canvas canvas) paint) async => (await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        paint(Canvas(recorder));
        final image = await recorder.endRecording().toImage(w, h);
        return (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!.buffer.asUint8List();
      }))!;

  testWidgets('윤곽 밖은 비어 있다: 저장소의 모든 벡터에서 흰색이 바깥과 맞닿지 않는다(출처 edge가 있는 기호만 예외)', (tester) async {
    final file = File('${Directory.systemTemp.createTempSync('emblems').path}/all.bin');
    addTearDown(() => file.parent.deleteSync(recursive: true));
    final made = Process.runSync('python3', ['-I', '../../tools/emblems.py', '--all', file.path]);
    expect(made.exitCode, 0, reason: '${made.stdout}${made.stderr}');
    final all = EmblemArts.of(file.readAsBytesSync());
    // 벡터 이름 → 흰 바깥의 출처가 있는가
    final edge = <String>{
      for (final r in read('emblems.json'))
        if (r['edge'] != null)
          for (final v in [r['vector'], r['numbered'], for (final x in (r['variants'] as List? ?? const [])) (x as Map)['vector']]) ?(v as String?),
    };
    const h = 96, rim = 2;
    final bad = <String>[], hollow = <String>[];
    for (final name in all.names) {
      final art = all[name]!;
      // 둘레를 두고 그려 윤곽이 그림의 끝에 닿아도 바깥이 있다
      final w = (h * art.aspect).round() + 2 * rim, tall = h + 2 * rim;
      final px = await raster(tester, w, tall, (canvas) {
        canvas.translate(rim.toDouble(), rim.toDouble());
        art.paint(canvas, Size(h * art.aspect, h.toDouble()));
      });
      final outside = Uint8List(w * tall);
      final next = [0];
      while (next.isNotEmpty) {
        final p = next.removeLast();
        if (outside[p] == 1 || px[p * 4 + 3] >= 128) continue;
        outside[p] = 1;
        final x = p % w;
        if (x > 0) next.add(p - 1);
        if (x < w - 1) next.add(p + 1);
        if (p >= w) next.add(p - w);
        if (p < w * (tall - 1)) next.add(p + w);
      }
      // 틀 안의 빈자리는 원본의 색 그대로 칠해져 있다(바탕이 비치지 않는다). 번진 가장자리만 반투명하다
      var holes = 0;
      for (var p = 0; p < outside.length; p++) {
        if (outside[p] == 0 && px[p * 4 + 3] < 128) holes++;
      }
      if (holes > 0) hollow.add('$name $holes');
      var touching = 0, light = 0;
      for (var y = rim; y < tall - rim; y++) {
        for (var x = rim; x < w - rim; x++) {
          final p = y * w + x;
          if (outside[p] == 1) continue;
          for (final (dx, dy) in const [(1, 0), (-1, 0), (0, 1), (0, -1)]) {
            if (outside[p + dx + dy * w] == 0) continue;
            // 번진 가장자리 화소가 아니라 한 칸 안쪽의 색
            final q = (p - dx - dy * w) * 4;
            if (px[q + 3] < 200) continue;
            touching++;
            if (px[q] > 225 && px[q + 1] > 225 && px[q + 2] > 225) light++;
          }
        }
      }
      if (light > touching * 0.03 && !edge.contains(name)) bad.add('$name ${(light * 100 / touching).round()}%');
    }
    expect(all.names.length, greaterThan(600));
    expect(bad, isEmpty);
    expect(hollow, isEmpty, reason: '틀 안이 뚫림');
  });

  testWidgets('겹친 윤곽은 nonzero로 칠한다: 만든 그림이 SVG와 같고, evenodd면 달라진다', (tester) async {
    await load(tester);
    const h = 120;
    ui.Path pathOf(String d, PathFillType rule) {
      final path = ui.Path()..fillType = rule;
      for (final m in RegExp('([MLCZ])([^MLCZ]*)').allMatches(d)) {
        final v = [for (final n in RegExp(r'-?[\d.]+').allMatches(m[2]!)) double.parse(n[0]!)];
        switch (m[1]) {
          case 'M':
            path.moveTo(v[0], v[1]);
            for (var i = 2; i < v.length; i += 2) {
              path.lineTo(v[i], v[i + 1]);
            }
          case 'L':
            for (var i = 0; i < v.length; i += 2) {
              path.lineTo(v[i], v[i + 1]);
            }
          case 'C':
            for (var i = 0; i < v.length; i += 6) {
              path.cubicTo(v[i], v[i + 1], v[i + 2], v[i + 3], v[i + 4], v[i + 5]);
            }
          default:
            path.close();
        }
      }
      return path;
    }

    // 획을 겹쳐 그린 기호: 能勢電鉄 N, 長崎 1·3의 한자 줄
    for (final id in const ['nose_NS', 'nagasaki_1', 'nagasaki_3']) {
      final name = data[id]!['vector'] as String;
      final svg = File('assets/emblems/vector/$name.svg').readAsStringSync();
      expect(svg.contains('evenodd'), isFalse);
      final height = double.parse(RegExp('viewBox="[^"]* ([\\d.]+)"').firstMatch(svg)![1]!);
      final art = EmblemArts.instance[name]!;
      final w = (h * art.aspect).round();
      Future<Uint8List> direct(PathFillType rule) => raster(tester, w, h, (canvas) {
            canvas.scale(h / height);
            for (final m in RegExp('<path fill="#([0-9A-Fa-f]{6})" d="([^"]*)"').allMatches(svg)) {
              canvas.drawPath(pathOf(m[2]!, rule), Paint()..color = Color(0xFF000000 | int.parse(m[1]!, radix: 16)));
            }
          });
      final own = await raster(tester, w, h, (canvas) => art.paint(canvas, Size(h * art.aspect, h.toDouble())));
      int apart(Uint8List other) {
        var n = 0;
        for (var i = 0; i < own.length; i += 4) {
          if ([0, 1, 2].any((k) => (own[i + k] - other[i + k]).abs() > 96)) n++;
        }
        return n;
      }

      expect(apart(await direct(PathFillType.nonZero)), lessThan(10), reason: name);
      expect(apart(await direct(PathFillType.evenOdd)), greaterThan(20), reason: '$name: 겹친 자리가 있어야 뜻이 있다');
    }
  });

  testWidgets('JR北海道 S의 고리는 주황이다', (tester) async {
    await load(tester);
    final art = EmblemArts.instance[data['jr_hokkaido_S']!['vector'] as String]!;
    final px = await raster(tester, 100, 100, (canvas) => art.paint(canvas, const Size(100, 100)));
    final c = [for (var i = 0; i < 3; i++) px[(50 * 100 + 4) * 4 + i]];
    final hue = HSVColor.fromColor(Color.fromARGB(255, c[0], c[1], c[2])).hue;
    expect(hue, inInclusiveRange(18, 45), reason: '$c');
  });

  testWidgets('운영사 파일: 원 밖은 완전히 투명하고, 가장자리에 밝은 테가 없고, 고리의 굵기가 그대로다', (tester) async {
    final metros = [for (final r in data.values) if (r['show'] == 'official') of(r['id'] as String)];
    if (metros.isEmpty) return markTestSkipped('앱에 실은 운영사 파일이 없다');
    // 앞 시험의 화면이 이미 만든 그림은 그대로 쓴다(그 시험의 시계에 묶인 Future를 기다리지 않게)
    Future<ui.Image?> clip(String asset, int side, LineEmblem emblem) async =>
        EmblemPhotos.instance.ready(asset, side, emblem.circle!, emblem.rim) ?? await EmblemPhotos.instance.load(asset, side, emblem.circle!, emblem.rim);
    for (final emblem in metros) {
      final asset = 'assets/emblems/official/${emblem.official}';
      final whole = (await tester.runAsync(() => clip(asset, 594, emblem)))!;
      final big = (await tester.runAsync(() async => (await whole.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!.buffer.asUint8List()))!;
      List<int> at(Uint8List px, int side, double x, double y) => px.sublist((y.floor() * side + x.floor()) * 4, (y.floor() * side + x.floor()) * 4 + 4);
      final ring = at(big, 594, 297, 30);
      final wrong = <String>[];
      for (final side in [18, 22, 36, 43, 54, 65]) {
        final image = (await tester.runAsync(() => clip(asset, side, emblem)))!;
        // 가운데 세로줄이 위 끝부터 아래 끝까지 덮인다: 오린 만큼(반지름의 0.5%)만 줄어 고리가 얇아지지 않는다
        final own = (await tester.runAsync(() async => (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!.buffer.asUint8List()))!;
        final tall = [for (var y = 0; y < side; y++) at(own, side, side / 2, y.toDouble())[3] / 255].fold(0.0, (a, b) => a + b);
        expect(tall, greaterThan(side - 0.4), reason: '${emblem.id} $side');
        for (final ground in const [Color(0xFFFF00FF), Color(0xFF12151A)]) {
          final px = await raster(tester, side, side, (canvas) => canvas
            ..drawColor(ground, BlendMode.src)
            ..drawImage(image, Offset.zero, Paint()));
          final back = [ground.r, ground.g, ground.b].map((v) => (v * 255).round()).toList();
          for (var y = 0; y < side; y++) {
            for (var x = 0; x < side; x++) {
              final away = (Offset(x + 0.5, y + 0.5) - Offset(side / 2, side / 2)).distance - side / 2;
              final c = at(px, side, x.toDouble(), y.toDouble());
              if (away > 1.5 && (c[0] != back[0] || c[1] != back[1] || c[2] != back[2])) wrong.add('바깥 $side ($x,$y) $c');
              // 가장자리의 화소는 고리와 바탕 사이의 색이다. 더 밝으면 JPG의 흰 바탕이 남은 것
              if (away > -1 && ground.computeLuminance() < 0.1) {
                for (var i = 0; i < 3; i++) {
                  if (c[i] > math.max(ring[i], back[i]) + 12) wrong.add('밝은 테 $side ($x,$y) $c');
                }
              }
            }
          }
        }
      }
      expect(wrong, isEmpty, reason: emblem.id);
    }
  });

  testWidgets('크기가 바뀐 뒤에 늦게 온 앞 크기의 그림은 쓰지 않는다', (tester) async {
    await load(tester);
    // 앱에 실은 운영사 파일이 없어도 돌게 시험용 그림을 준다
    final file = (await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawCircle(const Offset(50, 50), 50, Paint()..color = const Color(0xFFFF0000));
      final image = await recorder.endRecording().toImage(100, 100);
      return (await image.toByteData(format: ui.ImageByteFormat.png))!;
    }))!;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMessageHandler('flutter/assets', (_) async => file);
    addTearDown(() => messenger.setMockMessageHandler('flutter/assets', null));
    const circle = (x: 50.0, y: 50.0, radius: 50.0);
    const emblem = LineEmblem(id: 'late', show: EmblemShow.official, official: 'late.png', vector: null, aspect: 1, circle: circle, rim: 0, clear: 0, minSize: 16);
    final ratio = tester.view.devicePixelRatio;
    Future<void> show(double size) => tester.pumpWidget(MaterialApp(
          theme: appTheme(Brightness.light),
          home: Center(child: LineMark(code: 'H', emblem: emblem, size: size)),
        ));
    // 뒤 크기는 이미 만들어 두어 바로 쓰고, 앞 크기는 그 뒤에 온다
    await tester.runAsync(() => EmblemPhotos.instance.load('assets/emblems/official/late.png', (31 * ratio).round(), circle));
    await show(47);
    await show(31);
    expect(tester.widget<RawImage>(photo()).image!.width, (31 * ratio).round());
    // 화면이 부른 읽기는 시험의 시계에 묶여 있어 기다리지 않고 시계를 돌려 본다
    ui.Image? late() => EmblemPhotos.instance.ready('assets/emblems/official/late.png', (47 * ratio).round(), circle);
    for (var i = 0; i < 100 && late() == null; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump();
    }
    expect(late(), isNotNull);
    await tester.pump();
    expect(tester.widget<RawImage>(photo()).image!.width, (31 * ratio).round());
  });

  testWidgets('둘레 흰 원(rim)은 자료 값으로 켜고, 폭은 고리 반지름의 배수이며 그 밖은 투명하다', (tester) async {
    const side = 200;
    final rim = (policy['o_tokyo_metro']!['rim'] as num).toDouble();
    expect(rim, 0.054, reason: '사용 가이드라인 P10의 폭');
    final emblem = of('tokyo_metro_M', rim: rim);
    if (emblem.official == null) return markTestSkipped('앱에 실은 운영사 파일이 없다');
    final image = (await tester.runAsync(() => EmblemPhotos.instance.load('assets/emblems/official/${emblem.official}', side, emblem.circle!, emblem.rim)))!;
    final px = (await tester.runAsync(() async => (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!.buffer.asUint8List()))!;
    for (var degree = 0; degree < 360; degree += 5) {
      final way = Offset.fromDirection(degree * math.pi / 180);
      List<int> at(double r) {
        final p = const Offset(side / 2, side / 2) + way * r;
        final i = (p.dy.floor() * side + p.dx.floor()) * 4;
        return px.sublist(i, i + 4);
      }

      final ring = side / 2 / (1 + rim);
      expect(at((ring + side / 2) / 2), everyElement(greaterThan(240)), reason: '$degree°: 흰 원');
      expect(at(ring - 4)[1], lessThan(60), reason: '$degree°: 고리의 빨강');
    }
    expect(px[3], 0, reason: '모서리는 투명');
  });

  testWidgets('운영사 파일이 없는 東京メトロ 기호(Mb)와 벡터로 바꾼 기호에도 같은 흰 원을 두르고, 자리는 그대로다', (tester) async {
    for (final emblem in [of('tokyo_metro_Mb', rim: 0.054), of('tokyo_metro_G', show: EmblemShow.vector, rim: 0.054)]) {
      expect(emblem.show, EmblemShow.vector);
      final key = await pump(tester, LineMark(code: 'M', emblem: emblem, size: 60), brightness: Brightness.dark);
      expect(tester.getSize(art()), const Size(60, 60));
      final px = await pixels(tester, key);
      // 둘레 4dp 안의 가운데 줄: 왼쪽 끝 밖 0.8dp가 흰색, 그보다 밖은 바탕
      final width = (68 * 3), row = (4 + 30) * 3;
      List<int> at(double x) => px.sublist((row * width + (x * 3).round()) * 4, (row * width + (x * 3).round()) * 4 + 3);
      expect(at(4 - 0.8), everyElement(greaterThan(240)));
      expect(at(1), everyElement(lessThan(80)));
    }
  });

  testWidgets('어두운 화면의 흰 띠: 모든 기호에 하나의 규칙, 밝은 화면·지침의 값·바깥이 흰 기호는 그대로', (tester) async {
    await load(tester);
    final none = <String>[];
    for (final r in drawn) {
      final emblem = of(r['id'] as String);
      final art = EmblemArts.instance[emblem.vector]!;
      expect(emblemRimOf(emblem, art, Brightness.light), 0, reason: emblem.id);
      if (emblemRimOf(emblem, art, Brightness.dark) == 0) {
        none.add(emblem.id);
        expect(r['edge'], isNotNull, reason: '${emblem.id}: 흰 바깥은 자료에 출처가 있다');
      } else {
        expect(emblemRimOf(emblem, art, Brightness.dark), emblemRim, reason: emblem.id);
      }
      final own = of(r['id'] as String, rim: 0.08);
      for (final brightness in Brightness.values) {
        expect(emblemRimOf(own, art, brightness), 0.08, reason: '${emblem.id}: 지침의 값');
      }
    }
    expect(none, containsAll(['entetsu_ET', 'sotetsu_SO']));
    expect(none.length, lessThan(10));
    expect(policy['o_tokyo_metro']!['rim'], emblemRim, reason: '東京メトロ의 흰 원과 같은 굵기');
  });

  testWidgets('흰 띠는 실제 윤곽을 따라 그림 밖에만 있고, 그 밖은 투명하고, 그림은 그대로다', (tester) async {
    await load(tester);
    // 띠 폭을 재기 좋게 크게 그린다
    const h = 200.0, pad = 20, wide = h * emblemRim / 2;
    for (final r in drawn) {
      final art = EmblemArts.instance[r['vector'] as String]!;
      final size = Size(h * art.aspect, h);
      final w = size.width.ceil() + 2 * pad, tall = h.toInt() + 2 * pad;
      Future<Uint8List> draw({required bool rim}) => raster(tester, w, tall, (canvas) {
            canvas.translate(pad.toDouble(), pad.toDouble());
            if (rim) art.paintRim(canvas, size, emblemRim / 2);
            art.paint(canvas, size);
          });
      final bare = await draw(rim: false), ringed = await draw(rim: true);
      bool solid(int x, int y) => x >= 0 && y >= 0 && x < w && y < tall && bare[(y * w + x) * 4 + 3] >= 128;
      // 뾰족한 모서리의 띠는 대각선으로 더 나간다(40도에서 폭의 3배)
      const reach = wide * 3 + 1.5;
      final bad = <String>[];
      for (var y = 0; y < tall; y++) {
        for (var x = 0; x < w; x++) {
          final i = (y * w + x) * 4;
          if (bare[i + 3] == 255) {
            for (var k = 0; k < 4; k++) {
              if ((bare[i + k] - ringed[i + k]).abs() > 4) bad.add('그림이 바뀜 ($x,$y) ${bare[i + k]} ${ringed[i + k]}');
            }
            continue;
          }
          if (bare[i + 3] > 0) continue;
          final alpha = ringed[i + 3];
          final window = alpha > 0 ? reach.ceil() : wide.ceil();
          var away = double.infinity;
          for (var dy = -window; dy <= window; dy++) {
            for (var dx = -window; dx <= window; dx++) {
              if (solid(x + dx, y + dy)) away = math.min(away, math.sqrt(dx * dx + dy * dy));
            }
          }
          if (away > reach && alpha > 0) bad.add('띠가 멀리 나감 ($x,$y)');
          if (away <= wide - 1.5 && alpha < 200) bad.add('띠가 끊김 ($x,$y)');
          if (alpha == 255 && (ringed[i] < 250 || ringed[i + 1] < 250 || ringed[i + 2] < 250)) bad.add('띠가 희지 않음 ($x,$y)');
        }
      }
      expect(bad, isEmpty, reason: '${r['id']}');
    }
  });

  testWidgets('여러 조각이 맞붙은 둥근 기호의 띠도 매끈한 원이다', (tester) async {
    await load(tester);
    const side = 400, h = 360.0;
    final parts = [for (final r in drawn) if ('${r['vector']}'.startsWith('o_nagoya/')) r];
    expect(parts, isNotEmpty);
    for (final r in parts) {
      final art = EmblemArts.instance[r['vector'] as String]!;
      final px = await raster(tester, side, side, (canvas) {
        canvas.translate(20, 20);
        art.paintRim(canvas, const Size(h, h), emblemRim / 2);
        art.paint(canvas, const Size(h, h));
      });
      final radii = <double>[];
      for (var degree = 0.0; degree < 360; degree += 0.25) {
        final way = Offset.fromDirection(degree * math.pi / 180);
        var far = 199.0;
        while (far > 0) {
          final p = const Offset(side / 2, side / 2) + way * far;
          if (px[(p.dy.floor() * side + p.dx.floor()) * 4 + 3] >= 128) break;
          far -= 0.25;
        }
        radii.add(far);
      }
      expect(radii.reduce(math.max) - radii.reduce(math.min), lessThan(2), reason: '${r['id']}');
    }
  });

  testWidgets('어두운 화면의 흰 띠: 자리는 그대로이고, 밝은 화면에는 없고, 흐리면 함께 흐려진다', (tester) async {
    final mark = LineMark(code: 'P', emblem: of('jr_west_P'), color: 1);
    Future<List<int>> beside(Brightness brightness, {double opacity = 1}) async {
      final key = await pump(tester, mark, brightness: brightness, opacity: opacity);
      final size = tester.getSize(find.byType(LineMark));
      expect(size.height, closeTo(18, 0.01));
      expect(size.width, closeTo(18 * (data['jr_west_P']!['aspect'] as num), 0.01));
      final px = await pixels(tester, key);
      // 둘레 4dp, 화소 3배: 왼쪽 끝 바로 밖의 화소
      final at = ((4 + 9) * 3 * (18 + 8) * 3 + 4 * 3 - 1) * 4;
      return px.sublist(at, at + 3);
    }

    List<int> ground(AppTokens tokens) => [for (final v in [tokens.paper.r, tokens.paper.g, tokens.paper.b]) (v * 255).round()];
    expect(await beside(Brightness.dark), everyElement(greaterThan(240)));
    expect(await beside(Brightness.light), ground(AppTokens.light));
    final faded = await beside(Brightness.dark, opacity: 0.45);
    for (final (i, v) in ground(AppTokens.dark).indexed) {
      expect(faded[i], closeTo(255 * 0.45 + v * 0.55, 8));
    }
  });

  testWidgets('기호 둘레에 판·테·여백을 두지 않는다: 위젯의 네모는 기호 그림의 크기다', (tester) async {
    for (final brightness in Brightness.values) {
      for (final r in drawn) {
        final emblem = of(r['id'] as String, clear: 0.3);
        await pump(tester, LineMark(code: emblem.id, emblem: emblem, color: 0xFF9500), brightness: brightness);
        expect(find.descendant(of: find.byType(LineMark), matching: find.byType(DecoratedBox)), findsNothing, reason: emblem.id);
        expect(find.descendant(of: find.byType(LineMark), matching: find.byType(Padding)), findsNothing, reason: emblem.id);
        final size = tester.getSize(find.byType(LineMark));
        expect(size.width, closeTo(18 * emblem.aspect, 0.01), reason: emblem.id);
        expect(size.height, closeTo(18, 0.01), reason: emblem.id);
      }
    }
  });

  testWidgets('옆 간격: 보통은 자리가 정한 간격, 둘레를 비우라는 기호는 기호 높이의 배수', (tester) async {
    await pump(tester, LineMark(code: 'G', emblem: metro, color: 0xFF9500));
    final context = tester.element(find.byType(LineMark));
    expect(LineMark.gapBeside(context, metro, 4), closeTo(18 * (0.3 + 0.027), 0.01), reason: '흰 원의 바깥부터');
    expect(LineMark.gapBeside(context, metro, 8), 8);
    expect(LineMark.gapBeside(context, of('jr_east_JY'), 4), 4);
    expect(LineMark.gapBeside(context, null, 4), 4);
  });

  testWidgets('흐리게: 기호 전체가 한 장으로 흐려지고 뒤에 판이 없다', (tester) async {
    for (final mark in [
      LineMark(code: 'G', emblem: metro, color: 0xFF9500),
      LineMark(code: 'S', emblem: of('shizutetsu_S', show: EmblemShow.vector), color: 0x231F20),
    ]) {
      final solid = await pixels(tester, await pump(tester, mark, brightness: Brightness.dark));
      final faded = await pixels(tester, await pump(tester, mark, brightness: Brightness.dark, opacity: 0.45));
      final paper = AppTokens.dark.paper;
      final ground = [paper.r, paper.g, paper.b].map((v) => v * 255).toList();
      expect(faded.length, solid.length);
      for (var i = 0; i < solid.length; i++) {
        if (i % 4 == 3) continue;
        expect(faded[i], closeTo(solid[i] * 0.45 + ground[i % 4] * 0.55, 3));
      }
    }
  });

  testWidgets('크기: 높이는 하나, 글자 배율을 따르고, 좁으면 줄고 가장 작은 높이 아래면 색 칩', (tester) async {
    for (final id in ['jr_east_JY', 'jr_kyushu_JA', widest, 'shizutetsu_S']) {
      await pump(tester, LineMark(code: 'X', emblem: of(id, show: EmblemShow.vector), color: 1));
      final size = tester.getSize(find.byType(LineMark));
      expect(size.height, closeTo(18, 0.01), reason: id);
      expect(size.width, closeTo(18 * (data[id]!['aspect'] as num), 0.01), reason: id);
    }
    await pump(tester, LineMark(code: 'JY', emblem: of('jr_east_JY'), color: 1), scale: maxTextScale);
    expect(tester.getSize(find.byType(LineMark)).height, closeTo(18 * maxTextScale, 0.01));

    // 글자를 작게 쓰는 설정(Android 「작게」 0.85)에서도 그림이고, 기본 높이 그대로다
    for (final scale in const [0.8, 0.85, 0.94]) {
      await pump(tester, LineMark(code: 'JY', emblem: of('jr_east_JY'), color: 1), scale: scale);
      expect(art(), findsOneWidget, reason: '$scale');
      expect(tester.getSize(find.byType(LineMark)).height, closeTo(18, 0.01), reason: '$scale');
    }

    final wide = of(widest, min: 16);
    await pump(tester, LineMark(code: 'R', emblem: wide, color: 1, maxWidth: 16.5 * wide.aspect));
    expect(tester.getSize(find.byType(LineMark)).height, closeTo(16.5, 0.01));
    await pump(tester, LineMark(code: 'R', emblem: wide, color: 1, maxWidth: 30));
    expect(tester.getSize(find.byType(LineMark)), const Size.square(LineMark.chip));
    await pump(tester, LineMark(code: 'JY', emblem: of('jr_east_JY', min: 16), color: 1, size: 14));
    expect(tester.getSize(find.byType(LineMark)), const Size.square(LineMark.chip));
  });

  testWidgets('글자를 작게 쓰는 설정: 색 칩으로 줄어드는 기호가 하나도 없다', (tester) async {
    for (final scale in const [0.8, 0.85, 0.94]) {
      await pump(tester, const SizedBox(), scale: scale);
      final context = tester.element(find.byType(Opacity));
      final shown = [for (final r in drawn) of(r['id'] as String)];
      expect(shown.length, greaterThan(300));
      expect([for (final emblem in shown) if (LineMark.widthOf(context, code: 'X', emblem: emblem) == LineMark.chip) emblem.id], isEmpty, reason: '$scale');
      // 자리가 좁으면 전과 같이 색 칩이다
      final wide = of(widest);
      expect(LineMark.widthOf(context, code: 'X', emblem: wide, maxWidth: wide.minSize * wide.aspect - 1), LineMark.chip, reason: '$scale');
    }
  });

  testWidgets('자리 셈과 실제 너비가 같다', (tester) async {
    for (final emblem in [metro, of(widest), of('jr_east_SE'), of('jr_kyushu_JA')]) {
      for (final scale in [0.85, 0.94, 1.0, maxTextScale]) {
        await pump(tester, LineMark(code: 'XX', emblem: emblem, color: 1), scale: scale);
        final context = tester.element(find.byType(LineMark));
        expect(LineMark.widthOf(context, code: 'XX', emblem: emblem), closeTo(tester.getSize(find.byType(LineMark)).width, 0.01), reason: emblem.id);
      }
    }
  });

  testWidgets('번호 자리가 있는 두 줄 배지도 같은 규칙', (tester) async {
    final two = [for (final r in drawn) if (r['layout'] == 'sample_00') r];
    for (final r in two) {
      await pump(tester, LineMark(code: r['code'] as String, emblem: of(r['id'] as String), color: 1));
      expect(art(), findsOneWidget, reason: '${r['id']}');
      expect(tester.getSize(find.byType(LineMark)).height, closeTo(18, 0.01));
    }
  });

  testWidgets('글자 없는 그림 기호(신칸센): 그림만 그리고, 그릴 수 없으면 글자를 지어내지 않고 색 칩이다', (tester) async {
    final textless = [for (final r in drawn) if (r['textless'] == true) r['id'] as String];
    expect(textless.length, 8);
    Finder text() => find.descendant(of: find.byType(LineMark), matching: find.byType(Text));
    const chip = Size(LineMark.chip, LineMark.chip);
    for (final id in textless) {
      expect(data[id]!['code'], isNull, reason: id);
      await pump(tester, LineMark(emblem: of(id), color: 0x1E3C8C));
      expect((art().evaluate().length, text().evaluate().length), (1, 0), reason: id);
      expect(tester.getSize(find.byType(LineMark)).height, lineMarkSize, reason: id);
      // 좁은 자리
      await pump(tester, LineMark(emblem: of(id), color: 0x1E3C8C, maxWidth: of(id).minSize - 2));
      expect((art().evaluate().length, text().evaluate().length), (0, 0), reason: id);
      expect(tester.getSize(find.byType(LineMark)), chip, reason: id);
      // 앱보다 새 팩의 그림
      await pump(tester, LineMark(emblem: of(id, vector: 'o_x/none'), color: 0x1E3C8C));
      expect((art().evaluate().length, text().evaluate().length), (0, 0), reason: id);
      expect(find.descendant(of: find.byType(LineMark), matching: find.byWidgetPredicate((w) => w is Container && w.decoration != null)), findsOneWidget, reason: id);
      expect(tester.takeException(), isNull);
    }
    // 그림을 쓰지 않는 갈래면 기호가 없는 것과 같다
    expect(LineMark.marked(null, of(textless.first)), isTrue);
    expect(LineMark.marked(null, of(textless.first, show: EmblemShow.common)), isFalse);
  });

  testWidgets('읽는 글: 기호와 노선 이름', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester, LineMark(code: 'JY', emblem: of('jr_east_JY'), color: 1, name: '山手線'));
    expect(find.bySemanticsLabel('JY 山手線'), findsOneWidget);
    await pump(tester, LineMark(code: 'JY', emblem: of('jr_east_JY'), color: 1));
    expect(find.bySemanticsLabel('JY'), findsOneWidget);
    // 글자 없는 그림은 노선 이름만 읽는다
    await pump(tester, LineMark(emblem: of('jr_central_shinkansen'), color: 1, name: '東海道新幹線'));
    expect(find.bySemanticsLabel('東海道新幹線'), findsOneWidget);
    handle.dispose();
  });

  for (final locale in AppLocale.values) {
    testWidgets('320폭·가장 큰 글자: 가장 넓은 기호도 이름을 밀어내지 않는다 (${locale.languageCode})', (tester) async {
      LocaleSettings.setLocaleSync(locale);
      addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
      await load(tester);
      tester.view.physicalSize = const Size(320, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(TranslationProvider(
        child: MaterialApp(
          theme: appTheme(Brightness.light),
          builder: (context, child) =>
              MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(maxTextScale)), child: child!),
          home: Scaffold(
            body: ServicePickSheet(title: 'A → B', legal: 'Line', current: null, rows: [
              for (final emblem in [of(widest), metro])
                (
                  id: emblem.id,
                  name: '快速 ${emblem.id}',
                  code: 'R',
                  shape: null,
                  emblem: emblem,
                  color: 1,
                  span: 'A → B',
                  passes: 0,
                  also: null,
                ),
            ]),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      for (final id in [widest, metro.id]) {
        expect(tester.getSize(findShownContaining(id)).width, greaterThan(60), reason: id);
      }
    });
  }
}
