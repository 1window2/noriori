import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// 지도 위에 뜨는 것들의 자리
enum MapOverlaySlot {
  /// 검색창과 필터 칩. 키가 아주 작은 화면에서는 아래 판들도 여기 한 묶음으로 넣어 함께 굴린다 ([MapOverlay.shortHeight])
  bar,

  /// 단독 보기 칩·도도부현 범례·연도 판·백업 안내
  cards,

  /// 오른쪽 아래 단추. 위에서부터 대상 맞춤(스포트라이트), 지도 스타일, 전국 보기다
  fit,
  style,
  whole,

  /// 왼쪽 아래 범례 단추
  legend,
}

/// 지도 위 단추·판의 배치. 화면 크기가 어떻든 서로 겹치지 않고 시트 밑으로 들어가지 않는다 (DESIGN §7.2).
///
/// 검색창·칩은 위에, 단추는 시트 바로 위에 붙는다. 키가 작은 화면(분할 화면, 누운 태블릿 창)에서는 둘이 만나므로
/// 위의 것이 단추 쪽 가장자리를 비우고 좁아진다. 그래도 높이가 모자라면 [bar]와 [cards]가 줄어들므로 둘은 굴러가는 위젯이어야 한다.
/// 자식의 크기를 재어 본 뒤 폭을 정해야 해서 배치를 직접 한다
class MapOverlay extends SlottedMultiChildRenderObjectWidget<MapOverlaySlot, RenderBox> {
  const MapOverlay({
    super.key,
    required this.bar,
    required this.cards,
    required this.whole,
    required this.legend,
    required this.sheetHeight,
    this.liveHeight,
    required this.legendBottom,
    required this.legendLeft,
    required this.legendVisible,
    required this.padding,
    this.style,
    this.fit,
  });

  /// 상단바와 시트 사이가 이보다 낮으면 검색창·칩 밑에 판 하나를 온전히 둘 높이가 없다. 모두 [bar]에 한 묶음으로 넣는다
  static const shortHeight = 240.0;

  /// 안전 여백에서 검색창까지
  static const topGap = 8.0;

  /// 오른쪽 아래 단추: 화면 가장자리와의 틈, 단추 하나의 크기, 단추끼리와 판 사이의 틈
  static const _edge = 14.0, _button = 48.0, _gap = 8.0;

  /// 오른쪽 아래 단추 줄이 차지하는 폭. 지도를 맞출 때 비운다
  static const toolsWidth = _edge + _button + _gap;

  /// 시트 위 끝에서 단추 [count]개가 차지하는 높이
  static double toolsHeight(int count) => _edge + (_button + _gap) * count;

  final Widget bar;
  final Widget cards;
  final Widget? fit;
  final Widget? style;
  final Widget whole;
  final Widget legend;

  /// 접힌 시트의 높이. 단추와 판은 이 위에만 놓인다
  final double sheetHeight;

  /// 끄는 동안의 시트 높이. 오른쪽 단추는 시트가 멈추기를 기다리지 않고 이 높이를 따라간다. 다시 짓지 않고 배치만 한다
  final ValueListenable<double>? liveHeight;

  /// 시트 위 끝에서 범례 단추 아래 끝까지. 그 밑은 지도 엔진이 그리는 출처(i) 자리다
  final double legendBottom;
  final double legendLeft;

  /// 숨은 범례 단추의 자리는 비켜 가지 않는다. 출처(i)는 늘 비켜 간다
  final bool legendVisible;

  /// 화면의 안전 여백
  final EdgeInsets padding;

  @override
  Iterable<MapOverlaySlot> get slots => MapOverlaySlot.values;

  @override
  Widget? childForSlot(MapOverlaySlot slot) => switch (slot) {
        MapOverlaySlot.bar => bar,
        MapOverlaySlot.cards => cards,
        MapOverlaySlot.fit => fit,
        MapOverlaySlot.style => style,
        MapOverlaySlot.whole => whole,
        MapOverlaySlot.legend => legend,
      };

  @override
  RenderMapOverlay createRenderObject(BuildContext context) => RenderMapOverlay(_values, liveHeight);

  @override
  void updateRenderObject(BuildContext context, RenderMapOverlay renderObject) => renderObject
    ..values = _values
    ..liveHeight = liveHeight;

  MapOverlayValues get _values => (sheetHeight: sheetHeight, legendBottom: legendBottom, legendLeft: legendLeft, legendVisible: legendVisible, padding: padding);
}

typedef MapOverlayValues = ({double sheetHeight, double legendBottom, double legendLeft, bool legendVisible, EdgeInsets padding});

class RenderMapOverlay extends RenderBox with SlottedContainerRenderObjectMixin<MapOverlaySlot, RenderBox> {
  RenderMapOverlay(this._values, [this._liveHeight]);

  /// 화면 가장자리와의 틈: 위, 옆(검색창), 단추
  static const _top = MapOverlay.topGap, _side = 16.0, _edge = MapOverlay._edge;

  /// 단추끼리, 단추와 판 사이의 틈
  static const _gap = MapOverlay._gap;

  MapOverlayValues _values;
  set values(MapOverlayValues value) {
    if (value == _values) return;
    _values = value;
    markNeedsLayout();
  }

  ValueListenable<double>? _liveHeight;
  set liveHeight(ValueListenable<double>? value) {
    if (value == _liveHeight) return;
    if (attached) {
      _liveHeight?.removeListener(markNeedsLayout);
      value?.addListener(markNeedsLayout);
    }
    _liveHeight = value;
    markNeedsLayout();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _liveHeight?.addListener(markNeedsLayout);
  }

  @override
  void detach() {
    _liveHeight?.removeListener(markNeedsLayout);
    super.detach();
  }

  /// 위쪽 묶음(검색창·칩·판)이 차지한 아래 끝. 지도가 이 밑에 노선과 전국을 맞춘다
  double get contentBottom => _contentBottom;
  double _contentBottom = 0;

  /// 좁아진 검색창·칩이 그려도 되는 곳. 칩 줄은 그림자가 잘리지 않게 칸 밖까지 그리므로 옆 단추 밑으로 비친다
  Rect? _barClip;
  final _clipLayer = LayerHandle<ClipRectLayer>();

  @override
  void dispose() {
    _clipLayer.layer = null;
    super.dispose();
  }

  @override
  void performLayout() {
    size = constraints.biggest;
    final RenderBox bar = childForSlot(MapOverlaySlot.bar)!, cards = childForSlot(MapOverlaySlot.cards)!;
    final RenderBox whole = childForSlot(MapOverlaySlot.whole)!, legend = childForSlot(MapOverlaySlot.legend)!;
    // 전국 보기 위로 쌓는 차례
    final stacked = [?childForSlot(MapOverlaySlot.style), ?childForSlot(MapOverlaySlot.fit)];
    final padding = _values.padding;
    final bottom = math.max(0.0, size.height - _values.sheetHeight);
    final top = padding.top + _top;
    // 오른쪽 단추만 끄는 시트를 따라간다. 범례 단추는 지도 엔진이 그리는 출처(i)와 한 묶음이라 시트가 멈춘 뒤 함께 옮긴다
    final live = math.max(0.0, size.height - (_liveHeight?.value ?? _values.sheetHeight));

    for (final child in [whole, legend, ...stacked]) {
      child.layout(BoxConstraints.loose(size), parentUsesSize: true);
    }
    final wholeAt = Offset(size.width - padding.right - _edge - whole.size.width, live - _edge - whole.size.height);
    _place(whole, wholeAt);
    var tools = wholeAt & whole.size;
    // 위로 쌓을 자리가 없으면 모두 옆에 나란히 둔다
    final upward = stacked.fold(wholeAt.dy, (y, child) => y - _gap - child.size.height) >= top;
    for (final child in stacked) {
      final at = upward ? Offset(wholeAt.dx, tools.top - _gap - child.size.height) : Offset(tools.left - _gap - child.size.width, wholeAt.dy);
      _place(child, at);
      tools = tools.expandToInclude(at & child.size);
    }
    final legendAt = Offset(_values.legendLeft, bottom - _values.legendBottom - legend.size.height);
    _place(legend, legendAt);
    // 범례 단추와 그 밑의 출처(i)를 한 묶음으로 비켜 간다
    final marks = Rect.fromLTRB(
      0,
      _values.legendVisible ? legendAt.dy : bottom - _values.legendBottom,
      legendAt.dx + legend.size.width,
      bottom,
    );

    final barBox = _fit(bar, top, math.max(0.0, bottom - _gap - top), tools, marks);
    final full = size.width - padding.horizontal - _side * 2;
    _barClip = barBox.width < full - .5 ? Rect.fromLTRB(barBox.left - _gap, barBox.top - _gap, barBox.right + _gap, bottom) : null;
    final cardsBox = _fit(cards, barBox.bottom, math.max(0.0, bottom - _gap - barBox.bottom), tools, marks);
    _contentBottom = cardsBox.bottom;
  }

  /// [child]를 [top]에서부터 놓는다. 단추([tools]·[marks])와 닿으면 닿는 쪽 가장자리만 비우고 다시 잰다
  Rect _fit(RenderBox child, double top, double maxHeight, Rect tools, Rect marks) {
    final padding = _values.padding;
    final wideLeft = padding.left + _side, wideRight = size.width - padding.right - _side;
    final narrowLeft = math.max(wideLeft, marks.right + _gap), narrowRight = math.min(wideRight, tools.left - _gap);
    late Rect box;
    for (final (left, right) in [(wideLeft, wideRight), (wideLeft, narrowRight), (narrowLeft, wideRight), (narrowLeft, narrowRight)]) {
      child.layout(BoxConstraints(maxWidth: math.max(0, right - left), maxHeight: maxHeight), parentUsesSize: true);
      box = Offset(left, top) & child.size;
      // 틈까지 재어 바짝 붙지 않게 한다. 단추의 그림자와 (i)가 판에 눌리지 않는다
      if (!box.overlaps(tools.inflate(_gap - .5)) && !box.overlaps(marks)) break;
    }
    _place(child, box.topLeft);
    return box;
  }

  void _place(RenderBox child, Offset at) => (child.parentData! as BoxParentData).offset = at;

  /// 그리는 차례. 판이 굴러가도 검색창·단추 아래로 지나간다
  static const _order = [MapOverlaySlot.cards, MapOverlaySlot.bar, MapOverlaySlot.legend, MapOverlaySlot.whole, MapOverlaySlot.style, MapOverlaySlot.fit];

  @override
  Iterable<RenderBox> get children => [for (final slot in _order) ?childForSlot(slot)];

  @override
  void paint(PaintingContext context, Offset offset) {
    void draw(PaintingContext context, Offset offset, RenderBox child) =>
        context.paintChild(child, offset + (child.parentData! as BoxParentData).offset);
    final bar = childForSlot(MapOverlaySlot.bar);
    for (final child in children) {
      if (child == bar && _barClip != null) {
        _clipLayer.layer = context.pushClipRect(
          needsCompositing,
          offset,
          _barClip!,
          (context, offset) => draw(context, offset, child),
          oldLayer: _clipLayer.layer,
        );
      } else {
        draw(context, offset, child);
      }
    }
    if (_barClip == null) _clipLayer.layer = null;
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final child in children.toList().reversed) {
      final hit = result.addWithPaintOffset(
        offset: (child.parentData! as BoxParentData).offset,
        position: position,
        hitTest: (result, transformed) => child.hitTest(result, position: transformed),
      );
      if (hit) return true;
    }
    return false;
  }
}
