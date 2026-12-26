import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// 자식의 배치 크기가 바뀌면 다음 프레임 앞에서 알린다
class MeasureSize extends SingleChildRenderObjectWidget {
  const MeasureSize({super.key, required this.onSize, required super.child});

  final ValueChanged<Size> onSize;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderMeasureSize(onSize);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) => (renderObject as _RenderMeasureSize).onSize = onSize;
}

class _RenderMeasureSize extends RenderProxyBox {
  _RenderMeasureSize(this.onSize);

  ValueChanged<Size> onSize;
  Size? _last;

  @override
  void performLayout() {
    super.performLayout();
    if (size == _last) return;
    final measured = _last = size;
    // 배치 중에는 다시 그려 달라고 할 수 없다. 이 프레임이 끝난 뒤 알린다
    WidgetsBinding.instance.addPostFrameCallback((_) => onSize(measured));
  }
}
