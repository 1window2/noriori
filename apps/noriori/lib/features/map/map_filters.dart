// 지도 층의 필터 식(MapLibre expression). 탄 구간·역·환승역·탄 점을 고르는 식을 만든다. map_style.dart가 다시 내보낸다.
import 'package:noriori_core/noriori_core.dart' show MarkPaint, Network, SoloHubDot, StationPaints, riddenEdgeTones, soloHubPaints;

import 'map_layer_ids.dart';

/// 정수 열쇠 [key]가 [values]에 드는 것. 값은 문자열로 견준다([riddenFilter]). [values]가 비면 안 된다: 빈 배열은 iOS의 지도 엔진이 앱을 끝낸다.
List<Object> matchInts(String key, Set<int> values) => [
      'match',
      ['to-string', ['get', key]],
      [for (final value in values.toList()..sort()) '$value'],
      true,
      false,
    ];

/// 탄 구간만 고르는 필터. `match`의 값은 문자열로 준다. Android의 식 변환이 배열 첫 값을
/// 연산자로 읽어 문자열로 바꾸므로, 숫자 배열은 형식이 섞여 조용히 무시된다.
/// [year]를 주면 그해에 있던 선로만 칠한다. 그 전에 없어진 폐선을 탔어도 그해 지도에는 선로가 없다 ([railFilter]와 같다).
List<Object> riddenFilter(Set<int> edges, {required bool closed, int? year}) => [
      'all',
      ['==', ['get', 'closed'], if (closed) 1 else 0],
      if (year != null) ...yearFilter(year),
      if (edges.isEmpty) ['==', ['get', 'n'], -1] else matchInts('n', edges),
    ];

/// 그 단계에 드는 도도부현만 고른다.
List<Object> heatFilter(Set<int> prefs) =>
    prefs.isEmpty ? ['==', ['get', 'pref'], -1] : matchInts('pref', prefs);

/// 그해에 있던 것만 남긴다. 그해 안에 생기거나 없어진 것도 든다 (타임 슬라이더).
List<Object> yearFilter(int year) => [
      ['<=', ['coalesce', ['get', 'fy'], 0], year],
      ['>=', ['coalesce', ['get', 'ty'], 9999], year],
    ];

/// 지금 승강장과 폐선 승강장이 섞인 환승역의 두 벌(타일 속성 `sc`, DESIGN §7.5). `a`는 모든 승강장의 무게중심에 선 통합 노드·연결선·간접 환승선(폐선을 켠 화면과 연도 보기),
/// `o`는 지금 승강장만으로 다시 잰 것(폐선을 끈 화면)이다. 섞이지 않은 환승역은 `sc`가 없어 어느 화면에서나 보인다.
/// 지금 승강장이 하나뿐인 환승역은 그 승강장 점과 탄 표시 점이 `a`라 폐선을 끄면 숨고, 그 자리의 `o` 통합 노드(`one` 1)가 일반 역 점 크기로 대신 선다
List<Object> scFilter({required bool showClosed, int? year}) =>
    ['!=', ['coalesce', ['get', 'sc'], ''], showClosed || year != null ? 'o' : 'a'];

/// 폐역만([closed]), 또는 지금 역만 남긴다. 타일에 `closed`가 없으면 지금 역이다
List<Object> closedFilter(bool closed) => [if (closed) '==' else '!=', ['get', 'closed'], 1];

/// [closed]를 주면 폐역만 또는 지금 역만 남긴다(승강장 층 둘, [closedFilter]).
/// [hubs]를 주면(승차만) 그 환승역만 남기고 간접 환승선도 끈다. 빈 땅에 역이 떠 있으면 안 된다. [names]면 폐역 이름은 z13부터다 (DESIGN §7.2).
/// 노선 단독 보기에서는 이 층을 모두 끈다([soloHiddenLayers]).
List<Object> transferFilter({required bool showClosed, int? year, Set<String>? hubs, bool walk = false, bool names = false, bool? closed}) => [
      'all',
      scFilter(showClosed: showClosed, year: year),
      if (closed != null) closedFilter(closed),
      if (!showClosed) ['==', ['get', 'closed'], 0],
      if (year != null) ...yearFilter(year),
      if (names) _closedNameZoom,
      if (hubs != null)
        if (walk || hubs.isEmpty)
          noneFilter
        else
          ['match', ['get', 'sh'], hubs.toList()..sort(), true, false],
    ];

/// 환승역의 노선별 역 점(타일 `linestop`) 가운데 [keys]의 것. [showClosed]가 거짓이면 지금은 없는 점을 뺀다: 숨은 폐선의 자리에 점만 남지 않는다.
List<Object> hubStopFilter(Set<int> keys, {bool showClosed = true}) => keys.isEmpty
    ? noneFilter
    : showClosed
        ? matchInts('k', keys)
        : ['all', ['==', ['get', 'closed'], 0], matchInts('k', keys)];

/// 단독 보기의 환승역 점·이름·원 자리 차단·고른 역의 고리([ringed])의 필터. 열쇠는 꼬리 없는 층 이름이고, 탄 표시는 [markFilters]다.
/// 지금 역과 폐역의 층은 [SoloHubDot.closed]로 가른다. 탄 폐역([riddenRing])은 탄 표시가 지금 역의 배율부터 보이므로 고리도 지금 역의 층이다. [dots]가 비면(단독 보기가 아니면) 모두 아무것도 고르지 않는다.
Map<String, List<Object>> soloHubFilters(Iterable<SoloHubDot> dots, {required bool showClosed, SoloHubDot? ringed, bool riddenRing = false}) {
  final live = {for (final dot in dots) if (!dot.closed) dot.stop.key}, shut = {for (final dot in dots) if (dot.closed) dot.stop.key};
  final now = hubStopFilter(live, showClosed: showClosed), gone = hubStopFilter(showClosed ? shut : const {});
  final ring = hubStopFilter({?ringed?.stop.key}, showClosed: showClosed), late = (ringed?.closed ?? false) && !riddenRing;
  return {
    soloHubLayer: now,
    soloHubClosedLayer: gone,
    soloHubNameLayer: now,
    soloHubClosedNameLayer: gone,
    soloHubCircleBlockerLayer: now,
    soloHubClosedCircleBlockerLayer: gone,
    selectedSoloHubLayer: late ? noneFilter : ring,
    selectedSoloHubClosedLayer: late ? ring : noneFilter,
  };
}

/// 「곧 탈 구간」 흐린 실선의 필터. 폐선 여부(`closed`)를 묻지 않는다: 예정 구간은 그날 다니는 선로다.
List<Object> plannedFilter(Set<int> edges) => edges.isEmpty ? ['==', ['get', 'n'], -1] : matchInts('n', edges);

/// 지도에 그릴 예정 구간과 그 갈래 (DESIGN §5.5).
///
/// 탄 구간이 늘 이긴다: 예정 구간에서 탄 구간을 뺀다(`rail`·`rail-osm` 두 파일을 가로질러도 같은 정수 키다).
/// 갈래는 예정 기록의 노선으로 가리고, 오늘 폐선으로 가려진 것은 JR 외(파랑)로 둔다.
/// 해 보기·「승차만 보기」에서는 그리지 않고, 단독 보기에서는 그 노선의 구간만 남긴다.
({Set<int> jr, Set<int> other}) plannedPaint(
  Network network, {
  required Set<int> planned,
  required Set<int> ridden,
  required Map<int, Set<String>> plannedLines,
  required String today,
  Set<int>? soloEdges,
  bool hidden = false,
}) {
  if (hidden || planned.isEmpty) return (jr: const {}, other: const {});
  var only = planned.difference(ridden);
  if (soloEdges != null) only = only.intersection(soloEdges);
  if (only.isEmpty) return (jr: const {}, other: const {});
  final tones = riddenEdgeTones(network, only, day: today, riddenLines: plannedLines);
  return (jr: tones.jr, other: {...tones.other, ...tones.closed});
}

/// 안 탄 선까지 그리는 층의 필터. [only]를 주면 그 구간만 남긴다 (노선 단독 보기).
List<Object> railFilter({required bool closed, Set<int>? only, int? year}) => [
      'all',
      ['==', ['get', 'closed'], if (closed) 1 else 0],
      if (year != null) ...yearFilter(year),
      if (only != null)
        if (only.isEmpty) ['==', ['get', 'n'], -1] else matchInts('n', only),
    ];

/// 역 점. [ridden]을 주면 그 지도 자리만 남긴다. 승차만 볼 때 빈 땅에 역이 떠 있으면 안 된다.
List<Object> stationFilter({required bool closed, Set<int>? ridden, int? year}) => [
      'all',
      // 환승역 배치에 들어간 역은 통합 노드·승강장 노드가 대신 그린다 (§7.5)
      ['!', ['has', 'sh']],
      ['==', ['get', 'closed'], if (closed) 1 else 0],
      if (year != null) ...yearFilter(year),
      if (ridden != null)
        if (ridden.isEmpty) ['==', ['get', 'g'], -1] else matchInts('g', ridden),
    ];

/// 위치 미확인 표식. 비면 아무것도 고르지 않는다.
List<Object> markerFilter(Set<int> ids) =>
    ids.isEmpty ? ['==', ['get', 'm'], -1] : matchInts('m', ids);

/// 폐역 이름은 z13부터다 (DESIGN §7.2). 환승역 이름도 같다.
const _closedNameZoom = ['any', ['!=', ['get', 'closed'], 1], ['>=', ['zoom'], 13]];

/// 역 이름. 폐선을 끄면 폐역 이름도 함께 지운다.
/// [closed]를 주면 폐역 이름([stationClosedNameLayer]·[stationSoloClosedNameLayer])만, 또는 지금 역 이름([stationNameLayer]·[stationSoloNameLayer])만 남긴다.
/// [solo]면(노선 단독 보기) 일반역 z12·폐역 z13 문턱 없이 층의 [soloStationLabelMinZoom]부터 단다 (10-2회차 A2)
List<Object> stationNameFilter({required bool showClosed, Set<int>? ridden, int? year, bool solo = false, bool? closed}) => [
      'all',
      ['!', ['has', 'sh']],
      if (closed != null) ['==', ['get', 'closed'], if (closed) 1 else 0],
      if (year != null) ...yearFilter(year),
      if (!solo) _closedNameZoom,
      if (!solo) ['any', ['==', ['get', 'closed'], 1], ['==', ['get', 'hub'], 1], ['>=', ['zoom'], 12]],
      if (!showClosed) ['==', ['get', 'closed'], 0],
      if (ridden != null)
        if (ridden.isEmpty) ['==', ['get', 'g'], -1] else matchInts('g', ridden),
    ];

/// 아무것도 고르지 않는 필터. 단독 보기 전용 층을 단독 보기 밖에서 비운다
const noneFilter = ['==', ['get', 'closed'], -1];

/// 고른 일반 역(지도 자리 번호 [sites])의 고리. 환승역 배치에 든 역은 통합 노드가 대신 두른다.
/// 폐선을 끄거나([showClosed]) 그해([year])에 없거나 「승차만」·단독 보기([ridden])로 역 점이 숨으면 고리도 숨는다. 빈 땅에 고리만 남지 않게 한다.
/// [closed]를 주면 폐역만 또는 지금 역만 두른다(탄 폐역의 고리를 [selectedRiddenStationLayer]로 나눌 때).
List<Object> selectedStationFilter(Set<int> sites, {required bool showClosed, int? year, Set<int>? ridden, bool? closed}) =>
    sites.isEmpty || (ridden != null && !sites.any(ridden.contains))
    ? noneFilter
    : [
        'all',
        ['!', ['has', 'sh']],
        if (!showClosed) ['==', ['get', 'closed'], 0],
        if (closed != null) closedFilter(closed),
        if (year != null) ...yearFilter(year),
        matchInts('g', ridden == null ? sites : sites.intersection(ridden)),
      ];

/// 고른 환승역([hub])의 고리. 통합 노드 층이 고르는 것([transferFilter]) 가운데 그 환승역만이라, 노드가 숨으면 고리도 숨는다.
List<Object> selectedHubFilter(String? hub, {required bool showClosed, int? year, Set<String>? hubs}) => hub == null
    ? noneFilter
    : [
        ...transferFilter(showClosed: showClosed, year: year, hubs: hubs),
        matchStrings('sh', {hub}),
      ];

/// 열쇠 [key]의 값이 [values]에 드는 점. 문자열 열쇠다.
List<Object> matchStrings(String key, Set<String> values) => ['match', ['get', key], values.toList()..sort(), true, false];

/// 탄 점 층 하나의 필터. [live]는 지금 역(`closed` 0) 가운데, [closed]는 폐역(`closed` 1) 가운데 칠할 열쇠다.
/// 둘 다 비면 아무것도 고르지 않는다. 일반 역 층은 환승역 배치에 든 역(`sh`)을 뺀다 (§7.5).
/// 폐선 섞인 환승역의 두 벌(`sc`)은 그 화면의 한 벌만 칠한다. 두 자리에 겹쳐 칠하지 않는다 ([scFilter])
List<Object> _paintFilter<K>(Set<K> live, Set<K> closed, List<Object> Function(Set<K>) match, {required bool showClosed, bool station = false}) {
  final parts = [
    if (live.isNotEmpty) ['all', ['==', ['get', 'closed'], 0], match(live)],
    if (closed.isNotEmpty) ['all', ['==', ['get', 'closed'], 1], match(closed)],
  ];
  return [
    'all',
    if (station) ['!', ['has', 'sh']] else scFilter(showClosed: showClosed),
    if (parts.isEmpty) noneFilter else if (parts.length == 1) parts.single else ['any', ...parts],
  ];
}

/// 탄 점 층마다의 필터. 열쇠는 꼬리(`-osm`) 없는 층 이름이다 (DESIGN §5.3·§7.2).
///
/// - 점 자체가 폐역이면 갈래와 상관없이 폐선 층(빨강)이다. 폐선을 끄면 그리지 않는다.
/// - 지금 역은 칠의 갈래대로 JR(녹색)·그 밖(파랑) 원, 둘 다면 반반 표식이다. 승강장 노드는 반반이 없다.
/// - 지금 역인데 폐선만 탔으면 폐선을 켰을 때만 빨강이고, 끄면 칠하지 않는다.
///
/// [solo]를 주면(노선 단독 보기) 환승역의 칠을 통합 노드와 승강장이 아니라 그 노선의 점으로 옮긴다([soloHubPaints]). 색과 표식은 통합 노드의 것 그대로다.
Map<String, List<Object>> markFilters(StationPaints paints, {required bool showClosed, Iterable<SoloHubDot>? solo}) {
  final out = <String, List<Object>>{};
  void place<K>(String base, String? Function(String code)? split, Map<K, MarkPaint> map, List<Object> Function(Set<K>) match, {bool station = false}) {
    final live = {for (final id in markLayers(base)) id: <K>{}};
    final shut = {for (final state in markStates) state: <K>{}};
    final halves = {for (final code in splitCodes) code: <K>{}};
    for (final MapEntry(key: key, value: paint) in map.entries) {
      shut[paint.state]!.add(key);
      if (paint.closedOnly) {
        if (showClosed) live[markLayer(base, paint.state, 'closed')]!.add(key);
      } else if (paint.split && split != null) {
        halves[splitCode(paint)]!.add(key);
      } else {
        live[markLayer(base, paint.state, paint.jr != null ? 'jr' : 'other')]!.add(key);
      }
    }
    for (final state in markStates) {
      for (final tone in markTones) {
        final id = markLayer(base, state, tone);
        out[id] = _paintFilter(live[id]!, tone == 'closed' && showClosed ? shut[state]! : <K>{}, match, showClosed: showClosed, station: station);
      }
    }
    if (split != null) {
      for (final code in splitCodes) {
        out[split(code)!] = _paintFilter(halves[code]!, <K>{}, match, showClosed: showClosed, station: station);
      }
    }
  }

  place<int>(stationMarkBase, stationSplitLayer, paints.sites, (values) => matchInts('g', values), station: true);
  place<String>(hubMarkBase, hubSplitLayer, solo == null ? paints.hubs : const {}, (values) => matchStrings('sh', values));
  place<String>(platformMarkBase, null, solo == null ? paints.platforms : const {}, (values) => matchStrings('node', values));

  // 단독 보기의 환승역. 폐역 환승역의 점이면 빨강인 것도 통합 노드와 같다
  final keys = {for (final id in [...markLayers(soloHubMarkBase), ...soloHubSplitLayers]) id: <int>{}};
  final shut = {for (final dot in solo ?? const <SoloHubDot>[]) if (!dot.hubOpen) dot.stop.key};
  for (final MapEntry(:key, value: paint) in soloHubPaints(solo ?? const [], paints).entries) {
    if (shut.contains(key) || paint.closedOnly) {
      if (showClosed) keys[markLayer(soloHubMarkBase, paint.state, 'closed')]!.add(key);
    } else if (paint.split) {
      keys[soloHubSplitLayer(splitCode(paint))]!.add(key);
    } else {
      keys[markLayer(soloHubMarkBase, paint.state, paint.jr != null ? 'jr' : 'other')]!.add(key);
    }
  }
  for (final MapEntry(key: id, value: stops) in keys.entries) {
    out[id] = hubStopFilter(stops, showClosed: showClosed);
  }
  return out;
}
