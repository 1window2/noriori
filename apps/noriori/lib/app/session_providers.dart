import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import '../i18n/strings.g.dart';

/// 지금 세션. 세션 안에서 데이터 팩은 바뀌지 않으므로 화면은 판 교체를 모른다.
final sessionProvider = Provider<AppSession>(
  (ref) => throw UnimplementedError('시작 결과로 덮어쓴다'),
);

/// UUIDv7에 넣는 난수 10바이트.
Uint8List secureRandomBytes() {
  final random = Random.secure();
  return Uint8List.fromList([for (var i = 0; i < 10; i++) random.nextInt(256)]);
}

/// 기기 ID. 처음 쓸 때 만들고 복원으로 옮기지 않는다.
/// 앱을 새 세션으로 다시 연다(받은 데이터 「지금 적용」). 시작 문이 바꿔 끼운다.
final restartProvider = Provider<void Function()>((ref) => () {});

final deviceIdProvider = FutureProvider<String>((ref) {
  final session = ref.watch(sessionProvider);
  return SettingStore(session.db).readOrCreate(
    'device_id',
    () => uuidV7(millis: ref.read(nowProvider)(), randomBytes: secureRandomBytes()),
  );
});

final networkProvider = Provider<Network>(
  (ref) => throw UnimplementedError('시작 결과로 덮어쓴다'),
);

/// 팩이 정한 기준일의 해. 연도별 완주율, 지도의 연도 막대, 날짜 고르기가 여기서 시작한다 (DESIGN §4.6).
final floorYearProvider = Provider<int>((ref) => ref.watch(networkProvider).floorYear);

/// 시작할 때 읽은 이름. 지금 언어 1벌이다.
final initialNameBooksProvider = Provider<Map<AppLocale, NameBook>>(
  (ref) => throw UnimplementedError('시작 결과로 덮어쓴다'),
);

/// 읽어 둔 언어별 이름. 시작 때는 지금 언어만 읽고 나머지는 그 언어를 고를 때 읽는다:
/// 쓰지 않는 2벌까지 읽으면 그만큼 첫 화면이 늦다 (9회차 점검 A10).
final nameBooksProvider = NotifierProvider<NameBooks, Map<AppLocale, NameBook>>(NameBooks.new);

class NameBooks extends Notifier<Map<AppLocale, NameBook>> {
  @override
  Map<AppLocale, NameBook> build() => ref.watch(initialNameBooksProvider);

  /// [locale]의 이름이 없으면 팩에서 읽어 둔다.
  Future<void> ensure(AppLocale locale) async {
    if (state.containsKey(locale)) return;
    final book = await PackReader(ref.read(sessionProvider).db, languages: nameLanguages(locale)).nameBook();
    state = {...state, locale: book};
  }
}

final nameBookProvider = Provider<NameBook>(
  (ref) => ref.watch(nameBooksProvider)[ref.watch(languageProvider)]!,
);

/// 그날의 노선 이름으로 바꾼 이름.
final nameBookOnProvider = Provider.family<NameBook, String?>(
  (ref, day) => ref.watch(nameBookProvider).on(day),
);

/// 지금 세션의 데이터 판.
final editionProvider = Provider<String>(
  (ref) => throw UnimplementedError('시작 결과로 덮어쓴다'),
);

/// 선로 타일 파일.
final railTilesProvider = Provider<String>(
  (ref) => throw UnimplementedError('시작 결과로 덮어쓴다'),
);

/// OSM 선로 타일 파일. 없을 수 있다.
final osmTilesProvider = Provider<String?>((ref) => null);

/// 앱에 넣은 기본 배경과 글리프. 인터넷이 없어도 지도가 그려진다.
final baseTilesProvider = Provider<String?>((ref) => null);
final glyphsProvider = Provider<String?>((ref) => null);

/// 데이터 팩의 규모.
final class PackFacts {
  const PackFacts({required this.stations, required this.lines});

  final int stations;
  final int lines;
}

final packFactsProvider = FutureProvider<PackFacts>(
  (ref) => throw UnimplementedError('시작 결과로 덮어쓴다'),
);

/// 앱 언어에 맞춘 이름 순서. 없는 표기는 일본어로 내려간다.
List<String> nameLanguages(AppLocale locale) => switch (locale) {
      AppLocale.ko => PackReader.koreanFirst,
      AppLocale.en => PackReader.englishFirst,
      AppLocale.ja => PackReader.japaneseFirst,
    };

/// 기기 언어. 세 언어가 아니면 영어다.
AppLocale deviceLanguage(String code) =>
    AppLocale.values.firstWhere((value) => value.languageCode == code, orElse: () => AppLocale.en);

Future<AppLocale?> readLanguage(SettingStore store) async {
  final name = await store.read('language');
  for (final value in AppLocale.values) {
    if (value.languageCode == name) return value;
  }
  return null;
}

/// 시작할 때 정한 언어. 시험에서는 한국어다.
final initialLanguageProvider = Provider<AppLocale>((ref) => AppLocale.ko);

/// 고른 언어를 앱 지원 폴더의 한 줄 파일에도 남긴다. 다음 시작의 첫 화면(「준비하는 중」)이 DB를 열기 전에 그 언어로 뜬다
/// (bootstrap.dart의 writeLanguageMirror). 시험에서는 아무것도 하지 않는다
final languageMirrorProvider = Provider<Future<void> Function(AppLocale language)>((ref) => (_) async {});

/// 설정의 언어. 고르면 문구와 이름이 그 자리에서 바뀐다.
final languageProvider = NotifierProvider<LanguageController, AppLocale>(LanguageController.new);

class LanguageController extends Notifier<AppLocale> {
  /// 마지막으로 고른 차례. 이름을 읽는 동안 다른 언어를 또 고르면 앞의 것은 버린다.
  int _turn = 0;

  @override
  AppLocale build() => ref.watch(initialLanguageProvider);

  /// 그 언어의 이름을 먼저 읽고 문구와 이름을 한 번에 바꾼다. 문구만 먼저 바뀌어 옛 언어의
  /// 노선·회사 이름이 섞여 보이는 틈이 없다.
  Future<void> set(AppLocale next) async {
    final turn = ++_turn;
    await ref.read(nameBooksProvider.notifier).ensure(next);
    if (turn != _turn) return;
    LocaleSettings.setLocaleSync(next);
    state = next;
    await SettingStore(ref.read(sessionProvider).db).write('language', next.languageCode);
    await ref.read(languageMirrorProvider)(next);
  }
}

final packReaderProvider = Provider<PackReader>(
  (ref) => PackReader(ref.watch(sessionProvider).db, languages: nameLanguages(ref.watch(languageProvider))),
);

enum ThemeChoice {
  light(ThemeMode.light),
  dark(ThemeMode.dark),
  system(ThemeMode.system);

  const ThemeChoice(this.mode);

  final ThemeMode mode;
}

/// 시작할 때 읽은 테마. 시험에서는 기본값이다.
final initialThemeProvider = Provider<ThemeChoice>((ref) => ThemeChoice.system);

/// 테마는 라이트·다크·시스템 세 가지다 (DESIGN §7.1).
final themeChoiceProvider = NotifierProvider<ThemeController, ThemeChoice>(ThemeController.new);

Future<ThemeChoice> readThemeChoice(SettingStore store) async {
  final name = await store.read('theme');
  return ThemeChoice.values.firstWhere((value) => value.name == name, orElse: () => ThemeChoice.system);
}

class ThemeController extends Notifier<ThemeChoice> {
  @override
  ThemeChoice build() => ref.watch(initialThemeProvider);

  Future<void> set(ThemeChoice next) async {
    state = next;
    await SettingStore(ref.read(sessionProvider).db).write('theme', next.name);
  }
}

/// 지도 스타일. 플레인은 땅·물·도도부현 경계와 철도만, 일반은 도로와 건물을 더한다 (DESIGN §7.2). 기본은 플레인이다
enum MapStyleChoice { plain, standard }

/// 시작할 때 읽은 지도 스타일. 시험에서는 기본값이다.
final initialMapStyleProvider = Provider<MapStyleChoice>((ref) => MapStyleChoice.plain);

final mapStyleChoiceProvider = NotifierProvider<MapStyleController, MapStyleChoice>(MapStyleController.new);

/// 저장된 지도 스타일. 없거나 모르는 값이면 플레인이다
Future<MapStyleChoice> readMapStyleChoice(SettingStore store) async {
  final name = await store.read('map_style');
  return MapStyleChoice.values.firstWhere((value) => value.name == name, orElse: () => MapStyleChoice.plain);
}

class MapStyleController extends Notifier<MapStyleChoice> {
  @override
  MapStyleChoice build() => ref.watch(initialMapStyleProvider);

  Future<void> set(MapStyleChoice next) async {
    state = next;
    await SettingStore(ref.read(sessionProvider).db).write('map_style', next.name);
  }
}

/// 시작할 때 읽은 표시 설정. 시험에서는 기본값이다.
final initialDisplayOptionsProvider = Provider<DisplayOptions>((ref) => const DisplayOptions());

/// 폐역·폐선 표시는 지도와 기록 화면이 하나다 (DESIGN §8).
final displayOptionsProvider =
    NotifierProvider<DisplayOptionsController, DisplayOptions>(DisplayOptionsController.new);

Future<DisplayOptions> readDisplayOptions(SettingStore store) async {
  Future<bool> flag(String key) async => await store.read(key) != '0';
  return DisplayOptions(
    showClosed: await flag('show_closed'),
    showArchive: await flag('show_archive'),
    showBranches: await flag('show_branches'),
    carryover: await flag('carryover'),
  );
}

final class DisplayOptionsController extends Notifier<DisplayOptions> {
  @override
  DisplayOptions build() => ref.watch(initialDisplayOptionsProvider);

  Future<void> set(DisplayOptions next) async {
    state = next;
    final store = SettingStore(ref.read(sessionProvider).db);
    await store.write('show_closed', next.showClosed ? '1' : '0');
    await store.write('show_archive', next.showArchive ? '1' : '0');
    await store.write('show_branches', next.showBranches ? '1' : '0');
    await store.write('carryover', next.carryover ? '1' : '0');
  }

  Future<void> update({bool? showClosed, bool? showArchive, bool? showBranches, bool? carryover}) => set(
        DisplayOptions(
          showClosed: showClosed ?? state.showClosed,
          showArchive: showArchive ?? state.showArchive,
          showBranches: showBranches ?? state.showBranches,
          carryover: carryover ?? state.carryover,
        ),
      );
}

/// UTC 밀리초. 시험에서 시계를 바꿀 수 있게 둔다.
final nowProvider = Provider<int Function()>(
  (ref) => () => DateTime.now().millisecondsSinceEpoch,
);

/// 앱의 "오늘"은 기기 시간대가 아니라 JST다. 켜 둔 채 자정을 넘기면 다시 계산한다.
final todayProvider = Provider<String>((ref) {
  final now = ref.watch(nowProvider)();
  final midnight = Timer(Duration(milliseconds: millisToNextJstDay(now)), ref.invalidateSelf);
  ref.onDispose(midnight.cancel);
  return jstDate(now);
});

/// 삭제한 기록의 정리 (ARCHITECTURE §3.4). 세션에 한 번 돈다. 자동 백업은 이것이 끝난 뒤에 쓴다:
/// 먼저 쓰면 비우기 전의 내용이 한 번 더 백업에 실린다.
final retentionProvider = FutureProvider<TidyReport>((ref) => ref.watch(sessionProvider).records.tidy());

final recordQueriesProvider = Provider<RecordQueries>(
  (ref) => RecordQueries(ref.watch(sessionProvider).db),
);

/// 기록 목록. 표시 이름까지 붙인 값이다.
final rideSummariesProvider = StreamProvider<List<RideSummary>>((ref) {
  final reader = ref.watch(packReaderProvider);
  return ref.watch(recordQueriesProvider).watchRides().asyncMap(reader.currentNames);
});

/// 통계가 쓰는 기록. 하루까지 아는 기록만 캘린더에 찍는다.
/// 예정 기록(「곧 탈 구간」)은 넣지 않는다: 활동·해 화면이 앞날의 해나 달로 열리지 않는다 (DESIGN §5.5).
final rideDaysProvider = Provider<AsyncValue<List<RideDay>>>((ref) {
  final today = ref.watch(todayProvider);
  return ref.watch(rideSummariesProvider).whenData(
        (rides) => [
          for (final ride in rides)
            if (!isPlannedInput(ride.dateInput, today))
              RideDay(
                date: ride.shownDate,
                km10: ride.km10 ?? 0,
                exact: ride.onExactDay,
              ),
        ],
      );
});

// 탄 기록을 세는 쿼리는 모두 오늘(JST)을 받는다. 예정 기록(「곧 탈 구간」)을 빼고, 자정이 지나면 todayProvider가 바뀌어
// 다시 구독하므로 그날이 온 예정은 저절로 탄 기록이 된다 (DESIGN §5.5).

/// 예정 기록(「곧 탈 구간」)의 ID. 역·노선의 「지난 기록 n건」이 탄 기록과 나눠 센다 (DESIGN §5.5).
final plannedRideIdsProvider = Provider<Set<RideId>>((ref) {
  final today = ref.watch(todayProvider);
  return {
    for (final ride in ref.watch(rideSummariesProvider).value ?? const <RideSummary>[])
      if (isPlannedInput(ride.dateInput, today)) ride.rideId,
  };
});

/// 구간을 처음 탄 해.
final riddenYearsProvider = StreamProvider<Map<int, int>>(
  (ref) => ref.watch(recordQueriesProvider).watchRiddenEdgeYears(today: ref.watch(todayProvider)),
);

/// 탄 구간. 저장하면 지도가 다시 칠한다.
final riddenEdgesProvider = StreamProvider<Set<int>>(
  (ref) => ref.watch(recordQueriesProvider).watchRiddenEdges(today: ref.watch(todayProvider)),
);

/// 탄 구간마다 그 구간을 지난 기록의 노선. 지도가 JR·JR 외가 함께 쓰는 선로의 색을 가린다 (DESIGN §7.2).
final riddenEdgeLinesProvider = StreamProvider<Map<int, Set<String>>>(
  (ref) => ref.watch(recordQueriesProvider).watchRiddenEdgeLines(today: ref.watch(todayProvider)),
);

/// 예정 기록이 지날 구간. 지도의 점선이 쓴다. 탄 구간과 겹치는 것은 지도가 뺀다(탄 것이 이긴다).
final plannedEdgesProvider = StreamProvider<Set<int>>(
  (ref) => ref.watch(recordQueriesProvider).watchPlannedEdges(today: ref.watch(todayProvider)),
);

/// 예정 구간마다 그 구간을 지날 기록의 노선. 점선의 JR·JR 외 색을 가린다.
final plannedEdgeLinesProvider = StreamProvider<Map<int, Set<String>>>(
  (ref) => ref.watch(recordQueriesProvider).watchPlannedEdgeLines(today: ref.watch(todayProvider)),
);

/// 예정 기록의 건수와 거리. 통계의 한 줄과 지도 범례가 쓴다. 완주율에는 들지 않는다.
final plannedSummaryProvider = StreamProvider<({int rides, int km10})>(
  (ref) => ref.watch(recordQueriesProvider).watchPlannedSummary(today: ref.watch(todayProvider)),
);

/// 지난 예정을 확인한 마지막 날(`planned.ack_through`). 「그대로 두기」가 오늘로 쓴다.
final plannedAckProvider = NotifierProvider<PlannedAck, String?>(PlannedAck.new);

/// 시험이 확인 쓰기를 바꿔 끼울 수 있게 상속을 연다
base class PlannedAck extends Notifier<String?> {
  @override
  String? build() {
    final db = ref.watch(sessionProvider).db;
    // 설정 표는 세션을 열 때 이미 있다. 첫 그림은 null이고 읽으면 바로 바뀐다
    SettingStore(db).read(plannedAckSetting).then((value) {
      if (ref.mounted && value != null && value != state) state = value;
    });
    return null;
  }

  /// 오늘까지 탈 날이 온 예정을 확인했다. 기록은 고치지 않는다.
  Future<void> acknowledge(String today) async {
    if (state != null && state!.compareTo(today) >= 0) return;
    state = today;
    await SettingStore(ref.read(sessionProvider).db).write(plannedAckSetting, today);
  }
}

/// 예정으로 적었다가 그날이 와 탄 기록이 됐고, 아직 확인하지 않은 기록. 기록 목록의 안내 띠가 쓴다.
final pendingGraduatedRidesProvider = StreamProvider<List<RideId>>(
  (ref) => ref.watch(recordQueriesProvider).watchPendingGraduatedRides(
        today: ref.watch(todayProvider),
        ackThrough: ref.watch(plannedAckProvider),
      ),
);

/// 사업자가 바뀌어도 기록을 잇는가. 모든 집계가 이 값을 따른다 (DESIGN §2.8 E).
final carryoverProvider = Provider<bool>((ref) => ref.watch(displayOptionsProvider).carryover);

/// 탄 단위와 최소 `effective_hi`.
final unitHitsProvider = StreamProvider<Map<int, String?>>(
  (ref) => ref.watch(recordQueriesProvider).watchUnitHits(
        carryover: ref.watch(carryoverProvider),
        today: ref.watch(todayProvider),
      ),
);

/// 그 기록을 뺀 탄 구간. 기록 수정의 역 선택기가 고치는 기록을 「이미 탄 구간」으로 칠하지 않는다.
final riddenEdgesExcludingProvider = StreamProvider.autoDispose.family<Set<int>, RideId>(
  (ref, ride) => ref.watch(recordQueriesProvider).watchRiddenEdges(today: ref.watch(todayProvider), excludeRideId: ride),
);

/// 그 기록을 뺀 탄 단위. 기록 수정의 미리 보기는 고치는 기록을 새 구간으로 바꿔 넣은 값을 센다.
final unitHitsExcludingProvider = StreamProvider.autoDispose.family<Map<int, String?>, RideId>(
  (ref, ride) => ref.watch(recordQueriesProvider).watchUnitHits(
        carryover: ref.watch(carryoverProvider),
        today: ref.watch(todayProvider),
        excludeRideId: ride,
      ),
);

/// 그 기록을 뺀 현행 완주표. 기록 수정의 역 선택기 머리가 쓴다.
final scoreTableExcludingProvider = Provider.autoDispose.family<AsyncValue<ScoreTable>, RideId>(
  (ref, ride) => ref.watch(unitHitsExcludingProvider(ride)).whenData(
        (hits) => scoreTable(
          ref.watch(networkProvider),
          hits: hits,
          basis: const BasisCurrent(),
          carryover: ref.watch(carryoverProvider),
          today: ref.watch(todayProvider),
        ),
      ),
);

/// 역 방문 목록.
final visitsProvider = StreamProvider<List<VisitSummary>>(
  (ref) => ref.watch(recordQueriesProvider).watchVisits(today: ref.watch(todayProvider)),
);

/// 완주에서 빠진 기록의 합계 (DESIGN §2.8). `partial`은 남은 구간만 센다.
///
/// 남은 거리는 저장·재해석 때 캐시에 실은 값의 합이다. 기록이 바뀔 때마다 확인 필요 기록을 하나씩
/// 읽어 다시 펼치지 않는다 (9회차 점검 B09).
final reviewProvider = StreamProvider<({int rides, int meters})>(
  (ref) => ref.watch(recordQueriesProvider).watchReview(today: ref.watch(todayProvider)),
);

/// 승하차한 역.
final alightedNodesProvider = StreamProvider<Set<String>>(
  (ref) => ref.watch(recordQueriesProvider).watchAlightedNodes(today: ref.watch(todayProvider)),
);

/// 그 기록을 뺀 승하차한 역. 기록 수정의 역 선택기가 쓴다.
final alightedNodesExcludingProvider = StreamProvider.autoDispose.family<Set<String>, RideId>(
  (ref, ride) => ref.watch(recordQueriesProvider).watchAlightedNodes(today: ref.watch(todayProvider), excludeRideId: ride),
);

/// 도도부현별 완주율. 통계, 수집, 히트맵이 같은 값을 본다.
final prefScoresProvider = Provider.family<Map<int, Score>, ScoreBasis>(
  (ref, basis) => prefScores(
    ref.watch(networkProvider),
    hits: ref.watch(unitHitsProvider).value ?? const {},
    basis: basis,
    today: ref.watch(todayProvider),
    carryover: ref.watch(carryoverProvider),
  ),
);

/// 지도 점의 상태. 판정은 core 하나다. 갈래를 고른 방문(`visit.tone`)은 환승역의 그 반쪽만 칠한다.
final stationMarksProvider = Provider<StationMarks>(
  (ref) => _stationMarks(
    ref,
    alighted: ref.watch(alightedNodesProvider).value,
    ridden: ref.watch(riddenNodesProvider).value,
  ),
);

/// 그 기록을 뺀 역 표시. 기록 수정의 역 선택기가 고치는 기록의 역을 「탄 역」으로 칠하지 않는다
/// (구간만 빼고 역은 남아, 고르기를 지워도 그 기록의 역이 탄 역으로 보이던 것, v1.0.4 시뮬레이터 시험 2026-12-21)
final stationMarksExcludingProvider = Provider.autoDispose.family<StationMarks, RideId>(
  (ref, ride) => _stationMarks(
    ref,
    alighted: ref.watch(alightedNodesExcludingProvider(ride)).value,
    ridden: ref.watch(riddenNodesExcludingProvider(ride)).value,
  ),
);

StationMarks _stationMarks(Ref ref, {required Set<String>? alighted, required Set<String>? ridden}) {
  final visits = ref.watch(visitsProvider).value ?? const <VisitSummary>[];
  return stationMarks(
    ref.watch(networkProvider),
    alighted: alighted ?? const {},
    visited: [
      for (final visit in visits)
        if (visit.tone == null) visit.node,
    ],
    tonedVisits: [
      for (final visit in visits)
        if (visit.tone case final tone?) (visit.node, tone),
    ],
    ridden: ridden ?? const {},
  );
}

/// 승강장 노드 → 환승역. 판 하나에서 바뀌지 않아 한 번만 읽는다. 지도 점의 칠(통합 노드 `sh`)과
/// 환승역 방문 토글이 쓴다 (DESIGN §7.5)
final stationHubsProvider = FutureProvider<Map<String, String>>((ref) => ref.watch(packReaderProvider).stationHubs());

/// 오늘 지도의 탄 구간 갈래(JR·JR 외·폐선). 환승역 방문 토글이 승하차한 갈래를 가린다.
final riddenEdgeTonesProvider = Provider<RiddenEdgeTones>(
  (ref) => riddenEdgeTones(
    ref.watch(networkProvider),
    ref.watch(riddenEdgesProvider).value ?? const <int>{},
    day: ref.watch(todayProvider),
    riddenLines: ref.watch(riddenEdgeLinesProvider).value ?? const {},
  ),
);

/// 누적 탑승 거리. 0.1km 단위다.
final totalKm10Provider = StreamProvider<int>(
  (ref) => ref.watch(recordQueriesProvider).watchTotalKm10(today: ref.watch(todayProvider)),
);

/// 지도에서 보여 줄 역. 검색의 「지도에서 보기」가 정하고 지도가 그 역으로 옮겨 간다 (사용자 요청 2026-11-16).
/// 같은 역을 다시 골라도 옮기도록 차례 번호를 함께 둔다
final mapFocusProvider = NotifierProvider<MapFocus, ({String node, int seq})?>(MapFocus.new);

final class MapFocus extends Notifier<({String node, int seq})?> {
  @override
  ({String node, int seq})? build() => null;

  void focus(String node) => state = (node: node, seq: (state?.seq ?? 0) + 1);
}

/// 지도에 혼자 보이는 노선. 노선 상세가 켜고 지도가 끈다.
final soloLineIdProvider = NotifierProvider<SoloLineId, String?>(SoloLineId.new);

final class SoloLineId extends Notifier<String?> {
  @override
  String? build() => null;

  void set(String? lineId) => state = lineId;
}

/// 단독 보기의 구간과 역.
final soloLineProvider = Provider<SoloLine?>((ref) {
  final lineId = ref.watch(soloLineIdProvider);
  final hits = ref.watch(unitHitsProvider).value;
  if (lineId == null || hits == null) return null;
  final network = ref.watch(networkProvider);
  final carryover = ref.watch(carryoverProvider);
  final diagram = lineDiagram(network, lineId, hits: hits, carryover: carryover, today: ref.watch(todayProvider));
  return soloLine(network, diagram, hits: hits, carryover: carryover);
});

/// 선택기 표시 규칙. 회사 표를 한 번만 만든다.
final displayRulesProvider = Provider<DisplayRules>(
  (ref) => DisplayRules(ref.watch(networkProvider), today: ref.watch(todayProvider)),
);

/// 위치 미확인 표식.
final mapMarkersProvider = FutureProvider<List<MapMarker>>(
  (ref) => ref.watch(packReaderProvider).mapMarkers(),
);

/// 지도에 선이 없는 노선.
final unmappedLinesProvider = FutureProvider<Set<String>>(
  (ref) => ref.watch(packReaderProvider).unmappedLines(),
);

/// 날짜 모름 기록으로 탄 단위. 이번 달 km에서 뺀다.
final undatedUnitsProvider = StreamProvider<Set<int>>(
  (ref) => ref.watch(recordQueriesProvider).watchUndatedUnits(
        carryover: ref.watch(carryoverProvider),
        today: ref.watch(todayProvider),
      ),
);

/// 지나간 역. 신호장 같은 숨은 노드는 역이 아니다.
final riddenNodesProvider = StreamProvider<Set<String>>((ref) {
  final public = ref.watch(networkProvider).data.publicNodes;
  return ref
      .watch(recordQueriesProvider)
      .watchRiddenNodes(today: ref.watch(todayProvider))
      .map((nodes) => nodes.where(public.contains).toSet());
});

/// 그 기록을 뺀 지나간 역. 기록 수정의 역 선택기가 쓴다.
final riddenNodesExcludingProvider = StreamProvider.autoDispose.family<Set<String>, RideId>((ref, ride) {
  final public = ref.watch(networkProvider).data.publicNodes;
  return ref
      .watch(recordQueriesProvider)
      .watchRiddenNodes(today: ref.watch(todayProvider), excludeRideId: ride)
      .map((nodes) => nodes.where(public.contains).toSet());
});

/// 지나간 역과 그 역을 지난 기록의 최소 `effective_hi`. 통계의 연도 기준만 본다.
final riddenNodeHisProvider = StreamProvider.autoDispose<Map<String, String?>>((ref) {
  final public = ref.watch(networkProvider).data.publicNodes;
  return ref.watch(recordQueriesProvider).watchRiddenNodeHis(today: ref.watch(todayProvider)).map(
        (his) => {
          for (final MapEntry(key: node, value: hi) in his.entries)
            if (public.contains(node)) node: hi,
        },
      );
});

/// 마지막으로 바뀐 시각. 기록이 바뀌면 다시 읽을 화면이 본다.
final lastChangeProvider = StreamProvider<int?>(
  (ref) => ref.watch(recordQueriesProvider).watchLastChange(),
);

/// 최근에 탄 노선.
final recentLinesProvider = StreamProvider<List<String>>(
  (ref) => ref.watch(recordQueriesProvider).watchRecentLines(),
);

/// 저장 뒤 바뀐 탄 단위로 다시 계산한다. 판정은 core 하나다.
final scoreTableProvider = Provider.family<AsyncValue<ScoreTable>, ScoreBasis>(
  (ref, basis) => ref.watch(unitHitsProvider).whenData(
        (hits) => scoreTable(
          ref.watch(networkProvider),
          hits: hits,
          basis: basis,
          carryover: ref.watch(carryoverProvider),
          today: ref.watch(todayProvider),
        ),
      ),
);

/// 굳혀도 되는 탄 단위: 지난 예정 중 아직 확인하지 않은 기록을 뺀다. 없으면 [unitHitsProvider]와 같다.
///
/// 예정했다가 못 탄 기록을 확인 띠에서 지워도 그 기록으로 얻은 배지가 남지 않게, 배지를 설정 표에 굳힐 때만 쓴다 (DESIGN §5.5).
final confirmedUnitHitsProvider = StreamProvider<Map<int, String?>>((ref) {
  final pending = ref.watch(pendingGraduatedRidesProvider);
  return switch (pending) {
    AsyncData(value: final ids) => ref.watch(recordQueriesProvider).watchUnitHits(
          carryover: ref.watch(carryoverProvider),
          today: ref.watch(todayProvider),
          excludeRideIds: ids,
        ),
    // 확인할 것을 모르는 동안에는 굳히지 않는다
    _ => const Stream.empty(),
  };
});

/// 지니는 현행 완주 배지 (DESIGN §3.3). 한 번 얻은 배지는 설정 표에 남겨 새 역이 생겨도 잃지 않는다.
/// 설정 표는 백업에 들어가므로 복원해도 남는다.
///
/// 예정 기록(「곧 탈 구간」)은 탄 단위에 들지 않아 배지를 주지 않는다. 지난 예정 중 확인하지 않은 기록으로 새로 얻은 배지는
/// 보이기만 하고 굳히지 않는다: 확인하면(또는 띠가 사라지면) 그때 굳힌다.
final heldBadgesProvider = FutureProvider<Set<String>>((ref) async {
  final store = SettingStore(ref.watch(sessionProvider).db);
  final raw = await store.read(badgeSetting);
  final earned = raw == null ? <String>{} : {...(jsonDecode(raw) as List<dynamic>).cast<String>()};
  // 탄 기록을 읽기 전에는 판정하지 않는다. 빈 기록으로 판정하면 얻은 배지를 지운다
  final table = ref.watch(scoreTableProvider(const BasisCurrent())).value;
  if (table == null || ref.watch(unitHitsProvider).value == null) return earned;
  final held = heldBadges(
    earned,
    lines: table.byLine,
    operators: table.byOperator,
    prefs: ref.watch(prefScoresProvider(const BasisCurrent())),
  );
  final pending = ref.watch(pendingGraduatedRidesProvider).value;
  final confirmed = ref.watch(confirmedUnitHitsProvider).value;
  // 확인할 것이 없으면 보이는 배지가 곧 굳힐 배지다. 있으면 확인한 기록만으로 다시 판정한다
  final kept = switch (pending) {
    null => null,
    [] => held,
    _ when confirmed == null => null,
    _ => _badgesFrom(ref, earned, confirmed),
  };
  if (kept != null && (kept.length != earned.length || !kept.containsAll(earned))) {
    await store.write(badgeSetting, jsonEncode(kept.toList()..sort()));
  }
  return held;
});

Set<String> _badgesFrom(Ref ref, Set<String> earned, Map<int, String?> hits) {
  final network = ref.read(networkProvider);
  final today = ref.read(todayProvider);
  final carryover = ref.read(carryoverProvider);
  final table = scoreTable(network, hits: hits, basis: const BasisCurrent(), carryover: carryover, today: today);
  return heldBadges(
    earned,
    lines: table.byLine,
    operators: table.byOperator,
    prefs: prefScores(network, hits: hits, basis: const BasisCurrent(), today: today, carryover: carryover),
  );
}

/// 현행/폐선 → 분류 → 회사 → 노선.
final browseTreeProvider = Provider.family<AsyncValue<BrowseTree>, BrowseEra>(
  (ref, era) => ref.watch(unitHitsProvider).whenData(
        (hits) => browseTree(
          ref.watch(networkProvider),
          era: era,
          hits: hits,
          today: ref.watch(todayProvider),
          carryover: ref.watch(carryoverProvider),
        ),
      ),
);
