import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import 'session_providers.dart';
import 'shown_name.dart';

/// 기록에 적힌 노선·역의 지금 언어 이름. 기록에는 저장할 때 언어의 이름표가 남아 있어, 그대로 내면 언어를 바꿔도 옛 언어로 보인다.
///
/// 규칙은 기록 목록과 같다(`PackReader.currentNames`): 그날의 이름이고, 판에 없는 ID만 저장된 이름표다. 저장된 값은 고치지 않는다.
/// 삭제한 기록·가져오기의 중복·병합 미리보기·역 방문이 같이 쓴다.
typedef RecordName = ({
  /// 구간마다의 노선(겹치는 이름은 한 번). 역 방문은 비어 있다.
  List<String> lines,

  /// 탄 역. 역 방문이면 그 역이다.
  String from,

  /// 내린 역. 역 방문은 빈 글이다.
  String to,
});

/// [records]와 같은 차례의 이름. 기록과 역 방문만 이름이 있고, 여정 등은 빈 글이다.
Future<List<RecordName>> recordNames(PackReader reader, Network network, List<UserRecord> records) async {
  final interpreter = RideInterpreter(network);
  // 기록은 구간마다 한 줄이다. 두 끝 역은 첫 줄에 싣는다
  final legs = <RideSummary>[];
  final visits = <({String node, String label, String? date})>[];
  for (final record in records) {
    switch (record) {
      case Ride():
        legs.addAll(_legSummaries(interpreter, record));
      case Visit(:final nodeId, :final nodeLabel, :final dateInput):
        final day = dateInput == null ? null : network.rideDate(DateSpan.parse(dateInput));
        visits.add((node: nodeId.value, label: nodeLabel, date: day?.lo));
      default:
        break;
    }
  }
  final named = (legs.isEmpty ? const <RideSummary>[] : await reader.currentNames(legs)).map(shownRide).iterator;
  final stations = (await visitNames(reader, visits)).iterator;
  return [
    for (final record in records)
      switch (record) {
        Ride(:final legs) when legs.isNotEmpty => () {
            final rows = [for (final _ in legs) (named..moveNext()).current];
            return (lines: {for (final row in rows) row.lineLabel}.toList(), from: rows.first.fromLabel, to: rows.first.toLabel);
          }(),
        Visit() => (lines: const <String>[], from: (stations..moveNext()).current, to: ''),
        _ => (lines: const <String>[], from: '', to: ''),
      },
  ];
}

/// 역 방문마다 그날의 역 이름.
Future<List<String>> visitNames(PackReader reader, List<({String node, String label, String? date})> visits) async {
  if (visits.isEmpty) return const [];
  final names = await reader.nodeNamesFor([for (final visit in visits) (ids: [visit.node], lineId: null, date: visit.date)]);
  return [for (final (i, visit) in visits.indexed) names[i][visit.node] ?? savedName(visit.label, visit.node)];
}

/// 구간마다 목록 한 줄의 값. 노선은 그날 펼친 노선이다(이관 뒤 기록은 이관받은 노선).
List<RideSummary> _legSummaries(RideInterpreter interpreter, Ride ride) {
  final legs = ride.legs;
  if (legs.isEmpty) return const [];
  final derived = interpretRideIsolated(interpreter, ride);
  // 그날 노선이 바뀌는 구간은 해석이 여럿으로 나뉜다. 구간마다 제 첫 해석을 본다
  final split = legs.length > 1 && derived.legs.length > legs.length ? interpreter.expansions(ride) : null;
  LegDerived? found(int i) =>
      derived.legs.elementAtOrNull(split == null ? i : split.take(i).fold(0, (sum, expansion) => sum + expansion.legs.length));
  return [
    for (final (i, leg) in legs.indexed)
      RideSummary(
        rideId: ride.rideId,
        status: derived.status,
        lineLabel: leg.lineLabel,
        fromLabel: legs.first.fromLabel,
        toLabel: legs.last.toLabel,
        lineId: (found(i)?.lineId ?? leg.lineId).value,
        shownLineId: found(i)?.shownLineId?.value,
        fromNode: i == 0 ? legs.first.fromNode.value : null,
        toNode: i == 0 ? legs.last.toNode.value : null,
        date: derived.date,
        dateInput: ride.dateInput,
        effectiveHi: derived.effectiveHi,
      ),
  ];
}

typedef VisitNaming = Future<List<String>> Function(List<({String node, String label, String? date})> visits);

/// 역 방문 목록이 이름을 묻는 자리.
final visitNamesProvider = Provider<VisitNaming>((ref) {
  final reader = ref.watch(packReaderProvider);
  return (visits) => visitNames(reader, visits);
});

/// 화면이 기록 이름을 묻는 자리.
final recordNamesProvider = Provider<Future<List<RecordName>> Function(List<UserRecord>)>((ref) {
  final reader = ref.watch(packReaderProvider);
  final network = ref.watch(networkProvider);
  return (records) => recordNames(reader, network, records);
});
