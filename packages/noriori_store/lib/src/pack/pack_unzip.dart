import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'pack_manifest.dart';

/// 릴리스의 팩 묶음 이름 (`release.yml`의 「데이터 팩 묶기」, ARCHITECTURE §4.5).
String packArchiveName(String edition) => 'noriori-pack-$edition.zip';

/// 묶음의 크기 상한: 풀린 크기의 110%와 16 MiB. 압축하지 않은 묶음(STORED)도 머리말을 더해 이 안에 든다.
int packArchiveLimit(int totalBytes) => totalBytes + totalBytes ~/ 10 + 16 * 1024 * 1024;

/// 중앙 디렉터리의 크기·엔트리 수 상한. 팩은 파일이 수십 개라 이보다 크면 팩이 아니다.
const _centralLimit = 4 * 1024 * 1024;
const _entryLimit = 4096;

/// 한 번에 읽는 압축 바이트. DEFLATE는 한 조각이 수백 배로 풀릴 수 있어 작게 읽는다.
const _storedChunk = 64 * 1024;
const _deflateChunk = 16 * 1024;

/// 묶음 엔트리 이름이 폴더를 벗어나거나 하위 경로를 만드는가 (zip-slip).
///
/// 팩은 파일이 한 폴더에 나란히 있으므로 `/`·`\`·`:`·NUL·`..`이 든 이름과 빈 이름, `.`은 모두 거부한다.
bool unsafeEntryName(String name) =>
    name.isEmpty ||
    name == '.' ||
    name.contains('/') ||
    name.contains(r'\') ||
    name.contains(':') ||
    name.contains('\u0000') ||
    name.contains('..') ||
    p.isAbsolute(name) ||
    p.normalize(name) != name;

/// 엔트리 하나의 중앙 디렉터리 값.
final class _Entry {
  const _Entry({
    required this.name,
    required this.rawName,
    required this.flags,
    required this.method,
    required this.compressedSize,
    required this.size,
    required this.localOffset,
  });

  final String name;
  final Uint8List rawName;
  final int flags;
  final int method;
  final int compressedSize;
  final int size;
  final int localOffset;
}

/// 해제를 그만둔 까닭. [PackUnzip.run]이 문자열로 바꿔 돌려준다.
final class _Stop implements Exception {
  const _Stop(this.reason);

  final String reason;
}

/// 표준 ZIP(STORED 0, DEFLATE 8)을 메모리에 통째로 올리지 않고 푼다 (ARCHITECTURE §4.5).
///
/// 매니페스트에 적힌 이름과 정확히 같은 엔트리만 풀고, 다른 엔트리(묶음에 든 `manifest.json` 등)는 건너뛴다. 풀면서 파일마다
/// 크기와 sha256을 보고, 선언 크기를 1바이트라도 넘으면 그 자리에서 멈춘다(zip bomb). 매니페스트의 파일이 하나라도 빠지면 실패다.
final class PackUnzip {
  PackUnzip(this.archive, this.into, this.expected, {this.aborted});

  final File archive;
  final Directory into;
  final Map<String, PackFile> expected;

  /// 참이면 다음 조각에서 멈춘다.
  final bool Function()? aborted;

  var _length = 0;

  /// 다 풀고 모두 맞으면 null, 아니면 까닭.
  Future<String?> run() async {
    final raf = await archive.open();
    try {
      final entries = await _central(raf);
      final found = <String, _Entry>{};
      for (final entry in entries) {
        if (unsafeEntryName(entry.name)) throw _Stop('묶음에 허용하지 않는 이름이 있다: ${jsonEncode(entry.name)}');
        if (!expected.containsKey(entry.name)) continue;
        if (found.containsKey(entry.name)) throw _Stop('${entry.name}: 묶음에 두 번 있다');
        found[entry.name] = entry;
      }
      final missing = [for (final name in expected.keys) if (!found.containsKey(name)) name]..sort();
      if (missing.isNotEmpty) throw _Stop('묶음에 파일이 빠졌다: ${missing.join(', ')}');
      for (final entry in found.values.toList()..sort((a, b) => a.localOffset.compareTo(b.localOffset))) {
        if (aborted?.call() ?? false) return '취소';
        await _extract(raf, entry, expected[entry.name]!);
      }
      return null;
    } on _Stop catch (stop) {
      return stop.reason;
    } on FormatException catch (e) {
      return '묶음을 풀 수 없다: ${e.message}';
    } finally {
      await raf.close();
    }
  }

  /// 끝 레코드(EOCD, 필요하면 ZIP64)를 찾아 중앙 디렉터리를 읽는다.
  Future<List<_Entry>> _central(RandomAccessFile raf) async {
    final length = _length = await raf.length();
    if (length < 22) throw const _Stop('ZIP 묶음이 아니다');
    final tailLength = length < 22 + 0xffff ? length : 22 + 0xffff;
    final tail = await _readAt(raf, length - tailLength, tailLength);
    var at = -1;
    for (var i = tail.length - 22; i >= 0; i--) {
      if (_u32(tail, i) == 0x06054b50 && i + 22 + _u16(tail, i + 20) == tail.length) {
        at = i;
        break;
      }
    }
    if (at < 0) throw const _Stop('ZIP 묶음이 아니다(끝 레코드 없음)');
    final eocdOffset = length - tailLength + at;
    var disk = _u16(tail, at + 4);
    var cdDisk = _u16(tail, at + 6);
    var count = _u16(tail, at + 10);
    var cdSize = _u32(tail, at + 12);
    var cdOffset = _u32(tail, at + 16);
    var cdEnd = eocdOffset;
    if (count == 0xffff || cdSize == 0xffffffff || cdOffset == 0xffffffff || disk == 0xffff || cdDisk == 0xffff) {
      // ZIP64: 끝 레코드 바로 앞의 로케이터가 ZIP64 끝 레코드를 가리킨다
      if (eocdOffset < 20) throw const _Stop('ZIP64 로케이터가 없다');
      final locator = await _readAt(raf, eocdOffset - 20, 20);
      if (_u32(locator, 0) != 0x07064b50) throw const _Stop('ZIP64 로케이터가 없다');
      final z64Offset = _u64(locator, 8);
      if (z64Offset < 0 || z64Offset + 56 > eocdOffset - 20) throw const _Stop('ZIP64 끝 레코드 자리가 맞지 않다');
      final z64 = await _readAt(raf, z64Offset, 56);
      if (_u32(z64, 0) != 0x06064b50) throw const _Stop('ZIP64 끝 레코드가 없다');
      disk = _u32(z64, 16);
      cdDisk = _u32(z64, 20);
      count = _u64(z64, 32);
      cdSize = _u64(z64, 40);
      cdOffset = _u64(z64, 48);
      cdEnd = z64Offset;
    }
    if (disk != 0 || cdDisk != 0) throw const _Stop('여러 조각으로 나뉜 묶음은 받지 않는다');
    if (count > _entryLimit || cdSize > _centralLimit) throw const _Stop('묶음의 엔트리가 너무 많다');
    if (cdOffset < 0 || cdSize < 0 || cdOffset + cdSize > cdEnd) throw const _Stop('중앙 디렉터리 자리가 맞지 않다');
    final cd = await _readAt(raf, cdOffset, cdSize);
    final entries = <_Entry>[];
    var pos = 0;
    for (var i = 0; i < count; i++) {
      if (pos + 46 > cd.length || _u32(cd, pos) != 0x02014b50) throw const _Stop('중앙 디렉터리가 깨졌다');
      final flags = _u16(cd, pos + 8);
      final method = _u16(cd, pos + 10);
      var compressed = _u32(cd, pos + 20);
      var size = _u32(cd, pos + 24);
      final nameLength = _u16(cd, pos + 28);
      final extraLength = _u16(cd, pos + 30);
      final commentLength = _u16(cd, pos + 32);
      var offset = _u32(cd, pos + 42);
      final end = pos + 46 + nameLength + extraLength + commentLength;
      if (end > cd.length) throw const _Stop('중앙 디렉터리가 깨졌다');
      final rawName = Uint8List.sublistView(cd, pos + 46, pos + 46 + nameLength);
      // ZIP64 덧붙임(0x0001): 0xffffffff로 적힌 값만 이 순서로 온다
      if (size == 0xffffffff || compressed == 0xffffffff || offset == 0xffffffff) {
        var extra = pos + 46 + nameLength;
        final extraEnd = extra + extraLength;
        var done = false;
        while (extra + 4 <= extraEnd) {
          final id = _u16(cd, extra);
          final length = _u16(cd, extra + 2);
          if (extra + 4 + length > extraEnd) break;
          if (id == 0x0001) {
            var field = extra + 4;
            int next() {
              if (field + 8 > extra + 4 + length) throw const _Stop('ZIP64 덧붙임이 짧다');
              final value = _u64(cd, field);
              field += 8;
              return value;
            }

            if (size == 0xffffffff) size = next();
            if (compressed == 0xffffffff) compressed = next();
            if (offset == 0xffffffff) offset = next();
            done = true;
            break;
          }
          extra += 4 + length;
        }
        if (!done) throw const _Stop('ZIP64 덧붙임이 없다');
      }
      final name = (flags & 0x800) != 0 ? utf8.decode(rawName, allowMalformed: true) : latin1.decode(rawName);
      if (compressed < 0 || size < 0 || offset < 0 || offset + 30 + compressed > cdOffset) {
        throw _Stop('${jsonEncode(name)}: 엔트리 자리가 맞지 않다');
      }
      entries.add(_Entry(
        name: name,
        rawName: rawName,
        flags: flags,
        method: method,
        compressedSize: compressed,
        size: size,
        localOffset: offset,
      ));
      pos = end;
    }
    return entries;
  }

  /// 엔트리 하나를 흘려 풀며 크기·해시를 본다. 어긋나면 [_Stop].
  Future<void> _extract(RandomAccessFile raf, _Entry entry, PackFile want) async {
    final name = entry.name;
    if ((entry.flags & 0x1) != 0) throw _Stop('$name: 암호화한 엔트리는 받지 않는다');
    if (entry.method != 0 && entry.method != 8) throw _Stop('$name: 압축 방식 ${entry.method}은 받지 않는다');
    if (entry.size != want.size) throw _Stop('$name: 크기가 다르다 (${entry.size} ≠ ${want.size})');
    if (entry.method == 0 && entry.compressedSize != entry.size) throw _Stop('$name: 압축하지 않은 엔트리의 크기가 맞지 않다');
    final local = await _readAt(raf, entry.localOffset, 30);
    if (_u32(local, 0) != 0x04034b50) throw _Stop('$name: 엔트리 머리말이 없다');
    final nameLength = _u16(local, 26);
    final extraLength = _u16(local, 28);
    final localName = await _readAt(raf, entry.localOffset + 30, nameLength);
    if (!_same(localName, entry.rawName)) throw _Stop('$name: 머리말과 중앙 디렉터리의 이름이 다르다');
    final start = entry.localOffset + 30 + nameLength + extraLength;
    if (start + entry.compressedSize > _length) throw _Stop('$name: 엔트리가 묶음 밖으로 나간다');

    final out = await File(p.join(into.path, name)).open(mode: FileMode.writeOnly);
    final digest = _DigestSink();
    final hasher = sha256.startChunkedConversion(digest);
    final pending = <List<int>>[];
    var written = 0;
    void emit(List<int> chunk) {
      written += chunk.length;
      // 선언 크기를 넘는 순간 멈춘다. 나머지는 풀지도 쓰지도 않는다 (zip bomb)
      if (written > want.size) throw _Stop('$name: 풀린 크기가 매니페스트 크기를 넘었다');
      hasher.add(chunk);
      pending.add(chunk);
    }

    Future<void> drain() async {
      for (final chunk in pending) {
        await out.writeFrom(chunk);
      }
      pending.clear();
    }

    try {
      await raf.setPosition(start);
      var left = entry.compressedSize;
      final inflater = entry.method == 8 ? ZLibDecoder(raw: true).startChunkedConversion(_CallbackSink(emit)) : null;
      while (left > 0) {
        if (aborted?.call() ?? false) throw const _Stop('취소');
        final step = inflater == null ? _storedChunk : _deflateChunk;
        final chunk = await raf.read(left < step ? left : step);
        if (chunk.isEmpty) throw _Stop('$name: 묶음이 중간에 끝났다');
        left -= chunk.length;
        if (inflater == null) {
          emit(chunk);
        } else {
          inflater.add(chunk);
        }
        await drain();
      }
      inflater?.close();
      await drain();
      await out.flush();
    } on FileSystemException {
      rethrow;
    } on _Stop {
      rethrow;
    } on Object catch (e) {
      // 깨진 DEFLATE 흐름 등
      throw _Stop('$name: 풀 수 없다 ($e)');
    } finally {
      await out.close();
    }
    if (written != want.size) throw _Stop('$name: 크기가 다르다 ($written ≠ ${want.size})');
    hasher.close();
    if (digest.value.toString() != want.sha256) throw _Stop('$name: 해시가 다르다');
  }

  static Future<Uint8List> _readAt(RandomAccessFile raf, int offset, int count) async {
    await raf.setPosition(offset);
    final bytes = await raf.read(count);
    if (bytes.length != count) throw const _Stop('묶음이 중간에 끝났다');
    return bytes;
  }

  static bool _same(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static int _u16(Uint8List b, int at) => b[at] | b[at + 1] << 8;

  static int _u32(Uint8List b, int at) => _u16(b, at) | _u16(b, at + 2) << 16;

  /// 2^53을 넘는 값은 음수로 돌려 자리 검사에서 걸리게 한다.
  static int _u64(Uint8List b, int at) {
    final high = _u32(b, at + 4);
    if (high >= 0x200000) return -1;
    return _u32(b, at) + high * 0x100000000;
  }
}

final class _CallbackSink implements Sink<List<int>> {
  _CallbackSink(this.onData);

  final void Function(List<int>) onData;

  @override
  void add(List<int> data) => onData(data);

  @override
  void close() {}
}

final class _DigestSink implements Sink<Digest> {
  late Digest value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}
