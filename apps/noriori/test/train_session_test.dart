import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/theme/tokens.dart';
import 'package:noriori/app/widgets/pills.dart';
import 'package:noriori/app/widgets/text_rules.dart' show spoken;
import 'package:noriori/features/record/controller/record_session_controller.dart' show DraftUnridable;
import 'package:noriori/features/record/controller/service_session_controller.dart' show ServiceUnridable;
import 'package:noriori/features/record/controller/train_session_controller.dart';
import 'package:noriori/features/record/ui/journey_screen.dart';
import 'package:noriori/features/record/ui/ride_ticket.dart';
import 'package:noriori/features/record/ui/route_strip.dart';
import 'package:noriori/features/record/ui/session_date.dart';
import 'package:noriori/features/record/ui/stop_row.dart';
import 'package:noriori/features/record/ui/train_session_screen.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart' show NameBook;

import 'real_pack_rig.dart';
import 'station_rig.dart';

/// 열차로 기록 화면 (`/train/:id`, DESIGN §2.13·§8.5)을 실제 판으로 본다.
void main() {
  late RealPack rig;
  setUpAll(() async {
    if (noPack == null) rig = await RealPack.open();
  });
  tearDownAll(() async {
    if (noPack == null) await rig.close();
  });

  /// [at]을 지도 위에 열고 [body]를 돌린다. 실패해도 앱을 닫는다(닫지 않으면 DB 닫기가 끝나지 않는다).
  Future<void> open(WidgetTester tester, String at, Future<void> Function(StationApp app) body,
      {AppLocale locale = AppLocale.ko, Size size = const Size(390, 844), double scale = 1}) async {
    final app = await pumpStationApp(tester, rig, locale: locale, size: size, scale: scale);
    try {
      unawaited(app.router.push<void>(at));
      await app.settle();
      await body(app);
    } finally {
      await app.close();
    }
  }

  TrainSessionState stateOf(StationApp app) => app.container.read(trainSessionProvider);

  Finder row(String name) => find.byWidgetPredicate((widget) => widget is PickStopRow && widget.name == name);

  /// 이름이 [name]인 역 줄을 누른다. 화면 밖이면 그 줄까지 옮긴다.
  Future<void> tapStop(StationApp app, String name) async {
    final list = find.descendant(of: find.byType(TrainSessionScreen), matching: find.byType(ListView)).last;
    final scroll = find.descendant(of: list, matching: find.byType(Scrollable)).first;
    if (row(name).evaluate().isEmpty) {
      app.tester.state<ScrollableState>(scroll).position.jumpTo(0);
      await app.settle(2);
      await app.tester.scrollUntilVisible(row(name), 200, scrollable: scroll);
    }
    await app.tester.ensureVisible(row(name));
    await app.settle(2);
    await app.tester.tap(row(name));
    await app.settle(4);
  }

  /// 화면에 보이는 글. 줄바꿈용 이음표는 빼고 견준다.
  Finder shown(String text, {bool exact = false}) => find.byWidgetPredicate((widget) {
        final data = widget is Text ? widget.data ?? widget.textSpan?.toPlainText() : null;
        return data != null && (exact ? spoken(data) == text : spoken(data).contains(text));
      });
  Finder pill(String text) => find.byWidgetPredicate((widget) => widget is FilterPill && widget.label.contains(text));
  Finder save() => find.byKey(const ValueKey('train-save'));
  final blocked = find.byKey(const ValueKey('train-date-blocked'));
  final caution = find.byKey(const ValueKey('train-date-note'));
  final notice = find.byKey(const ValueKey('train-notice'));
  bool canSave(WidgetTester tester) => tester.widget<FilledButton>(save()).onPressed != null;
  String saveText(WidgetTester tester) => tester.widget<Text>(find.descendant(of: save(), matching: find.byType(Text))).data!;

  /// 저장된 기록을 모두 읽는다.
  Future<List<Ride>> savedRides(StationApp app) async => (await app.tester.runAsync(() async {
        final records = rig.session.records;
        final found = <Ride>[];
        for (final item in await app.container.read(recordQueriesProvider).watchRides().first) {
          final ride = await records.ride(item.rideId);
          if (ride != null) found.add(ride);
        }
        return found;
      }))!;

  testWidgets('하루카: 종별과 구간을 머리글에 적고, 「전 구간」과 저장의 두 번 누름으로 기록 하나를 남긴다', (tester) async {
    await open(tester, '/train/nt_haruka', (app) async {
    expect(shown('하루카', exact: true), findsOneWidget);
    expect(find.descendant(of: find.byType(AppBar), matching: find.byWidgetPredicate((w) => w is KindTag && w.label == '특급')), findsOneWidget);
    expect(shown('JR 서일본 · 야스–간사이 공항'), findsOneWidget);
    expect(shown('JR 동일본'), findsNothing);
    expect(shown('일부 정차', exact: true), findsWidgets);
    expect(canSave(tester), isFalse);
    await tester.tap(pill('전 구간'));
    await app.settle(6);
    expect(pill('전 구간'), findsNothing);
    expect(find.byType(RouteStrip), findsOneWidget);
    expect(shown('같은 열차로 직통'), findsOneWidget);
    // 펼치면 梅田貨物線(吹田貨物ターミナル～福島) 같은 지선까지 노선마다의 거리다
    expect(shown('스이타 화물 터미널~후쿠시마'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('train-route')));
    await app.settle(2);
    final opened = find.byKey(const ValueKey('train-route'));
    expect(find.descendant(of: opened, matching: shown('스이타 화물 터미널~후쿠시마')), findsOneWidget);
    // 본선과 지선이 한 줄이라 펼친 줄의 수가 「노선 n」이다
    expect(find.descendant(of: opened, matching: shown('도카이도 본선', exact: true)), findsOneWidget);
    expect(find.descendant(of: opened, matching: shown('노선 ${tester.widgetList(find.descendant(of: opened, matching: shown(' km'))).length - 1}개')), findsOneWidget);
    expect(shown('환승'), findsNothing);
    await tester.tap(save());
    await app.settle();
    // 승차권 한 장에 열차 이름이 보이고 화면이 닫힌다
    expect(find.byType(RideTicket), findsOneWidget);
    expect(find.descendant(of: find.byType(RideTicket), matching: shown('하루카')), findsWidgets);
    expect(find.byType(TrainSessionScreen), findsNothing);
    final rides = await savedRides(app);
    expect(rides, hasLength(1));
    expect(rides.single.namedTrainId?.value, 'nt_haruka');
    expect(rides.single.legs.length, greaterThan(3));
    expect(rides.single.tripId, isNull);
    expect(rides.single.journeyId, isNull);
    expect(rides.single.serviceId, isNull);
    });
  }, skip: noPack != null);

  testWidgets('이름 아래의 회사 이름은 이름 책이 바뀌면 따라 바뀐다', skip: noPack != null, (tester) async {
    final app = await pumpStationApp(tester, rig);
    try {
      unawaited(app.router.push<void>('/train/nt_haruka'));
      await app.settle();
      expect(shown('JR 서일본'), findsWidgets);
      final book = rig.book;
      app.container.read(rigBookProvider.notifier).put(NameBook(
          lines: book.lines,
          routes: book.routes,
          operators: {for (final id in book.operators.keys) id: '바뀐 회사'},
          lineRows: book.lineRows,
          members: book.members,
          languages: book.languages,
          floor: book.floor));
      await app.settle(4);
      expect(shown('바뀐 회사'), findsWidgets);
      expect(shown('JR 서일본'), findsNothing);
    } finally {
      await app.close();
    }
  });

  testWidgets('오도리코: 끝이 갈리는 갈래를 칩으로 바꾸고, 두 갈래에 다 있는 역은 고른 채로 둔다', (tester) async {
    await open(tester, '/train/nt_odoriko', (app) async {
      final labels = [for (final w in tester.widgetList<FilterPill>(find.descendant(of: find.byKey(const ValueKey('train-branches')), matching: find.byType(FilterPill)))) w.label];
      expect(labels, ['도쿄–이즈큐시모다', '도쿄–슈젠지', '이케부쿠로–이즈큐시모다']);
      await tapStop(app, '도쿄');
      await tapStop(app, '아타미');
      expect(stateOf(app).legs, isNotNull);
      await tester.tap(pill('도쿄–슈젠지'));
      await app.settle(4);
      expect(stateOf(app).branch, 1);
      expect(stateOf(app).rows[stateOf(app).from!].node, 'n_tokyo');
      expect(stateOf(app).rows[stateOf(app).to!].node, 'n_atami');
      await tapStop(app, '슈젠지');
      // 두 역을 고른 뒤의 누름은 새 출발역이다
      expect(stateOf(app).rows[stateOf(app).from!].node, 'n_shuzenji');
      expect(stateOf(app).to, isNull);
      // 이 갈래에만 있는 역은 바꾸면 풀린다
      await tester.tap(pill('도쿄–이즈큐시모다').first);
      await app.settle(4);
      expect(stateOf(app).from, isNull);
    });
  }, skip: noPack != null);

  for (final (id, from, to, options) in const [
    ('nt_shonan', '오다와라', '도쿄', ['본선 · 83.9 km', '화물선 경유 · 87.8 km']),
    ('nt_special_rapid_west', '교토', '츠루가', ['코세이선 경유 · 94.1 km', '마이바라 경유 · 113.6 km']),
  ]) {
    testWidgets('$id: 법적 선로가 둘이면 기본값 없이 묻고 고르기 전에는 저장하지 않는다', (tester) async {
      await open(tester, '/train/$id', (app) async {
        await tapStop(app, from);
        await tapStop(app, to);
        final ways = find.descendant(of: find.byKey(const ValueKey('train-ways')), matching: find.byType(FilterPill));
        expect([for (final w in tester.widgetList<FilterPill>(ways)) w.label], options);
        expect([for (final w in tester.widgetList<FilterPill>(ways)) w.selected], everyElement(isFalse));
        expect(canSave(tester), isFalse);
        expect(saveText(tester), '경로 선택');
        expect(find.byType(RouteStrip), findsNothing);
        await tester.tap(ways.last);
        await app.settle(4);
        expect(canSave(tester), isTrue);
        expect(saveText(tester), isNot('경로 선택'));
        expect(find.byType(RouteStrip), findsOneWidget);
      });
    }, skip: noPack != null);
  }

  testWidgets('신쾌속 교토–히메지처럼 선로가 같으면 묻지 않는다', (tester) async {
    await open(tester, '/train/nt_special_rapid_west?from=n_kyoto', (app) async {
      await tapStop(app, '히메지');
      expect(find.byKey(const ValueKey('train-ways')), findsNothing);
      expect(stateOf(app).meters, 130700);
      expect(canSave(tester), isTrue);
    });
  }, skip: noPack != null);

  testWidgets('시라사기: 첫 탭은 양방향 역을 모두 고를 수 있고, 둘째 탭의 방향이 선로와 경유지를 정한다', (tester) async {
    await open(tester, '/train/nt_shirasagi', (app) async {
      expect(find.byKey(const ValueKey('train-branches')), findsNothing);
      await tapStop(app, '나고야');
      await tapStop(app, '츠루가');
      final down = stateOf(app);
      expect(shown('신타루이 경유'), findsOneWidget);
      expect(down.legs!.map((leg) => leg.routeId.value), contains('r_tokaido_main_line_ogaki_sekigahara'));
      await tapStop(app, '츠루가');
      await tapStop(app, '나고야');
      final up = stateOf(app);
      expect(shown('신타루이 경유'), findsNothing);
      expect(shown('타루이 경유'), findsOneWidget);
      expect(up.legs!.map((leg) => leg.routeId.value), isNot(contains('r_tokaido_main_line_ogaki_sekigahara')));
      // 갈림이 없는 구간은 경유지를 적지 않는다
      await tapStop(app, '마이바라');
      await tapStop(app, '츠루가');
      expect(shown('경유'), findsNothing);
    });
  }, skip: noPack != null);

  testWidgets('메이한 특급: 단락선으로 지나 남는 선로를 저장 전에 알린다', (tester) async {
    await open(tester, '/train/nt_meihan', (app) async {
      await tester.tap(pill('전 구간'));
      await app.settle(4);
      expect(find.byKey(const ValueKey('train-missed')), findsOneWidget);
      final note = tester.widget<Text>(find.descendant(of: find.byKey(const ValueKey('train-missed')), matching: find.byType(Text)));
      expect(note.semanticsLabel, '킨테츠 오사카선 0.6 km · 킨테츠 나고야선 0.6 km 미승차');
      expect(canSave(tester), isTrue);
    });
  }, skip: noPack != null);

  testWidgets('정차역을 모르는 열차는 지나는 역을 모두 적고 알린다. 끝난 열차는 날짜 모름으로 연다', (tester) async {
    await open(tester, '/train/nt_super_view_odoriko', (app) async {
      expect(find.byKey(const ValueKey('train-stops-unknown')), findsNothing);
      expect(row('유라쿠초'), findsNothing);
      expect(stateOf(app).dateInput, isNull);
    });
    // 옛 판(1961~1970년)은 정차역을 모른다
    await open(tester, '/train/nt_meihan', (app) async {
      expect(find.byKey(const ValueKey('train-stops-unknown')), findsNothing);
      expect(app.container.read(trainSessionProvider.notifier).setDate('1965-05-01'), isFalse);
      await app.settle(4);
      expect(find.byKey(const ValueKey('train-stops-unknown')), findsOneWidget);
      expect([for (final stop in stateOf(app).rows) stop.node], contains('n_imazato_kintetsu'));
    });
    await open(tester, '/train/nt_haruka', (app) async {
      expect(find.byKey(const ValueKey('train-stops-unknown')), findsNothing);
      expect(stateOf(app).dateInput, isNotNull);
    });
  }, skip: noPack != null);

  testWidgets('승차 전용 역은 도착역이 될 수 없고 까닭을 알린다. 거꾸로 가면 하차 전용이다', (tester) async {
    await open(tester, '/train/nt_th_liner', (app) async {
      await tapStop(app, '쿠키');
      expect(shown('승차 전용', exact: true), findsWidgets);
      await tapStop(app, '카스카베');
      expect(stateOf(app).to, isNull);
      expect(shown('승차 전용 · 도착역으로 선택 불가', exact: true), findsOneWidget);
      await tapStop(app, '쿠키');
      await tapStop(app, '에비스');
      expect(shown('하차 전용', exact: true), findsWidgets);
    });
  }, skip: noPack != null);

  testWidgets('같은 역에 두 번 서는 열차(1982년의 오오조라): 줄이 겹치지 않고, 누른 줄과 달린 줄만 고른 것으로 보인다', (tester) async {
    // 화면이 길어야 모든 줄을 한꺼번에 그린다. 열쇠가 겹치면 여기서 터진다
    await open(tester, '/train/nt_ozora', size: const Size(390, 2600), (app) async {
      expect(app.container.read(trainSessionProvider.notifier).setDate('1982-06-01'), isFalse);
      await app.settle(6);
      expect(tester.takeException(), isNull);
      final rows = stateOf(app).rows;
      final airport = [for (final (i, stop) in rows.indexed) if (stop.node == 'n_minami_chitose') i];
      final sapporo = rows.indexWhere((stop) => stop.node == 'n_sapporo');
      expect(airport, [sapporo - 1, sapporo + 1]);
      final drawn = tester.widgetList<PickStopRow>(find.byType(PickStopRow)).toList();
      expect(drawn, hasLength(rows.length));
      expect(drawn.map((row) => row.key).toSet(), hasLength(rows.length));

      Finder at(int index) => find.byWidget(tester.widgetList<PickStopRow>(find.byType(PickStopRow)).elementAt(index));
      Future<void> pick(int from, int to) async {
        app.container.read(trainSessionProvider.notifier).clear();
        await app.settle(2);
        await tester.tap(at(from));
        await app.settle(4);
        await tester.tap(at(to));
        await app.settle(6);
      }

      List<int> where(bool Function(PickStopRow row) test) =>
          [for (final (i, row) in tester.widgetList<PickStopRow>(find.byType(PickStopRow)).indexed) if (test(row)) i];

      // 札幌로 들어가는 길과 되돌아 나오는 길은 서로 다른 줄이다
      for (final (from, to, start, passed) in [
        (airport.first, sapporo, airport.first, const <int>[]),
        (sapporo, airport.last, sapporo, const <int>[]),
        // 釧路로는 札幌에 들르지 않는다. 위의 줄을 눌러도 아래의 줄에서 떠난다
        (airport.first, rows.length - 1, airport.last, [for (var i = airport.last + 1; i < rows.length - 1; i++) i]),
      ]) {
        await pick(from, to);
        expect(tester.takeException(), isNull);
        final reason = '$from→$to';
        expect((stateOf(app).from, stateOf(app).to), (start, to), reason: reason);
        expect(where((row) => row.isFrom), [start], reason: reason);
        expect(where((row) => row.isTo), [to], reason: reason);
        expect(where((row) => row.passing), passed, reason: reason);
        expect(stateOf(app).legs, isNotNull, reason: reason);
      }
    });
  }, skip: noPack != null);

  testWidgets('머리글의 구간은 고른 길을 따른다: 1982년 오오조라의 하코다테 편을 고르면 삿포로–쿠시로로 남지 않는다', (tester) async {
    await open(tester, '/train/nt_ozora', size: const Size(390, 2600), (app) async {
      final controller = app.container.read(trainSessionProvider.notifier);
      expect(controller.setDate('1982-06-01'), isFalse);
      await app.settle(6);
      int at(String node) => stateOf(app).branches.single.rowOf(node)!;
      Future<void> pick(String from, String to) async {
        controller
          ..clear()
          ..tap(at(from))
          ..tap(at(to));
        await app.settle(4);
        expect(stateOf(app).choice, isNotNull, reason: '$from→$to');
      }

      expect(shown('삿포로–쿠시로'), findsOneWidget);
      await pick('n_hakodate', 'n_kushiro_nemuro_main');
      expect(shown('하코다테–쿠시로'), findsOneWidget);
      expect(shown('삿포로–쿠시로'), findsNothing);
      // 거꾸로 달려도 역 목록의 차례로 적는다
      await pick('n_kushiro_nemuro_main', 'n_hakodate');
      expect(shown('하코다테–쿠시로'), findsOneWidget);
      // 대표 구간의 열차로 갈 수 있는 길과 고르기 전은 대표 구간이다
      await pick('n_sapporo', 'n_kushiro_nemuro_main');
      expect(shown('삿포로–쿠시로'), findsOneWidget);
      controller.clear();
      await app.settle(2);
      expect(shown('삿포로–쿠시로'), findsOneWidget);
    });
  }, skip: noPack != null);

  testWidgets('?from=이 출발역을 골라 그 줄까지 옮긴다. 다른 갈래에만 있는 역이면 그 갈래로 연다', (tester) async {
    await open(tester, '/train/nt_special_rapid_west?from=n_himeji', (app) async {
      expect(row('히메지'), findsOneWidget);
      expect(stateOf(app).rows[stateOf(app).from!].node, 'n_himeji');
      expect(tester.getRect(row('히메지')).top, greaterThan(0));
      expect(tester.getRect(row('히메지')).bottom, lessThan(844));
    });
    await open(tester, '/train/nt_odoriko?from=n_shuzenji', (app) async {
      expect(stateOf(app).branch, 1);
      expect(stateOf(app).rows[stateOf(app).from!].node, 'n_shuzenji');
    });
    await open(tester, '/train/nt_none', (app) async {
      expect(find.byType(TrainSessionScreen), findsNothing);
    });
  }, skip: noPack != null);

  testWidgets('목록 끝의 출구는 고른 역을 여러 노선 한 번에 기록으로 가져간다', (tester) async {
    await open(tester, '/train/nt_haruka?from=n_kyoto', (app) async {
      final exit = find.byKey(const ValueKey('train-elsewhere'));
      await tester.scrollUntilVisible(exit, 200, scrollable: find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).last);
      await tester.tap(exit);
      await app.settle();
      final journey = tester.widget<JourneyScreen>(find.byType(JourneyScreen));
      expect(journey.initialFrom, (node: 'n_kyoto', name: '교토'));
      expect(journey.initialTo, isNull);
    });
    // 고른 탑승일도 가져간다. 날짜 모름이면 날짜 모름으로 연다
    for (final date in ['2026-05-05', null]) {
      await open(tester, '/train/nt_haruka?from=n_kyoto', (app) async {
        expect(app.container.read(trainSessionProvider.notifier).setDate(date), isFalse);
        await app.settle(4);
        final exit = find.byKey(const ValueKey('train-elsewhere'));
        await tester.scrollUntilVisible(exit, 200, scrollable: find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).last);
        await tester.tap(exit);
        await app.settle();
        expect(tester.widget<JourneyScreen>(find.byType(JourneyScreen)).initialDate?.value, date);
        expect(find.descendant(of: find.byType(JourneyScreen), matching: shown(date == null ? t.session.dateUnknown : rideDateText(tester.element(find.byType(JourneyScreen)), date, '2026-12-21'))), findsWidgets);
      });
    }
    await open(tester, '/journey?from=n_kyoto&date=어제', (app) async {
      expect(tester.widget<JourneyScreen>(find.byType(JourneyScreen)).initialDate, isNull);
    });
    await open(tester, '/journey?from=n_kyoto&to=n_kansai_airport', (app) async {
      expect(find.byKey(const ValueKey('journey-route-row')), findsOneWidget);
    });
    await open(tester, '/journey?from=n_none', (app) async {
      expect(tester.widget<JourneyScreen>(find.byType(JourneyScreen)).initialFrom, isNull);
    });
  }, skip: noPack != null);

  testWidgets('날짜를 바꾸면 그날의 판으로 다시 펴고, 다니지 않던 날이면 까닭을 적고 저장을 막는다', (tester) async {
    await open(tester, '/train/nt_haruka', (app) async {
      await tapStop(app, '교토');
      await tapStop(app, '간사이 공항');
      final controller = app.container.read(trainSessionProvider.notifier);
      final before = stateOf(app);
      // 梅田貨物線의 大阪駅 地下 승강장이 열리기 전: 오사카에 서지 않던 때도 간사이공항까지는 갔다
      expect(controller.setDate('2020-05-01'), isFalse);
      await app.settle(4);
      expect(stateOf(app).legs, isNotNull);
      expect(stateOf(app).dateInput, '2020-05-01');
      expect(canSave(tester), isTrue);
      expect(blocked, findsNothing);
      // 첫 운행일(1994-09-04) 전날
      expect(controller.setDate('1994-09-03'), isFalse);
      await app.settle(4);
      expect(stateOf(app).dateInput, '1994-09-03');
      expect(canSave(tester), isFalse);
      expect(find.descendant(of: blocked, matching: shown('운행 시작 전 · 저장 불가')), findsOneWidget);
      expect(controller.setDate(before.dateInput), isFalse);
      await app.settle(4);
      expect(blocked, findsNothing);
      expect(canSave(tester), isTrue);
      expect(stateOf(app).meters, before.meters);
    });
  }, skip: noPack != null);

  testWidgets('마지막 호쿠토세이: 다음 날 아침까지 저장하고 그 뒤는 막는다. 막힌 채로는 저장 명령도 거절한다', (tester) async {
    await open(tester, '/train/nt_hokutosei', (app) async {
      // 폐지된 열차는 날짜 모름으로 열린다
      expect(stateOf(app).dateInput, isNull);
      expect(blocked, findsNothing);
      await tester.tap(pill('전 구간'));
      await app.settle(4);
      expect(canSave(tester), isTrue);
      final controller = app.container.read(trainSessionProvider.notifier);
      for (final (date, allowed) in const [('2015-08-22', true), ('2015-08-23', true), ('2015-08-24', false), ('2015', true), ('2016', false)]) {
        controller.setDate(date.length == 4 ? '$date-XX-XX' : date);
        await app.settle(4);
        expect(canSave(tester), allowed, reason: date);
        expect(find.descendant(of: blocked, matching: shown('운행 종료 · 저장 불가')), allowed ? findsNothing : findsOneWidget, reason: date);
      }
      expect(stateOf(app).legs, isNotNull);
      expect(await tester.runAsync(controller.save), isA<ServiceUnridable>());
      expect(await tester.runAsync(controller.draft), isA<DraftUnridable>());
      expect((await savedRides(app)).where((ride) => ride.namedTrainId?.value == 'nt_hokutosei'), isEmpty);
    });
  }, skip: noPack != null);

  testWidgets('첫 운행일이 범위인 열차: 범위 앞은 막고, 범위 안은 확실하지 않다고만 하고, 뒤는 아무 말이 없다', (tester) async {
    for (final (id, before, within, after) in const [
      ('nt_sagami', '1955-03-24', ['1955-03-25', '1955-04-01', '1955-04-19'], '1955-04-20'),
      ('nt_hakone', '1950-02-19', ['1950-02-20', '1950-03-01', '1950-03-24'], '1950-03-25'),
    ]) {
      for (final locale in AppLocale.values) {
        final words = locale.buildSync().train;
        await open(tester, '/train/$id', locale: locale, size: const Size(320, 640), scale: 1.2, (app) async {
          final controller = app.container.read(trainSessionProvider.notifier);
          Future<void> on(String date) async {
            controller.setDate(date);
            await app.settle(4);
            expect(tester.takeException(), isNull, reason: '$id $date $locale');
            // 범위 표기([1955-03-25..1955-04-20])가 글로 새지 않는다
            expect(shown('..'), findsNothing, reason: '$id $date $locale');
            expect(shown('['), findsNothing, reason: '$id $date $locale');
          }

          await on(before);
          expect(stateOf(app).note, TrainDateNote.beforeStart, reason: id);
          expect(find.descendant(of: blocked, matching: shown(words.beforeStart)), findsOneWidget, reason: id);
          for (final date in within) {
            await on(date);
            expect(stateOf(app).note, TrainDateNote.maybe, reason: '$id $date');
            expect(blocked, findsNothing, reason: '$id $date');
            expect(find.descendant(of: caution, matching: shown(words.maybeRunning)), findsOneWidget, reason: '$id $date');
          }
          await on(after);
          expect(stateOf(app).note, TrainDateNote.none, reason: id);
          expect(blocked, findsNothing);
          expect(caution, findsNothing);
          // 다시 오늘로 돌아가면 지금 판이다
          await on('2026-12-21');
        });
      }
    }
  }, skip: noPack != null);

  testWidgets('노조미 1949-12-31: 기준일보다 이른 날도 운행 시작 전이라 막는다', (tester) async {
    await open(tester, '/train/nt_nozomi', (app) async {
      await tapStop(app, '도쿄');
      await tapStop(app, '신오사카');
      expect(canSave(tester), isTrue);
      final controller = app.container.read(trainSessionProvider.notifier);
      for (final date in const ['1949-12-31', '1949-XX-XX', '1940-01-01']) {
        controller.setDate(date);
        await app.settle(4);
        expect(stateOf(app).note, TrainDateNote.beforeStart, reason: date);
        expect(find.descendant(of: blocked, matching: shown('운행 시작 전 · 저장 불가')), findsOneWidget, reason: date);
        expect(canSave(tester), isFalse, reason: date);
        expect(await tester.runAsync(controller.save), isA<ServiceUnridable>(), reason: date);
      }
      expect((await savedRides(app)).where((ride) => ride.namedTrainId?.value == 'nt_nozomi'), isEmpty);
    });
  }, skip: noPack != null);

  testWidgets('날짜 때문에 막혔을 때는 위의 띠만 보이고, 구간을 다시 고르라는 말을 겹쳐 적지 않는다', (tester) async {
    await open(tester, '/train/nt_haruka', (app) async {
      final controller = app.container.read(trainSessionProvider.notifier);
      await tapStop(app, '교토');
      await tapStop(app, '타카츠키');
      // 첫 판(1994년)이 서지 않던 역을 고른 채 첫 운행일 앞으로 간다
      controller.setDate('1990-01-01');
      await app.settle(4);
      final said = stateOf(app).notice;
      expect(blocked, findsOneWidget);
      expect(said, isNotNull);
      expect(notice, findsNothing);
      expect(shown(said!), findsNothing);
      // 막히지 않은 날이면 그 말이 보인다
      controller.setDate('2026-12-01');
      await app.settle(4);
      await tapStop(app, '타카츠키');
      controller.setDate('1995-06-01');
      await app.settle(4);
      expect(blocked, findsNothing);
      expect(notice, findsOneWidget);
    });
  }, skip: noPack != null);

  testWidgets('노선이 하나면 요약은 「노선 1개」까지다', (tester) async {
    for (final (locale, text) in const [(AppLocale.ko, '노선 1개'), (AppLocale.ja, '1路線'), (AppLocale.en, '1 line')]) {
      await open(tester, '/train/nt_special_rapid_west', locale: locale, (app) async {
        final controller = app.container.read(trainSessionProvider.notifier);
        final rows = stateOf(app).rows;
        controller.tap(rows.indexWhere((row) => row.node == 'n_kyoto'));
        controller.tap(rows.indexWhere((row) => row.node == 'n_osaka'));
        await app.settle(4);
        expect(stateOf(app).legs, isNotNull);
        final summary = find.byKey(const ValueKey('train-route'));
        expect(find.descendant(of: summary, matching: shown(text, exact: true)), findsOneWidget, reason: locale.languageCode);
      });
    }
  }, skip: noPack != null);

  testWidgets('시작일을 모르는 열차는 확인된 날 전에도 저장할 수 있고, 저장 단추 위에 경고가 남는다', (tester) async {
    await open(tester, '/train/nt_shinjuku_sazanami', (app) async {
      await tester.tap(pill('전 구간'));
      await app.settle(4);
      expect(caution, findsNothing);
      app.container.read(trainSessionProvider.notifier).setDate('1998-02-10');
      await app.settle(4);
      expect(stateOf(app).note, TrainDateNote.beforeConfirmed);
      expect(blocked, findsNothing);
      expect(caution, findsOneWidget);
      expect(find.descendant(of: caution, matching: shown('확인된 기간보다 앞')), findsOneWidget);
      expect(canSave(tester), isTrue);
      // 스낵바가 아니라 자리가 남는 띠다
      await tester.pump(const Duration(seconds: 30));
      expect(caution, findsOneWidget);
      expect(tester.getRect(caution).bottom, lessThanOrEqualTo(tester.getRect(save()).top));
    });
  }, skip: noPack != null);

  testWidgets('선더버드: 날짜로 판이 바뀌면 없어진 역과 바뀐 경로를 알리고 고른 것을 정리한다', (tester) async {
    await open(tester, '/train/nt_thunderbird', (app) async {
      final controller = app.container.read(trainSessionProvider.notifier);
      String? node(int? row) => row == null ? null : stateOf(app).rows[row].node;
      controller.setDate('2020-02-01');
      await app.settle(4);
      expect(notice, findsNothing);
      final old = stateOf(app).edition;
      await tapStop(app, '오사카');
      await tapStop(app, '카나자와');
      expect(stateOf(app).legs, isNotNull);
      // 호쿠리쿠 신칸센이 쓰루가까지 온 뒤에는 카나자와에 가지 않는다
      expect(controller.setDate('2026-12-01'), isFalse);
      await app.settle(4);
      expect(stateOf(app).edition, isNot(old));
      expect(find.descendant(of: notice, matching: shown('카나자와 정차 없음 · 구간 다시 선택')), findsOneWidget);
      expect(node(stateOf(app).from), 'n_osaka');
      expect(stateOf(app).to, isNull);
      expect(canSave(tester), isFalse);
      // 다시 고르면 알림이 사라진다
      await tapStop(app, '츠루가');
      expect(notice, findsNothing);
      expect(stateOf(app).legs, isNotNull);
      // 옛 판에도 있는 구간은 그대로 남고 알릴 것도 없다
      expect(controller.setDate('2020-02-01'), isFalse);
      await app.settle(4);
      expect((node(stateOf(app).from), node(stateOf(app).to)), ('n_osaka', 'n_tsuruga'));
      expect(stateOf(app).legs, isNotNull);
      expect(notice, findsNothing);
    });
  }, skip: noPack != null);

  testWidgets('오도리코: 이름 아래의 회사와 구간은 고른 갈래의 것이다', (tester) async {
    await open(tester, '/train/nt_odoriko', (app) async {
      expect(shown('JR 동일본 · 이즈큐 · 도쿄–이즈큐시모다'), findsOneWidget);
      await tester.tap(pill('도쿄–슈젠지'));
      await app.settle(4);
      expect(shown('이즈하코네 철도 · 도쿄–슈젠지'), findsOneWidget);
      expect(shown('이즈큐 ·'), findsNothing);
    });
  }, skip: noPack != null);

  testWidgets('신쾌속 교토→츠루가: 고른 길의 역 사이만 탄 것으로 칠한다', (tester) async {
    await open(tester, '/train/nt_special_rapid_west', (app) async {
      await tapStop(app, '교토');
      await tapStop(app, '츠루가');
      expect(stateOf(app).choices, hasLength(2));
      expect(stateOf(app).rail, isEmpty, reason: '길을 고르기 전이다');
      final controller = app.container.read(trainSessionProvider.notifier);
      final rails = <Set<int>>[];
      for (var way = 0; way < 2; way++) {
        controller.choose(way);
        await app.settle(4);
        final state = stateOf(app), rail = state.rail;
        rails.add(rail);
        final stops = {for (final leg in state.legs!) ...[leg.fromNode.value, leg.toNode.value]};
        final kosei = state.legs!.any((leg) => leg.lineId.value == 'l_kosei_line');
        bool painted(String node) => rail.contains(state.rows.indexWhere((row) => row.node == node));
        expect(painted('n_katata'), kosei, reason: '$stops');
        expect(painted('n_omi_hachiman'), !kosei, reason: '$stops');
        // 줄기의 칠도 같은 값이다
        for (final row in tester.widgetList<PickStopRow>(find.byType(PickStopRow))) {
          final at = state.rows.indexWhere((item) => state.names[item.node] == row.name);
          if (at < 0 || at == state.rows.length - 1) continue;
          expect(row.below == AppTokens.light.lineRidden, rail.contains(at), reason: row.name);
        }
      }
      expect(rails.first.intersection(rails.last).length, lessThan(rails.first.length));
    });
  }, skip: noPack != null);

  testWidgets('「+N역」은 그 두 역을 가는 길이 서는 역만 센다. 길마다 수가 다르면 적지 않는다', (tester) async {
    await open(tester, '/train/nt_special_rapid_west?from=n_kyoto', (app) async {
      final controller = app.container.read(trainSessionProvider.notifier);
      final start = stateOf(app);
      final counts = {for (final row in start.away.keys) row: start.stopsAway(row)};
      expect(counts.length, greaterThan(30));
      final seen = <String, Set<int>>{};
      for (final MapEntry(key: row, value: count) in counts.entries) {
        controller.clear();
        expect(controller.tap(start.from!), TrainTap.done);
        expect(controller.tap(row), TrainTap.done);
        final each = <int>{};
        for (var i = 0; i < stateOf(app).choices.length; i++) {
          controller.choose(i);
          each.add(stateOf(app).stops.length - 1);
        }
        seen[start.rows[row].node] = each;
        expect(count, each.length == 1 ? each.single : isNull, reason: start.rows[row].node);
      }
      // 湖西線과 米原의 정차역 수가 다르다
      expect(seen['n_tsuruga'], hasLength(2));
      expect(counts.values.nonNulls, isNotEmpty);
    });
  }, skip: noPack != null);

  testWidgets('영업하지만 고를 수 없는 역은 폐역으로 그리거나 읽지 않는다', (tester) async {
    await open(tester, '/train/nt_th_liner', size: const Size(390, 2400), (app) async {
      await tapStop(app, '쿠키');
      final state = stateOf(app);
      final idle = [for (var i = 0; i < state.rows.length; i++) if (i != state.from && state.open.contains(i) && !state.reaches(i)) state.nameOf(i)];
      expect(idle, isNotEmpty);
      for (final name in idle) {
        final widget = tester.widget<PickStopRow>(row(name));
        expect((widget.open, widget.selectable), (true, false), reason: name);
      }
      final handle = tester.ensureSemantics();
      await app.settle(2);
      final node = tester.getSemantics(row(idle.first));
      expect(node.label, contains(t.session.spokenOpen));
      expect(node.label, isNot(contains(t.session.whyClosed)));
      final title = tester.widget<Text>(find.descendant(of: row(idle.first), matching: find.byType(Text)).first);
      expect(title.style?.color, tester.element(row(idle.first)).tokens.textMuted);
      handle.dispose();
    });
  }, skip: noPack != null);

  testWidgets('그날 선로가 없어 갈래가 없던 날짜에서 다른 날짜로 옮겨도 다시 편다', (tester) async {
    await open(tester, '/train/nt_haruka', (app) async {
      final controller = app.container.read(trainSessionProvider.notifier);
      final date = stateOf(app).dateInput;
      expect(controller.setDate('1900-01-01'), isFalse);
      expect(controller.setDate('1950-01-01'), isFalse);
      await app.settle(4);
      expect(controller.setDate(date), isFalse);
      await app.settle(4);
      expect(stateOf(app).rows, isNotEmpty);
      expect(tester.takeException(), isNull);
    });
  }, skip: noPack != null);

  for (final size in const [Size(320, 568), Size(375, 667)]) {
    testWidgets('노선마다의 거리를 펼쳐도 역 목록의 자리가 남고, 펼친 것을 읽는다 (${size.width.toInt()}×${size.height.toInt()})', (tester) async {
      for (final locale in AppLocale.values) {
        for (final id in const ['nt_haruka', 'nt_shonan', 'nt_meihan']) {
          await open(tester, '/train/$id', (app) async {
            app.container.read(trainSessionProvider.notifier)
              ..pickWhole()
              ..choose(0);
            await app.settle(4);
            final handle = tester.ensureSemantics();
            final route = find.byKey(const ValueKey('train-route'));
            await tester.tap(route);
            await app.settle(4);
            expect(tester.takeException(), isNull, reason: '$id $locale');
            expect(tester.getSize(find.byKey(const ValueKey('train-route-room'))).height, lessThanOrEqualTo(size.height * .3));
            expect(tester.getSemantics(route), isSemantics(isExpanded: true, hasExpandedState: true));
            final list = find.descendant(of: find.byType(TrainSessionScreen), matching: find.byType(ListView)).last;
            expect(tester.getSize(list).height, greaterThan(112), reason: '$id $locale');
            handle.dispose();
          }, locale: locale, size: size, scale: 1.2);
        }
      }
    }, skip: noPack != null);
  }

  for (final locale in AppLocale.values) {
    testWidgets('${locale.languageCode}: 좁은 폭·큰 글자에서도 넘치지 않는다', (tester) async {
      for (final id in const ['nt_haruka', 'nt_special_rapid_west', 'nt_meihan', 'nt_th_liner']) {
        await open(tester, '/train/$id', (app) async {
          app.container.read(trainSessionProvider.notifier).pickWhole();
          await app.settle(4);
          if (find.byKey(const ValueKey('train-route')).evaluate().isNotEmpty) {
            await tester.tap(find.byKey(const ValueKey('train-route')));
            await app.settle(4);
          }
          expect(tester.takeException(), isNull, reason: id);
          expect(shown('nt_'), findsNothing);
        }, locale: locale, size: const Size(320, 640), scale: 1.2);
      }
    }, skip: noPack != null);
  }
}
