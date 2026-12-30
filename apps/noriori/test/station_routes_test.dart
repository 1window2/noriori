import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/tokens.dart';
import 'package:noriori/features/record/controller/line_search_controller.dart';
import 'package:noriori/features/record/controller/record_list_controller.dart';
import 'package:noriori/features/record/controller/ride_query_controller.dart' show ridesLocation;
import 'package:noriori/features/record/controller/service_session_controller.dart';
import 'package:noriori/features/record/controller/station_detail_controller.dart';
import 'package:noriori/features/record/ui/continue_sheet.dart';
import 'package:noriori/features/record/ui/line_mark.dart' show colorOfHex;
import 'package:noriori/features/record/ui/service_session_screen.dart';
import 'package:noriori/features/record/ui/station_body.dart';
import 'package:noriori/features/record/ui/station_lines.dart' show StationTrackPainter;
import 'package:noriori/features/record/ui/station_number_mark.dart';
import 'package:noriori/features/record/ui/station_panel.dart';
import 'package:noriori/features/record/ui/station_screen.dart';
import 'package:noriori/features/record/ui/stop_row.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';

import 'real_pack_rig.dart';
import 'shown_text.dart';
import 'station_rig.dart';
import 'whole_words.dart';

// 역 상세 화면(`/station/:id`), 출발역을 고른 운행 계통 입력(`/service/:id?from=`), 역 상세로 드나드는 길 (DESIGN §8.4). 실제 판과 실제 경로로 돈다.

void main() {
  late RealPack rig;
  setUpAll(() async {
    await loadAppFont();
    if (noPack == null) rig = await RealPack.open();
  });
  tearDownAll(() async {
    if (noPack == null) await rig.close();
  });

  final t = AppLocale.ko.buildSync();

  testWidgets('노드·환승역·열람 전용 역을 열고, 없는 ID는 「역 없음」이다', skip: noPack != null, (tester) async {
    final app = await pumpStationApp(tester, rig, size: const Size(390, 3000));
    final hub = rig.network.data.hubs['n_shinjuku']!;
    for (final (id, name) in [('n_hamada', '하마다'), (hub, '신주쿠'), ('a_musashinakamaruko', '무사시나카마루코')]) {
      app.router.go('/station/$id');
      await app.settle();
      expect(find.byType(StationHeader), findsOneWidget, reason: id);
      expect(find.descendant(of: find.byType(StationHeader), matching: findShown(name)), findsOneWidget, reason: id);
      expect(findShown(t.station.missing), findsNothing, reason: id);
    }
    // 열람 전용 역은 방문을 남길 수 없고 지도로 갈 점도 가까운 역뿐이다
    expect(findShown(t.station.visited), findsNothing);
    for (final id in ['n_none', 'sh_none', 'a_none']) {
      app.router.go('/station/$id');
      await app.settle();
      expect(findShown(t.station.missing), findsOneWidget, reason: id);
      expect(find.byTooltip(t.search.showOnMap), findsNothing, reason: id);
      expect(tester.takeException(), isNull);
    }
    await app.close();
  });

  testWidgets('좌표를 모르는 역은 「지도에서 보기」가 없고 역 정보에 위치를 모른다고 적는다', skip: noPack != null, (tester) async {
    final app = await pumpStationApp(tester, rig, size: const Size(390, 3000));
    for (final (id, located) in [('n_louvre_ten', false), ('n_hamada', true)]) {
      app.router.go('/station/$id');
      await app.settle(30);
      expect(find.byTooltip(t.search.showOnMap), located ? findsOneWidget : findsNothing, reason: id);
      expect(findShown(t.station.location), located ? findsNothing : findsOneWidget, reason: id);
      expect(findShown(t.mapSheet.unlocated), located ? findsNothing : findsOneWidget, reason: id);
    }
    await app.close();
    final container = rig.container();
    for (final (text, id, located) in [('ルーブル展', 'n_louvre_ten', false), ('浜田', 'n_hamada', true)]) {
      final keep = container.listen(lineSearchProvider(text), (_, _) {});
      final rows = (await tester.runAsync(() => container.read(lineSearchProvider(text).future)))!;
      expect({for (final row in rows) if (row.id == id) row.hasPosition}, {located}, reason: id);
      keep.close();
    }
    container.dispose();
  });

  testWidgets('「지도에서 보기」는 지도로 가서 접힌 패널을 연다', skip: noPack != null, (tester) async {
    final app = await pumpStationApp(tester, rig, at: '/station/n_hamada');
    await tester.tap(find.byTooltip(t.search.showOnMap));
    await app.settle(30);
    expect(app.path, '/map');
    expect(app.container.read(stationPanelProvider), StationTarget('n_hamada'));
    expect(find.descendant(of: find.byType(StationPanel), matching: findShown('하마다')), findsWidgets);
    await app.close();
  });

  testWidgets('간접환승으로 오간 역은 쌓이지 않는다: A → B → A에서 뒤로 한 번이면 처음이다', skip: noPack != null, (tester) async {
    final app = await pumpStationApp(tester, rig, size: const Size(390, 3000));
    final done = app.router.push<void>('/station/n_osaka');
    await app.settle();
    int depth() => app.router.routerDelegate.currentConfiguration.matches.length;
    final first = depth();
    // 간접환승은 회사가 안내하는 환승(route_link)만이고 도보환승(walk_pair)은 없다
    Future<void> tapTransfer(String node) async {
      final name = (await tester.runAsync(() => app.container.read(stationNameProvider)(node)))!;
      await tester.tap(find.descendant(of: find.byType(StationSections), matching: findShown(name)).first);
      await app.settle();
    }

    await tapTransfer('n_umeda');
    expect(app.path, '/station/n_umeda');
    expect(depth(), first + 1);
    await tapTransfer('n_osaka');
    expect(app.path, '/station/n_osaka');
    expect(depth(), first, reason: '새로 쌓지 않고 돌아갔다');
    app.router.pop();
    await app.settle();
    await done;
    expect(app.path, '/map');
    await app.close();
  });

  testWidgets('/service/:id?from=: 그 역이 출발역으로 골라진 채 열린다. 서지 않는 역이면 고르지 않는다', skip: noPack != null, (tester) async {
    final app = await pumpStationApp(tester, rig);
    final service = rig.network.data.services.firstWhere((s) => s.id == 's_yamanote_loop');
    final done = app.router.push<void>('/service/${service.id}?from=n_shinjuku');
    await app.settle();
    expect(app.container.read(serviceSessionProvider).from?.node, 'n_shinjuku');
    app.router.pop();
    await app.settle();
    await done;
    final other = app.router.push<void>('/service/${service.id}?from=n_hamada');
    await app.settle();
    expect(app.container.read(serviceSessionProvider).stops, isNotEmpty);
    expect(app.container.read(serviceSessionProvider).from, isNull);
    app.router.pop();
    await app.settle();
    await other;
    await app.close();
  });

  testWidgets('운행 계통: 출발역에서 갈 수 없는 역은 흐리고 눌러도 고르지 않으며, 갈 길이 없는 칸은 칠하지 않는다', skip: noPack != null, (tester) async {
    // 나가사키 전차 쇼와마치도리 정류장에서는 아카사코 쪽으로만 탄다
    final app = await pumpStationApp(tester, rig, size: const Size(390, 2400));
    final done = app.router.push<void>('/service/s_nagasaki_1?from=n_showamachidori');
    await app.settle();
    ServiceSessionState state() => app.container.read(serviceSessionProvider);
    final messages = AppLocale.ko.buildSync();
    expect(state().from?.node, 'n_showamachidori');
    final rows = tester.widgetList<PickStopRow>(find.byType(PickStopRow)).toList();
    expect(rows, hasLength(state().stops.length));
    final no = [for (final (i, stop) in state().stops.indexed) if (!state().selects(stop)) i];
    expect(no.length, greaterThan(10));
    for (final (i, row) in rows.indexed) {
      expect(row.selectable, state().open.contains(state().stops[i].node) && !no.contains(i), reason: row.name);
      // 폐역으로 그리지는 않는다
      expect(row.open, state().open.contains(state().stops[i].node), reason: row.name);
    }
    final target = find.byWidget(rows[no.first]);
    await tester.ensureVisible(target);
    await tester.tap(target);
    await app.settle(4);
    expect(state().to, isNull);
    expect(findShown(messages.train.noWay), findsOneWidget);
    // 길이 없는 두 역이 골라져도 레일은 칠하지 않는다
    app.container.read(serviceSessionProvider.notifier).tap(state().stops[no.first]);
    await app.settle(4);
    expect(state().legs, isNull);
    expect([for (var i = 0; i + 1 < state().stops.length; i++) if (state().covers(i)) i], isEmpty);
    expect(tester.widgetList<PickStopRow>(find.byType(PickStopRow)).every((row) => row.below != AppTokens.light.lineRidden), isTrue);
    app.router.pop();
    await app.settle();
    await done;
    await app.close();
  });

  testWidgets('/service/:id?from=: 목록이 그 역으로 옮겨져 출발역이 화면에 보인다. 기록 수정으로 열어도 같다', skip: noPack != null, (tester) async {
    final app = await pumpStationApp(tester, rig);
    final list = find.descendant(of: find.byType(ServiceSessionScreen), matching: find.byType(ListView));
    ServiceSessionState state() => app.container.read(serviceSessionProvider);
    double offset() => tester.state<ScrollableState>(find.descendant(of: list, matching: find.byType(Scrollable))).position.pixels;
    void visible(String node) {
      final name = find.descendant(of: list, matching: findShownWhere((text) => text.startsWith(state().nameOf(node))));
      final view = tester.getRect(list);
      expect(
        [for (final e in name.evaluate()) tester.getRect(find.byWidget(e.widget))].where((r) => r.top >= view.top && r.bottom <= view.bottom),
        isNotEmpty,
        reason: node,
      );
    }

    const service = 's_yamanote_loop';
    var done = app.router.push<void>('/service/$service');
    await app.settle();
    final stops = state().stops;
    expect(offset(), 0, reason: '고르지 않고 열면 맨 위다');
    expect(stops.length, greaterThan(25));
    app.router.pop();
    await app.settle();
    await done;

    // 맨 위, 가운데, 맨 끝의 역. 맨 위 역은 옮길 것이 없다. 고리의 마지막 줄은 첫 역이라 그 앞 줄을 쓴다
    for (final (row, moved) in [(1, false), (stops.length ~/ 2, true), (stops.length - 2, true)]) {
      done = app.router.push<void>('/service/$service?from=${stops[row].node}');
      await app.settle();
      expect(state().from?.node, stops[row].node);
      expect(offset(), moved ? greaterThan(100) : 0, reason: '$row');
      visible(stops[row].node);
      expect(tester.takeException(), isNull);
      app.router.pop();
      await app.settle();
      await done;
    }

    // 기록 수정: 저장된 구간의 출발역으로 옮긴다
    done = app.router.push<void>('/service/$service?from=${stops[18].node}');
    await app.settle();
    app.container.read(serviceSessionProvider.notifier).tap(stops[22]);
    final seed = ServiceEditSeed(legs: state().legs!, dateInput: state().dateInput);
    app.router.pop();
    await app.settle();
    await done;
    final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
    unawaited(navigator.push<void>(MaterialPageRoute(builder: (_) => ServiceSessionScreen(serviceId: service, edit: seed))));
    await app.settle();
    expect(state().from?.node, stops[18].node);
    expect(offset(), greaterThan(100));
    visible(stops[18].node);
    navigator.pop();
    await app.settle();
    await app.close();
  });

  testWidgets('역 상세의 계통 줄은 그 역을 출발역으로 골라 연다. 이름이 같은 계통은 노선 줄이 그 계통을 연다', skip: noPack != null, (tester) async {
    final app = await pumpStationApp(tester, rig, at: '/station/n_shinjuku', size: const Size(390, 3000));
    expect(find.byKey(const ValueKey('station-service-l_yamanote_line-s_yamanote_loop')), findsNothing);
    expect(find.descendant(of: find.byType(StationTop), matching: findShown('야마노테선')), findsOneWidget);
    for (final (key, service) in [('station-line-l_yamanote_line', 's_yamanote_loop'), ('station-service-l_yamanote_line-s_saikyo', 's_saikyo')]) {
      await tester.tap(find.byKey(ValueKey(key)));
      await app.settle();
      expect(app.path, '/service/$service');
      expect(app.container.read(serviceSessionProvider).from?.node, 'n_shinjuku');
      await app.back();
    }
    await app.close();
  });

  testWidgets('모든 역에 서는 계통의 화면에도 옛 역은 없다: 메이테츠 츠시마선의 카나야마바시', skip: noPack != null, (tester) async {
    final app = await pumpStationApp(tester, rig, at: '/service/s_meitetsu_tsushima_jingumae_yatomi?from=n_meitetsu_nagoya');
    final state = app.container.read(serviceSessionProvider);
    expect(state.from?.node, 'n_meitetsu_nagoya');
    expect([for (final stop in state.stops) stop.node], isNot(contains('n_kanayamabashi')));
    expect(state.open, isNot(contains('n_kanayamabashi')));
    expect(state.open, contains('n_kanayama_meitetsu'));
    expect(findShown('카나야마바시'), findsNothing);
    await app.close();
  });

  testWidgets('노선 줄의 띠는 앞에 단 번호와 한 색이고, 옛 번호는 줄에서도 옛 번호로 읽는다', skip: noPack != null, (tester) async {
    final handle = tester.ensureSemantics();
    final app = await pumpStationApp(tester, rig, at: '/station/n_tsurumi', size: const Size(390, 3000));
    final row = find.byKey(const ValueKey('station-line-l_tokaido_main_line'));
    final mark = tester.widget<StationNumberMark>(find.descendant(of: row, matching: find.byType(StationNumberMark)));
    expect(mark.number!.text, 'JK15');
    final strip = tester.widgetList<CustomPaint>(find.descendant(of: row, matching: find.byType(CustomPaint))).map((p) => p.painter).whereType<StationTrackPainter>().single;
    expect(strip.color, colorOfHex(mark.color));
    app.router.go('/station/n_bakkai');
    await app.settle();
    expect(find.bySemanticsLabel(RegExp('^소야 본선, 옛 역 번호 W78')), findsNWidgets(2), reason: '머리글과 노선 줄');
    expect(find.bySemanticsLabel(RegExp('소야 본선, 역 번호 W78')), findsNothing);
    await app.close();
    handle.dispose();
  });

  testWidgets('노선 상세: 역 이름은 역 상세로, 점은 방문 토글이다', skip: noPack != null, (tester) async {
    final app = await pumpStationApp(tester, rig, at: '/line/l_yamanote_line', size: const Size(390, 2400));
    await tester.tap(findShown('신주쿠').first);
    await app.settle();
    expect(app.path, '/station/n_shinjuku');
    await app.close();
  });

  testWidgets('역 방문 목록: 줄은 역 상세로 가고 날짜는 끝의 단추로 고친다', skip: noPack != null, (tester) async {
    final app = await pumpStationApp(tester, rig);
    final change = await tester.runAsync(() => app.container.read(recordCommandsProvider).addVisitNow(node: 'n_hamada', label: '하마다', deviceId: Future.value('d')));
    app.router.go('/record');
    await app.settle();
    await tester.tap(findShownContaining(t.record.view.visits).first);
    await app.settle();
    await tester.tap(find.byTooltip(t.record.visitEdit(name: '하마다')));
    await app.settle();
    expect(find.byType(Dialog), findsOneWidget);
    Navigator.of(tester.element(find.byType(Dialog)), rootNavigator: true).pop();
    await app.settle();
    await tester.tap(findShown('하마다'));
    await app.settle();
    expect(app.path, '/station/n_hamada');
    // 다녀온 역에만 방문 기록 절이 있다
    expect(findShown(t.station.visits), findsOneWidget);
    await tester.runAsync(() => app.container.read(recordCommandsProvider).deleteVisits([for (final v in change!.after.whereType<Visit>()) v.visitId]));
    await app.settle();
    expect(findShown(t.station.visits), findsNothing);
    await app.close();
  });

  testWidgets('역 기준 기록 목록의 위 막대에서 역 상세로 간다', skip: noPack != null, (tester) async {
    final app = await pumpStationApp(tester, rig, at: ridesLocation(station: 'n_hamada', title: '하마다'));
    await tester.tap(find.byTooltip(t.station.open));
    await app.settle();
    expect(app.path, '/station/n_hamada');
    expect(find.byType(StationScreen), findsOneWidget);
    await app.close();
  });

  testWidgets('찾기: 지도 단추는 그 역으로 옮기며 패널을 열고, 줄은 전처럼 기록으로 간다', skip: noPack != null, (tester) async {
    final app = await pumpStationApp(tester, rig);
    unawaited(app.router.push<void>('/search'));
    await app.settle();
    await tester.enterText(find.byType(TextField), '하마다');
    await app.settle();
    await tester.tap(find.byTooltip(t.search.showOnMap).first);
    await app.settle(30);
    expect(app.path, '/map');
    expect(app.container.read(stationPanelProvider), isNotNull);
    expect(find.descendant(of: find.byType(StationPanel), matching: findShown('하마다')), findsWidgets);
    expect(app.map.moves, isNotEmpty);
    await app.close();
  });

  testWidgets('찾기: 계통이 없는 노선은 결과에 없다', skip: noPack != null, (tester) async {
    final app = await pumpStationApp(tester, rig, locale: AppLocale.ja);
    expect(rig.network.routesOfLine('l_yutorito_line_bus'), isEmpty);
    final rows = (await tester.runAsync(() async {
      final keep = app.container.listen(lineSearchProvider('ゆとりーと'), (_, _) {});
      final rows = await app.container.read(lineSearchProvider('ゆとりーと').future);
      keep.close();
      return rows;
    }))!;
    final lines = [for (final row in rows) if (row.kind == 'line') row.lineId];
    expect(lines, isNot(contains('l_yutorito_line_bus')));
    expect(lines, isNotEmpty, reason: '선로를 달리는 노선은 그대로 나온다');
    await app.close();
  });

  testWidgets('안드로이드 뒤로: 통계 → 연도별 → 지도 탭 뒤에도 막히지 않는다', skip: noPack != null, (tester) async {
    final app = await pumpStationApp(tester, rig);
    await tester.tap(find.text(t.tabs.stats));
    await app.settle();
    // 통계 화면의 연도별 줄과 같은 길
    unawaited(app.router.push<void>('/stats/years'));
    await app.settle();
    expect(app.path, '/stats/years');
    await tester.tap(find.text(t.tabs.map));
    await app.settle();
    expect(app.path, '/map');
    expect(find.byType(ContinueSheet), findsOneWidget);
    // 지도는 첫 화면이다. 뒤로가 다른 탭의 화면을 붙들고 있으면 여기서 참이 되고 아무 일도 일어나지 않는다
    expect(await app.back(), isFalse);
    expect(app.path, '/map');
    // 통계 탭의 쌓인 화면은 남아 있고, 거기서는 뒤로가 통계로 간다
    await tester.tap(find.text(t.tabs.stats));
    await app.settle();
    expect(app.path, '/stats/years');
    expect(await app.back(), isTrue);
    expect(app.path, '/stats');
    await app.close();
  });
}
