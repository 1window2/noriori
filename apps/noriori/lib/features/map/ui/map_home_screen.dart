import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/log.dart';
import '../../../app/session_providers.dart';
import '../../../app/shown_name.dart';
import '../../../app/spotlight_provider.dart';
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
import '../mercator.dart';
import 'map_home_panels.dart';
import 'map_legend_sheet.dart';
import 'map_overlay.dart';
import 'map_style_picker.dart';
import 'marker_images.dart';
import 'split_marker.dart';
import 'spotlight_painter.dart';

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
        picked = null,
        name = null;

  /// 환승역의 승강장 노드나 통합 노드 (DESIGN §7.5). [lines]가 비면 [nodes]의 모든 노선이다.
  /// [hub]면 통합 노드를 눌러 역 전체를 연 것이고 [name]은 그 역 이름이다. 단독 보기에서 노선의 점을 눌러 열었으면 [picked]가 그 역이다.
  const MapFeature.platform(this.nodes, {this.lines = const {}, this.at, this.hub = false, this.picked, this.name})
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
        picked = null,
        name = null;

  const MapFeature.marker(int this.marker)
      : node = null,
        edges = const [],
        at = null,
        nodes = const [],
        lines = const {},
        hub = false,
        picked = null,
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
  final String? picked;
  final String? name;
}

/// 손가락 범위(반폭, dp). 통합 노드의 안쪽 범위는 가장 큰 탄 표시의 바깥 반지름 6.5(반지름 5 + 테 1.5, [markRadius]·[markStroke])에 여유 5.5를 더한 것이다.
const tapReach = 16.0;
const hubCoreReach = 12.0;

/// 환승역 탭 판정 차례 (DESIGN §7.5, 13회차). 지도 엔진이 돌려주는 순서는 플랫폼마다 달라 층마다 따로 묻는다:
/// 통합 노드 안쪽(작은 사각형) → 승강장 노드(손가락 범위) → 통합 노드 가장자리(손가락 범위).
/// 승강장과 통합 노드는 폐역 층([closedTwins])도 한 번에 묻는다.
const transferTapSteps = [(hubNodeLayer, hubCoreReach), (platformLayer, tapReach), (hubNodeLayer, tapReach)];

/// 노선 단독 보기의 차례. 환승역은 그 노선의 점 하나뿐이다
const soloTapSteps = [(soloHubLayer, tapReach)];

/// 지금 역의 층 → 같은 것의 폐역 층
const closedTwins = {platformLayer: platformClosedLayer, hubNodeLayer: hubNodeClosedLayer, soloHubLayer: soloHubClosedLayer};

/// 차례의 [layer]를 물을 때 함께 묻는 층 모두. 폐역 짝과 단독 보기의 탄 표시·반반 표식이고, [osm]이면 rail-osm의 짝도다.
/// 탄 폐역의 표시는 폐역 점(z11.5부터)보다 먼저 보이므로 그 점만 물으면 보이는 역이 눌리지 않는다.
List<String> tapLayersOf(String layer, {required bool osm}) => [
      for (final asked in [
        layer,
        ?closedTwins[layer],
        if (layer == soloHubLayer) ...[...markLayers(soloHubMarkBase), ...soloHubSplitLayers],
      ]) ...[
        asked,
        if (osm && (osmTransferLayers.contains(asked) || soloHubLayers.contains(asked))) '$asked$osmSuffix',
      ],
    ];

/// [steps] 차례대로 [query]해 처음 맞은 층과 그 기능을 돌려준다. 하나도 없으면 null이다. 한 층에서 지금 역과 폐역이 함께 맞으면 지금 역이다
/// ([isClosed]): 지도 엔진이 돌려주는 순서는 플랫폼과 선형 파일마다 다르다.
/// 폐역만 맞았으면 같은 범위의 지금 일반 역([openStation])에 양보한다: 층은 [stationLayer]다. 지금 역인 환승역과 일반 역 사이의 차례는 그대로다.
Future<(String layer, T feature)?> firstTransferHit<T>(
  Future<List<T>> Function(String layer, double reach) query, {
  required bool Function(T feature) isClosed,
  List<(String layer, double reach)> steps = transferTapSteps,
  Future<T?> Function(double reach)? openStation,
}) async {
  for (final (layer, reach) in steps) {
    final hits = await query(layer, reach);
    if (hits.isEmpty) continue;
    final open = hits.where((hit) => !isClosed(hit)).firstOrNull;
    if (open != null) return (layer, open);
    final station = await openStation?.call(reach);
    return station == null ? (layer, hits.first) : (stationLayer, station);
  }
  return null;
}

/// 보내던 지도가 닫혔거나 그 스타일이 바뀌었다. 이어지던 갱신을 그 자리에서 멈추게 한다
final class _MapClosed implements Exception {
  const _MapClosed();
}

/// 지도에서 고른 역(역 상세 패널이 연 역). 고리를 두르고, 패널에 가리면 지도를 밀어 보인다.
final class MapSelection {
  const MapSelection({required this.node, this.site, this.hub, this.whole = false});

  /// 자리를 재는 노드.
  final String node;

  /// 지도 자리 번호(타일 `g`). 환승역이면 쓰지 않는다.
  final int? site;
  final String? hub;

  /// 환승역을 통째로 골랐다. [node]는 그 대표일 뿐이라 이미 닫힌 옛 역일 수 있다
  final bool whole;

  @override
  bool operator ==(Object other) =>
      other is MapSelection && other.node == node && other.site == site && other.hub == hub && other.whole == whole;

  @override
  int get hashCode => Object.hash(node, site, hub, whole);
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
    this.spot,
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

  /// 지도 스포트라이트. 이것이 있으면 다른 값은 모두 비어 있다 ([_MapHomeScreenState._spotShot]). 아직 읽는 중이면 꼴이 null이다
  final ({SpotlightShape? shape, SpotPlaces? places, String? picked, String? day})? spot;
}

/// 마지막으로 칠한 해와 구간, 그 갈래. 탄 점의 색과 「승차만」의 역이 이것을 따른다 (DESIGN §5.3)
typedef _Painted = ({int? year, Set<int> edges, RiddenEdgeTones tones});

/// [SpotlightPainter]가 지금 지도에 닿는 길
final class _SpotCanvas implements SpotlightCanvas {
  const _SpotCanvas(this._screen, this._map);

  final _MapHomeScreenState _screen;
  final MapLibreMapController _map;

  @override
  Future<bool> filter(String layer, Object filter) => _screen._setFilter(_map, layer, filter);

  @override
  Future<bool> visible(String layer, bool on) => _screen._setVisible(_map, layer, on);

  @override
  Future<bool> properties(String layer, Map<String, Object> properties) =>
      _screen._sendLayer(_map, () => _screen._sent.paint(layer, properties, () => _map.setLayerProperties(layer, _typed(properties))));

  @override
  Future<bool> source(String id, Map<String, Object> geojson) => _screen._sendLayer(_map, () => _map.setGeoJsonSource(id, geojson));

  @override
  Future<bool> image(String name, Future<Uint8List> Function() draw) => _screen._sendLayer(_map, () async {
        final png = await draw();
        _screen._checkStyle(_map);
        await _map.addImage(name, png);
      });

  static LayerProperties _typed(Map<String, Object> properties) => switch (properties.keys.first.split('-').first) {
        'line' => LineLayerProperties.fromJson(properties),
        'circle' => CircleLayerProperties.fromJson(properties),
        _ => SymbolLayerProperties.fromJson(properties),
      };
}

/// 패널 위 끝에서 이만큼 안쪽이면 고른 역이 가린 것으로 본다.
const revealMargin = 40.0;

/// 지도 홈. 지도가 주인공이고 점수는 작은 캡슐이다.
class MapHomeScreen extends ConsumerStatefulWidget {
  const MapHomeScreen({
    super.key,
    this.notice,
    this.sheet,
    this.sheetHeight = 0,
    this.liveHeight,
    double? marksHeight,
    this.onFeature,
    this.onEmpty,
    this.selected,
    this.settled = 0,
    this.overlay,
  }) : marksHeight = marksHeight ?? sheetHeight;

  /// 기능끼리 직접 만나지 않도록 안내와 시트는 앱이 끼워 준다.
  final Widget? notice;
  final Widget? sheet;
  final double sheetHeight;

  /// 끄는 동안에도 따라가는 시트 높이. 오른쪽 단추만 본다.
  final ValueListenable<double>? liveHeight;

  /// 지금 보이는 시트의 높이. 범례 단추와 출처(i)가 앉고, 스포트라이트의 카메라가 이만큼 비운다. 카드에서 노선 목록을 펼치면 [sheetHeight]보다 높다.
  /// 이것만 바뀌어서는 카메라가 움직이지 않는다. 다음에 맞출 때 쓴다.
  final double marksHeight;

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
  void initState() {
    super.initState();
    // 지도 탭을 처음 여는 길이 스포트라이트였다. 돌아갈 자리는 없다
    _wantSpotFit = _spotlit;
  }

  @override
  void didUpdateWidget(MapHomeScreen old) {
    super.didUpdateWidget(old);
    if (widget.sheetHeight != old.sheetHeight) _refitSpot();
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

  /// 지도에 보내는 일을 돌린다. 보내는 중에 지도가 닫힌 것은 실패가 아니고, 그 밖의 실패는 남기기만 한다.
  /// 끝까지 보냈으면 참이다
  Future<bool> _send(Future<void> Function() work) async {
    try {
      await work();
      return true;
    } on Object catch (error) {
      if (mounted && error is! _MapClosed) logFailure('지도 갱신 실패', error);
      return false;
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

    if (_spotlit) return _tappedSpot(map, within);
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
    final solo = ref.read(soloLineProvider) != null;
    bool isClosed(Object? feature) => ((feature as Map<Object?, Object?>)['properties'] as Map<Object?, Object?>)['closed'] == 1;
    final openStations = [
      for (final suffix in _suffixes) ...[
        '$stationLayer$suffix',
        for (final id in [...markLayers(stationMarkBase), ...stationSplitLayers]) '$id$suffix',
      ],
    ];
    final transfer = await firstTransferHit(
      (layer, reach) => within(tapLayersOf(layer, osm: hasOsm), reach),
      steps: solo ? soloTapSteps : transferTapSteps,
      isClosed: isClosed,
      openStation: (reach) async => (await within(openStations, reach)).where((feature) => !isClosed(feature)).firstOrNull,
    );
    if (transfer case (final layer, final feature?)) {
      final props = ((feature as Map<Object?, Object?>)['properties'] as Map<Object?, Object?>);
      if (layer == stationLayer) {
        if (props['node'] case final String node when mounted) sheet(MapFeature.station(node));
        return;
      }
      List<String> split(Object? v) => v is String && v.isNotEmpty ? v.split(',') : const [];
      final nodes = split(props['nodes']);
      final hub = layer == hubNodeLayer || layer == soloHubLayer;
      final name = hub ? (props[language] ?? props['ja']) : null;
      if (nodes.isNotEmpty && mounted) {
        sheet(MapFeature.platform(
          nodes,
          lines: split(props['lines']).toSet(),
          at: tap,
          hub: hub,
          picked: layer == soloHubLayer ? props['node'] as String? : null,
          name: name is String && name.isNotEmpty ? name : null,
        ));
      }
      return;
    }
    var stations = await at([...openStations, for (final suffix in _suffixes) '$stationClosedLayer$suffix']);
    // 단독 보기의 저배율에는 타일에 역이 없고 끝 역 점만 있다. 역의 층이 모두 비었을 때만 묻는다. 이름 없는 분기점은 역이 아니다
    if (stations.isEmpty && solo && mounted) {
      final network = ref.read(networkProvider);
      stations = [
        for (final feature in await at(const [soloStationDotLayer]))
          if (((feature as Map<Object?, Object?>)['properties'] as Map<Object?, Object?>)['node'] case final String node when network.isShown(node)) feature,
      ];
    }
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

  /// 스포트라이트의 역만 고른다. 대상이 아닌 역·선로와 빈 곳을 누르면 고른 역을 놓는다
  Future<void> _tappedSpot(MapLibreMapController map, Future<List<Object?>> Function(List<String> layers, double reach) within) async {
    final shape = _spotlight.shown;
    if (shape == null) return;
    final hits = _spotlight.hitNodes;
    final zoom = map.cameraPosition?.zoom ?? 0;
    final layers = [
      for (final layer in [spotEndLayer, spotStopLayer, spotPartialLayer, if (zoom >= shape.active.passingMinZoom) spotPassLayer]) ...[
        for (final suffix in _suffixes) ...['${spotHubLayer(layer)}$suffix', '$layer$suffix'],
      ],
      spotFarDotLayer,
    ];
    String? node;
    // 가까운 것부터: 촘촘한 역에서 손가락 범위의 옆 역이 먼저 잡히지 않는다
    for (final reach in const [hubCoreReach / 2, tapReach]) {
      for (final feature in await within(layers, reach)) {
        final props = (feature as Map<Object?, Object?>)['properties'] as Map<Object?, Object?>;
        node ??= switch (spotHitOf(props)) { final hit? => hits[hit], _ => null } ??
            switch (props['node']) { final String far when hits.containsValue(far) => far, _ => null };
      }
      if (node != null) break;
    }
    if (!mounted || !_spotlit) return;
    final anchor = shape.matchedAnchorNodeId;
    final own = node != null && anchor != null && ref.read(networkProvider).sameStation(node, anchor);
    ref.read(spotlightPickProvider.notifier).pick(own ? null : node);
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
          // 그림 없이 배치한 타일은 뒤에 그림을 넣어도 비어 있어, 층을 켜기 전에 몇 번만 다시 올린다
          if (!await _send(_addMarkerImages) && mounted && _styleReady && _flushGen == _styleGen && ++_imageTries < _maxImageTries) {
            _wantImages = true;
            await Future<void>.delayed(const Duration(milliseconds: 120) * _imageTries);
          }
          continue;
        }
        final paint = _wantPaint;
        _refreshing = false;
        _wantPaint = false;
        // 스타일을 다시 싣는 동안처럼 플랫폼 호출이 던질 수 있다. 여기서 풀지 않으면 그 뒤의 갱신이
        // 모두 맨 위에서 돌아가 앱을 다시 켤 때까지 지도가 멈춘다. 못 보낸 값은 다음 갱신이 다시 보낸다
        await _send(() async => _draw(await _shoot(), paint: paint));
        if (_layerFailure case final error?) {
          _layerFailure = null;
          if (mounted) logFailure('지도 층 갱신 실패', error);
        }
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

  /// 지금 스타일에서 그림 올리기가 실패한 횟수
  int _imageTries = 0;
  static const _maxImageTries = 3;

  /// 이번 갱신에서 층 하나가 받지 않은 첫 까닭. 갱신이 끝나면 한 번만 적는다
  Object? _layerFailure;

  /// 층 하나에 보낸다. 그 층이 실패해도 나머지 층은 이어서 보낸다. 지도가 닫혔거나 스타일이 바뀐 때만 멈춘다.
  /// 지도가 받았으면 참이다
  Future<bool> _sendLayer(MapLibreMapController map, Future<void> Function() send) async {
    _checkStyle(map);
    var sent = true;
    try {
      await send();
    } on Object catch (error) {
      _checkStyle(map);
      _layerFailure ??= error;
      sent = false;
    }
    _checkStyle(map);
    return sent;
  }

  Future<bool> _setFilter(MapLibreMapController map, String layer, Object filter) =>
      _sendLayer(map, () => _sent.filter(layer, filter, () => map.setFilter(layer, filter)));

  /// 승차 선의 필터. 폐역 이름이 비킬 자리([rideBlockerLayer])도 같은 선을 고른다
  Future<void> _setRideFilter(MapLibreMapController map, String line, String suffix, Object filter) async {
    await _setFilter(map, '$line$suffix', filter);
    await _setFilter(map, '${rideBlockerLayer(line)}$suffix', filter);
  }

  Future<bool> _setVisible(MapLibreMapController map, String layer, bool on) =>
      _sendLayer(map, () => _sent.visible(layer, on, () => map.setLayerVisibility(layer, on)));

  /// 마지막으로 칠한 것. 아직 칠하지 않았으면 null이다
  _Painted? _painted;

  /// 지금 상태를 한 장으로 뜬다
  Future<_MapShot> _shoot() async {
    if (_spotlit) return _spotShot();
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

  /// 스포트라이트의 한 장. 칩·연도·단독 보기의 값은 그대로 두고 여기서만 비운다: 끝내면 [_shoot]이 그때의 기록으로 새로 뜬다.
  /// 탄 구간은 null이 아니라 빈 묶음이다. null이면 칠하기가 쉬어 앞의 승차 선이 남는다
  _MapShot _spotShot() => _MapShot(
        year: null,
        onlyRidden: false,
        showNames: false,
        heat: false,
        showClosed: ref.read(displayOptionsProvider).showClosed,
        style: ref.read(mapStyleChoiceProvider),
        today: ref.read(todayProvider),
        selected: null,
        solo: null,
        soloLine: null,
        ridden: const {},
        riddenLines: const {},
        riddenNodes: const {},
        years: null,
        planned: const {},
        plannedLines: const {},
        marks: const StationMarks(),
        markers: const [],
        hubs: ref.read(stationHubsProvider).value ?? const {},
        scores: const {},
        spot: (
          shape: ref.read(spotlightShapeProvider).value,
          places: ref.read(spotPlacesProvider).value,
          picked: ref.read(spotlightPickProvider),
          day: _spotDay(ref.read(spotlightShapeProvider).value),
        ),
      );

  /// 스포트라이트의 역 이름을 읽을 날: 보이는 모습의 날, 없으면 화면이 고른 날이다. 카드와 같다. 지금 이름이면 null이다.
  String? _spotDay(SpotlightShape? shape) => (shape?.editionDay ?? ref.read(spotlightProvider)?.day)?.lo;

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
    // 스포트라이트는 철도망을 흐린 층으로 갈아 끼우고 역·승강장·연결선을 끈다
    final spot = shot.spot != null;
    final ridden = _shownSites(shot);
    final hubs = _shownHubs(shot);
    // 단독 보기의 환승역은 통합 노드와 승강장을 끄고 그 노선의 선 위에 선 점으로 그린다 (DESIGN §7.5)
    final soloHubs = _soloHubs(shot);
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
      await _setVisible(map, '$railLayer$suffix', !shot.onlyRidden && !spot);
      await _setVisible(map, '$railSoloLayer$suffix', solo != null && !shot.onlyRidden);
      await _setVisible(map, '$railClosedLayer$suffix', showClosed && !shot.onlyRidden && !spot);
      await _setVisible(map, '$riddenClosedLayer$suffix', showClosed);
      await _setVisible(map, '${rideBlockerLayer(riddenClosedLayer)}$suffix', showClosed);
      await _setVisible(map, '$stationClosedLayer$suffix', showClosed && !spot);
      await _setRideFilter(map, plannedOtherLayer, suffix, plannedFilter(planned.other));
      await _setRideFilter(map, plannedJrLayer, suffix, plannedFilter(planned.jr));
      // 단독 보기는 이름을 멀리서도 다는 따로 된 층이다. 전국 지도의 층(DESIGN §7.2 배율)은 단독 보기에서 끈다 (10-2회차 A2)
      await _setVisible(map, '$stationNameLayer$suffix', shot.showNames && solo == null);
      await _setVisible(map, '$stationClosedNameLayer$suffix', shot.showNames && showClosed && solo == null);
      await _setVisible(map, '$stationSoloNameLayer$suffix', shot.showNames && solo != null);
      await _setVisible(map, '$stationSoloClosedNameLayer$suffix', shot.showNames && showClosed && solo != null);
    }
    await _spotlight.backdrop(_SpotCanvas(this, map), spot: spot, solo: solo != null, showClosed: showClosed, suffixes: _suffixes);
    // 승강장·연결선·간접 환승선은 rail-osm에도 같은 층이 있다
    for (final id in [...transferLayers, if (ref.read(osmTilesProvider) != null) for (final id in osmTransferLayers) '$id$osmSuffix']) {
      await _setFilter(
        map,
        id,
        transferFilter(
          showClosed: showClosed,
          year: year,
          hubs: hubs,
          walk: id.startsWith(walkLayer),
          names: id == hubClosedNameLayer,
          closed: switch (id) {
            platformClosedLayer || '$platformClosedLayer$osmSuffix' || hubNodeClosedLayer || hubClosedNameLayer => true,
            platformLayer || '$platformLayer$osmSuffix' || hubNodeLayer || hubNameLayer => false,
            _ => null,
          },
        ),
      );
    }
    for (final id in const [hubNameLayer, hubClosedNameLayer]) {
      await _setVisible(map, id, shot.showNames && solo == null);
    }
    // 원 자리 차단 층은 원을 그리는 통합 노드 층과 같은 것을 고른다. 이름을 꺼도 원 자리는 지킨다
    for (final (id, closed) in const [(hubCircleBlockerLayer, false), (hubClosedCircleBlockerLayer, true)]) {
      await _setFilter(map, id, transferFilter(showClosed: showClosed, year: year, hubs: hubs, closed: closed));
      await _setVisible(map, id, solo == null && !spot);
    }
    // 일반·지형 지도의 층. 옛 철도망을 보는 중([year])에도 늘 지금 모습이라 연도와 상관없다 (DESIGN §7.2)
    if (ref.read(baseTilesProvider) != null) {
      for (final id in [...standardMapLayers, ...terrainMapLayers]) {
        await _setVisible(map, id, mapLayerShown(id, shot.style) && !(spot && _roadNumbers.contains(id)));
      }
    }
    final marks = shot.marks;
    // 탄 역 표시는 지금 기준이라 과거 화면에서는 비운다. 단독 보기는 그 노선의 역만 남긴다
    final shownMarks = year != null
        ? const StationMarks()
        : solo == null
            ? marks
            : marks.within(sites: solo.sites, nodes: solo.nodes);
    // 점의 색은 그 점에 닿는 탄 선의 갈래를 따른다(JR 녹색·그 밖 파랑·둘 다 반반, DESIGN §5.3·§7.2)
    final paints = stationPaints(
      ref.read(networkProvider),
      shownMarks,
      _painted?.tones ?? const RiddenEdgeTones(),
      day: shot.today,
      hubOf: shot.hubs,
    );
    final filters = markFilters(paints, showClosed: showClosed, solo: solo == null ? null : soloHubs);
    // 고른 환승역이 탄 폐역인지는 탄 표시를 구한 뒤에야 안다
    final ringed = _soloHubOf(shot, soloHubs);
    final soloFilters = soloHubFilters(
      soloHubs,
      showClosed: showClosed,
      ringed: ringed,
      riddenRing: ringed != null && soloHubPaints(soloHubs, paints).containsKey(ringed.stop.key),
    );
    for (final suffix in _suffixes) {
      for (final MapEntry(key: layer, value: filter) in soloFilters.entries) {
        await _setFilter(map, '$layer$suffix', filter);
      }
      await _setVisible(map, '$soloHubNameLayer$suffix', shot.showNames && solo != null);
      await _setVisible(map, '$soloHubClosedNameLayer$suffix', shot.showNames && solo != null);
    }
    await _applySoloLabels(map, shot, soloHubs, paints);
    await _applyMarkers(map, shot);
    await _applyHeat(map, shot);
    // 고리는 역 점과 같은 것을 고른다. 「승차만」이나 단독 보기로 점이 숨으면 고리도 숨는다(패널은 열린 채다)
    final selected = shot.selected;
    final site = selected?.hub == null ? selected?.site : null;
    // 탄 폐역은 탄 표시가 폐역 점(z11.5)보다 먼저 보여 고리의 층이 따로다
    final riddenSite = site != null && paints.sites.containsKey(site);
    await _setFilter(map, selectedHubLayer, selectedHubFilter(selected?.hub, showClosed: showClosed, year: year, hubs: hubs));
    for (final suffix in _suffixes) {
      List<Object> ring({bool? closed}) => selectedStationFilter({?site}, showClosed: showClosed, year: year, ridden: ridden, closed: closed);
      await _setFilter(map, '$selectedStationLayer$suffix', riddenSite ? ring(closed: false) : ring());
      await _setFilter(map, '$selectedRiddenStationLayer$suffix', riddenSite ? ring(closed: true) : noneFilter);
      for (final id in [...markLayers(stationMarkBase), ...stationSplitLayers]) {
        await _setFilter(map, '$id$suffix', filters[id]!);
      }
      for (final id in [...markLayers(platformMarkBase), ...markLayers(soloHubMarkBase), ...soloHubSplitLayers]) {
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
        solo == null ? noneFilter : stationNameFilter(showClosed: showClosed, ridden: ridden, year: year, solo: true, closed: false),
      );
      await _setFilter(
        map,
        '$stationSoloClosedNameLayer$suffix',
        solo == null ? noneFilter : stationNameFilter(showClosed: showClosed, ridden: ridden, year: year, solo: true, closed: true),
      );
    }
    await _applySpot(map, shot);
  }

  static const _roadNumbers = {trunkNumberLayer, motorwayNumberLayer};

  /// 지도에 스포트라이트를 보내고 무엇이 남았는지 기억한다
  final _spotlight = SpotlightPainter();

  /// 대상의 선·역·기준역을 그린다. 다 읽지 못했거나 끝났으면 비운다
  Future<void> _applySpot(MapLibreMapController map, _MapShot shot) async {
    final canvas = _SpotCanvas(this, map);
    final shape = shot.spot?.shape, places = shot.spot?.places;
    if (shape == null || places == null) {
      await _spotlight.clear(canvas, suffixes: _suffixes);
      if (shot.spot == null) _dropSpotImages();
      return;
    }
    final tokens = _styleTokens ?? context.tokens;
    final language = LocaleSettings.currentLocale;
    final ratio = math.max(1.0, MediaQuery.devicePixelRatioOf(context));
    final network = ref.read(networkProvider);
    final anchor = shape.anchorHasPosition ? shape.matchedAnchorNodeId ?? shape.anchorNodeId : null;
    final day = shot.spot?.day;
    final names = await ref.read(mapPlacesProvider).namesOf({...shape.active.stops, ...shape.active.partialStops, ?anchor}, date: day);
    _checkStyle(map);
    await _spotlight.draw(
      canvas,
      (shape: shape, places: places, picked: shot.spot?.picked, network: network, names: names, day: day, tokens: tokens, language: language, ratio: ratio),
      suffixes: _suffixes,
    );
  }

  /// 기준역 그림을 비우려고 스타일을 다시 실은 횟수. 스타일 글에 들어가 엔진이 새 스타일로 본다
  int _styleRevision = 0;

  /// 쌓인 기준역 그림이 상한을 넘었으면 스포트라이트가 꺼진 지금 스타일을 다시 실어 비운다. 층의 보임과 필터는 새 스타일이 이어받는다
  void _dropSpotImages() {
    if (!mounted || _spotlit || !_styleReady || !_spotlight.crowded) return;
    setState(() => _styleRevision++);
  }

  /// 마지막으로 GeoJSON 출처에 채운 단독 보기 상태 키. 같은 값이면 DB를 다시 읽지 않는다.
  String? _soloLabelsKey;

  /// 단독 보기 저배율(z5~z10 미만) 역 점과 이름표 GeoJSON을 갱신한다 (10-2회차 A2).
  /// [hubs]는 단독 보기의 환승역 점, [paints]는 그 화면의 탄 표시다.
  Future<void> _applySoloLabels(MapLibreMapController map, _MapShot shot, List<SoloHubDot> hubs, StationPaints paints) async {
    final _MapShot(:solo, :showClosed) = shot;
    if (solo == null) {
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
    final nodes = _soloNodes(shot);
    // 기록을 남기거나 되돌려 끝 역의 탄 표시가 바뀌면 출처도 다시 채운다. 묵은 점이 탄 표시를 덮지 않는다
    final late = lateSoloEnds(ref.read(networkProvider), solo, hubs, paints);
    final key = '${shot.soloLine}|$showClosed|${LocaleSettings.currentLocale.languageCode}|${nodes.length}|${Object.hashAllUnordered(nodes)}'
        '|${Object.hashAllUnordered([for (final dot in hubs) dot.stop.key])}|${(late.toList()..sort()).join(',')}';
    if (_soloLabelsKey != key) {
      final (labels, places) = await (ref.read(mapPlacesProvider).labelled(nodes), ref.read(spotPlacesProvider.future)).wait;
      _checkStyle(map);
      // 환승역은 z10부터 타일이 그리는 점([soloHubLayer])과 같은 승강장에 둔다. 이어받을 때 자리가 튀지 않는다
      final network = ref.read(networkProvider);
      final at = {for (final dot in hubs) dot.node: ?hubStopPosition(network, dot.stop, places)};
      final geojson = soloLabelsGeoJson(
        [
          for (final label in labels)
            switch (at[label.node]) { (final lat, final lon) => (node: label.node, lat: lat, lon: lon, name: label.name), _ => label },
        ],
        closedNodes: solo.closedNodes,
        endNodes: solo.endNodes,
        hubWeights: solo.hubWeights,
        hubNodes: {for (final dot in hubs) dot.node},
        lateNodes: late,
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
    // 끝 역의 점은 「역 이름」과 상관없다
    await _setVisible(map, soloStationDotLayer, true);
    await _setVisible(map, soloStationLabelLayer, shot.showNames);
  }

  /// 단독 보기에 남길 역: 「승차만」이면 탄 역, 연도를 켜면 그해 그 노선에 있던 역이다. 단독 보기가 아니면 비어 있다
  Set<String> _soloNodes(_MapShot shot) => switch ((shot.solo, shot.soloLine)) {
        (final solo?, final line?) =>
          soloShownNodes(ref.read(networkProvider), line, solo, riddenNodes: shot.onlyRidden ? _riddenNodes(shot) : null, year: shot.year),
        _ => const {},
      };

  /// 단독 보기의 환승역 점. 저배율의 역([_soloNodes])과 같은 역이다
  List<SoloHubDot> _soloHubs(_MapShot shot) => switch ((shot.solo, shot.soloLine)) {
        (final solo?, final line?) => soloHubDots(ref.read(networkProvider), line, solo, _soloNodes(shot), year: shot.year),
        _ => const [],
      };

  /// 고른 환승역의 점. 한 노선이 그 환승역에 두 번 들면(町田와 옛 原町田) 고른 역, 아니면 지금 역이다. 이 노선에 없거나 숨었으면 null이다
  SoloHubDot? _soloHubOf(_MapShot shot, List<SoloHubDot> dots) {
    final selected = shot.selected;
    if (selected?.hub == null) return null;
    final network = ref.read(networkProvider);
    final here = [for (final dot in dots) if (dot.stop.hub == selected!.hub) dot];
    return here.where((dot) => dot.node == selected!.node && !(selected.whole && dot.closed)).firstOrNull ??
        here.where((dot) => !dot.closed && network.sameStation(dot.node, selected!.node)).firstOrNull ??
        here.where((dot) => !dot.closed).firstOrNull ??
        here.firstOrNull;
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

  /// 역 점을 남길 지도 자리: 단독 보기의 역이나 「승차만」의 역. 둘 다면 그 노선의 탄 역이다. 가리지 않으면 null이다
  Set<int>? _shownSites(_MapShot shot) {
    final solo = shot.solo;
    if (!shot.onlyRidden) return solo?.sites;
    final network = ref.read(networkProvider);
    final ridden = {for (final node in _riddenNodes(shot)) ?network.siteOf(node)};
    return solo == null ? ridden : ridden.intersection(solo.sites);
  }

  /// 통합 노드를 남길 환승역: 「승차만」의 탄 역이 든 것. 「승차만」이 아니면 null이다. 단독 보기는 통합 노드를 그리지 않는다([_soloHubs])
  Set<String>? _shownHubs(_MapShot shot) => shot.onlyRidden ? {for (final node in _riddenNodes(shot)) ?shot.hubs[node]} : null;

  /// 고른 역 [selected]의 점이 「승차만」이나 단독 보기로 숨었는가
  bool _hides(_MapShot shot, MapSelection selected) {
    if (selected.hub case final hub?) {
      if (shot.solo != null) return _soloHubOf(shot, _soloHubs(shot)) == null;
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
      _styleRevision,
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
      properties: switch (_spotlit ? ref.read(spotlightShapeProvider).value : null) {
        final shape? => SpotlightPlan.of(shape, network: ref.read(networkProvider), tokens: tokens).properties,
        _ => const {},
      },
      revision: _styleRevision,
    );
  }

  /// 폐선 표시를 끄면 함께 꺼지는 층
  static final _closedLayers = [
    railClosedLayer,
    riddenClosedLayer,
    rideBlockerLayer(riddenClosedLayer),
    stationClosedLayer,
    stationClosedNameLayer,
    stationSoloClosedNameLayer,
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
    final nodes = soloFitNodes(solo, showClosed: _year != null || ref.read(displayOptionsProvider).showClosed);
    final box = await places.boundsOf(nodes);
    if (box == null || !mounted) return;
    final labels = await places.labelled(nodes);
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
      final want = size.width / worldSize(camera.zoom) * 360;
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
      right: MapOverlay.toolsWidth,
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
      final slack = 4 / worldSize(to.zoom) * 360;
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
    if (selected == null || _focusing || size == null || _map == null || _spotlit) return;
    // 「승차만」이나 단독 보기로 점이 숨은 역으로는 지도를 옮기지 않는다
    final shot = await _shoot();
    if (!mounted || widget.selected != selected || _focusing || _hides(shot, selected)) return;
    // 단독 보기의 환승역은 고리를 두른 그 노선의 점을 본다. 역의 좌표는 다른 노선의 승강장일 수 있어(大江戸線 新宿) 점이 패널에 가린 채 남았다
    final dot = shot.solo == null ? null : _soloHubOf(shot, _soloHubs(shot));
    final at = switch (dot) {
      final dot? => hubStopPosition(ref.read(networkProvider), dot.stop, await ref.read(spotPlacesProvider.future)),
      _ => await ref.read(mapPlacesProvider).positionOf(selected.node),
    };
    final camera = _map?.cameraPosition;
    if (at == null || camera == null || !mounted || widget.selected != selected || _focusing) return;
    // 같은 역·같은 높이에서 한 번만 본다. 패널을 끌 때마다 보면 손으로 옮긴 지도를 되돌린다
    final seen = (selected, widget.sheetHeight);
    final before = _revealed;
    if (seen == before) return;
    _revealed = seen;
    // 같은 역에서 패널 높이만 바뀌었다. 바로 앞 화면에 보이던 역이 아니면 사용자가 지도를 옮긴 것이라 되돌리지 않는다
    if (before != null &&
        before.$1 == selected &&
        !pointShown(
          lat: at.$1,
          lon: at.$2,
          centerLat: camera.target.latitude,
          centerLon: camera.target.longitude,
          zoom: camera.zoom,
          width: size.width,
          height: size.height,
          bottom: before.$2,
        )) {
      return;
    }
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

  // ── 지도 스포트라이트의 자리 (DESIGN §7.2 「지도 스포트라이트」)

  bool get _spotlit => ref.read(spotlightProvider) != null;

  /// 들어올 때 보던 자리. 끝내면 여기로 돌아온다
  CameraPosition? _spotReturn;

  /// 새 대상을 아직 맞추지 않았다
  bool _wantSpotFit = false;

  /// 대상을 맞춘 자리·지도 크기·카드 높이와, 그때까지 손이 닿은 횟수
  ({CameraPosition? at, Size size, double sheet, int touches})? _spotFitted;

  /// 마지막으로 맞춘 대상의 갈래
  int? _spotBranch;

  /// 지도 위 단추·검색창이 보이는가. 끝낸 뒤 지도가 앞 자리로 돌아올 때까지 감추었다가 서서히 켠다
  bool _overlayShown = true;

  void _spotlightChanged(MapSpotlightTarget? before, MapSpotlightTarget? next) {
    if (next != null) {
      if (before == null) _spotReturn = _map?.cameraPosition;
      if (!next.sameSubject(before)) {
        _wantSpotFit = true;
        _spotFitted = null;
        _spotBranch = null;
      }
      _fitSpotSoon();
    } else {
      _wantSpotFit = false;
      _spotFitted = null;
      unawaited(_send(_returnFromSpot));
    }
    _repaintNow();
  }

  /// 보통 지도로 돌아온다. 하단 탭이 돌아와 지도 크기가 정해진 뒤에 앞 자리로 옮긴다. 다른 역이나 노선으로 가는 길이면 옮기지 않는다
  Future<void> _returnFromSpot() async {
    final back = _spotReturn, discarded = ref.read(spotlightProvider.notifier).discarded;
    _spotReturn = null;
    if (discarded || _map == null) return;
    // 듣는 쪽이 그리는 도중에 불릴 수도 있다
    await Future<void>.value();
    if (!mounted) return;
    setState(() => _overlayShown = false);
    try {
      for (var frame = 0; frame < 2; frame++) {
        await WidgetsBinding.instance.endOfFrame;
      }
      final map = _map;
      if (map == null || !mounted || _spotlit) return;
      if (back == null) {
        _fitted = true;
        await _fitJapan();
        return;
      }
      _moveTurn++;
      _programMove();
      await map.moveCamera(CameraUpdate.newCameraPosition(back));
      _programMove();
    } finally {
      if (mounted) setState(() => _overlayShown = true);
    }
  }

  /// 다음 프레임에 대상을 맞춘다. 하단 탭과 카드가 자리를 잡은 뒤의 지도 크기로 셈한다
  void _fitSpotSoon() {
    if (!_spotlit || _painter == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_spotlit) return;
      final shape = ref.read(spotlightShapeProvider).value;
      if (shape == null) return;
      if (_wantSpotFit) {
        _wantSpotFit = false;
        _fitted = true;
        unawaited(_send(_fitSpot));
      } else if (_spotBranch != null && _spotBranch != shape.active.branchIndex) {
        _spotBranch = shape.active.branchIndex;
        unawaited(_send(() => _showBranch(shape)));
      }
    });
  }

  /// 맞춘 뒤 지도 크기나 카드 높이가 바뀌었고 손대지 않았으면 다시 맞춘다
  void _refitSpot() {
    if (_spotFitted == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final fitted = _spotFitted;
      if (!mounted || !_spotlit || fitted == null || (fitted.size == _mapSize && fitted.sheet == widget.marksHeight)) return;
      if (fitted.touches == _touches || _stillAt(fitted.at)) unawaited(_send(_fitSpot));
    });
  }

  /// 대상의 역들. 좌표를 모르는 역은 뺀다
  Future<List<({String node, double lat, double lon})>> _spotSpots(SpotlightShape shape, Iterable<String> nodes) async {
    final places = await ref.read(spotPlacesProvider.future);
    if (!mounted) throw const _MapClosed();
    final network = ref.read(networkProvider);
    return [
      for (final node in nodes)
        if (spotPositionOf(shape, node, network: network, places: places) case (final lat, final lon)) (node: node, lat: lat, lon: lon),
    ];
  }

  /// 활성 갈래를 위 안전 여백과 카드 사이에 맞춘다. 끝 역이나 기준역이 오른쪽 단추 뒤에 들면 그만큼 비우고 다시 맞춘다
  Future<void> _fitSpot() async {
    final shape = ref.read(spotlightShapeProvider).value;
    if (shape == null) return;
    final branch = shape.active;
    final spots = await _spotSpots(shape, {...branch.stops, ...branch.partialStops, ...branch.passes, ...branch.ends});
    if (spots.isEmpty || !mounted || !_spotlit) return;
    final anchor = shape.matchedAnchorNodeId;
    final labelled = [for (final spot in spots) if (branch.ends.contains(spot.node) || spot.node == anchor) spot];
    final names = await ref.read(mapPlacesProvider).namesOf([for (final spot in labelled) spot.node], date: _spotDay(shape));
    if (!mounted || !_spotlit) return;
    final size = _mapSize ?? MediaQuery.sizeOf(context);
    // 접은 높이([MapHomeScreen.sheetHeight])로 맞추면 펼친 노선 목록이 경로의 아래쪽을 덮는다
    final sheet = widget.marksHeight;
    _spotBranch = branch.branchIndex;
    _spotFitted = (at: null, size: size, sheet: sheet, touches: _touches);
    final lats = [for (final spot in spots) spot.lat], lons = [for (final spot in spots) spot.lon];
    ({double lat, double lon, double zoom}) fit(double right) => fitCamera(
          south: lats.reduce(math.min),
          north: lats.reduce(math.max),
          west: lons.reduce(math.min),
          east: lons.reduce(math.max),
          width: size.width,
          height: size.height,
          left: 16,
          right: right,
          top: MediaQuery.paddingOf(context).top + 24,
          bottom: sheet + 24,
          minZoom: _limitsFor(size).minZoom,
          // 150m도 안 되는 노선이 골목 하나로 가득 차지 않게 한다
          maxZoom: 15,
          marks: [for (final spot in labelled) _labelMark((node: spot.node, lat: spot.lat, lon: spot.lon, name: names[spot.node] ?? ''))],
        );
    var camera = fit(16);
    final tools = Rect.fromLTRB(size.width - MapOverlay.toolsWidth, size.height - sheet - MapOverlay.toolsHeight(3), size.width, size.height - sheet);
    if (labelled.any((spot) => tools.contains(screenPoint(spot.lat, spot.lon, camera, size)))) camera = fit(MapOverlay.toolsWidth);
    final at = await _moveTo(camera, size);
    if (at != null && _spotFitted != null) _spotFitted = (at: at, size: size, sheet: sheet, touches: _touches);
  }

  /// 갈래를 바꿨다. 그 갈래만의 역이 하나라도 보이면 지도를 그대로 둔다
  Future<void> _showBranch(SpotlightShape shape) async {
    final others = {for (final branch in shape.branches) if (branch != shape.active) ...branch.stops};
    final own = shape.active.stops.difference(others);
    final spots = await _spotSpots(shape, own.isEmpty ? shape.active.stops : own);
    final now = _map?.cameraPosition, size = _mapSize;
    if (!mounted || !_spotlit || now == null || size == null) return;
    final view = Rect.fromLTRB(0, MediaQuery.paddingOf(context).top, size.width, size.height - widget.marksHeight);
    final camera = (lat: now.target.latitude, lon: now.target.longitude, zoom: now.zoom);
    if (spots.any((spot) => view.contains(screenPoint(spot.lat, spot.lon, camera, size)))) return;
    await _fitSpot();
  }

  /// 기준역과 앞뒤 정차역이 보이게 옮긴다(z9~14). 경로 밖의 기준역은 그 역만 본다. 좌표를 모르면 그대로 둔다
  Future<void> _focusAnchor() async {
    final shape = ref.read(spotlightShapeProvider).value;
    if (shape == null || !shape.anchorHasPosition) return;
    final spots = await _spotSpots(shape, anchorRefocusNodes(ref.read(networkProvider), shape));
    final size = _mapSize;
    if (spots.isEmpty || size == null || !mounted || !_spotlit) return;
    final outside = shape.matchedAnchorNodeId == null;
    final lats = [for (final spot in spots) spot.lat], lons = [for (final spot in spots) spot.lon];
    final camera = fitCamera(
      south: lats.reduce(math.min),
      north: lats.reduce(math.max),
      west: lons.reduce(math.min),
      east: lons.reduce(math.max),
      width: size.width,
      height: size.height,
      left: 48,
      right: MapOverlay.toolsWidth,
      top: MediaQuery.paddingOf(context).top + 48,
      bottom: widget.marksHeight + 48,
      minZoom: outside ? outsideAnchorZoom : 9,
      maxZoom: outside ? outsideAnchorZoom : 14,
    );
    // 이웃이 아주 멀어 다 들지 않으면 기준역이 가운데다
    final anchor = spots.where((spot) => spot.node == shape.matchedAnchorNodeId).firstOrNull;
    final view = Rect.fromLTRB(0, MediaQuery.paddingOf(context).top, size.width - MapOverlay.toolsWidth, size.height - widget.marksHeight - 32);
    final keep = anchor == null || view.contains(screenPoint(anchor.lat, anchor.lon, camera, size));
    _spotFitted = null;
    await _animateTo(
      CameraPosition(target: keep ? LatLng(camera.lat, camera.lon) : LatLng(anchor.lat, anchor.lon), zoom: camera.zoom),
      const Duration(milliseconds: 400),
    );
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
    ref.listen(spotlightProvider, (before, next) => _spotlightChanged(before, next));
    // 대상이 없으면 팩을 읽지 않는다
    ref.listen(spotlightShapeProvider, (_, next) {
      if (!_spotlit) return;
      _refreshMap(paint: true);
      _fitSpotSoon();
    });
    ref.listen(spotlightPickProvider, (_, next) => _refreshMap());
    ref.listen(spotlightRefocusProvider, (_, next) => unawaited(_send(_focusAnchor)));
    ref.listen(soloLineProvider, (before, next) {
      _repaintNow();
      // 단독 보기의 노선이 바뀔 때마다 맞춘다. 기록으로 탄 구간만 바뀐 때는 그대로 둔다
      // (켜져 있는 채로 다른 노선으로 바꾸면 앞 노선 자리에 남던 것, 7회차 화면 시험 2026-11-14)
      final lineId = ref.read(soloLineIdProvider);
      if (_spotlit) return;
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
        _refitSpot();
        // 단독 보기를 맞춘 뒤 지도 크기가 바뀌었으면(화면 전환 중에 맞춘 경우) 새 크기로 다시 맞춘다.
        // 손으로 옮긴 지도는 그대로 둔다: 검색을 열면 키보드가 지도 높이를 줄였다 늘인다
        final solo = ref.read(soloLineProvider);
        final untouched = _touches == _lineTouches || _stillAt(_lineCamera);
        if (solo != null && _fittedLine != null && _fitSize != null && _fitSize != size && untouched && !_spotlit) {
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
            attributionButtonMargins: math.Point(10, widget.marksHeight + 10 - _engineInset(context)),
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
              _spotlight.styleLoaded();
              _imageTries = 0;
              _heatPainted = true;
              unawaited(_sendLabels());
              _painter = _FilterPaint((line, suffix, filter) => _setRideFilter(map, line, suffix, filter), _suffixes);
              // 지도가 새로 만들어졌으면 이미 맡겨진 역부터 보인다
              final pending = _pendingFocus ?? (_fitted ? null : ref.read(mapFocusProvider)?.node);
              _pendingFocus = null;
              if (_spotlit) {
                _fitSpotSoon();
              } else if (pending != null) {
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
        AnimatedOpacity(
          opacity: _overlayShown ? 1 : 0,
          duration: _overlayShown && !MediaQuery.disableAnimationsOf(context) ? const Duration(milliseconds: 150) : Duration.zero,
          child: _overlay(constraints, score: score, showClosed: showClosed),
        ),
        // 시트가 스스로 높이를 정한다. 끌어 올리면 지도를 덮는다
        ?sheet,
      ],
    );
    });
  }

  /// iOS의 지도 엔진이 출처(i)의 아래 여백에 스스로 더하는 안전 여백. 아래 탭이 없는 스포트라이트에서만 0이 아니다. 시트 높이에 이미 들어 있어 뺀다
  double _engineInset(BuildContext context) => Theme.of(context).platform == TargetPlatform.iOS ? MediaQuery.paddingOf(context).bottom : 0;

  /// 지도 위의 검색창·칩·판·단추 ([MapOverlay])
  Widget _overlay(BoxConstraints constraints, {required Score? score, required bool showClosed}) {
    final t = context.t.map;
    final tokens = context.tokens;
    final padding = MediaQuery.paddingOf(context);
    final platform = Theme.of(context).platform;
    final spot = ref.watch(spotlightProvider) != null;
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
    final short = constraints.maxHeight - widget.marksHeight - padding.top < MapOverlay.shortHeight;
    final legendVisible = legendButtonVisible(sheetHeight: widget.marksHeight, mapHeight: constraints.maxHeight);
    return MapOverlay(
      key: _overlayKey,
      sheetHeight: widget.marksHeight,
      liveHeight: widget.liveHeight,
      padding: padding,
      legendBottom: MapLegendButton.bottomOf(platform),
      // iOS의 지도 엔진은 출처(i)를 안전 여백만큼 안으로 들여 그린다. 범례 단추도 같은 축에 둔다
      legendLeft: platform == TargetPlatform.iOS ? padding.left : 0,
      legendVisible: legendVisible,
      // 스포트라이트는 검색창·칩·안내를 걷는다. 칩의 값은 그대로다
      bar: MapPanelColumn(children: [
        if (!spot)
          MeasureSize(
            onSize: (size) {
              if (mounted) widget.overlay?.value = MapOverlay.topGap + size.height;
            },
            child: bar,
          ),
        if (short && !spot) ...cards,
      ]),
      cards: MapPanelColumn(children: short || spot ? const [] : cards),
      fit: !spot
          ? null
          : MapFloating(
              child: IconButton(
                tooltip: context.t.spotlight.fit,
                icon: Icon(Icons.center_focus_strong_outlined, size: 22, color: tokens.text),
                onPressed: () => unawaited(_send(_fitSpot)),
              ),
            ),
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
      legend: MapLegendAnchor(
        visible: legendVisible,
        showClosed: showClosed,
        heat: _heat,
        year: _year,
        spot: switch (spot ? ref.watch(spotlightShapeProvider).value : null) { final shape? => spotlightMarksOf(shape), _ => null },
      ),
    );
  }
}
