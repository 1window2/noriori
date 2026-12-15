import 'package:flutter/services.dart';

/// 폴더가 있는 볼륨의 남은 공간(바이트). Android는 `StatFs`, iOS는 「중요한 용도로 쓸 수 있는 공간」이다.
/// 채널이 없는 곳(시험, 데스크톱)과 실패하면 null이고, 그때 팩 내려받기는 공간을 보지 않고 받는다.
Future<int?> freeBytesAt(String path) async {
  try {
    return await const MethodChannel('app.noriori/storage').invokeMethod<int>('freeBytes', {'path': path});
  } on MissingPluginException {
    return null;
  } on PlatformException {
    return null;
  }
}
