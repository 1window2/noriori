import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// 앞 묶음([lead])과 끝 묶음([trail])을 한 줄에 놓는다. 앞 묶음은 줄 처음, 끝 묶음은 줄 끝이다.
/// 둘이 한 줄에 들지 않으면(좁은 폭·큰 글자·긴 번역) 끝 묶음을 다음 줄 끝으로 내린다. 끝 묶음은 줄 폭 안에서 다시 배치되므로
/// 끝 묶음을 [Wrap]으로 주면 그 안의 단추도 들지 않을 때 줄을 바꾼다. 어느 언어·글자 배율에서도 가로로 넘치지 않는다.
///
/// 한 줄일 때 앞 묶음은 끝 묶음을 뺀 폭을 받는다(그 안에서 줄을 바꾸거나 줄인다). 앞 묶음의 제 폭이 그 폭을 넘을 때만 내린다.
/// 앞 묶음이 줄을 바꾸는 긴 글이면 [minLead]를 준다: 제 폭이 넘쳐도 그만큼 남으면 한 줄에 둔다.
class LeadTrailRow extends MultiChildRenderObjectWidget {
  LeadTrailRow({super.key, required Widget lead, required Widget trail, this.minLead = double.infinity}) : super(children: [lead, trail]);

  /// 한 줄일 때 앞 묶음에 남아야 하는 폭. 앞 묶음의 제 폭이 더 좁으면 제 폭이다.
  final double minLead;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderLeadTrail(Directionality.of(context), minLead);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderLeadTrail)
        ..textDirection = Directionality.of(context)
        ..minLead = minLead;
}

class _LeadTrailData extends ContainerBoxParentData<RenderBox> {}

class _RenderLeadTrail extends RenderBox
    with ContainerRenderObjectMixin<RenderBox, _LeadTrailData>, RenderBoxContainerDefaultsMixin<RenderBox, _LeadTrailData> {
  _RenderLeadTrail(this._textDirection, this._minLead);

  TextDirection _textDirection;
  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    markNeedsLayout();
  }

  double _minLead;
  set minLead(double value) {
    if (value == _minLead) return;
    _minLead = value;
    markNeedsLayout();
  }

  RenderBox get _lead => firstChild!;
  RenderBox get _trail => childAfter(firstChild!)!;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _LeadTrailData) child.parentData = _LeadTrailData();
  }

  /// 끝 묶음을 한 줄로 놓았을 때의 폭. [Wrap]의 제 폭(intrinsic)은 단추 사이 간격을 빼고 세어 그만큼 모자라므로 놓아 본 폭으로 잰다
  double get _trailWidth => _trail.getDryLayout(const BoxConstraints()).width;

  /// 한 줄에 드는가. 앞 묶음의 제 폭(줄 바꿈 없이, [_minLead]까지만)과 끝 묶음의 제 폭을 더해 본다.
  bool _oneLine(double width) => math.min(_minLead, _lead.getMaxIntrinsicWidth(double.infinity)) + _trailWidth <= width;

  @override
  double computeMinIntrinsicWidth(double height) =>
      math.max(_lead.getMinIntrinsicWidth(height), _trail.getMinIntrinsicWidth(height));

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _lead.getMaxIntrinsicWidth(height) + _trailWidth;

  @override
  double computeMinIntrinsicHeight(double width) => _heightFor(width, (box, w) => box.getMinIntrinsicHeight(w));

  @override
  double computeMaxIntrinsicHeight(double width) => _heightFor(width, (box, w) => box.getMaxIntrinsicHeight(w));

  double _heightFor(double width, double Function(RenderBox box, double width) height) {
    if (_oneLine(width)) {
      final trailWidth = _trailWidth;
      return math.max(height(_lead, width - trailWidth), height(_trail, trailWidth));
    }
    return height(_lead, width) + height(_trail, width);
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => _layout(constraints, dry: true);

  @override
  void performLayout() => size = _layout(constraints, dry: false);

  Size _layout(BoxConstraints constraints, {required bool dry}) {
    final width = constraints.maxWidth.isFinite ? constraints.maxWidth : computeMaxIntrinsicWidth(double.infinity);
    Size place(RenderBox box, BoxConstraints c) {
      if (dry) return box.getDryLayout(c);
      box.layout(c, parentUsesSize: true);
      return box.size;
    }

    final trail = place(_trail, BoxConstraints(maxWidth: width));
    final oneLine = _oneLine(width);
    final lead = place(_lead, BoxConstraints(maxWidth: oneLine ? math.max(0, width - trail.width) : width));
    final height = oneLine ? math.max(lead.height, trail.height) : lead.height + trail.height;
    if (!dry) {
      final rtl = _textDirection == TextDirection.rtl;
      double x(double w, {required bool end}) => end != rtl ? width - w : 0;
      (_lead.parentData! as _LeadTrailData).offset = Offset(x(lead.width, end: false), oneLine ? (height - lead.height) / 2 : 0);
      (_trail.parentData! as _LeadTrailData).offset =
          Offset(x(trail.width, end: true), oneLine ? (height - trail.height) / 2 : lead.height);
    }
    return constraints.constrain(Size(width, height));
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) => defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) => defaultPaint(context, offset);
}
