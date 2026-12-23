// 지도 표식 그림(PNG). 위치 미확인 표식의 꼬리, 통합 노드 원 자리 차단 그림, 도로 번호판 바탕을 Canvas로 그린다.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../map_style.dart' show hubNodeMaxRadius, hubNodeStroke;

/// 꼬리 그림. 위로 갈수록 사라지는 점선이다. 16dp를 세 배로 그린다.
/// 지도 라이브러리가 PNG를 화면 배율로 읽으므로 3배 화면에서 제 크기다.
Future<Uint8List> markerTailImage(Color color) async {
  const width = 12.0;
  const height = 48.0;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  for (var dash = 0; dash < 3; dash++) {
    final paint = Paint()
      ..color = color.withValues(alpha: 1 - dash * .3)
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round;
    final bottom = height - dash * 16.0 - 4;
    canvas.drawLine(Offset(width / 2, bottom), Offset(width / 2, bottom - 7), paint);
  }
  final image = await recorder.endRecording().toImage(width.toInt(), height.toInt());
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  return bytes!.buffer.asUint8List();
}

/// 통합 노드 원 자리 차단 그림. 지름에 테를 더한 크기의 투명한 정사각형이다. 기기 배율로 그린다
Future<Uint8List> hubBlankImage(double ratio) async {
  final side = ((hubNodeMaxRadius * 2 + hubNodeStroke) * ratio).ceil();
  final recorder = ui.PictureRecorder();
  Canvas(recorder);
  final image = await recorder.endRecording().toImage(side, side);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  return bytes!.buffer.asUint8List();
}

/// 도로 번호판 바탕. 글자 [length]자가 들어가는 둥근 네모다. 노선 색과 헷갈리지 않게 색 없이 종이색 바탕에 가는 테만 두른다. 기기 배율로 그린다
Future<Uint8List> roadNumberPng({required int length, required Color fill, required Color border, required double ratio}) async {
  final width = ((7 + 5.6 * length) * ratio).ceil();
  final height = (13 * ratio).ceil();
  final recorder = ui.PictureRecorder();
  final box = RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()).deflate(ratio * .4), Radius.circular(3 * ratio));
  Canvas(recorder)
    ..drawRRect(box, Paint()..color = fill)
    ..drawRRect(
      box,
      Paint()
        ..color = border
        ..style = PaintingStyle.stroke
        ..strokeWidth = ratio * .8,
    );
  final image = await recorder.endRecording().toImage(width, height);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return bytes!.buffer.asUint8List();
}
