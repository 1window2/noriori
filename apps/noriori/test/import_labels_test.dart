import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/features/data/controller/import_controller.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

// 가져온 기록의 이름표와 못 맞춘 행의 왕복을 실제 판으로 본다 (9회차 4차 점검 R4B-12·R4B-03).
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
  test('가져온 기록의 노선 이름표는 그날 이름이고, 못 맞춘 행은 내보내면 파일의 글 그대로 같은 ID로 돌아온다', skip: _skip, () async {
    final dir = Directory.systemTemp.createTempSync('import-labels');
    Network? loaded;
    final outcome = await ColdStart(
      paths: StorePaths(dir),
      assets: _FileAssets(),
      appBuild: 1,
      supportedPackSchema: supportedPackSchema,
      connect: openDirect,
      interpreter: (db) async {
        loaded = Network(await NetworkReader(db).read());
        return RideInterpreter(loaded!);
      },
      now: () => 1000,
    ).run();
    final session = (outcome as StartReady).session;
    addTearDown(() async {
      await session.close();
      dir.deleteSync(recursive: true);
    });
    final network = loaded!;
    final reader = PackReader(session.db, languages: PackReader.japaneseFirst);
    final book = await reader.nameBook();
    final exporter = CsvExporter(network, await reader.exportNames());
    final matcher = CsvMatcher(network, await reader.importNames());

    // 이름이 바뀐 노선 가운데, 옛 이름이던 날의 본선 끝에서 끝까지가 호환판 한 행으로 나가고 다시 맞춰지는 첫 노선
    const day = '1960-06-01';
    String? csv, renamed;
    for (final lineId in book.lineRows.keys.toList()..sort()) {
      if (book.on(day).lines[lineId] == book.lines[lineId]) continue;
      final mains = network.routesOfLine(lineId).where((r) => network.routes[r]!.role == 'main');
      if (mains.isEmpty) continue;
      final shown = network.stops(mains.first).where((s) => network.isShown(s.node)).toList();
      if (shown.length < 2) continue;
      final ride = Ride(
        rideId: const RideId('seed'),
        legs: [
          RideLeg(seq: 0, lineId: LineId(lineId), routeId: RouteId(mains.first), fromNode: NodeId(shown.first.node), toNode: NodeId(shown.last.node), lineLabel: '', fromLabel: '', toLabel: ''),
        ],
        datasetVersion: session.pack.edition,
        createdAt: 1,
        updatedAt: 1,
        deviceId: 'd',
        dateInput: day,
      );
      final text = decodeCsvBytes(compatBytes(exporter.compat([ride])).bytes);
      final rows = parseNoritsubushiCsv(text).rides;
      if (rows.length != 1 || rows.single.dateInput != day) continue;
      final plan = planImport(parseNoritsubushiCsv(text), matcher, const {}, idOf: uuidV5);
      if (plan.rows.single.result case RowMatched(lineId: final matched) when matched == lineId) {
        csv = text;
        renamed = lineId;
        break;
      }
    }
    expect(renamed, isNotNull, reason: '이름이 바뀐 노선이 판에 있다');
    // 판에 없는 노선의 행을 하나 붙인다
    final file = '${csv!.trimRight()}\n謎鉄道,謎線 (支線),赤,青,12.3,2020-03-04\n';

    Future<ImportPlan> plan(String text) async => planImport(
          parseNoritsubushiCsv(text),
          matcher,
          {for (final ride in await session.records.allRides()) ride.rideId.value: ride.deletedAt != null},
          idOf: uuidV5,
        );
    final first = await plan(file);
    expect(first.rows.last.result, isA<RowMissed>());
    final container = ProviderContainer(
      overrides: [
        sessionProvider.overrideWithValue(session),
        networkProvider.overrideWithValue(network),
        nameBookProvider.overrideWithValue(book),
        packReaderProvider.overrideWithValue(reader),
        nowProvider.overrideWithValue(() => 2000),
        importControllerProvider.overrideWith(() => _Fixed(ImportReady('a.csv', first))),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(importControllerProvider, (_, _) {});
    await container.read(importControllerProvider.notifier).confirm(restoreDeleted: false);
    expect(container.read(importControllerProvider), isA<ImportDone>());
    sub.close();

    final rides = await session.records.allRides();
    expect(rides, hasLength(2));
    final matched = rides.firstWhere((ride) => ride.legs.first.lineId.value == renamed);
    expect(matched.legs.first.lineLabel, book.on(day).lines[renamed], reason: '직접 저장한 기록과 같이 그날의 노선 이름이다');
    expect(matched.legs.first.lineLabel, isNot(book.lines[renamed]));

    final missed = rides.firstWhere((ride) => ride.legs.first.lineId.value == unmatchedRef);
    expect((missed.legs.single.lineLabel, missed.legs.single.fromLabel, missed.legs.single.toLabel), ('謎線 (支線)', '赤', '青'));
    final out = decodeCsvBytes(compatBytes(exporter.compat(rides)).bytes);
    expect(out, isNot(contains(unmatchedRef)));
    final back = parseNoritsubushiCsv(out).rides.firstWhere((row) => row.line == '謎線 (支線)');
    expect((back.company, back.from, back.to, back.meters, back.dateInput), ('謎鉄道', '赤', '青', 12300, '2020-03-04'));
    final again = await plan(out);
    final same = again.rows.firstWhere((row) => row.row.line == '謎線 (支線)');
    expect((same.rideId, same.state), (missed.rideId, ImportState.existing), reason: '다시 가져와도 같은 기록이다');
  });
}
