// 지도 표식 그림(PNG). 위치 미확인 표식의 꼬리, 통합 노드 원 자리 차단 그림, 도로 번호판 바탕을 Canvas로 그린다.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../app/graphics.dart';
import '../../../app/theme/app_theme.dart' show appFontFamily;
import '../../../app/theme/tokens.dart';
import '../map_style.dart' show SpotRing, hubBlockerSide, spotPillFontSize, spotRingGap, spotRingImageRadius, spotRingStroke;

/// 꼬리 그림. 위로 갈수록 사라지는 점선이다. 16dp를 세 배로 그린다.
/// 지도 라이브러리가 PNG를 화면 배율로 읽으므로 3배 화면에서 제 크기다.
Future<Uint8List> markerTailImage(Color color) {
  const width = 12;
  const height = 48;
  return recordToPng(width, height, (canvas) {
    for (var dash = 0; dash < 3; dash++) {
      final paint = Paint()
        ..color = color.withValues(alpha: 1 - dash * .3)
        ..strokeWidth = 7
        ..strokeCap = StrokeCap.round;
      final bottom = height - dash * 16.0 - 4;
      canvas.drawLine(Offset(width / 2, bottom), Offset(width / 2, bottom - 7), paint);
    }
  });
}

/// 통합 노드 원 자리 차단 그림. 원과 그 바깥의 테가 다 드는 투명한 정사각형([hubBlockerSide])이다. 기기 배율로 그린다
Future<Uint8List> hubBlankImage(double ratio) {
  final side = (hubBlockerSide * ratio).ceil();
  return recordToPng(side, side, (_) {});
}

/// 도로 번호판 바탕. 글자 [length]자가 들어가는 둥근 네모다. 노선 색과 헷갈리지 않게 색 없이 종이색 바탕에 가는 테만 두른다. 기기 배율로 그린다
Future<Uint8List> roadNumberPng({required int length, required Color fill, required Color border, required double ratio}) {
  final width = ((7 + 5.6 * length) * ratio).ceil();
  final height = (13 * ratio).ceil();
  final box = RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()).deflate(ratio * .4), Radius.circular(3 * ratio));
  return recordToPng(
    width,
    height,
    (canvas) => canvas
      ..drawRRect(box, Paint()..color = fill)
      ..drawRRect(
        box,
        Paint()
          ..color = border
          ..style = PaintingStyle.stroke
          ..strokeWidth = ratio * .8,
      ),
  );
}

/// 기준역 고리: 종이색 분리 고리 위의 먹색 주 고리. 정차는 실선, 통과는 점선이고 경로 밖은 안 탄 선의 회색 실선이다. 기기 배율로 그린다
Future<Uint8List> spotRingPng(SpotRing ring, {required bool large, required AppTokens tokens, required double ratio}) {
  const stroke = spotRingStroke, gap = spotRingGap;
  final radius = (large ? spotRingImageRadius.large : spotRingImageRadius.small) * ratio;
  var side = (2 * (radius + (stroke / 2 + gap) * ratio)).ceil() + 2;
  if (side.isOdd) side++;
  return recordToPng(side, side, (canvas) {
    final at = Offset(side / 2, side / 2);
    Paint line(Color color, double width) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width * ratio;
    canvas.drawCircle(at, radius, line(tokens.paper, stroke + gap * 2));
    final ink = line(ring == SpotRing.outside ? tokens.lineUnridden : tokens.text, stroke);
    if (ring != SpotRing.pass) {
      canvas.drawCircle(at, radius, ink);
      return;
    }
    const dashes = 10;
    const turn = 2 * math.pi / dashes;
    for (var i = 0; i < dashes; i++) {
      canvas.drawArc(Rect.fromCircle(center: at, radius: radius), i * turn, turn * 0.58, false, ink);
    }
  });
}

/// 기준역 이름 캡슐의 꼴
enum SpotPill { stop, outlined, faint }

/// 기준역 이름 캡슐. 정차역은 먹색을 뒤집고, 통과·미확인은 테두리만, 경로 밖은 흐리다. 긴 이름은 [_pillMaxWidth]에서 두 줄이 된다. 기기 배율로 그린다
Future<Uint8List> spotPillPng(String name, SpotPill kind, {required AppTokens tokens, required double ratio, Locale? locale}) {
  const padX = 8.0, padY = 3.0, border = 1.25;
  final (fill, ink, edge) = switch (kind) {
    SpotPill.stop => (tokens.text, tokens.paper, tokens.paper),
    SpotPill.outlined => (tokens.paper, tokens.text, tokens.text),
    SpotPill.faint => (tokens.paper, tokens.textMuted, tokens.lineUnridden),
  };
  final painter = TextPainter(
    text: TextSpan(text: name, style: TextStyle(fontFamily: appFontFamily, fontSize: spotPillFontSize * ratio, height: 1.25, fontWeight: FontWeight.w700, color: ink)),
    textDirection: TextDirection.ltr,
    textAlign: TextAlign.center,
    textScaler: TextScaler.noScaling,
    locale: locale,
    maxLines: 2,
    ellipsis: '…',
  )..layout(maxWidth: _pillMaxWidth * ratio);
  final width = (painter.width + 2 * (padX + border) * ratio).ceil(), height = (painter.height + 2 * (padY + border) * ratio).ceil();
  final box = RRect.fromRectAndRadius(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()).deflate(border / 2 * ratio),
    Radius.circular(11 * ratio),
  );
  return recordToPng(width, height, (canvas) {
    canvas
      ..drawRRect(box, Paint()..color = fill)
      ..drawRRect(
        box,
        Paint()
          ..color = edge
          ..style = PaintingStyle.stroke
          ..strokeWidth = border * ratio,
      );
    painter
      ..paint(canvas, Offset((width - painter.width) / 2, (height - painter.height) / 2))
      ..dispose();
  });
}

const _pillMaxWidth = 168.0;
