import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

// 지도 타일(PMTiles v3, Mapbox Vector Tile)에서 점 층 하나를 읽는다. 시험 파일이 아니다.
// 형식은 tools/pmtiles.py·tools/mvt.py와 같다.

/// 타일의 점 하나.
typedef TilePoint = ({Map<String, Object?> properties, double lat, double lon});

/// [file]의 배율 [zoom] 타일에서 [layer]의 점 모두. 타일의 버퍼에 걸친 점은 이웃 타일의 것이라 뺀다.
List<TilePoint> tilePoints(File file, String layer, {required int zoom}) {
  final bytes = file.readAsBytesSync();
  final head = ByteData.sublistView(bytes);
  if (utf8.decode(bytes.sublist(0, 7)) != 'PMTiles' || bytes[7] != 3) throw FormatException('PMTiles v3가 아니다: ${file.path}');
  int at(int i) => head.getUint64(8 + 8 * i, Endian.little);
  final rootOffset = at(0), rootLength = at(1), leafOffset = at(4), dataOffset = at(6);
  Uint8List unzip(Uint8List data, int compression) => compression == 2 ? Uint8List.fromList(gzip.decode(data)) : data;

  final out = <TilePoint>[];
  final first = ((1 << (2 * zoom)) - 1) ~/ 3, last = first + (1 << (2 * zoom));
  void directory(int offset, int length) {
    final reader = _Reader(unzip(bytes.sublist(offset, offset + length), bytes[97]));
    final count = reader.varint();
    var id = 0;
    final ids = [for (var i = 0; i < count; i++) id += reader.varint()];
    final runs = [for (var i = 0; i < count; i++) reader.varint()];
    final lengths = [for (var i = 0; i < count; i++) reader.varint()];
    final offsets = <int>[];
    for (var i = 0; i < count; i++) {
      final value = reader.varint();
      offsets.add(value == 0 && i > 0 ? offsets[i - 1] + lengths[i - 1] : value - 1);
    }
    for (var i = 0; i < count; i++) {
      if (runs[i] == 0) {
        directory(leafOffset + offsets[i], lengths[i]);
        continue;
      }
      for (var tile = math.max(ids[i], first); tile < math.min(ids[i] + runs[i], last); tile++) {
        final start = dataOffset + offsets[i];
        _points(unzip(bytes.sublist(start, start + lengths[i]), bytes[98]), layer, zoom, tile - first, out);
      }
    }
  }

  directory(rootOffset, rootLength);
  return out;
}

/// 힐베르트 순번 → 타일의 (x, y)
(int, int) _tileAt(int index, int zoom) {
  var d = index, x = 0, y = 0;
  for (var s = 1; s < 1 << zoom; s *= 2) {
    final rx = 1 & (d ~/ 2), ry = 1 & (d ^ rx);
    if (ry == 0) {
      if (rx == 1) (x, y) = (s - 1 - x, s - 1 - y);
      (x, y) = (y, x);
    }
    x += s * rx;
    y += s * ry;
    d ~/= 4;
  }
  return (x, y);
}

void _points(Uint8List tile, String want, int zoom, int index, List<TilePoint> out) {
  final (tileX, tileY) = _tileAt(index, zoom);
  for (final (field, value) in _Reader(tile).fields()) {
    if (field != 3) continue;
    final parts = _Reader(value as Uint8List).fields().toList();
    String text(Object? bytes) => utf8.decode(bytes! as Uint8List);
    if (text(parts.firstWhere((part) => part.$1 == 1).$2) != want) continue;
    final keys = [for (final (field, value) in parts) if (field == 3) text(value)];
    final values = [for (final (field, value) in parts) if (field == 4) _value(value as Uint8List)];
    final extent = parts.where((part) => part.$1 == 5).firstOrNull?.$2 as int? ?? 4096;
    for (final (field, value) in parts) {
      if (field != 2) continue;
      final feature = {for (final (field, value) in _Reader(value as Uint8List).fields()) field: value};
      final tags = _Reader(feature[2]! as Uint8List).packed(), shape = _Reader(feature[4]! as Uint8List).packed();
      final properties = {for (var i = 0; i < tags.length; i += 2) keys[tags[i]]: values[tags[i + 1]]};
      var x = 0, y = 0;
      for (var i = 1; i < shape.length; i += 2) {
        x += _zigzag(shape[i]);
        y += _zigzag(shape[i + 1]);
        if (x < 0 || y < 0 || x >= extent || y >= extent) continue;
        final side = 1 << zoom;
        final north = math.pi * (1 - 2 * (tileY + y / extent) / side);
        out.add((
          properties: properties,
          lat: math.atan((math.exp(north) - math.exp(-north)) / 2) * 180 / math.pi,
          lon: (tileX + x / extent) / side * 360 - 180,
        ));
      }
    }
  }
}

int _zigzag(int value) => (value >> 1) ^ -(value & 1);

Object? _value(Uint8List bytes) {
  final (field, value) = _Reader(bytes).fields().first;
  return switch (field) { 1 => utf8.decode(value as Uint8List), 6 => _zigzag(value as int), _ => value };
}

/// protobuf를 차례로 읽는다.
final class _Reader {
  _Reader(this.bytes);

  final Uint8List bytes;
  int _at = 0;

  int varint() {
    var out = 0, shift = 0;
    while (true) {
      final byte = bytes[_at++];
      out |= (byte & 0x7f) << shift;
      if (byte < 0x80) return out;
      shift += 7;
    }
  }

  List<int> packed() {
    final out = <int>[];
    while (_at < bytes.length) {
      out.add(varint());
    }
    return out;
  }

  /// (필드 번호, 값). 길이가 적힌 값은 바이트, varint는 정수다.
  Iterable<(int, Object)> fields() sync* {
    Uint8List take(int length) => Uint8List.sublistView(bytes, _at, _at += length);
    while (_at < bytes.length) {
      final key = varint();
      yield (key >> 3, switch (key & 7) { 0 => varint(), 1 => take(8), 2 => take(varint()), 5 => take(4), final wire => throw FormatException('모르는 형식 $wire') });
    }
  }
}
