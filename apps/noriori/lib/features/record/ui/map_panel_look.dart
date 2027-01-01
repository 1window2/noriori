import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';

/// 지도 아래 패널(이어서 타기·역 상세)의 위 모서리 반지름.
const mapPanelRadius = 22.0;

/// 지도 아래 패널의 바탕. 위 모서리만 둥글고 그림자가 지도 쪽으로 진다. 어두운 화면에서는 그림자가 지도에 묻히므로 위쪽에 1dp 선([AppTokens.mapEdge])을 더한다.
/// 화면을 다 덮은 판([radius] 0)은 가를 지도가 없어 선도 없다.
BoxDecoration mapPanelDecoration(BuildContext context, {double radius = mapPanelRadius}) => BoxDecoration(
      color: context.tokens.paper,
      borderRadius: BorderRadius.vertical(top: Radius.circular(radius)),
      border: radius > 0 && Theme.of(context).brightness == Brightness.dark
          ? Border(top: BorderSide(color: context.tokens.mapEdge))
          : null,
      boxShadow: const [BoxShadow(color: Color(0x29000000), offset: Offset(0, -3), blurRadius: 16)],
    );
