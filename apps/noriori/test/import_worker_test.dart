import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/features/data/controller/import_worker.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

// 가져오기 계산을 작업 격리로 옮겨도 결과가 같은지 본다 (9회차 점검 A10).
// 선로망과 이름표가 격리 사이로 보내지지 않게 바뀌면 여기서 드러난다.
// 실제 판으로 돈다. 팩은 tools/sync_pack.sh로 넣는다.
final _skip = File('assets/pack/manifest.json').existsSync() ? null : '팩이 없다';

final class _FileAssets implements PackAssets {
  @override
  Future<String> manifestText() => File('assets/pack/manifest.json').readAsString();

  @override
  Future<String?> signatureText() async => null;

  @override
  Future<Uint8List> fileBytes(String name) => File('assets/pack/$name').readAsBytes();
}

/// 견줄 수 있는 꼴. 맞춘 경로와 판정을 모두 담는다.
List<Object?> _shape(ImportPlan plan) => [
      plan.broken,
      for (final row in plan.rows)
        [
          row.rideId.value,
          row.state.name,
          row.undated,
          row.row.raw,
          switch (row.result) {
            RowMatched(:final lineId, :final routeId, :final fromNode, :final toNode, :final meters, :final direction, :final asOf, :final legs, :final serviceId) => [
                lineId,
                routeId,
                fromNode,
                toNode,
                meters,
                direction,
                asOf,
                serviceId,
                for (final leg in legs) [leg.seq, leg.lineId.value, leg.routeId.value, leg.fromNode.value, leg.toNode.value, leg.direction, leg.resolveAsOf],
              ],
            RowMissed(:final reason) => reason.name,
          },
        ],
    ];

void main() {
  test('작업 격리에서 푼 글·해석한 행·맞춘 경로가 UI 격리에서 한 것과 같다', () async {
    final dir = Directory.systemTemp.createTempSync('import-worker');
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
      now: () => 1764700000000,
    ).run();
    final session = (outcome as StartReady).session;
    addTearDown(() async {
      await session.close();
      dir.deleteSync(recursive: true);
    });
    final network = loaded!;
    final reader = PackReader(session.db, languages: PackReader.japaneseFirst);
    final book = await reader.nameBook();

    // 노선 60개의 본선 첫 표시 역에서 끝 표시 역까지 탄 기록
    final rides = <Ride>[];
    for (final lineId in book.lines.keys.toList()..sort()) {
      if (rides.length == 60) break;
      final mains = network.routesOfLine(lineId).where((r) => network.routes[r]!.role == 'main');
      if (mains.isEmpty) continue;
      final shown = network.stops(mains.first).where((s) => network.isShown(s.node)).toList();
      if (shown.length < 2) continue;
      final names = await reader.nodeNames([shown.first.node, shown.last.node], lineId: lineId);
      rides.add(
        Ride(
          rideId: RideId('r${rides.length}'),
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
          dateInput: rides.length.isEven ? '2015-03-14' : null,
        ),
      );
    }
    expect(rides, hasLength(60));
    await session.records.apply(Change(before: const [], after: rides));
    final contents = await session.records.snapshot();
    final exporter = CsvExporter(network, await reader.exportNames());
    final importNames = await reader.importNames();
    final known = {for (final ride in contents.rides) ride.rideId.value: ride.deletedAt != null};

    // 노리츠부시 호환판: 풀기 → 해석 → 경로 맞추기
    final exported = compatBytes(exporter.compat(contents.rides)).bytes;
    final comment = decodeCsvBytes(exported).split('\n').first.split(',').length > 6 ? ',' : '';
    final compat = Uint8List.fromList([
      ...exported,
      // 없는 노선과 깨진 행도 같은 판정이어야 한다. 파일은 CP932라 ASCII로 적는다
      ...ascii.encode('x,no such line,a,b,1.0,2015-03-14$comment\nbroken row\n'),
    ]);
    final decoded = await decodeCsvOffMain(compat);
    expect(decoded.full, isFalse);
    expect(decoded.text, decodeCsvBytes(compat));
    final file = await parseNoritsubushiCsvOffMain(decoded.text);
    final here = parseNoritsubushiCsv(decodeCsvBytes(compat));
    expect([for (final ride in file.rides) ride.raw], [for (final ride in here.rides) ride.raw]);
    final plan = await planImportOffMain(file, network: network, names: importNames, known: known);
    final want = planImport(here, CsvMatcher(network, importNames), known, idOf: uuidV5);
    expect(_shape(plan), _shape(want));
    expect(plan.rows.where((row) => row.result is RowMatched).length, greaterThan(40));
    expect(plan.rows.where((row) => row.result is RowMissed), isNotEmpty);
    expect(plan.broken, isNotEmpty);

    // noriori 전체판
    final full = Uint8List.fromList(fullBytes(exporter.full(contents)).bytes);
    final fullText = await decodeCsvOffMain(full);
    expect(fullText.full, isTrue);
    final merged = await parseFullCsvOffMain(fullText.text, deviceId: 'd');
    expect(merged.sameAs(parseFullCsv(decodeCsvBytes(full), deviceId: 'd')), isTrue);
    expect(merged.rides, hasLength(60));

    // 거부는 같은 예외로 넘어온다. 컨트롤러가 이것으로 「이 파일은 못 읽음」과 실패를 가른다
    await expectLater(parseNoritsubushiCsvOffMain('a,b,c\n1,2,3\n'), throwsFormatException);
    await expectLater(parseFullCsvOffMain('', deviceId: 'd'), throwsFormatException);
  }, skip: _skip);
}
