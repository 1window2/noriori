import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/file_share.dart';

/// OS 공유 시트로 넘기는 파일이 캐시에 쌓이지 않는다
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory cache;

  setUp(() {
    cache = Directory.systemTemp.createTempSync('share-cache');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    const sheet = MethodChannel('dev.fluttercommunity.plus/share');
    messenger
      ..setMockMethodCallHandler(paths, (_) async => cache.path)
      ..setMockMethodCallHandler(sheet, (_) async => 'done');
    addTearDown(() {
      messenger
        ..setMockMethodCallHandler(paths, null)
        ..setMockMethodCallHandler(sheet, null);
      cache.deleteSync(recursive: true);
    });
  });

  test('다음 공유는 앞서 공유한 사본을 지운다. 원본을 그대로 넘길 때도 자리를 먼저 낸다', () async {
    const share = OsFileShare();
    List<String> kept() => [
          if (Directory('${cache.path}/export') case final folder when folder.existsSync())
            for (final file in folder.listSync()) file.uri.pathSegments.last,
        ];
    await share.share('a.csv', Uint8List(8));
    expect(kept(), ['a.csv']);
    await share.share('b.csv', Uint8List(8));
    expect(kept(), ['b.csv']);
    final original = File('${cache.path}/user.sqlite')..writeAsBytesSync([1]);
    await share.shareFiles([original]);
    expect(kept(), isEmpty);
    expect(original.existsSync(), isTrue);
  });
}
