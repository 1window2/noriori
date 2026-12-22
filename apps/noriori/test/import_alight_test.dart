import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/features/data/controller/deleted_controller.dart';
import 'package:noriori/features/data/controller/import_controller.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

// 실제 팩으로 본 CSV 가져오기의 중복 후보·양 끝 승하차·파일 단위 일괄 승하차 (DESIGN §10.2, §2.8 M).
final _skip = File('assets/pack/manifest.json').existsSync() ? null : '팩이 없다';

final class _FileAssets implements PackAssets {
  @override
  Future<String> manifestText() => File('assets/pack/manifest.json').readAsString();

  @override
  Future<String?> signatureText() async => null;

  @override
  Future<Uint8List> fileBytes(String name) => File('assets/pack/$name').readAsBytes();
}

final class _Fixed extends ImportController {
  _Fixed(this.step);

  final ImportStep step;

  @override
  ImportStep build() => step;
}

void main() {
  test('직접 넣은 기록과 같은 행은 중복 후보로 꺼져 있고, 승하차로 넣거나 파일 단위로 바꿀 수 있다', () async {
    final dir = Directory.systemTemp.createTempSync('import-alight');
    Network? loaded;
    var clock = DateTime.now().millisecondsSinceEpoch;
    final outcome = await ColdStart(
      paths: StorePaths(dir),
      assets: _FileAssets(),
      appBuild: 13,
      connect: openDirect,
      interpreter: (db) async {
        loaded = Network(await NetworkReader(db).read());
        return RideInterpreter(loaded!);
      },
      now: () => clock,
    ).run();
    final session = (outcome as StartReady).session;
    addTearDown(() async {
      await session.close();
      dir.deleteSync(recursive: true);
    });
    final network = loaded!;
    final reader = PackReader(session.db, languages: PackReader.japaneseFirst);
    final book = await reader.nameBook();

    // 본선 끝에서 끝까지 탄 기록 2건을 직접 넣는다
    final seeds = <Ride>[];
    for (final lineId in book.lines.keys.toList()..sort()) {
      if (seeds.length == 2) break;
      final mains = network.routesOfLine(lineId).where((r) => network.routes[r]!.role == 'main');
      if (mains.isEmpty) continue;
      final shown = network.stops(mains.first).where((s) => network.isShown(s.node)).toList();
      if (shown.length < 2) continue;
      final names = await reader.nodeNames([shown.first.node, shown.last.node], lineId: lineId);
      final ride = Ride(
        rideId: RideId('seed${seeds.length}'),
        legs: [
          RideLeg(
            seq: 0,
            lineId: LineId(lineId),
            routeId: RouteId(mains.first),
            fromNode: NodeId(shown.first.node),
            toNode: NodeId(shown.last.node),
            lineLabel: book.lines[lineId]!,
            fromLabel: names[shown.first.node] ?? shown.first.node,
            toLabel: names[shown.last.node] ?? shown.last.node,
          ),
        ],
        datasetVersion: session.pack.edition,
        createdAt: 1000,
        updatedAt: 1000,
        deviceId: 'd',
        dateInput: '2015-03-14',
      );
      final text = decodeCsvBytes(compatBytes(CsvExporter(network, await reader.exportNames()).compat([ride])).bytes);
      final plan = planImport(parseNoritsubushiCsv(text), CsvMatcher(network, await reader.importNames()), const {}, idOf: uuidV5);
      if (plan.rows.single.result is RowMatched) seeds.add(ride);
    }
    expect(seeds, hasLength(2));
    await session.records.apply(Change(before: const [], after: [seeds.first]));
    final csv = decodeCsvBytes(compatBytes(CsvExporter(network, await reader.exportNames()).compat(seeds)).bytes);
    final rides = await session.records.allRides();
    final existing = [for (final ride in rides) ?ExistingRide.of(ride, network)];
    final plan = planImport(
      parseNoritsubushiCsv(csv),
      CsvMatcher(network, await reader.importNames()),
      {for (final ride in rides) ride.rideId.value: ride.isDeleted},
      idOf: uuidV5,
      existing: existing,
    );
    // 직접 넣은 기록과 (노선, 출발, 도착, 날짜)가 같은 행은 중복 후보다
    expect(plan.rows.map((r) => r.group), [ImportGroup.duplicate, ImportGroup.fresh]);
    expect(plan.rows.first.duplicates.single.rideId, seeds.first.rideId);

    final container = ProviderContainer(
      overrides: [
        sessionProvider.overrideWithValue(session),
        networkProvider.overrideWithValue(network),
        nameBookProvider.overrideWithValue(book),
        packReaderProvider.overrideWithValue(reader),
        nowProvider.overrideWithValue(() => clock),
        importControllerProvider.overrideWith(() => _Fixed(ImportReady('a.csv', plan, existing: DuplicateIndex(network, existing)))),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(importControllerProvider, (_, _) {});
    final controller = container.read(importControllerProvider.notifier);
    controller.setAlighted(true);
    await controller.confirm();
    expect(container.read(importControllerProvider), isA<ImportDone>().having((d) => d.count, 'count', 1));
    sub.close();
    final imported = (await session.records.allRides()).where((r) => r.importSource != null).toList();
    expect(imported, hasLength(1), reason: '중복 후보는 고르지 않으면 넣지 않는다');
    expect((imported.single.fromAlighted, imported.single.toAlighted), (true, true));

    // 승하차를 끄고 넣은 다른 파일은 파일 단위로 바꾸고 되돌린다
    final other = importedRide(
      plan.rows.first,
      edition: session.pack.edition,
      now: clock,
      deviceId: 'd',
      lineLabel: '',
      fromLabel: '',
      toLabel: '',
      fileName: 'b.csv',
    );
    final gone = importedRide(
      ImportRow(row: plan.rows.first.row, result: plan.rows.first.result, rideId: const RideId('gone'), state: ImportState.fresh),
      edition: session.pack.edition,
      now: clock,
      deviceId: 'd',
      lineLabel: '',
      fromLabel: '',
      toLabel: '',
      fileName: 'b.csv',
    ).withDeletedAt(clock) as Ride;
    await session.records.apply(Change(before: const [], after: [other, gone]));
    clock += 1000;
    final commands = container.read(deletedCommandsProvider);
    final file = (await session.records.allRides()).where((r) => r.importSource == 'noritsubushi:b.csv').toList();
    final change = (await commands.filesAlight(file))!;
    expect(change.after.map((r) => r.id), [other.rideId.value], reason: '지운 기록은 바꾸지 않는다');
    final changed = (await session.records.ride(other.rideId))!;
    expect((changed.fromAlighted, changed.toAlighted), (true, true));
    expect(changed.legs.single.routeId, other.legs.single.routeId);
    expect(changed.importRaw, other.importRaw);
    expect((await session.records.ride(const RideId('gone')))!.fromAlighted, isFalse);
    expect(await commands.filesAlight([changed]), isNull, reason: '이미 승하차인 기록뿐이면 바꿀 것이 없다');
    await commands.undo(change);
    final back = (await session.records.ride(other.rideId))!;
    expect((back.fromAlighted, back.toAlighted), (false, false));
  }, skip: _skip, timeout: const Timeout(Duration(minutes: 3)));
}
