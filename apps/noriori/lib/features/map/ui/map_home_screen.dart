import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/log.dart';
import '../../../app/session_providers.dart';
import '../../../app/shown_name.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../app/widgets/measure_size.dart';
import '../../../app/widgets/pills.dart';
import '../../../i18n/strings.g.dart';
import '../controller/map_places.dart';
import '../layer_memo.dart';
import '../fit_camera.dart';
import '../japan_land_boxes.g.dart';
import '../map_style.dart';
import 'map_home_panels.dart';
import 'map_legend_sheet.dart';
import 'map_overlay.dart';
import 'map_style_picker.dart';
import 'marker_images.dart';
import 'split_marker.dart';

/// 탑승 칠하기 (ARCHITECTURE §2.6 후보 A). 방식이 바뀌어도 화면은 이 뒤를 모른다.
abstract interface class MapPaintPort {
  /// 탄 구간을 갈래(JR 녹색·그 밖 파랑·폐선 빨강)대로 칠한다 (DESIGN §7.2).
  /// [year]를 주면 그해에 있던 선로만이다.
  Future<void> paint(RiddenEdgeTones tones, {int? year});
}

final class _FilterPaint implements MapPaintPort {
  const _FilterPaint(this._setFilter, this._suffixes);

  /// 층의 필터를 바꾼다. 화면이 달라진 식만 보내도록 감싼 것을 준다.
  final Future<void> Function(String line, String suffix, Object filter) _setFilter;
  final List<String> _suffixes;

  /// 층마다 그 층에 있는 구간만 보낸다. 식이 작을수록 저장 뒤 칠하기가 빠르다 (ARCHITECTURE §2.6).
  @override
  Future<void> paint(RiddenEdgeTones tones, {int? year}) async {
    for (final suffix in _suffixes) {
      await _setFilter(riddenOtherLayer, suffix, riddenFilter(tones.other, closed: false, year: year));
      await _setFilter(riddenJrLayer, suffix, riddenFilter(tones.jr, closed: false, year: year));
      await _setFilter(riddenClosedLayer, suffix, riddenFilter(tones.closed, closed: true, year: year));
    }
  }
}

/// 지도에서 누른 것.
final class MapFeature {
  const MapFeature.station(String this.node)
      : edges = const [],
        marker = null,
        at = null,
        nodes = const [],
        lines = const {},
        hub = false,
        name = null;

  /// 환승역의 승강장 노드나 통합 노드 (DESIGN §7.5). [lines]가 비면 [nodes]의 모든 노선이다.
  /// [hub]면 통합 노드를 눌러 역 전체를 연 것이고 [name]은 그 역 이름이다.
  const MapFeature.platform(this.nodes, {this.lines = const {}, this.at, this.hub = false, this.name})
      : node = null,
        edges = const [],
        marker = null;

  /// 손가락 범위 안의 선로 전부 (DESIGN §7.4). [at]은 누른 자리의 화면 좌표(논리 픽셀)다.
  const MapFeature.edges(this.edges, {this.at})
      : node = null,
        marker = null,
        nodes = const [],
        lines = const {},
        hub = false,
        name = null;

  const MapFeature.marker(int this.marker)
      : node = null,
        edges = const [],
        at = null,
        nodes = const [],
        lines = const {},
        hub = false,
        name = null;

  final String? node;

  /// 타일의 edge 번호 `n`. 겹친 순서 그대로이고 중복은 없다.
  final List<int> edges;
  final int? marker;
  final Offset? at;
  final List<String> nodes;
  final Set<String> lines;

  /// 환승역 통합 노드를 눌렀다(역 전체). 팝업 맨 위에 [name]을 단다.
  final bool hub;
  final String? name;
}

/// 손가락 범위(반폭, dp). 통합 노드의 안쪽 범위는 원 반지름 7 + 테 + 여유 4dp다.
const tapReach = 16.0;
const hubCoreReach = 12.0;

/// 환승역 탭 판정 차례 (DESIGN §7.5, 13회차). 지도 엔진이 돌려주는 순서는 플랫폼마다 달라 층마다 따로 묻는다:
/// 통합 노드 안쪽(작은 사각형) → 승강장 노드(손가락 범위) → 통합 노드 가장자리(손가락 범위).
const transferTapSteps = [(hubNodeLayer, hubCoreReach), (platformLayer, tapReach), (hubNodeLayer, tapReach)];

/// [transferTapSteps] 차례대로 [query]해 처음 맞은 층과 그 기능을 돌려준다. 하나도 없으면 null이다. 한 층에서 지금 역과 폐역이 함께 맞으면 지금 역이다
/// ([isClosed]): 지도 엔진이 돌려주는 순서는 플랫폼과 선형 파일마다 다르다.
Future<(String layer, T feature)?> firstTransferHit<T>(
  Future<List<T>> Function(String layer, double reach) query, {
  required bool Function(T feature) isClosed,
}) async {
  for (final (layer, reach) in transferTapSteps) {
    final hits = await query(layer, reach);
    if (hits.isNotEmpty) return (layer, hits.firstWhere((hit) => !isClosed(hit), orElse: () => hits.first));
  }
  return null;
}

/// 보내던 지도가 닫혔거나 그 스타일이 바뀌었다. 이어지던 갱신을 그 자리에서 멈추게 한다
final class _MapClosed implements Exception {
  const _MapClosed();
}

/// 지도에서 고른 역(역 상세 패널이 연 역). 고리를 두르고, 패널에 가리면 지도를 밀어 보인다.
final class MapSelection {
  const MapSelection({required this.node, this.site, this.hub});

  /// 자리를 재는 노드.
  final String node;

  /// 지도 자리 번호(타일 `g`). 환승역이면 쓰지 않는다.
  final int? site;
  final String? hub;

  @override
  bool operator ==(Object other) => other is MapSelection && other.node == node && other.site == site && other.hub == hub;

  @override
  int get hashCode => Object.hash(node, site, hub);
}

/// 지도 갱신 한 번이 그리는 상태. 갱신 하나는 플랫폼 호출 수십 번을 기다리는데, 그동안 연도나 칩이 바뀌어도 끝까지 같은 상태를 그린다. 바뀐 것은 다음
/// 갱신이 처음부터 다시 그린다: 앞 해의 선과 뒤 해의 역이 한 화면에 섞이지 않는다.
final class _MapShot {
  const _MapShot({
    required this.year,
    required this.onlyRidden,
    required this.showNames,
    required this.heat,
    required this.showClosed,
    required this.style,
    required this.today,
    required this.selected,
    required this.solo,
    required this.soloLine,
    required this.ridden,
    required this.riddenLines,
    required this.riddenNodes,
    required this.years,
    required this.planned,
    required this.plannedLines,
    required this.marks,
    required this.markers,
    required this.hubs,
    required this.scores,
  });

  final int? year;
  final bool onlyRidden;
  final bool showNames;
  final bool heat;

  /// 폐선 표시. 옛 철도망을 보는 중이면 폐선을 끈 설정보다 그해의 모습이 먼저다
  final bool showClosed;
  final MapStyleChoice style;
  final String today;
  final MapSelection? selected;
  final SoloLine? solo;
  final String? soloLine;

  /// 탄 구간. 아직 읽지 못했으면 null이다.
  final Set<int>? ridden;
  final Map<int, Set<String>> riddenLines;
  final Set<String> riddenNodes;

  /// 구간마다 처음 탄 해. 연도를 켜지 않았으면 null이다.
  final AsyncValue<Map<int, int>>? years;
  final Set<int> planned;
  final Map<int, Set<String>> plannedLines;
  final StationMarks marks;
  final List<MapMarker> markers;

  /// 승강장 노드 → 환승역.
  final Map<String, String> hubs;
  final Map<int, Score> scores;
}

/// 마지막으로 칠한 해와 구간, 그 갈래. 탄 점의 색과 「승차만」의 역이 이것을 따른다 (DESIGN §5.3)
typedef _Painted = ({int? year, Set<int> edges, RiddenEdgeTones tones});

/// 패널 위 끝에서 이만큼 안쪽이면 고른 역이 가린 것으로 본다.
const revealMargin = 40.0;

/// 지도 홈. 지도가 주인공이고 점수는 작은 캡슐이다.
class MapHomeScreen extends ConsumerStatefulWidget {
  const MapHomeScreen({
    super.key,
    this.notice,
    this.sheet,
    this.sheetHeight = 0,
    this.onFeature,
    this.onEmpty,
    this.selected,
    this.settled = 0,
    this.overlay,
  });

  /// 기능끼리 직접 만나지 않도록 안내와 시트는 앱이 끼워 준다.
  final Widget? notice;
  final Widget? sheet;
  final double sheetHeight;

  /// 역이나 선로를 눌렀다. 시트는 앱이 끼워 준다.
  final void Function(MapFeature feature)? onFeature;

  /// 아무것도 없는 자리를 눌렀다.
  final VoidCallback? onEmpty;

  /// 고른 역. 없으면 null이다.
  final MapSelection? selected;

  /// 패널이 멈출 때마다 느는 차례. 바뀌면 고른 역이 가렸는지 다시 본다.
  final int settled;

  /// 검색창·필터 칩의 아래 끝(안전 여백에서, dp)을 여기에 적는다. 위로 펼치는 패널이 본다.
  final ValueNotifier<double>? overlay;

  @override
  ConsumerState<MapHomeScreen> createState() => _MapHomeScreenState();
}

class _MapHomeScreenState extends ConsumerState<MapHomeScreen> {
  MapLibreMapController? _map;
  MapPaintPort? _painter;
  bool _onlyRidden = false;
  bool _showNames = true;

  /// 도도부현 히트맵.
  bool _heat = false;

  /// 히트맵이 보이는 배율인가. 범례가 따라간다.
  bool _heatInView = true;

  /// 지도에 히트맵이 남아 있을 수 있는가. 끈 뒤 다 지우고, 새 스타일(앞 필터를 옮겨 싣는다)이면 다시 참이다
  bool _heatPainted = false;

  Timer? _refreshTimer;

  @override
  void didUpdateWidget(MapHomeScreen old) {
    super.didUpdateWidget(old);
    if (widget.selected != old.selected) {
      if (widget.selected == null) _revealed = null;
      _refreshMap();
    }
    if (widget.selected != null && widget.settled != old.settled) unawaited(_send(_revealSelected));
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    // 이어지던 지도 갱신이 닫힌 지도에 더 보내지 않게 놓는다 ([_open])
    _map = null;
    _painter = null;
    super.dispose();
  }

  /// [map]이 아직 이 화면의 지도인가. 지도가 닫히거나(화면을 떠남) 새로 만들어지면([_mapRatio]) 앞 지도에 보내던 것은 여기서 멈춘다.
  /// 닫힌 지도의 채널에 보내면 MissingPluginException이 난다
  bool _open(MapLibreMapController map) => mounted && identical(_map, map);

  void _checkOpen(MapLibreMapController map) {
    if (!_open(map)) throw const _MapClosed();
  }

  /// 스타일의 차례. 새 스타일을 줄 때([_styleFor])와 다 올라왔을 때 하나씩 는다
  int _styleGen = 0;

  /// 지금 스타일이 다 올라왔는가. 올라오는 동안에는 층에 보내지 않는다
  bool _styleReady = false;

  /// 도는 갱신([_flushMap])이 시작할 때의 스타일. 갱신은 한 번에 하나만 돈다
  int _flushGen = 0;

  /// 층에 보내도 되는가. 지도가 닫혔거나, 보내는 사이에 테마·언어를 바꿔 스타일이 달라졌으면 멈춘다: 옛 스타일에 보낸 값은 새 스타일에 없고, 새 스타일은 다
  /// 올라온 뒤 처음부터 다시 그린다
  void _checkStyle(MapLibreMapController map) {
    if (!_open(map) || !_styleReady || _flushGen != _styleGen) throw const _MapClosed();
  }

  /// 지도에 보내는 일을 돌린다. 보내는 중에 지도가 닫힌 것은 실패가 아니고, 그 밖의 실패는 남기기만 한다
  Future<void> _send(Future<void> Function() work) async {
    try {
      await work();
    } on Object catch (error) {
      if (mounted && error is! _MapClosed) logFailure('지도 갱신 실패', error);
    }
  }

  bool _refreshing = false;
  bool _wantPaint = false;
  bool _flushing = false;

  /// 타임 슬라이더의 해. 켜지 않았으면 null이다.
  int? _year;

  /// 테마가 바뀌어도 보던 자리를 지키도록 처음 한 번만 맞춘다.
  bool _fitted = false;

  /// 눌린 자리의 역이나 선로를 찾아 시트를 연다. 손가락 크기만큼 넓게 본다.
  Future<void> _tapped(math.Point<double> point) async {
    final map = _map;
    final sheet = widget.onFeature;
    if (map == null || sheet == null || !_styleReady) return;
    // Android는 눌린 자리와 사각형이 물리 픽셀이고 iOS는 논리 픽셀이다
    final android = Theme.of(context).platform == TargetPlatform.android;
    final scale = android ? MediaQuery.devicePixelRatioOf(context) : 1.0;
    final language = LocaleSettings.currentLocale.languageCode;
    final origin = (context.findRenderObject() as RenderBox?)?.localToGlobal(Offset.zero) ?? Offset.zero;
    final tap = origin + Offset(point.x / scale, point.y / scale);
    Future<List<Object?>> within(List<String> layers, double reach) async {
      final box = Rect.fromCenter(
        center: Offset(point.x, point.y),
        width: reach * scale * 2,
        height: reach * scale * 2,
      );
      _checkOpen(map);
      return (await map.queryRenderedFeaturesInRect(box, layers, null)).cast<Object?>();
    }

    Future<List<Object?>> at(List<String> layers) => within(layers, tapReach);
    final markers = await at([
      for (final suffix in _suffixes) ...['$markerLayer$suffix', '$markerRiddenLayer$suffix'],
    ]);
    if (markers.isNotEmpty) {
      final map = markers.first! as Map<Object?, Object?>;
      final id = (map['properties'] as Map<Object?, Object?>)['m'];
      if (id is num && mounted) sheet(MapFeature.marker(id.toInt()));
      return;
    }
    // 환승역: 승강장 노드는 그 노선, 통합 노드는 역 전체 (DESIGN §7.5). 통합 노드 안쪽이 승강장보다 먼저다
    if (!mounted) return;
    final hasOsm = ref.read(osmTilesProvider) != null;
    final transfer = await firstTransferHit(
      (layer, reach) => within([layer, if (hasOsm && osmTransferLayers.contains(layer)) '$layer$osmSuffix'], reach),
      isClosed: (feature) => ((feature as Map<Object?, Object?>)['properties'] as Map<Object?, Object?>)['closed'] == 1,
    );
    if (transfer case (final layer, final feature?)) {
      final props = ((feature as Map<Object?, Object?>)['properties'] as Map<Object?, Object?>);
      List<String> split(Object? v) => v is String && v.isNotEmpty ? v.split(',') : const [];
      final nodes = split(props['nodes']);
      final hub = layer == hubNodeLayer;
      final name = hub ? (props[language] ?? props['ja']) : null;
      if (nodes.isNotEmpty && mounted) {
        sheet(MapFeature.platform(
          nodes,
          lines: split(props['lines']).toSet(),
          at: tap,
          hub: hub,
          name: name is String && name.isNotEmpty ? name : null,
        ));
      }
      return;
    }
    final stations = await at([
      for (final suffix in _suffixes) ...[
        '$stationLayer$suffix',
        '$stationClosedLayer$suffix',
        for (final id in [...markLayers(stationMarkBase), ...stationSplitLayers]) '$id$suffix',
      ],
    ]);
    final lines = stations.isNotEmpty
        ? const <Object?>[]
        : await at([
            for (final suffix in _suffixes) ...[
              for (final id in riddenCurrentLayers) '$id$suffix',
              '$riddenClosedLayer$suffix',
              '$railLayer$suffix',
              '$railClosedLayer$suffix',
            ],
          ]);
    Map<String, Object?> props(Object? feature) {
      final map = feature as Map<Object?, Object?>;
      return (map['properties'] as Map<Object?, Object?>).cast<String, Object?>();
    }

    if (!mounted) return;
    if (stations.isNotEmpty) {
      // 지금 역과 폐역이 손가락 범위에 함께 들면 지금 역이다. 지도 엔진이 돌려주는 순서는 플랫폼마다 다르다
      final node = props(stations.firstWhere((feature) => props(feature)['closed'] == 0, orElse: () => stations.first))['node'];
      if (node is String) sheet(MapFeature.station(node));
    } else if (lines.isNotEmpty) {
      final edges = {
        for (final line in lines)
          if (props(line)['n'] case final num edge) edge.toInt(),
      };
      if (edges.isNotEmpty) sheet(MapFeature.edges(edges.toList(), at: tap));
    } else {
      widget.onEmpty?.call();
    }
  }

  List<String> get _suffixes => [
        '',
        if (ref.read(osmTilesProvider) != null) osmSuffix,
      ];

  /// 지도에 보내는 칠하기·층 갱신은 모두 [_flushMap] 하나를 지난다. 둘이 겹쳐 돌면 뒤에 시작한 것이 [LayerMemo]에서
  /// 「이미 보낸 값」을 건너뛰어 먼저 끝나고, 앞의 것이 남은 층을 옛 상태로 덮는다(칩을 빠르게 껐다 켤 때).
  void _askRefresh({required bool paint}) {
    _wantPaint = _wantPaint || paint;
    _refreshing = true;
    _refreshTimer?.cancel();
  }

  /// 저장 한 번이 스트림 여럿을 깨운다. 플랫폼 호출이 몰리지 않게 한 번으로 묶는다.
  void _refreshMap({bool paint = false}) {
    _askRefresh(paint: paint);
    _refreshTimer = Timer(const Duration(milliseconds: 24), () => unawaited(_flushMap()));
  }

  /// 누름에 바로 답한다. 보내는 중이면 그것이 끝난 뒤 마지막 상태로 한 번 더 돈다(연도를 끌 때 중간 해는 건너뛴다).
  void _repaintNow() {
    _askRefresh(paint: true);
    unawaited(_flushMap());
  }

  Future<void> _flushMap() async {
    if (_flushing) return;
    _flushing = true;
    try {
      // 스타일이 올라오는 동안은 쉰다. 다 올라오면 [onStyleLoadedCallback]이 다시 부른다
      while (_refreshing && mounted && _styleReady) {
        _flushGen = _styleGen;
        if (_wantImages) {
          _wantImages = false;
          // 탄 선은 그림이 필요 없어 먼저 칠한다. 표식 그림을 다 올릴 때까지 안 탄 지도로 비치지 않는다
          await _send(() async => _paintLines(await _shoot()));
          await _send(_addMarkerImages);
          continue;
        }
        final paint = _wantPaint;
        _refreshing = false;
        _wantPaint = false;
        // 스타일을 다시 싣는 동안처럼 플랫폼 호출이 던질 수 있다. 여기서 풀지 않으면 그 뒤의 갱신이
        // 모두 맨 위에서 돌아가 앱을 다시 켤 때까지 지도가 멈춘다. 못 보낸 값은 다음 갱신이 다시 보낸다
        await _send(() async => _draw(await _shoot(), paint: paint));
      }
    } finally {
      _flushing = false;
    }
  }

  /// 층마다 마지막으로 보낸 값. 달라진 필터와 보임만 보낸다.
  ///
  /// 새 스타일이 올라오면 새것으로 바꾼다. 옛 스타일에 보내던 값이 늦게 끝나도 새 기억에 적히지 않는다
  LayerMemo _sent = LayerMemo();

  /// 새 스타일에 처음부터 담는 보임과 필터. 스타일을 거듭 바꾸면 [_sent]는 아직 조금만 보낸 것이라 앞에 담은 것 위에 덧쓴다
  final _seedShown = <String, bool>{};
  final _seedFilters = <String, Object?>{};

  /// 새 스타일의 표식 그림을 올려야 한다
  bool _wantImages = false;

  Future<void> _setFilter(MapLibreMapController map, String layer, Object filter) async {
    _checkStyle(map);
    await _sent.filter(layer, filter, () => map.setFilter(layer, filter));
    _checkStyle(map);
  }

  /// 승차 선의 필터. 폐역 이름이 비킬 자리([rideBlockerLayer])도 같은 선을 고른다
  Future<void> _setRideFilter(MapLibreMapController map, String line, String suffix, Object filter) async {
    await _setFilter(map, '$line$suffix', filter);
    await _setFilter(map, '${rideBlockerLayer(line)}$suffix', filter);
  }

  Future<void> _setVisible(MapLibreMapController map, String layer, bool on) async {
    _checkStyle(map);
    await _sent.visible(layer, on, () => map.setLayerVisibility(layer, on));
    _checkStyle(map);
  }

  /// 마지막으로 칠한 것. 아직 칠하지 않았으면 null이다
  _Painted? _painted;

  /// 지금 상태를 한 장으로 뜬다
  Future<_MapShot> _shoot() async {
    // 「승차만」의 환승역은 승강장 노드 → 환승역이 있어야 고른다. 뜨기 전에 읽어 둔다
    if (_onlyRidden && !ref.read(stationHubsProvider).hasValue) {
      await ref.read(stationHubsProvider.future);
      if (!mounted) throw const _MapClosed();
    }
    final year = _year;
    return _MapShot(
      year: year,
      onlyRidden: _onlyRidden,
      showNames: _showNames,
      heat: _heat,
      showClosed: year != null || ref.read(displayOptionsProvider).showClosed,
      style: ref.read(mapStyleChoiceProvider),
      today: ref.read(todayProvider),
      selected: widget.selected,
      solo: ref.read(soloLineProvider),
      soloLine: ref.read(soloLineIdProvider),
      ridden: ref.read(riddenEdgesProvider).value,
      riddenLines: ref.read(riddenEdgeLinesProvider).value ?? const {},
      riddenNodes: ref.read(riddenNodesProvider).value ?? const {},
      years: year == null ? null : ref.read(riddenYearsProvider),
      planned: ref.read(plannedEdgesProvider).value ?? const {},
      plannedLines: ref.read(plannedEdgeLinesProvider).value ?? const {},
      marks: ref.read(stationMarksProvider),
      markers: ref.read(mapMarkersProvider).value ?? const [],
      hubs: ref.read(stationHubsProvider).value ?? const {},
      scores: _heat ? ref.read(prefScoresProvider(const BasisCurrent())) : const {},
    );
  }

  /// [shot]을 그린다. [paint]가 아니면 탄 선은 그대로 두고 층만 고친다. 마지막으로 칠한 해가 다르면 언제나 칠한다
  Future<void> _draw(_MapShot shot, {required bool paint}) async {
    if (paint || _painted?.year != shot.year) {
      if (!await _paintLines(shot)) return;
    }
    await _applyLayers(shot);
  }

  /// 탄 선만 칠한다. 아직 칠할 수 없으면 거짓이다
  Future<bool> _paintLines(_MapShot shot) async {
    final painter = _painter;
    final edges = shot.ridden;
    if (painter == null || edges == null) return false;
    final year = shot.year, years = shot.years, solo = shot.solo;
    // 연도를 막 켜서 아직 읽는 중이면 지금 칠을 그대로 둔다. 다 읽으면 듣는 곳(build)이 다시 부른다
    if (years != null && !years.hasValue && !years.hasError) return false;
    final shown = year == null
        ? solo?.ridden ?? edges
        : {
            for (final MapEntry(key: edge, value: first) in (years?.value ?? const <int, int>{}).entries)
              if (first <= year && (solo == null || solo.edges.contains(edge))) edge,
          };
    // 지금 지도는 오늘의 회사, 옛 철도망은 그해 마지막 날의 회사로 가린다. 함께 쓰는 선로는 탄 노선으로 가린다
    final tones = riddenEdgeTones(
      ref.read(networkProvider),
      shown,
      day: mapToneDay(today: shot.today, year: year),
      riddenLines: shot.riddenLines,
    );
    _painted = (year: year, edges: shown, tones: tones);
    await painter.paint(tones, year: year);
    return true;
  }

  /// 칠하기 뒤에 언제나 돈다. 저장으로 다시 칠해도 끈 층이 되살아나면 안 된다.
  Future<void> _applyLayers(_MapShot shot) async {
    final map = _map;
    if (map == null || _painter == null) return;
    final _MapShot(:solo, :year, :showClosed) = shot;
    final ridden = _shownSites(shot);
    final hubs = _shownHubs(shot);
    // 「곧 탈 구간」 흐린 실선: 탄 구간이 이긴다. 해 보기·승차만 보기에서는 그리지 않고 단독 보기는 그 노선만이다 (DESIGN §5.5)
    final planned = plannedPaint(
      ref.read(networkProvider),
      planned: shot.planned,
      ridden: shot.ridden ?? const {},
      plannedLines: shot.plannedLines,
      today: shot.today,
      soloEdges: solo?.edges,
      hidden: year != null || shot.onlyRidden,
    );
    for (final suffix in _suffixes) {
      await _setFilter(map, '$railLayer$suffix', railFilter(closed: false, only: solo?.edges, year: year));
      await _setFilter(map, '$railClosedLayer$suffix', railFilter(closed: true, only: solo?.edges, year: year));
      await _setFilter(map, '$railSoloLayer$suffix', solo == null ? noneFilter : railFilter(closed: false, only: solo.edges, year: year));
      await _setVisible(map, '$railLayer$suffix', !shot.onlyRidden);
      await _setVisible(map, '$railSoloLayer$suffix', solo != null && !shot.onlyRidden);
      await _setVisible(map, '$railClosedLayer$suffix', showClosed && !shot.onlyRidden);
      await _setVisible(map, '$riddenClosedLayer$suffix', showClosed);
      await _setVisible(map, '${rideBlockerLayer(riddenClosedLayer)}$suffix', showClosed);
      await _setVisible(map, '$stationClosedLayer$suffix', showClosed);
      await _setRideFilter(map, plannedOtherLayer, suffix, plannedFilter(planned.other));
      await _setRideFilter(map, plannedJrLayer, suffix, plannedFilter(planned.jr));
      // 단독 보기는 이름을 멀리서도 다는 따로 된 층이다. 전국 지도의 층(DESIGN §7.2 배율)은 단독 보기에서 끈다 (10-2회차 A2)
      await _setVisible(map, '$stationNameLayer$suffix', shot.showNames && solo == null);
      await _setVisible(map, '$stationClosedNameLayer$suffix', shot.showNames && showClosed && solo == null);
      await _setVisible(map, '$stationSoloNameLayer$suffix', shot.showNames && solo != null);
    }
    // 승강장·연결선·간접 환승선은 rail-osm에도 같은 층이 있다
    for (final id in [...transferLayers, if (ref.read(osmTilesProvider) != null) for (final id in osmTransferLayers) '$id$osmSuffix']) {
      await _setFilter(
        map,
        id,
        transferFilter(
          showClosed: showClosed,
          year: year,
          soloNodes: solo?.nodes,
          hubs: hubs,
          walk: id.startsWith(walkLayer),
          names: id == hubNameLayer,
        ),
      );
    }
    await _setFilter(
      map,
      hubSoloNameLayer,
      solo == null ? noneFilter : transferFilter(showClosed: showClosed, year: year, soloNodes: solo.nodes, names: true),
    );
    await _setVisible(map, hubNameLayer, shot.showNames && solo == null);
    await _setVisible(map, hubSoloNameLayer, shot.showNames && solo != null);
    // 원 자리 차단 층은 원을 그리는 통합 노드 층과 같은 것을 고른다. 이름을 꺼도 원 자리는 지킨다
    final hubCircles = transferFilter(showClosed: showClosed, year: year, soloNodes: solo?.nodes, hubs: hubs);
    await _setFilter(map, hubCircleBlockerLayer, solo == null ? hubCircles : noneFilter);
    await _setFilter(map, hubSoloCircleBlockerLayer, solo == null ? noneFilter : hubCircles);
    await _setVisible(map, hubCircleBlockerLayer, solo == null);
    await _setVisible(map, hubSoloCircleBlockerLayer, solo != null);
    // 일반·지형 지도의 층. 옛 철도망을 보는 중([year])에도 늘 지금 모습이라 연도와 상관없다 (DESIGN §7.2)
    if (ref.read(baseTilesProvider) != null) {
      for (final id in [...standardMapLayers, ...terrainMapLayers]) {
        await _setVisible(map, id, mapLayerShown(id, shot.style));
      }
    }
    await _applySoloLabels(map, shot);
    await _applyMarkers(map, shot);
    await _applyHeat(map, shot);
    final marks = shot.marks;
    // 탄 역 표시는 지금 기준이라 과거 화면에서는 비운다. 단독 보기는 그 노선의 역만 남긴다
    final shownMarks = year != null
        ? const StationMarks()
        : solo == null
            ? marks
            : marks.within(sites: solo.sites, nodes: solo.nodes);
    // 점의 색은 그 점에 닿는 탄 선의 갈래를 따른다(JR 녹색·그 밖 파랑·둘 다 반반, DESIGN §5.3·§7.2)
    final filters = markFilters(
      stationPaints(
        ref.read(networkProvider),
        shownMarks,
        _painted?.tones ?? const RiddenEdgeTones(),
        day: shot.today,
        hubOf: shot.hubs,
      ),
      showClosed: showClosed,
    );
    // 고리는 역 점과 같은 것을 고른다. 「승차만」이나 단독 보기로 점이 숨으면 고리도 숨는다(패널은 열린 채다)
    final selected = shot.selected;
    await _setFilter(map, selectedHubLayer,
        selectedHubFilter(selected?.hub, showClosed: showClosed, year: year, hubs: hubs, soloNodes: solo?.nodes));
    for (final suffix in _suffixes) {
      await _setFilter(map, '$selectedStationLayer$suffix', selectedStationFilter({if (selected?.hub == null) ?selected?.site}, showClosed: showClosed, year: year, ridden: ridden));
      for (final id in [...markLayers(stationMarkBase), ...stationSplitLayers]) {
        await _setFilter(map, '$id$suffix', filters[id]!);
      }
      for (final id in markLayers(platformMarkBase)) {
        await _setFilter(map, '$id$suffix', filters[id]!);
      }
      if (suffix.isEmpty) {
        for (final id in [...markLayers(hubMarkBase), ...hubSplitLayers]) {
          await _setFilter(map, id, filters[id]!);
        }
      }
      await _setFilter(map, '$stationLayer$suffix', stationFilter(closed: false, ridden: ridden, year: year));
      await _setFilter(map, '$stationClosedLayer$suffix', stationFilter(closed: true, ridden: ridden, year: year));
      await _setFilter(
        map,
        '$stationNameLayer$suffix',
        stationNameFilter(showClosed: showClosed, ridden: ridden, year: year, closed: false),
      );
      await _setFilter(
        map,
        '$stationClosedNameLayer$suffix',
        stationNameFilter(showClosed: showClosed, ridden: ridden, year: year, closed: true),
      );
      await _setFilter(
        map,
        '$stationSoloNameLayer$suffix',
        solo == null ? noneFilter : stationNameFilter(showClosed: showClosed, ridden: solo.sites, year: year, solo: true),
      );
    }
  }

  /// 마지막으로 GeoJSON 출처에 채운 단독 보기 상태 키. 같은 값이면 DB를 다시 읽지 않는다.
  String? _soloLabelsKey;

  /// 단독 보기 저배율(z5~z10 미만) 역 점과 이름표 GeoJSON을 갱신한다 (10-2회차 A2).
  Future<void> _applySoloLabels(MapLibreMapController map, _MapShot shot) async {
    final _MapShot(:solo, :showClosed) = shot;
    final active = solo != null && shot.showNames && shot.year == null;
    if (!active) {
      await _setVisible(map, soloStationDotLayer, false);
      await _setVisible(map, soloStationLabelLayer, false);
      if (_soloLabelsKey != null) {
        _soloLabelsKey = null;
        try {
          await map.setGeoJsonSource(soloLabelsSource, emptyGeoJson);
        } catch (e) {
          _checkStyle(map);
          logFailure('단독 이름표 소스 실패', e);
        }
      }
      return;
    }
    final key = '${shot.soloLine}|$showClosed|${LocaleSettings.currentLocale.languageCode}|${solo.nodes.length}';
    if (_soloLabelsKey != key) {
      final labels = await ref.read(mapPlacesProvider).labelled(solo.nodes);
      _checkStyle(map);
      final geojson = soloLabelsGeoJson(
        labels,
        closedNodes: solo.closedNodes,
        endNodes: solo.endNodes,
        hubWeights: solo.hubWeights,
        showClosed: showClosed,
      );
      try {
        await map.setGeoJsonSource(soloLabelsSource, geojson);
        _checkStyle(map);
        _soloLabelsKey = key;
      } catch (e) {
        _checkStyle(map);
        logFailure('단독 이름표 소스 실패', e);
      }
    }
    await _setVisible(map, soloStationDotLayer, true);
    await _setVisible(map, soloStationLabelLayer, true);
  }

  /// 통계의 타일 지도와 같은 값으로 칠한다.
  Future<void> _applyHeat(MapLibreMapController map, _MapShot shot) async {
    if (ref.read(baseTilesProvider) == null) return;
    // 꺼진 채로 있으면 고칠 것이 없다. 저장마다 필터 네 개를 보내지 않는다
    if (!shot.heat && !_heatPainted) return;
    _heatPainted = true;
    final levels = List.generate(heatLevels.length, (_) => <int>{});
    for (final MapEntry(key: pref, value: score) in shot.scores.entries) {
      if (heatLevel(score.ratio) case final level?) levels[level].add(pref);
    }
    for (final (level, prefs) in levels.indexed) {
      await _setFilter(map, '$heatLayer$level', heatFilter(prefs));
    }
    _heatPainted = shot.heat;
  }

  void _toggleYear(int thisYear) {
    setState(() => _year = _year == null ? thisYear : null);
    _repaintNow();
    if (_year != null) _refitJapanAfterLayout();
  }

  /// 마지막으로 전국 보기에 맞춘 카메라. 그 뒤 손으로 옮겼는지 가린다
  CameraPosition? _japanCamera;

  /// 지도가 아직 프로그램이 맞춘 자리 [fitted]에 그대로인가. 손으로 밀거나 당겼으면 아니다
  bool _stillAt(CameraPosition? fitted) {
    final now = _map?.cameraPosition;
    if (fitted == null || now == null) return false;
    return (now.target.latitude - fitted.target.latitude).abs() < 0.01 &&
        (now.target.longitude - fitted.target.longitude).abs() < 0.01 &&
        (now.zoom - fitted.zoom).abs() < 0.05;
  }

  /// 연도·도도부현 판을 켜면 칩 묶음이 길어진다. 전국 보기 그대로면 판이 그려진 뒤 그 아래로 다시 맞춰 北海道가 판에 가리지 않게 한다.
  /// 손으로 옮긴 지도는 그대로 둔다 (14회차)
  void _refitJapanAfterLayout() {
    if (!_stillAt(_japanCamera)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_send(_fitJapan));
    });
  }

  /// 「승차만」에 남는 역. 연도를 켜면 그해까지 탄 구간의 두 끝만이다: 그 뒤에 탄 역이 선 없는 땅에 떠 있지 않게 한다
  Set<String> _riddenNodes(_MapShot shot) =>
      shot.year == null ? shot.riddenNodes : publicNodesOfEdges(ref.read(networkProvider), _painted?.edges ?? const {});

  /// 역 점을 남길 지도 자리: 단독 보기의 역이나 「승차만」의 역. 가리지 않으면 null이다
  Set<int>? _shownSites(_MapShot shot) {
    if (shot.solo case final solo?) return solo.sites;
    if (!shot.onlyRidden) return null;
    final network = ref.read(networkProvider);
    return {for (final node in _riddenNodes(shot)) ?network.siteOf(node)};
  }

  /// 통합 노드를 남길 환승역: 「승차만」의 탄 역이 든 것. 가리지 않거나 단독 보기면(역으로 가린다) null이다
  Set<String>? _shownHubs(_MapShot shot) =>
      shot.solo != null || !shot.onlyRidden ? null : {for (final node in _riddenNodes(shot)) ?shot.hubs[node]};

  /// 고른 역 [selected]의 점이 「승차만」이나 단독 보기로 숨었는가
  bool _hides(_MapShot shot, MapSelection selected) {
    if (selected.hub case final hub?) {
      if (shot.solo case final solo?) {
        return !shot.hubs.entries.any((entry) => entry.value == hub && solo.nodes.contains(entry.key)) && !solo.nodes.contains(selected.node);
      }
      return !(_shownHubs(shot)?.contains(hub) ?? true);
    }
    final site = selected.site;
    return site != null && !(_shownSites(shot)?.contains(site) ?? true);
  }

  /// 탄 구간의 표식은 빨강이다. 승차만 볼 때는 탄 것만 남긴다.
  Future<void> _applyMarkers(MapLibreMapController map, _MapShot shot) async {
    final soloLine = shot.soloLine;
    final markers = [
      for (final marker in shot.markers)
        if (soloLine == null || marker.lineId == soloLine) marker,
    ];
    final ridden = shot.ridden ?? const <int>{};
    final hit = {
      for (final marker in markers)
        if (marker.edges.any(ridden.contains)) marker.id,
    };
    final rest = shot.onlyRidden ? const <int>{} : {for (final marker in markers) marker.id}.difference(hit);
    final visible = shot.showClosed && shot.year == null;
    for (final suffix in _suffixes) {
      await _setFilter(map, '$markerLayer$suffix', markerFilter(visible ? rest : const {}));
      await _setFilter(map, '$markerRiddenLayer$suffix', markerFilter(visible ? hit : const {}));
    }
  }

  /// 지도를 새로 만들 때 처음 볼 자리. 처음은 일본 한가운데이고, 그 뒤로는 마지막으로 보던 자리다
  CameraPosition _camera = const CameraPosition(target: LatLng(36.5, 137.5), zoom: 4.2);

  /// 지금 지도를 만든 화면 밀도
  double? _mapRatio;

  /// 스타일이 올라와 그림이 나온 지도의 화면 밀도. 지금 밀도와 다르면(처음, 새로 만든 지도) 덮개를 씌운다
  double? _drawnRatio;

  /// 밀도가 달라졌으면 앞 지도에 매인 것을 놓는다. 새 지도의 스타일이 올라오면 처음처럼 모두 다시 보낸다
  double _ratioOf(BuildContext context) {
    final ratio = MediaQuery.devicePixelRatioOf(context);
    if (_mapRatio != null && _mapRatio != ratio) {
      _map = null;
      _painter = null;
      _styleKey = null;
      _soloLabelsKey = null;
    }
    return _mapRatio = ratio;
  }

  /// iOS의 지도 엔진은 지도·나침반·출처(i)의 화면 읽기 이름을 기기 언어로 단다. 앱에서 고른 언어의 이름으로 바꾼다.
  /// Android 엔진의 이름은 기기 언어를 따르는 채로 둔다
  static const _labels = MethodChannel('app.noriori/map_labels');
  AppLocale? _labelled;

  Future<void> _sendLabels() async {
    if (!mounted || Theme.of(context).platform != TargetPlatform.iOS) return;
    final t = context.t;
    try {
      await _labels.invokeMethod<void>('set', {'map': t.tabs.map, 'compass': t.map.compass, 'about': t.map.about});
    } on Object catch (error) {
      logFailure('지도 화면 읽기 이름 실패', error);
    }
  }

  Object? _styleKey;
  String _style = '';

  /// 지도에 줄 스타일. 파일·테마·언어가 그대로면 앞의 것을 그대로 준다. 역 이름과 지명이 고른 언어 하나라 언어도 든다.
  ///
  /// 층을 처음부터 지금 보이는 대로 담는다. 고른 지도 스타일로 시작하고, 테마·언어를 바꿀 때는 마지막으로 보낸 필터(탄 선 등)를 옮긴다.
  /// 다 올라온 뒤에야 보내면 그동안 플레인 지도와 안 탄 선으로 비쳤다. 다시 보내는 일은 [onStyleLoadedCallback]이 그대로 한다
  String _styleFor(AppTokens tokens) {
    final key = (
      ref.watch(railTilesProvider),
      ref.watch(osmTilesProvider),
      ref.watch(baseTilesProvider),
      ref.watch(glyphsProvider),
      tokens,
      ref.watch(languageProvider),
    );
    if (key == _styleKey) return _style;
    _styleKey = key;
    _styleTokens = tokens;
    // 새 스타일이 다 올라올 때까지 층에 보내지 않는다. 도는 갱신은 다음 부름에서 멈춘다
    _styleGen++;
    _styleReady = false;
    _seedShown.addAll(_sent.shown);
    _seedFilters.addAll(_sent.filters);
    // 지켜보지 않는다. 지도 스타일을 바꿀 때는 층 보임만 바꾸고 스타일은 다시 싣지 않는다 (DESIGN §7.2)
    final choice = ref.read(mapStyleChoiceProvider);
    return _style = railStyle(
      tiles: key.$1,
      osmTiles: key.$2,
      baseTiles: key.$3,
      glyphs: key.$4,
      tokens: tokens,
      visible: {
        for (final id in [...standardMapLayers, ...terrainMapLayers]) id: mapLayerShown(id, choice),
        // 폐선을 끄고 켠 앱도 첫 그림부터 폐선이 없다
        if (!ref.read(displayOptionsProvider).showClosed)
          for (final suffix in _suffixes)
            for (final layer in _closedLayers) '$layer$suffix': false,
        ..._seedShown,
      },
      filters: _seedFilters,
    );
  }

  /// 폐선 표시를 끄면 함께 꺼지는 층
  static final _closedLayers = [
    railClosedLayer,
    riddenClosedLayer,
    rideBlockerLayer(riddenClosedLayer),
    stationClosedLayer,
    stationClosedNameLayer,
  ];

  /// 스타일 JSON을 만들 때 쓴 토큰. onStyleLoadedCallback이 테마 전환 직후에도 같은 테마의 표식 그림을 올리게 맞춘다
  AppTokens? _styleTokens;

  Future<void> _addMarkerImages() async {
    final map = _map;
    if (map == null) return;
    Future<void> add(String name, Uint8List png) async {
      _checkStyle(map);
      await map.addImage(name, png);
      _checkStyle(map);
    }

    final tokens = _styleTokens ?? context.tokens;
    // 반반 표식은 기기 배율로 그린다. 지도 라이브러리가 그림을 화면 배율로 읽어 바탕 원과 같은 dp가 된다
    final ratio = math.max(1.0, MediaQuery.devicePixelRatioOf(context));
    final plain = await markerTailImage(tokens.lineClosedUnridden);
    final red = await markerTailImage(tokens.lineClosedRidden);
    final dark = isDarkMapTokens(tokens);
    await add(markerImage(dark: dark), plain);
    await add(markerImage(dark: dark, ridden: true), red);
    await add(hubBlockerImage(dark: dark), await hubBlankImage(ratio));
    for (final length in roadNumberSizes) {
      final png = await roadNumberPng(length: length, fill: tokens.surface, border: tokens.lineClosedUnridden, ratio: ratio);
      await add(roadNumberImage(length, dark: dark), png);
    }
    // 반반 표식(왼쪽 JR 녹색, 오른쪽 그 밖 파랑). 테마별 이름으로 올려 지도 엔진의 옛 테마 그림 캐시와 섞이지 않게 한다
    for (final image in splitImages(dark: dark)) {
      final png = await splitMarkerPng(
        tier: image.tier,
        left: tokens.lineRiddenJr,
        right: tokens.lineRidden,
        center: tokens.surface,
        leftSolid: image.leftSolid,
        rightSolid: image.rightSolid,
        pixelRatio: ratio,
      );
      await add(image.name, png);
    }
  }

  /// 마지막으로 화면을 맞춘 단독 보기 노선.
  String? _fittedLine;

  /// 지도 위 단추·판의 배치. 단독 보기를 맞출 때 위쪽 묶음 아래부터 쓴다
  final _overlayKey = GlobalKey();

  /// 지금 지도 크기와, 단독 보기를 맞출 때의 지도 크기. 다르면 다시 맞춘다
  Size? _mapSize;
  Size? _fitSize;

  /// 단독 보기를 맞춘 자리와 그때까지 손이 닿은 횟수. 그 뒤 손으로 옮긴 지도는 크기가 바뀌어도 다시 맞추지 않는다
  CameraPosition? _lineCamera;
  int _lineTouches = 0;

  /// 검색창·칩·판 묶음 아래 끝(지도 위쪽에서 잰 높이). 아직 그려지지 않았으면 안전 여백과 고정 높이로 어림한다
  double _overlayBottom() => switch (_overlayKey.currentContext?.findRenderObject()) {
        RenderMapOverlay(hasSize: true, attached: true, :final contentBottom) => contentBottom,
        _ => MediaQuery.paddingOf(context).top + 160,
      };

  /// 단독 보기를 켜면 그 노선에 맞춘다. 위쪽은 검색창·칩·단독 칩 아래, 아래쪽은 시트와 전국 보기 단추 위다.
  /// 고정 여백(위 160)은 큰 글자에서 칩 묶음보다 작아 끝 역이 단독 칩 밑에 숨었고, 지도가 다 자리 잡기 전에 맞추면
  /// 남쪽 끝이 시트 밑으로 빠졌다 (기기 순회 2026-11-26 大阪市電東野田沢上江町線)
  Future<void> _fitLine(SoloLine solo) async {
    final places = ref.read(mapPlacesProvider);
    final box = await places.boundsOf(solo.nodes);
    if (box == null || !mounted) return;
    final labels = await places.labelled(solo.nodes);
    if (!mounted) return;
    final size = _mapSize ?? MediaQuery.sizeOf(context);
    _fitSize = size;
    _lineTouches = _touches;
    final camera = fitCamera(
      south: box.south,
      west: box.west,
      north: box.north,
      east: box.east,
      width: size.width,
      height: size.height,
      // 여백은 선 끝 기준이 아니라 역 이름표 끝 기준이다. 이름표 폭은 [marks]로 따로 넣는다
      // (一畑電車北松江線 서쪽 끝 이름표가 화면 왼쪽에서 잘림, 10회차 화면 순회 F5 2026-12-07)
      left: 16,
      right: 16,
      top: _overlayBottom() + 24,
      // 전국 보기 단추에 끝 역이 가리지 않게 띄운다
      bottom: widget.sheetHeight + 88,
      marks: [for (final label in labels) _labelMark(label)],
      // 단독 보기의 이름표는 [soloStationLabelMinZoom]부터 보인다 (10-2회차 A2)
      marksMinZoom: soloStationLabelMinZoom,
    );
    _lineCamera = await _moveTo(camera, size);
  }

  /// 역 점과 그 아래 이름표가 차지하는 화면 포인트 폭. 이름표는 지도 꼴(map_style.dart)과 같이 11pt 글자를 점 아래 가운데에 두고,
  /// 10em(110pt)이 넘으면 낱말 사이에서 줄을 바꾼다. 글꼴이 지도와 달라 1할 넉넉히 잡는다. 선만 맞출 때도 원 반지름만큼은 띄운다
  FitMark _labelMark(({String node, double lat, double lon, String name}) label) {
    const size = 11.0, maxWidth = size * 10, halo = 2.0, node = 8.0;
    double measure(String text) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: const TextStyle(fontSize: size, height: 1.2)),
        textDirection: TextDirection.ltr,
        textScaler: TextScaler.noScaling,
        locale: Localizations.maybeLocaleOf(context),
        maxLines: 1,
      )..layout();
      final width = painter.width * 1.1;
      painter.dispose();
      return width;
    }

    final full = measure(label.name);
    final longestWord = label.name.split(' ').map(measure).fold(0.0, math.max);
    final width = full <= maxWidth ? full : math.max(maxWidth, longestWord);
    final lines = (full / width).ceil().clamp(1, 4);
    final half = math.max(node, width / 2 + halo);
    // 이름표 위끝은 점에서 1.1em 아래(통합 노드 이름표, 역 이름표는 0.9em)다
    return (lat: label.lat, lon: label.lon, left: half, right: half, up: node, down: size * 1.1 + lines * size * 1.2 + halo);
  }

  /// 구한 가운데·배율로 옮긴 뒤, 실제로 보이는 폭을 재어 배율 차이를 한 번 바로잡는다.
  /// iOS는 배율을 고도로 바꿔 옮기는데, 그 변환이 지도 뷰 크기에 따라 0.2배율쯤 크게 나와 끝 역이 화면 가장자리에 붙었다 (기기 순회 2026-11-26 御黒門線)
  /// 마지막으로 옮긴 카메라를 돌려준다. 지도가 없거나 그사이 다른 이동이 시작됐으면 null이다
  Future<CameraPosition?> _moveTo(({double lat, double lon, double zoom}) camera, Size size) async {
    final map = _map;
    if (map == null) return null;
    final turn = ++_moveTurn;
    bool latest() => _open(map) && turn == _moveTurn;
    final target = LatLng(camera.lat, camera.lon);
    var moved = CameraPosition(target: target, zoom: camera.zoom);
    _programMove();
    // newLatLngZoom은 iOS에서 고도를 옛 가운데 위도로 바꾼다. 새 가운데로 바꾸는 newCameraPosition을 쓴다
    await map.moveCamera(CameraUpdate.newCameraPosition(moved));
    if (!latest()) return null;
    try {
      final seen = await map.getVisibleRegion();
      final width = seen.northeast.longitude - seen.southwest.longitude;
      final want = size.width / (512 * math.pow(2, camera.zoom)) * 360;
      if (!latest()) return null;
      if (width <= 0) return moved;
      final off = math.log(want / width) / math.ln2;
      if (off.abs() < 0.02) return moved;
      moved = CameraPosition(target: target, zoom: camera.zoom - off);
      _programMove();
      await map.moveCamera(CameraUpdate.newCameraPosition(moved));
    } on Object catch (error) {
      // 배율 바로잡기는 덤이다. 지도가 닫혔거나 보이는 범위를 못 읽으면 첫 이동만으로 둔다
      if (_open(map)) logFailure('지도 배율 바로잡기 실패', error);
    }
    if (!latest()) return null;
    _programMove();
    return moved;
  }

  /// 프로그램이 카메라를 옮긴 차례. 뒤에 시작한 이동이 있으면 앞 이동의 마무리(배율 바로잡기·끊긴 이동 잇기)는 하지 않는다.
  /// 하면 역 찾기 이동 중에 누른 「전국 보기」가 그 역으로 되돌아간다
  int _moveTurn = 0;

  /// 이 때까지 멈춘 카메라는 프로그램이 옮긴 것이다(전국 보기·단독 보기·역 찾기·이동 범위 보정). 손으로 옮긴 것만 보정한다
  DateTime _quietUntil = DateTime.fromMillisecondsSinceEpoch(0);

  void _programMove([Duration animation = Duration.zero]) =>
      _quietUntil = DateTime.now().add(animation + const Duration(milliseconds: 700));

  /// 지금 지도 크기의 이동 범위와 최소 배율. 지도 폭이 바뀌거나(회전·분할 화면) 높이가 지금까지보다 커질 때만 다시 구한다.
  /// 시트를 끌 때도, 키보드로 지도 높이만 줄었다 돌아올 때도 그대로다.
  ///
  /// 이동 범위·최소 배율이 바뀌어 지도에 다시 보내지면 MapLibre(`Map::setBounds`)는 지금 자리로 `jumpTo`해 진행 중인 카메라 애니메이션을 그 자리에서 끊는다(iOS·Android 같음).
  /// 검색에서 「지도에서 보기」를 누르면 키보드가 내려가며 지도 높이가 프레임마다 커졌고, 그때마다 새 범위가 가 역 찾기 이동이 출발점(z4~5)에서 멈췄다 (iOS 실화면 2026-12-20).
  /// 높이가 줄어든 동안은 더 큰 높이로 구한 범위(조금 더 넓음)를 그대로 쓴다
  ({double minZoom, GeoBox target})? _limits;
  Size? _limitsSize;

  ({double minZoom, GeoBox target}) _limitsFor(Size size) {
    final limits = _limits, last = _limitsSize;
    if (limits != null && last != null && size.width == last.width && size.height <= last.height) return limits;
    _limitsSize = size;
    // 전국 보기([_fitJapan])와 같은 여백. 칩 묶음은 아직 그려지지 않았을 수 있어 안전 여백 + 고정 높이로 어림한다([_overlayBottom]과 같은 값)
    return _limits = cameraLimits(
      width: size.width,
      height: size.height,
      left: 8,
      right: 8,
      top: MediaQuery.paddingOf(context).top + 160 + 8,
      bottom: widget.sheetHeight + 8,
      ios: Theme.of(context).platform == TargetPlatform.iOS,
    );
  }

  /// 손을 뗀 낮은 배율 지도에 일본 땅이 하나도 안 보이면 지금 배율 그대로 가장 가까운 땅 쪽으로 살짝 되돌린다 (DESIGN §7.2 이동 범위)
  void _nudgeIntoJapan() {
    final map = _map;
    final camera = map?.cameraPosition;
    final size = _mapSize;
    if (map == null || camera == null || size == null || DateTime.now().isBefore(_quietUntil)) return;
    final to = japanNudge(
      lat: camera.target.latitude,
      lon: camera.target.longitude,
      zoom: camera.zoom,
      width: size.width,
      height: size.height,
      top: _overlayBottom(),
      bottom: widget.sheetHeight,
      // 오른쪽 아래 지도 스타일·전국 보기 단추 줄(오른쪽 14 + 단추 48 + 틈 8). 넓게 본 지도에서 일본이 그 뒤에만 걸치면 보정한다
      right: 14 + 48 + 8,
      boxes: japanLandBoxes,
    );
    if (to == null) return;
    unawaited(_send(() => _animateTo(CameraPosition(target: LatLng(to.lat, to.lon), zoom: camera.zoom), const Duration(milliseconds: 250))));
  }

  /// 프로그램이 카메라를 애니메이션으로 옮긴다. 다 옮긴 뒤 실제 자리를 물어 목표와 다르면(애니메이션이 중간에 끊김) 목표로 바로 옮긴다.
  /// 애니메이션은 지도 옵션이 새로 가거나(`Map::setBounds` → `jumpTo`) 손이 닿으면 끊긴다. 손이 닿은 때는 그대로 둔다
  Future<void> _animateTo(CameraPosition to, Duration duration) async {
    final map = _map;
    if (map == null) return;
    final turn = ++_moveTurn;
    bool latest() => _open(map) && turn == _moveTurn;
    _programMove(duration);
    final touched = _touches;
    await map.animateCamera(CameraUpdate.newCameraPosition(to), duration: duration);
    if (!latest()) return;
    try {
      final now = await map.queryCameraPosition();
      if (!latest() || now == null || _touches != touched) return;
      // 목표 배율에서 4포인트·배율 0.05 넘게 어긋나면 끊긴 것이다
      final slack = 4 / (512 * math.pow(2, to.zoom)) * 360;
      final off = (now.target.latitude - to.target.latitude).abs() > slack ||
          (now.target.longitude - to.target.longitude).abs() > slack ||
          (now.zoom - to.zoom).abs() > 0.05;
      if (off) {
        _programMove();
        await map.moveCamera(CameraUpdate.newCameraPosition(to));
      }
    } on Object catch (error) {
      // 자리 확인은 덤이다. 지도가 닫혔으면 처음 애니메이션만으로 둔다
      if (_open(map)) logFailure('지도 이동 확인 실패', error);
    }
    _programMove();
  }

  /// 손이 지도에 닿은 횟수. 프로그램 이동 중에 손이 닿았으면 끊긴 이동을 다시 하지 않는다
  int _touches = 0;

  /// 지도가 아직 준비되지 않았을 때 받은 역. 스타일이 다 올라오면 옮긴다
  String? _pendingFocus;

  /// 그 역을 가운데 두고 역 이름과 환승 연결선이 보이는 배율로 옮긴다
  Future<void> _focusNode(String node) async {
    if (_map == null || _painter == null) {
      _pendingFocus = node;
      return;
    }
    final at = await ref.read(mapPlacesProvider).positionOf(node);
    if (!mounted) return;
    if (at == null) {
      // 좌표를 모르는 역이다. 처음 여는 지도면 빈 처음 자리에 남지 않게 전국을 맞춘다
      if (_fitted) return;
      _fitted = true;
      return _fitJapan();
    }
    _fitted = true;
    // newLatLngZoom은 iOS에서 고도를 옛 가운데 위도로 바꿔 배율이 어긋난다(z4 東京 → 根室 z14가 z13.8쯤). 새 가운데로 바꾸는 newCameraPosition을 쓴다
    _focusing = true;
    try {
      await _animateTo(CameraPosition(target: LatLng(at.$1, at.$2), zoom: 14), const Duration(milliseconds: 600));
    } finally {
      _focusing = false;
    }
    await _revealSelected();
  }

  /// 가림을 마지막으로 본 역과 패널 높이.
  (MapSelection, double)? _revealed;

  /// 역 찾기로 옮기는 중이다. 그동안은 가림을 보지 않고 다 옮긴 뒤에 본다
  bool _focusing = false;

  /// 고른 역이 패널에 가렸거나 위 끝에 [revealMargin]보다 가까우면 배율은 그대로 두고 드러날 만큼만 지도를 민다.
  Future<void> _revealSelected() async {
    final selected = widget.selected;
    final size = _mapSize;
    if (selected == null || _focusing || size == null || _map == null) return;
    final at = await ref.read(mapPlacesProvider).positionOf(selected.node);
    final camera = _map?.cameraPosition;
    if (at == null || camera == null || !mounted || widget.selected != selected || _focusing) return;
    // 「승차만」이나 단독 보기로 점이 숨은 역으로는 지도를 옮기지 않는다
    final shot = await _shoot();
    if (!mounted || widget.selected != selected || _focusing || _hides(shot, selected)) return;
    // 같은 역·같은 높이에서 한 번만 본다. 패널을 끌 때마다 보면 손으로 옮긴 지도를 되돌린다
    final seen = (selected, widget.sheetHeight);
    if (seen == _revealed) return;
    _revealed = seen;
    final to = revealTarget(
      lat: at.$1,
      center: camera.target.latitude,
      zoom: camera.zoom,
      height: size.height,
      bottom: widget.sheetHeight + revealMargin,
    );
    if (to == null) return;
    await _animateTo(CameraPosition(target: LatLng(to, camera.target.longitude), zoom: camera.zoom), const Duration(milliseconds: 250));
  }

  Future<void> _fitJapan() async {
    final size = _mapSize ?? MediaQuery.sizeOf(context);
    // 단독 보기와 같이 가운데·배율을 직접 구한다 (fitCamera)
    final camera = fitCamera(
      south: japanFitBox.south,
      west: japanFitBox.west,
      north: japanFitBox.north,
      east: japanFitBox.east,
      // 최소 배율은 이동 범위와 같다. 그보다 멀리 맞추면 지도가 받아들이지 않는다
      minZoom: _limitsFor(size).minZoom,
      width: size.width,
      height: size.height,
      left: 8,
      right: 8,
      // 고정 여백(안전 여백 + 96)은 연도 판·도도부현 범례가 열리면 北海道를 덮었다. 단독 보기처럼 칩 묶음 아래 끝에서 잰다 (14회차)
      top: _overlayBottom() + 8,
      bottom: widget.sheetHeight + 8,
    );
    final moved = await _moveTo(camera, size);
    if (moved != null) _japanCamera = moved;
  }

  void _toggle(void Function() change) {
    setState(change);
    _repaintNow();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(riddenEdgesProvider, (_, next) => _refreshMap(paint: true));
    // 함께 쓰는 선로의 색은 탄 노선을 따른다. 노선을 다 읽으면 다시 칠한다
    ref.listen(riddenEdgeLinesProvider, (_, next) => _refreshMap(paint: true));
    // 켜져 있을 때만 듣는다. 듣지 않는 스트림은 읽어도 늘 읽는 중이라, 읽기만 하면 어느 해에도 칠하지 못한다
    if (_year != null) ref.listen(riddenYearsProvider, (_, next) => _refreshMap(paint: true));
    if (_heat) ref.listen(prefScoresProvider(const BasisCurrent()), (_, next) => _refreshMap());
    // 예정 기록을 더하거나 고치거나 그날이 오면 점선을 바로 다시 그린다
    ref.listen(plannedEdgesProvider, (_, next) => _refreshMap());
    ref.listen(plannedEdgeLinesProvider, (_, next) => _refreshMap());
    ref.listen(stationHubsProvider, (_, next) => _refreshMap());
    ref.listen(riddenNodesProvider, (_, next) => _refreshMap());
    ref.listen(stationMarksProvider, (_, next) => _refreshMap());
    ref.listen(displayOptionsProvider, (_, next) => _refreshMap());
    // 지도 스타일은 층 보임만 바꾼다. 스타일을 다시 싣지 않아 카메라와 칠하기가 그대로다
    ref.listen(mapStyleChoiceProvider, (_, next) => _refreshMap());
    ref.listen(mapMarkersProvider, (_, next) => _refreshMap());
    ref.listen(mapFocusProvider, (_, next) {
      if (next != null) unawaited(_send(() => _focusNode(next.node)));
    });
    ref.listen(soloLineProvider, (before, next) {
      _repaintNow();
      // 단독 보기의 노선이 바뀔 때마다 맞춘다. 기록으로 탄 구간만 바뀐 때는 그대로 둔다
      // (켜져 있는 채로 다른 노선으로 바꾸면 앞 노선 자리에 남던 것, 7회차 화면 시험 2026-11-14)
      final lineId = ref.read(soloLineIdProvider);
      if (next == null) {
        _fittedLine = null;
      } else if (lineId != _fittedLine) {
        _fittedLine = lineId;
        unawaited(_send(() => _fitLine(next)));
      }
    });
    final showClosed = ref.watch(displayOptionsProvider).showClosed;
    final tokens = context.tokens;
    final ratio = _ratioOf(context);
    final language = ref.watch(languageProvider);
    if (language != _labelled) {
      _labelled = language;
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_sendLabels()));
    }
    final score = ref.watch(scoreTableProvider(const BasisCurrent())).value?.total;
    final sheet = widget.sheet;
    final ground = mapGroundColor(tokens, ref.watch(mapStyleChoiceProvider), hasBase: ref.watch(baseTilesProvider) != null);
    return LayoutBuilder(builder: (context, constraints) {
      final size = constraints.biggest;
      final limits = _limitsFor(size);
      if (size != _mapSize) {
        _mapSize = size;
        // 단독 보기를 맞춘 뒤 지도 크기가 바뀌었으면(화면 전환 중에 맞춘 경우) 새 크기로 다시 맞춘다.
        // 손으로 옮긴 지도는 그대로 둔다: 검색을 열면 키보드가 지도 높이를 줄였다 늘인다
        final solo = ref.read(soloLineProvider);
        final untouched = _touches == _lineTouches || _stillAt(_lineCamera);
        if (solo != null && _fittedLine != null && _fitSize != null && _fitSize != size && untouched) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) unawaited(_send(() => _fitLine(solo)));
          });
        }
      }
      return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: tokens.land),
        // 손이 닿은 것만 센다(끊긴 프로그램 이동을 다시 할지 가린다). 지도 제스처는 그대로 지도로 간다
        Listener(
          onPointerDown: (_) => _touches++,
          child: MapLibreMap(
            // 화면 밀도가 켜 둔 채 바뀌면(Android 화면 크기 설정, 접이식의 다른 화면) 새로 만든다. 지도 엔진은 만들 때의 밀도로
            // 글자·선·출처(i) 자리를 정해 두어, 그대로 두면 옛 크기로 남고 (i)가 시트 밑에 깔렸다
            key: ValueKey(ratio),
            styleString: _styleFor(tokens),
            initialCameraPosition: _camera,
            // 이동 범위와 최소 배율 (DESIGN §7.2). 일본이 화면에서 사라질 만큼 멀리 밀거나 줄이지 못한다
            minMaxZoomPreference: MinMaxZoomPreference(limits.minZoom, 17.5),
            cameraTargetBounds: CameraTargetBounds(LatLngBounds(
              southwest: LatLng(limits.target.south, limits.target.west),
              northeast: LatLng(limits.target.north, limits.target.east),
            )),
            rotateGesturesEnabled: false,
            tiltGesturesEnabled: false,
            compassEnabled: false,
            attributionButtonPosition: AttributionButtonPosition.bottomLeft,
            // 여백을 바꾸면 범례 단추의 자리([MapInfoMark])도 다시 잰다
            attributionButtonMargins: math.Point(10, widget.sheetHeight + 10),
            attributionButtonColor: tokens.textMuted,
            // Android의 지도 면은 첫 그림 전에 검다. 엔진이 그동안 보일 색(기본값은 투명)도 덮개와 같게 준다
            foregroundLoadColor: ground,
            trackCameraPosition: true,
            // 새 지도의 스타일은 아직 올라오지 않았다. 앞 지도에 매인 것을 놓고 스타일이 올라온 뒤에 처음부터 보낸다
            onMapCreated: (map) {
              _map = map;
              _painter = null;
              _styleReady = false;
              _styleGen++;
            },
            onMapClick: (point, _) => unawaited(_send(() => _tapped(point))),
            // 쓰지 않는 핀·선 주석 층은 만들지 않는다
            annotationOrder: const [],
            onCameraIdle: () {
              _camera = _map?.cameraPosition ?? _camera;
              final zoom = _map?.cameraPosition?.zoom;
              if (zoom != null && (zoom < heatMaxZoom) != _heatInView) {
                setState(() => _heatInView = zoom < heatMaxZoom);
              }
              _nudgeIntoJapan();
            },
            onStyleLoadedCallback: () {
              // 스타일을 읽는 사이에 지도가 닫혔으면 할 일이 없다
              final map = _map;
              if (map == null || !mounted) return;
              if (_drawnRatio != ratio) {
                unawaited(WidgetsBinding.instance.endOfFrame.then((_) {
                  if (mounted) setState(() => _drawnRatio = ratio);
                }));
              }
              // 새 스타일의 층은 처음 값이다. 보낸 값을 잊고 모두 다시 보낸다. 앞 스타일에 보내던 갱신은 멈춘다
              _styleGen++;
              _styleReady = true;
              _sent = LayerMemo();
              _soloLabelsKey = null;
              _heatPainted = true;
              unawaited(_sendLabels());
              _painter = _FilterPaint((line, suffix, filter) => _setRideFilter(map, line, suffix, filter), _suffixes);
              // 지도가 새로 만들어졌으면 이미 맡겨진 역부터 보인다
              final pending = _pendingFocus ?? (_fitted ? null : ref.read(mapFocusProvider)?.node);
              _pendingFocus = null;
              if (pending != null) {
                unawaited(_send(() => _focusNode(pending)));
              } else if (!_fitted) {
                _fitted = true;
                // 스타일을 읽는 사이에 켠 단독 보기는 전국 보기가 덮지 않는다
                final solo = ref.read(soloLineProvider);
                unawaited(_send(() => solo == null ? _fitJapan() : _fitLine(solo)));
              }
              // 그림 올리기도 묶음 갱신이 맡는다. 그사이 깨어난 스트림의 갱신과 겹쳐 돌지 않고 실패도 기록된다
              _wantImages = true;
              _repaintNow();
            },
          ),
        ),
        MapStartCover(color: ground, covered: _drawnRatio != ratio),
        const MapTopScrim(),
        _overlay(constraints, score: score, showClosed: showClosed),
        // 시트가 스스로 높이를 정한다. 끌어 올리면 지도를 덮는다
        ?sheet,
      ],
    );
    });
  }

  /// 지도 위의 검색창·칩·판·단추 ([MapOverlay])
  Widget _overlay(BoxConstraints constraints, {required Score? score, required bool showClosed}) {
    final t = context.t.map;
    final tokens = context.tokens;
    final padding = MediaQuery.paddingOf(context);
    final platform = Theme.of(context).platform;
    final bar = MapTopBar(
      label: t.search,
      score: score,
      onSearch: () => context.push('/search'),
      chips: MapFilterChips(
        onlyRidden: _onlyRidden,
        showClosed: showClosed,
        showNames: _showNames,
        heatChip: ref.watch(baseTilesProvider) != null,
        heat: _heat,
        year: _year != null,
        onRidden: () => _toggle(() => _onlyRidden = !_onlyRidden),
        onClosed: () => ref.read(displayOptionsProvider.notifier).update(showClosed: !showClosed),
        onNames: () => _toggle(() => _showNames = !_showNames),
        onHeat: () {
          _toggle(() => _heat = !_heat);
          if (_heat) _refitJapanAfterLayout();
        },
        onYear: () => _toggleYear(int.parse(ref.read(todayProvider).substring(0, 4))),
      ),
    );
    final cards = [
      if (ref.watch(soloLineIdProvider) case final solo?)
        FilterPill(
          label: nameIn(ref.watch(nameBookProvider).lines, solo),
          tail: '· ${t.soloOff}',
          selected: true,
          elevated: true,
          onTap: () => ref.read(soloLineIdProvider.notifier).set(null),
        ),
      if (_heat && _heatInView) const MapHeatLegend(),
      if (_year case final year?)
        MapYearPanel(
          year: year,
          first: ref.watch(floorYearProvider),
          last: int.parse(ref.watch(todayProvider).substring(0, 4)),
          onChanged: (year) => _toggle(() => _year = year),
        ),
      ?widget.notice,
    ];
    final short = constraints.maxHeight - widget.sheetHeight - padding.top < MapOverlay.shortHeight;
    final legendVisible = legendButtonVisible(sheetHeight: widget.sheetHeight, mapHeight: constraints.maxHeight);
    return MapOverlay(
      key: _overlayKey,
      sheetHeight: widget.sheetHeight,
      padding: padding,
      legendBottom: MapLegendButton.bottomOf(platform),
      // iOS의 지도 엔진은 출처(i)를 안전 여백만큼 안으로 들여 그린다. 범례 단추도 같은 축에 둔다
      legendLeft: platform == TargetPlatform.iOS ? padding.left : 0,
      legendVisible: legendVisible,
      bar: MapPanelColumn(children: [
        MeasureSize(
          onSize: (size) {
            if (mounted) widget.overlay?.value = MapOverlay.topGap + size.height;
          },
          child: bar,
        ),
        if (short) ...cards,
      ]),
      cards: MapPanelColumn(children: short ? const [] : cards),
      // 일반·지형 지도는 온라인 배경과 내장 배경의 가림막이 함께 있어야 한다. 내장 배경이 없으면 고를 것이 없다
      style: ref.watch(baseTilesProvider) == null
          ? null
          : MapStyleButton(
              chosen: ref.watch(mapStyleChoiceProvider) != MapStyleChoice.plain,
              tooltip: t.mapStyle,
              onPressed: () => showMapStylePicker(context, ref),
            ),
      whole: MapFloating(
        child: IconButton(
          tooltip: t.wholeJapan,
          icon: Icon(Icons.zoom_out_map, size: 22, color: tokens.text),
          onPressed: () => unawaited(_send(_fitJapan)),
        ),
      ),
      // 범례 단추. 왼쪽 아래 지도 출처(i) 바로 위에 크기와 세로 축을 맞춘다([MapInfoMark]). 시트가 지도의 반을 덮으면 서서히 숨는다 (DESIGN §7.2)
      legend: MapLegendAnchor(visible: legendVisible, showClosed: showClosed, heat: _heat, year: _year),
    );
  }
}
