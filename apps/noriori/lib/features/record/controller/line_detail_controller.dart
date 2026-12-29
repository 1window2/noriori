import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/session_providers.dart';
import '../../../app/shown_name.dart';

/// 노선 상세의 세로 노선도. 탄 단위가 바뀌면 다시 그린다.
/// 1950년 전에 끝난 역은 기록 화면의 「옛 역·노선도 표시」를 따른다 (DisplayRules.visible과 같은 조건, 10-2회차 D4)
final lineDiagramProvider = Provider.autoDispose.family<AsyncValue<LineDiagram>, String>(
  (ref, lineId) => ref.watch(unitHitsProvider).whenData(
        (hits) => lineDiagram(
          ref.watch(networkProvider),
          lineId,
          hits: hits,
          today: ref.watch(todayProvider),
          carryover: ref.watch(carryoverProvider),
          showArchive: ref.watch(displayOptionsProvider.select((options) => options.showClosed && options.showArchive)),
        ),
      ),
);

/// 노선도의 역 이름.
final lineStopNamesProvider = FutureProvider.autoDispose.family<Map<String, String>, String>((ref, lineId) {
  final network = ref.watch(networkProvider);
  final nodes = {
    for (final routeId in network.routesOfLine(lineId))
      for (final stop in network.stops(routeId)) stop.node,
  };
  return ref.watch(packReaderProvider).nodeNames(nodes, lineId: lineId);
});

/// 구간 전환의 결과. 화면은 이 값으로 안내만 고른다.
sealed class SectionEdit {
  const SectionEdit();
}

final class SectionOff extends SectionEdit {
  const SectionOff(this.change, this.rides);

  final Change change;

  /// 영향 건수 (DESIGN §8.2).
  final int rides;
}

final class SectionOn extends SectionEdit {
  const SectionOn(this.change, {required this.restored});

  final Change change;
  final bool restored;
}

final class SectionRefused extends SectionEdit {
  const SectionRefused(this.reason);

  /// null이면 켤 수 없는 구간이다.
  final CutBlock? reason;
}

final class SectionUntouched extends SectionEdit {
  const SectionUntouched();
}

/// 구간 끄기가 고칠 것. 저장하지 않고 센 값이다. 노선 전체를 지우기 전에 묻는 창이 쓴다 (DESIGN §8.2 삭제 확인).
final class SectionOffPreview {
  const SectionOffPreview({required this.rides, required this.trimmed, this.stopped});

  /// 고칠 기록. [SectionCommands.turnOff]의 `only`에 그대로 넘기면 보여 준 것만 지운다.
  final Set<RideId> rides;

  /// 그 가운데 끄는 구간만 잘리고 나머지 구간이 남는 기록의 수. 다른 기록은 통째로 지워진다.
  final int trimmed;

  /// 끌 수 없거나 끌 것이 없으면 그 결과다. 이때는 묻지 않는다.
  final SectionEdit? stopped;
}

final sectionCommandsProvider = Provider<SectionCommands>((ref) => SectionCommands(ref));

/// 노선 상세에서 그 자리에서 고치는 명령 (DESIGN §8.2).
final class SectionCommands {
  const SectionCommands(this._ref);

  final Ref _ref;

  String _id() => newUuid(_ref.read(nowProvider)());

  /// 덮는 기록을 전부 자른다. 하나라도 막히면 아무것도 고치지 않는다. [only]가 있으면 그 기록만 자른다.
  /// [whole]이면 노선 전체 삭제다: 이 노선에서만 탔지만 어느 구간도 칠하지 못한 기록(확인 필요 등)도 지운다.
  Future<SectionEdit> turnOff(String lineId, Iterable<DiagramSection> sections, {Set<RideId>? only, bool whole = false}) async {
    final (:before, :after, :cut, trimmed: _, :stopped) = await _cut(lineId, sections, only: only, whole: whole);
    if (stopped != null) return stopped;
    final change = await _ref.read(sessionProvider).records.apply(Change(before: before, after: after));
    return SectionOff(change, cut.length);
  }

  /// [turnOff]가 무엇을 고칠지 미리 본다.
  Future<SectionOffPreview> previewOff(String lineId, Iterable<DiagramSection> sections, {bool whole = false}) async {
    final cut = await _cut(lineId, sections, whole: whole);
    return SectionOffPreview(rides: cut.cut, trimmed: cut.trimmed, stopped: cut.stopped);
  }

  /// [cut]은 자르거나 지우는 기록이다. 바뀌는 행에는 만든 시각만 옮긴 이웃 조각([CutDone.moved])도 들어 더 많을 수 있다.
  Future<({List<Ride> before, List<Ride> after, Set<RideId> cut, int trimmed, SectionEdit? stopped})> _cut(
    String lineId,
    Iterable<DiagramSection> sections, {
    Set<RideId>? only,
    bool whole = false,
  }) async {
    const nothing = (before: <Ride>[], after: <Ride>[], cut: <RideId>{}, trimmed: 0, stopped: SectionUntouched());
    final session = _ref.read(sessionProvider);
    final network = _ref.read(networkProvider);
    final units = {
      for (final section in sections) ...section.units,
    };
    final ids = units.isEmpty ? const <RideId>{} : await _ref.read(recordQueriesProvider).ridesCovering(units, carryover: _ref.read(carryoverProvider), today: _ref.read(todayProvider));
    final found = await session.records.ridesOf([
      for (final id in ids)
        if (only == null || only.contains(id)) id,
    ]);
    final rides = [for (final id in ids) ?found[id]];
    if (rides.isEmpty && !whole) return nothing;
    final interpreter = RideInterpreter(network);
    final nodes = {
      for (final ride in rides)
        for (final expansion in interpreter.expansions(ride)) ...expansion.nodes,
    };
    final names = await _ref.read(packReaderProvider).nodeNames(nodes, lineId: lineId);
    final now = _ref.read(nowProvider)();
    final before = <RideId, Ride>{};
    final after = <RideId, Ride>{};
    final cut = <RideId>{};
    var trimmed = 0;
    for (final was in rides) {
      // 앞에서 나눈 기록이 이 기록의 만든 시각을 옮겼거나 그 이웃 조각일 수 있다. 지금까지 바꾼 값 위에서 자른다
      final ride = after[was.rideId] ?? was;
      final kin = [
        for (final row in await session.records.cutKin(ride))
          if (!after.containsKey(row.rideId)) row,
        for (final row in after.values)
          if (isCutKin(ride, row)) row,
      ];
      final outcome = cutSection(
        ride,
        network,
        offUnits: units,
        carryover: _ref.read(carryoverProvider),
        nameOf: (node) => nameIn(names, node),
        newId: _id,
        now: now,
        kin: kin,
      );
      switch (outcome) {
        case CutMissed():
          break;
        case CutBlocked(:final reason):
          return (before: const <Ride>[], after: const <Ride>[], cut: const <RideId>{}, trimmed: 0, stopped: SectionRefused(reason));
        case CutDone(after: final pieces, :final moved):
          cut.add(was.rideId);
          before.putIfAbsent(was.rideId, () => was);
          for (final piece in pieces) {
            after[piece.rideId] = piece;
          }
          for (final row in moved) {
            // 이번에 새로 만든 조각은 바꾸기 전 값이 없다
            if (!after.containsKey(row.before.rideId)) before[row.before.rideId] = row.before;
            after[row.before.rideId] = row.after;
          }
          if (pieces.any((piece) => !piece.isDeleted)) trimmed++;
      }
    }
    if (whole) {
      // 확인 필요 기록은 구간을 칠하지 않아 위에서 잡히지 않는다. 「이 노선의 기록」에는 세므로 두면 다 지웠는데도 목록에 남는다.
      // 다른 노선까지 이어진 기록은 잘라 낼 자리를 몰라 그대로 둔다. 구간을 칠한 기록은 위에서 다 다뤘으므로 여기서 지우지 않는다: 이관 앞 노선으로
      // 적힌 채 이관 뒤 노선을 칠한 기록(江差線으로 적힌 2020년 道南いさりび鉄道線)은 이 노선의 기록이 아니다
      final today = _ref.read(todayProvider);
      final rest = [
        for (final id in await _ref.read(recordQueriesProvider).watchRideIdsForLine(lineId).first)
          if (!cut.contains(id) && (only == null || only.contains(id))) id,
      ];
      final found = await session.records.ridesOf(rest);
      for (final id in rest) {
        final was = found[id];
        if (was == null || was.isDeleted || isPlannedInput(was.dateInput, today) || was.legs.any((leg) => leg.lineId.value != lineId)) continue;
        if (interpreter.ride(was).edges.isNotEmpty) continue;
        cut.add(id);
        before.putIfAbsent(id, () => was);
        after[id] = was.withDeletedAt(now) as Ride;
      }
    }
    if (cut.isEmpty) return nothing;
    return (before: [...before.values], after: [...after.values], cut: cut, trimmed: trimmed, stopped: null);
  }

  /// 안 탄 구간을 켠다. 이어진 구간마다 삭제 조각을 되살리거나 날짜 없는 기록을 만든다.
  Future<SectionEdit> turnOn(String lineId, Iterable<DiagramSection> sections) async {
    final session = _ref.read(sessionProvider);
    final network = _ref.read(networkProvider);
    final deleted = await session.records.deletedRides();
    final joined = joinSections(sections);
    final names = await _ref.read(packReaderProvider).nodeNames(
      {
        for (final section in joined) ...[section.from, section.to, for (final id in section.edges) ...[network.edges[id]!.from, network.edges[id]!.to]],
      },
      lineId: lineId,
    );
    final deviceId = await _ref.read(deviceIdProvider.future);
    final book = _ref.read(nameBookProvider);
    final now = _ref.read(nowProvider)();
    final before = <UserRecord>[];
    final after = <UserRecord>[];
    for (final section in joined) {
      final found = restorableRide(
        deleted,
        section.units,
        network: network,
        today: _ref.read(todayProvider),
        carryover: _ref.read(carryoverProvider),
      );
      if (found != null) {
        before.add(found);
        after.add(found.withDeletedAt(null));
        continue;
      }
      final made = sectionRide(
        network,
        section,
        id: RideId(_id()),
        lineLabel: nameOr(book.lines[lineId], lineId),
        stationLabel: (node) => nameOr(names[node], node),
        datasetVersion: session.pack.edition,
        deviceId: deviceId,
        now: now,
      );
      if (made == null) return const SectionRefused(null);
      after.add(made);
    }
    final change = await session.records.apply(Change(before: before, after: after));
    return SectionOn(change, restored: before.length == after.length);
  }
}
