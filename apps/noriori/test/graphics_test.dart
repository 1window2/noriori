import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/graphics.dart';

/// PNG로 옮기지 못하는 그림.
final class _Broken implements ui.Image {
  bool disposed = false;

  @override
  Future<ByteData?> toByteData({ui.ImageByteFormat format = ui.ImageByteFormat.rawRgba}) => Future.error(StateError('실패'));

  @override
  void dispose() => disposed = true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 그린 것을 옮긴 뒤에는 성공하든 실패하든 네이티브 메모리를 놓는다.
void main() {
  testWidgets('그림과 PNG', (tester) async {
    await tester.runAsync(() async {
      var pictures = 0;
      ui.Picture.onCreate = (_) => pictures++;
      ui.Picture.onDispose = (_) => pictures--;
      addTearDown(() => ui.Picture.onCreate = ui.Picture.onDispose = null);

      final image = await recordToImage(4, 2, (canvas) => canvas.drawColor(const ui.Color(0xFF123456), ui.BlendMode.src));
      expect((image.width, image.height, pictures), (4, 2, 0));
      final png = await imageToPng(image);
      expect(png.sublist(1, 4), 'PNG'.codeUnits);
      expect(image.debugDisposed, isTrue);
      expect((await recordToPng(1, 1, (_) {})).sublist(1, 4), 'PNG'.codeUnits);

      // 그림의 크기가 틀려 옮기지 못해도 놓는다
      await expectLater(recordToImage(0, 0, (_) {}), throwsA(anything));
      expect(pictures, 0);
      final broken = _Broken();
      await expectLater(imageToPng(broken), throwsStateError);
      expect(broken.disposed, isTrue);
    });
  });
}
