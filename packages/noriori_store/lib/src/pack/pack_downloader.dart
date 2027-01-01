import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:noriori_core/noriori_core.dart';
import 'package:path/path.dart' as p;

import 'pack_contract.g.dart';
import 'pack_manifest.dart';
import 'pack_signature.dart';
import 'pack_unzip.dart';

/// 데이터 내려받기(P1)의 기본 자리: GitHub Releases의 가장 새 릴리스 (ARCHITECTURE §4.5).
/// 앱 빌드에서 `--dart-define=PACK_SOURCE=...`로 바꾼다.
const defaultPackSource = 'https://github.com/1window2/noriori/releases/latest/download/manifest.json';

/// 매니페스트와 서명의 크기 상한. 이보다 크면 받지 않는다.
const manifestByteLimit = 64 * 1024;
const signatureByteLimit = 1024;

/// 내려받은 판 가운데 가장 높은 판을 적는 파일 (`support/pack_seen.json`). 이보다 낮은 판은 받지 않는다.
const packSeenFile = 'pack_seen.json';

/// 이 시간 동안 응답도 조각도 오지 않으면 끊긴 연결로 보고 실패한다. 연결만 되고 말이 없는 망(로그인 화면이 있는 와이파이, 끊긴
/// 이동통신)에서 확인·받기가 끝없이 기다리지 않게 한다.
const packIdleLimit = Duration(seconds: 30);

/// 남은 공간은 묶음 상한([packArchiveLimit])과 풀린 크기에 이만큼을 더 남겨야 받는다.
const _spareBytes = 64 * 1024 * 1024;

/// 받기를 그만둘 까닭.
enum PackRefusal {
  /// 서명이 없거나, 확인할 공개 키가 없거나, 맞지 않는다.
  signature,

  /// 매니페스트의 꼴이 맞지 않다.
  format,

  /// 전에 본 판보다 낮은 판이다.
  downgrade,
}

/// 확인 결과 (ARCHITECTURE §4.5).
sealed class PackCheck {
  const PackCheck();
}

/// 지금 쓰는 판이 가장 새 판이다.
final class PackUpToDate extends PackCheck {
  const PackUpToDate(this.edition);

  /// 받을 곳의 판.
  final String edition;
}

/// 받을 수 있는 새 판.
final class PackAvailable extends PackCheck {
  const PackAvailable({required this.manifest, required this.manifestText, required this.signature, required this.source});

  final PackManifest manifest;

  /// 서명한 바이트 그대로의 글. 받은 뒤 그대로 적는다.
  final String manifestText;
  final String signature;

  /// 매니페스트를 받은 주소. 파일은 이 주소 옆에 있다.
  final Uri source;

  String get edition => manifest.edition;

  int get totalBytes => manifest.files.values.fold(0, (sum, file) => sum + file.size);
}

/// 그 판은 이 앱보다 새 앱을 요구한다(스키마 또는 `min_app_build`).
final class PackNeedsAppUpdate extends PackCheck {
  const PackNeedsAppUpdate(this.edition);

  final String edition;
}

final class PackRefused extends PackCheck {
  const PackRefused(this.reason, [this.detail = '']);

  final PackRefusal reason;
  final String detail;
}

/// 받을 곳에 매니페스트가 없다(HTTP 404). 아직 공개한 릴리스가 없다는 뜻이고 네트워크 장애가 아니다.
/// 지금 판을 그대로 쓴다. 서명 파일만 없는 것은 이것이 아니라 [PackRefusal.signature] 거부다.
final class PackNoRelease extends PackCheck {
  const PackNoRelease();
}

/// 받을 곳에 닿지 못했다(네트워크, 크기 상한, 허용하지 않는 주소).
final class PackCheckFailed extends PackCheck {
  const PackCheckFailed(this.reason);

  final String reason;
}

/// 내려받기 결과.
sealed class PackDownload {
  const PackDownload();
}

/// 새 판을 `datasets/<판>/`에 깔았다. 다음 세션(「지금 적용」 또는 다음 시작)에 고른다.
final class PackInstalled extends PackDownload {
  const PackInstalled(this.edition);

  final String edition;
}

/// 남은 공간이 모자라 시작하지 않았다.
final class PackNoSpace extends PackDownload {
  const PackNoSpace({required this.needed, required this.available});

  final int needed;
  final int available;
}

/// 사용자가 취소했다. 받던 것은 지웠다.
final class PackCancelled extends PackDownload {
  const PackCancelled();
}

/// 받다가 실패했다(네트워크, 크기·해시 불일치). 받던 것은 지웠다. 다음에 처음부터 받는다.
final class PackDownloadFailed extends PackDownload {
  const PackDownloadFailed(this.reason);

  final String reason;
}

/// 주소 하나를 받아 바이트 흐름을 준다. 200이 아니면 예외다. 시험은 이것을 바꿔 끼운다.
typedef PackFetch = Future<Stream<List<int>>> Function(Uri url);

/// 받을 곳에서 허용하지 않는 주소, 크기 상한 초과 등.
final class PackFetchException implements Exception {
  const PackFetchException(this.message, {this.statusCode});

  final String message;

  /// HTTP 상태. 응답을 받지 못했으면 null.
  final int? statusCode;

  @override
  String toString() => 'PackFetchException: $message';
}

/// `dart:io`의 [HttpClient]로 받는다. HTTPS만, 허용한 호스트만, 리다이렉트는 [maxRedirects]번까지 직접 따라간다.
final class HttpPackFetcher {
  HttpPackFetcher({required this.allowedHosts, HttpClient? client, this.replyLimit = packIdleLimit})
      : _client = (client ?? HttpClient())
          ..connectionTimeout = const Duration(seconds: 20)
          ..idleTimeout = const Duration(seconds: 20);

  /// 받을 곳의 호스트와 GitHub 릴리스 파일이 실제로 있는 호스트.
  static Set<String> hostsFor(Uri source) => {'github.com', 'objects.githubusercontent.com', 'release-assets.githubusercontent.com', source.host};

  static const maxRedirects = 5;

  final Set<String> allowedHosts;
  final HttpClient _client;

  /// 응답 머리말을 기다리는 시간. [HttpClient.connectionTimeout]과 [HttpClient.idleTimeout]은 이 기다림을 보지 않는다.
  final Duration replyLimit;

  Future<Stream<List<int>>> open(Uri url) async {
    var at = url;
    for (var hop = 0; hop <= maxRedirects; hop++) {
      checkPackUrl(at, allowedHosts);
      final request = await _client.getUrl(at);
      request.followRedirects = false;
      final response = await request.close().timeout(replyLimit, onTimeout: () {
        const silent = PackFetchException('응답이 없다');
        request.abort(silent);
        throw silent;
      });
      if (response.isRedirect) {
        final location = response.headers.value(HttpHeaders.locationHeader);
        await response.drain<void>().timeout(replyLimit);
        if (location == null) throw const PackFetchException('리다이렉트에 주소가 없다');
        at = at.resolve(location);
        continue;
      }
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>().timeout(replyLimit);
        throw PackFetchException('HTTP ${response.statusCode}', statusCode: response.statusCode);
      }
      return response;
    }
    throw const PackFetchException('리다이렉트가 너무 많다');
  }

  void close() => _client.close(force: true);
}

/// 받아도 되는 주소인가: HTTPS이고 허용한 호스트다. 아니면 [PackFetchException].
void checkPackUrl(Uri url, Set<String> allowedHosts) {
  if (url.scheme != 'https') throw PackFetchException('HTTPS가 아니다: ${url.scheme}');
  if (!allowedHosts.contains(url.host)) throw PackFetchException('허용하지 않는 호스트: ${url.host}');
}

/// 데이터 팩 내려받기 (ARCHITECTURE §4.5, P1). 사용자가 누를 때만 받는다.
///
/// 확인: 매니페스트와 서명을 받아 서명 → 꼴 → 본 최고 판(낮은 판 거부, 디스크에 쓰지 않음) → 스키마·최소 앱 빌드 → 본 최고 판 기록
/// → 지금 판과 비교. 받기: 남은 공간 확인 → 릴리스의 묶음 `noriori-pack-<판>.zip`을 `datasets/.tmp-<판>/`에 흘려 받기(크기 상한)
/// → 매니페스트의 파일만 흘려 풀며 크기·해시 확인([PackUnzip]) → 묶음 지우기 → 매니페스트와 서명을 마지막에 쓰고 이름 바꾸기. 지금 쓰는 판 폴더는 건드리지 않는다. 중단되면 임시 폴더를 지우고 다음에 처음부터 받는다.
/// 화면 시험은 이 클래스를 이어받아 확인·받기 결과를 바꿔 끼운다.
class PackDownloader {
  PackDownloader({
    required this.support,
    required this.datasets,
    required this.fetch,
    required this.appBuild,
    this.source = defaultPackSource,
    this.supportedSchema = packSchemaVersion,
    this.publicKeys = manifestPublicKeys,
    this.freeBytes,
    this.idleLimit = packIdleLimit,
    this.warn,
  });

  final Directory support;
  final Directory datasets;
  final PackFetch fetch;
  final int appBuild;
  final String source;
  final int supportedSchema;
  final List<String> publicKeys;

  /// 남은 공간(바이트). 모르면 null이고 공간을 보지 않고 받는다.
  final Future<int?> Function()? freeBytes;

  /// 조각 사이를 기다리는 시간([packIdleLimit]).
  final Duration idleLimit;

  /// 확인과 받기를 막지 않는 실패를 알린다. 앱이 로그를 준다.
  final void Function(String what, Object error)? warn;

  bool _aborted = false;

  /// 받는 중의 취소. 응답을 기다리는 쪽을 깨운다.
  Completer<void>? _abort;

  /// 받고 있는 묶음의 조각들.
  StreamIterator<List<int>>? _chunks;

  File get _seen => File(p.join(support.path, packSeenFile));

  /// 전에 본 가장 높은 판. 없거나 읽을 수 없으면 null.
  String? highestSeen() {
    try {
      final json = jsonDecode(_seen.readAsStringSync());
      return json is Map<String, Object?> && json['highest_seen'] is String ? json['highest_seen']! as String : null;
    } on Object {
      return null;
    }
  }

  /// 임시 파일에 쓰고 이름을 바꾼다. 도중에 죽어도 옛 값이나 새 값 하나만 남는다.
  ///
  /// 적지 못해도(공간 부족, 권한) 확인은 이어진다: 서명이 맞은 새 판을 이 기록 하나 때문에 못 받게 하지 않는다. 다음 확인이 다시 적는다.
  void _writeSeen(String edition) {
    final temp = File('${_seen.path}.tmp');
    try {
      support.createSync(recursive: true);
      temp.writeAsStringSync(jsonEncode({'highest_seen': edition}), flush: true);
      temp.renameSync(_seen.path);
    } on FileSystemException catch (error) {
      warn?.call('본 최고 판 기록 실패', error);
      try {
        if (temp.existsSync()) temp.deleteSync();
      } on FileSystemException {
        // 남은 임시 파일은 다음 쓰기가 덮는다
      }
    }
  }

  Future<PackCheck> check({required String currentEdition}) async {
    final Uri url;
    final Uint8List manifestBytes;
    String? signature;
    try {
      url = Uri.parse(source);
      try {
        manifestBytes = await _read(url, manifestByteLimit);
      } on PackFetchException catch (e) {
        // 릴리스가 없거나(사전 공개판만 있음) 매니페스트를 올리지 않았다. 닿기는 했으니 네트워크 실패가 아니다
        if (e.statusCode == HttpStatus.notFound) return const PackNoRelease();
        rethrow;
      }
      try {
        signature = utf8.decode(await _read(url.replace(path: '${url.path}.sig'), signatureByteLimit));
      } on PackFetchException catch (e) {
        // 서명 파일이 없는 릴리스는 거부한다. 닿지 못한 것(네트워크)은 실패다
        if (e.statusCode != HttpStatus.notFound) rethrow;
        signature = null;
      } on FormatException {
        signature = null;
      }
    } on Object catch (e) {
      return PackCheckFailed('$e');
    }
    if (signature == null || publicKeys.isEmpty) return const PackRefused(PackRefusal.signature, '서명이 없다');
    if (!await manifestSignatureValid(manifestBytes, signature, keys: publicKeys)) {
      return const PackRefused(PackRefusal.signature, '서명이 맞지 않다');
    }
    final String text;
    final PackManifest manifest;
    try {
      text = utf8.decode(manifestBytes);
      manifest = PackManifest.parse(text);
      if (PackManifest.required.any((name) => !manifest.files.containsKey(name))) {
        throw const FormatException('필수 파일이 빠졌다');
      }
    } on Object catch (e) {
      return PackRefused(PackRefusal.format, '$e');
    }
    final seen = highestSeen();
    if (seen != null && compareEditions(manifest.edition, seen) < 0) {
      return PackRefused(PackRefusal.downgrade, '${manifest.edition} < $seen');
    }
    void remember() {
      if (seen == null || compareEditions(manifest.edition, seen) > 0) _writeSeen(manifest.edition);
    }

    if (manifest.schemaVersion > supportedSchema || manifest.minAppBuild > appBuild) {
      remember();
      return PackNeedsAppUpdate(manifest.edition);
    }
    if (manifest.schemaVersion < supportedSchema) return PackUpToDate(manifest.edition);
    remember();
    if (compareEditions(manifest.edition, currentEdition) <= 0) return PackUpToDate(manifest.edition);
    return PackAvailable(manifest: manifest, manifestText: text, signature: signature, source: url);
  }

  /// 받는 중이면 멈춘다. [download]가 임시 폴더를 지우고 [PackCancelled]를 준다.
  void abort() {
    _aborted = true;
    _chunks?.cancel();
    final abort = _abort;
    if (abort != null && !abort.isCompleted) abort.complete();
  }

  /// [onProgress]는 (받은 바이트, 전체 바이트)이고 전체는 풀린 크기 합([PackAvailable.totalBytes])이다. 묶음을 받는 동안은
  /// 묶음 크기를 알면 그 비율로, 모르면 받은 묶음 바이트로 전체보다 작게 알리고, 다 받으면 (전체, 전체)를 한 번 알린 뒤 풀며 확인한다.
  Future<PackDownload> download(PackAvailable offer, {void Function(int received, int total)? onProgress}) async {
    _aborted = false;
    final abort = _abort = Completer<void>();
    final total = offer.totalBytes;
    final archiveLimit = packArchiveLimit(total);
    // 묶음과 풀린 파일이 함께 있는 때가 가장 크다
    final needed = archiveLimit + total + _spareBytes;
    final free = await freeBytes?.call();
    if (free != null && free < needed) return PackNoSpace(needed: needed, available: free);
    final archiveName = packArchiveName(offer.edition);
    if (offer.manifest.files.containsKey(archiveName)) return PackDownloadFailed('$archiveName: 매니페스트의 파일 이름과 겹친다');
    datasets.createSync(recursive: true);
    final temp = Directory(p.join(datasets.path, '.tmp-${offer.edition}'));
    final target = Directory(p.join(datasets.path, offer.edition));
    try {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
      temp.createSync();
      final archive = File(p.join(temp.path, archiveName));
      final failure = await _fetchTo(
        offer.source.resolve(archiveName),
        archive,
        archiveLimit,
        abort: abort.future,
        onBytes: (received, length) {
          final shown = length > 0 ? (received / length * total).floor() : received;
          onProgress?.call(shown < total ? shown : (total > 0 ? total - 1 : 0), total);
        },
      );
      if (_aborted) return _drop(temp, const PackCancelled());
      if (failure != null) return _drop(temp, PackDownloadFailed('$archiveName: $failure'));
      onProgress?.call(total, total);
      final unpacked = await PackUnzip(archive, temp, offer.manifest.files, aborted: () => _aborted).run();
      if (_aborted) return _drop(temp, const PackCancelled());
      if (unpacked != null) return _drop(temp, PackDownloadFailed(unpacked));
      archive.deleteSync();
      File(p.join(temp.path, PackManifest.fileName)).writeAsStringSync(offer.manifestText, flush: true);
      File(p.join(temp.path, '${PackManifest.fileName}.sig')).writeAsStringSync(offer.signature, flush: true);
      // 같은 판의 폴더가 있으면 앞서 받다 만 것이 아니라 받아 둔 판이다. 지금 쓰는 판은 새 판보다 낮아 여기에 오지 않는다
      if (target.existsSync()) target.deleteSync(recursive: true);
      temp.renameSync(target.path);
      return PackInstalled(offer.edition);
    } on Object catch (e) {
      return _drop(temp, _aborted ? const PackCancelled() : PackDownloadFailed('$e'));
    } finally {
      _abort = null;
    }
  }

  PackDownload _drop(Directory temp, PackDownload result) {
    try {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    } on FileSystemException {
      // 다음 시작의 고르기가 임시 폴더를 지운다
    }
    return result;
  }

  /// 한 주소를 [file]에 흘려 쓴다. [limit]을 넘으면 그 자리에서 멈춘다. 맞으면 null, 아니면 까닭이다.
  /// [onBytes]는 받은 바이트와 응답이 알린 길이(모르면 -1)다.
  Future<String?> _fetchTo(
    Uri url,
    File file,
    int limit, {
    required Future<void> abort,
    required void Function(int received, int length) onBytes,
  }) async {
    final opening = fetch(url);
    final stream = await Future.any<Stream<List<int>>?>([opening, abort.then((_) => null)]);
    if (stream == null) {
      // 응답을 기다리다 취소했다. 늦게 온 응답은 읽지 않고 버린다
      unawaited(opening.then<void>((late) => late.listen(null).cancel(), onError: (Object _) {}));
      return '취소';
    }
    final length = stream is HttpClientResponse ? stream.contentLength : -1;
    if (length > limit) {
      await stream.listen(null).cancel();
      return '크기 상한($limit) 초과';
    }
    // 듣기 전의 StreamIterator.cancel은 응답을 놓아 주지 않는다. 파일을 여는 사이에 실패하거나 취소하면 여기서 버린다
    final RandomAccessFile out;
    try {
      out = await file.open(mode: FileMode.writeOnly);
    } on Object {
      await stream.listen(null).cancel();
      rethrow;
    }
    if (_aborted) {
      await stream.listen(null).cancel();
      await out.close();
      return '취소';
    }
    final chunks = _chunks = StreamIterator(stream.timeout(idleLimit));
    var size = 0;
    try {
      // 취소하면 [abort]가 흐름을 끊고 moveNext가 false를 준다
      while (!_aborted && await chunks.moveNext()) {
        size += chunks.current.length;
        if (size > limit) {
          return '크기 상한($limit) 초과';
        }
        await out.writeFrom(chunks.current);
        onBytes(size, length);
      }
    } on Object catch (e) {
      return '$e';
    } finally {
      _chunks = null;
      await chunks.cancel();
      await out.close();
    }
    if (_aborted) return '취소';
    if (length >= 0 && size != length) return '크기가 응답 길이와 다르다 ($size ≠ $length)';
    return null;
  }

  /// 크기 상한까지만 읽는다. 넘으면 [PackFetchException].
  Future<Uint8List> _read(Uri url, int limit) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in (await fetch(url)).timeout(idleLimit)) {
      builder.add(chunk);
      if (builder.length > limit) throw PackFetchException('크기 상한($limit) 초과: $url');
    }
    return builder.takeBytes();
  }
}
