import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/load_error.dart';
import 'package:noriori/features/data/controller/deleted_controller.dart';
import 'package:noriori/features/data/ui/deleted_screen.dart';
import 'package:noriori/features/record/controller/ride_query_controller.dart';
import 'package:noriori/features/record/ui/record_list_screen.dart';
import 'package:noriori/features/stats/controller/remaining_controller.dart';
import 'package:noriori/features/stats/ui/activity_screen.dart';
import 'package:noriori/features/stats/ui/collection_screen.dart';
import 'package:noriori/features/stats/ui/remaining_screen.dart';
import 'package:noriori/features/stats/ui/years_screen.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import 'shown_text.dart';

// 읽는 중과 읽기 실패가 빈 화면·「기록 없음」·끝없는 표시로 보이지 않고, 「다시 시도」가 실패한 것부터 다시 읽는지 본다.

final _network = Network(
  const NetworkData(routes: [], edges: [], routeEdges: [], stops: [], attrs: [], lives: [], units: [], publicNodes: {}, nodeGroups: {}, operators: [], lineOrder: []),
);

List<Override> get _base => [
      networkProvider.overrideWithValue(_network),
      nameBookProvider.overrideWithValue(const NameBook(lines: {}, routes: {}, operators: {})),
      todayProvider.overrideWithValue('2026-12-04'),
      riddenNodesProvider.overrideWith((ref) => Stream.value(const <String>{})),
      riddenYearsProvider.overrideWith((ref) => Stream.value(const <int, int>{})),
      heldBadgesProvider.overrideWith((ref) async => const <String>{}),
    ];

Future<void> _pump(WidgetTester tester, Widget home, List<Override> overrides) async {
  LocaleSettings.setLocaleSync(AppLocale.ko);
  await tester.pumpWidget(
    TranslationProvider(
      child: ProviderScope(
        overrides: [..._base, ...overrides],
        child: MaterialApp(theme: appTheme(Brightness.light), home: home),
      ),
    ),
  );
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// 첫 번에만 실패하는 읽기.
Stream<T> Function() _failsOnce<T>(T value) {
  var calls = 0;
  return () => ++calls == 1 ? Stream.error(StateError('boom')) : Stream.value(value);
}

Future<void> _retry(WidgetTester tester) async {
  expect(find.byType(LoadError), findsOneWidget);
  expect(find.byType(CircularProgressIndicator), findsNothing);
  await tester.tap(find.text(t.start.retry));
  await tester.pumpAndSettle();
  expect(find.byType(LoadError), findsNothing, reason: '다시 시도가 실패한 것을 다시 읽는다');
  expect(tester.takeException(), isNull);
}

void main() {
  testWidgets('삭제한 기록', (tester) async {
    final read = _failsOnce(const <UserRecord>[]);
    await _pump(tester, const DeletedScreen(), [
      deletedRecordsProvider.overrideWith((ref) => read().first),
      deletedNamesProvider.overrideWith((ref) async => const {}),
    ]);
    await _retry(tester);
    expect(findShown(t.deleted.empty), findsOneWidget);
  });

  testWidgets('수집', (tester) async {
    final read = _failsOnce(const <int, String?>{});
    await _pump(tester, const CollectionScreen(), [unitHitsProvider.overrideWith((ref) => read())]);
    await _retry(tester);
    expect(find.text(t.collection.stations), findsOneWidget);
  });

  testWidgets('수집: 읽는 동안 빈 화면이 아니다', (tester) async {
    await _pump(tester, const CollectionScreen(), [unitHitsProvider.overrideWith((ref) => const Stream.empty())]);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('남은 구간', (tester) async {
    final read = _failsOnce(const <int, String?>{});
    await _pump(tester, const RemainingScreen(), [
      unitHitsProvider.overrideWith((ref) => read()),
      remainingProvider.overrideWith((ref) async {
        await ref.watch(unitHitsProvider.future);
        return RemainingData(groups: const [], byLine: const {}, names: const {}, lines: const [], strips: const {});
      }),
    ]);
    await _retry(tester);
  });

  for (final (name, screen) in [('연도별', const YearsScreen() as Widget), ('활동', const ActivityScreen())]) {
    testWidgets(name, (tester) async {
      final read = _failsOnce(const <RideSummary>[]);
      await _pump(tester, screen, [rideSummariesProvider.overrideWith((ref) => read())]);
      await _retry(tester);
    });

    testWidgets('$name: 읽는 동안 기록 없음으로 보이지 않는다', (tester) async {
      await _pump(tester, screen, [rideSummariesProvider.overrideWith((ref) => const Stream.empty())]);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(findShown(t.years.empty), findsNothing);
    });
  }

  for (final (name, scope) in [('노선', const RideScope(lineId: 'l')), ('역', const RideScope(station: 's'))]) {
    testWidgets('$name의 탑승 기록', (tester) async {
      final ids = _failsOnce(const <RideId>{});
      final roles = _failsOnce(const <RideId, NodeRole>{});
      await _pump(tester, Scaffold(body: RecordListScreen(scope: scope)), [
        rideSummariesProvider.overrideWith((ref) => Stream.value(const <RideSummary>[])),
        rideIdsForLineProvider.overrideWith((ref, lineId) => ids()),
        rideRolesAtStationProvider.overrideWith((ref, station) => roles()),
      ]);
      await _retry(tester);
      expect(findShown(t.record.empty), findsOneWidget);
    });
  }
}
