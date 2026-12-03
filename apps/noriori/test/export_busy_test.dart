import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/features/data/controller/export_controller.dart';

// 내보내기는 끝날 때까지 다시 받지 않는다 (9회차 앱 2차 점검 B13).
void main() {
  test('내보내는 중에 또 누르면 하지 않고, 끝나면 다시 받는다', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final busy = container.read(exportBusyProvider.notifier);
    final gate = Completer<void>();
    var runs = 0;
    final first = busy.run(ExportKind.compat, () {
      runs++;
      return gate.future;
    });
    expect(container.read(exportBusyProvider), ExportKind.compat);
    // 같은 단추든 다른 단추든 받지 않는다
    expect(await busy.run(ExportKind.compat, () async => runs++), isFalse);
    expect(await busy.run(ExportKind.full, () async => runs++), isFalse);
    expect(await busy.run('backup', () async => runs++), isFalse);
    expect(runs, 1);
    gate.complete();
    expect(await first, isTrue);
    expect(container.read(exportBusyProvider), isNull);
    expect(await busy.run(ExportKind.full, () async => runs++), isTrue);
    expect(runs, 2);
  });

  test('실패해도 풀린다', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final busy = container.read(exportBusyProvider.notifier);
    await expectLater(busy.run('backup', () async => throw StateError('공유 실패')), throwsStateError);
    expect(container.read(exportBusyProvider), isNull);
    expect(await busy.run('backup', () async {}), isTrue);
  });
}
