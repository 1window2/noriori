import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'support.dart';

// 데이터 내려받기 P1 (ARCHITECTURE §4.5): 서명 → 꼴 → 본 최고 판 → 스키마·최소 앱 빌드 → 묶음 받기 → 흘려 풀며 크기·해시 → 이름 바꾸기.
const _source = 'https://example.test/rel/manifest.json';

String _archiveUrl(String edition) => 'https://example.test/rel/${packArchiveName(edition)}';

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
    // 조각으로 나눠 흘린다. 큰 묶음은 큰 조각으로
    final step = body.length > 64 * 1024 ? 64 * 1024 : 7;
    return Stream.fromIterable([
      for (var at = 0; at < body.length; at += step) body.sublist(at, at + step > body.length ? body.length : at + step),
    ]);
  }

  /// 받을 곳에 판을 올린다. 릴리스처럼 매니페스트·서명은 따로, 파일은 매니페스트와 함께 `noriori-pack-<판>.zip` 하나로 묶는다.
  /// [sign]이 false면 서명 파일이 없다. [zipped]를 주면 묶음에 그 엔트리를 그대로 넣는다.
  Future<String> publish({
    String edition = '2027-01-01',
    int? minAppBuild,
    int schema = packSchemaVersion,
    Map<String, Uint8List>? content,
    bool sign = true,
    String? text,
    bool deflate = true,
    Map<String, List<int>>? zipped,
    Map<String, int> declared = const {},
  }) async {
    final pack = content ?? files;
    final manifest = text ?? manifestOf(pack, edition: edition, schema: schema, minAppBuild: minAppBuild);
    served[_source] = utf8.encode(manifest);
    if (sign) served['$_source.sig'] = utf8.encode(await testSign(utf8.encode(manifest)));
    served[_archiveUrl(edition)] = zipOf(zipped ?? {...pack, 'manifest.json': utf8.encode(manifest)}, deflate: deflate, declared: declared);
    return manifest;
  }


  PackDownloader downloader({
    int appBuild = 1,
    List<String>? keys,
    Future<int?> Function()? free,
    PackFetch? via,
    Duration idle = packIdleLimit,
    void Function(String what, Object error)? warn,
  }) =>
      PackDownloader(
        support: support,
        datasets: datasets,
        fetch: via ?? fetch,
        appBuild: appBuild,
        source: _source,
        publicKeys: keys ?? [key],
        freeBytes: free,
        idleLimit: idle,
        warn: warn,
      );

  /// 확인까지 마친 받기 제안.
  Future<(PackDownloader, PackAvailable)> offered({PackFetch? via, Duration idle = packIdleLimit}) async {
    final pack = downloader(via: via, idle: idle);
    return (pack, await pack.check(currentEdition: '2026-11-02') as PackAvailable);
  }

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

    test('본 최고 판을 적지 못해도 확인은 이어지고, 알린 뒤 임시 파일을 남기지 않는다', () async {
      // 그 이름의 폴더가 있어 이름을 바꾸지 못한다
      Directory(p.join(seen().path, 'in')).createSync(recursive: true);
      await publish(edition: '2027-01-01.2');
      final warned = <Object>[];
      final got = await downloader(warn: (_, error) => warned.add(error)).check(currentEdition: '2027-01-01');
      expect(got, isA<PackAvailable>());
      expect(warned.single, isA<FileSystemException>());
      expect(support.listSync().map((e) => p.basename(e.path)), [packSeenFile]);
      await publish(edition: '2027-03-01', minAppBuild: 9);
      expect(await downloader(appBuild: 8).check(currentEdition: '2027-01-01'), isA<PackNeedsAppUpdate>());
    });

    test('매니페스트가 404면 공개한 판이 없다는 뜻이고 실패가 아니다. 아무것도 적지 않는다', () async {
      expect(await downloader().check(currentEdition: '2026-11-02'), isA<PackNoRelease>());
      expect(seen().existsSync(), isFalse);
      // 404가 아닌 HTTP 오류는 닿지 못한 것이다
      Future<Stream<List<int>>> serverError(Uri url) async => throw const PackFetchException('HTTP 503', statusCode: 503);
      expect(await downloader(via: serverError).check(currentEdition: '2026-11-02'), isA<PackCheckFailed>());
      // 매니페스트는 있고 서명만 404면 여전히 서명 거부다
      await publish(sign: false);
      expect(await downloader().check(currentEdition: '2026-11-02'),
          isA<PackRefused>().having((r) => r.reason, 'reason', PackRefusal.signature));
    });

    test('닿지 못하거나 매니페스트가 상한보다 크면 실패다', () async {
      Future<Stream<List<int>>> offline(Uri url) async => throw const SocketException('Failed host lookup');
      expect(await downloader(via: offline).check(currentEdition: '2026-11-02'), isA<PackCheckFailed>());
      served[_source] = List.filled(manifestByteLimit + 1, 32);
      expect(await downloader().check(currentEdition: '2026-11-02'), isA<PackCheckFailed>());
      await publish();
      served['$_source.sig'] = List.filled(signatureByteLimit + 1, 65);
      expect(await downloader().check(currentEdition: '2026-11-02'), isA<PackCheckFailed>());
    });

    test('연결만 되고 말이 없는 곳은 기다리는 시간이 지나면 실패다', () async {
      final silent = StreamController<List<int>>();
      addTearDown(silent.close);
      final pack = downloader(via: (_) async => silent.stream, idle: const Duration(milliseconds: 20));
      expect(await pack.check(currentEdition: '2026-11-02').timeout(const Duration(seconds: 5)), isA<PackCheckFailed>());
      // 응답 머리말도 같다
      final client = _SilentClient();
      final fetcher = HttpPackFetcher(allowedHosts: {'example.test'}, client: client, replyLimit: const Duration(milliseconds: 20));
      final got = await downloader(via: fetcher.open).check(currentEdition: '2026-11-02').timeout(const Duration(seconds: 5));
      expect(got, isA<PackCheckFailed>().having((f) => f.reason, 'reason', contains('응답이 없다')));
      expect(client.request.aborted, isTrue);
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
    for (final deflate in [true, false]) {
      test('묶음(${deflate ? 'DEFLATE' : 'STORED'})을 받아 흘려 풀고 해시를 본 뒤 이름을 바꾼다. 고르기가 서명을 확인하고 그 판을 쓴다', () async {
        // 지금 쓰는 판
        await installPack(datasets, files, edition: '2026-11-02', signed: false);
        final current = File(p.join(datasets.path, '2026-11-02', 'master.sqlite')).readAsBytesSync();
        final manifest = await publish(deflate: deflate);
        // 릴리스 묶음에는 매니페스트가 들어 있다. 매니페스트에 없는 엔트리는 풀지 않는다
        served[_archiveUrl('2027-01-01')] = zipOf(
          {...files, 'manifest.json': utf8.encode('{"묶음 안": true}'), 'README.txt': utf8.encode('덤')},
          deflate: deflate,
        );
        final (pack, offer) = await offered();
        final progress = <int>[];
        final got = await pack.download(offer, onProgress: (received, total) {
          expect(total, offer.totalBytes);
          progress.add(received);
        });
        expect(got, isA<PackInstalled>().having((i) => i.edition, 'edition', '2027-01-01'));
        expect(folders(), ['2026-11-02', '2027-01-01']);
        expect(progress.last, offer.totalBytes);
        expect(progress.where((r) => r >= offer.totalBytes), hasLength(1), reason: '다 받기 전에는 전체에 닿지 않는다');
        final dir = p.join(datasets.path, '2027-01-01');
        expect(
          Directory(dir).listSync().map((e) => p.basename(e.path)).toList()..sort(),
          [...files.keys, 'manifest.json', 'manifest.json.sig']..sort(),
          reason: '묶음과 덤 엔트리는 남지 않는다',
        );
        expect(File(p.join(dir, 'manifest.json')).readAsStringSync(), manifest, reason: '서명한 매니페스트를 쓴다');
        expect(File(p.join(dir, 'manifest.json.sig')).existsSync(), isTrue);
        for (final MapEntry(:key, :value) in files.entries) {
          expect(sha256.convert(File(p.join(dir, key)).readAsBytesSync()), sha256.convert(value));
        }
        expect(File(p.join(datasets.path, '2026-11-02', 'master.sqlite')).readAsBytesSync(), current, reason: '지금 판은 그대로다');
        final selected = await PackFolder(datasets, assets: MemoryAssets(files, edition: '2026-11-02'), appBuild: 1, publicKeys: [key]).select();
        expect(selected.edition, '2027-01-01');
      });
    }

    test('ZIP64 꼴의 중앙 디렉터리·끝 레코드도 푼다', () async {
      await publish();
      final (pack, offer) = await offered();
      served[_archiveUrl('2027-01-01')] = zipOf(files, zip64: true);
      expect(await pack.download(offer), isA<PackInstalled>());
      for (final MapEntry(:key, :value) in files.entries) {
        expect(File(p.join(datasets.path, '2027-01-01', key)).readAsBytesSync(), value);
      }
    });

    test('남은 공간은 묶음 상한과 풀린 파일이 함께 있을 만큼 있어야 시작한다', () async {
      await publish();
      final pack = downloader(free: () async => 1000);
      final offer = await pack.check(currentEdition: '2026-11-02') as PackAvailable;
      expect(await pack.download(offer), isA<PackNoSpace>().having((n) => n.available, 'available', 1000));
      expect(folders(), isEmpty);
      final needed = packArchiveLimit(offer.totalBytes) + offer.totalBytes + 64 * 1024 * 1024;
      expect(await downloader(free: () async => needed - 1).download(offer), isA<PackNoSpace>().having((n) => n.needed, 'needed', needed));
      expect(await downloader(free: () async => needed).download(offer), isA<PackInstalled>());
    });

    test('묶음이 크기 상한을 넘으면 그 자리에서 멈추고 임시 폴더를 지운다', () async {
      await publish();
      final (pack, offer) = await offered();
      final limit = packArchiveLimit(offer.totalBytes);
      served[_archiveUrl('2027-01-01')] = zipOf({...files, 'padding.bin': Uint8List(limit)}, deflate: false);
      var most = 0;
      final got = await pack.download(offer, onProgress: (received, total) => most = received > most ? received : most);
      expect(got, isA<PackDownloadFailed>().having((f) => f.reason, 'reason', contains('상한')));
      expect(most, lessThan(offer.totalBytes), reason: '풀기에 들어가지 않는다');
      expect(folders(), isEmpty);
    });

    test('선언 크기를 속이고 더 크게 풀리는 엔트리(zip bomb)는 넘는 순간 멈추고 임시 폴더를 지운다', () async {
      await publish();
      final (pack, offer) = await offered();
      final master = files['master.sqlite']!;
      served[_archiveUrl('2027-01-01')] = zipOf(
        {...files, 'master.sqlite': [...master, ...List.filled(4 * 1024 * 1024, 0)]},
        declared: {'master.sqlite': master.length},
      );
      expect(await pack.download(offer), isA<PackDownloadFailed>().having((f) => f.reason, 'reason', contains('넘었다')));
      expect(folders(), isEmpty);
    });

    test('중앙 디렉터리가 매니페스트와 다른 크기를 적으면 풀기 전에 거부한다', () async {
      await publish();
      final (pack, offer) = await offered();
      served[_archiveUrl('2027-01-01')] = zipOf({...files, 'names.sqlite': [...files['names.sqlite']!, 1]});
      expect(await pack.download(offer), isA<PackDownloadFailed>().having((f) => f.reason, 'reason', contains('크기가 다르다')));
      expect(folders(), isEmpty);
    });

    for (final evil in ['../evil', '/evil', r'..\evil', 'sub/master.sqlite', 'C:evil']) {
      test('폴더를 벗어나는 엔트리 이름($evil, zip slip)이 있으면 묶음 전체를 거부한다', () async {
        await publish();
        final (pack, offer) = await offered();
        served[_archiveUrl('2027-01-01')] = zipOf({evil: utf8.encode('나쁜 것'), ...files});
        expect(await pack.download(offer), isA<PackDownloadFailed>().having((f) => f.reason, 'reason', contains('허용하지 않는 이름')));
        expect(folders(), isEmpty);
        expect(File(p.join(support.path, 'evil')).existsSync(), isFalse);
        expect(File(p.join(root.path, 'evil')).existsSync(), isFalse);
      });
    }

    test('엔트리 이름 검사', () {
      for (final name in ['master.sqlite', 'glyph-0-255.pbf', 'rail-osm.pmtiles']) {
        expect(unsafeEntryName(name), isFalse, reason: name);
      }
      for (final name in ['', '..', '.', '../x', 'a/../b', '/x', r'\x', r'a\b', 'C:x', 'a/', 'x\u0000y']) {
        expect(unsafeEntryName(name), isTrue, reason: name);
      }
    });

    test('매니페스트의 파일이 묶음에 하나라도 없으면 실패하고 임시 폴더를 지운다', () async {
      await publish();
      final (pack, offer) = await offered();
      served[_archiveUrl('2027-01-01')] = zipOf({...files}..remove('names.sqlite'));
      expect(await pack.download(offer), isA<PackDownloadFailed>().having((f) => f.reason, 'reason', contains('names.sqlite')));
      expect(folders(), isEmpty);
    });

    test('같은 이름의 엔트리가 두 번 있으면 거부한다', () async {
      await publish();
      final (pack, offer) = await offered();
      final once = zipOf(files);
      // 이름이 같은 엔트리를 하나 더 붙인 묶음: 중앙 디렉터리를 두 번 적는다
      final twice = _duplicate(once, 'rail.pmtiles');
      served[_archiveUrl('2027-01-01')] = twice;
      expect(await pack.download(offer), isA<PackDownloadFailed>().having((f) => f.reason, 'reason', contains('두 번')));
      expect(folders(), isEmpty);
    });

    test('해시가 다르면 실패하고 임시 폴더를 지운다', () async {
      await publish();
      final (pack, offer) = await offered();
      final broken = Uint8List.fromList(files['rail.pmtiles']!)..[9] ^= 0xff;
      served[_archiveUrl('2027-01-01')] = zipOf({...files, 'rail.pmtiles': broken});
      expect(await pack.download(offer), isA<PackDownloadFailed>().having((f) => f.reason, 'reason', contains('해시')));
      expect(folders(), isEmpty);
    });

    test('ZIP이 아니거나 잘린 묶음은 실패하고 임시 폴더를 지운다', () async {
      await publish();
      final (pack, offer) = await offered();
      served[_archiveUrl('2027-01-01')] = utf8.encode('ZIP이 아니다');
      expect(await pack.download(offer), isA<PackDownloadFailed>());
      final whole = zipOf(files);
      served[_archiveUrl('2027-01-01')] = whole.sublist(0, whole.length - 30);
      expect(await pack.download(offer), isA<PackDownloadFailed>());
      // 압축 흐름을 깨뜨린 묶음
      final bad = Uint8List.fromList(zipOf({'master.sqlite': files['master.sqlite']!}));
      for (var i = 60; i < 200; i++) {
        bad[i] = 0xff;
      }
      served[_archiveUrl('2027-01-01')] = [...bad];
      expect(await pack.download(offer), isA<PackDownloadFailed>());
      expect(folders(), isEmpty);
    });

    test('릴리스에 묶음이 없거나 받다 끊기면 실패하고 임시 폴더를 지운다', () async {
      await publish();
      final (_, offer) = await offered();
      served.remove(_archiveUrl('2027-01-01'));
      expect(await downloader().download(offer), isA<PackDownloadFailed>());
      await publish();
      final cut = downloader(via: (url) async {
        if (!url.path.endsWith('.zip')) return fetch(url);
        final body = served['$url']!;
        final cutting = StreamController<List<int>>()
          ..add(body.sublist(0, 100))
          ..addError(const SocketException('끊김'));
        unawaited(cutting.close());
        return cutting.stream;
      });
      expect(await cut.download(offer), isA<PackDownloadFailed>());
      expect(folders(), isEmpty);
    });

    test('받는 중에 취소하면 받던 것을 지우고 지금 판은 그대로다', () async {
      await installPack(datasets, files, edition: '2026-11-02', signed: false);
      await publish();
      final stalled = StreamController<List<int>>();
      addTearDown(stalled.close);
      late PackDownloader pack;
      pack = downloader(via: (url) async {
        if (!url.path.endsWith('.zip')) return fetch(url);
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

    test('응답을 기다리는 중에 취소해도 바로 멈추고, 늦게 온 응답은 버린다', () async {
      await publish();
      final reply = Completer<Stream<List<int>>>();
      final asked = Completer<void>();
      final (pack, offer) = await offered(via: (url) {
        if (!url.path.endsWith('.zip')) return fetch(url);
        asked.complete();
        return reply.future;
      });
      final running = pack.download(offer);
      await asked.future;
      pack.abort();
      expect(await running.timeout(const Duration(seconds: 5)), isA<PackCancelled>());
      expect(folders(), isEmpty);
      final dropped = Completer<void>();
      final late = StreamController<List<int>>(onCancel: dropped.complete);
      reply.complete(late.stream);
      await dropped.future.timeout(const Duration(seconds: 5));
      // 같은 내려받기로 다시 받을 수 있다
      final again = downloader();
      expect(await again.download(offer), isA<PackInstalled>());
    });

    test('받다가 말이 없어지면 기다리는 시간이 지나 실패하고 받던 것을 지운다', () async {
      await publish();
      final stalled = StreamController<List<int>>()..add([1, 2, 3]);
      addTearDown(stalled.close);
      final (pack, offer) = await offered(
        via: (url) async => url.path.endsWith('.zip') ? stalled.stream : fetch(url),
        idle: const Duration(milliseconds: 20),
      );
      expect(await pack.download(offer).timeout(const Duration(seconds: 5)), isA<PackDownloadFailed>());
      expect(folders(), isEmpty);
    });

    test('파일을 열지 못하거나 여는 사이에 취소해도 받던 응답을 놓아 준다', () async {
      await publish();
      for (final cancel in [false, true]) {
        final dropped = Completer<void>();
        final reply = StreamController<List<int>>(onCancel: dropped.complete);
        late PackDownloader pack;
        pack = downloader(via: (url) async {
          if (!url.path.endsWith('.zip')) return fetch(url);
          if (cancel) {
            Timer.run(pack.abort);
          } else {
            Directory(p.join(datasets.path, '.tmp-2027-01-01')).deleteSync(recursive: true);
          }
          return reply.stream;
        });
        final offer = await pack.check(currentEdition: '2026-11-02') as PackAvailable;
        final got = await pack.download(offer).timeout(const Duration(seconds: 5));
        expect(got, cancel ? isA<PackCancelled>() : isA<PackDownloadFailed>());
        await dropped.future.timeout(const Duration(seconds: 5));
        expect(folders(), isEmpty);
      }
    });

    test('받은 것을 쓰지 못하면 끝없이 기다리지 않고 실패한다', () async {
      await publish();
      final (pack, offer) = await offered(via: (url) async {
        if (url.path.endsWith('.zip')) Directory(p.join(datasets.path, '.tmp-2027-01-01')).deleteSync(recursive: true);
        return fetch(url);
      });
      expect(await pack.download(offer).timeout(const Duration(seconds: 5)), isA<PackDownloadFailed>());
      expect(folders(), isEmpty);
    });

    test('푸는 중에 취소하면 받던 것을 지운다', () async {
      final big = {...files, 'master.sqlite': Uint8List.fromList(List.generate(2 * 1024 * 1024, (i) => i * 7 % 251))};
      await publish(content: big);
      final (pack, offer) = await offered();
      final got = await pack.download(offer, onProgress: (received, total) {
        if (received >= total) scheduleMicrotask(pack.abort);
      });
      expect(got, isA<PackCancelled>());
      expect(folders(), isEmpty);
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

/// 연결은 되지만 응답을 주지 않는 곳.
final class _SilentClient implements HttpClient {
  final request = _SilentRequest();

  @override
  Future<HttpClientRequest> getUrl(Uri url) async => request;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

final class _SilentRequest implements HttpClientRequest {
  bool aborted = false;

  @override
  Future<HttpClientResponse> close() => Completer<HttpClientResponse>().future;

  @override
  void abort([Object? exception, StackTrace? stackTrace]) => aborted = true;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// [zip]의 엔트리 [name]의 중앙 디렉터리 레코드를 한 번 더 적은 묶음.
Uint8List _duplicate(Uint8List zip, String name) {
  final data = ByteData.sublistView(zip);
  final eocd = zip.length - 22;
  final count = data.getUint16(eocd + 10, Endian.little);
  final cdSize = data.getUint32(eocd + 12, Endian.little);
  final cdOffset = data.getUint32(eocd + 16, Endian.little);
  var at = cdOffset;
  for (var i = 0; i < count; i++) {
    final n = data.getUint16(at + 28, Endian.little);
    final m = data.getUint16(at + 30, Endian.little);
    final k = data.getUint16(at + 32, Endian.little);
    final end = at + 46 + n + m + k;
    if (utf8.decode(zip.sublist(at + 46, at + 46 + n)) == name) {
      final record = zip.sublist(at, end);
      final out = BytesBuilder()
        ..add(zip.sublist(0, cdOffset + cdSize))
        ..add(record);
      final tail = ByteData(22)
        ..setUint32(0, 0x06054b50, Endian.little)
        ..setUint16(8, count + 1, Endian.little)
        ..setUint16(10, count + 1, Endian.little)
        ..setUint32(12, cdSize + record.length, Endian.little)
        ..setUint32(16, cdOffset, Endian.little);
      out.add(tail.buffer.asUint8List());
      return out.takeBytes();
    }
    at = end;
  }
  throw ArgumentError(name);
}

extension on Directory {
  File childFile(String name) => File(p.join(path, name));
}
