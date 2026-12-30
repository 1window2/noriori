// Canvas로 그린 것을 그림과 PNG로 옮긴다. 그리다 실패해도 네이티브 메모리를 놓는다.
import 'dart:typed_data';
import 'dart:ui' as ui;

/// [draw]가 그린 [width]×[height] 그림. 돌려준 그림은 부른 쪽이 놓는다.
Future<ui.Image> recordToImage(int width, int height, void Function(ui.Canvas canvas) draw) async {
  final recorder = ui.PictureRecorder();
  draw(ui.Canvas(recorder));
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(width, height);
  } finally {
    picture.dispose();
  }
}

/// [image]의 PNG. 옮기지 못해도 [image]는 놓는다.
Future<Uint8List> imageToPng(ui.Image image) async {
  try {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    return bytes!.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}

/// [draw]가 그린 [width]×[height] 그림의 PNG.
Future<Uint8List> recordToPng(int width, int height, void Function(ui.Canvas canvas) draw) async => imageToPng(await recordToImage(width, height, draw));
