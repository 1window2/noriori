import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:noriori_core/noriori_core.dart';

// 노선 기호 벡터의 묶음(assets/emblems/vectors.bin, 쓰는 쪽은 tools/emblems.py)을 읽어 그린다 (docs/research/v1.1.0-line-emblems.md §4).
// 묶음은 앱이 켜진 뒤 한 번만 읽고, 그림은 처음 그릴 때 한 번만 풀어 [ui.Picture]로 기억한다. 다시 그릴 때는 크기만 바꿔 그 그림을 놓는다.

/// 좌표 격자: 그림 높이의 칸 수(tools/emblems.py UNIT).
const _unit = 10000.0;

/// 기호 그림 하나.
final class EmblemArt {
  EmblemArt._(this.width, this._strokes);

  /// 높이 [_unit]일 때의 너비.
  final double width;
  final List<_Stroke> _strokes;
  ui.Picture? _picture;
  ui.Picture? _rim;
  double? _rimWidth;

  double get aspect => width / _unit;

  /// [size]에 그린다. 기호의 윤곽 밖에는 아무것도 그리지 않는다.
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(size.width / width, size.height / _unit)
      ..drawPicture(_picture ??= _record())
      ..restore();
  }

  /// 윤곽 밖으로 [width](그림 높이의 배수)만큼 나온 흰 띠를 그린다. [paint] 앞에 부르면 그림이 안쪽을 덮어 띠만 남는다.
  void paintRim(Canvas canvas, Size size, double width) {
    if (_rimWidth != width) {
      _rimWidth = width;
      _rim?.dispose();
      _rim = _recordRim(width * _unit);
    }
    canvas
      ..save()
      ..scale(size.width / this.width, size.height / _unit)
      ..drawPicture(_rim!)
      ..restore();
  }

  /// 바깥 윤곽을 이루는 붓질만 흰색으로 굵게 칠한다. 모서리는 원래 꼴(네모는 뾰족하게)을 따르고, 40도쯤보다 날카로운 끝만 자른다.
  ui.Picture _recordRim(double width) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    const white = Color(0xFFFFFFFF);
    void band(Path path, double reach, {bool round = false}) => canvas.drawPath(
        path,
        Paint()
          ..color = white
          ..style = PaintingStyle.stroke
          ..strokeWidth = (reach + width) * 2
          ..strokeJoin = round ? StrokeJoin.round : StrokeJoin.miter
          ..strokeMiterLimit = 3);
    final outer = _outline.$1;
    // 여러 조각이 맞붙은 윤곽(名古屋市의 고리와 원판)은 하나로 합친다. 따로 굵게 하면 맞붙은 자리의 모서리가 밖으로 튀어나온다
    var whole = Path();
    for (final s in outer) {
      if (s.fill != null) {
        canvas.drawPath(s.path, Paint()..color = white);
        whole = Path.combine(PathOperation.union, whole, s.path);
      }
      if (s.stroke != null) band(s.path, s.reach, round: s.round);
    }
    band(whole, 0);
    return recorder.endRecording();
  }

  /// 바깥 윤곽에 드러난 색들.
  Set<Color> get edgeColors => _outline.$2;

  late final (List<_Stroke>, Set<Color>) _outline = _trace();

  /// 붓질마다 가장자리를 따라가며, 조금 밖이 비어 있는 점만 바깥 윤곽으로 세고 조금 안쪽의 맨 위 색을 적는다. 틀 안에는 빈자리가 없다(시험이 지킨다).
  (List<_Stroke>, Set<Color>) _trace() {
    const near = _unit * 0.01;
    final outer = <_Stroke>[];
    final colors = <Color>{};
    for (final s in _strokes) {
      var seen = false;
      for (final (at, way) in s.points) {
        final normal = Offset(-way.dy, way.dx);
        for (final side in const [1.0, -1.0]) {
          final edge = at + normal * side * s.reach;
          if (_colorAt(edge + normal * side * near) != null) continue;
          final color = _colorAt(edge - normal * side * near);
          if (color == null) continue;
          seen = true;
          colors.add(color);
        }
      }
      if (seen) outer.add(s);
    }
    return (outer, colors);
  }

  /// 그 점에 보이는 색. 비어 있으면 null이다.
  Color? _colorAt(Offset at) {
    for (final s in _strokes.reversed) {
      if (s.stroke case final stroke? when s.near(at)) return stroke;
      if (s.fill case final fill? when s.path.contains(at)) return fill;
    }
    return null;
  }

  ui.Picture _record() {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    for (final s in _strokes) {
      if (s.fill case final fill?) canvas.drawPath(s.path, Paint()..color = fill);
      if (s.stroke case final stroke?) {
        canvas.drawPath(
            s.path,
            Paint()
              ..color = stroke
              ..style = PaintingStyle.stroke
              ..strokeWidth = s.width
              ..strokeJoin = s.round ? StrokeJoin.round : StrokeJoin.miter);
      }
    }
    return recorder.endRecording();
  }
}

final class _Stroke {
  _Stroke({required this.path, this.fill, this.stroke, this.width = 0, this.round = false});

  final Path path;
  final Color? fill;
  final Color? stroke;
  final double width;
  final bool round;

  /// 선이 경로 밖으로 나오는 폭.
  double get reach => stroke == null ? 0 : width / 2;

  /// 경로를 따라 고르게 놓은 점과 진행 방향.
  late final points = [
    for (final m in path.computeMetrics())
      for (var i = 0, n = math.max(8, (m.length / _step).ceil()); i < n; i++)
        if (m.getTangentForOffset(m.length * (i + 0.5) / n) case final t?) (t.position, t.vector),
  ];
  static const _step = _unit * 0.02;

  /// 선이 덮는 점인가.
  bool near(Offset at) => points.any((p) {
        final d = at - p.$1;
        return (d.dx * p.$2.dy - d.dy * p.$2.dx).abs() <= reach && (d.dx * p.$2.dx + d.dy * p.$2.dy).abs() <= _step;
      });
}

/// 벡터 묶음. 앱에 하나([EmblemArts.instance])이고, 읽는 동안은 [ready]가 거짓이다.
final class EmblemArts {
  EmblemArts._();

  static final instance = EmblemArts._();

  /// 다른 묶음. 시험이 앱에 싣지 않는 그림까지 볼 때 쓴다.
  @visibleForTesting
  EmblemArts.of(Uint8List bytes) {
    _open(bytes);
    ready.value = true;
  }

  static const asset = 'assets/emblems/vectors.bin';

  /// 읽기가 끝났는가(실패도 끝난 것이다. 그때는 모든 그림이 없어 글자 배지로 내려간다).
  final ready = ValueNotifier(false);

  Uint8List? _data;
  final _at = <String, (int, int)>{};
  final _arts = <String, EmblemArt?>{};
  Future<void>? _loading;

  /// 묶음을 읽는다. 여러 번 불러도 한 번만 읽는다.
  Future<void> load({AssetBundle? bundle}) => _loading ??= _load(bundle ?? rootBundle);

  Future<void> _load(AssetBundle bundle) async {
    try {
      final data = await bundle.load(asset);
      _open(Uint8List.sublistView(data));
    } on Object catch (error) {
      debugPrint('emblems: $error');
      _at.clear();
    }
    ready.value = true;
  }

  void _open(Uint8List bytes) {
    if (bytes.length < 6 || ascii.decode(bytes.sublist(0, 4), allowInvalid: true) != 'NEMB' || bytes[4] != 1) {
      throw const FormatException('노선 기호 묶음의 머리가 다름');
    }
    final r = _Reader(bytes, 5);
    final sizes = <(String, int)>[];
    for (var n = r.uint(); n > 0; n--) {
      final length = r.uint();
      final name = utf8.decode(bytes.sublist(r.at, r.at += length));
      sizes.add((name, r.uint()));
    }
    var at = r.at;
    for (final (name, size) in sizes) {
      _at[name] = (at, at += size);
    }
    if (at != bytes.length) throw const FormatException('노선 기호 묶음의 길이가 다름');
    _data = bytes;
  }

  /// 묶음에 든 이름들.
  Iterable<String> get names => _at.keys;

  /// 이름의 그림. 묶음에 없거나 풀 수 없으면 null이다.
  EmblemArt? operator [](String? name) {
    if (name == null) return null;
    if (_arts.containsKey(name)) return _arts[name];
    final range = _at[name];
    if (range == null) return null;
    EmblemArt? art;
    try {
      art = _decode(_Reader(_data!, range.$1), range.$2);
    } on Object catch (error) {
      debugPrint('emblems: $name $error');
    }
    return _arts[name] = art;
  }

  static EmblemArt _decode(_Reader r, int end) {
    final width = r.uint().toDouble();
    final strokes = <_Stroke>[];
    for (var n = r.uint(); n > 0; n--) {
      final flags = r.byte();
      final fill = flags & 1 == 0 ? null : r.color();
      final stroke = flags & 2 == 0 ? null : r.color();
      final pen = stroke == null ? 0.0 : r.uint().toDouble();
      final count = r.uint();
      final commands = r.at;
      r.at += (count + 3) ~/ 4;
      final path = Path()..fillType = flags & 4 == 0 ? PathFillType.nonZero : PathFillType.evenOdd;
      var x = 0;
      var y = 0;
      (double, double) next() {
        x += r.sint();
        y += r.sint();
        return (x.toDouble(), y.toDouble());
      }

      for (var i = 0; i < count; i++) {
        switch (r.bytes[commands + (i >> 2)] >> ((i & 3) * 2) & 3) {
          case 0:
            final (ax, ay) = next();
            path.moveTo(ax, ay);
          case 1:
            final (ax, ay) = next();
            path.lineTo(ax, ay);
          case 2:
            final (ax, ay) = next();
            final (bx, by) = next();
            final (cx, cy) = next();
            path.cubicTo(ax, ay, bx, by, cx, cy);
          default:
            path.close();
        }
      }
      strokes.add(_Stroke(path: path, fill: fill, stroke: stroke, width: pen, round: flags & 8 != 0));
    }
    if (r.at != end || strokes.isEmpty) throw const FormatException('그림의 길이가 다름');
    return EmblemArt._(width, strokes);
  }
}

final class _Reader {
  _Reader(this.bytes, this.at);

  final Uint8List bytes;
  int at;

  int byte() => bytes[at++];

  Color color() => Color(0xFF000000 | byte() << 16 | byte() << 8 | byte());

  int uint() {
    var value = 0;
    for (var shift = 0;; shift += 7) {
      final b = byte();
      value |= (b & 127) << shift;
      if (b < 128) return value;
    }
  }

  int sint() {
    final v = uint();
    return v.isEven ? v >> 1 : -(v >> 1) - 1;
  }
}

/// 운영사 파일(JPG)에서 기호의 바깥 원만 오린 그림. 파일은 바이트 그대로 두고 읽어서 그릴 때만 오린다. 원 밖은 완전히 투명하다.
///
/// 원본 크기에서 오린 다음 반씩 줄인다. 줄인 그림을 오리면 고리와 흰 바탕이 섞인 화소가 남아 어두운 바탕에서 밝은 테로 보인다.
final class EmblemPhotos {
  EmblemPhotos._();

  static final instance = EmblemPhotos._();

  /// 고리 안쪽으로 들여 오리는 폭(파일의 화소). JPG의 번진 가장자리(1~2화소)를 뺀다. 반지름 297의 0.5%라 고리의 굵기는 그대로 보인다.
  static const inset = 1.5;

  final _images = <(String, int, EmblemCircle, double), ui.Image>{};
  final _loading = <(String, int, EmblemCircle, double), Future<ui.Image?>>{};

  /// 이미 만든 그림.
  ui.Image? ready(String asset, int pixels, EmblemCircle circle, [double rim = 0]) => _images[(asset, pixels, circle, rim)];

  /// 한 변이 [pixels]인 그림. 파일이 없거나 읽을 수 없으면 null이다.
  Future<ui.Image?> load(String asset, int pixels, EmblemCircle circle, [double rim = 0]) =>
      _loading[(asset, pixels, circle, rim)] ??= _make(asset, pixels, circle, rim).then<ui.Image?>((image) => _images[(asset, pixels, circle, rim)] = image).catchError((Object error) {
        debugPrint('emblems: $asset $error');
        return null;
      });

  static Future<ui.Image> _make(String asset, int pixels, EmblemCircle circle, [double rim = 0]) async {
    // 한 화소도 안 되는 자리에는 그림을 만들 수 없다(반씩 줄이는 일이 0에서 멈추지 않는다). 부르는 쪽은 다음 갈래로 내려간다
    if (pixels < 1) throw ArgumentError.value(pixels, 'pixels', '그림의 변은 1화소 이상');
    final data = await rootBundle.load(asset);
    final codec = await ui.instantiateImageCodec(Uint8List.sublistView(data));
    final file = (await codec.getNextFrame()).image;
    codec.dispose();
    // 둘레 흰 원이 있으면 그 바깥까지다. 파일에 흰 바탕이 모자란 쪽(위아래)은 같은 흰색이 잇는다
    final radius = rim > 0 ? circle.radius * (1 + rim) : circle.radius - inset;
    var side = math.max(1, (2 * radius).round());
    var image = await _draw(side, (canvas) {
      final k = side / (2 * radius);
      canvas
        ..scale(k)
        ..translate(radius - circle.x, radius - circle.y)
        ..clipPath(Path()..addOval(Rect.fromCircle(center: Offset(circle.x, circle.y), radius: radius)));
      if (rim > 0) canvas.drawColor(const Color(0xFFFFFFFF), BlendMode.src);
      canvas.drawImage(file, Offset.zero, Paint()..filterQuality = FilterQuality.low);
    });
    file.dispose();
    while (side != pixels) {
      final next = side > 2 * pixels ? (side / 2).round() : pixels;
      final from = image;
      image = await _draw(next, (canvas) => canvas.drawImageRect(from, Rect.fromLTWH(0, 0, side.toDouble(), side.toDouble()),
          Rect.fromLTWH(0, 0, next.toDouble(), next.toDouble()), Paint()..filterQuality = FilterQuality.low));
      from.dispose();
      side = next;
    }
    return image;
  }

  static Future<ui.Image> _draw(int side, void Function(Canvas canvas) paint) async {
    final recorder = ui.PictureRecorder();
    paint(Canvas(recorder));
    final picture = recorder.endRecording();
    final image = await picture.toImage(side, side);
    picture.dispose();
    return image;
  }
}

/// 노선 기호의 만든이 표기와 상표 안내를 「오픈소스 라이선스」 화면에 싣는다. 글은 tools/emblems.py가 자료에서 만든다.
void registerEmblemLicense() => LicenseRegistry.addLicense(() async* {
      yield LicenseEntryWithLineBreaks(const ['Line symbols'], await rootBundle.loadString('assets/emblems/credits.txt'));
    });
