import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'support.dart';

// 데이터 내려받기 P1 (ARCHITECTURE §4.5): 서명 → 꼴 → 본 최고 판 → 스키마·최소 앱 빌드 → 받기·해시 → 이름 바꾸기.
const _source = 'https://example.test/rel/manifest.json';

void main() {
  late Directory root;
  late Directory support;
  late Directory datasets;
  late String key;
  late Map<String, List<int>> served;
  late Map<String, Uint8List> files;

  setUpAll(() async => key = await testPublicKey());

  setUp(() {
    root = Directory.systemTemp.createTempSync('download');
    addTearDown(() => root.deleteSync(recursive: true));
    support = Directory(p.join(root.path, 'app'))..createSync();
    datasets = Directory(p.join(support.path, 'datasets'));
    files = packFiles(root);
    served = {};
  });

  Future<Stream<List<int>>> fetch(Uri url) async {
    final body = served['$url'];
    if (body == null) throw const PackFetchException('HTTP 404', statusCode: 404);
    // 조각으로 나눠 흘린다
    return Stream.fromIterable([
      for (var at = 0; at < body.length; at += 7) body.sublist(at, at + 7 > body.length ? body.length : at + 7),
    ]);
  }

  /// 받을 곳에 판을 올린다. [sign]이 null이면 서명 파일이 없다.
  Future<String> publish({
    String edition = '2027-01-01',
    int? minAppBuild,
    int schema = packSchemaVersion,
    Map<String, Uint8List>? content,
    bool sign = true,
    String? text,
  }) async {
    final pack = content ?? files;
    final manifest = text ?? manifestOf(pack, edition: edition, schema: schema, minAppBuild: minAppBuild);
    served[_source] = utf8.encode(manifest);
    if (sign) served['$_source.sig'] = utf8.encode(await testSign(utf8.encode(manifest)));
    for (final MapEntry(:key, :value) in pack.entries) {
      served['https://example.test/rel/$key'] = value;
    }
    return manifest;
  }

  PackDownloader downloader({int appBuild = 1, List<String>? keys, Future<int?> Function()? free, PackFetch? via}) =>
      PackDownloader(
        support: support,
        datasets: datasets,
        fetch: via ?? fetch,
        appBuild: appBuild,
        source: _source,
        publicKeys: keys ?? [key],
        freeBytes: free,
      );

  File seen() => File(p.join(support.path, packSeenFile));

  List<String> folders() => datasets.existsSync()
      ? (datasets.listSync().map((e) => p.basename(e.path)).toList()..sort())
      : const [];

  group('확인', () {
    test('서명 파일이 없으면 거부하고 아무것도 적지 않는다', () async {
      await publish(sign: false);
      final got = await downloader().check(currentEdition: '2026-11-02');
      expect(got, isA<PackRefused>().having((r) => r.reason, 'reason', PackRefusal.signature));
      expect(seen().existsSync(), isFalse);
    });

    test('서명이 맞지 않으면 거부한다', () async {
      await publish();
      served['$_source.sig'] = utf8.encode(base64.encode(List.filled(64, 7)));
      expect(await downloader().check(currentEdition: '2026-11-02'),
          isA<PackRefused>().having((r) => r.reason, 'reason', PackRefusal.signature));
    });

    test('확인할 공개 키가 없으면 서명이 있어도 거부한다', () async {
      await publish();
      expect(await downloader(keys: const []).check(currentEdition: '2026-11-02'),
          isA<PackRefused>().having((r) => r.reason, 'reason', PackRefusal.signature));
    });

    test('서명은 맞지만 꼴이 틀린 매니페스트는 거부한다', () async {
      await publish(text: '{"edition": "../x", "schema_version": 1, "files": {}}');
      expect(await downloader().check(currentEdition: '2026-11-02'),
          isA<PackRefused>().having((r) => r.reason, 'reason', PackRefusal.format));
      await publish(text: jsonEncode({'edition': '2027-01-01', 'schema_version': packSchemaVersion, 'files': {}}));
      expect(await downloader().check(currentEdition: '2026-11-02'),
          isA<PackRefused>().having((r) => r.reason, 'reason', PackRefusal.format), reason: '필수 파일이 없다');
    });

    test('본 최고 판보다 낮은 판은 거부하고 디스크에 쓰지 않는다', () async {
      seen().writeAsStringSync(jsonEncode({'highest_seen': '2027-02-01'}));
      final before = seen().readAsStringSync();
      await publish(edition: '2027-01-01');
      expect(await downloader().check(currentEdition: '2026-11-02'),
          isA<PackRefused>().having((r) => r.reason, 'reason', PackRefusal.downgrade));
      expect(seen().readAsStringSync(), before);
      expect(support.listSync().map((e) => p.basename(e.path)), [packSeenFile], reason: '임시 파일도 남지 않는다');
      expect(folders(), isEmpty);
    });

    test('새 앱을 요구하는 판은 본 최고 판으로 적고 앱 갱신을 안내한다', () async {
      await publish(edition: '2027-03-01', minAppBuild: 9);
      expect(await downloader(appBuild: 8).check(currentEdition: '2026-11-02'), isA<PackNeedsAppUpdate>());
      expect(downloader().highestSeen(), '2027-03-01');
      await publish(edition: '2027-04-01', schema: packSchemaVersion + 1);
      expect(await downloader().check(currentEdition: '2026-11-02'), isA<PackNeedsAppUpdate>());
      expect(downloader().highestSeen(), '2027-04-01');
      // 그 뒤에는 낮은 판을 받지 않는다
      await publish(edition: '2027-03-15');
      expect(await downloader().check(currentEdition: '2026-11-02'),
          isA<PackRefused>().having((r) => r.reason, 'reason', PackRefusal.downgrade));
    });

    test('옛 스키마의 판과 지금 판 이하의 판은 최신이다', () async {
      await publish(edition: '2027-01-01', schema: packSchemaVersion - 1);
      expect(await downloader().check(currentEdition: '2026-11-02'), isA<PackUpToDate>());
      await publish(edition: '2026-11-02');
      expect(await downloader().check(currentEdition: '2026-11-02'), isA<PackUpToDate>());
      expect(downloader().highestSeen(), '2026-11-02');
    });

    test('높은 판은 받을 수 있고 본 최고 판을 올린다', () async {
      await publish(edition: '2027-01-01.2');
      final got = await downloader().check(currentEdition: '2027-01-01') as PackAvailable;
      expect(got.edition, '2027-01-01.2');
      expect(got.totalBytes, files.values.fold<int>(0, (sum, b) => sum + b.length));
      expect(jsonDecode(seen().readAsStringSync()), {'highest_seen': '2027-01-01.2'});
    });

    test('닿지 못하거나 매니페스트가 상한보다 크면 실패다', () async {
      expect(await downloader().check(currentEdition: '2026-11-02'), isA<PackCheckFailed>());
      served[_source] = List.filled(manifestByteLimit + 1, 32);
      expect(await downloader().check(currentEdition: '2026-11-02'), isA<PackCheckFailed>());
      await publish();
      served['$_source.sig'] = List.filled(signatureByteLimit + 1, 65);
      expect(await downloader().check(currentEdition: '2026-11-02'), isA<PackCheckFailed>());
    });

    test('HTTPS가 아니거나 허용하지 않은 호스트는 받지 않는다', () {
      final hosts = HttpPackFetcher.hostsFor(Uri.parse(defaultPackSource));
      expect(defaultPackSource, startsWith('https://github.com/'));
      checkPackUrl(Uri.parse('https://objects.githubusercontent.com/x'), hosts);
      expect(() => checkPackUrl(Uri.parse('http://github.com/x'), hosts), throwsA(isA<PackFetchException>()));
      expect(() => checkPackUrl(Uri.parse('https://evil.test/x'), hosts), throwsA(isA<PackFetchException>()));
      expect(HttpPackFetcher.hostsFor(Uri.parse('https://mirror.test/m.json')), contains('mirror.test'));
    });
  });

  group('받기', () {
    test('파일을 받고 해시를 본 뒤 이름을 바꾼다. 고르기가 서명을 확인하고 그 판을 쓴다', () async {
      // 지금 쓰는 판
      await installPack(datasets, files, edition: '2026-11-02', signed: false);
      final current = File(p.join(datasets.path, '2026-11-02', 'master.sqlite')).readAsBytesSync();
      await publish();
      final pack = downloader();
      final offer = await pack.check(currentEdition: '2026-11-02') as PackAvailable;
      final progress = <int>[];
      final got = await pack.download(offer, onProgress: (received, total) => progress.add(received));
      expect(got, isA<PackInstalled>().having((i) => i.edition, 'edition', '2027-01-01'));
      expect(folders(), ['2026-11-02', '2027-01-01']);
      expect(progress.last, offer.totalBytes);
      final dir = p.join(datasets.path, '2027-01-01');
      expect(File(p.join(dir, 'manifest.json')).readAsStringSync(), offer.manifestText);
      expect(File(p.join(dir, 'manifest.json.sig')).existsSync(), isTrue);
      for (final MapEntry(:key, :value) in files.entries) {
        expect(sha256.convert(File(p.join(dir, key)).readAsBytesSync()), sha256.convert(value));
      }
      expect(File(p.join(datasets.path, '2026-11-02', 'master.sqlite')).readAsBytesSync(), current, reason: '지금 판은 그대로다');
      final selected = await PackFolder(datasets, assets: MemoryAssets(files, edition: '2026-11-02'), appBuild: 1, publicKeys: [key]).select();
      expect(selected.edition, '2027-01-01');
    });

    test('남은 공간이 모자라면 시작하지 않는다', () async {
      await publish();
      final pack = downloader(free: () async => 1000);
      final offer = await pack.check(currentEdition: '2026-11-02') as PackAvailable;
      expect(await pack.download(offer), isA<PackNoSpace>().having((n) => n.available, 'available', 1000));
      expect(folders(), isEmpty);
      final roomy = downloader(free: () async => offer.totalBytes + 64 * 1024 * 1024 + offer.totalBytes);
      expect(await roomy.download(offer), isA<PackInstalled>());
    });

    test('매니페스트보다 큰 파일은 그 자리에서 멈추고 임시 폴더를 지운다', () async {
      await publish();
      final pack = downloader();
      final offer = await pack.check(currentEdition: '2026-11-02') as PackAvailable;
      served['https://example.test/rel/master.sqlite'] = [...files['master.sqlite']!, 1, 2, 3];
      expect(await pack.download(offer), isA<PackDownloadFailed>().having((f) => f.reason, 'reason', contains('크기')));
      expect(folders(), isEmpty);
    });

    test('해시가 다르면 실패하고 임시 폴더를 지운다', () async {
      await publish();
      final pack = downloader();
      final offer = await pack.check(currentEdition: '2026-11-02') as PackAvailable;
      final broken = Uint8List.fromList(files['rail.pmtiles']!)..[9] ^= 0xff;
      served['https://example.test/rel/rail.pmtiles'] = broken;
      expect(await pack.download(offer), isA<PackDownloadFailed>().having((f) => f.reason, 'reason', contains('해시')));
      expect(folders(), isEmpty);
    });

    test('받다 끊기면 실패하고 임시 폴더를 지운다', () async {
      await publish();
      final offer = await downloader().check(currentEdition: '2026-11-02') as PackAvailable;
      final broken = downloader(via: (url) async => url.path.endsWith('names.sqlite') ? throw const SocketException('끊김') : fetch(url));
      expect(await broken.download(offer), isA<PackDownloadFailed>());
      expect(folders(), isEmpty);
    });

    test('취소하면 받던 것을 지우고 지금 판은 그대로다', () async {
      await installPack(datasets, files, edition: '2026-11-02', signed: false);
      await publish();
      final stalled = StreamController<List<int>>();
      addTearDown(stalled.close);
      late PackDownloader pack;
      pack = downloader(via: (url) async {
        if (!url.path.endsWith('master.sqlite')) return fetch(url);
        stalled.add([1, 2, 3]);
        return stalled.stream;
      });
      final offer = await pack.check(currentEdition: '2026-11-02') as PackAvailable;
      final running = pack.download(offer, onProgress: (received, total) {
        if (received > 0) scheduleMicrotask(pack.abort);
      });
      expect(await running.timeout(const Duration(seconds: 5)), isA<PackCancelled>());
      expect(folders(), ['2026-11-02']);
    });

    test('같은 판의 임시 폴더가 남아 있으면 지우고 처음부터 받는다', () async {
      await publish();
      Directory(p.join(datasets.path, '.tmp-2027-01-01'))
        ..createSync(recursive: true)
        ..childFile('master.sqlite').writeAsStringSync('반쯤');
      final pack = downloader();
      final offer = await pack.check(currentEdition: '2026-11-02') as PackAvailable;
      expect(await pack.download(offer), isA<PackInstalled>());
      expect(folders(), ['2027-01-01']);
    });
  });
}

extension on Directory {
  File childFile(String name) => File(p.join(path, name));
}
