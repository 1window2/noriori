import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'support.dart';

// 앱에 든 팩을 `datasets/`로 복사하다 실패했을 때의 뒷정리 (ARCHITECTURE §3.6).
void main() {
  late Directory support;
  late Directory root;
  late MemoryAssets assets;

  setUp(() {
    support = Directory.systemTemp.createTempSync('pack_folder');
    addTearDown(() => support.deleteSync(recursive: true));
    root = Directory(p.join(support.path, 'datasets'));
    assets = MemoryAssets(packFiles(support), edition: '2026-11-02');
  });

  PackFolder folder() => PackFolder(root, assets: assets, appBuild: 1, publicKeys: const []);
  List<String> names() => root.listSync().map((e) => p.basename(e.path)).toList()..sort();

  test('파일을 몇 개 쓴 뒤 공간이 모자라면 반쯤 복사한 임시 폴더를 지우고 그 오류를 그대로 알린다', () async {
    final last = assets.files.keys.last;
    final full = _FullDisk(assets, root: root, last: last);
    await expectLater(
      PackFolder(root, assets: full, appBuild: 1, publicKeys: const []).select(),
      throwsA(isA<FileSystemException>().having((e) => e.osError?.errorCode, 'errorCode', 28)),
    );
    expect(full.written, assets.files.length - 1, reason: '실패하기 전에 임시 폴더에 파일이 있었다');
    expect(names(), isEmpty);
    // 공간이 생기면 처음부터 다시 복사한다
    final pack = await folder().select();
    expect(pack.edition, '2026-11-02');
    expect(names(), ['2026-11-02']);
  });

  test('쓰기 자체가 실패해도 임시 폴더를 지운다', () async {
    final last = assets.files.keys.last;
    final blocked = _FullDisk(assets, root: root, last: last, blockWrite: true);
    await expectLater(
      PackFolder(root, assets: blocked, appBuild: 1, publicKeys: const []).select(),
      throwsA(isA<FileSystemException>()),
    );
    expect(blocked.written, assets.files.length - 1);
    expect(names(), isEmpty);
  });

  group('업데이트에서 공간이 모자랄 때', () {
    /// 옛 앱이 깔아 둔 판. [schema]가 지금과 다르면 이 앱은 읽지 못한다.
    void install(String edition, int schema, {String? signature}) {
      final dir = Directory(p.join(root.path, edition))..createSync(recursive: true);
      File(p.join(dir.path, PackManifest.fileName)).writeAsStringSync(manifestOf(assets.files, edition: edition, schema: schema));
      for (final MapEntry(:key, :value) in assets.files.entries) {
        File(p.join(dir.path, key)).writeAsBytesSync(value);
      }
      if (signature != null) File(p.join(dir.path, '${PackManifest.fileName}.sig')).writeAsStringSync(signature);
    }

    /// 쓸 수 있는 옛 판(지금 스키마, 맞는 서명)을 깔고 그 서명을 확인하는 키를 준다.
    Future<String> installSigned(String edition) async {
      final keys = await Ed25519().newKeyPair();
      final text = manifestOf(assets.files, edition: edition);
      final signature = await Ed25519().sign(utf8.encode(text), keyPair: keys);
      install(edition, packSchemaVersion, signature: base64.encode(signature.bytes));
      expect(File(p.join(root.path, edition, PackManifest.fileName)).readAsStringSync(), text);
      return base64.encode((await keys.extractPublicKey()).bytes);
    }

    PackFolder on(_LeanDisk disk) => PackFolder(root, assets: disk, appBuild: 1, publicKeys: const []);
    // 시험의 팩은 몇 KB라 보통의 여유(4 MB)를 셈에서 뺀다
    PackFolder lean(PackAssets disk, String key) => PackFolder(root, assets: disk, appBuild: 1, publicKeys: [key], spareBytes: 0);

    test('읽지 못하는 옛 스키마의 판을 지우고 한 번 더 복사해 시작한다', () async {
      install('2026-10-01', packSchemaVersion - 1);
      final disk = _LeanDisk(assets, root: root, old: '2026-10-01');
      final pack = await on(disk).select();
      expect(pack.edition, '2026-11-02');
      expect(disk.failures, 1);
      expect(names(), ['2026-11-02']);
    });

    test('옛 판을 지워도 모자라면 한 번만 더 해 보고 그 오류를 알린다', () async {
      install('2026-10-01', packSchemaVersion - 1);
      final disk = _LeanDisk(assets, root: root, old: null);
      await expectLater(on(disk).select(), throwsA(isA<FileSystemException>().having((e) => e.osError?.errorCode, 'errorCode', 28)));
      expect(disk.failures, 2);
      expect(names(), isEmpty);
    });

    test('같은 스키마의 업데이트: 쓸 수 없는 옛 판(서명 없음)은 지우고 새 판으로 연다', () async {
      install('2026-10-01', packSchemaVersion);
      final disk = _LeanDisk(assets, root: root, old: '2026-10-01');
      final pack = await on(disk).select();
      expect(pack.edition, '2026-11-02');
      expect(disk.failures, 1);
      expect(names(), ['2026-11-02']);
    });

    test('같은 스키마의 업데이트: 쓸 수 있는 옛 판을 지워 자리가 나면 지우고 새 판으로 연다', () async {
      final key = await installSigned('2026-10-01');
      final disk = _LeanDisk(assets, root: root, old: '2026-10-01');
      final pack = await lean(disk, key).select();
      expect(pack.edition, '2026-11-02');
      expect(names(), ['2026-11-02']);
    });

    test('자리가 빠듯하면(여유 4 MB가 안 나면) 쓸 수 있는 옛 판을 지우지 않고 그 판으로 연다', () async {
      final key = await installSigned('2026-10-01');
      final disk = _LeanDisk(assets, root: root, old: '2026-10-01');
      final pack = await PackFolder(root, assets: disk, appBuild: 1, publicKeys: [key]).select();
      expect((pack.edition, disk.failures), ('2026-10-01', 1));
      expect(names(), ['2026-10-01']);
    });

    test('작은 파일이 많은 새 판은 크기의 합이 아니라 파일마다 차지하는 칸으로 센다', () async {
      final key = await installSigned('2026-10-01');
      // 글리프 40개를 더해도 크기의 합은 40바이트 늘 뿐이지만 디스크에서는 칸 40개다
      final many = MemoryAssets({
        ...assets.files,
        for (var i = 0; i < 40; i++) 'glyph-$i.pbf': Uint8List.fromList([i]),
      }, edition: '2026-11-02');
      // 옛 판에는 표에 없는 1000바이트가 더 있어 크기의 합만 보면 새 판이 들어간다
      File(p.join(root.path, '2026-10-01', 'extra')).writeAsBytesSync(Uint8List(1000));
      final disk = _LeanDisk(many, root: root, old: '2026-10-01');
      expect((await lean(disk, key).select()).edition, '2026-10-01');
      expect(names(), ['2026-10-01']);
    });

    test('쓸 수 있는 옛 판을 지워도 모자라면 지우지 않고 옛 판으로 연다. 공간이 생기면 새 판이다', () async {
      final key = await installSigned('2026-10-01');
      // 새 판이 옛 판보다 크다
      final bigger = MemoryAssets({...assets.files, assets.files.keys.last: Uint8List.fromList([...assets.files.values.last, ...List.filled(5000, 0)])}, edition: '2026-11-02');
      final disk = _LeanDisk(bigger, root: root, old: null);
      final pack = await PackFolder(root, assets: disk, appBuild: 1, publicKeys: [key]).select();
      expect(pack.edition, '2026-10-01');
      expect(disk.failures, 1);
      expect(names(), ['2026-10-01']);
      expect((await PackFolder(root, assets: bigger, appBuild: 1, publicKeys: [key]).select()).edition, '2026-11-02');
    });

    /// 폴더 안의 파일을 지울 수 없게 한다.
    void lock(String edition) {
      final path = p.join(root.path, edition);
      Process.runSync('chmod', ['500', path]);
      addTearDown(() => Process.runSync('chmod', ['700', path]));
    }

    test('쓸 수 없는 옛 판 하나를 지우지 못해도 나머지를 지워 새 판으로 연다', testOn: 'posix', () async {
      install('2026-09-01', packSchemaVersion - 1);
      install('2026-10-01', packSchemaVersion - 1);
      lock('2026-09-01');
      final disk = _LeanDisk(assets, root: root, old: '2026-10-01');
      expect((await on(disk).select()).edition, '2026-11-02');
      expect(names(), ['2026-09-01', '2026-11-02']);
    });

    test('쓸 수 있는 옛 판을 지우지 못하면 오류로 막지 않고 그 판으로 연다', testOn: 'posix', () async {
      final key = await installSigned('2026-10-01');
      lock('2026-10-01');
      final disk = _LeanDisk(assets, root: root, old: '2026-10-01');
      expect((await lean(disk, key).select()).edition, '2026-10-01');
      expect(disk.failures, 2, reason: '지우지 못한 뒤에도 한 번 더 복사해 본다');
      expect(names(), ['2026-10-01']);
    });

    test('오래된 판을 지우지 못하면 더 새 옛 판은 지우지 않고 그 판으로 연다', testOn: 'posix', () async {
      final keys = [await installSigned('2026-10-01.9'), await installSigned('2026-10-01.10')];
      lock('2026-10-01.9');
      final disk = _LeanDisk(assets, root: root, old: '2026-10-01.9');
      final pack = await PackFolder(root, assets: disk, appBuild: 1, publicKeys: keys, spareBytes: 0).select();
      expect(pack.edition, '2026-10-01.10');
      expect(names(), ['2026-10-01.10', '2026-10-01.9']);
    });

    test('앱에 든 판보다 새 판은 자리를 만들려고 지우지 않는다', () async {
      install('2027-01-01', packSchemaVersion);
      final disk = _LeanDisk(assets, root: root, old: null);
      await expectLater(on(disk).select(bundledOnly: true), throwsA(isA<FileSystemException>()));
      expect(names(), ['2027-01-01']);
    });

    test('공간 부족이 아닌 오류에는 옛 스키마의 판도 지우지 않는다', () async {
      install('2026-10-01', packSchemaVersion - 1);
      final disk = _LeanDisk(assets, root: root, old: null, code: 13);
      await expectLater(on(disk).select(), throwsA(isA<FileSystemException>()));
      expect(disk.failures, 1);
      expect(names(), ['2026-10-01']);
    });

    test('앱에 든 판만 쓰는 길에서도 옛 판을 지워 자리를 만든다. 공간이 넉넉하면 다른 판을 건드리지 않는다', () async {
      install('2026-10-01', packSchemaVersion);
      expect((await folder().select(bundledOnly: true)).edition, '2026-11-02');
      expect(names(), ['2026-10-01', '2026-11-02']);
      Directory(p.join(root.path, '2026-11-02')).deleteSync(recursive: true);
      for (final schema in [packSchemaVersion - 1, packSchemaVersion]) {
        install('2026-10-01', schema);
        final disk = _LeanDisk(assets, root: root, old: '2026-10-01');
        expect((await on(disk).select(bundledOnly: true)).edition, '2026-11-02');
        expect(disk.failures, 1);
        expect(names(), ['2026-11-02']);
        Directory(p.join(root.path, '2026-11-02')).deleteSync(recursive: true);
      }
    });
  });
}

/// 옛 판([old])의 폴더가 있는 동안 복사가 [code] 오류로 실패하는 디스크. [old]가 null이면 늘 실패한다.
final class _LeanDisk implements PackAssets {
  _LeanDisk(this.inner, {required this.root, required this.old, this.code = 28});

  final PackAssets inner;
  final Directory root;
  final String? old;
  final int code;
  int failures = 0;

  @override
  Future<Uint8List> fileBytes(String name) async {
    if (old case final folder? when !Directory(p.join(root.path, folder)).existsSync()) return inner.fileBytes(name);
    failures++;
    throw FileSystemException('writeFrom failed', 'pack', OSError('write', code));
  }

  @override
  Future<String> manifestText() => inner.manifestText();

  @override
  Future<String?> signatureText() => inner.signatureText();
}

/// 마지막 파일에서 저장 공간이 바닥난다(ENOSPC). [blockWrite]이면 읽기는 되고 쓰기가 실패하게 그 이름의 폴더를 먼저 만든다.
/// 그때 임시 폴더에 든 파일 수를 센다.
final class _FullDisk implements PackAssets {
  _FullDisk(this.inner, {required this.root, required this.last, this.blockWrite = false});

  final PackAssets inner;
  final Directory root;
  final String last;
  final bool blockWrite;
  int written = 0;

  @override
  Future<Uint8List> fileBytes(String name) async {
    if (name != last) return inner.fileBytes(name);
    final temp = root.listSync().whereType<Directory>().single;
    written = temp.listSync().length;
    if (!blockWrite) throw const FileSystemException('writeFrom failed', 'pack', OSError('No space left on device', 28));
    Directory(p.join(temp.path, name)).createSync();
    return inner.fileBytes(name);
  }

  @override
  Future<String> manifestText() => inner.manifestText();

  @override
  Future<String?> signatureText() => inner.signatureText();
}
