import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart' show userSchemaVersion;

import '../../../app/file_share.dart';
import '../../../app/session_providers.dart';

enum ExportKind { compat, full }

/// 내보낸 결과. CP932에 없는 글자가 있으면 UTF-8로 저장했다고 알린다.
final class ExportDone {
  const ExportDone({required this.name, required this.fellBack, this.plannedSkipped = 0});

  final String name;
  final bool fellBack;

  /// 호환판에서 뺀 예정 기록의 수. 노리츠부시는 모든 행을 탄 기록으로 센다.
  final int plannedSkipped;
}

final exportCommandsProvider = Provider<ExportCommands>(ExportCommands.new);

/// 내보내는 중인 것(없으면 null). 끝날 때까지 내보내기 단추가 다시 눌리지 않는다:
/// 겹쳐 돌면 뒤의 것이 앞의 공유 파일을 지우고 공유 창을 또 띄운다.
final exportBusyProvider = NotifierProvider<ExportBusy, Object?>(ExportBusy.new);

final class ExportBusy extends Notifier<Object?> {
  @override
  Object? build() => null;

  /// 이미 내보내는 중이면 [work]를 부르지 않고 false를 준다.
  Future<bool> run(Object what, Future<void> Function() work) async {
    if (state != null) return false;
    state = what;
    try {
      await work();
      return true;
    } finally {
      state = null;
    }
  }
}

/// CSV를 OS 공유 시트로 내보낸다 (DESIGN §10.3).
final class ExportCommands {
  const ExportCommands(this._ref);

  final Ref _ref;

  Future<ExportDone> export(ExportKind kind) async {
    final session = _ref.read(sessionProvider);
    final names = await _ref.read(packReaderProvider).exportNames();
    final contents = await session.records.snapshot();
    final exporter = CsvExporter(_ref.read(networkProvider), names);
    final today = _ref.read(todayProvider);
    final bytes = switch (kind) {
      ExportKind.compat => compatBytes(exporter.compat(contents.rides, today: today)),
      ExportKind.full => fullBytes(exporter.full(contents)),
    };
    final skipped = kind == ExportKind.compat ? plannedCount(contents.rides, today: today) : 0;
    final day = today.replaceAll('-', '');
    final name = 'noriori-${kind.name}-$day.csv';
    await _ref.read(fileShareProvider).share(name, Uint8List.fromList(bytes.bytes));
    return ExportDone(name: name, fellBack: bytes.fellBack, plannedSkipped: skipped);
  }

  /// 자동 백업과 같은 파일을 지금 만들어 보낸다 (ARCHITECTURE §3.7).
  Future<void> exportBackup() async {
    final session = _ref.read(sessionProvider);
    final at = _ref.read(nowProvider)();
    final text = BackupFile(
      header: BackupHeader(
        userVersion: userSchemaVersion,
        edition: session.pack.edition,
        appBuild: session.appBuild,
        exportedAt: at,
      ),
      contents: await session.records.snapshot(),
    ).encode();
    await _ref
        .read(fileShareProvider)
        .share('${BackupHeader.namePrefix}$at.json', Uint8List.fromList(utf8.encode(text)));
  }
}
