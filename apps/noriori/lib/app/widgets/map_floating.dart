import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'pills.dart' show softShadow;

/// 지도 위에 뜬 판. 범례, 타임 슬라이더, 전국 보기 단추가 같이 쓴다.
/// 가는 테([AppTokens.mapEdge])를 둘러 밝은 지도(라이트의 크림 땅, 일반 지도의 흰 길)와 어두운 지도 모두에서 판의 끝이 보인다
class MapFloating extends StatelessWidget {
  const MapFloating({super.key, required this.child, this.color, this.edge});

  final Widget child;

  /// 바탕과 테의 색. 없으면 카드와 지도 판의 테다. 백업 실패 안내만 누런 안내 색을 쓴다.
  final Color? color;
  final Color? edge;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: color ?? context.tokens.paper,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: edge ?? context.tokens.mapEdge),
          boxShadow: softShadow,
        ),
        child: child,
      );
}
