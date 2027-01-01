import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:path/path.dart' as p;

import '../db/connection.dart';
import 'pack_contract.g.dart';
import 'pack_manifest.dart';
import 'pack_signature.dart';

/// 앱에 든 팩. 앱이 번들에서 읽어 주므로 store는 Flutter를 모른다.
abstract interface class PackAssets {
  Future<String> manifestText();

  /// 매니페스트 서명(`manifest.json.sig`). 서명하지 않은 개발판에는 없다.
  Future<String?> signatureText();
  Future<Uint8List> fileBytes(String name);
}

/// 저장 공간이 모자라다는 운영체제 오류 번호인가: ENOSPC, iOS의 EDQUOT, Android의 EDQUOT.
bool isNoSpaceCode(int? code) => const {28, 69, 122}.contains(code);

/// 쓸 수 있는 팩이 하나도 없다. 앱 자산까지 깨진 경우다.
final class PackUnavailable implements Exception {
  const PackUnavailable(this.reason);

  final String reason;

  @override
  String toString() => 'PackUnavailable: $reason';
}

/// 고른 판. 폴더는 불변이다.
final class InstalledPack {
  const InstalledPack(this.directory, this.manifest);

  final Directory directory;
  final PackManifest manifest;

  String get edition => manifest.edition;

  String file(String name) => p.join(directory.path, name);

  PackDatabases get databases =>
      PackDatabases(master: file('master.sqlite'), names: file('names.sqlite'));

  String get railTiles => file('rail.pmtiles');

  /// N02에 없는 선로. ODbL이라 파일을 나눈다. 없으면 그 구간은 그리지 않는다.
  String? get osmRailTiles => _optional('rail-osm.pmtiles');

  /// 일본 윤곽과 도도부현 경계. 없으면 온라인 배경만 쓴다.
  String? get baseTiles => _optional('base.pmtiles');

  /// 라틴 글리프 주소 틀. 없으면 온라인 글리프를 쓴다.
  String? get glyphs => File(file('glyph-0-255.pbf')).existsSync() ? file('glyph-{range}.pbf') : null;

  /// 판에 없어도 되는 파일. 있을 때만 경로를 준다.
  String? _optional(String name) {
    final path = file(name);
    return File(path).existsSync() ? path : null;
  }
}

/// 폴더 [root]에 받아 두고 아직 쓰지 않은 판: 지금 판([current])보다 높고, 이 앱이 읽을 수 있고, 서명과 파일이 온전한 것 가운데 가장 높은 판.
/// 다음 시작이 고를 판과 같은 검사를 본다. 없으면 null이다. 아무것도 지우거나 고치지 않는다.
Future<String?> waitingEdition(
  Directory root, {
  required String current,
  required int appBuild,
  int supportedSchema = packSchemaVersion,
  List<String> publicKeys = manifestPublicKeys,
}) async {
  if (publicKeys.isEmpty || !root.existsSync()) return null;
  final found = <InstalledPack>[];
  for (final dir in root.listSync().whereType<Directory>()) {
    if (p.basename(dir.path).startsWith(PackFolder._tempPrefix)) continue;
    try {
      final pack = PackFolder._read(dir);
      if (pack.manifest.schemaVersion == supportedSchema && pack.manifest.minAppBuild <= appBuild && compareEditions(pack.edition, current) > 0) found.add(pack);
    } on Object {
      continue;
    }
  }
  found.sort((a, b) => compareEditions(b.edition, a.edition));
  for (final pack in found) {
    if (p.basename(pack.directory.path) != pack.edition) continue;
    try {
      if (PackFolder._isIntact(pack) && await PackFolder._signed(pack, publicKeys)) return pack.edition;
    } on FileSystemException {
      continue;
    }
  }
  return null;
}

/// `datasets/` 폴더. 활성 판을 저장하지 않고 시작할 때마다 폴더에서 고른다 (ARCHITECTURE §3.6).
final class PackFolder {
  PackFolder(
    this.root, {
    required this.assets,
    required this.appBuild,
    this.supportedSchema = packSchemaVersion,
    this.publicKeys = manifestPublicKeys,
    this.spareBytes = copySpareBytes,
    Set<String> stuck = const {},
  }) : _stuck = {...stuck};

  static const _tempPrefix = '.tmp-';
  static const _sqliteHeader = 'SQLite format 3';
  static const _tilesHeader = 'PMTiles';

  /// 내용이 깨진 것으로 드러난 판에 두는 표시 파일([verify]).
  static const brokenMark = '.broken';

  final Directory root;
  final PackAssets assets;

  /// 지금 앱의 빌드 번호. 매니페스트의 `min_app_build`가 이보다 높은 팩은 고르지 않는다.
  final int appBuild;
  final int supportedSchema;

  /// 매니페스트 서명을 확인하는 공개 키. 시험은 자기 키를 넣는다.
  final List<String> publicKeys;

  /// 옛 판을 지우고 새 판을 복사하기 전에 자리 셈에 더 얹는 여유. 시험은 작은 팩이라 바꿔 넣는다.
  final int spareBytes;

  /// [spareBytes]의 보통 값. 폴더와 파일 정보, 그사이 다른 앱이 쓰는 자리의 몫이다.
  static const copySpareBytes = 4 * 1024 * 1024;

  /// 버렸는데 지우지 못한 판의 폴더. 고를 때 없는 것으로 친다.
  final Set<String> _stuck;

  /// 지우지 못해 남은 판. 같은 시작 안에서 새로 만드는 [PackFolder]에 넘긴다.
  Set<String> get stuck => _stuck;

  /// 1~3단계. 깨진 판은 지우고 다시 고른다.
  ///
  /// [bundledOnly]면 폴더의 다른 판을 고르지 않고 앱에 든 판만 쓴다: 내려받은 판을 거듭 읽지 못할 때의 마지막 길이다. 앱에 든 판의 폴더는 언제든 다시 만들 수
  /// 있으므로, 읽지 못하면 새로 복사한다. 다른 판은 복사할 공간이 모자랄 때만, 앱에 든 판보다 오래된 것만 지운다([_copyMakingRoom]).
  Future<InstalledPack> select({bool bundledOnly = false}) async {
    root.createSync(recursive: true);
    _clearTemp();
    final bundledText = await assets.manifestText();
    final bundled = PackManifest.parse(bundledText);
    if (bundled.schemaVersion != supportedSchema) {
      throw PackUnavailable('앱 자산의 스키마가 ${bundled.schemaVersion}이다');
    }
    if (bundled.minAppBuild > appBuild) {
      throw PackUnavailable('앱 자산의 팩이 앱 빌드 ${bundled.minAppBuild} 이상을 요구한다');
    }
    final bundledSignature = await assets.signatureText();
    if (bundledOnly) {
      try {
        final kept = _read(Directory(p.join(root.path, bundled.edition)));
        if (!_stuck.contains(kept.directory.path) && kept.manifest.sameFiles(bundled) && await _folderTrusted(kept, bundled: bundled, assetSigned: bundledSignature != null) && _isIntact(kept)) return kept;
      } on Object {
        // 없거나 읽지 못했다. 아래에서 새로 복사한다
      }
      return _copyMakingRoom(bundled, text: bundledText, signature: bundledSignature, bundledOnly: true);
    }
    // 판 이름이 같은데 내용(파일 해시)이 다른 폴더 판은 앱이 올라오며 팩이 바뀐 것이다. 앱 자산이 이기게 지운다.
    // 그대로 두면 새 앱이 옛 내용의 팩을 계속 쓴다(9회차 점검 A22)
    for (final pack in _installed()) {
      if (pack.edition == bundled.edition && !pack.manifest.sameFiles(bundled)) _discard(pack.directory);
    }
    // 폴더의 깨진 판을 하나씩 지워 나간다. 마지막에는 자산을 새로 복사한다.
    final attempts = _folders().length + 2;
    for (var attempt = 0; attempt < attempts; attempt++) {
      final installed = _installed();
      final choice = choosePack(
        assets: bundled.candidate(fromAssets: true),
        folders: installed.map((pack) => pack.manifest.candidate(fromAssets: false)),
        supportedSchema: supportedSchema,
        appBuild: appBuild,
      );
      final pack = choice.fromAssets
          ? await _copyMakingRoom(bundled, text: bundledText, signature: bundledSignature)
          : installed.firstWhere((pack) => pack.edition == choice.edition);
      if ((choice.fromAssets || await _folderTrusted(pack, bundled: bundled, assetSigned: bundledSignature != null)) && _isIntact(pack)) return pack;
      _discard(pack.directory);
    }
    throw const PackUnavailable('앱 자산의 팩이 깨졌다');
  }

  /// 읽다가 깨진 것이 드러난 판을 버린다. 크기와 헤더만으로는 알 수 없다.
  void discard(InstalledPack pack) => _discard(pack.directory);

  /// 지우지 못하면(권한, 잡고 있는 파일) 표시를 두고 이번 시작에서는 없는 판으로 친다. 지우지 못한 판 하나가 다음 판으로 여는 길까지 막지 않는다.
  void _discard(Directory folder) {
    try {
      folder.deleteSync(recursive: true);
    } on FileSystemException {
      _stuck.add(folder.path);
      try {
        File(p.join(folder.path, brokenMark)).writeAsStringSync('', flush: true);
      } on FileSystemException {
        // 표시도 두지 못했다. 다음 시작이 다시 읽어 보고 다시 버린다
      }
    }
  }

  /// 첫 화면이 뜬 뒤에 부른다. 모든 파일을 매니페스트의 해시와 견주어, 가운데가 깨진 판이면 [brokenMark]를 두고 false를 준다. 여는 중인
  /// 파일은 지우지 않는다: 다음 고르기가 표시를 보고 그 판을 버린다. 읽지 못한 것(권한, 파일 손잡이 부족)은 깨진 근거가 아니라 true다.
  Future<bool> verify(InstalledPack pack) async {
    final path = pack.directory.path;
    final expected = {for (final MapEntry(:key, :value) in pack.manifest.files.entries) key: value.sha256};
    if (await Isolate.run(() => _contentIntact(path, expected))) return true;
    try {
      File(pack.file(brokenMark)).writeAsStringSync('', flush: true);
    } on FileSystemException {
      // 표시를 두지 못했다. 다음 시작이 다시 견준다
    }
    return false;
  }

  /// 고르다가 예외가 난 뒤 한 번 부른다: 임시 폴더(`.tmp-`)를 뺀 모든 판을 지운다. 다음 고르기는 앱 자산을 새로 복사한다
  /// (ARCHITECTURE §3.6 S9). 기록 파일은 건드리지 않는다.
  void discardAll() {
    if (!root.existsSync()) return;
    for (final folder in _folders()) {
      _discard(folder);
    }
  }

  /// 6단계. 화면이 뜬 뒤에 지운다.
  void deleteOthers(InstalledPack keep) {
    for (final folder in _folders()) {
      if (folder.path != keep.directory.path) folder.deleteSync(recursive: true);
    }
  }

  // 폴더 목록 순서는 파일 시스템마다 다르다. 이름순으로 고정해 어느 기기에서나 같은 순서로 본다
  Iterable<Directory> _entries() =>
      root.listSync().whereType<Directory>().toList()..sort((a, b) => a.path.compareTo(b.path));

  List<Directory> _folders() => [
        for (final dir in _entries())
          if (!p.basename(dir.path).startsWith(_tempPrefix) && !_stuck.contains(dir.path)) dir,
      ];

  void _clearTemp() {
    for (final dir in _entries()) {
      if (p.basename(dir.path).startsWith(_tempPrefix)) dir.deleteSync(recursive: true);
    }
  }

  /// 폴더의 판을 읽는다. 바이트로 읽고 따로 푼다: `readAsStringSync`는 UTF-8이 아닌 바이트도 [FileSystemException]으로 알려, 깨진 판이 잠깐 읽지 못한 판으로 보인다.
  static InstalledPack _read(Directory dir) =>
      InstalledPack(dir, PackManifest.parse(utf8.decode(File(p.join(dir.path, PackManifest.fileName)).readAsBytesSync())));

  /// 매니페스트가 없거나 풀 수 없는 폴더(깨진 글자, JSON이 아닌 글, 모자란 칸)는 팩이 아니므로 지운다. 있는데 읽지 못한 것(권한, 파일 손잡이 부족)은
  /// 지우지 않고 오류를 그대로 낸다.
  List<InstalledPack> _installed() {
    final packs = <InstalledPack>[];
    for (final dir in _folders()) {
      try {
        packs.add(_read(dir));
      } on Object catch (error) {
        if (error is FileSystemException && error is! PathNotFoundException) rethrow;
        _discard(dir);
      }
    }
    return packs;
  }

  /// 폴더의 판을 고를 때마다 다시 본다: 폴더 이름이 판 이름과 같고, 서명이 맞아야 한다.
  ///
  /// 앱 자산에 서명이 없고(CI가 만드는 IPA·개발판) 폴더의 판 이름과 파일 목록·해시가 앱 자산과 모두 같을 때만
  /// 서명 없는 사본을 쓴다. 앱 자산에 서명이 있거나 그 밖의 내려받은 판은 맞는 서명이 예외 없이 있어야 한다:
  /// 서명 파일이 없거나 확인할 공개 키가 없으면 쓰지 않는다 (ARCHITECTURE §4.5, P1)
  Future<bool> _folderTrusted(InstalledPack pack, {required PackManifest bundled, required bool assetSigned}) async {
    if (p.basename(pack.directory.path) != pack.edition) return false;
    final signature = File(pack.file('${PackManifest.fileName}.sig'));
    final bundledCopy = !assetSigned && pack.edition == bundled.edition && pack.manifest.sameFiles(bundled);
    if (!signature.existsSync()) return bundledCopy;
    if (publicKeys.isEmpty) return false;
    return _signed(pack, publicKeys);
  }

  /// 그 판의 매니페스트에 [keys] 가운데 하나로 맞는 서명이 있는가.
  static Future<bool> _signed(InstalledPack pack, List<String> keys) async {
    final signature = File(pack.file('${PackManifest.fileName}.sig'));
    if (!signature.existsSync()) return false;
    return manifestSignatureValid(
      File(pack.file(PackManifest.fileName)).readAsBytesSync(),
      // 서명은 base64 한 줄이다. 깨진 바이트는 글자로 바뀌어 맞지 않는 서명이 된다
      latin1.decode(signature.readAsBytesSync()),
      keys: keys,
    );
  }

  /// [_copyFromAssets]와 같되, 공간이 모자라 실패하면 폴더의 옛 판에서 자리를 만든다. 옛 판은 시작에 성공한 뒤에야 지우므로([deleteOthers]) 그대로 두면 다시 시도해도
  /// 같은 자리에서 막힌다 (ARCHITECTURE §3.6).
  ///
  /// 1. 쓸 수 없는 판을 지우고 다시 복사한다: 스키마가 달라 읽지 못하는 판, 앱에 든 판보다 오래됐는데 믿을 수 없거나 깨진 판.
  /// 2. 그래도 모자라면 쓸 수 있는 옛 판을 본다. 지워서 생길 자리가 넉넉하면 지우고 새 판을 복사하고, 모자라면 지우지 않고 그 판으로 연다: 새 판을 못 넣는다고 앱을
  ///    막지 않는다. 지우지 못했을 때도 남은 온전한 판으로 연다.
  ///
  /// [bundledOnly]면 옛 판으로 열지 않으므로 오래된 판은 모두 1번이다. 앱에 든 판보다 새 판은 언제나 남긴다.
  Future<InstalledPack> _copyMakingRoom(PackManifest manifest, {required String text, required String? signature, bool bundledOnly = false}) async {
    var wrote = 0;
    (FileSystemException, StackTrace)? full;
    Future<InstalledPack?> copy() async {
      wrote = 0;
      try {
        return await _copyFromAssets(manifest, text: text, signature: signature, wrote: (bytes) => wrote += _onDisk(bytes));
      } on FileSystemException catch (error, stack) {
        if (!isNoSpaceCode(error.osError?.errorCode)) rethrow;
        full = (error, stack);
        return null;
      }
    }

    if (await copy() case final pack?) return pack;
    final useless = <InstalledPack>[], older = <InstalledPack>[];
    for (final pack in _readable()) {
      if (pack.manifest.schemaVersion != supportedSchema) {
        useless.add(pack);
      } else if (compareEditions(pack.edition, manifest.edition) < 0) {
        final opens = !bundledOnly &&
            pack.manifest.minAppBuild <= appBuild &&
            await _folderTrusted(pack, bundled: manifest, assetSigned: signature != null) &&
            _isIntact(pack);
        (opens ? older : useless).add(pack);
      }
    }
    if (useless.isNotEmpty) {
      for (final pack in useless) {
        _discard(pack.directory);
      }
      if (await copy() case final pack?) return pack;
    }
    if (older.isNotEmpty) {
      final room = older.fold(wrote, (sum, pack) => sum + _bytesOf(pack.directory));
      final needed = [
        for (final file in manifest.files.values) file.size,
        utf8.encode(text).length,
        if (signature != null) utf8.encode(signature).length,
      ].fold(spareBytes, (sum, bytes) => sum + _onDisk(bytes));
      if (room < needed) {
        return older.reduce((a, b) => compareEditions(a.edition, b.edition) < 0 ? b : a);
      }
      // 오래된 판부터 지운다. 하나라도 지우지 못하면 자리가 덜 나므로 거기서 멈춘다: 남은 판이 앱을 여는 마지막 길이다
      older.sort((a, b) => compareEditions(a.edition, b.edition));
      for (final pack in older) {
        try {
          pack.directory.deleteSync(recursive: true);
        } on FileSystemException {
          break;
        }
      }
      if (await copy() case final pack?) return pack;
      // 지우다 만 판은 파일이 빠져 있을 수 있다. 다시 읽어 서명과 파일이 모두 온전한 판만 연다
      for (final old in older.reversed) {
        try {
          final pack = _read(old.directory);
          if (await _folderTrusted(pack, bundled: manifest, assetSigned: signature != null) && _isIntact(pack)) return pack;
        } on Object {
          continue;
        }
      }
    }
    Error.throwWithStackTrace(full!.$1, full!.$2);
  }

  /// 지금 읽히는 판. 읽지 못하는 폴더는 건드리지 않고 건너뛴다: 잠깐 읽지 못한 새 판일 수 있다.
  List<InstalledPack> _readable() {
    final packs = <InstalledPack>[];
    for (final dir in _folders()) {
      try {
        packs.add(_read(dir));
      } on Object {
        continue;
      }
    }
    return packs;
  }

  static int _bytesOf(Directory folder) => folder.listSync().whereType<File>().fold(0, (sum, file) => sum + _onDisk(file.lengthSync()));

  /// 파일이 디스크에서 차지하는 크기. 파일마다 마지막 칸이 비어, 글리프처럼 작은 파일이 많은 판은 크기의 합보다 더 쓴다. 칸은 큰 쪽(16 KB)으로 본다.
  static int _onDisk(int bytes) => (bytes + _block - 1) ~/ _block * _block;
  static const _block = 16 * 1024;

  /// 임시 폴더에 복사하고 해시를 확인한 뒤 이름을 바꾼다. 파일 하나를 다 쓸 때마다 [wrote]에 그 크기를 알린다. 실패하면 임시 폴더를 바로 지우고, 앱이 도중에 죽으면 다음 시작이 지운다.
  Future<InstalledPack> _copyFromAssets(
    PackManifest manifest, {
    required String text,
    required String? signature,
    void Function(int bytes)? wrote,
  }) async {
    final target = Directory(p.join(root.path, manifest.edition));
    // 서명이 있으면 앱에 든 공개 키 가운데 하나로 맞아야 쓴다. 서명 없는 개발판은 그대로 쓴다 (tools/sign_manifest.py)
    if (signature != null && publicKeys.isNotEmpty && !await manifestSignatureValid(utf8.encode(text), signature, keys: publicKeys)) {
      throw const PackUnavailable('매니페스트 서명이 맞지 않다');
    }
    final temp = Directory(p.join(root.path, '$_tempPrefix${manifest.edition}'));
    try {
      temp.createSync();
      for (final MapEntry(key: name, value: expected) in manifest.files.entries) {
        final bytes = await assets.fileBytes(name);
        if (sha256.convert(bytes).toString() != expected.sha256) {
          throw PackUnavailable('앱 자산의 $name 해시가 다르다');
        }
        File(p.join(temp.path, name)).writeAsBytesSync(bytes, flush: true);
        wrote?.call(bytes.length);
      }
      File(p.join(temp.path, PackManifest.fileName)).writeAsStringSync(text, flush: true);
      if (signature != null) File(p.join(temp.path, '${PackManifest.fileName}.sig')).writeAsStringSync(signature, flush: true);
      if (target.existsSync()) target.deleteSync(recursive: true);
      temp.renameSync(target.path);
    } on Object {
      _dropTemp(temp);
      rethrow;
    }
    return InstalledPack(target, manifest);
  }

  /// 복사하다 실패한 임시 폴더를 지운다. 공간이 모자라 멈춘 때 반쯤 복사한 팩이 자리를 차지한 채 남지 않게 한다.
  /// 지우지 못해도 처음의 오류를 가리지 않는다: 남은 것은 다음 고르기가 지운다
  void _dropTemp(Directory temp) {
    try {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    } on FileSystemException {
      // 다음 고르기의 _clearTemp가 지운다
    }
  }

  /// 시작할 때는 해시를 다시 계산하지 않는다. 깨졌다는 표시와 크기, 헤더만 본다. 내용은 첫 화면 뒤에 [verify]가 본다.
  static bool _isIntact(InstalledPack pack) {
    if (File(pack.file(brokenMark)).existsSync()) return false;
    for (final name in PackManifest.required) {
      final expected = pack.manifest.files[name];
      final file = File(pack.file(name));
      if (expected == null || !file.existsSync()) return false;
      if (file.lengthSync() != expected.size) return false;
      final header = name.endsWith('.sqlite') ? _sqliteHeader : _tilesHeader;
      if (!_startsWith(file, header)) return false;
    }
    return true;
  }

  static bool _startsWith(File file, String header) {
    final handle = file.openSync();
    try {
      return String.fromCharCodes(handle.readSync(header.length)) == header;
    } finally {
      handle.closeSync();
    }
  }
}

/// 파일마다 해시를 견준다. 백그라운드 아이솔레이트에서 돈다. 없는 파일은 깨진 것, 읽지 못한 파일은 이번에 알 수 없는 것이다.
Future<bool> _contentIntact(String folder, Map<String, String> expected) async {
  for (final MapEntry(key: name, value: hash) in expected.entries) {
    try {
      if ((await sha256.bind(File(p.join(folder, name)).openRead()).first).toString() != hash) return false;
    } on PathNotFoundException {
      return false;
    } on FileSystemException {
      continue;
    }
  }
  return true;
}
