import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart' show CameraPosition, CameraUpdate, LatLng;
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/features/map/controller/map_places.dart';
import 'package:noriori/features/map/ui/map_home_screen.dart';
import 'package:noriori/features/map/ui/map_legend_sheet.dart';
import 'package:noriori/features/record/controller/browse_controller.dart';
import 'package:noriori/features/record/controller/journey_controller.dart';
import 'package:noriori/features/record/controller/record_list_controller.dart';
import 'package:noriori/features/record/controller/ride_query_controller.dart';
import 'package:noriori/features/record/ui/journey_screen.dart';
import 'package:noriori/features/record/ui/map_sheets.dart';
import 'package:noriori/features/record/ui/record_list_screen.dart';
import 'package:noriori/features/record/ui/ride_tile.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori/main.dart' as app;
import 'package:noriori_core/noriori_core.dart';

/// v1.1.0 기능을 세 언어로 차례로 띄워 찍는다 (docs/research/v1.1.0-design.md §10 회귀·화면).
///
/// 한 번에 기록 경계 줄, 기록 목록 괄호(탑승일자 내림·오름, 거리), 기록 수정의 끝 역 스위치, 지도의 곧 탈 구간(축소·확대·어두움),
/// 범례, 환승역 팝업의 「이 역을 지난 기록」, 中津(阪急) 시트, 큰 글자. `tools/dev/tour.sh`가 `TOUR_SHOT:` 줄마다 갈무리한다.
///
/// 시험 기록은 앱의 실제 명령(JourneyCommands.save)으로 만들고 끝에 되돌린다. 되돌리기는 삭제 표시를 남기므로
/// 시험용 기기에서만 돌리고, 사용자 기기 상태는 밖에서 사용자 DB 사본으로 되살린다.
/// `--dart-define=V110_LANGS=ko,en`처럼 언어를 고를 수 있다(기본 세 언어).
/// `--dart-define=V110_SCENES=3,4c,9a`처럼 장면을 고를 수 있다(기본 전부). 시험 기록은 장면과 무관하게 늘 넣고 되돌린다.
const _langsDefine = String.fromEnvironment('V110_LANGS');
final _langs = _langsDefine.isEmpty ? const ['ko', 'en', 'ja'] : _langsDefine.split(',');
const _scenesDefine = String.fromEnvironment('V110_SCENES');
final _scenes = _scenesDefine.isEmpty ? null : _scenesDefine.split(',').toSet();

/// 장면 [id]를 찍는가. 번호만 주면(`4`) 그 번호의 갈래 장면(`4a`·`4b`…)도 찍는다
bool _want(String id) => _scenes == null || _scenes!.contains(id) || _scenes!.contains(id.replaceAll(RegExp('[a-z]+\$'), ''));

var _errors = 0;

Future<void> _pumpFor(WidgetTester tester, Duration span) async {
  final end = DateTime.now().add(span);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _wait(WidgetTester tester, bool Function() done, {Duration limit = const Duration(seconds: 60)}) async {
  final end = DateTime.now().add(limit);
  while (!done()) {
    if (DateTime.now().isAfter(end)) fail('$limit 안에 화면이 나오지 않았다');
    await tester.pump(const Duration(milliseconds: 200));
  }
}

/// [before]만큼 기다려 그리기·타일을 마친 뒤 찍게 하고, 밖에서 찍을 시간을 준다.
Future<void> _shot(WidgetTester tester, String name, {Duration before = const Duration(milliseconds: 1200)}) async {
  await _pumpFor(tester, before);
  // ignore: avoid_print
  print('TOUR_SHOT:$name');
  await _pumpFor(tester, const Duration(milliseconds: 2500));
  final ex = tester.takeException();
  if (ex != null) {
    _errors++;
    // ignore: avoid_print
    print('SWEEP_EXCEPTION:$name|${(ex is FlutterError ? ex.toStringDeep() : '$ex').replaceAll('\n', ' ⏎ ')}');
  }
}

/// 화면에서 확인한 사실을 남긴다. tour.sh가 `SWEEP_` 줄을 그대로 보인다
void _check(String name, bool ok, [String detail = '']) {
  // ignore: avoid_print
  print('SWEEP_CHECK:${ok ? 'OK' : 'NG'}:$name${detail.isEmpty ? '' : ' $detail'}');
}

/// 지도는 네이티브 화면이라 위젯 시험의 손가락이 닿지 않는다. 지도 플러그인의 채널로 카메라를 옮기고 누른 자리를 보낸다
final class _MapDriver {
  _MapDriver(this.tester);

  final WidgetTester tester;

  /// 지도 플랫폼 뷰의 그리기 객체. UiKitView 위젯 아래 잎 위젯이 들고 있다
  RenderUiKitView get _render => tester
      .renderObjectList(
        find.descendant(
          of: find.byType(UiKitView, skipOffstage: false),
          matching: find.byWidgetPredicate((_) => true, skipOffstage: false),
          skipOffstage: false,
        ),
      )
      .whereType<RenderUiKitView>()
      .first;

  String get _channel => 'plugins.flutter.io/maplibre_gl_${_render.viewController.id}';

  Size get size => _render.size;

  Future<void> move(double lat, double lon, double zoom) async {
    await MethodChannel(_channel).invokeMethod<Object?>('camera#move', <String, Object?>{
      'cameraUpdate': CameraUpdate.newCameraPosition(CameraPosition(target: LatLng(lat, lon), zoom: zoom)).toJson(),
    });
  }

  /// 지도 가운데를 누른 것처럼 지도 플러그인이 받는 「눌림」을 보낸다. 앱이 실제 층 조회로 무엇이 눌렸는지 가린다
  void tapCenter(double lat, double lon) {
    final data = const StandardMethodCodec().encodeMethodCall(
      MethodCall('map#onMapClick', <String, Object?>{'x': size.width / 2, 'y': size.height / 2, 'lng': lon, 'lat': lat}),
    );
    ui.channelBuffers.push(_channel, data, (_) {});
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('v1.1.0 화면 순회', (tester) async {
    await app.main();
    await _wait(tester, () => find.byType(MapHomeScreen).evaluate().isNotEmpty, limit: const Duration(seconds: 90));
    // 판이 바뀌면 뜨는 안내를 닫는다
    for (var i = 0; i < 25 && find.byType(Dialog).evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    if (find.byType(Dialog).evaluate().isNotEmpty) {
      await tester.tap(find.descendant(of: find.byType(Dialog), matching: find.byType(FilledButton)).last);
      await tester.pump(const Duration(milliseconds: 500));
    }
    final mapContext = tester.element(find.byType(MapHomeScreen));
    final container = ProviderScope.containerOf(mapContext);
    final router = GoRouter.of(mapContext);
    final network = container.read(networkProvider);
    final today = container.read(todayProvider);
    final date = container.read(rideDefaultDateProvider);
    final commands = container.read(journeyCommandsProvider);
    final reader = container.read(packReaderProvider);
    final map = _MapDriver(tester);

    Journey journeyOf(String from, String to, String? day) =>
        findJourney(network, from, to, date: day == null ? null : DateSpan.parse(day), today: today)!;

    Future<List<BoundaryCall>> callsOf(Journey journey) async => [
      for (var i = 0; i + 1 < journey.legs.length; i++)
        judgeBoundaryEarly(network, journey.legs[i], journey.legs[i + 1], day: journey.day, dated: journey.dated) ??
            judgeBoundary(
              network,
              journey.legs[i],
              journey.legs[i + 1],
              linksA: await reader.routeLinks(journey.legs[i].routeId, carryover: journey.day == null),
              linksB: await reader.routeLinks(journey.legs[i + 1].routeId, carryover: journey.day == null),
              day: journey.day,
              dated: journey.dated,
            ),
    ];

    // 1·2: 정해진 경로. 3: 세 노선 이상이고 스위치와 고정이 섞이는 경로를 실제 팩에서 고른다
    const kokura = 'n_kokura', shimonoseki = 'n_shimonoseki';
    const meitetsuNagoya = 'n_meitetsu_nagoya', inuyama = 'n_inuyama';
    var mixed = (from: 'n_shimonoseki', to: 'n_kikugaoka');
    for (final pick in const [
      (from: 'n_shimonoseki', to: 'n_kikugaoka'),
      (from: 'n_shin_shimonoseki', to: 'n_kikugaoka'),
      (from: 'n_koriyama', to: 'n_yonezawa'),
    ]) {
      Journey? journey;
      try {
        journey = findJourney(network, pick.from, pick.to, date: DateSpan.parse(date), today: today);
      } on Object catch (e) {
        _check('경로 후보 ${pick.from}→${pick.to}', false, '$e');
      }
      if (journey == null) continue;
      final calls = await callsOf(journey);
      final lines = journey.legs.map((leg) => leg.lineId).toSet();
      final summary = [for (final call in calls) '${call.kind.name}${call.toggle ? '(토글)' : ''}'].join(',');
      _check(
        '경로 후보 ${pick.from}→${pick.to}',
        lines.length >= 3 && calls.any((c) => c.toggle) && calls.any((c) => !c.toggle),
        '노선 ${lines.join('/')} 경계 $summary',
      );
      if (lines.length >= 3 && calls.any((c) => c.toggle) && calls.any((c) => !c.toggle)) {
        mixed = pick;
        break;
      }
    }

    // 시험 기록: 1은 門司 스위치를 끈 채, 2·3은 화면 기본값 그대로 저장한다 (화면과 같은 값: 토글은 켜짐, 고정은 판정값)
    final made = <Change>[];

    /// 앱의 저장 명령이 거절하면(그날 탈 수 없음) 경로와 날짜를 남기고 null을 준다
    Future<Change?> trySave(String from, String to, String? day, {List<bool>? alight}) async {
      final journey = journeyOf(from, to, day);
      final calls = await callsOf(journey);
      final values = alight ?? [for (final call in calls) call.toggle ? true : call.defaultAlighted];
      final change = await commands.save(journey, title: '$from → $to', date: day, alight: values);
      if (change == null) {
        _check(
          '저장 거절 $from→$to $day',
          false,
          'day=${journey.day?.raw} dated=${journey.dated} 구간 ${journey.legs.map((l) => '${l.routeId}:${l.from}→${l.to}').join(',')}',
        );
        return null;
      }
      made.add(change);
      await _pumpFor(tester, const Duration(milliseconds: 300));
      return change;
    }

    Future<Change> save(String from, String to, String? day, {List<bool>? alight}) async => (await trySave(from, to, day, alight: alight))!;

    // 2·3은 하루·이틀 앞 날짜로 두어 탑승일자 오름·내림에서 묶음 차례가 바뀌는 것이 보이게 한다
    String daysBefore(int n) {
      final d = DateTime.utc(
        int.parse(date.substring(0, 4)),
        int.parse(date.substring(5, 7)),
        int.parse(date.substring(8, 10)),
      ).subtract(Duration(days: n));
      return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    }

    final first = await save(kokura, shimonoseki, date, alight: [false]);
    await save(meitetsuNagoya, inuyama, daysBefore(1));
    await save(mixed.from, mixed.to, daysBefore(2));
    final kokuraMoji = first.after.whereType<Ride>().firstWhere((ride) => ride.legs.first.fromNode.value == kokura);
    _check(
      '小倉→門司 기록 toAlighted=false',
      !kokuraMoji.toAlighted,
      kokuraMoji.legs.map((l) => '${l.fromNode.value}→${l.toNode.value}').join(','),
    );
    final planDate = DateTime.utc(
      int.parse(today.substring(0, 4)),
      int.parse(today.substring(5, 7)),
      int.parse(today.substring(8, 10)),
    ).add(const Duration(days: 30));
    final planDay =
        '${planDate.year.toString().padLeft(4, '0')}-${planDate.month.toString().padLeft(2, '0')}-${planDate.day.toString().padLeft(2, '0')}';

    // 지도의 기준 자리
    final places = container.read(mapPlacesProvider);
    final kokuraAt = (await places.positionOf(kokura))!;
    final nakatsuAt = (await places.positionOf('n_nakatsu_hankyu'))!;

    Future<void> openJourney(String from, String to) async {
      final names = container.read(stationNameProvider);
      final screen = JourneyScreen(
        initialFrom: (node: from, name: await names(from) ?? from),
        initialTo: (node: to, name: await names(to) ?? to),
      );
      unawaited(
        Navigator.of(
          tester.element(find.byType(MapHomeScreen, skipOffstage: false)),
          rootNavigator: true,
        ).push(MaterialPageRoute<void>(builder: (_) => screen)),
      );
      await _wait(tester, () => find.byType(JourneyScreen).evaluate().isNotEmpty);
      // 경계 판정을 읽는 동안의 작은 진행 표시가 사라질 때까지
      await _pumpFor(tester, const Duration(milliseconds: 600));
      await _wait(
        tester,
        () => find.descendant(of: find.byType(JourneyScreen), matching: find.byType(CircularProgressIndicator)).evaluate().isEmpty,
      );
    }

    Future<void> closeJourney() async {
      Navigator.of(tester.element(find.byType(JourneyScreen))).pop();
      await _pumpFor(tester, const Duration(milliseconds: 600));
    }

    /// 지도 위에 뜬 시트·노선 고르기를 닫는다
    Future<void> closePopups() async {
      for (final type in [BottomSheet, LinePicker]) {
        final found = find.byType(type).evaluate();
        if (found.isNotEmpty) {
          Navigator.of(found.first).pop();
          await _pumpFor(tester, const Duration(milliseconds: 500));
        }
      }
    }

    Future<void> showRides(RideSort sort) async {
      router.go('/record');
      container.read(recordViewProvider.notifier).set(RecordView.rides);
      container.read(rideQueryProvider(RideScope.home).notifier).setSort(sort);
      await _wait(tester, () => find.byType(RideTile).evaluate().isNotEmpty);
    }

    for (final lang in _langs) {
      final locale = AppLocale.values.firstWhere((l) => l.languageCode == lang);
      await container.read(languageProvider.notifier).set(locale);
      await _pumpFor(tester, const Duration(seconds: 2));
      final t = locale.translations;

      // 1. 小倉→下関: 門司 경계는 스위치 켜짐 + 「직통 가능」
      if (_want('1')) {
        await openJourney(kokura, shimonoseki);
        final switches = tester.widgetList<Switch>(find.descendant(of: find.byType(JourneyScreen), matching: find.byType(Switch)));
        _check('$lang 1 門司 스위치 켜짐', switches.length == 1 && switches.single.value, '스위치 ${switches.length}개');
        _check('$lang 1 직통 가능 표시', find.text(t.journey.boundaryThrough).evaluate().isNotEmpty);
        await _shot(tester, '${lang}_01_journey_kokura_shimonoseki');
        await closeJourney();
      }

      // 2. 名鉄名古屋→犬山: 枇杷島分岐点 「통과」 고정
      if (_want('2')) {
        await openJourney(meitetsuNagoya, inuyama);
        _check(
          '$lang 2 통과 고정',
          find.text(t.journey.boundaryPassed).evaluate().isNotEmpty &&
              find.descendant(of: find.byType(JourneyScreen), matching: find.byType(Switch)).evaluate().isEmpty,
        );
        await _shot(tester, '${lang}_02_journey_meitetsu_inuyama');
        await closeJourney();
      }

      // 3. 세 노선 이상, 스위치와 고정이 섞임. 다른 노드라도 이름이 같은 경계는 이름을 한 번만 적는다
      if (_want('3')) {
        await openJourney(mixed.from, mixed.to);
        final mixedSwitches = find.descendant(of: find.byType(JourneyScreen), matching: find.byType(Switch)).evaluate().length;
        _check('$lang 3 섞임', mixedSwitches > 0 && find.text(t.journey.boundaryTransfer).evaluate().isNotEmpty, '스위치 $mixedSwitches개');
        final doubled = [
          for (final text in tester.widgetList<Text>(find.descendant(of: find.byType(JourneyScreen), matching: find.byType(Text))))
            if (text.data case final data? when RegExp(r'^(.+) → \1$').hasMatch(data)) data,
        ];
        _check('$lang 3 같은 이름 두 번 없음', doubled.isEmpty, doubled.join(' / '));
        await _shot(tester, '${lang}_03_journey_mixed');
        await closeJourney();
      }

      // 4. 기록 목록(탑승일자 내림·오름): 「[」 괄호 묶음. c는 고르기 모드(괄호 가로 표시와 체크 상자 사이)
      if (_want('4a')) {
        await showRides(const RideSort());
        await _shot(tester, '${lang}_04a_list_ridedate_desc');
      }
      if (_want('4b')) {
        await showRides(const RideSort(descending: false));
        await _shot(tester, '${lang}_04b_list_ridedate_asc');
      }
      if (_want('4c')) {
        await showRides(const RideSort());
        await tester.longPress(find.byType(RideTile).first);
        await _pumpFor(tester, const Duration(milliseconds: 600));
        _check('$lang 4c 고르기 모드', find.byType(Checkbox).evaluate().isNotEmpty);
        await _shot(tester, '${lang}_04c_list_picking');
        await tester.tap(find.byIcon(Icons.close).first);
        await _pumpFor(tester, const Duration(milliseconds: 600));
      }

      // 5. 거리 정렬: 괄호 풀림
      if (_want('5')) {
        await showRides(const RideSort(key: RideSortKey.distance));
        await _shot(tester, '${lang}_05_list_distance');
        await showRides(const RideSort());
      }

      // 6. 小倉→門司 기록 수정: 끝 역 스위치(門司 지나감)
      if (_want('6')) {
        unawaited(router.push('/record/${kokuraMoji.rideId.value}'));
        await _wait(tester, () => find.byType(SwitchListTile).evaluate().length >= 2);
        await tester.ensureVisible(find.byType(SwitchListTile).last);
        final ends = tester.widgetList<SwitchListTile>(find.byType(SwitchListTile)).toList();
        _check('$lang 6 끝 역 스위치 꺼짐', ends.length >= 2 && ends[0].value && !ends[1].value);
        await _shot(tester, '${lang}_06_edit_kokura_moji');
        router.pop();
        await _pumpFor(tester, const Duration(milliseconds: 600));
      }

      // 11. 큰 글자(시스템 2.0, 앱 상한이 1.4로 자른다): 1번 화면과 4번 목록(고르기 머리 줄 포함)
      if (_want('11')) {
        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        await _pumpFor(tester, const Duration(milliseconds: 800));
        await openJourney(kokura, shimonoseki);
        await _shot(tester, '${lang}_11a_bigtext_journey');
        await closeJourney();
        await showRides(const RideSort());
        await tester.longPress(find.byType(RideTile).first);
        await _pumpFor(tester, const Duration(milliseconds: 600));
        _check('$lang 11 고르기 모드', find.byType(Checkbox).evaluate().isNotEmpty);
        await _shot(tester, '${lang}_11b_bigtext_list_picking');
        await tester.tap(find.byIcon(Icons.close).first);
        await _pumpFor(tester, const Duration(milliseconds: 600));
        tester.platformDispatcher.clearTextScaleFactorTestValue();
        await _pumpFor(tester, const Duration(milliseconds: 800));
      }

      // 7. 곧 탈 기록(30일 뒤, 鹿児島本線 小倉→折尾)을 넣고 지도 축소·확대
      Change? plan;
      // 탄 구간(下関·門司)과 한 화면에 들어오는 곳부터 고른다
      for (final (from, to) in const [
        (shimonoseki, 'n_shin_shimonoseki'),
        ('n_moji', 'n_mojiko'),
        (kokura, 'n_orio'),
        ('n_shizuoka', 'n_hamamatsu'),
      ]) {
        plan = await trySave(from, to, planDay);
        if (plan != null) {
          _check('$lang 7 곧 탈 기록 $from→$to $planDay', true);
          break;
        }
      }
      if (lang == _langs.first) {
        // 같은 경로를 오늘 날짜로는 저장할 수 있는가 (거절이 미래 날짜 탓인지 가린다)
        final probe = await trySave(kokura, 'n_orio', date);
        _check('오늘 날짜 小倉→折尾 저장', probe != null);
        if (probe != null) {
          await commands.undo(probe);
          made.remove(probe);
        }
      }
      final planStart = plan?.after.whereType<Ride>().first.legs.first.fromNode.value ?? kokura;
      final planAt = (await places.positionOf(planStart))!;
      router.go('/map');
      await _pumpFor(tester, const Duration(seconds: 2));
      if (_want('7')) {
        await map.move(planAt.$1, planAt.$2, 6);
        await _shot(tester, '${lang}_07a_map_planned_z6', before: const Duration(seconds: 6));
        await map.move(planAt.$1, planAt.$2, 13);
        await _shot(tester, '${lang}_07b_map_planned_z13', before: const Duration(seconds: 6));
      }

      // 8. 범례: 곧 탈 구간 견본
      if (_want('8')) {
        await tester.tap(find.byType(MapLegendButton));
        await _wait(tester, () => find.byType(MapLegend).evaluate().isNotEmpty);
        _check('$lang 8 범례 곧 탈 구간', find.textContaining(t.planned.legend).evaluate().isNotEmpty);
        await _shot(tester, '${lang}_08_legend');
        await closePopups();
      }

      // 9. 환승역(小倉) 팝업의 「이 역을 지난 기록」 줄과 그 목록. 기록 줄의 글자는 노선 줄과 같은 자리에서 시작한다
      if (_want('9a') || _want('9b')) {
        await map.move(kokuraAt.$1, kokuraAt.$2, 16);
        await _pumpFor(tester, const Duration(seconds: 5));
        map.tapCenter(kokuraAt.$1, kokuraAt.$2);
        for (var i = 0; i < 30 && find.byType(StationRidesTile).evaluate().isEmpty; i++) {
          await tester.pump(const Duration(milliseconds: 200));
        }
        final viaTap = find.byType(StationRidesTile).evaluate().isNotEmpty;
        if (!viaTap) {
          // 눌린 자리에 역 층이 없으면 라우터와 같은 시트를 같은 값으로 연다
          tester.widget<MapHomeScreen>(find.byType(MapHomeScreen)).onFeature!(
            MapFeature.platform(
              [kokura, 'n_kokura_kitakyushu_urban_monorail'],
              at: Offset(map.size.width / 2, map.size.height / 2),
              hub: true,
              name: await container.read(stationNameProvider)(kokura),
            ),
          );
          await _wait(tester, () => find.byType(StationRidesTile).evaluate().isNotEmpty);
        }
        _check('$lang 9 환승역 팝업', true, viaTap ? '지도 눌림으로 염' : '라우터 시트로 염');
        // 기록 건수는 따로 읽으므로 줄 글자가 나올 때까지 기다린다
        final ridesText = find.descendant(of: find.byType(StationRidesTile), matching: find.byType(Text));
        for (var i = 0; i < 30 && ridesText.evaluate().isEmpty; i++) {
          await tester.pump(const Duration(milliseconds: 200));
        }
        if (find.byType(LinePicker).evaluate().isNotEmpty && ridesText.evaluate().isNotEmpty) {
          // 카드 맨 위 글자(역 이름 또는 첫 노선 줄)와 기록 줄 글자의 왼쪽 시작
          final top = find.descendant(of: find.byType(LinePicker), matching: find.byType(Text)).first;
          final dx = tester.getTopLeft(ridesText.first).dx - tester.getTopLeft(top).dx;
          _check('$lang 9a 기록 줄 글자 시작 = 노선 줄', dx.abs() < 0.5, 'dx=$dx');
        } else {
          _check('$lang 9a 기록 줄', false, '노선 고르기 카드나 기록 줄이 없음');
        }
        await _shot(tester, '${lang}_09a_hub_popup_kokura');
        if (_want('9b')) {
          await tester.tap(find.byType(StationRidesTile));
          await _wait(tester, () => find.byType(FilteredRidesScreen).evaluate().isNotEmpty);
          await _shot(tester, '${lang}_09b_station_rides_kokura');
          router.pop();
          await _pumpFor(tester, const Duration(milliseconds: 800));
        }
        await closePopups();
      }

      // 10. 中津(阪急): 御堂筋線이 환승으로 묶여 있지 않음
      if (_want('10')) {
        router.go('/map');
        await map.move(nakatsuAt.$1, nakatsuAt.$2, 16);
        await _pumpFor(tester, const Duration(seconds: 5));
        map.tapCenter(nakatsuAt.$1, nakatsuAt.$2);
        for (var i = 0; i < 30 && find.byType(BottomSheet).evaluate().isEmpty && find.byType(LinePicker).evaluate().isEmpty; i++) {
          await tester.pump(const Duration(milliseconds: 200));
        }
        final opened = find.byType(BottomSheet).evaluate().isNotEmpty || find.byType(LinePicker).evaluate().isNotEmpty;
        final midosuji = container.read(nameBookProvider).lines['l_midosuji_line'] ?? '御堂筋';
        _check('$lang 10 中津 시트 열림', opened);
        _check('$lang 10 御堂筋線 없음', find.textContaining(midosuji).evaluate().isEmpty, '찾은 이름 $midosuji');
        await _shot(tester, '${lang}_10_nakatsu_hankyu');
        await closePopups();
      }

      // 12. 어두운 테마의 확대 지도
      if (_want('12')) {
        await container.read(themeChoiceProvider.notifier).set(ThemeChoice.dark);
        await _pumpFor(tester, const Duration(seconds: 3));
        await map.move(planAt.$1, planAt.$2, 13);
        await _shot(tester, '${lang}_12_map_dark_z13', before: const Duration(seconds: 6));
        await container.read(themeChoiceProvider.notifier).set(ThemeChoice.system);
        await _pumpFor(tester, const Duration(seconds: 3));
      }

      // 곧 탈 기록은 언어마다 새로 넣으므로 되돌린다
      if (plan != null) {
        await commands.undo(plan);
        made.remove(plan);
      }
      await _pumpFor(tester, const Duration(milliseconds: 500));
    }

    // 시험 기록을 되돌리고 언어를 처음(한국어)으로
    for (final change in made.reversed) {
      await commands.undo(change);
    }
    await container.read(languageProvider.notifier).set(AppLocale.ko);
    await _pumpFor(tester, const Duration(seconds: 1));
    expect(_errors, 0, reason: '그리기 오류 $_errors건 (SWEEP_EXCEPTION 줄)');
  }, timeout: const Timeout(Duration(minutes: 40)));
}
