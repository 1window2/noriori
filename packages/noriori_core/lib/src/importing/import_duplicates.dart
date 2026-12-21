import '../ids.dart';
import '../network/network.dart';
import '../records/record.dart';
import 'csv_import.dart';

/// 중복을 견주는 열쇠: 탄 노선(정렬·중복 제거), 첫 구간의 출발 역, 마지막 구간의 도착 역, 날짜 원문.
/// 역은 묶음 단위(같은 역의 다른 노드는 같다, DESIGN §2.8 B)이고 방향을 가린다 (DESIGN §10.2).
final class RideKey {
  const RideKey({required this.lines, required this.from, required this.to, required this.date});

  final List<String> lines;
  final String from;
  final String to;
  final String? date;

  @override
  bool operator ==(Object other) =>
      other is RideKey && other.from == from && other.to == to && other.date == date && other.lines.join('\n') == lines.join('\n');

  @override
  int get hashCode => Object.hash(lines.join('\n'), from, to, date);

  @override
  String toString() => 'RideKey(${lines.join('+')}, $from→$to, $date)';
}

String _stationKey(Network network, String node) {
  final group = network.data.nodeGroups[node];
  return group == null ? 'n:$node' : 'g:$group';
}

RideKey _key(Network network, Iterable<String> lines, String from, String to, String? date) => RideKey(
      lines: lines.toSet().toList()..sort(),
      from: _stationKey(network, from),
      to: _stationKey(network, to),
      date: date,
    );

/// 저장된 기록의 열쇠. 구간이 없거나 못 맞춘 채 들어간 기록, 또는 redirect로 단일 현재 ID로 옮길 수 없는
/// (분리·묘비·순환) 기록은 견줄 수 없어 null이다.
RideKey? rideKeyOf(Ride ride, Network network) {
  final legs = ride.legs;
  if (legs.isEmpty ||
      legs.any((leg) => leg.lineId.value == unmatchedRef || leg.fromNode.value == unmatchedRef || leg.toNode.value == unmatchedRef)) {
    return null;
  }
  final lines = <String>[];
  for (final leg in legs) {
    final resolved = network.resolveId(leg.lineId.value);
    if (!resolved.usable) return null;
    lines.add(resolved.id);
  }
  final from = network.resolveId(legs.first.fromNode.value);
  final to = network.resolveId(legs.last.toNode.value);
  if (!from.usable || !to.usable) return null;
  return _key(network, lines, from.id, to.id, ride.dateInput);
}

/// 맞춘 행의 열쇠. 나눠 펼친 행은 구간들로 본다.
RideKey rideKeyOfMatch(RowMatched matched, String? dateInput, Network network) => matched.legs.isEmpty
    ? _key(network, [matched.lineId], matched.fromNode, matched.toNode, dateInput)
    : _key(network, [for (final leg in matched.legs) leg.lineId.value], matched.legs.first.fromNode.value,
        matched.legs.last.toNode.value, dateInput);

/// 이미 있는(지우지 않은) 기록 하나. 확인 화면이 중복 후보 옆에 보이는 값만 둔다.
final class ExistingRide {
  const ExistingRide({
    required this.rideId,
    required this.key,
    this.dateInput,
    this.lineLabel = '',
    this.fromLabel = '',
    this.toLabel = '',
    this.importSource,
  });

  final RideId rideId;
  final RideKey key;
  final String? dateInput;
  final String lineLabel;
  final String fromLabel;
  final String toLabel;
  final String? importSource;

  /// 지운 기록과 견줄 수 없는 기록은 null이다.
  static ExistingRide? of(Ride ride, Network network) {
    if (ride.isDeleted) return null;
    final key = rideKeyOf(ride, network);
    if (key == null) return null;
    return ExistingRide(
      rideId: ride.rideId,
      key: key,
      dateInput: ride.dateInput,
      lineLabel: {for (final leg in ride.legs) leg.lineLabel}.join('・'),
      fromLabel: ride.legs.first.fromLabel,
      toLabel: ride.legs.last.toLabel,
      importSource: ride.importSource,
    );
  }
}

/// 열쇠로 이미 있는 기록을 찾는 표.
final class DuplicateIndex {
  DuplicateIndex(this.network, Iterable<ExistingRide> rides) {
    for (final ride in rides) {
      (_byKey[ride.key] ??= []).add(ride);
    }
  }

  final Network network;
  final Map<RideKey, List<ExistingRide>> _byKey = {};

  /// [except]의 ID는 빼고 찾는다. 같은 파일의 같은 행(순번 2 이상)에서 들어온 기록은 서로 중복이 아니다 (DESIGN §10.2).
  List<ExistingRide> find(RideKey key, {Set<String> except = const {}}) => [
        for (final ride in _byKey[key] ?? const <ExistingRide>[])
          if (!except.contains(ride.rideId.value)) ride,
      ];

  /// 맞춘 행과 같은 기록.
  List<ExistingRide> of(ImportRow row, {Set<String> except = const {}}) {
    final result = row.result;
    if (result is! RowMatched) return const [];
    return find(rideKeyOfMatch(result, row.row.dateInput, network), except: except);
  }
}
