import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// 파일을 다른 앱으로 넘긴다. 시험에서 바꿔 끼운다.
abstract interface class FileShare {
  Future<void> share(String name, Uint8List bytes);

  /// 이미 있는 파일을 복사하지 않고 넘긴다. 공간이 모자라 사본을 만들 수 없을 때 쓴다(시작 예외 S9).
  Future<void> shareFiles(List<File> files);
}

/// OS 공유 시트. 백업 폴더가 없어도 저장, 메일, 드라이브로 보낼 수 있다.
final class OsFileShare implements FileShare {
  const OsFileShare();

  /// 앞서 공유한 파일(기록 CSV·백업)을 비운 임시 폴더. 캐시에 쌓아 두지 않는다. 받는 앱이 늦게 읽을 수 있어 이번 것은 다음 공유 때 지운다
  Future<Directory> _emptied() async {
    final folder = Directory('${(await getTemporaryDirectory()).path}/export');
    if (folder.existsSync()) await folder.delete(recursive: true);
    return folder;
  }

  @override
  Future<void> share(String name, Uint8List bytes) async {
    final folder = await _emptied();
    await folder.create(recursive: true);
    final file = File('${folder.path}/$name');
    await file.writeAsBytes(bytes, flush: true);
    await SharePlus.instance.share(ShareParams(files: [XFile(file.path)]));
  }

  @override
  Future<void> shareFiles(List<File> files) async {
    // Android의 공유는 파일을 제 캐시에 한 번 더 복사한다. 공간이 모자랄 때 쓰는 길이라 앞서 공유한 파일부터 비워 자리를 낸다
    await _emptied();
    await SharePlus.instance.share(ShareParams(files: [for (final file in files) XFile(file.path)]));
  }
}

final fileShareProvider = Provider<FileShare>((ref) => const OsFileShare());
