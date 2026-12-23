import 'package:flutter/widgets.dart';
import 'package:noriori_core/noriori_core.dart' show TransferKind;

import '../i18n/strings.g.dart';

/// 환승의 갈래를 부르는 말. 목록·경로 그림·상세·화면 읽기·지도 범례가 이 하나를 쓴다.
String transferWord(BuildContext context, TransferKind kind) => switch (kind) {
      TransferKind.direct => context.t.transferKind.direct,
      TransferKind.indirect => context.t.transferKind.indirect,
      TransferKind.walk => context.t.transferKind.walk,
    };
