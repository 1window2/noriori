import 'dart:math';
import 'dart:typed_data';

import 'package:noriori_core/noriori_core.dart';

/// UUIDv7에 넣는 난수 10바이트.
Uint8List secureRandomBytes() {
  final random = Random.secure();
  return Uint8List.fromList([for (var i = 0; i < 10; i++) random.nextInt(256)]);
}

/// [millis] 시각의 새 UUIDv7. 기록·방문·여행·기기 ID가 모두 이것으로 만든다.
String newUuid(int millis) => uuidV7(millis: millis, randomBytes: secureRandomBytes());
