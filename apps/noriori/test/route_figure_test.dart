import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/text_rules.dart';
import 'package:noriori/features/record/controller/journey_controller.dart';
import 'package:noriori/features/record/controller/journey_display.dart';
import 'package:noriori/features/record/controller/journey_worker.dart' show computeChoices, journeyCalls;
import 'package:noriori/features/record/controller/record_list_controller.dart' show nodeNamesOnProvider;
import 'package:noriori/features/record/ui/journey_choice_tile.dart';
import 'package:noriori/features/record/ui/line_mark.dart';
import 'package:noriori/features/record/ui/route_figure.dart';
import 'package:noriori/features/record/ui/route_mini_map.dart';
import 'package:noriori/features/record/ui/walk_text.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

// 경로 그림의 흐린 노드: 한 경로를 골라 다른 갈래가 흐려지는 동안과 뒤에도 역 캡슐과 환승 고리 안에 노선 색이 비치지 않는다
// (사용자 지적 2026-12-22). 화면을 그려 캡슐 안 화소가 바탕색과 글자색 사이에만 있는지 본다.

const _always = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);

/// a–b는 l1·l2, b–z는 l3·l4이고, l5·l6은 g에서 갈아타며 b를 거치지 않는다(고르면 b가 닿지 않는 노드로 흐려진다). l7은 갈아타지 않는다.
const _routes = [
  ('r1', 'l1', ['a', 'c', 'b'], [2000, 2000]),
  ('r2', 'l2', ['a', 'd', 'b'], [2500, 2500]),
  ('r3', 'l3', ['b', 'e', 'z'], [2000, 2000]),
  ('r4', 'l4', ['b', 'f', 'z'], [3000, 3000]),
  ('r5', 'l5', ['a', 'h', 'g'], [2500, 2500]),
  ('r6', 'l6', ['g', 'i', 'z'], [2500, 2500]),
  ('r7', 'l7', ['a', 'k', 'z'], [2200, 2200]),
];

/// 바탕·글자와 헷갈리지 않는 짙은 노선 색.
const _colors = {'l1': 0xE60012, 'l2': 0x00A0E9, 'l3': 0x00A650, 'l4': 0xF39800, 'l5': 0x9B26B6, 'l6': 0xE4007F, 'l7': 0x0068B7};

final _hues = LineHues(
  lines: [for (final (id, line, nodes, _) in _routes) LineHue(lineId: line, routeId: id, from: nodes.first, to: nodes.last, color: _colors[line])],
  seqs: {
    for (final (id, _, nodes, _) in _routes)
      id: {for (final (seq, node) in nodes.indexed) node: [seq]},
  },
);

Network _network() {
  final edges = <NetEdge>[];
  final routeEdges = <NetRouteEdge>[];
  final attrs = <NetAttr>[];
  for (final (id, line, nodes, meters) in _routes) {
    for (var k = 0; k + 1 < nodes.length; k++) {
      edges.add(NetEdge(id: '${id}_$k', n: edges.length + 1, from: nodes[k], to: nodes[k + 1], meters: meters[k]));
      routeEdges.add(NetRouteEdge(routeId: id, seq: k, edgeId: '${id}_$k'));
      attrs.add(NetAttr(edgeId: '${id}_$k', lineId: line, operatorId: 'o', lineageId: 'g-$line', carryoverGroup: 'c', period: _always));
    }
  }
  return Network(NetworkData(
    routes: [
      for (final (id, line, nodes, _) in _routes)
        NetRoute(id: id, lineId: line, role: 'main', fromNode: nodes.first, toNode: nodes.last, closed: false),
    ],
    edges: edges,
    routeEdges: routeEdges,
    stops: [
      for (final (id, _, nodes, _) in _routes)
        for (final (seq, node) in nodes.indexed) NetStop(routeId: id, seq: seq, node: node, kmCum: null, isStop: true, period: _always),
    ],
    attrs: attrs,
    lives: [for (final edge in edges) NetLife(edgeId: edge.id, suspended: false, period: _always)],
    units: const [],
    publicNodes: {for (final (_, _, nodes, _) in _routes) ...nodes},
    nodeGroups: const {},
  ));
}

/// [_routes]의 [x]와 [y]를 이어 탄 경로. [y]가 null이면 [x] 하나다.
Journey _pair(Journey like, int x, int? y) => Journey(
      [
        for (final i in [x, ?y])
          JourneyLeg(
            lineId: _routes[i].$2,
            routeId: _routes[i].$1,
            from: _routes[i].$3.first,
            to: _routes[i].$3.last,
            meters: _routes[i].$4.fold(0, (a, b) => a + b),
          ),
      ],
      day: like.day,
      dated: like.dated,
      edges: [
        for (final i in [x, ?y]) [for (var k = 0; k + 1 < _routes[i].$3.length; k++) '${_routes[i].$1}_$k'],
      ],
    );

/// 손으로 만든 선로망의 표시 자료. [via]면 b가 경유역이다.
/// [pairs]는 후보마다 타는 두 노선([_routes]의 차례), [names]는 「Station x」 대신 쓸 역 이름이다.
Future<JourneyDisplay> _display({List<String> via = const [], List<(int, int?)>? pairs, Map<String, String> names = const {}}) async {
  final network = _network();
  final first = planJourney(network, 'a', 'z', today: '2026-12-22') as Journey;
  final journeys = [for (final (x, y) in pairs ?? <(int, int?)>[(0, 2), (1, 2), (0, 3), if (via.isEmpty) (4, 5)]) _pair(first, x, y)];
  final calls = [for (final j in journeys) await journeyCalls(network, (route, carry) async => const <SelectorLink>[], j)];
  final container = ProviderContainer(overrides: [
    networkProvider.overrideWithValue(network),
    todayProvider.overrideWithValue('2026-12-22'),
    nameBookProvider.overrideWithValue(const NameBook(lines: {}, routes: {}, operators: {})),
    legLabelsProvider.overrideWith((ref, journey) async => [for (final leg in journey.legs) (line: 'Long line name ${leg.lineId}', from: leg.from, to: leg.to)]),
    journeyChoicesProvider.overrideWith((ref, query) async => ChoicesAnswer(
          JourneyChoices(first: journeys.first, others: [for (final j in journeys.skip(1)) JourneyChoice(j, ChoiceSlot.sibling)]),
          calls,
        )),
    routeMarksProvider.overrideWith((ref) async => RouteMarks(hues: _hues)),
    sameNamedProvider.overrideWith((ref) async => SameNames.none),
    serviceNamesProvider.overrideWith((ref) async => const <String, String>{}),
    nodeNamesOnProvider.overrideWithValue((nodes, {date}) async => {for (final n in nodes) n: names[n] ?? 'Station $n'}),
  ]);
  addTearDown(container.dispose);
  final provider = journeyDisplayProvider(JourneyQuery(from: 'a', to: 'z', via: via));
  container.listen(provider, (_, _) {});
  final display = await container.read(provider.future);
  return display!;
}

/// 흐린 갈래의 갈아탐 역 이름과 고리가 어긋난 것들: 그림 밖으로 나간 이름, 다른 갈래의 막대를 가로지른 이름(고른 경로가
/// 있을 때), 진한 이름표의 글자 뒤에 그린 고리, 고리 없이 남은 이름
List<String> _strays(JourneyDisplay display, FigureGeometry geo, List<int> lit) {
  final bold = [for (final id in lit) for (final label in geo.labels[id]!) ...label.ink];
  // 이름의 높이에서 막대가 서는 자리
  List<double> at(int id, double y) => [
        for (final path in [geo.bars[id]!.path, ?geo.bars[id]!.lead])
          for (final metric in path.computeMetrics())
            for (var x = 0.0; x < metric.length; x += 1)
              if (metric.getTangentForOffset(x)!.position case final p when (p.dy - y).abs() < 1) p.dx,
      ];
  final out = <String>[];
  for (final branch in display.tree.branches) {
    if (lit.contains(branch.id)) continue;
    final bar = geo.bars[branch.id]!;
    for (final y in bar.rings) {
      final ring = Rect.fromCircle(center: Offset(bar.cutX, y), radius: 5.5);
      if (bold.any((ink) => Rect.fromLTRB(ink.left, ink.top + 2, ink.right, ink.bottom - 2).overlaps(ring))) out.add('갈래 ${branch.id} 고리가 진한 글자 뒤');
    }
    for (final label in geo.labels[branch.id]!) {
      if (label.stop == null || label.hidden) continue;
      final name = '${label.stop!.name} ${label.rect}';
      if (label.rect.left < 0 || label.rect.right > geo.width) out.add('$name 그림 밖');
      if (!bar.rings.any((y) => (y - label.rect.center.dy).abs() < 1)) out.add('$name 고리 없음');
      final crossed = [
        for (final other in display.tree.branches)
          if (other.id != branch.id && at(other.id, label.rect.center.dy).any((x) => label.rect.left < x && x < label.rect.right)) other.id,
      ];
      if (lit.isNotEmpty && crossed.isNotEmpty) out.add('$name 갈래 $crossed의 막대를 가로지름');
    }
  }
  return out;
}

/// 흐린 갈래의 보이는 갈아탐 역 이름이 다른 이름표나 다른 갈래의 고리와 겹치는 것들. [lit]은 고른 경로의 갈래다.
List<String> _nameClashes(FigureGeometry geo, List<int> lit) {
  final shown = [
    for (final MapEntry(key: id, value: labels) in geo.labels.entries)
      for (final label in labels)
        if (!label.hidden) (id: id, label: label),
  ];
  return [
    for (final (:id, :label) in shown)
      if (label.stop != null && !lit.contains(id)) ...[
        for (final other in shown)
          if (!identical(other.label, label) && other.label.ink.any((ink) => ink.deflate(.1).overlaps(label.rect)))
            '${label.stop!.name} ${label.rect} ↔ ${other.label.run?.name ?? other.label.stop!.name}',
        for (final MapEntry(key: other, value: bar) in geo.bars.entries)
          if (other != id)
            for (final y in bar.rings)
              if (Rect.fromCircle(center: Offset(bar.cutX, y), radius: 5.5).overlaps(label.rect)) '${label.stop!.name} ${label.rect} ↔ 갈래 $other의 고리',
      ],
  ];
}

final _paint = GlobalKey();

/// 고른 후보를 밖에서 바꾸는 그림 하나. 바탕은 시트와 같은 색이다.
Future<ValueNotifier<int?>> _pump(WidgetTester tester, JourneyDisplay display, Brightness brightness, {double width = 352}) async {
  LocaleSettings.setLocaleSync(AppLocale.ko);
  tester.view.physicalSize = Size(width, 4000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final current = ValueNotifier<int?>(null);
  addTearDown(current.dispose);
  await tester.pumpWidget(TranslationProvider(
    child: MaterialApp(
      theme: appTheme(brightness),
      home: Builder(
        builder: (context) => Material(
          color: Theme.of(context).bottomSheetTheme.backgroundColor,
          child: SingleChildScrollView(
            child: RepaintBoundary(
              key: _paint,
              child: ColoredBox(
                color: Theme.of(context).bottomSheetTheme.backgroundColor!,
                child: ValueListenableBuilder(
                  valueListenable: current,
                  builder: (context, value, _) => RouteFigure(display: display, current: value, onBranch: (_) {}),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return current;
}

const _ratio = 2.0;

/// 그림을 화소로 읽는다.
Future<({ByteData bytes, int width, int height})> _pixels(WidgetTester tester) async => (await tester.runAsync(() async {
      final boundary = _paint.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: _ratio);
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!;
      final out = (bytes: bytes, width: image.width, height: image.height);
      image.dispose();
      return out;
    }))!;

/// 색 [c]가 [a]–[b] 사이(두 색을 섞은 것)에서 벗어난 정도(0~255 눈금).
double _off(List<double> c, List<double> a, List<double> b) {
  var dot = 0.0;
  var len = 0.0;
  for (var i = 0; i < 3; i++) {
    dot += (c[i] - a[i]) * (b[i] - a[i]);
    len += (b[i] - a[i]) * (b[i] - a[i]);
  }
  final t = len == 0 ? 0.0 : (dot / len).clamp(0.0, 1.0);
  var sum = 0.0;
  for (var i = 0; i < 3; i++) {
    final d = c[i] - (a[i] + (b[i] - a[i]) * t);
    sum += d * d;
  }
  return math.sqrt(sum);
}

List<double> _rgb(Color c) => [c.r * 255, c.g * 255, c.b * 255];

/// 역 캡슐과 갈래 안 환승 고리마다, 안쪽 화소가 바탕색–글자색 사이에서 가장 많이 벗어난 정도. 노선 색이 비치면 커진다.
Future<Map<String, double>> _bleed(WidgetTester tester) async {
  final tokens = tester.element(find.byType(RouteFigure)).tokens;
  final paper = _rgb(tokens.paper);
  final ink = _rgb(tokens.text);
  final (:bytes, :width, :height) = await _pixels(tester);
  final origin = tester.getTopLeft(find.byKey(_paint));
  final shapes = <String, Rect>{};
  for (final node in find.byType(AnimatedContainer).evaluate()) {
    final box = node.widget as AnimatedContainer;
    final outer = tester.getRect(find.byElementPredicate((e) => e == node)).shift(-origin);
    final margin = (box.margin! as EdgeInsets);
    var name = '';
    node.visitAncestorElements((e) {
      if (e.widget.key case ValueKey<String>(:final value) when value.startsWith('figure-node-')) name = value;
      return name.isEmpty;
    });
    shapes[name] = margin.deflateRect(outer);
  }
  // 갈래 안 환승 고리는 막대와 함께 그린다. 자리는 그림과 같은 배치 값에서 얻는다
  final figure = tester.widget<RouteFigure>(find.byType(RouteFigure));
  final box = tester.getRect(find.byType(RouteFigure)).shift(-origin);
  final geo = FigureGeometry.build(tester.element(find.byType(RouteFigure)), figure.display, figure.current, box.width);
  for (final MapEntry(:key, value: bar) in geo.bars.entries) {
    for (final (i, y) in bar.rings.indexed) {
      shapes['ring-$key-$i'] = Rect.fromCircle(center: box.topLeft + Offset(bar.cutX, y), radius: 4.5);
    }
  }
  // 걷는 표시(「⇢」)는 제 색이 있다
  final marks = [for (final mark in find.byType(WalkMark).evaluate()) tester.getRect(find.byElementPredicate((e) => e == mark)).shift(-origin).inflate(1)];
  final out = <String, double>{};
  for (final MapEntry(key: name, value: rect) in shapes.entries) {
    final r = rect.height / 2;
    var worst = 0.0;
    for (var y = (rect.top * _ratio).ceil(); y < rect.bottom * _ratio && y < height; y++) {
      for (var x = (rect.left * _ratio).ceil(); x < rect.right * _ratio && x < width; x++) {
        final p = Offset((x + 0.5) / _ratio, (y + 0.5) / _ratio);
        // 가장자리 1px은 밖과 섞이므로 뺀다
        final c = Offset(p.dx.clamp(rect.left + r, math.max(rect.left + r, rect.right - r)), rect.center.dy);
        if ((p - c).distance > r - 1 || marks.any((mark) => mark.contains(p))) continue;
        final at = (y * width + x) * 4;
        worst = math.max(worst, _off([for (var k = 0; k < 3; k++) bytes.getUint8(at + k).toDouble()], paper, ink));
      }
    }
    out[name] = worst;
  }
  return out;
}

/// 색 계산의 반올림만 허용한다. 0.26으로 흐린 노선 색이 0.35 투명한 캡슐 밑으로 비치면 14~18이다.
const _tolerance = 6.0;

Future<void> _expectSolid(WidgetTester tester, JourneyDisplay display, Brightness brightness, {double width = 352}) async {
  final current = await _pump(tester, display, brightness, width: width);
  Future<void> look(String when) async {
    final bleed = await _bleed(tester);
    expect(bleed, isNotEmpty);
    expect({for (final MapEntry(:key, :value) in bleed.entries) if (value > _tolerance) key: value}, isEmpty,
        reason: '$brightness $when: 노드 안에 노선 색이 비침');
  }

  await look('고르지 않음');
  // 후보마다: 앞 후보에서 바뀌는 220 ms 동안과 다 바뀐 뒤
  for (final to in [for (var i = 0; i < display.choices.length; i++) i, null]) {
    final from = current.value;
    current.value = to;
    await tester.pump();
    for (final ms in [40, 70, 60]) {
      await tester.pump(Duration(milliseconds: ms));
      await look('$from → $to 바뀌는 중');
    }
    await tester.pumpAndSettle();
    await look('$from → $to');
  }
}

/// 앱의 글꼴을 올린다. 시험 글꼴은 글자마다 정사각형이라 폭을 재는 시험에 뜻이 없다.
Future<void> _realFont(WidgetTester tester) => tester.runAsync(() async {
      final fonts = FontLoader('Pretendard');
      for (final weight in const ['Regular', 'Medium', 'Bold']) {
        fonts.addFont(File('assets/fonts/Pretendard-$weight.otf').readAsBytes().then((bytes) => ByteData.view(bytes.buffer)));
      }
      await fonts.load();
    });

/// 실제 판의 표시 자료. [random]이면 길이 있는 무작위 여정을 그만큼 더한다(늘 같은 여정).
Future<List<JourneyDisplay>> _packDisplays(List<(String, String)> trips, {String language = 'ko', int random = 0}) async {
  final db = UserDb(openDirect(File(':memory:'),
      pack: PackDatabases(master: File('assets/pack/master.sqlite').absolute.path, names: File('assets/pack/names.sqlite').absolute.path)));
  addTearDown(db.close);
  final network = Network(await NetworkReader(db).read());
  final reader = PackReader(db, languages: [language, 'ja']);
  final serviceNames = await reader.serviceNames([for (final s in network.data.services) s.id]);
  final container = ProviderContainer(overrides: [
    networkProvider.overrideWithValue(network),
    todayProvider.overrideWithValue('2026-12-22'),
    nameBookProvider.overrideWithValue(await reader.nameBook()),
    packReaderProvider.overrideWithValue(reader),
    journeyChoicesProvider.overrideWith(
        (ref, query) => computeChoices(network, (route, carry) => reader.routeLinks(route, carryover: carry), query, today: '2026-12-22')),
    sameNamedProvider.overrideWith((ref) async => SameNames.none),
    serviceNamesProvider.overrideWith((ref) async => serviceNames),
  ]);
  addTearDown(container.dispose);
  final all = [...trips];
  final dice = math.Random(7);
  final nodes = network.data.publicNodes.toList()..sort();
  while (all.length < trips.length + random) {
    final (a, b) = (nodes[dice.nextInt(nodes.length)], nodes[dice.nextInt(nodes.length)]);
    final day = DateSpan.parse('2026-12-22');
    if (a != b && planJourneyDefault(network, a, b, today: '2026-12-22', date: day).preferred is Journey) all.add((a, b));
  }
  final out = <JourneyDisplay>[];
  for (final (from, to) in all) {
    final provider = journeyDisplayProvider(JourneyQuery(from: from, to: to, date: '2026-12-22'));
    container.listen(provider, (_, _) {});
    final display = await container.read(provider.future);
    out.add(display!);
  }
  return out;
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('흐려지는 동안과 뒤에도 역 캡슐·환승 고리 안에 노선 색이 비치지 않는다 (${brightness.name})', (tester) async {
      final display = (await tester.runAsync(_display))!;
      // 닿지 않는 노드와 갈래 안 고리가 있는 그림이다
      final b = display.tree.bands.expand((band) => band).where((j) => j.node == 'b').single;
      expect({...b.uppers, ...b.lowers}.intersection(display.tree.paths[3].toSet()), isEmpty);
      expect([for (final branch in display.tree.branches) display.runsOf(branch.id).length], contains(2));
      await _expectSolid(tester, display, brightness);
    });

    testWidgets('경유역 캡슐(${brightness.name})', (tester) async {
      final display = (await tester.runAsync(() => _display(via: const ['b'])))!;
      expect(display.tree.bands.expand((band) => band).where((j) => j.via), isNotEmpty);
      await _expectSolid(tester, display, brightness);
    });
  }

  // 운행 계통 하나로 보이는 구간 안의 「내려서 환승함」은 처음부터 켜져 있다(사용자 결정 2026-12-21). 상세 머리와 목록의 환승 수는 표시 구간
  // 사이에서만 세므로 「노선 1개 · 환승 없음」이고, 안쪽 스위치를 켜고 꺼도 그대로다. 다른 노선으로 넘어가는 경계는 스위치를 따라 센다
  testWidgets('한 운행 계통 안의 경계는 스위치가 켜져 있어도 환승으로 세지 않고, 목록과 상세 머리가 같은 수다: 新宿→東京', (tester) async {
    final display = (await tester.runAsync(() => _packDisplays(const [('n_shinjuku', 'n_tokyo')])))!.single;
    final rapid = display.choices.firstWhere((c) => c.segments.length == 1 && c.journey.legs.length > 1);
    final resting = [for (final call in rapid.calls) call.defaultAlighted];
    expect(resting, contains(true), reason: '안쪽 스위치가 켜져 있다');
    expect(shownTransfersOf(rapid.segments, resting), 0);
    expect(rapid.shownTransfers, 0);
    expect(shownTransfersOf(rapid.segments, List.filled(resting.length, false)), 0);
    for (final choice in display.choices) {
      final alight = [for (final call in choice.calls) call.defaultAlighted];
      expect(shownTransfersOf(choice.segments, alight), choice.shownTransfers, reason: choice.reading);
    }
    final two = display.choices.firstWhere((c) => c.segments.length == 2);
    expect(shownTransfersOf(two.segments, List.filled(two.calls.length, true)), 1);
    expect(shownTransfersOf(two.segments, List.filled(two.calls.length, false)), 0);
  });

  testWidgets('같은 노선이라도 방향을 바꾸는 역에서는 표시 구간을 나누고 환승으로 센다: 川崎→八丁畷의 尻手', (tester) async {
    final display = (await tester.runAsync(() => _packDisplays(const [('n_kawasaki', 'n_hatchonawate'), ('n_osaki', 'n_musashi_kosugi')])))!;
    // 1번은 京急川崎까지 걷는 길이다
    final turned = display.first.choices.firstWhere((choice) => !choice.journey.walksEnds);
    expect([for (final leg in turned.journey.legs) leg.lineId], ['l_nambu_line', 'l_nambu_line']);
    expect(turned.segments, hasLength(2));
    expect(turned.stops.single.node, 'n_shitte');
    expect(turned.stops.single.mark, isIn([StopMark.alight, StopMark.through]));
    expect(shownTransfersOf(turned.segments, [for (final call in turned.calls) call.defaultAlighted]), 1);
    // 이어 달리는 자리(西大井)는 나누지 않는다
    final straight = display.last.choices.first;
    expect([for (final leg in straight.journey.legs) leg.routeId], ['r_osaki_branch_line', 'r_tokaido_main_line_shinagawa_tsurumi']);
    expect(straight.segments, hasLength(1));
  });

  testWidgets('미니 그림: 고른 경로를 풀면 처음부터 고르지 않은 그림과 같다', (tester) async {
    final display = (await tester.runAsync(_display))!;
    Future<List<int>> shot(List<int?> steps) async {
      final key = GlobalKey();
      for (final current in steps) {
        await tester.pumpWidget(MaterialApp(
          theme: appTheme(Brightness.light),
          home: Center(child: RepaintBoundary(key: key, child: MiniRouteMap(display: display, current: current, names: false))),
        ));
        await tester.pumpAndSettle();
      }
      final image = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
      final bytes = await image.toByteData();
      image.dispose();
      return bytes!.buffer.asUint8List();
    }

    await tester.runAsync(() async {
      final fresh = await shot([null]);
      expect(await shot([0]), isNot(fresh));
      expect(await shot([0, null]), fresh);
    });
  });

  testWidgets('흐린 노드는 테두리·글자만 흐리고 바탕은 불투명한 시트 바탕색이다', (tester) async {
    final display = (await tester.runAsync(_display))!;
    final current = await _pump(tester, display, Brightness.light);
    current.value = 3;
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(RouteFigure));
    final tokens = context.tokens;
    expect(Theme.of(context).bottomSheetTheme.backgroundColor, tokens.paper);
    Color ink(String node) {
      final key = find.byKey(ValueKey('figure-node-${[
        for (final (i, band) in display.tree.bands.indexed)
          for (final junction in band)
            if (junction.node == node) '$i-${junction.group}',
      ].single}'));
      expect(find.ancestor(of: key, matching: find.byType(AnimatedOpacity)), findsNothing);
      expect(find.descendant(of: key, matching: find.byType(AnimatedOpacity)), findsNothing);
      final box = tester.widget<AnimatedContainer>(find.descendant(of: key, matching: find.byType(AnimatedContainer)));
      final decoration = box.decoration! as BoxDecoration;
      expect(decoration.color, tokens.paper);
      expect(decoration.color!.a, 1);
      return (decoration.border! as Border).top.color;
    }

    expect(ink('a'), tokens.text);
    expect(ink('b'), Color.lerp(tokens.paper, tokens.text, figureNodeDim));
    expect(ink('b').a, 1);
  });

  testWidgets('흐린 이름표는 진한 이름표와 겹치지 않는 자리로 옮기고, 고르지 않으면 모두 보인다', (tester) async {
    // 폭은 실제 글꼴로 재야 뜻이 있다(시험 글꼴은 글자마다 정사각형)
    await _realFont(tester);
    final display = (await tester.runAsync(_display))!;
    final current = await _pump(tester, display, Brightness.light);
    int hidden() => tester.widgetList<AnimatedOpacity>(find.byType(AnimatedOpacity)).where((w) => w.opacity == 0).length;
    expect(hidden(), 0);
    current.value = 0;
    await tester.pumpAndSettle();
    // 자리가 있으면 감추지 않고 옮긴다
    expect(hidden(), 0);
    // 남은 흐린 글자는 진한 글자와 겹치지 않는다
    List<Rect> texts(bool lit) => [
          for (final b in display.tree.branches)
            if (display.tree.paths[0].contains(b.id) == lit)
              for (final e in find.descendant(of: find.byKey(ValueKey('figure-label-${b.id}')), matching: find.byType(Text)).evaluate())
                if (!find
                    .ancestor(of: find.byElementPredicate((x) => x == e), matching: find.byType(AnimatedOpacity))
                    .evaluate()
                    .any((o) => (o.widget as AnimatedOpacity).opacity == 0))
                  tester.getRect(find.byElementPredicate((x) => x == e)),
        ];
    final bold = texts(true);
    expect(bold, isNotEmpty);
    for (final rect in texts(false)) {
      expect(bold.where((b) => b.overlaps(rect)), isEmpty, reason: '$rect');
    }
    current.value = null;
    await tester.pumpAndSettle();
    expect(hidden(), 0);
  });

  testWidgets('나란한 두 흐린 갈래의 갈아탐 역 이름은 서로, 또 옆 고리와 겹치지 않는다: 왼쪽 갈래의 이름이 제 고리 왼쪽으로 비킨다', (tester) async {
    await _realFont(tester);
    final display = (await tester.runAsync(() => _display(pairs: const [(6, null), (0, 2), (4, 5)], names: const {'b': 'Long transfer station', 'g': 'Station g'})))!;
    final current = await _pump(tester, display, Brightness.light);
    var moved = 0;
    for (final c in [null, for (var i = 0; i < display.choices.length; i++) i]) {
      current.value = c;
      await tester.pumpAndSettle();
      final geo = FigureGeometry.build(tester.element(find.byType(RouteFigure)), display, c, 352);
      final lit = display.pathOf(c) ?? const <int>[];
      expect(_nameClashes(geo, lit), isEmpty, reason: '$c');
      final names = [
        for (final MapEntry(key: id, value: labels) in geo.labels.entries)
          if (!lit.contains(id))
            for (final label in labels)
              if (label.stop != null) (id: id, label: label),
      ];
      for (final (:id, :label) in names) {
        expect(label.rect.left, greaterThanOrEqualTo(0));
        // 제 고리 바로 옆이다
        final x = geo.bars[id]!.cutX;
        expect(label.left ? x - label.rect.right : label.rect.left - x, inInclusiveRange(5.5, 10), reason: '$c ${label.stop!.name}');
        if (label.left && !label.hidden) moved++;
      }
      // 고르지 않으면 두 이름이 다 보이고, 오른쪽 자리에 그대로 두었다면 겹쳤을 이름이다
      if (c == null) {
        expect(names.map((n) => n.label.hidden), everyElement(isFalse));
        final [a, b] = [...names]..sort((p, q) => geo.bars[p.id]!.cutX.compareTo(geo.bars[q.id]!.cutX));
        final (from, to) = (geo.bars[a.id]!.cutX, geo.bars[b.id]!.cutX);
        expect([a.label.left, b.label.left], [true, false]);
        expect(from + a.label.rect.width, greaterThan(to));
        // 화면에 그린 글자도 겹치지 않는다
        Rect drawn(int id, String name) => tester.getRect(find.descendant(of: find.byKey(ValueKey('figure-label-$id')), matching: find.text(name, findRichText: true)).first);
        expect(drawn(a.id, a.label.stop!.name).overlaps(drawn(b.id, b.label.stop!.name)), isFalse);
      }
    }
    expect(moved, greaterThan(0));
  });

  testWidgets('흐린 역 이름은 그림 밖으로 나가거나 다른 갈래의 막대를 가로지르지 않고, 흐린 고리는 고른 이름의 글자 뒤에 그리지 않는다', (tester) async {
    await _realFont(tester);
    // 세 후보가 모두 한 번 갈아타 고리가 셋이고, 긴 이름은 옆 갈래나 그림 끝까지 뻗는다
    var (flipped, dropped, kept) = (0, 0, 0);
    for (final names in const [
      {'b': 'Station b', 'g': 'Station g'},
      {'b': 'Transfer b', 'g': 'Long transfer station'},
      {'b': 'Long transfer station', 'g': 'g'},
    ]) {
      final display = (await tester.runAsync(() => _display(pairs: const [(6, null), (0, 2), (4, 5)], names: names)))!;
      for (final width in const [240.0, 292.0, 352.0]) {
        final current = await _pump(tester, display, Brightness.light, width: width);
        for (final c in [null, for (var i = 0; i < display.choices.length; i++) i]) {
          current.value = c;
          await tester.pumpAndSettle();
          final geo = FigureGeometry.build(tester.element(find.byType(RouteFigure)), display, c, width);
          final lit = display.pathOf(c) ?? const <int>[];
          expect(_strays(display, geo, lit), isEmpty, reason: '$names $width $c');
          for (final branch in display.tree.branches) {
            final bar = geo.bars[branch.id]!;
            // 고른 갈래의 고리는 모두 그린다
            if (lit.contains(branch.id)) expect(bar.rings, bar.cuts);
            dropped += bar.cuts.length - bar.rings.length;
            // 그린 고리마다 누름을 먹는 자리가 하나다
            expect(find.byKey(ValueKey('figure-ring-${branch.id}-0')).evaluate().length, bar.rings.isEmpty ? 0 : 1);
            if (lit.contains(branch.id)) continue;
            for (final label in geo.labels[branch.id]!) {
              if (label.stop == null || label.hidden) continue;
              label.left ? flipped++ : kept++;
            }
          }
        }
      }
    }
    expect((flipped > 0, dropped > 0, kept > 0), (true, true, true), reason: '$flipped $dropped $kept');
  });

  final skip = File('assets/pack/master.sqlite').existsSync() ? null : '팩이 없다';
  testWidgets('실제 판의 갈래 많은 그림에서도 노드 안에 노선 색이 비치지 않는다', skip: skip != null, (tester) async {
    final displays = (await tester.runAsync(() => _packDisplays(const [('n_yokohama', 'n_omiya'), ('n_shinjuku', 'n_tokyo')])))!;
    for (final display in displays) {
      expect(display.tree.branches.length, greaterThan(3));
      await _expectSolid(tester, display, Brightness.light);
    }
  });

  // 고리(内山→いわて沼宮内), 교차(大宮→名古屋), 갈래 많은 도심, 걸어서 갈아타는 노드와 고리(神戸→門司·西千葉→井野·猿投→木尾)
  // 갈아탐 역 이름이 옆 갈래의 이름·고리로 뻗는 그림(京都→新大阪)
  const trips = [
    ('n_yokohama', 'n_omiya'),
    ('n_shinjuku', 'n_tokyo'),
    ('n_ueno', 'n_chiba'),
    ('n_omiya', 'n_nagoya'),
    ('n_omiya', 'n_chiba'),
    ('n_akabane', 'n_funabashi'),
    ('n_akabane', 'n_mito'),
    ('n_funabashi', 'n_urawa'),
    ('n_kobe', 'n_moji'),
    ('n_nishi_chiba', 'n_ino_yamaman'),
    ('n_sanage', 'n_konno'),
    ('n_uchiyama', 'n_iwate_numakunai'),
    ('n_kyoto', 'n_shin_osaka'),
    // 흐린 역 이름이 그림 오른쪽 끝에서 잘리거나 고른 막대를 가로지르던 그림, 흐린 고리가 고른 이름 뒤에 놓이던 그림 (1.1.0 실기기)
    ('n_meguro', 'n_kamata'),
  ];
  for (final locale in AppLocale.values) {
    testWidgets('그림의 자리: 막대는 남의 노드를 지나지 않고, 고른 이름은 잘리지 않고 거의 모두 두 줄 안이다 (${locale.languageCode})', skip: skip != null, (tester) async {
      LocaleSettings.setLocaleSync(locale);
      addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
      // 폭은 실제 글꼴로 재야 뜻이 있다(시험 글꼴은 글자마다 정사각형)
      await _realFont(tester);
      final displays = (await tester.runAsync(() => _packDisplays(trips, language: locale.languageCode)))!;
      var (tall, labelled) = (0, 0);
      var named = 0;
      for (final (width, scale) in const [(366.0, 1.0), (292.0, 1.0), (292.0, maxTextScale)]) {
        late BuildContext context;
        await tester.pumpWidget(MaterialApp(
          theme: appTheme(Brightness.light),
          home: MediaQuery(
            data: MediaQueryData(size: Size(width, 800), textScaler: TextScaler.linear(scale)),
            child: Builder(builder: (c) {
              context = c;
              return const SizedBox();
            }),
          ),
        ));
        for (final (i, display) in displays.indexed) {
          final tree = display.tree;
          final height = FigureGeometry.build(context, display, null, width).height;
          for (final current in [null, for (var c = 0; c < display.choices.length; c++) c]) {
            final why = '${trips[i]} ${current ?? '-'} $width×$scale';
            final geo = FigureGeometry.build(context, display, current, width);
            expect(geo.height, height, reason: '$why: 고를 때 그림 높이가 흔들리지 않는다');
            List<Offset> dots(int branch) => [
                  for (final metric in geo.bars[branch]!.path.computeMetrics())
                    for (var x = 0.0; x < metric.length; x += 3) metric.getTangentForOffset(x)!.position,
                ];
            // 한 역은 캡슐 하나이고, 닿지 않는 막대가 뒤로 지나지 않는다
            final stations = [for (final band in tree.bands) for (final j in band) if (!j.via) j.group];
            expect(stations.toSet().length, stations.length, reason: why);
            for (final MapEntry(key: (b, j), value: rect) in geo.nodes.entries) {
              final junction = tree.bands[b][j];
              final style = Theme.of(context).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700);
              if (junction.stops) {
                // 한 줄로 들어가지 않는 이름은 두 줄이다
                final name = display.nameOf(junction.node);
                if (geo.tall.contains((b, j))) {
                  expect(textLines(context, noWidow(name), style, rect.width - 16), lessThanOrEqualTo(2), reason: '$why $name 역 이름이 잘림');
                } else {
                  expect(textWidth(context, name, style), lessThanOrEqualTo(rect.width - 20), reason: '$why $name 역 이름이 잘림');
                }
              }
              final capsule = Rect.fromCenter(center: rect.center, width: rect.width, height: geo.capsuleOf((b, j))).inflate(figureBarDim / 2);
              for (final branch in tree.branches) {
                if (junction.uppers.contains(branch.id) || junction.lowers.contains(branch.id)) continue;
                expect(dots(branch.id).where(capsule.contains), isEmpty, reason: '$why ${display.nameOf(junction.node)} 뒤로 ${branch.id}');
              }
            }
            // 흐린 갈래의 기호는 진한 이름·기호, 다른 흐린 이름표, 화면 끝과 닿지 않는다
            final onPath = display.pathOf(current) ?? const <int>[];
            final faded = [
              for (final branch in tree.branches)
                if (!onPath.contains(branch.id)) for (final label in geo.labels[branch.id]!) if (!label.hidden) (branch.id, label),
            ];
            final bold = [for (final id in onPath) for (final label in geo.labels[id]!) ...label.ink];
            for (final (id, label) in faded) {
              if (label.run == null) continue;
              final mark = label.ink.first;
              expect(mark.left >= 0 && mark.right <= geo.width, isTrue, reason: '$why 흐린 기호가 그림 밖');
              // 제 갈래의 이름표끼리는 줄 간격대로 위아래로 붙는다
              for (final (other, o) in faded) {
                if (other == id && !identical(o, label)) expect(o.ink.any((r) => r.deflate(.1).overlaps(mark)), isFalse, reason: '$why ${label.run!.name}');
              }
              for (final other in [...bold, for (final (other, o) in faded) if (other != id) ...o.ink]) {
                expect(other.inflate(figureMarkRoom / 2 * scale - 0.1).overlaps(mark), isFalse, reason: '$why ${label.run!.name} 기호 $mark ↔ $other');
              }
            }
            // 흐린 갈래의 갈아탐 역 이름은 진한 이름표, 다른 흐린 이름표, 다른 갈래의 고리와 겹치지 않는다
            expect(_nameClashes(geo, onPath), isEmpty, reason: why);
            // 그림 밖으로 나가거나 다른 갈래의 막대를 가로지르지 않고, 흐린 고리는 진한 글자 뒤에 놓이지 않는다
            expect(_strays(display, geo, onPath), isEmpty, reason: why);
            for (final (_, label) in faded) {
              if (label.stop != null) named++;
            }
            // 고른 경로의 이름표
            final lit = display.pathOf(current) ?? const <int>[];
            final labels = [for (final id in lit) for (final label in geo.labels[id]!) (id: id, label: label)];
            for (final (:id, :label) in labels) {
              final name = label.run?.name ?? '${label.stop!}';
              expect(label.rect.left, greaterThanOrEqualTo(-.5), reason: '$why $name');
              expect(label.rect.right, lessThanOrEqualTo(geo.width + .5), reason: '$why $name');
              for (final other in labels) {
                if (other.id != id) expect(label.rect.deflate(.5).overlaps(other.label.rect), isFalse, reason: '$why $name');
              }
              for (final other in lit) {
                if (other != id) expect(dots(other).where(label.rect.contains), isEmpty, reason: '$why $name');
              }
              if (label.run case final run?) {
                labelled++;
                final mark = LineMark.widthOf(context, code: run.code, shape: run.shape, emblem: run.emblem) + LineMark.gapBeside(context, run.emblem, 5);
                final lines = textLines(context, noWidow(name), figureNameStyle(context), label.rect.width - mark);
                // 두 줄로 두면 화면 밖으로 나가는 이름이 있을 때만 더 나눈다
                expect(lines, lessThanOrEqualTo(5), reason: '$why $name');
                tall += lines > 2 ? 1 : 0;
                expect(label.rect.height, greaterThanOrEqualTo((20 * lines + 18) * scale - .5), reason: '$why $name: 줄이 잘리지 않는다');
              }
            }
          }
        }
      }
      expect(tall / labelled, lessThan(0.05), reason: '$tall/$labelled');
      expect(named, greaterThan(300), reason: '흐린 역 이름을 감추기만 하지 않는다');
    });
  }

  testWidgets('막대 왼쪽에서 줄이 바뀐 이름도 기호가 글 바로 앞에 선다', skip: skip != null, (tester) async {
    final display = (await tester.runAsync(() => _packDisplays(const [('n_kobe', 'n_esaka_osaka_metro')], language: 'en')))!.single;
    tester.view.physicalSize = const Size(292, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var wrapped = 0;
    for (var current = 0; current < display.choices.length; current++) {
      await tester.pumpWidget(TranslationProvider(
        child: MaterialApp(
          theme: appTheme(Brightness.light),
          home: Material(child: SingleChildScrollView(child: RouteFigure(display: display, current: current, onBranch: (_) {}))),
        ),
      ));
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(RouteFigure));
      final geo = FigureGeometry.build(context, display, current, 292);
      final origin = tester.getTopLeft(find.byKey(const ValueKey('figure-label-0')));
      for (final id in display.pathOf(current)!) {
        for (final label in geo.labels[id]!) {
          final run = label.run;
          if (run == null || !label.left) continue;
          final name = find.descendant(of: find.byKey(ValueKey('figure-label-$id')), matching: find.text(noWidow(run.name)));
          for (final element in name.evaluate()) {
            final paragraph = tester.renderObject<RenderParagraph>(find.descendant(of: find.byWidget(element.widget), matching: find.byType(RichText)));
            final top = paragraph.localToGlobal(Offset.zero) - origin;
            if ((top.dy - label.rect.top).abs() > 4) continue;
            final lines = paragraph.getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: noWidow(run.name).length));
            final first = lines.map((box) => box.left).reduce(math.min);
            // 가장 긴 줄은 글 칸의 왼쪽 끝에서 시작하고, 기호의 자리도 그 앞이다(한 줄 이름의 잰 폭에는 2까지의 여유가 있다)
            expect(first, lessThan(1.5), reason: run.name);
            final gap = LineMark.gapBeside(context, run.emblem, 5);
            expect(label.ink.first.right + gap, moreOrLessEquals(top.dx, epsilon: 2.1), reason: run.name);
            if (paragraph.size.height > 30) wrapped++;
          }
        }
      }
    }
    expect(wrapped, greaterThan(0));
  });

  testWidgets('노선 이름과 갈아타는 역이 똑같은 후보는 그 후보만 서는 역이나 계통 이름으로 갈린다', skip: skip != null, (tester) async {
    final displays = (await tester.runAsync(() => _packDisplays(language: 'ja', const [
          ('n_tokyo', 'n_tsurumi'), // 品鶴線 쪽
          ('n_osaka', 'n_shin_osaka'), // 사이에 역이 없는 梅田貨物線
          ('n_akabane', 'n_keisei_sekiya'), // 尾久 쪽
          ('n_ikebukuro', 'n_shinagawa'), // 고리의 두 방향(山手線)
          ('n_yokohama', 'n_omiya'), // 갈리는 후보뿐이면 붙이지 않는다
        ])))!;
    late BuildContext context;
    await tester.pumpWidget(TranslationProvider(child: MaterialApp(home: Builder(builder: (c) {
      context = c;
      return const SizedBox();
    }))));
    String shown(ChoiceView c) => '${c.reading}|${[for (final k in c.segments.indexed) choiceNoteText(context, c.notes[k.$1])].join('|')}';
    for (final (i, display) in displays.indexed) {
      expect(display.choices.map(shown).toSet(), hasLength(display.choices.length));
      final twins = <String, List<ChoiceView>>{};
      for (final choice in display.choices) {
        (twins[choice.reading] ??= []).add(choice);
      }
      expect(twins.values.any((list) => list.length > 1), i < 4, reason: '$i ${display.choices.map(shown).toList()}');
      for (final list in twins.values) {
        if (list.length == 1) expect(list.single.notes, isEmpty);
      }
    }
    // 1번은 이름 그대로이고, 다른 칸을 지나는 후보는 1번과 다른 구간이다
    expect(displays.first.choices.first.notes, isEmpty);
    expect(displays.first.choices[1].notes[0]?.via, isTrue);
    expect(displays.first.choices[1].diff, contains(0));
    expect(displays[1].choices[1].notes[0]?.via, isFalse);
  });

  testWidgets('다른 역까지 걸어서 갈아타면 목록·그림에 걷는 표시를 달고(보이는 이름이 같으면 한 번만), 고른 경로가 쓰는 역으로 노드 이름이 바뀐다', skip: skip != null, (tester) async {
    final displays = (await tester.runAsync(() => _packDisplays(const [('n_kobe', 'n_moji'), ('n_nishi_chiba', 'n_ino_yamaman')])))!;
    final kobe = displays.first;
    final walk = kobe.choices.first.stops.firstWhere((s) => s.mark == StopMark.walk);
    // 三ノ宮와 三宮는 한국어 이름이 같아 한 번만, 일본어 이름은 달라 둘 다 적는다
    expect(walk.title, StopTitle.change(TransferKind.indirect, '산노미야', null));
    final japanese = (await tester.runAsync(() => _packDisplays(const [('n_kobe', 'n_moji')], language: 'ja')))!.single;
    expect(japanese.choices.first.stops.firstWhere((s) => s.mark == StopMark.walk).title, StopTitle.change(TransferKind.indirect, '三ノ宮', '三宮'));
    var walked = 0;
    for (final display in displays) {
      for (final junction in display.tree.bands.expand((band) => band).where((j) => j.places.length > 1)) {
        final all = display.junctionNames(junction);
        for (var c = 0; c < display.choices.length; c++) {
          final name = display.junctionName(junction, c);
          expect(all, contains(name));
          final passes = display.tree.passesAt(junction, display.tree.paths[c]);
          if (passes.length != 1) continue;
          final cross = display.network.transferKind(passes.single.from, passes.single.to, null) != TransferKind.direct;
          expect(name.walk, cross);
          if (cross) walked++;
        }
      }
    }
    expect(walked, greaterThan(0));
  });

  testWidgets('같은 역의 다른 노드라도 선로가 이어지면 목록에서 도보로 그리지 않는다(新藤原), 이어지지 않아도 같은 역이면 걷는 표시가 없는 환승이다(日暮里)', skip: skip != null, (tester) async {
    final displays = (await tester.runAsync(() => _packDisplays(const [('n_yunishigawa_onsen', 'n_kinugawa_onsen'), ('n_edogawa', 'n_kagohara')])))!;
    expect(displays.first.choices.first.stops.single.mark, StopMark.through);
    final nippori = displays.last.choices.first.stops.first;
    expect((nippori.mark, nippori.transfer, nippori.title.walk), (StopMark.alight, TransferKind.direct, false));
    expect(displays.last.choices.first.calls.map((c) => c.kind), contains(BoundaryKind.walk));
  });

  testWidgets('구간 이름과 기호는 같은 것이다: 법적 노선 이름에는 노선 것만, 계통 이름에는 계통 것만. 고른 계통은 그림·타일 색에도 든다', skip: skip != null, (tester) async {
    final displays = (await tester.runAsync(() => _packDisplays([...trips, ('n_tokyo', 'n_ueno')])))!;
    void expectSame(JourneyDisplay display) {
      for (final choice in display.choices) {
        for (final segment in choice.segments) {
          final mark = segment.mark;
          final day = choice.journey.day;
          if (mark.serviceId case final service?) {
            expect(segment.name, display.serviceNames[service]);
            continue;
          }
          final edges = choice.journey.edges[segment.first];
          expect(mark.code, mark.legalCode, reason: segment.name);
          expect(mark.stretches.hues, mark.legalStretches.hues, reason: segment.name);
          expect(display.network.edges[edges.first], isNotNull);
          expect(day, isNotNull);
        }
      }
    }

    for (final display in displays) {
      expectSame(display);
    }
    // 東京→上野에서 京浜東北線을 고르면 갈래·타일의 색이 그 계통 색이다
    final display = displays.last;
    final choice = display.choices.firstWhere((c) => c.journey.legs.every((leg) => leg.lineId == 'l_tohoku_main_line'));
    final picked = legMarks(display.network, choice.journey, choice.calls,
        alighted: [for (final _ in choice.calls) false],
        picks: [for (final _ in choice.journey.legs) 's_keihin_tohoku'],
        marks: display.routeMarks,
        sameNamed: display.sameNamed);
    expect(picked.map((m) => m.serviceId), everyElement('s_keihin_tohoku'));
    final applied = display.applied({choice.journey.pathKey: picked});
    expectSame(applied);
    final color = picked.first.color;
    expect(color, isNot(choice.marks.first.color));
    final after = applied.choices[choice.index];
    expect(after.segments.map((s) => s.mark.color), everyElement(color));
    for (final id in applied.tree.paths[choice.index]) {
      final runs = applied.runsOf(id, current: choice.index);
      expect(runs.map((run) => run.color), everyElement(color));
      expect(runs.map((run) => run.name), everyElement(display.serviceNames['s_keihin_tohoku']));
    }
  });

  testWidgets('구간 안에서 바뀌는 노선 색: 이름·기호는 하나이고 띠와 막대의 색만 바뀐다 (紀勢本線 新宮)', skip: skip != null, (tester) async {
    final displays = (await tester.runAsync(() => _packDisplays([('n_shirahama', 'n_nagoya'), ('n_shingu', 'n_wakayama')])))!;
    final display = displays.first;
    final choice = display.choices.firstWhere((c) => c.journey.legs.length == 2);
    final kisei = choice.segments.first;
    final teal = kisei.hues.first.color;
    expect([kisei.mark.serviceId, kisei.mark.code, kisei.hues.length, kisei.color], [null, null, 2, teal], reason: '전체의 색이 없어 칩은 타는 역 쪽');
    expect(kisei.hues.last.color, isNot(teal));
    expect(kisei.hues.fold(0, (sum, h) => sum + h.meters), kisei.meters);
    expect(choice.stops, hasLength(1), reason: '바뀌는 역은 사슬에 없다');
    // 그림: 그 경로의 갈래를 이으면 띠와 같은 차례다
    final runs = [for (final id in display.tree.paths[choice.index]) ...display.runsOf(id, current: choice.index)];
    expect(joinHues([for (final run in runs) if (run.key.startsWith('l:l_kisei_main_line')) ...run.hues]), kisei.hues);
    // 그 색으로 안내되는 토막만 타면 띠가 한 색이고 칩도 같다
    final inside = displays.last.choices.single.segments.single;
    expect([inside.hues.length, inside.hues.single.color, inside.color, inside.mark.code], [1, teal, teal, null]);
    await _expectSolid(tester, display, Brightness.light);
  });

  for (final locale in AppLocale.values) {
    testWidgets('화면보다 넓은 그림도 고른 경로의 이름은 옆으로 넘기지 않고 다 보인다 (${locale.languageCode})', skip: skip != null, (tester) async {
      await _realFont(tester);
      const trips = [('n_kobe', 'n_tanigami_kobe_city'), ('n_omiya', 'n_nagoya')];
      final displays = (await tester.runAsync(() => _packDisplays(trips, language: locale.languageCode)))!;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      var wide = 0;
      var spread = 0;
      for (final (i, display) in displays.indexed) {
        for (final scale in const [1.0, maxTextScale]) {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          final current = await _pump(tester, display, Brightness.light, width: 292);
          // 가장 큰 글자에서는 처음 여는 1번만 본다(막대가 멀리 떨어진 다른 후보에는 넘겨야 보이는 이름이 남는다)
          for (var c = 0; c < (scale > 1 ? 1 : display.choices.length); c++) {
            current.value = c;
            await tester.pumpAndSettle();
            if (find.byKey(const ValueKey('figure-h')).evaluate().isNotEmpty) wide++;
            final path = display.pathOf(c)!;
            final names = [
              for (final id in path) ValueKey('figure-label-$id'),
              for (final (b, band) in display.tree.bands.indexed)
                for (final junction in band)
                  if (junction.stops && {...junction.uppers, ...junction.lowers}.any(path.contains)) ValueKey('figure-node-$b-${junction.group}'),
            ];
            final shown = [
              for (final key in names)
                for (final text in find.descendant(of: find.byKey(key), matching: find.byType(RichText)).evaluate())
                  (rect: tester.getRect(find.byElementPredicate((e) => e == text)), name: (text.widget as RichText).text.toPlainText()),
            ];
            // 1번이 아닌 후보의 이름들이 화면보다 넓게 벌어져 있으면(神戸→谷上 4번, 영어 295) 어디로 넘겨도 다 보일 수 없다
            final span = shown.map((s) => s.rect.right).reduce(math.max) - shown.map((s) => s.rect.left).reduce(math.min);
            if (c > 0 && span > 292.5) {
              spread++;
              continue;
            }
            for (final (:rect, :name) in shown) {
              final why = '${trips[i]} 후보 $c ×$scale 「$name」';
              expect(rect.left, greaterThanOrEqualTo(-.5), reason: why);
              expect(rect.right, lessThanOrEqualTo(292.5), reason: why);
            }
          }
        }
      }
      if (locale == AppLocale.en) expect(wide, greaterThan(0));
      expect(spread, lessThanOrEqualTo(1));
    });
  }

  for (final locale in AppLocale.values) {
    testWidgets('화면보다 넓은 그림은 고른 경로의 막대·고리·역 캡슐이 잘리지 않는 자리에서 연다 (${locale.languageCode})', skip: skip != null, (tester) async {
      await _realFont(tester);
      const trips = [('n_kobe', 'n_tanigami_kobe_city'), ('n_omiya', 'n_nagoya'), ('n_shin_kobe', 'n_demachiyanagi')];
      final displays = (await tester.runAsync(() => _packDisplays(trips, language: locale.languageCode)))!;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final cut = <double, List<String>>{1.0: [], maxTextScale: []};
      var seen = 0;
      for (final (i, display) in displays.indexed) {
        for (final width in const [292.0, 340.0]) {
          for (final scale in const [1.0, maxTextScale]) {
            tester.platformDispatcher.textScaleFactorTestValue = scale;
            final current = await _pump(tester, display, Brightness.light, width: width);
            final context = tester.element(find.byType(RouteFigure));
            for (var c = 0; c < display.choices.length; c++) {
              current.value = c;
              await tester.pumpAndSettle();
              final geo = FigureGeometry.build(context, display, c, width);
              final from = geo.start ?? 0;
              final path = display.pathOf(c)!;
              final shapes = [
                for (final id in path) geo.bars[id]!.path.getBounds().inflate(5.5),
                for (final (b, band) in display.tree.bands.indexed)
                  for (final (j, junction) in band.indexed)
                    if (junction.stops && {...junction.uppers, ...junction.lowers}.any(path.contains))
                      if (geo.nodes[(b, j)]! case final box when box.width <= width) box,
              ];
              final span = shapes.reduce((a, b) => a.expandToInclude(b));
              // 경로 자체가 화면보다 넓으면 어디서 열어도 다 보일 수 없다
              if (span.width > width) continue;
              seen++;
              if (span.left < from - .5 || span.right > from + width + .5) cut[scale]!.add('${trips[i]} $width 후보 $c: $span / $from');
            }
          }
        }
      }
      expect(seen, greaterThan(10));
      expect(cut[1.0], isEmpty);
      // 가장 큰 글자의 한 그림은 캡슐 끝 6을 살리면 노선 이름이 세 줄이 된다(ja 神戸→谷上 4번). 이름의 두 줄이 먼저다
      expect(cut[maxTextScale], hasLength(lessThanOrEqualTo(1)));
    });
  }

  testWidgets('갈래는 막대 좌우 20까지 눌리고, 이웃 갈래를 침범하지 않으며, 갈래 안의 갈아타는 고리는 눌러도 반응하지 않는다', skip: skip != null, (tester) async {
    await _realFont(tester);
    final displays = (await tester.runAsync(() => _packDisplays(const [('n_kobe', 'n_tanigami_kobe_city'), ('n_omiya', 'n_nagoya')])))!;
    var rings = 0;
    for (final display in displays) {
      final tapped = <int>[];
      await tester.pumpWidget(TranslationProvider(
        child: MaterialApp(
          theme: appTheme(Brightness.light),
          home: Material(child: SingleChildScrollView(child: SizedBox(width: 352, child: RouteFigure(display: display, current: 0, onBranch: tapped.add)))),
        ),
      ));
      await tester.pumpAndSettle();
      final geo = FigureGeometry.build(tester.element(find.byType(RouteFigure)), display, 0, 352);
      for (final branch in display.tree.branches) {
        if (branch.bundle != null || branch.loop) continue;
        final x = geo.bars[branch.id]!.cutX;
        final rect = geo.hits[branch.id]!.first;
        final near = [
          for (final other in display.tree.branches)
            if (other.id != branch.id && other.top < branch.top + 1 && branch.top + 1 <= other.bottom && !other.loop) geo.bars[other.id]!.cutX,
        ].where((o) => (o - x).abs() < 40);
        for (final other in display.tree.branches) {
          if (other.id == branch.id || other.top != branch.top || other.loop) continue;
          final o = geo.bars[other.id]!.cutX;
          expect(rect.left < o + 11 && o - 11 < rect.right, isFalse, reason: '갈래 ${branch.id}가 ${other.id}의 막대를 덮음');
        }
        if (near.isEmpty) {
          expect(rect.left, lessThanOrEqualTo(math.max(0, x - 20)), reason: '갈래 ${branch.id}');
          expect(rect.right, greaterThanOrEqualTo(x + 20), reason: '갈래 ${branch.id}');
        }
      }
      for (final branch in display.tree.branches) {
        for (var i = 0; i < geo.bars[branch.id]!.rings.length; i++) {
          rings++;
          await tester.ensureVisible(find.byKey(ValueKey('figure-ring-${branch.id}-$i')));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(ValueKey('figure-ring-${branch.id}-$i')));
          expect(tapped, isEmpty, reason: '갈래 ${branch.id} 고리 $i');
        }
      }
    }
    expect(rings, greaterThan(0));
  });

  testWidgets('손으로 넘긴 자리는 고른 경로가 그대로면 건드리지 않고, 경로를 바꾸면 그 경로의 자리로 옮긴다', skip: skip != null, (tester) async {
    await _realFont(tester);
    final display = (await tester.runAsync(() => _packDisplays(const [('n_omiya', 'n_nagoya')], language: 'en')))!.single;
    final current = await _pump(tester, display, Brightness.light, width: 292);
    final sideways = find.descendant(of: find.byKey(const ValueKey('figure-h')), matching: find.byType(Scrollable));
    double offset() => tester.state<ScrollableState>(sideways).position.pixels;
    final starts = <double>{};
    for (final c in [for (var i = 0; i < display.choices.length; i++) i, 0]) {
      current.value = c;
      await tester.pumpAndSettle();
      final geo = FigureGeometry.build(tester.element(find.byType(RouteFigure)), display, c, 292);
      expect(offset(), closeTo(geo.start!, .5), reason: '후보 $c');
      starts.add(offset());
    }
    expect(starts.length, greaterThan(1));
    final now = offset();
    await tester.drag(find.byKey(const ValueKey('figure-h')), Offset(now > 40 ? 40 : -40, 0), warnIfMissed: false);
    await tester.pumpAndSettle();
    final dragged = offset();
    expect(dragged, isNot(now));
    await tester.pumpWidget(tester.widget(find.byType(TranslationProvider)));
    await tester.pumpAndSettle();
    expect(offset(), dragged);
  });

  // 갈아타는 곳이 많은 갈래가 짧은 선에 서면 고리 자리의 위아래 끝이 어긋나 그리다 멈췄다. 그러면 그 뒤에 그리는 것이 모두 밀린다
  // (飯田橋→周防佐山 등 앞의 셋). 무작위 여정은 다른 그림에서 같은 일이 없는지 본다
  testWidgets('실제 여정의 미니 그림·펼친 그림은 후보를 바꾸는 동안에도 끝까지 그려진다', skip: skip != null, (tester) async {
    await _realFont(tester);
    LocaleSettings.setLocaleSync(AppLocale.ko);
    final displays = (await tester.runAsync(() => _packDisplays(
        const [('n_iidabashi_toden', 'n_suo_sayama'), ('n_chikuni', 'n_nakama'), ('n_akagi_tobu', 'n_gotomachi')], random: 24)))!;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final failed = <String>[];
    for (final (width, scale) in const [(320.0, maxTextScale), (390.0, 1.0)]) {
      tester.view.physicalSize = Size(width, 9000);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      for (final display in displays) {
        for (final current in [null, for (final choice in display.choices) choice.index]) {
          await tester.pumpWidget(TranslationProvider(
            child: MaterialApp(
              theme: appTheme(Brightness.light),
              home: Material(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: SingleChildScrollView(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      FigureEntry(display: display, current: current, onTap: () {}),
                      RouteFigure(display: display, current: current, onBranch: (_) {}),
                    ]),
                  ),
                ),
              ),
            ),
          ));
          for (final ms in [100, 400]) {
            await tester.pump(Duration(milliseconds: ms));
          }
          if (tester.takeException() case final problem?) {
            failed.add('${display.choices.first.labels.first.from}→${display.choices.first.labels.last.to} $current $width×$scale: $problem');
          }
        }
      }
    }
    expect(failed, isEmpty);
  });

  test('미니 그림의 고리는 선이 아무리 짧고 묶음이 많아도 차례대로 떨어져 선다', () {
    final dice = math.Random(1);
    for (var n = 1; n <= 40; n++) {
      for (var k = 0; k < 50; k++) {
        final length = 0.01 + dice.nextDouble() * 400;
        final meters = [for (var i = 0; i < n; i++) dice.nextBool() ? dice.nextInt(300) : dice.nextInt(300000)];
        final cuts = miniCuts(length, meters);
        expect(cuts, hasLength(n - 1));
        final apart = math.min(9.0, length / (n + 1));
        final ends = [0.0, ...cuts, length];
        for (var i = 0; i + 1 < ends.length; i++) {
          expect(ends[i + 1] - ends[i], greaterThan(n == 1 ? 0 : apart - 1e-9), reason: '$length $meters');
        }
      }
    }
  });

  testWidgets('펼친 그림의 화면 읽기: 갈래마다 한 자리이고 두 끝 역·노선·거리를 읽으며, 실행하면 갈래를 누른 것과 같다', (tester) async {
    final handle = tester.ensureSemantics();
    final display = (await tester.runAsync(_display))!;
    LocaleSettings.setLocaleSync(AppLocale.ko);
    final tapped = <int>[];
    await tester.pumpWidget(TranslationProvider(
      child: MaterialApp(
        theme: appTheme(Brightness.light),
        home: Material(child: SingleChildScrollView(child: RouteFigure(display: display, current: 0, onBranch: tapped.add))),
      ),
    ));
    await tester.pumpAndSettle();
    final read = <SemanticsNode>[];
    void walk(SemanticsNode node) {
      final data = node.getSemanticsData();
      if (data.label.isNotEmpty || data.hasAction(SemanticsAction.tap)) read.add(node);
      node.visitChildren((child) {
        walk(child);
        return true;
      });
    }

    walk(tester.getSemantics(find.byType(Material).first));
    final branches = display.tree.branches;
    expect(read, hasLength(branches.length));
    final on = display.pathOf(0)!.toSet();
    for (final branch in branches) {
      final data = tester.getSemantics(find.byKey(ValueKey('figure-hit-${branch.id}'))).getSemanticsData();
      final runs = display.runsOf(branch.id, current: 0);
      expect(data.label, stringContainsInOrder([
        display.nameOf(runs.first.from),
        display.nameOf(runs.last.to),
        for (final run in runs) run.name,
        ' km',
      ]));
      expect(data.hasAction(SemanticsAction.tap), isTrue);
      expect(data.flagsCollection.isSelected == ui.Tristate.isTrue, on.contains(branch.id));
      tester.semantics.tap(find.semantics.byLabel(data.label));
      expect(tapped.last, branch.id);
    }
    handle.dispose();
  });

  test('노선 이름: 짧은 이름을 쓰고, 같은 이름의 다른 노선이 한 화면에 함께 있을 때만 계통을 덧붙인다', () {
    final alone = LineNaming(const [(lineId: 'l1', name: '도호쿠 본선'), (lineId: 'l1', name: '도호쿠 본선'), (lineId: 'l2', name: '조반선')]);
    expect(alone.of('도호쿠 본선', '도쿄~아오모리'), '도호쿠 본선');
    final twins = LineNaming(const [(lineId: 'l1', name: '미나토선'), (lineId: 'l2', name: '미나토선')]);
    expect(twins.of('미나토선', '항구~시내'), '미나토선(항구~시내)');
    expect(twins.of('미나토선', null), '미나토선');
  });
}
