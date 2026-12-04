import 'dart:convert';

import 'package:noriori_core/noriori_core.dart';

final class PackFile {
  const PackFile({required this.sha256, required this.size});

  final String sha256;
  final int size;
}

/// 팩의 `manifest.json`. 서명은 별도 파일이고 정규화 없이 이 파일 그대로 검사한다.
final class PackManifest {
  const PackManifest({
    required this.edition,
    required this.schemaVersion,
    required this.files,
    this.minAppBuild = 0,
  });

  /// 판 하나에 반드시 있어야 하는 파일. `rail-osm`은 선택이다.
  static const required = ['master.sqlite', 'names.sqlite', 'rail.pmtiles'];
  static const fileName = 'manifest.json';

  final String edition;
  final int schemaVersion;
  final Map<String, PackFile> files;

  /// 이 팩을 읽을 수 있는 가장 낮은 앱 빌드 번호. 앱 빌드가 이보다 낮으면 그 팩을 고르지 않는다(보안 점검 S04).
  final int minAppBuild;

  /// 판 이름과 파일 이름은 그대로 폴더·파일 경로가 된다. 경로를 벗어나는 글자가 없는 이름만 받는다
  static final _safeName = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$');
  static final _sha256 = RegExp(r'^[0-9a-f]{64}$');

  /// 파일 하나의 크기 상한. 이보다 큰 값을 적은 매니페스트는 팩이 아니다
  static const maxFileSize = 2 * 1024 * 1024 * 1024;

  static bool _safe(String name) => _safeName.hasMatch(name) && !name.contains('..');

  /// 꼴이 맞지 않으면 [FormatException]. 서명이 맞아도 꼴은 따로 본다(보안 점검 2026-12-03)
  factory PackManifest.parse(String text) {
    final json = jsonDecode(text) as Map<String, Object?>;
    final files = json['files'] as Map<String, Object?>;
    final edition = json['edition'] as String;
    if (!_safe(edition)) throw const FormatException('판 이름의 꼴이 맞지 않다');
    final minAppBuild = json['min_app_build'] ?? 0;
    if (minAppBuild is! int || minAppBuild < 0) throw const FormatException('최소 앱 빌드의 꼴이 맞지 않다');
    return PackManifest(
      edition: edition,
      schemaVersion: json['schema_version'] as int,
      minAppBuild: minAppBuild,
      files: {
        for (final MapEntry(:key, :value) in files.entries)
          key: _file(key, value as Map<String, Object?>),
      },
    );
  }

  static PackFile _file(String name, Map<String, Object?> value) {
    final hash = value['sha256'] as String;
    final size = value['size'] as int;
    if (!_safe(name)) throw const FormatException('파일 이름의 꼴이 맞지 않다');
    if (!_sha256.hasMatch(hash)) throw const FormatException('해시의 꼴이 맞지 않다');
    if (size < 0 || size > maxFileSize) throw const FormatException('파일 크기가 범위 밖이다');
    return PackFile(sha256: hash, size: size);
  }

  /// 파일 목록과 해시·크기가 모두 같은가.
  bool sameFiles(PackManifest other) =>
      files.length == other.files.length &&
      files.entries.every((entry) {
        final theirs = other.files[entry.key];
        return theirs != null && theirs.sha256 == entry.value.sha256 && theirs.size == entry.value.size;
      });

  /// 내용의 지문. 파일 이름 순으로 이름·해시·크기를 잇는다.
  String get content => [
        for (final name in files.keys.toList()..sort()) '$name:${files[name]!.sha256}:${files[name]!.size}',
      ].join('|');

  PackCandidate candidate({required bool fromAssets}) => PackCandidate(
        edition: edition,
        schemaVersion: schemaVersion,
        fromAssets: fromAssets,
        minAppBuild: minAppBuild,
        content: content,
      );
}
