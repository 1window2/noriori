import 'dart:typed_data';

import 'package:noriori_core/noriori_core.dart';

import '../../../app/theme/tokens.dart';
import '../../../i18n/strings.g.dart';
import '../map_style.dart';
import 'marker_images.dart';

// 지도 스포트라이트를 지도에 보내는 일 (DESIGN §7.2 「지도 스포트라이트」): 배경 바꾸기, 기준역 그림 올리기, 출처·층 채우기와 비우기.
// 무엇을 그릴지는 [SpotlightPlan]이 정하고, 지도 엔진에 닿는 길은 화면이 준다([SpotlightCanvas]).

/// 지도 하나에 보내는 길. 층 하나가 받지 않으면 거짓을 돌려주고 나머지는 이어서 보낸다. 지도가 닫혔거나 스타일이 바뀌었으면 던져서 그 갱신을 멈춘다.
abstract interface class SpotlightCanvas {
  Future<bool> filter(String layer, Object filter);
  Future<bool> visible(String layer, bool on);
  Future<bool> properties(String layer, Map<String, Object> properties);
  Future<bool> source(String id, Map<String, Object> geojson);

  /// 그림을 그려 [name]으로 올린다.
  Future<bool> image(String name, Future<Uint8List> Function() draw);
}

/// 한 번 그릴 때의 대상과 그 값.
typedef SpotlightScene = ({
  SpotlightShape shape,
  SpotPlaces places,
  String? picked,
  Network network,
  Map<String, String> names,

  /// [names]를 읽은 날. 지금 이름이면 null이다.
  String? day,
  AppTokens tokens,
  AppLocale language,
  double ratio,
});

/// 지도에 남은 스포트라이트를 기억한다. 다 보낸 것만 보냈다고 적으므로, 도중에 실패한 것은 다음 갱신이 다시 보낸다.
final class SpotlightPainter {
  /// 스타일 하나에 쌓아 둘 기준역 그림의 수. 지도 라이브러리에는 그림을 지우는 길이 없어, 넘으면 스타일을 다시 실어 비운다([crowded]).
  static const imageLimit = 64;

  /// 배경의 역·환승역·승강장·연결선이 꺼져 있을 수 있는가. 켜 둔 채면 보통 지도에서 보낼 것이 없다
  bool _backdropHidden = false;

  /// 지도에 스포트라이트가 남아 있을 수 있는가
  bool _drawn = false;

  /// 지금 스타일에 올린 고리·캡슐 그림의 이름
  Set<String> _images = {};

  /// 저배율 역 점과 기준역 출처에 마지막으로 채운 것
  (SpotlightShape, String)? _sources;

  /// 지금 그린 대상. 그리지 않았으면 null이다.
  SpotlightShape? get shown => _shown;
  SpotlightShape? _shown;

  /// 누른 점의 열쇠 → 대상의 노드
  Map<SpotHit, String> get hitNodes => _hitNodes;
  Map<SpotHit, String> _hitNodes = const {};

  /// 그림이 상한을 넘었고 지도에 스포트라이트가 없다. 스타일을 다시 실어도 되는 때다.
  bool get crowded => !_drawn && _images.length > imageLimit;

  /// 새 스타일이 올라왔다. 그림과 출처가 모두 처음 값이다.
  void styleLoaded() {
    _images = {};
    _sources = null;
  }

  /// 노선 하나만 그리는 화면의 배경. 스포트라이트([spot])는 흐린 철도망을 켜고 역 점·환승역·승강장·연결선을 끈다. 노선 단독 보기([solo])는 환승역·승강장·
  /// 연결선만 끈다. 끝나면 되돌린다. [suffixes]는 선형 파일마다의 층 꼬리다.
  Future<void> backdrop(SpotlightCanvas canvas, {required bool spot, required bool solo, required bool showClosed, required List<String> suffixes}) async {
    if (!spot && !solo && !_backdropHidden) return;
    _backdropHidden = true;
    var sent = true;
    for (final suffix in suffixes) {
      sent &= await canvas.visible('$railDimLayer$suffix', spot);
      sent &= await canvas.visible('$railClosedDimLayer$suffix', spot && showClosed);
      for (final (id, twin) in {...spotHiddenLayers, ...soloHiddenLayers}) {
        final hidden = spot && spotHiddenLayers.contains((id, twin)) || solo && soloHiddenLayers.contains((id, twin));
        if (suffix.isEmpty || twin) sent &= await canvas.visible('$id$suffix', !hidden);
      }
    }
    if (sent) _backdropHidden = spot || solo;
  }

  /// 대상을 비운다.
  Future<void> clear(SpotlightCanvas canvas, {required List<String> suffixes}) async {
    if (!_drawn) return;
    _shown = null;
    _hitNodes = const {};
    _sources = null;
    var sent = await _sendPlan(canvas, SpotlightPlan.none, suffixes);
    for (final source in [spotFarSource, spotAnchorSource]) {
      sent &= await canvas.source(source, emptyGeoJson);
    }
    if (sent) _drawn = false;
  }

  /// 대상의 선·역·기준역을 그린다.
  Future<void> draw(SpotlightCanvas canvas, SpotlightScene scene, {required List<String> suffixes}) async {
    _drawn = true;
    final (:shape, :places, :picked, :network, :names, :day, :tokens, :language, :ratio) = scene;
    final dark = isDarkMapTokens(tokens);
    final anchor = shape.anchorHasPosition ? shape.matchedAnchorNodeId ?? shape.anchorNodeId : null;
    final pill = anchor == null ? '' : spotPillImage(anchor, shape.anchorRole, dark: dark, language: language.languageCode, ratio: ratio, day: day);
    // 그림을 다 올린 뒤에 그 이름을 쓰는 출처와 속성을 보낸다
    var pictured = true;
    if (anchor != null) {
      final ring = spotRingOf(shape.anchorRole);
      for (final large in const [false, true]) {
        pictured &= await _addImage(canvas, spotRingImage(ring, large: large, dark: dark), () => spotRingPng(ring, large: large, tokens: tokens, ratio: ratio));
      }
      pictured &= await _addImage(
        canvas,
        pill,
        () => spotPillPng(names[anchor] ?? '', _pillOf(shape.anchorRole), tokens: tokens, ratio: ratio, locale: language.flutterLocale),
      );
    }
    final plan = SpotlightPlan.of(shape, network: network, tokens: tokens, picked: picked, pill: pill);
    final key = (shape, pill + language.languageCode);
    if (_sources != key) {
      var filled = await canvas.source(spotFarSource, spotFarGeoJson(shape, network: network, places: places, names: names));
      filled &= await canvas.source(spotAnchorSource, spotAnchorGeoJson(shape, network: network, places: places, pill: pill, dark: dark));
      if (filled && pictured) _sources = key;
    }
    await _sendPlan(canvas, plan, suffixes, pictured: pictured);
    _shown = shape;
    _hitNodes = plan.hitNodes;
  }

  static SpotPill _pillOf(AnchorRole? role) => switch (role) {
        AnchorRole.stop || AnchorRole.partial => SpotPill.stop,
        AnchorRole.pass || AnchorRole.unknown || AnchorRole.closed => SpotPill.outlined,
        AnchorRole.outside || null => SpotPill.faint,
      };

  Future<bool> _addImage(SpotlightCanvas canvas, String name, Future<Uint8List> Function() draw) async {
    if (_images.contains(name)) return true;
    if (!await canvas.image(name, draw)) return false;
    _images.add(name);
    return true;
  }

  /// 타일에서 기준역의 그림을 쓰는 층
  static final _pictureLayers = {
    for (final layer in spotOutsideLayers) ...[layer, '$layer$osmSuffix', spotHubLayer(layer), '${spotHubLayer(layer)}$osmSuffix', spotOutsideLayer(layer)],
  };

  /// 색과 그림을 먼저, 고르는 것을 나중에 보낸다: 앞 대상의 색으로 새 선이 비치지 않는다.
  /// 그림을 다 올리지 못했으면([pictured]) 그림을 쓰는 층은 비워 둔다. 그림 없이 배치한 타일은 뒤에 그림이 와도 비어 있다
  Future<bool> _sendPlan(SpotlightCanvas canvas, SpotlightPlan plan, List<String> suffixes, {bool pictured = true}) async {
    final osm = suffixes.contains(osmSuffix);
    bool there(String id) => osm || !id.endsWith(osmSuffix);
    bool held(String id) => !pictured && _pictureLayers.contains(id);
    var sent = true;
    for (final MapEntry(key: id, value: properties) in plan.properties.entries) {
      if (there(id) && !held(id)) sent &= await canvas.properties(id, properties);
    }
    for (final MapEntry(key: id, value: filter) in plan.filters.entries) {
      if (there(id)) sent &= await canvas.filter(id, held(id) ? noneFilter : filter);
    }
    return sent;
  }
}
