import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/features/data/controller/backup_controller.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart' show userSchemaVersion;

import 'real_pack_rig.dart';

// 백업이 도는 사이에 폴더를 바꾸거나 기록을 합치면, 앞 백업의 결과로 끝내지 않고 새로 한 번 더 돈다.

const _channel = MethodChannel('app.noriori/backup_folder');

/// 폴더 둘의 파일과, 부름 하나를 붙잡아 두는 문.
final class _Folders {
  final files = <String, Map<String, Uint8List>>{'A': {}, 'B': {}};
  String current = 'A';

  /// 이 이름의 부름 하나를 [release]까지 붙잡는다.
  String? hold;
  final _held = Completer<void>();
  final _reached = Completer<void>();

  Future<void> get reached => _reached.future;
  void release() => _held.complete();

  Future<Object?> answer(MethodCall call) async {
    final folder = files[current]!;
    final args = (call.arguments as Map<Object?, Object?>?) ?? const {};
    final value = switch (call.method) {
      'status' => {'name': current, 'granted': true},
      'pick' => {'name': current = 'B', 'insideApp': false},
      'names' => folder.keys.toList(),
      'read' => folder[args['name']],
      'write' => () {
          folder[args['name']! as String] = args['bytes']! as Uint8List;
        }(),
      'delete' => () {
          folder.remove(args['name']);
        }(),
      _ => null,
    };
    if (call.method == hold) {
      hold = null;
      _reached.complete();
      await _held.future;
    }
    return value;
  }
}

Trip _trip(String id, int at) => Trip(tripId: TripId(id), title: id, createdAt: at, updatedAt: at, deviceId: 'd');

void main() {
  late RealPack rig;
  late _Folders folders;
  late ProviderContainer container;

  setUp(() async {
    if (noPack != null) return;
    TestWidgetsFlutterBinding.ensureInitialized();
    folders = _Folders();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, folders.answer);
    rig = await RealPack.open();
    container = rig.container();
    container.listen(backupControllerProvider, (_, _) {});
    // 첫 자동 백업이 끝난 뒤에 시작한다
    while (container.read(backupControllerProvider).folder == null || container.read(backupControllerProvider).running) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    await container.read(backupControllerProvider.notifier).run();
    await rig.session.records.apply(Change(before: const [], after: [_trip('mine', RealPack.now - 5000)]));
  });

  tearDown(() async {
    if (noPack != null) return;
    container.dispose();
    await rig.close();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, null);
  });

  test('앞 폴더에 쓰는 도중에 새 폴더를 고르면 새 폴더에도 백업한다', () async {
    final backup = container.read(backupControllerProvider.notifier);
    folders.hold = 'write';
    unawaited(backup.run());
    await folders.reached;
    final picking = backup.pick();
    await pumpEventQueue();
    folders.release();
    await picking;
    final state = container.read(backupControllerProvider);
    expect(state.folder!.name, 'B');
    expect(state.failed, isFalse);
    expect(folders.files['B'], isNotEmpty);
  }, skip: noPack);

  test('백업이 도는 도중에 합치면 합친 기록으로 다시 백업하고 「복원 필요」를 지운다', () async {
    final backup = container.read(backupControllerProvider.notifier);
    const name = '${BackupHeader.namePrefix}1000.json';
    folders.files['A']![name] = utf8.encode(BackupFile(
      header: BackupHeader(userVersion: userSchemaVersion, edition: rig.session.pack.edition, appBuild: 13, exportedAt: 1000),
      contents: BackupContents(trips: [_trip('theirs', RealPack.now - 4000)], rides: const [], visits: const []),
    ).encode());
    folders.hold = 'names';
    unawaited(backup.run());
    await folders.reached;
    final merging = backup.commit((await backup.offer(name))!);
    while (await rig.session.records.trip(const TripId('theirs')) == null) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    await pumpEventQueue();
    folders.release();
    expect(await merging, isA<RestoreMerged>());
    expect(container.read(backupControllerProvider).needsMerge, isEmpty);
  }, skip: noPack);
}
