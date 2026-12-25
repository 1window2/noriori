import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/widgets/text_rules.dart';
import 'package:noriori/features/data/controller/backup_controller.dart';
import 'package:noriori/features/data/controller/deleted_controller.dart';
import 'package:noriori/features/data/platform/channel_backup_folder.dart';
import 'package:noriori/features/data/ui/blocked_start_screen.dart';
import 'package:noriori/features/data/ui/data_settings_screen.dart';
import 'package:noriori/features/data/ui/restore_screen.dart';
import 'package:noriori/features/settings/ui/data_sources_screen.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import 'shown_text.dart';
import 'whole_words.dart';

// 복원 화면과 그 이웃의 글: 결과 알림은 복원이 바꾼 뒤의 언어로 나오고, 한국어 안내는 낱말 가운데서 줄이 바뀌지 않는다.

const _nothing = BackupContents(trips: [], rides: [], visits: []);

Ride _ride(String id) => Ride(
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
    );

void _stay() {}

/// 합치면서 설정의 언어가 [into]로 바뀌는 백업.
final class _Backup extends BackupController {
  _Backup({this.into, this.outcome = const RestoreMerged(5)});

  final AppLocale? into;
  final RestoreOutcome outcome;

  @override
  BackupState build() => const BackupState(folder: FolderStatus(name: '백업', granted: true));

  @override
  Future<List<BackupCandidate>> candidates() async =>
      const [BackupCandidate(name: 'a.json', state: CandidateState.ready, exportedAt: 1764838800000, rideCount: 7)];

  @override
  Future<List<SnapshotEntry>> snapshots() async => const [];

  @override
  Future<MergeOffer?> offer(String name) async =>
      const MergeOffer(contents: _nothing, preview: MergePreview(added: 5, revived: 1), rows: []);

  @override
  List<QuarantineCopy> get openCopies => const [QuarantineCopy(name: '1764838800000', files: [])];

  @override
  Future<({Salvaged salvaged, MergeOffer offer})> offerSalvage(List<QuarantineCopy> copies) async {
    final contents = BackupContents(trips: const [], rides: [_ride('a'), _ride('b')], visits: const []);
    return (
      salvaged: Salvaged(contents: contents, unreadable: const ['visit'], dropped: 0),
      offer: MergeOffer(contents: contents, preview: const MergePreview(added: 2), rows: const []),
    );
  }

  @override
  Future<RestoreOutcome> commit(MergeOffer offer) async {
    if (into != null) LocaleSettings.setLocaleSync(into!);
    return outcome;
  }
}

Future<void> _pump(WidgetTester tester, AppLocale locale, Widget home, _Backup backup, {double width = 390, double scale = 1}) async {
  tester.view.physicalSize = Size(width, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  LocaleSettings.setLocaleSync(locale);
  await tester.pumpWidget(
    TranslationProvider(
      child: ProviderScope(
        overrides: [
          backupControllerProvider.overrideWith(() => backup),
          osBackupLargeProvider.overrideWith((ref) async => false),
          closedCopiesProvider.overrideWithValue(const []),
          importedFilesProvider.overrideWith((ref) async => const {}),
        ],
        // 앱처럼 언어가 바뀌면 화면 언어도 따라 바뀐다
        child: Builder(
          builder: (context) => MaterialApp(
            theme: appTheme(Brightness.light),
            locale: TranslationProvider.of(context).flutterLocale,
            supportedLocales: AppLocaleUtils.supportedLocales,
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: home,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadAppFont);
  setUp(() {
    LocaleSettings.setLocaleSync(AppLocale.ko);
    addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
  });

  Finder inNotice(Finder finder) => find.descendant(of: find.byType(SnackBar), matching: finder);

  for (final from in AppLocale.values) {
    for (final into in AppLocale.values) {
      final way = '${from.languageCode} → ${into.languageCode}';

      testWidgets('복원이 언어를 바꾸면 결과 알림은 바뀐 언어다 ($way)', (tester) async {
        final (before, after) = (from.buildSync(), into.buildSync());
        final snapshot = SnapshotEntry(folder: LocalBackupFolder(Directory('없는-폴더')), name: premergeName(1), takenAt: 1, rideCount: 1);
        await _pump(tester, from, const RestoreScreen(), _Backup(into: into, outcome: RestoreMerged(6, snapshot: snapshot)));
        await tester.tap(findShown(before.data.fileRows(n: 7)));
        await tester.pumpAndSettle();
        final p = after.data.preview;
        expect(inNotice(findShown('${p.added} 5 · ${p.revived} 1')), findsOneWidget);
        expect(find.widgetWithText(SnackBarAction, p.revert), findsOneWidget);
        expect(inNotice(find.byType(Text)), findsNWidgets(2), reason: '앞 언어의 글이 섞이지 않는다');
        expect(tester.takeException(), isNull);
      });

      testWidgets('살린 기록의 결과 알림도 앞에 붙는 말까지 바뀐 언어다 ($way)', (tester) async {
        final (before, after) = (from.buildSync(), into.buildSync());
        await _pump(tester, from, const RestoreScreen(onFinish: _stay), _Backup(into: into));
        await tester.tap(findShown(before.data.salvage));
        await tester.pumpAndSettle();
        final d = after.data;
        expect(inNotice(findShown([d.salvaged(n: 2), d.salvageUnreadable, '${d.preview.added} 2'].join(' · '))), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('합치지 못한 알림도 그때의 언어다', (tester) async {
    await _pump(tester, AppLocale.en, const RestoreScreen(), _Backup(into: AppLocale.ko, outcome: const RestoreUnsaved()));
    await tester.tap(findShown(AppLocale.en.buildSync().data.fileRows(n: 7)));
    await tester.pumpAndSettle();
    expect(inNotice(findShown(AppLocale.ko.buildSync().data.unsaved)), findsOneWidget);
  });

  group('한국어 안내는 낱말 가운데서 줄이 바뀌지 않는다', () {
    void whole(WidgetTester tester, String at) {
      for (final p in paragraphs(tester)) {
        expect(brokenKoreanWord(p), isNull, reason: at);
      }
      expect(tester.takeException(), isNull, reason: at);
    }

    final screens = <String, Widget Function()>{
      '복원': () => const RestoreScreen(),
      '복원 전용': () => const RestoreScreen(onFinish: _stay),
      '백업·데이터 설정': () => const DataSettingsScreen(),
      '데이터 출처': () => const DataSourcesScreen(),
      '앱 갱신 필요': () => const BlockedStartScreen.update(),
      '복원만 가능': () => BlockedStartScreen.restoreOnly(onAction: () {}),
    };
    for (final MapEntry(key: name, value: build) in screens.entries) {
      testWidgets('$name 화면', (tester) async {
        // 폭마다 줄이 바뀌는 자리가 다르다. 시험에 걸리는 폭 하나가 아니라 휴대전화 폭 모두를 본다
        for (final scale in const [1.0, maxTextScale]) {
          for (var width = 320.0; width <= 430; width += 10) {
            await _pump(tester, AppLocale.ko, build(), _Backup(), width: width, scale: scale);
            whole(tester, '$name $width×$scale');
          }
        }
      });
    }

    testWidgets('복원 안내 「…수정한 쪽 유지」', (tester) async {
      final hint = AppLocale.ko.buildSync().data.restoreHint;
      var wrapped = 0;
      for (var width = 320.0; width <= 430; width += 2) {
        await _pump(tester, AppLocale.ko, const RestoreScreen(), _Backup(), width: width);
        final p = paragraphs(tester).singleWhere((p) => spoken(p.text.toPlainText()) == hint);
        expect(brokenKoreanWord(p), isNull, reason: '$width');
        if (p.size.height > 30) wrapped++;
      }
      expect(wrapped, greaterThan(0), reason: '줄이 바뀌는 폭을 실제로 본다');
    });
  });
}
