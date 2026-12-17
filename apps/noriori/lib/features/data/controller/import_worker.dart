import 'dart:isolate';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart' show uuidV5;

// 가져오기의 무거운 계산을 작업 격리에서 돌린다 (9회차 점검 A10). 행마다 경로를 맞추는 일은 행 수에
// 비례하고, UI 격리에서 돌면 그동안 진행 표시가 멈춘다. core는 순수 Dart라 그대로 옮겨진다.
//
// 모두 최상위 함수다. 컨트롤러의 메서드 안에서 클로저를 만들면 `ref`까지 딸려 가 보낼 수 없다.
// 선로망과 이름표는 보낼 때 복사된다(이 맥에서 30~60 ms, 2026-12-03). 결과는 복사 없이 넘어온다.

/// 바이트를 글자로 풀고 noriori 전체판인지 본다.
Future<({String text, bool full})> decodeCsvOffMain(List<int> bytes) => Isolate.run(() {
      final text = decodeCsvBytes(bytes);
      return (text: text, full: isFullCsv(text));
    });

/// 전체판이 아니면 [FormatException].
Future<BackupContents> parseFullCsvOffMain(String text, {required String deviceId}) =>
    Isolate.run(() => parseFullCsv(text, deviceId: deviceId));

/// 노리츠부시 CSV가 아니면 [FormatException].
Future<CsvFile> parseNoritsubushiCsvOffMain(String text) => Isolate.run(() => parseNoritsubushiCsv(text));

/// 행마다 경로를 맞춘다. [known]은 이미 있는 기록의 ID와 삭제 여부다.
Future<ImportPlan> planImportOffMain(
  CsvFile file, {
  required Network network,
  required ImportNames names,
  required Map<String, bool> known,
  List<ExistingRide> existing = const [],
}) =>
    Isolate.run(() => planImport(file, CsvMatcher(network, names), known, idOf: uuidV5, existing: existing));
