import 'dart:io';
import 'dart:typed_data';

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
