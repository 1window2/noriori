import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../map_style.dart';

/// 반반 표식 그림 (DESIGN §7.2). 왼쪽 반은 JR(녹색), 오른쪽 반은 그 밖(파랑)이고, 반쪽마다 뚫린 테(지나감)나 꽉 찬 반원(밟음)이다.
///
/// 거리장(SDF)이 아니라 색을 그대로 담은 그림이다. 한 그림에 두 색을 담아야 하고, 거리장은 가장자리가 무르다.
/// [pixelRatio]배로 그리고 지도 라이브러리가 화면 배율로 읽는다(iOS `UIScreen.scale`, Android 화면 밀도). 기기 배율로 그리면
/// 바깥 반지름(반지름 + 테)이 바탕 원과 같은 dp가 된다. 폭은 짝수 픽셀이라 가운데 가르는 선이 픽셀 경계에 떨어져 이음매가 없다.
Future<ui.Image> splitMarkerImage({
  required SplitTier tier,
  required Color left,
  required Color right,
  required Color center,
  required bool leftSolid,
  required bool rightSolid,
  required double pixelRatio,
}) async {
  final outer = (tier.radius + tier.stroke) * pixelRatio;
  final inner = tier.radius * pixelRatio;
  var size = (outer * 2).ceil();
  if (size.isOdd) size++;
  final middle = size ~/ 2;
  final at = Offset(middle.toDouble(), middle.toDouble());
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  void half(Rect clip, Color color, bool solid) {
    canvas
      ..save()
      ..clipRect(clip)
      ..drawCircle(at, outer, Paint()..color = color);
    if (!solid) canvas.drawCircle(at, inner, Paint()..color = center);
    canvas.restore();
  }

  half(Rect.fromLTWH(0, 0, middle.toDouble(), size.toDouble()), left, leftSolid);
  half(Rect.fromLTWH(middle.toDouble(), 0, middle.toDouble(), size.toDouble()), right, rightSolid);
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(size, size);
  } finally {
    picture.dispose();
  }
}

/// [splitMarkerImage]의 PNG.
Future<Uint8List> splitMarkerPng({
  required SplitTier tier,
  required Color left,
  required Color right,
  required Color center,
  required bool leftSolid,
  required bool rightSolid,
  required double pixelRatio,
}) async {
  final image = await splitMarkerImage(
    tier: tier,
    left: left,
    right: right,
    center: center,
    leftSolid: leftSolid,
    rightSolid: rightSolid,
    pixelRatio: pixelRatio,
  );
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return bytes!.buffer.asUint8List();
}
