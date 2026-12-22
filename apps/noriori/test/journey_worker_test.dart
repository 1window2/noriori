import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/features/record/controller/journey_controller.dart';
import 'package:noriori/features/record/controller/journey_worker.dart';
import 'package:noriori_store/noriori_store.dart';

import 'real_pack_rig.dart';

/// 경로 후보를 찾는 진짜 작업 isolate. 화면 시험은 이것을 null로 바꿔 두므로 여기서만 띄운다.
void main() {
  late RealPack rig;
  setUpAll(() async => rig = await RealPack.open());
  tearDownAll(() => rig.close());

  /// [isolate]가 끝나면 끝난다. 이미 끝난 isolate는 알려 주지 않으므로 살아 있을 때 불러 둔다. 끝나지 않으면 [TimeoutException]이다.
  Future<void> gone(Isolate isolate) {
    final port = ReceivePort();
    isolate.addOnExitListener(port.sendPort);
    return port.first.timeout(const Duration(seconds: 5), onTimeout: () {
      port.close();
      throw TimeoutException('isolate가 남았다');
    });
  }

  JourneyQuery query(String from, String to, [List<String> via = const []]) =>
      JourneyQuery(from: from, to: to, date: '2026-05-02', via: via, viaChange: [for (final _ in via) false]);

  test('작업 isolate의 답은 같은 함수를 바로 부른 답과 같다', skip: noPack, () async {
    final worker = await JourneyWorker.start(rig.session.pack.databases);
    addTearDown(worker.close);
    final reader = PackReader(rig.session.db);
    for (final ask in [query('n_tokyo', 'n_yokohama'), query('n_shinjuku', 'n_ueno'), query('n_tokyo', 'n_ueno', ['n_shinjuku'])]) {
      final there = await worker.ask(ask, today: '2026-12-21');
      final here = await computeChoices(rig.network, (route, carry) => reader.routeLinks(route, carryover: carry), ask, today: '2026-12-21');
      List<String> keys(ChoicesAnswer? answer) => [for (final choice in answer!.choices.all) choice.journey.pathKey];
      expect(keys(there), isNotEmpty);
      expect(keys(there), keys(here));
      expect([for (final calls in there!.calls) for (final call in calls) call.kind], [for (final calls in here!.calls) for (final call in calls) call.kind]);
    }
  });

  test('새 질의가 오면 앞 질의는 null로 끝나고, 닫으면 기다리던 질의도 끝나고 isolate가 사라진다', skip: noPack, () async {
    final worker = await JourneyWorker.start(rig.session.pack.databases);
    final stale = worker.ask(query('n_tokyo', 'n_yokohama'), today: '2026-12-21');
    final last = worker.ask(query('n_shinjuku', 'n_ueno'), today: '2026-12-21');
    expect(await stale, isNull);
    final end = gone(worker.isolate);
    worker.close();
    expect(await last, isNull);
    await end;
    expect(await worker.ask(query('n_tokyo', 'n_yokohama'), today: '2026-12-21'), isNull);
  });

  test('팩을 열 수 없으면 기다리지 않고 실패한다', () async {
    final dir = Directory.systemTemp.createTempSync('nopack');
    addTearDown(() => dir.deleteSync(recursive: true));
    final bad = PackDatabases(master: '${dir.path}/master.sqlite', names: '${dir.path}/names.sqlite');
    await expectLater(JourneyWorker.start(bad).timeout(const Duration(seconds: 10)), throwsA(isNot(isA<TimeoutException>())));
  });

  group('화면이 보는 동안만 산다', () {
    /// 띄운 isolate마다의 끝.
    late List<Future<void>> ends;
    late Completer<void> spawned;

    ProviderContainer container({PackDatabases? pack, Future<void>? hold}) {
      final rigged = ProviderContainer(overrides: [
        ...rig.overrides,
        journeyWorkerStartProvider.overrideWithValue((databases) async {
          final worker = await JourneyWorker.start(pack ?? databases);
          await hold;
          ends.add(gone(worker.isolate)..ignore());
          if (!spawned.isCompleted) spawned.complete();
          return worker;
        }),
      ]);
      addTearDown(rigged.dispose);
      return rigged;
    }

    setUp(() {
      ends = [];
      spawned = Completer();
    });

    test('준비되기 전에 화면을 떠나도 isolate가 남지 않는다', skip: noPack, () async {
      final hold = Completer<void>();
      final screen = container(hold: hold.future);
      final sub = screen.listen(journeyWorkerProvider, (_, _) {});
      await screen.pump();
      sub.close();
      await screen.pump();
      expect(ends, isEmpty, reason: '아직 띄우는 중에 떠났다');
      hold.complete();
      await spawned.future;
      await ends.single;
    });

    test('준비된 뒤에 떠나면 닫고, 다시 띄우면 앞의 것을 닫는다', skip: noPack, () async {
      final screen = container();
      final sub = screen.listen(journeyWorkerProvider, (_, _) {});
      final first = (await screen.read(journeyWorkerProvider.future))!;
      screen.invalidate(journeyWorkerProvider);
      final second = (await screen.read(journeyWorkerProvider.future))!;
      await ends[0];
      expect(second, isNot(same(first)));
      sub.close();
      await screen.pump();
      await ends[1];
    });

    test('띄우지 못하면 null이고 후보는 UI isolate에서 찾는다', skip: noPack, () async {
      final screen = container(pack: PackDatabases(master: '${rig.dir.path}/none', names: '${rig.dir.path}/none'));
      final ask = query('n_tokyo', 'n_yokohama');
      final sub = screen.listen(journeyChoicesProvider(ask), (_, _) {});
      addTearDown(sub.close);
      final answer = await screen.read(journeyChoicesProvider(ask).future).timeout(const Duration(seconds: 20));
      expect(answer!.choices.all, isNotEmpty);
      expect(await screen.read(journeyWorkerProvider.future), isNull);
    });
  });
}
