import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/features/settings/controller/pack_update_controller.dart';
import 'package:noriori_store/noriori_store.dart';

/// 닫히면 받지 못하는 받는 길. 실제 HttpPackFetcher처럼 닫힌 뒤 열면 「Client is closed」다
final class _ClosableFetch {
  bool closed = false;
  int opened = 0;

  Future<Stream<List<int>>> open(Uri url) async {
    if (closed) throw StateError('Client is closed');
    opened++;
    return Stream.value(const [1]);
  }

  void close() => closed = true;
}

/// 확인·받기 모두 한 틀 넘게 기다린 뒤 받는 길을 연다(실기기에서 네트워크가 걸리는 동안 autoDispose가 끼어들던 자리)
final class _SlowDownloader extends PackDownloader {
  _SlowDownloader(Directory root, _ClosableFetch fetch)
      : super(support: root, datasets: root, fetch: fetch.open, appBuild: 1);

  static const _wait = Duration(milliseconds: 30);

  @override
  Future<PackCheck> check({required String currentEdition}) async {
    await Future<void>.delayed(_wait);
    await (await fetch(Uri.parse('https://example.test/manifest.json'))).drain<void>();
    return _offer();
  }

  @override
  Future<PackDownload> download(PackAvailable offer, {void Function(int received, int total)? onProgress}) async {
    await Future<void>.delayed(_wait);
    await (await fetch(Uri.parse('https://example.test/pack.zip'))).drain<void>();
    await Future<void>.delayed(_wait);
    onProgress?.call(offer.totalBytes, offer.totalBytes);
    return PackInstalled(offer.manifest.edition);
  }
}

PackAvailable _offer() => PackAvailable(
      manifest: const PackManifest(
        edition: '2027-01-01',
        schemaVersion: packSchemaVersion,
        files: {'master.sqlite': PackFile(sha256: '', size: 1024)},
      ),
      manifestText: '{}',
      signature: 'sig',
      source: Uri.parse('https://example.test/manifest.json'),
    );

// 설정 → 데이터 버전에서 「Bad state: Client is closed」(13회차 실기기 P0).
// ref.read로 꺼낸 autoDispose 내려받기가 기다리는 사이 버려져 HttpClient가 닫혔다. 일이 끝날 때까지 쥐고, 끝나면 닫는다
void main() {
  late Directory root;
  late _ClosableFetch fetch;
  late ProviderContainer container;

  setUp(() {
    root = Directory.systemTemp.createTempSync('pack-lifetime');
    fetch = _ClosableFetch();
    container = ProviderContainer(
      overrides: [
        editionProvider.overrideWithValue('2026-11-02'),
        waitingPackProvider.overrideWith((ref) async => null),
        // 실제 공급자처럼 autoDispose로 만들고 버릴 때 닫는다
        packDownloaderProvider.overrideWith((ref) {
          ref.onDispose(fetch.close);
          return _SlowDownloader(root, fetch);
        }),
      ],
    );
    addTearDown(() {
      container.dispose();
      root.deleteSync(recursive: true);
    });
  });

  test('확인과 받기 내내 받는 길이 열려 있고, 끝나면 닫힌다', () async {
    final keep = container.listen(packUpdateControllerProvider, (_, _) {});
    addTearDown(keep.close);
    final controller = container.read(packUpdateControllerProvider.notifier);

    await controller.check();
    expect(container.read(packUpdateControllerProvider), isA<PackOffer>());
    // 확인이 끝나면 놓아 둔 내려받기가 버려지며 닫힌다(새는 연결 없음)
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(fetch.closed, isTrue);

    // 받기는 새 내려받기를 만들어 쓴다
    fetch.closed = false;
    await controller.download();
    final step = container.read(packUpdateControllerProvider);
    expect(step, isA<PackReady>(), reason: step is PackStopped ? step.detail : '$step');
    expect((step as PackReady).edition, '2027-01-01');
    expect(fetch.opened, 2);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(fetch.closed, isTrue);
  });

  test('받아 둔 판이 있으면 다시 열어도 「지금 적용」이고, 확인해도 같은 판을 다시 받지 않는다', () async {
    ProviderContainer reopened(String? waiting) {
      final container = ProviderContainer(overrides: [
        editionProvider.overrideWithValue('2026-11-02'),
        packDownloaderProvider.overrideWith((ref) => _SlowDownloader(root, _ClosableFetch())),
        waitingPackProvider.overrideWith((ref) async => waiting),
      ]);
      addTearDown(container.dispose);
      addTearDown(container.listen(packUpdateControllerProvider, (_, _) {}).close);
      return container;
    }

    final kept = reopened('2027-01-01');
    await pumpEventQueue();
    expect((kept.read(packUpdateControllerProvider) as PackReady).edition, '2027-01-01');
    await kept.read(packUpdateControllerProvider.notifier).check();
    expect((kept.read(packUpdateControllerProvider) as PackReady).edition, '2027-01-01');

    // 받아 둔 것이 새로 나온 판보다 낮으면 새 판을 권한다
    final older = reopened('2026-12-01');
    await older.read(packUpdateControllerProvider.notifier).check();
    expect(older.read(packUpdateControllerProvider), isA<PackOffer>());

    final none = reopened(null);
    await pumpEventQueue();
    expect(none.read(packUpdateControllerProvider), isA<PackIdle>());
  });

  test('확인하는 사이 화면을 나가면 상태를 쓰지 않는다', () async {
    final left = ProviderContainer(overrides: [
      editionProvider.overrideWithValue('2026-11-02'),
      packDownloaderProvider.overrideWith((ref) => _SlowDownloader(root, _ClosableFetch())),
      waitingPackProvider.overrideWith((ref) async => null),
    ]);
    left.listen(packUpdateControllerProvider, (_, _) {});
    final checking = left.read(packUpdateControllerProvider.notifier).check();
    left.dispose();
    await expectLater(checking, completes);
  });
}
