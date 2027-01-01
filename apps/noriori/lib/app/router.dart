import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemNavigator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori_core/noriori_core.dart' show BrowseEra, Network, stationUnitOf, tappedLines;

import '../features/data/ui/backup_notice_bar.dart';
import '../features/data/ui/news_screens.dart';
import '../features/data/ui/data_settings_screen.dart';
import '../features/data/ui/deleted_screen.dart';
import '../features/data/ui/import_screen.dart';
import '../features/data/ui/manual_match_screen.dart';
import '../features/data/ui/restore_screen.dart';
import '../features/map/ui/map_home_screen.dart';
import '../features/record/controller/ride_query_controller.dart' show RideScope;
import '../features/record/controller/station_detail_controller.dart' show StationTarget, stationPanelProvider;
import '../features/record/ui/browse_screens.dart';
import '../features/record/ui/continue_sheet.dart';
import '../features/record/ui/line_detail_screen.dart';
import '../features/record/ui/journey_screen.dart';
import '../features/record/ui/line_search_screen.dart';
import '../features/record/ui/map_sheets.dart';
import '../features/record/ui/record_edit_screen.dart';
import '../features/record/ui/record_home_screen.dart';
import '../features/record/ui/record_list_screen.dart';
import '../features/record/ui/record_session_screen.dart';
import '../features/record/ui/ride_ticket.dart' show watchRideTicketRoutes;
import '../features/record/ui/service_session_screen.dart';
import '../features/record/ui/station_panel.dart';
import '../features/record/ui/station_screen.dart';
import '../features/record/ui/train_session_screen.dart';
import '../features/record/ui/trip_screens.dart';
import '../features/settings/ui/data_sources_screen.dart';
import '../features/settings/ui/pack_update_screen.dart';
import '../features/settings/ui/settings_screen.dart';
import '../features/stats/ui/activity_screen.dart';
import '../features/stats/ui/collection_screen.dart';
import '../features/stats/ui/remaining_screen.dart';
import '../features/stats/ui/stats_screen.dart';
import '../features/stats/ui/visits_screen.dart';
import '../features/stats/ui/years_screen.dart';
import '../i18n/strings.g.dart';
import 'log.dart';
import 'session_providers.dart';
import 'spotlight_provider.dart';
import 'theme/app_theme.dart';
import 'widgets/notice_snack.dart';

/// 하단 탭은 탭별로 스택을 유지한다 (ARCHITECTURE §2.3). 입력은 탭 위의 전체 화면이다.
GoRouter buildRouter({
  Widget map = const _Map(),
}) {
  final router = _buildRouter(map);
  // 승차권은 화면 경로가 바뀌면 닫는다. 화면 읽기를 써서 스스로 닫히지 않는 표가 다른 화면에 남지 않게 (DESIGN §8.0)
  watchRideTicketRoutes(router);
  return router;
}

/// 앱이 뒤로를 맡는지를 운영체제에 알린다 (Android 예측 뒤로). `MaterialApp.router`의 `onNavigationNotification`에 건다.
///
/// 탭 위의 화면을 닫거나 탭을 옮기면 바깥 내비게이터는 제 화면만 보고 「맡지 않는다」고 알린다. 그때 지도 탭 안에 시트나 펼친
/// 이어서 타기 목록이 남아 있으면 다음 뒤로가 그것을 닫지 않고 앱을 나갔다. 그래서 지금 탭의 안쪽 내비게이터까지 본다
bool reportBackOwner(GoRouter router, NavigationNotification notification) {
  final state = WidgetsBinding.instance.lifecycleState;
  if (state != null && state != AppLifecycleState.detached) {
    unawaited(SystemNavigator.setFrameworkHandlesBack(notification.canHandlePop || _tabHandlesBack(router)));
  }
  return true;
}

/// 지금 탭의 안쪽 내비게이터가 뒤로를 받는가: 쌓인 화면·시트가 있거나 맨 위 화면이 뒤로를 막고 스스로 닫는다
bool _tabHandlesBack(GoRouter router) {
  final top = router.routerDelegate.currentConfiguration.matches.lastOrNull;
  final navigator = top is ShellRouteMatch ? top.navigatorKey.currentState : null;
  if (navigator == null) return false;
  Route<Object?>? route;
  // 닫지 않고 맨 위 경로만 얻는다
  navigator.popUntil((current) {
    route = current;
    return true;
  });
  return navigator.canPop() || route?.popDisposition == RoutePopDisposition.doNotPop;
}

/// 화면 한 장의 경로. 앱의 모든 경로는 이것(과 셸의 [screenPage])으로 만든다.
///
/// go_router는 `package:material_ui`의 MaterialApp을 찾아 넘김 효과를 고르는데 이 앱은 Flutter에 든 MaterialApp을 써서 찾지 못하고,
/// 넘김도 iOS의 「왼쪽 끝을 밀어 뒤로」도 없는 경로가 됐다. 그래서 경로의 꼴을 직접 정한다
GoRoute screenRoute(
  String path,
  GoRouterWidgetBuilder builder, {
  GoRouterRedirect? redirect,
  List<RouteBase> routes = const [],
}) =>
    GoRoute(
      path: path,
      redirect: redirect,
      pageBuilder: (context, state) => screenPage(state, Builder(builder: (context) => builder(context, state))),
      routes: routes,
    );

/// [MaterialPage]는 테마의 넘김 효과를 따른다: iOS는 옆으로 밀기와 끝 밀어 뒤로, Android는 예측 뒤로다.
/// 열쇠·이름·인자·복원 ID는 go_router의 기본 페이지와 같다
Page<void> screenPage(GoRouterState state, Widget child) => MaterialPage<void>(
      key: state.pageKey,
      name: state.name ?? state.path,
      arguments: <String, String>{...state.pathParameters, ...state.uri.queryParameters},
      restorationId: state.pageKey.value,
      child: child,
    );

GoRouter _buildRouter(Widget map) => GoRouter(
      initialLocation: '/map',
      // 탭 안의 내비게이터에 여는 시트도 이 하나로 듣는다(go_router가 셸의 가지에도 알린다)
      observers: [NoticeCloser()],
      // 모르는 주소(SideStore·AltStore가 앱을 열며 보내는 `sidestore-app.noriori.<팀>:///` 등)는 오류 화면을 띄우지 않는다.
      // 앱이 이미 화면을 갖고 있으면 지금 탭·스택·진행 중 입력을 그대로 두고, 첫 화면도 정하기 전이면 지도로 간다
      onException: (context, state, router) {
        logFailure('모르는 주소', state.uri);
        if (router.routerDelegate.currentConfiguration.isEmpty) router.go('/map');
      },
      routes: [
        screenRoute('/search', (context, state) => const LineSearchScreen()),
        screenRoute(
          '/record/session',
          (context, state) => RecordSessionScreen(
            returnBack: state.uri.queryParameters['back'] == '1',
          ),
        ),
        // 이어 탄 기록 전체 수정 (DESIGN §6.1). 열쇠는 묶음 ID다
        screenRoute(
          '/record/journey/:journeyKey',
          (context, state) => JourneyEditScreen(journeyKey: state.pathParameters['journeyKey']!),
        ),
        screenRoute(
          '/record/:rideId',
          (context, state) => RecordEditScreen(rideId: state.pathParameters['rideId']!),
        ),
        // [from]·[to]·[date]는 고른 채로 열 역과 탑승일이다(열차로 기록의 「다른 역에서 승하차」)
        screenRoute(
          '/journey',
          (context, state) {
            final query = state.uri.queryParameters;
            return JourneyEntryScreen(from: query['from'], to: query['to'], date: query['date']);
          },
        ),
        // 한 노선·한 역의 탑승 기록. 노선 상세·역 상세에서 연다 (DESIGN §8.2)
        screenRoute(
          '/rides',
          (context, state) {
            final query = state.uri.queryParameters;
            return FilteredRidesScreen(
              scope: RideScope(lineId: query['line'], station: query['station']),
              title: query['title'],
            );
          },
        ),
        screenRoute(
          '/trip/:id',
          (context, state) => TripDetailScreen(tripId: state.pathParameters['id']!),
        ),
        screenRoute(
          '/line/:id',
          (context, state) => LineDetailScreen(lineId: state.pathParameters['id']!),
        ),
        screenRoute(
          '/service/:id',
          (context, state) => ServiceSessionScreen(serviceId: state.pathParameters['id']!, fromNode: state.uri.queryParameters['from']),
        ),
        // 애칭 열차로 기록 (DESIGN §2.13)
        screenRoute(
          '/train/:id',
          (context, state) => TrainSessionScreen(trainId: state.pathParameters['id']!, fromNode: state.uri.queryParameters['from']),
        ),
        // 역 상세 (DESIGN §8.4). 노드·환승역·열람 전용 역의 ID를 받는다
        screenRoute(
          '/station/:id',
          (context, state) => StationScreen(id: state.pathParameters['id']!),
        ),
        screenRoute('/settings/data', (context, state) => const DataSettingsScreen()),
        screenRoute('/settings/news', (context, state) => const NewsHistoryScreen()),
        screenRoute('/settings/deleted', (context, state) => const DeletedScreen()),
        screenRoute('/settings/sources', (context, state) => const DataSourcesScreen()),
        screenRoute('/settings/data/restore', (context, state) => const RestoreScreen()),
        screenRoute('/settings/data/import', (context, state) => const ImportScreen()),
        screenRoute(
          ManualMatchScreen.path,
          (context, state) => ManualMatchScreen(index: state.extra is int ? state.extra! as int : 0),
        ),
        screenRoute(PackUpdateScreen.path, (context, state) => const PackUpdateScreen()),
        StatefulShellRoute.indexedStack(
          // 셸도 같은 꼴이어야 위에 쌓인 화면을 밀 때 뒤에서 함께 움직인다. 탭끼리는 IndexedStack이라 넘김 효과가 없다
          pageBuilder: (context, state, shell) => screenPage(state, _TabShell(shell: shell, location: state.uri.path)),
          branches: [
            _tab('/map', map),
            _tab('/record', const RecordHomeScreen(), routes: [_browse]),
            _tab('/stats', const StatsScreen(), routes: [
              screenRoute('collection', (context, state) => const CollectionScreen()),
              screenRoute('remaining', (context, state) => const RemainingScreen()),
              screenRoute('years', (context, state) => const YearsScreen()),
              screenRoute('activity', (context, state) => const ActivityScreen()),
              screenRoute('visits', (context, state) => const VisitsScreen()),
            ]),
            _tab('/settings', const SettingsScreen()),
          ],
        ),
      ],
    );

/// 지도에서 누른 역의 역 상세. 선로와 표식이면 null이다 (DESIGN §7.5).
///
/// 통합 노드면 그 환승역 전체, 승강장 노드면 그 승강장의 노선이 맨 위에 온다.
StationTarget? stationTargetOf(Network network, MapFeature feature) {
  if (feature.node case final node?) return StationTarget(node);
  final node = feature.nodes.firstOrNull;
  if (node == null) return null;
  return feature.hub ? StationTarget(network.data.hubs[node] ?? node, picked: feature.picked) : StationTarget(node, lines: feature.lines);
}

/// 고른 역의 고리를 두를 자리.
MapSelection? mapSelectionOf(Network network, StationTarget? target) {
  final unit = target == null ? null : stationUnitOf(network, target.id);
  if (unit == null || unit.viewOnly) return null;
  // 떨어진 옛 자리의 폐역은 환승역에 든 새 역이 아니라 제 점에 고리를 두른다
  final node = target!.picked ?? unit.main;
  return MapSelection(node: node, site: network.siteOf(node), hub: unit.site.isEmpty ? unit.hub : null, whole: target.picked == null && target.id != unit.main);
}

/// 지도와 기록을 앱이 잇는다. 기능끼리는 서로를 모른다.
class _Map extends ConsumerWidget {
  const _Map();

  Future<void> _open(BuildContext context, WidgetRef ref, MapFeature feature) async {
    final panel = ref.read(stationPanelProvider.notifier);
    final station = stationTargetOf(ref.read(networkProvider), feature);
    if (station != null) return panel.open(station);
    // 선로와 표식은 역 상세를 닫고 연다
    panel.close();
    final marker = feature.marker;
    if (marker != null) {
      final markers = await ref.read(mapMarkersProvider.future);
      // 타일의 표식이 이 판의 목록에 없으면(타일과 DB의 판이 어긋남) 열 것이 없다
      final found = markers.where((m) => m.id == marker).firstOrNull;
      if (found == null || !context.mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
        isScrollControlled: true,
        builder: (context) => MarkerSheet(marker: found),
      );
      return;
    }
    final lines = tappedLines(ref.read(networkProvider), feature.edges, today: ref.read(todayProvider));
    if (lines.isEmpty) return;
    final at = feature.at;
    // 겹친 노선은 화면을 바꾸지 않고 누른 자리 근처에서 고른다 (DESIGN §7.4)
    if (lines.length > 1 && at != null) {
      await showLinePicker(context, at: at, lines: lines);
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      isScrollControlled: true,
      builder: (context) => LineSheet(lineIds: [for (final line in lines) line.lineId]),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => _MapWithSheet(
        onFeature: (feature) => _open(context, ref, feature),
        onEmpty: ref.read(stationPanelProvider.notifier).close,
      );
}

/// 아래 패널이 멈춘 높이를 지도에 넘긴다. 카메라 여백·범례·축척·출처가 실제 패널 높이를 따라간다 (13회차 실기기)
class _MapWithSheet extends ConsumerStatefulWidget {
  const _MapWithSheet({required this.onFeature, required this.onEmpty});

  final void Function(MapFeature feature) onFeature;
  final VoidCallback onEmpty;

  @override
  ConsumerState<_MapWithSheet> createState() => _MapWithSheetState();
}

class _MapWithSheetState extends ConsumerState<_MapWithSheet> {
  final _sheetHeight = ValueNotifier<double>(continueSheetHeight);
  final _liveHeight = ValueNotifier<double>(continueSheetHeight);
  final _marksHeight = ValueNotifier<double>(continueSheetHeight);
  final _settled = ValueNotifier<int>(0);
  final _overlay = ValueNotifier<double>(0);

  @override
  void dispose() {
    _sheetHeight.dispose();
    _liveHeight.dispose();
    _marksHeight.dispose();
    _overlay.dispose();
    _settled.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selected = mapSelectionOf(ref.watch(networkProvider), ref.watch(stationPanelProvider));
    return ListenableBuilder(
      listenable: Listenable.merge([_sheetHeight, _marksHeight, _settled]),
      builder: (context, _) => MapHomeScreen(
        notice: const NewsGate(child: BackupNoticeBar()),
        sheet: MapPanelHost(height: _sheetHeight, liveHeight: _liveHeight, marksHeight: _marksHeight, settled: _settled, overlay: _overlay),
        overlay: _overlay,
        sheetHeight: _sheetHeight.value,
        liveHeight: _liveHeight,
        marksHeight: _marksHeight.value,
        onFeature: widget.onFeature,
        onEmpty: widget.onEmpty,
        selected: selected,
        settled: _settled.value,
      ),
    );
  }
}

StatefulShellBranch _tab(String path, Widget screen, {List<RouteBase> routes = const []}) =>
    StatefulShellBranch(
      routes: [screenRoute(path, (context, state) => screen, routes: routes)],
    );

/// 분류 → 회사 → 노선. 탭 안에 있어 아래 탭이 보이고 스택이 유지된다.
final _browse = screenRoute(
  'browse/:era/:category',
  // 주소의 시기가 아는 값이 아니면(손으로 만든 링크) 화면을 짓다 던지지 않고 기록 탭으로 돌린다. 아래 화면도 이 검사를 거친다
  redirect: (context, state) => BrowseEra.values.asNameMap().containsKey(state.pathParameters['era']) ? null : '/record',
  (context, state) => OperatorListScreen(
    era: BrowseEra.values.byName(state.pathParameters['era']!),
    category: state.pathParameters['category']!,
  ),
  routes: [
    screenRoute(
      ':operator',
      (context, state) => LineListScreen(
        era: BrowseEra.values.byName(state.pathParameters['era']!),
        category: state.pathParameters['category']!,
        operatorId: state.pathParameters['operator']!,
      ),
    ),
  ],
);

class _TabShell extends ConsumerWidget {
  const _TabShell({required this.shell, required this.location});

  final StatefulNavigationShell shell;

  /// 지금 경로. 기록 탭 첫 화면(`/record`)에서만 「+」 단추를 단다(분류·회사 목록에는 없다)
  final String location;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 완주한 순간에 배지를 남긴다. 통계 화면을 열기 전에 새 판이 들어와도 잃지 않게 (DESIGN §3.3)
    ref.listen(heldBadgesProvider, (_, _) {});
    final tabs = context.t.tabs;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final items = [
      (Icons.map_outlined, tabs.map),
      (Icons.train_outlined, tabs.record),
      (Icons.bar_chart_outlined, tabs.stats),
      (Icons.tune, tabs.settings),
    ];
    // 스포트라이트는 카드 하나로 닫는다. 탭을 옮길 수 없어 감춘 대상이 다른 화면 뒤에 남지 않는다
    final spotlit = shell.currentIndex == 0 && ref.watch(spotlightProvider) != null;
    // Android 뒤로: 다른 탭에서는 지도 탭으로 돌아가고(탭마다 보던 화면은 그대로) 지도 탭에서는 앱을 나간다.
    // 탭 안에 쌓인 화면·시트·펼친 이어서 타기 목록은 안쪽 내비게이터가 먼저 닫는다
    return PopScope(
      canPop: shell.currentIndex == 0,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) shell.goBranch(0);
      },
      child: Scaffold(
      body: shell,
      // 안쪽 화면이 아니라 셸에 달아 셸의 스낵바(되돌리기 등)가 뜨면 단추가 그 위로 비켜선다 (13회차)
      floatingActionButton: shell.currentIndex == 1 && location == '/record' ? const RecordAddButton() : null,
      bottomNavigationBar: spotlit ? null : DecoratedBox(
        decoration: BoxDecoration(
          color: tokens.paper,
          border: Border(top: BorderSide(color: tokens.hairline)),
        ),
        child: SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: IntrinsicHeight(child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, (icon, label)) in items.indexed)
                  Expanded(
                    child: Semantics(
                      button: true,
                      selected: index == shell.currentIndex,
                      child: InkResponse(
                      onTap: () => shell.goBranch(
                        index,
                        initialLocation: index == shell.currentIndex,
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        spacing: 2,
                        children: [
                          Icon(
                            icon,
                            size: 23,
                            color: index == shell.currentIndex ? tokens.text : tokens.textClosed,
                          ),
                          Text(
                            label,
                            style: text.labelSmall?.copyWith(
                              fontWeight: index == shell.currentIndex
                                  ? FontWeight.w700
                                  : FontWeight.w400,
                              color: index == shell.currentIndex ? tokens.text : tokens.textClosed,
                            ),
                          ),
                        ],
                      ),
                    ),
                    ),
                  ),
              ],
            )),
          ),
        ),
      ),
      ),
    );
  }
}
