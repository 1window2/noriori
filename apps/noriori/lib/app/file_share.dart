import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// 파일을 다른 앱으로 넘긴다. 시험에서 바꿔 끼운다.
abstract interface class FileShare {
  Future<void> share(String name, Uint8List bytes);
}

/// OS 공유 시트. 백업 폴더가 없어도 저장, 메일, 드라이브로 보낼 수 있다.
final class OsFileShare implements FileShare {
  const OsFileShare();

  @override
  Future<void> share(String name, Uint8List bytes) async {
    final root = await getTemporaryDirectory();
    final folder = Directory('${root.path}/export');
    // 앞서 공유한 파일(기록 CSV·백업)을 캐시에 쌓아 두지 않는다. 받는 앱이 늦게 읽을 수 있어 이번 것은 다음 공유 때 지운다
    if (folder.existsSync()) await folder.delete(recursive: true);
    await folder.create(recursive: true);
    final file = File('${folder.path}/$name');
    await file.writeAsBytes(bytes, flush: true);
    await SharePlus.instance.share(ShareParams(files: [XFile(file.path)]));
  }
}

final fileShareProvider = Provider<FileShare>((ref) => const OsFileShare());
