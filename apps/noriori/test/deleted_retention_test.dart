import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/data/controller/deleted_controller.dart';
import 'package:noriori/features/data/controller/import_controller.dart';
import 'package:noriori/features/data/ui/deleted_screen.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import 'real_pack_rig.dart';
import 'shown_text.dart';

// 삭제한 기록의 보존 규칙이 화면과 가져오기에서 지켜지는지 본다
// (ARCHITECTURE §3.1).
final _skip = File('assets/pack/manifest.json').existsSync() ? null : '팩이 없다';

const _day = 24 * 60 * 60 * 1000;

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

const _leg = RideLeg(
  seq: 0,
  lineId: LineId('l'),
  routeId: RouteId('r'),
  fromNode: NodeId('a'),
  toNode: NodeId('b'),
  lineLabel: '시험선',
  fromLabel: '가',
  toLabel: '나',
);

void main() {
  // 정리를 기다리는 자동 백업이 다시 하기(기본값이면 38초까지)에 묶이지 않는다
  test('삭제한 기록의 정리가 실패하면 다시 하지 않고 바로 알린다', skip: noPack, timeout: const Timeout(Duration(seconds: 20)), () async {
    final rig = await RealPack.open();
    final container = rig.container();
    addTearDown(container.dispose);
    addTearDown(rig.close);
    // 읽을 표가 없어 정리가 예외로 끝난다. 다시 하는 것은 예외뿐이다(프로그램 오류는 본디 다시 하지 않는다)
    await rig.session.db.customStatement('ALTER TABLE ride RENAME TO ride_gone');
    final watch = Stopwatch()..start();
    await expectLater(container.read(retentionProvider.future), throwsA(anything));
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
  });

  setUp(() {
    LocaleSettings.setLocaleSync(AppLocale.ko);
    addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
  });

  for (final locale in AppLocale.values) {
    testWidgets('삭제한 기록 화면은 되살릴 수 있는 기간을 알린다 (좁은 폭, 큰 글자, ${locale.languageCode})', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      LocaleSettings.setLocaleSync(locale);
      final t = locale.buildSync().deleted;
      Widget screen(List<UserRecord> records) => TranslationProvider(
            child: ProviderScope(
              key: ValueKey(records.length),
              overrides: [deletedRecordsProvider.overrideWith((ref) async => records)],
              child: MaterialApp(
                theme: appTheme(Brightness.light),
                locale: Locale(locale.languageCode),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(maxTextScale)),
                  child: child!,
                ),
                home: const DeletedScreen(),
              ),
            ),
          );
      const ride = Ride(rideId: RideId('r'), legs: [_leg], datasetVersion: 'e', createdAt: 1, updatedAt: 2, deletedAt: 3, deviceId: 'd');
      await tester.pumpWidget(screen(const [ride]));
      await tester.pumpAndSettle();
      expect(findShown(t.keep(days: restoreDays)), findsOneWidget);
      expect(t.keep(days: restoreDays), contains('30'));
      expect(findShown('시험선'), findsOneWidget);
      expect(find.text(t.restore), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 빈 목록에도 기간을 알린다. 기간이 지나 사라진 기록을 찾는 사람이 본다
      await tester.pumpWidget(screen(const []));
      await tester.pumpAndSettle();
      expect(findShown(t.empty), findsOneWidget);
      expect(findShown(t.keep(days: restoreDays)), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  test('되살릴 기간이 지나 비워진 삭제 기록은 가져오기가 파일에서 다시 만들고, 기간 안의 기록은 고친 값을 지킨다', () async {
    final dir = Directory.systemTemp.createTempSync('retention-import');
    Network? loaded;
    final clock = DateTime.now().millisecondsSinceEpoch;
    final outcome = await ColdStart(
      paths: StorePaths(dir),
      assets: _FileAssets(),
      appBuild: 15,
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

    // 노선 2개의 본선 끝에서 끝까지를 호환판 CSV 2행으로 만든다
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
      // 맞춰지는 행만 쓴다
      final text = decodeCsvBytes(compatBytes(CsvExporter(network, await reader.exportNames()).compat([ride])).bytes);
      final plan = planImport(parseNoritsubushiCsv(text), CsvMatcher(network, await reader.importNames()), const {}, idOf: uuidV5);
      if (plan.rows.single.result is RowMatched) seeds.add(ride);
    }
    expect(seeds, hasLength(2));
    final csv = decodeCsvBytes(compatBytes(CsvExporter(network, await reader.exportNames()).compat(seeds)).bytes);
    final importNames = await reader.importNames();

    Future<ImportPlan> plan() async => planImport(
          parseNoritsubushiCsv(csv),
          CsvMatcher(network, importNames),
          {for (final ride in await session.records.allRides()) ride.rideId.value: ride.deletedAt != null},
          idOf: uuidV5,
        );
    Future<ImportDone> confirm(ImportPlan plan, {required bool restoreDeleted}) async {
      final container = ProviderContainer(
        overrides: [
          sessionProvider.overrideWithValue(session),
          networkProvider.overrideWithValue(network),
          nameBookProvider.overrideWithValue(book),
          packReaderProvider.overrideWithValue(reader),
          nowProvider.overrideWithValue(() => clock),
          importControllerProvider.overrideWith(() => _Fixed(ImportReady('a.csv', plan))),
        ],
      );
      addTearDown(container.dispose);
      final sub = container.listen(importControllerProvider, (_, _) {});
      final importing = container.read(importControllerProvider.notifier)..setGroup(ImportGroup.deleted, restoreDeleted);
      await importing.confirm();
      final done = container.read(importControllerProvider);
      expect(done, isA<ImportDone>());
      sub.close();
      return done as ImportDone;
    }

    await confirm(await plan(), restoreDeleted: false);
    final imported = (await session.records.allRides()).where((ride) => !ride.isDeleted).toList();
    expect(imported, hasLength(2));
    // 이름은 행마다 따로 읽던 때와 같다: 그 노선·그날의 역 이름이다
    for (final ride in imported) {
      final leg = ride.legs.single;
      final names = await reader.nodeNames([leg.fromNode.value, leg.toNode.value], lineId: leg.lineId.value, date: '2015-03-14');
      expect((leg.fromLabel, leg.toLabel), (names[leg.fromNode.value], names[leg.toNode.value]));
      expect(leg.lineLabel, book.on('2015-03-14').lines[leg.lineId.value], reason: '노선 이름표도 그날 이름이다');
    }
    final long = imported.first;
    final recent = imported.last;

    // 하나는 40일 전에, 하나는 어제 지웠다. 어제 지운 쪽은 지우기 전에 메모를 고쳤다
    final edited = recent.edited(
      dateInput: recent.dateInput,
      times: null,
      trainName: null,
      carNo: null,
      note: '내가 고친 메모',
      fromAlighted: recent.fromAlighted,
      toAlighted: recent.toAlighted,
    );
    await session.records.apply(Change(before: imported, after: [long.withDeletedAt(clock - 40 * _day), edited.withDeletedAt(clock - _day)]));
    expect((await session.records.tidy()).emptied, 1);
    expect((await session.records.ride(long.rideId))!.legs, isEmpty);

    // 고르지 않으면 지운 기록은 저절로 살아나지 않는다
    final again = await plan();
    expect(again.ofState(ImportState.deleted), hasLength(2));
    await confirm(again, restoreDeleted: false);
    expect((await session.records.ride(long.rideId))!.isDeleted, isTrue);

    await confirm(again, restoreDeleted: true);
    final back = (await session.records.ride(long.rideId))!;
    expect(back.isDeleted, isFalse);
    expect(back.legs.single.lineId, long.legs.single.lineId, reason: '비워진 행은 파일에서 다시 만든다');
    expect(back.legs.single.fromNode, long.legs.single.fromNode);
    expect(back.dateInput, '2015-03-14');
    expect(back.importSource, isNotNull);
    final kept = (await session.records.ride(recent.rideId))!;
    expect(kept.isDeleted, isFalse);
    expect(kept.note, '내가 고친 메모', reason: '기간 안의 기록은 삭제 표시만 푼다');
    final cache = await session.db.select(session.db.rideCacheTable).get();
    expect({for (final row in cache) row.rideId}, {long.rideId.value, recent.rideId.value});

    // 기준일보다 이른 날짜의 행은 파일에서 다시 만들어도 「날짜 모름으로 넣은 행」 건수에 든다
    final undated = parseNoritsubushiCsv(csv.replaceAll('2015', '1940'));
    Future<ImportPlan> undatedPlan() async => planImport(
          undated,
          CsvMatcher(network, importNames),
          {for (final ride in await session.records.allRides()) ride.rideId.value: ride.deletedAt != null},
          idOf: uuidV5,
        );
    final fresh = await confirm(await undatedPlan(), restoreDeleted: false);
    expect(fresh.undated, 2);
    final added = fresh.change.after.cast<Ride>();
    await session.records.apply(Change(before: added, after: [for (final ride in added) ride.withDeletedAt(clock - 40 * _day)]));
    expect((await session.records.tidy()).emptied, 2);
    expect((await confirm(await undatedPlan(), restoreDeleted: true)).undated, 2);
  }, skip: _skip);
}
