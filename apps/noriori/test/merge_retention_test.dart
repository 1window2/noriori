import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/nav_tile.dart';
import 'package:noriori/app/widgets/text_rules.dart';
import 'package:noriori/features/data/controller/backup_controller.dart';
import 'package:noriori/features/data/controller/deleted_controller.dart';
import 'package:noriori/features/data/controller/import_controller.dart';
import 'package:noriori/features/data/platform/channel_backup_folder.dart';
import 'package:noriori/features/data/ui/data_settings_screen.dart';
import 'package:noriori/features/data/ui/import_screen.dart';
import 'package:noriori/features/data/ui/merge_preview_dialog.dart';
import 'package:noriori/features/data/ui/news_screens.dart';
import 'package:noriori/features/data/controller/news_controller.dart';
import 'package:noriori/features/data/ui/restore_screen.dart';
import 'package:noriori/features/stats/controller/collection_controller.dart';
import 'package:noriori/features/stats/controller/stats_controller.dart';
import 'package:noriori/features/stats/ui/collection_screen.dart';
import 'package:noriori/features/stats/ui/years_screen.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import 'shown_text.dart';

// 병합 미리보기·되돌리기·격리 복구·보관 기간의 화면 (ARCHITECTURE §3.1·§3.7).
// 세 언어, 좁은 폭(320), 가장 큰 글자로 넘침까지 본다.
final _skip = File('assets/pack/manifest.json').existsSync() ? null : '팩이 없다';

final class _FileAssets implements PackAssets {
  @override
  Future<String> manifestText() => File('assets/pack/manifest.json').readAsString();

  @override
  Future<String?> signatureText() async => null;

  @override
  Future<Uint8List> fileBytes(String name) => File('assets/pack/$name').readAsBytes();
}

const _nothing = BackupContents(trips: [], rides: [], visits: []);
final _emptyNetwork = Network(
  const NetworkData(routes: [], edges: [], routeEdges: [], stops: [], attrs: [], lives: [], units: [], publicNodes: {}, nodeGroups: {}),
);
final _place = LocalBackupFolder(Directory('없는-폴더'));

/// 2026-12-04 09:00 UTC.
const _at = 1764838800000;

SnapshotEntry _entry(int at, {int? rows = 12}) =>
    SnapshotEntry(folder: _place, name: premergeName(at), takenAt: at, rideCount: rows);

MergeOffer _offer({bool revert = false, MergePreview? preview, List<PreviewRow>? rows}) => MergeOffer(
      contents: _nothing,
      revert: revert,
      preview: preview ?? const MergePreview(added: 3, changed: 2, deleted: 1, revived: 4),
      rows: rows ??
          const [
            PreviewRow(
              effect: MergeEffect.changed,
              kind: PreviewKind.ride,
              title: '도카이도 본선 · 산요 본선',
              date: '2015-03-14',
              span: '도쿄 → 신오사카',
              changes: [
                PreviewChange(DiffField.date, before: '2015-03-14', after: null),
                PreviewChange(DiffField.line, before: '도카이도 본선', after: '도카이도 신칸센'),
                PreviewChange(DiffField.from, before: '도쿄', after: '시나가와'),
                PreviewChange(DiffField.to, before: '신오사카', after: '교토'),
                PreviewChange(DiffField.distance, before: '552.6 km', after: '513.6 km'),
              ],
            ),
            PreviewRow(
              effect: MergeEffect.changed,
              kind: PreviewKind.visit,
              title: '왓카나이',
              date: '2019',
              changes: [PreviewChange(DiffField.from, before: '왓카나이', after: '미나미왓카나이'), PreviewChange(DiffField.other)],
            ),
            PreviewRow(
              effect: MergeEffect.changed,
              kind: PreviewKind.trip,
              title: '간사이 여행',
              changes: [PreviewChange(DiffField.title, before: '간사이 여행', after: '긴키 여행')],
            ),
            PreviewRow(effect: MergeEffect.deleted, kind: PreviewKind.ride, title: '소야 본선', span: '아사히카와 → 왓카나이'),
          ],
    );

/// 폴더와 세션 없이 화면만 본다. 부른 것을 적어 둔다.
final class _FakeBackup extends BackupController {
  _FakeBackup({this.offers = const {}, this.entries = const [], this.revert, this.salvaged, this.outcome, this.after, this.folder = '백업', this.deviceFails = false});

  final String folder;

  /// 기기가 폴더 고르기와 파일 쓰기를 거절한다
  final bool deviceFails;

  @override
  Future<FolderPick?> pick() async => deviceFails ? throw PlatformException(code: 'bookmark') : null;

  @override
  Future<int> exportQuarantined() async => deviceFails ? throw PlatformException(code: 'write') : 0;

  /// 「지금 백업」을 누른 뒤의 상태
  final BackupState? after;

  final Map<String, MergeOffer> offers;
  List<SnapshotEntry> entries;
  final MergeOffer? revert;
  final Salvaged? salvaged;
  final RestoreOutcome? outcome;

  final committed = <MergeOffer>[];
  final deleted = <String>[];

  /// 지우기와 합치기가 던질 예외.
  Object? broken;
  final exported = <String>[];
  final salvagedFrom = <String>[];

  @override
  BackupState build() => BackupState(folder: FolderStatus(name: folder, granted: true));

  @override
  Future<void> run() async => state = after ?? state;

  @override
  Future<List<BackupCandidate>> candidates() async => [
        for (final name in offers.keys)
          BackupCandidate(name: name, state: CandidateState.ready, exportedAt: _at - 1000, rideCount: 7),
      ];

  @override
  Future<List<SnapshotEntry>> snapshots() async => entries;

  @override
  Future<MergeOffer?> offer(String name) async => offers[name];

  @override
  Future<MergeOffer?> offerRevert(SnapshotEntry entry) async => revert;

  @override
  Future<RestoreOutcome> commit(MergeOffer offer) async {
    if (broken case final broken?) throw broken;
    committed.add(offer);
    return outcome ?? RestoreMerged(offer.preview.total, snapshot: _entry(_at + 5000));
  }

  @override
  Future<void> deleteSnapshot(SnapshotEntry entry) async {
    if (broken case final broken?) throw broken;
    deleted.add(entry.name);
    entries = [for (final e in entries) if (e.name != entry.name) e];
  }

  @override
  List<QuarantineCopy> get openCopies => const [QuarantineCopy(name: '1764838800000', files: [])];

  @override
  Future<({Salvaged salvaged, MergeOffer offer})> offerSalvage(List<QuarantineCopy> copies) async {
    salvagedFrom.addAll(copies.map((copy) => copy.name));
    final got = salvaged!;
    return (
      salvaged: got,
      offer: MergeOffer(contents: got.contents, preview: MergePreview(added: got.contents.rides.length), rows: const []),
    );
  }

  @override
  Future<int> exportCopies(List<QuarantineCopy> copies) async {
    exported.addAll(copies.map((copy) => copy.name));
    return copies.length;
  }

  @override
  void deleteClosedCopy(QuarantineCopy copy) => deleted.add(copy.name);
}

final class _FixedImport extends ImportController {
  _FixedImport(this.step);

  final ImportStep step;

  @override
  ImportStep build() => step;
}

Ride _ride(String id, {int? deletedAt}) => Ride(
      rideId: RideId(id),
      legs: const [
        RideLeg(
          seq: 0,
          lineId: LineId('l'),
          routeId: RouteId('r'),
          fromNode: NodeId('a'),
          toNode: NodeId('b'),
          lineLabel: '시험선',
          fromLabel: '가',
          toLabel: '나',
        ),
      ],
      datasetVersion: 'e',
      createdAt: 1,
      updatedAt: 2,
      deviceId: 'd',
      deletedAt: deletedAt,
    );

/// 좁은 폭과 큰 글자의 화면.
Future<void> _pump(WidgetTester tester, AppLocale locale, Widget home, List<Override> overrides) async {
  tester.view.physicalSize = const Size(320, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  LocaleSettings.setLocaleSync(locale);
  await tester.pumpWidget(
    TranslationProvider(
      child: ProviderScope(
        overrides: overrides,
        child: MaterialApp(
          theme: appTheme(Brightness.light),
          locale: Locale(locale.languageCode),
          supportedLocales: AppLocaleUtils.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(maxTextScale)),
            child: child!,
          ),
          home: home,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// 화면 밖의 줄이면 끌어와서 누른다.
Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    LocaleSettings.setLocaleSync(AppLocale.ko);
    addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
  });

  test('보관 기간 안내는 세 언어 모두 180일이다', () {
    for (final locale in AppLocale.values) {
      final t = locale.buildSync();
      expect(t.data.snapshotsHint(days: keepDays), contains('180'));
      expect(t.data.closedCopiesHint(days: keepDays), contains('180'));
      expect(t.news.keep(days: keepDays), contains('180'));
    }
    expect(AppLocale.ko.buildSync().collection.closedUnknown, '폐지 연도 미상');
    expect(AppLocale.en.buildSync().collection.closedUnknown, 'Closing year unknown');
    expect(AppLocale.ja.buildSync().collection.closedUnknown, '廃止年不明');
  });

  for (final locale in AppLocale.values) {
    final code = locale.languageCode;

    testWidgets('미리보기 창: 건수 넷과 바뀜·삭제됨 기록, 병합·취소 ($code)', (tester) async {
      final t = locale.buildSync();
      final p = t.data.preview;
      bool? answer;
      await _pump(
        tester,
        locale,
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(onPressed: () async => answer = await confirmMerge(context, _offer()), child: const Text('열기')),
          ),
        ),
        const [],
      );
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      expect(find.text(p.title), findsOneWidget);
      for (final (label, count) in [(p.added, '3'), (p.changed, '2'), (p.revived, '4')]) {
        expect(find.text(label), findsOneWidget);
        expect(find.text(count), findsOneWidget);
      }
      expect(find.text('1'), findsOneWidget);
      expect(find.text(p.deleted), findsOneWidget);
      expect(findShown('도카이도 본선 · 산요 본선'), findsOneWidget);
      expect(find.textContaining('도쿄 → 신오사카'), findsOneWidget);
      expect(findShown(p.change(field: p.line, before: '도카이도 본선', after: '도카이도 신칸센')), findsOneWidget);
      expect(findShown(p.change(field: p.from, before: '도쿄', after: '시나가와')), findsOneWidget);
      // 날짜가 없어지면 「날짜 모름」으로 적는다
      expect(findShownContaining('→ ${p.noDate}'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 목록을 내리면 나머지 줄이 나온다: 역 방문의 역, 여정의 이름, 지워지는 기록
      await tester.scrollUntilVisible(findShown('소야 본선'), 120, scrollable: find.byType(Scrollable).last);
      expect(findShown(p.change(field: p.station, before: '왓카나이', after: '미나미왓카나이')), findsOneWidget);
      expect(findShown(p.other), findsOneWidget);
      expect(findShown(p.change(field: p.name, before: '간사이 여행', after: '긴키 여행')), findsOneWidget);
      expect(find.textContaining('아사히카와 → 왓카나이'), findsOneWidget);
      // 지워지는 기록의 줄에도 「삭제」라고 적는다 (건수 칸과 합쳐 2번)
      expect(find.text(p.deleted), findsNWidgets(2));
      expect(tester.takeException(), isNull);

      await tester.tap(find.widgetWithText(OutlinedButton, p.cancel));
      await tester.pumpAndSettle();
      expect(answer, isFalse);
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, p.merge));
      await tester.pumpAndSettle();
      expect(answer, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('복원 화면: 바뀌는 기록이 있으면 먼저 묻고, 없으면 바로 합쳐 건수와 되돌리기를 보인다 ($code)', (tester) async {
      final t = locale.buildSync();
      final p = t.data.preview;
      final fake = _FakeBackup(
        offers: {
          'ask.json': _offer(),
          'plain.json': _offer(preview: const MergePreview(added: 5, revived: 1), rows: const []),
        },
        revert: _offer(revert: true, preview: const MergePreview(deleted: 5), rows: const []),
      );
      await _pump(tester, locale, const RestoreScreen(), [backupControllerProvider.overrideWith(() => fake)]);
      expect(findShown(t.data.fileRows(n: 7)), findsNWidgets(2));
      expect(tester.takeException(), isNull);

      // 살아 있는 기록이 바뀌거나 지워지는 파일: 확인 창이 먼저다. 취소하면 아무것도 하지 않는다
      await _tap(tester, findShown(t.data.fileRows(n: 7)).first);
      expect(find.text(p.title), findsOneWidget);
      expect(fake.committed, isEmpty);
      await tester.tap(find.widgetWithText(OutlinedButton, p.cancel));
      await tester.pumpAndSettle();
      expect(fake.committed, isEmpty);

      // 새로 들어오거나 되살아나는 것뿐인 파일: 묻지 않고 합친다
      await _tap(tester, findShown(t.data.fileRows(n: 7)).last);
      expect(find.text(p.title), findsNothing);
      expect(fake.committed.single.preview.added, 5);
      expect(findShown('${p.added} 5 · ${p.revived} 1'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 결과 안내의 「되돌리기」: 되돌리면 달라지는 것을 보여 주고 확인을 받는다
      await tester.tap(find.widgetWithText(SnackBarAction, p.revert));
      await tester.pumpAndSettle();
      expect(find.text(p.revertTitle), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, p.revert));
      await tester.pumpAndSettle();
      expect(fake.committed.last.revert, isTrue);
      expect(findShown('${t.data.reverted} · ${p.deleted} 5'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('결과 알림의 되돌리기: 복원 화면을 닫은 뒤에도 묻고 되돌린다 ($code)', (tester) async {
      final t = locale.buildSync();
      final p = t.data.preview;
      final fake = _FakeBackup(
        offers: {'plain.json': _offer(preview: const MergePreview(added: 5), rows: const [])},
        revert: _offer(revert: true, preview: const MergePreview(deleted: 5), rows: const []),
      );
      await _pump(
        tester,
        locale,
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const RestoreScreen())),
              child: const Text('열기'),
            ),
          ),
        ),
        [backupControllerProvider.overrideWith(() => fake)],
      );
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      await _tap(tester, findShown(t.data.fileRows(n: 7)));
      Navigator.of(tester.element(find.byType(RestoreScreen))).pop();
      await tester.pumpAndSettle();
      expect(find.byType(RestoreScreen), findsNothing);
      await tester.tap(find.widgetWithText(SnackBarAction, p.revert));
      await tester.pumpAndSettle();
      expect(find.text(p.revertTitle), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, p.revert));
      await tester.pumpAndSettle();
      expect(fake.committed.last.revert, isTrue);
      expect(findShown('${t.data.reverted} · ${p.deleted} 5'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('결과 알림에서 되돌리면 복원 화면의 병합 전 기록 목록도 새로 읽는다 ($code)', (tester) async {
      final t = locale.buildSync();
      final p = t.data.preview;
      final fake = _FakeBackup(
        offers: {'plain.json': _offer(preview: const MergePreview(added: 5), rows: const [])},
        revert: _offer(revert: true, preview: const MergePreview(deleted: 5), rows: const []),
      );
      await _pump(tester, locale, const RestoreScreen(), [backupControllerProvider.overrideWith(() => fake)]);
      await _tap(tester, findShown(t.data.fileRows(n: 7)));
      // 되돌리기 직전의 기록도 병합 전 기록으로 남는다
      fake.entries = [_entry(_at, rows: 31)];
      await tester.tap(find.widgetWithText(SnackBarAction, p.revert));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, p.revert));
      await tester.pumpAndSettle();
      expect(find.text(t.data.fileRows(n: 31), skipOffstage: false), findsOneWidget);
    });

    testWidgets('긴 백업 폴더 이름도 넘치지 않고 제목이 보인다 ($code)', (tester) async {
      final t = locale.buildSync();
      for (final screen in [const DataSettingsScreen(), const RestoreScreen()]) {
        await _pump(tester, locale, screen, [
          backupControllerProvider.overrideWith(() => _FakeBackup(folder: 'Documents/Train rides backup 2026 noriori')),
          osBackupLargeProvider.overrideWith((ref) async => false),
          closedCopiesProvider.overrideWithValue(const []),
          importedFilesProvider.overrideWith((ref) async => const {}),
        ]);
        expect(tester.takeException(), isNull);
        expect(tester.getSize(find.text(t.data.folder)).width, greaterThan(60));
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('기기가 폴더 고르기를 거절하면 두 화면 모두 다시 고르라고 알린다. 내보내기 실패는 내보내기 실패다 ($code)', (tester) async {
      final t = locale.buildSync();
      for (final screen in [const DataSettingsScreen(), RestoreScreen(onFinish: () {})]) {
        await _pump(tester, locale, screen, [
          backupControllerProvider.overrideWith(() => _FakeBackup(deviceFails: true)),
          osBackupLargeProvider.overrideWith((ref) async => false),
          closedCopiesProvider.overrideWithValue(const []),
          importedFilesProvider.overrideWith((ref) async => const {}),
        ]);
        await _tap(tester, find.text(t.data.folder));
        expect(tester.takeException(), isNull);
        expect(findShown(t.data.notice.folderLost), findsOneWidget);
        if (screen is RestoreScreen) {
          await _tap(tester, findShown(t.data.exportQuarantined));
          expect(findShown(t.data.exportFailed), findsOneWidget);
        }
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('확인 창의 제목은 잘리지 않는다 ($code)', (tester) async {
      final p = locale.buildSync().data.preview;
      for (final revert in [false, true]) {
        await _pump(tester, locale, MergePreviewDialog(offer: _offer(revert: revert)), const []);
        final title = tester.renderObject<RenderParagraph>(find.descendant(of: find.text(revert ? p.revertTitle : p.title), matching: find.byType(RichText)));
        expect(title.didExceedMaxLines, isFalse);
      }
    });

    testWidgets('처음 보는 기기의 파일: 미리보기 창과 결과에 한 줄로 알린다 ($code)', (tester) async {
      final t = locale.buildSync();
      final p = t.data.preview;
      final fake = _FakeBackup(
        offers: {
          'ask.json': _offer(preview: const MergePreview(added: 3, changed: 2, deleted: 1, revived: 4, unseenDevices: 1)),
          'plain.json': _offer(preview: const MergePreview(added: 5, unseenDevices: 2), rows: const []),
        },
      );
      await _pump(tester, locale, const RestoreScreen(), [backupControllerProvider.overrideWith(() => fake)]);
      // 바뀌는 기록이 있는 파일: 확인 창의 건수 아래에 한 줄
      await _tap(tester, findShown(t.data.fileRows(n: 7)).first);
      expect(find.text(p.title), findsOneWidget);
      expect(findShown(p.unseenDevice), findsOneWidget);
      expect(tester.takeException(), isNull);
      // 알림 줄이 목록과 단추를 밀어내지 않는다
      expect(findShown('도카이도 본선 · 산요 본선'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, p.merge).hitTestable(), findsOneWidget);
      await tester.tap(find.widgetWithText(OutlinedButton, p.cancel));
      await tester.pumpAndSettle();

      // 새로 들어오는 것뿐인 파일: 묻지 않고 합치되 결과에 적고, 옆의 「되돌리기」로 물린다
      await _tap(tester, findShown(t.data.fileRows(n: 7)).last);
      expect(find.text(p.title), findsNothing);
      expect(fake.committed.single.preview.unseenDevices, 2);
      expect(findShown('${p.added} 5 · ${p.unseenDevice}'), findsOneWidget);
      expect(find.widgetWithText(SnackBarAction, p.revert), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('아는 기기의 파일에는 알림 줄이 없다 ($code)', (tester) async {
      final p = locale.buildSync().data.preview;
      await _pump(
        tester,
        locale,
        Builder(
          builder: (context) => Scaffold(body: TextButton(onPressed: () => confirmMerge(context, _offer()), child: const Text('열기'))),
        ),
        const [],
      );
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      expect(find.text(p.title), findsOneWidget);
      expect(findShown(p.unseenDevice), findsNothing);
    });

    // 14회차: 다른 화면으로 가는 줄(복원·가져오기)만 꺾쇠를 달고, 그 자리에서 일하는 줄(지금 백업·내보내기)은 달지 않는다
    testWidgets('데이터 설정: 화면으로 가는 줄만 꺾쇠가 있다 ($code)', (tester) async {
      final t = locale.buildSync();
      await _pump(tester, locale, const DataSettingsScreen(), [
        backupControllerProvider.overrideWith(() => _FakeBackup()),
        osBackupLargeProvider.overrideWith((ref) async => false),
        closedCopiesProvider.overrideWithValue(const []),
        importedFilesProvider.overrideWith((ref) async => const {}),
      ]);
      expect(tester.takeException(), isNull);
      Future<Finder> row(String title) async {
        final text = findShown(title);
        await tester.scrollUntilVisible(text, 120, scrollable: find.byType(Scrollable).first);
        return find.ancestor(of: text, matching: find.byType(ListTile)).first;
      }

      // 위에서 아래 차례로 본다(끌어내리며 찾는다)
      for (final (title, opens) in [
        (t.data.backupNow, false),
        (t.data.restore, true),
        (t.data.exportBackup, false),
        (t.data.exportCompat, false),
        (t.data.exportFull, false),
        (t.importing.title, true),
      ]) {
        final tile = await row(title);
        expect(find.descendant(of: tile, matching: find.byIcon(Icons.chevron_right)), opens ? findsOneWidget : findsNothing, reason: title);
        if (opens) expect(find.ancestor(of: findShown(title), matching: find.byType(NavTile)), findsOneWidget, reason: title);
      }
    });

    // 바뀐 기록이 없으면 새 파일을 쓰지 않아 화면에 달라지는 것이 없다. 눌렀으면 늘 결과를 알린다
    testWidgets('데이터 설정: 「지금 백업」은 끝나면 늘 결과를 알린다 ($code)', (tester) async {
      final t = locale.buildSync().data;
      const folder = FolderStatus(name: '백업', granted: true);
      for (final (after, message) in [
        (const BackupState(folder: folder, lastAt: _at - 1000), t.backupCurrent),
        (const BackupState(folder: folder, lastAt: _at), t.backupDone),
        (const BackupState(folder: folder, lastAt: _at - 1000, needsMerge: ['a.json']), t.notice.needsMerge),
        (const BackupState(folder: folder, lastAt: _at - 1000, failed: true), t.lastFailed),
      ]) {
        await tester.pumpWidget(const SizedBox());
        await _pump(tester, locale, const Scaffold(body: DataSettingsScreen()), [
          backupControllerProvider.overrideWith(() => _FakeBackup(after: after)),
          nowProvider.overrideWithValue(() => _at),
          osBackupLargeProvider.overrideWith((ref) async => false),
          closedCopiesProvider.overrideWithValue(const []),
          importedFilesProvider.overrideWith((ref) async => const {}),
        ]);
        final button = findShown(t.backupNow);
        await tester.scrollUntilVisible(button, 120, scrollable: find.byType(Scrollable).first);
        await tester.tap(button);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 750));
        expect(find.descendant(of: find.byType(SnackBar), matching: findShown(message)), findsOneWidget, reason: message);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('데이터 설정: 내보내기 아래에 백업 파일에 든 것을 적는다 ($code)', (tester) async {
      final t = locale.buildSync();
      await _pump(tester, locale, const DataSettingsScreen(), [
        backupControllerProvider.overrideWith(() => _FakeBackup()),
        osBackupLargeProvider.overrideWith((ref) async => false),
        closedCopiesProvider.overrideWithValue(const []),
        importedFilesProvider.overrideWith((ref) async => const {}),
      ]);
      expect(tester.takeException(), isNull);
      // 한국어판은 낱말 안에 폭 없는 이음표를 넣어 낱말 가운데서 줄이 바뀌지 않는다
      String plain(String s) => s.replaceAll('\u2060', '').replaceAll('\u00A0', ' ');
      final notice = find.byWidgetPredicate((w) => w is Text && w.data != null && plain(w.data!) == t.data.exportBackupContains);
      await tester.scrollUntilVisible(notice, 120, scrollable: find.byType(Scrollable).first);
      expect(notice, findsOneWidget);
      final shown = tester.widget<Text>(notice).data!;
      if (code == 'ko') {
        // 「기기 식별자」는 낱말 사이에서만 끊기고, 가운뎃점은 앞 낱말에 붙어 줄머리에 오지 않는다
        expect(shown, contains('기\u2060기 식\u2060별\u2060자'));
        expect(shown, contains('메\u2060모\u00A0· '));
      } else {
        // 일본어는 줄머리 금칙과 끝 글자만 묶는다
        expect(shown, noWidow(t.data.exportBackupContains));
      }
      // 화면 읽기(VoiceOver·TalkBack)는 이음표 없는 원래 글을 읽는다
      for (final text in [t.data.exportBackupContains, t.data.exportShareHint]) {
        final w = tester.widget<Text>(find.byWidgetPredicate((w) => w is Text && w.data != null && plain(w.data!) == text));
        expect(w.semanticsLabel, text);
        expect(w.semanticsLabel, isNot(contains('\u2060')));
      }
      // 내보내기 세 줄 바로 아래다
      final export = findShown(t.data.exportFull);
      expect(tester.getTopLeft(notice).dy, greaterThan(tester.getTopLeft(export).dy));
      // 왼쪽 선이 위아래 ListTile 글과 같다
      expect(tester.getTopLeft(notice).dx, tester.getTopLeft(export).dx);
      expect(tester.takeException(), isNull);
    });

    testWidgets('복원 화면: 병합 전 기록은 따로 묶이고 그때로 되돌리거나 지운다 ($code)', (tester) async {
      final t = locale.buildSync();
      final p = t.data.preview;
      final fake = _FakeBackup(
        offers: {'backup.json': _offer()},
        entries: [_entry(_at), _entry(_at - 86400000, rows: null)],
        revert: _offer(revert: true),
      );
      await _pump(tester, locale, const RestoreScreen(), [backupControllerProvider.overrideWith(() => fake)]);
      await tester.scrollUntilVisible(find.text(t.data.snapshots), 200, scrollable: find.byType(Scrollable).first);
      expect(findShown(t.data.snapshotsHint(days: keepDays)), findsOneWidget);
      // 묶음 머리와 줄의 왼쪽 선이 화면 여백과 같다
      expect(tester.getTopLeft(find.text(t.data.snapshots)).dx, pageGutter);
      for (final tile in tester.widgetList<KeptTile>(find.byType(KeptTile))) {
        expect(tester.getTopLeft(find.descendant(of: find.byWidget(tile), matching: find.byType(Column)).first).dx, pageGutter);
      }
      await tester.scrollUntilVisible(find.text(t.data.fileUnreadable), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text(t.data.fileRows(n: 12)), findsOneWidget);
      expect(tester.takeException(), isNull);
      // 읽지 못한 스냅샷은 되돌릴 수 없고 지울 수만 있다
      final reverts = tester.widgetList<TextButton>(find.widgetWithText(TextButton, t.data.snapshotRevert)).toList();
      expect(reverts.map((button) => button.onPressed != null), [true, false]);

      await _tap(tester, find.widgetWithText(TextButton, t.data.snapshotRevert).first);
      expect(find.text(p.revertTitle), findsOneWidget);
      expect(findShown('도카이도 본선 · 산요 본선'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.widgetWithText(FilledButton, p.revert));
      await tester.pumpAndSettle();
      expect(fake.committed.single.revert, isTrue);

      // 지우기는 되돌릴 수 없어 먼저 묻는다
      ScaffoldMessenger.of(tester.element(find.byType(RestoreScreen))).clearSnackBars();
      await tester.pumpAndSettle();
      await _tap(tester, find.widgetWithText(TextButton, t.data.delete).first);
      expect(find.text(t.data.deleteTitle), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.widgetWithText(FilledButton, t.data.delete));
      await tester.pumpAndSettle();
      expect(fake.deleted, [premergeName(_at)]);
      expect(find.text(t.data.fileRows(n: 12)), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('지우기와 합치기의 실패를 읽을 수 없는 파일이라고 하지 않는다 ($code)', (tester) async {
      final t = locale.buildSync();
      final fake = _FakeBackup(
        offers: {'plain.json': _offer(preview: const MergePreview(added: 5), rows: const [])},
        entries: [_entry(_at)],
      )..broken = StateError('쓰기 실패');
      await _pump(tester, locale, const RestoreScreen(), [backupControllerProvider.overrideWith(() => fake)]);
      await _tap(tester, findShown(t.data.fileRows(n: 7)).first);
      await tester.pumpAndSettle();
      expect(findShown(t.data.restoreFailed), findsOneWidget);
      expect(findShown(t.data.refused), findsNothing);
      ScaffoldMessenger.of(tester.element(find.byType(RestoreScreen))).clearSnackBars();
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.widgetWithText(TextButton, t.data.delete), 200, scrollable: find.byType(Scrollable).first);
      await _tap(tester, find.widgetWithText(TextButton, t.data.delete).first);
      await tester.tap(find.widgetWithText(FilledButton, t.data.delete));
      await tester.pumpAndSettle();
      expect(findShown(t.data.deleteFailed), findsOneWidget);
      expect(findShown(t.data.refused), findsNothing);
      expect(fake.deleted, isEmpty);
    });

    testWidgets('되돌려도 달라지는 것이 없으면 되돌리기 단추가 꺼져 있다 ($code)', (tester) async {
      final p = locale.buildSync().data.preview;
      await _pump(
        tester,
        locale,
        MergePreviewDialog(offer: _offer(revert: true, preview: const MergePreview(), rows: const [])),
        const [],
      );
      expect(findShown(p.none), findsOneWidget);
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, p.revert)).onPressed, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('복원 전용 화면: 격리한 파일에서 기록을 살리고 결과를 적는다 ($code)', (tester) async {
      final t = locale.buildSync();
      final fake = _FakeBackup(
        salvaged: Salvaged(
          contents: BackupContents(trips: const [], rides: [_ride('a'), _ride('b'), _ride('c', deletedAt: 9)], visits: const []),
          unreadable: const ['ride', 'ride_leg'],
          dropped: 2,
        ),
        outcome: const RestoreMerged(3),
      );
      var finished = false;
      await _pump(
        tester,
        locale,
        RestoreScreen(onFinish: () => finished = true),
        [backupControllerProvider.overrideWith(() => fake)],
      );
      await _tap(tester, findShown(t.data.salvage));
      expect(fake.salvagedFrom, ['1764838800000']);
      expect(fake.committed, hasLength(1));
      expect(
        findShown('${t.data.salvaged(n: 2)} · ${t.data.salvageUnreadable} · ${t.data.preview.added} 3'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      ScaffoldMessenger.of(tester.element(find.byType(RestoreScreen))).clearSnackBars();
      await tester.pumpAndSettle();
      await _tap(tester, find.text(t.data.finish));
      expect(finished, isTrue);
    });

    testWidgets('복원 전용 화면: 살릴 기록이 없으면 그렇게 알리고 병합하지 않는다 ($code)', (tester) async {
      final t = locale.buildSync();
      final fake = _FakeBackup(salvaged: const Salvaged(contents: _nothing, unreadable: QuarantineSalvage.tables, dropped: 0));
      await _pump(tester, locale, RestoreScreen(onFinish: () {}), [backupControllerProvider.overrideWith(() => fake)]);
      await _tap(tester, findShown(t.data.salvage));
      expect(fake.committed, isEmpty);
      expect(findShownContaining(t.data.salvageNone), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('설정의 닫은 격리 사본: 살리기·내보내기·삭제 ($code)', (tester) async {
      final t = locale.buildSync();
      final fake = _FakeBackup(
        salvaged: Salvaged(
          contents: BackupContents(trips: const [], rides: [_ride('a')], visits: const []),
          unreadable: const [],
          dropped: 0,
        ),
      );
      final copies = [
        QuarantineCopy(name: '1764000000000', files: [File('user.sqlite'), File('user.sqlite-wal')], closedAt: _at),
        const QuarantineCopy(name: '1763000000000', files: []),
      ];
      await _pump(
        tester,
        locale,
        const Scaffold(body: SingleChildScrollView(child: ClosedCopiesSection())),
        [backupControllerProvider.overrideWith(() => fake), closedCopiesProvider.overrideWithValue(copies)],
      );
      expect(find.text(t.data.closedCopies), findsOneWidget);
      expect(findShown(t.data.closedCopiesHint(days: keepDays)), findsOneWidget);
      expect(find.text('user.sqlite, user.sqlite-wal'), findsOneWidget);
      expect(find.widgetWithText(TextButton, t.data.salvageShort), findsNWidgets(2));
      expect(tester.takeException(), isNull);

      await _tap(tester, find.widgetWithText(TextButton, t.data.salvageShort).first);
      expect(fake.salvagedFrom, ['1764000000000']);
      expect(fake.committed, hasLength(1));
      expect(findShownContaining(t.data.salvaged(n: 1)), findsOneWidget);
      ScaffoldMessenger.of(tester.element(find.byType(ClosedCopiesSection))).clearSnackBars();
      await tester.pumpAndSettle();

      await _tap(tester, find.widgetWithText(TextButton, t.data.exportShort).first);
      expect(fake.exported, ['1764000000000']);
      ScaffoldMessenger.of(tester.element(find.byType(ClosedCopiesSection))).clearSnackBars();
      await tester.pumpAndSettle();

      await _tap(tester, find.widgetWithText(TextButton, t.data.delete).first);
      expect(find.text(t.data.deleteTitle), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, t.data.preview.cancel));
      await tester.pumpAndSettle();
      expect(fake.deleted, isEmpty);
      await _tap(tester, find.widgetWithText(TextButton, t.data.delete).first);
      await tester.tap(find.widgetWithText(FilledButton, t.data.delete));
      await tester.pumpAndSettle();
      expect(fake.deleted, ['1764000000000']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('전체판 CSV: 건수를 보이고, 바뀌는 기록이 있으면 확인 창을 거친다 ($code)', (tester) async {
      final t = locale.buildSync();
      final p = t.data.preview;
      final fake = _FakeBackup();
      await _pump(tester, locale, const ImportScreen(), [
        backupControllerProvider.overrideWith(() => fake),
        importControllerProvider.overrideWith(() => _FixedImport(ImportFullReady('full.csv', _offer()))),
      ]);
      expect(findShown('${p.added} 3 · ${p.changed} 2 · ${p.deleted} 1 · ${p.revived} 4'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _tap(tester, find.widgetWithText(FilledButton, p.merge));
      expect(find.text(p.title), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, p.merge).last);
      await tester.pumpAndSettle();
      expect(fake.committed, hasLength(1));
      // 병합 뒤: 건수와 되돌리기
      expect(findShown('${p.added} 3 · ${p.changed} 2 · ${p.deleted} 1 · ${p.revived} 4'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, t.importing.undo), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('전체판 CSV: 스냅샷을 남기지 못하면 병합하지 않았다고 알린다 ($code)', (tester) async {
      final t = locale.buildSync();
      final fake = _FakeBackup(outcome: const RestoreUnsaved());
      await _pump(tester, locale, const ImportScreen(), [
        backupControllerProvider.overrideWith(() => fake),
        importControllerProvider.overrideWith(
          () => _FixedImport(ImportFullReady('full.csv', _offer(preview: const MergePreview(added: 2), rows: const []))),
        ),
      ]);
      await _tap(tester, find.widgetWithText(FilledButton, t.data.preview.merge));
      expect(findShown(t.data.unsaved), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    // 14회차: 기록 변경과 철도망 변경을 두 갈래로 나눈다. 보관 기간은 기록 변경에만, 200건 상한은 철도망 변경에만 적는다
    testWidgets('변경 내역: 기록 변경 갈래에만 보관 기간을, 철도망 변경 갈래에만 건수 상한을 적는다 ($code)', (tester) async {
      final t = locale.buildSync();
      await _pump(tester, locale, const NewsHistoryScreen(), [
        nameBookProvider.overrideWithValue(const NameBook(lines: {'l': 'L'}, routes: {}, operators: {})),
        newsHistoryProvider.overrideWith(
          (ref) async => const NewsData(
            items: [],
            names: {},
            changes: [RideChange(lineId: 'l', label: 'L', before: 10, after: 12)],
            capped: true,
          ),
        ),
      ]);
      final record = find.text(t.news.recordChanges);
      final network = find.text(t.news.networkChanges);
      final keep = find.text(t.news.keep(days: keepDays));
      final latest = find.text(t.news.latest(n: newsHistoryLimit));
      for (final finder in [record, network, keep, latest]) {
        expect(finder, findsOneWidget);
      }
      // 보관 기간은 기록 변경 머리 바로 아래, 상한은 철도망 변경 머리 바로 아래다
      final y = tester.getTopLeft;
      expect(y(record).dy, lessThan(y(keep).dy));
      expect(y(keep).dy, lessThan(y(network).dy));
      expect(y(network).dy, lessThan(y(latest).dy));
      expect(tester.takeException(), isNull);
    });

    testWidgets('변경 내역: 기록 변경이 없으면 그 갈래를 숨기고 상한에 닿지 않으면 건수도 적지 않는다 ($code)', (tester) async {
      final t = locale.buildSync();
      await _pump(tester, locale, const NewsHistoryScreen(), [
        newsHistoryProvider.overrideWith((ref) async => const NewsData(items: [], names: {})),
      ]);
      expect(find.text(t.news.recordChanges), findsNothing);
      expect(findShown(t.news.keep(days: keepDays)), findsNothing);
      expect(find.text(t.news.networkChanges), findsOneWidget);
      expect(findShown(t.news.latest(n: newsHistoryLimit)), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('소식 창: 다 싣지 못한 기록 변경도 「그 밖에 n건」에 센다 ($code)', (tester) async {
      final t = locale.buildSync();
      await _pump(tester, locale, const NewsGate(child: Scaffold()), [
        nameBookProvider.overrideWithValue(const NameBook(lines: {}, routes: {}, operators: {})),
        unseenNewsProvider.overrideWith(
          (ref) async => NewsData(items: const [], names: const {}, changes: [for (var i = 0; i < 9; i++) RideChange(lineId: 'l$i', label: 'L$i', before: 10, after: 12)]),
        ),
      ]);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text(t.news.more(n: 5)), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('연도별 그래프는 12년이 넘으면 가로로 밀어 모든 해를 본다. 처음에는 최근 해다 ($code)', (tester) async {
      final stats = [for (var year = 1998; year <= 2026; year++) YearStat(year: year, km10: year - 1990, rides: 1, newMeters: 100)];
      await _pump(tester, locale, const YearsScreen(), [
        yearlyStatsProvider.overrideWithValue(stats),
        rideDaysProvider.overrideWithValue(const AsyncData(<RideDay>[])),
      ]);
      expect(tester.takeException(), isNull);
      final scroll = find.byKey(const ValueKey('years-scroll'));
      expect(scroll, findsOneWidget);
      Rect bar(String label) => tester.getRect(find.descendant(of: scroll, matching: find.text(label)));
      final view = tester.getRect(scroll);
      // 2026년 막대가 보이고 1998년 막대는 왼쪽 밖이다
      expect(bar('26').right, lessThanOrEqualTo(view.right + 0.5));
      expect(bar('26').left, greaterThanOrEqualTo(view.left));
      expect(bar('98').right, lessThan(view.left));
      await tester.drag(scroll, const Offset(2000, 0));
      await tester.pumpAndSettle();
      expect(bar('98').left, greaterThanOrEqualTo(view.left - 0.5));
      expect(bar('26').left, greaterThan(view.right));
      // 옛 해의 막대도 눌러 그해 숫자를 본다
      await tester.tap(find.descendant(of: scroll, matching: find.text('98')));
      await tester.pumpAndSettle();
      expect(find.text(locale.buildSync().stats.yearLabel(year: 1998)), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('해가 12년 이하면 밀지 않고 화면 폭에 맞춘다 ($code)', (tester) async {
      final stats = [for (var year = 2020; year <= 2026; year++) YearStat(year: year, km10: 10, rides: 1, newMeters: 0)];
      await _pump(tester, locale, const YearsScreen(), [
        yearlyStatsProvider.overrideWithValue(stats),
        rideDaysProvider.overrideWithValue(const AsyncData(<RideDay>[])),
      ]);
      expect(find.byKey(const ValueKey('years-scroll')), findsNothing);
      expect(find.text('20'), findsOneWidget);
      expect(find.text('26'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('폐선 수집: 폐지 해를 모르면 「폐지 연도 미상」, 연대만 알면 그대로 적는다 ($code)', (tester) async {
      final t = locale.buildSync();
      const rides = [
        ClosedRide(lineId: 'l', from: 'a', to: 'b', meters: 1200, closeYear: 1975, closeLabel: '?'),
        ClosedRide(lineId: 'l', from: 'b', to: 'c', meters: 800, closeYear: 1969, closeLabel: '196?'),
        ClosedRide(lineId: 'l', from: 'c', to: 'd', meters: 500, closeYear: 2017, closeLabel: '2017', lastYear: 2015),
      ];
      await _pump(tester, locale, const CollectionScreen(), [
        networkProvider.overrideWithValue(_emptyNetwork),
        nameBookProvider.overrideWithValue(const NameBook(lines: {'l': '시험선'}, routes: {}, operators: {})),
        todayProvider.overrideWithValue('2026-12-04'),
        unitHitsProvider.overrideWith((ref) => Stream.value(const <int, String?>{})),
        riddenNodesProvider.overrideWith((ref) => Stream.value(const <String>{})),
        heldBadgesProvider.overrideWith((ref) async => const <String>{}),
        closedRidesProvider.overrideWith((ref) async => (rides, const {'a': '가', 'b': '나', 'c': '다', 'd': '라'})),
      ]);
      await _tap(tester, find.text(t.collection.closed));
      expect(findShownContaining(t.collection.closedUnknown), findsOneWidget);
      final unknown = tester.widget<Text>(findShownContaining(t.collection.closedUnknown));
      expect(unknown.data, isNot(contains('?')), reason: '「?년 폐지」라고 적지 않는다');
      expect(findShownContaining(t.collection.closedYear(year: '196?')), findsOneWidget, reason: '연대만 알면 그대로다');
      expect(findShownContaining(t.collection.closedYear(year: '2017')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  test('격리 사본은 작업 격리에서 읽는다. 원본 파일은 그대로다', () async {
    final dir = Directory.systemTemp.createTempSync('salvage-off-main');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/user.sqlite');
    final db = UserDb(openDirect(file));
    final store = RecordStore(db, interpreter: RideInterpreter(_emptyNetwork), now: () => 5000);
    await store.apply(Change(before: const [], after: [_ride('a'), _ride('b'), _ride('c', deletedAt: 9)]));
    await db.customStatement('PRAGMA wal_checkpoint(TRUNCATE)');
    await db.close();
    final quarantined = UserDbFile(file, quarantine: Directory('${dir.path}/quarantine'))..moveToQuarantine(1000);
    final copies = quarantined.openCopies;
    final before = {for (final part in copies.single.files) part.path: part.readAsBytesSync()};

    final got = await salvageOffMain(copies);
    expect(got.unreadable, isEmpty);
    expect(got.contents.rides.map((ride) => (ride.id, ride.isDeleted)), unorderedEquals([('a', false), ('b', false), ('c', true)]));
    expect(got.contents.rides.firstWhere((ride) => ride.id == 'a').legs.single.lineLabel, '시험선');
    final after = {for (final part in quarantined.openCopies.single.files) part.path: part.readAsBytesSync()};
    expect(after.keys, before.keys);
    for (final path in before.keys) {
      expect(after[path], before[path], reason: path);
    }
  });

  test('실제 판: 미리보기는 그날 이름으로 풀리고, 폴더 없이도 스냅샷을 남겨 병합을 되돌린다', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    // 백업 폴더를 고르지 않은 기기
    const channel = MethodChannel('app.noriori/backup_folder');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async => null);
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null),
    );
    final dir = Directory.systemTemp.createTempSync('merge-retention');
    Network? loaded;
    var clock = DateTime.now().millisecondsSinceEpoch;
    final outcome = await ColdStart(
      paths: StorePaths(dir),
      assets: _FileAssets(),
      appBuild: 19,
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
    final reader = PackReader(session.db);
    final book = await reader.nameBook();

    // 본선이 있는 노선 2개. 끝에서 끝까지와, 끝에서 가운데까지
    final picked = <({String line, String route, List<String> nodes})>[];
    for (final lineId in book.lines.keys.toList()..sort()) {
      if (picked.length == 2) break;
      final mains = network.routesOfLine(lineId).where((r) => network.routes[r]!.role == 'main');
      if (mains.isEmpty) continue;
      final shown = [for (final stop in network.stops(mains.first)) if (network.isShown(stop.node)) stop.node];
      if (shown.length < 4) continue;
      final probe = Ride(
        rideId: const RideId('probe'),
        legs: [
          RideLeg(seq: 0, lineId: LineId(lineId), routeId: RouteId(mains.first), fromNode: NodeId(shown.first), toNode: NodeId(shown.last), lineLabel: '', fromLabel: '', toLabel: ''),
        ],
        datasetVersion: 'e',
        createdAt: 1,
        updatedAt: 1,
        deviceId: 'd',
      );
      if (interpretRideIsolated(RideInterpreter(network), probe).status != ResolveStatus.ok) continue;
      picked.add((line: lineId, route: mains.first, nodes: shown));
    }
    expect(picked, hasLength(2));
    Ride ride(String id, int which, {required String to, String? note}) => Ride(
          rideId: RideId(id),
          legs: [
            RideLeg(
              seq: 0,
              lineId: LineId(picked[which].line),
              routeId: RouteId(picked[which].route),
              fromNode: NodeId(picked[which].nodes.first),
              toNode: NodeId(to),
              // 저장된 이름은 일부러 틀리게 둔다. 화면은 판의 이름으로 푼다
              lineLabel: '저장된 노선',
              fromLabel: '저장된 출발',
              toLabel: '저장된 도착',
            ),
          ],
          datasetVersion: session.pack.edition,
          createdAt: 1000,
          updatedAt: 0,
          deviceId: 'd',
          note: note,
        );
    await session.records.apply(
      Change(
        before: const [],
        after: [
          ride('keep', 0, to: picked[0].nodes.last, note: '내 기록'),
          ride('gone', 1, to: picked[1].nodes.last),
        ],
      ),
    );
    final before = await session.records.snapshot();

    final container = ProviderContainer(
      overrides: [
        sessionProvider.overrideWithValue(session),
        networkProvider.overrideWithValue(network),
        nameBookProvider.overrideWithValue(book),
        packReaderProvider.overrideWithValue(reader),
        nowProvider.overrideWithValue(() => clock),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(backupControllerProvider, (_, _) {});
    addTearDown(sub.close);
    final backup = container.read(backupControllerProvider.notifier);
    await pumpEventQueue();
    expect(container.read(backupControllerProvider).folder, isNull);

    // 시각이 더 늦은 파일: keep은 도착역과 메모가 바뀌고, gone은 삭제 표시이고, 새 기록이 하나 온다
    clock += 1000;
    final middle = picked[0].nodes[picked[0].nodes.length ~/ 2];
    final incoming = BackupContents(
      trips: const [],
      rides: [
        ride('keep', 0, to: middle, note: '덮는 값').stamped(clock + 50000) as Ride,
        ride('gone', 1, to: picked[1].nodes.last).stamped(clock + 50000).withDeletedAt(clock) as Ride,
        ride('new', 1, to: picked[1].nodes[1]).stamped(clock) as Ride,
      ],
      visits: const [],
    );
    final offer = await backup.offerContents(incoming);
    expect((offer.preview.added, offer.preview.changed, offer.preview.deleted, offer.preview.revived), (1, 1, 1, 0));
    expect(offer.asksFirst, isTrue);
    // 지금 기록에 ID가 남은 기기의 파일이다
    expect(offer.preview.unseenDevices, 0);
    // 처음 보는 기기에서 만든 기록이 든 파일은 그렇게 센다. 이 기기의 사본에서 살린 기록은 세지 않는다 (보안 점검 S06)
    final foreign = BackupContents(
      trips: const [],
      rides: [
        Ride(
          rideId: const RideId('theirs'),
          legs: ride('x', 1, to: picked[1].nodes[1]).legs,
          datasetVersion: session.pack.edition,
          createdAt: 1000,
          updatedAt: clock,
          deviceId: '다른 기기',
        ),
      ],
      visits: const [],
    );
    final strange = await backup.offerContents(foreign);
    expect((strange.preview.unseenDevices, strange.preview.added, strange.asksFirst), (1, 1, false));
    expect((await backup.offerContents(foreign, foreign: false)).preview.unseenDevices, 0);
    final changed = offer.rows.first;
    // 기록 목록과 같은 규칙이다: 날짜 모름이면 그 구간을 탈 수 있던 마지막 날의 이름이다
    Future<Map<String, String>> namesOf(String to) => reader.nodeNames([picked[0].nodes.first, to],
        lineId: picked[0].line, date: RideInterpreter(network).ride(ride('keep', 0, to: to)).effectiveHi);
    final names = {...await namesOf(middle), ...await namesOf(picked[0].nodes.last)};
    expect(changed.title, book.lines[picked[0].line], reason: '저장된 글자가 아니라 판의 노선 이름이다');
    expect(changed.span, '${names[picked[0].nodes.first]} → ${names[picked[0].nodes.last]}');
    final to = changed.changes.firstWhere((change) => change.field == DiffField.to);
    expect((to.before, to.after), (names[picked[0].nodes.last], names[middle]));
    final distance = changed.changes.firstWhere((change) => change.field == DiffField.distance);
    expect(distance.before, endsWith(' km'));
    expect(distance.after, isNot(distance.before));
    expect(offer.rows.last.effect, MergeEffect.deleted);
    expect(offer.rows.last.title, book.lines[picked[1].line]);

    // 병합: 고른 폴더가 없으므로 스냅샷은 앱 안 폴더에 남는다
    final merged = await backup.commit(offer) as RestoreMerged;
    expect(merged.taken, 3);
    expect(merged.snapshot, isNotNull);
    expect(await session.premergeFolder.names(), [merged.premerge]);
    expect(StorePaths(dir).outsideOsBackup.map((d) => d.path), contains(StorePaths(dir).premerge.path));
    expect((await session.records.ride(const RideId('keep')))!.note, '덮는 값');
    expect((await session.records.ride(const RideId('gone')))!.isDeleted, isTrue);

    // 되돌리기: 스냅샷 목록에서 골라 미리보기를 보고 되돌린다
    clock += 1000;
    final entry = (await backup.snapshots()).single;
    expect((entry.name, entry.rideCount), (merged.premerge, 2));
    final revert = (await backup.offerRevert(entry))!;
    expect(revert.revert, isTrue);
    expect((revert.preview.added, revert.preview.changed, revert.preview.deleted, revert.preview.revived), (0, 1, 1, 1));
    final undone = await backup.commit(revert) as RestoreMerged;
    expect(undone.snapshot, isNotNull, reason: '되돌리기 직전의 기록도 남긴다');
    final keep = (await session.records.ride(const RideId('keep')))!;
    expect((keep.note, keep.legs.single.toNode.value), ('내 기록', picked[0].nodes.last));
    expect((await session.records.ride(const RideId('gone')))!.isDeleted, isFalse);
    expect((await session.records.ride(const RideId('new')))!.isDeleted, isTrue);
    expect(await backup.snapshots(), hasLength(2));
    // 속인 파일과 옛 기록을 다시 합쳐도 되돌린 값이 남는다
    expect(await session.records.merge(incoming), 0);
    expect(await session.records.merge(before), 0);

    // 180일이 지나면 스냅샷을 지운다
    clock += keepDays * 24 * 60 * 60 * 1000;
    await backup.tidyKept();
    expect(await backup.snapshots(), isEmpty);
  }, skip: _skip);
}
