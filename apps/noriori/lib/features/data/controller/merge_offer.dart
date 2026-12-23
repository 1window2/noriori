import 'dart:isolate';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import '../../../app/record_names.dart';

export 'package:noriori_core/noriori_core.dart' show DiffField, MergeEffect, MergePreview;
export 'package:noriori_store/noriori_store.dart' show QuarantineCopy, Salvaged, SnapshotEntry;

/// 미리보기 한 줄이 가리키는 것.
enum PreviewKind { ride, visit, trip }

/// 달라지는 칸 하나. 날짜는 입력 원문이고 나머지는 화면에 그대로 쓰는 글자다.
final class PreviewChange {
  const PreviewChange(this.field, {this.before, this.after});

  final DiffField field;
  final String? before;
  final String? after;
}

/// 이름을 푼 「바뀜·삭제됨」 한 줄 (docs/research/audit9-2-app-retention-design.md §3.1).
final class PreviewRow {
  const PreviewRow({
    required this.effect,
    required this.kind,
    required this.title,
    this.date,
    this.span,
    this.changes = const [],
  });

  final MergeEffect effect;
  final PreviewKind kind;

  /// 그날의 노선 이름, 역 이름, 여정 이름.
  final String title;

  /// 날짜 입력 원문. 날짜 모름이면 null이다.
  final String? date;

  /// 출발역 → 도착역. 기록에만 있다.
  final String? span;
  final List<PreviewChange> changes;
}

/// 병합이나 되돌리기를 하기 전에 화면에 보여 줄 것. 확인을 받은 뒤 그대로 넘겨 실행한다.
final class MergeOffer {
  const MergeOffer({required this.contents, required this.preview, required this.rows, this.revert = false});

  /// 병합할 내용. 되돌리기면 되돌아갈 스냅샷이다.
  final BackupContents contents;
  final MergePreview preview;
  final List<PreviewRow> rows;

  /// 되돌리기인가. 되돌리기는 달라지는 것이 적어도 늘 확인을 받는다.
  final bool revert;

  bool get asksFirst => revert || preview.asksFirst;
}

/// 격리 사본을 작업 격리에서 읽는다. 파일 복사와 SQLite 읽기가 화면을 멈추지 않게 한다.
Future<Salvaged> salvageOffMain(List<QuarantineCopy> copies) =>
    Isolate.run(() => const QuarantineSalvage().read(copies));

/// 미리보기의 기록을 그날 이름으로 푼다. 화면이 쓰는 풀이 그대로이고, 판에 없는 ID는 저장된 이름 글자를 쓴다.
Future<List<PreviewRow>> namePreviewRows(Ref ref, MergePreview preview) async {
  final diffs = preview.diffs;
  if (diffs.isEmpty) return const [];
  // 바뀌는 기록은 앞뒤 두 이름이다
  final names = (await ref.read(recordNamesProvider)([
    for (final diff in diffs) ...[diff.before, if (diff.effect == MergeEffect.changed) diff.after],
  ]))
      .iterator;
  RecordName next() => (names..moveNext()).current;
  String line(RecordName name) => name.lines.join(' · ');

  String? km(int? km10) => km10 == null ? null : '${kmLabel(km10 * 100)} km';
  final rows = <PreviewRow>[];
  for (final diff in diffs) {
    final was = next();
    final will = diff.effect == MergeEffect.changed ? next() : was;
    switch ((diff.before, diff.after)) {
      case (final Ride before, final Ride after):
        rows.add(
          PreviewRow(
            effect: diff.effect,
            kind: PreviewKind.ride,
            title: line(was),
            date: before.dateInput,
            span: '${was.from} → ${was.to}',
            changes: [
              for (final field in diff.fields)
                switch (field) {
                  DiffField.date => PreviewChange(field, before: before.dateInput, after: after.dateInput),
                  DiffField.line => PreviewChange(field, before: line(was), after: line(will)),
                  DiffField.from => PreviewChange(field, before: was.from, after: will.from),
                  DiffField.to => PreviewChange(field, before: was.to, after: will.to),
                  DiffField.distance => PreviewChange(field, before: km(diff.km10Before), after: km(diff.km10After)),
                  _ => PreviewChange(field),
                },
            ],
          ),
        );
      case (final Visit before, final Visit after):
        rows.add(
          PreviewRow(
            effect: diff.effect,
            kind: PreviewKind.visit,
            title: was.from,
            date: before.dateInput,
            changes: [
              for (final field in diff.fields)
                switch (field) {
                  DiffField.date => PreviewChange(field, before: before.dateInput, after: after.dateInput),
                  DiffField.from => PreviewChange(field, before: was.from, after: will.from),
                  _ => PreviewChange(field),
                },
            ],
          ),
        );
      case (final Trip before, final Trip after):
        rows.add(
          PreviewRow(
            effect: diff.effect,
            kind: PreviewKind.trip,
            title: before.title,
            changes: [
              for (final field in diff.fields)
                field == DiffField.title
                    ? PreviewChange(field, before: before.title, after: after.title)
                    : PreviewChange(field),
            ],
          ),
        );
      default:
        break;
    }
  }
  return rows;
}
