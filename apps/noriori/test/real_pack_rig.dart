import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:noriori/app/session_providers.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

// 실제 판으로 앱의 명령을 돌리는 시험의 준비물. 팩은 tools/sync_pack.sh로 넣는다. 시험 파일이 아니다.

/// 팩이 없으면 그 까닭. `skip:`에 준다.
final String? noPack = File('assets/pack/manifest.json').existsSync() ? null : '팩이 없다';

final class _FileAssets implements PackAssets {
  @override
  Future<String> manifestText() => File('assets/pack/manifest.json').readAsString();

  @override
  Future<String?> signatureText() async => null;

  @override
  Future<Uint8List> fileBytes(String name) => File('assets/pack/$name').readAsBytes();
}

/// 빈 폴더(또는 [dir]에 있던 `user.sqlite`)로 연 세션. 시계는 [now]다.
final class RealPack {
  RealPack._(this.dir, this.session, this.network, this.book);

  final Directory dir;
  final AppSession session;
  final Network network;
  final NameBook book;

  /// 앱과 시험이 함께 보는 시계(UTC 밀리초).
  static int now = DateTime.utc(2026, 12, 21, 3).millisecondsSinceEpoch;

  static Future<RealPack> open({Directory? dir}) async {
    final folder = dir ?? Directory.systemTemp.createTempSync('realpack');
    late Network network;
    late NameBook book;
    final outcome = await ColdStart(
      paths: StorePaths(folder),
      assets: _FileAssets(),
      appBuild: 13,
      connect: openDirect,
      interpreter: (db) async {
        network = Network(await NetworkReader(db).read());
        book = await PackReader(db).nameBook();
        return RideInterpreter(network);
      },
      now: () => now,
    ).run();
    return RealPack._(folder, (outcome as StartReady).session, network, book);
  }

  List<Override> get overrides => [
        sessionProvider.overrideWithValue(session),
        networkProvider.overrideWithValue(network),
        nameBookProvider.overrideWithValue(book),
        editionProvider.overrideWithValue(session.pack.edition),
        todayProvider.overrideWithValue('2026-12-21'),
        nowProvider.overrideWithValue(() => now),
      ];

  ProviderContainer container() => ProviderContainer(overrides: overrides);

  Future<void> close() async {
    await session.close();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  }
}
