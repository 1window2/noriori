import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import '../../../app/session_providers.dart';

export 'package:noriori_store/noriori_store.dart' show RideSummary, VisitSummary;

/// 이름은 지금 판의 값이다. 표기를 정정하면 옛 기록에도 보인다.
final rideListProvider = rideSummariesProvider;

/// 수정 화면이 여는 기록.
final rideProvider = FutureProvider.autoDispose.family<Ride?, String>(
  (ref, id) => ref.watch(sessionProvider).records.ride(RideId(id)),
);

/// 이어 탄 기록 묶음의 살아 있는 하위(묶음 차례: seq, 만든 시각, ID). 기록 수정의 하위 규칙과 전체 수정이 쓴다
/// (DESIGN §6.1). 기록이 바뀌면 다시 읽는다.
final journeyMembersProvider = FutureProvider.autoDispose.family<List<Ride>, String>((ref, journeyId) async {
  ref.watch(lastChangeProvider);
  final rides = await ref.watch(sessionProvider).records.ridesInJourney(RideId(journeyId));
  return rides..sort(compareJourneyMembers);
});

/// 기록 수정 화면의 고치는 중인 구간과 탑승일. 값으로 같아야 한다: 화면이 그릴 때마다 새 기록을 만들어도 같은 열쇠다.
typedef DraftStopsKey = (String? dateInput, String legsKey);

/// 구간 하나를 열쇠 글로 적는 칸 구분. ID에 나오지 않는 글자다.
const _field = '\u0001';
const _leg = '\u0002';

/// [legs]의 열쇠 글. 계통·두 끝·방향·경로 답을 적는다. 이름은 넣지 않는다(펼치기에 들지 않는다).
String draftLegsKey(List<RideLeg> legs) => [
      for (final leg in legs)
        [
          leg.lineId.value,
          leg.routeId.value,
          leg.fromNode.value,
          leg.toNode.value,
          leg.direction ?? '',
          leg.resolveAsOf ?? '',
          leg.resolveUnknown ? '1' : '',
        ].join(_field),
    ].join(_leg);

/// [draftLegsKey]를 구간으로 되돌린 것. 이름은 없다.
List<RideLeg> draftLegsOf(String key) => [
      if (key.isNotEmpty)
        for (final (seq, raw) in key.split(_leg).indexed)
          switch (raw.split(_field)) {
            [final line, final route, final from, final to, final direction, final asOf, final unknown] => RideLeg(
                seq: seq,
                lineId: LineId(line),
                routeId: RouteId(route),
                fromNode: NodeId(from),
                toNode: NodeId(to),
                direction: direction.isEmpty ? null : direction,
                resolveAsOf: asOf.isEmpty ? null : asOf,
                resolveUnknown: unknown.isNotEmpty,
                lineLabel: '',
                fromLabel: '',
                toLabel: '',
              ),
            _ => throw FormatException('구간 열쇠', raw),
          },
    ];

/// 구간 위의 역 하나: 그날 이름과, 그날 있던 역인가([presentOn]).
typedef DraftStop = ({String name, bool present});

/// 고치는 중인 구간 위의 표시 역. `여기서 환승`을 고른다. 구간이나 탑승일을 바꾸면 다시 구한다.
/// 그날 없던 역도 표시만 달아 준다: 이미 고른 역이면 화면이 보여 풀 수 있게 한다. 날짜를 모르면 [stopDay]의 역이다.
final draftStopsProvider = FutureProvider.autoDispose.family<Map<String, DraftStop>, DraftStopsKey>((ref, key) async {
  final (dateInput, legsKey) = key;
  final network = ref.watch(networkProvider);
  final draft = Ride.draft(legs: draftLegsOf(legsKey), dateInput: dateInput);
  final day = stopDay(network, storedJourney(network, draft.legs, date: dateInput, seams: false), today: ref.watch(todayProvider));
  final nodes = <({String node, bool present})>[];
  for (final (i, expansion) in RideInterpreter(network).expansions(draft).indexed) {
    final routes = {network.resolveId(draft.legs[i].routeId.value).id, for (final leg in expansion.legs) leg.routeId};
    for (final node in expansion.nodes) {
      if (network.isShown(node)) nodes.add((node: node, present: routes.any((route) => presentOn(network, route, node, day))));
    }
  }
  if (nodes.length < 3) return const {};
  final inside = nodes.sublist(1, nodes.length - 1);
  final names = await ref.watch(packReaderProvider).nodeNames([for (final row in inside) row.node], date: network.rideDayOf(dateInput));
  final present = {for (final row in inside) if (row.present) row.node};
  return {for (final MapEntry(:key, :value) in names.entries) key: (name: value, present: present.contains(key))};
});

/// 고치는 중인 기록의 한 끝: 그 끝 구간의 노선·계통과 역.
typedef DraftEnd = ({String lineId, String routeId, String node});

/// 고치는 중인 기록의 두 끝(첫 구간의 출발, 끝 구간의 도착). 글만 담아 같은 값이면 같은 열쇠다.
typedef DraftEndsKey = ({String? dateInput, DraftEnd from, DraftEnd to});

/// [first]의 출발과 [last]의 도착을 열쇠로 적는다.
DraftEndsKey draftEndsKey(String? dateInput, RideLeg first, RideLeg last) => (
      dateInput: dateInput,
      from: (lineId: first.lineId.value, routeId: first.routeId.value, node: first.fromNode.value),
      to: (lineId: last.lineId.value, routeId: last.routeId.value, node: last.toNode.value),
    );

/// 고치는 중인 기록의 두 끝 역의 지금 언어·그날 이름. 기록 수정의 구간 카드가 쓴다.
/// 저장된 이름표(`fromLabel`·`toLabel`)는 적을 때의 언어라, 그대로 쓰면 언어를 바꾼 뒤 카드만 옛 언어로 남는다.
/// 이름이 없는 역은 null이라 저장된 이름표를 쓰게 둔다.
final draftEndNamesProvider = FutureProvider.autoDispose.family<({String? from, String? to}), DraftEndsKey>((ref, key) async {
  final network = ref.watch(networkProvider);
  final day = network.rideDayOf(key.dateInput);
  final reader = ref.watch(packReaderProvider);
  Future<String?> name(DraftEnd end) async =>
      (await reader.nodeNames([end.node], lineId: end.lineId, routeId: end.routeId, date: day))[end.node];

  final (from, to) = await (name(key.from), name(key.to)).wait;
  return (from: from, to: to);
});

/// 위치 미확인 표식의 양 끝 역 이름과 그 구간을 지난 기록 수 (DESIGN §7.3).
final markerFactsProvider = FutureProvider.autoDispose.family<(Map<String, String>, int), MapMarker>((ref, marker) async {
  final names = await ref.watch(packReaderProvider).nodeNames([marker.anchorNode, marker.toNode]);
  final rides = await ref.watch(recordQueriesProvider).countRidesOn(marker.edges, today: ref.watch(todayProvider));
  return (names, rides);
});

/// 역 하나의 지금 언어 이름을 읽는 길. 지도에서 역을 눌러 시트를 열 때 쓴다.
/// 화면과 라우터는 저장소 객체를 직접 들지 않는다 (ARCHITECTURE §2.2).
final stationNameProvider = Provider<Future<String?> Function(String node)>(
  (ref) => (node) async => (await ref.read(packReaderProvider).nodeNames([node]))[node],
);

/// 운행 계통의 지금 언어 이름. 기록 수정 화면의 구간 카드가 쓴다.
final serviceNameProvider = FutureProvider.autoDispose.family<String?, String>(
  (ref, id) async => (await ref.watch(packReaderProvider).serviceNames([id]))[id],
);

/// 여러 역의 [date] 기준 이름을 읽는 길. 화면은 저장소 객체를 직접 부르지 않는다 (ARCHITECTURE §2.2).
final nodeNamesOnProvider = Provider<Future<Map<String, String>> Function(Iterable<String> nodes, {String? date})>(
  (ref) => (nodes, {date}) => ref.read(packReaderProvider).nodeNames(nodes, date: date),
);

/// 기록이 지나는 역의 탑승일 이름. 나누기 화면의 줄과 조각의 이름표가 쓴다.
final rideNodeNamesProvider = FutureProvider.autoDispose.family<Map<String, String>, Ride>((ref, ride) {
  final network = ref.watch(networkProvider);
  final day = network.rideDayOf(ride.dateInput);
  final nodes = {for (final expansion in RideInterpreter(network).expansions(ride)) ...expansion.nodes};
  return ref.watch(packReaderProvider).nodeNames(nodes, date: day);
});

final recordCommandsProvider = Provider<RecordCommands>(
  (ref) => RecordCommands(ref.watch(sessionProvider).records, ref.watch(nowProvider), network: ref.watch(networkProvider)),
);

/// 기록을 바꾸는 명령. 모든 변경은 `RecordStore.apply`를 지난다.
final class RecordCommands {
  const RecordCommands(this._records, this._now, {this.network});

  final RecordStore _records;
  final int Function() _now;

  /// 한 번에 기록 이웃 짝을 찾을 때 역 묶음을 읽는다. 없으면 짝을 맞추지 않는다.
  final Network? network;

  /// 되돌릴 수 있도록 저장된 변경을 돌려준다. 묻는 사이 이미 지워졌으면 null이다(다시 지우면 삭제함의 기간이 새로 시작한다).
  Future<Change?> delete(RideId id) async {
    final ride = await _records.ride(id);
    if (ride == null || ride.isDeleted) return null;
    return _records.apply(Change(before: [ride], after: [ride.withDeletedAt(_now())]));
  }

  /// 여러 기록을 한 변경으로 지운다. 되돌리기 한 번으로 모두 돌아온다 (DESIGN §8.2).
  Future<Change?> deleteAll(Iterable<RideId> ids) async {
    final rides = [
      for (final id in ids)
        if (await _records.ride(id) case final ride? when !ride.isDeleted) ride,
    ];
    if (rides.isEmpty) return null;
    final at = _now();
    return _records.apply(Change(before: rides, after: [for (final ride in rides) ride.withDeletedAt(at)]));
  }

  /// 역 방문을 남긴다. 완주율과 거리에는 들지 않고 지도의 점만 칠한다 (DESIGN §5.2).
  ///
  /// [tone]은 환승역의 한 갈래(JR·JR 외)만 가 본 방문이다. null이면 역 전체 방문이다.
  Future<Change> addVisit({
    required String node,
    required String label,
    required String deviceId,
    required String id,
    RailTone? tone,
  }) {
    final now = _now();
    return _records.apply(
      Change(
        before: const [],
        after: [
          Visit(
            visitId: VisitId(id),
            nodeId: NodeId(node),
            nodeLabel: label,
            nodeExplicit: true,
            createdAt: now,
            updatedAt: now,
            deviceId: deviceId,
            tone: tone,
          ),
        ],
      ),
    );
  }

  /// 이 기기에서 새 방문을 남긴다. 방문 ID는 [deviceId]를 받은 뒤의 지금 시각으로 만든다. 지도 시트와 노선 상세가 쓴다.
  Future<Change> addVisitNow({required String node, required String label, required Future<String> deviceId}) async =>
      addVisit(node: node, label: label, deviceId: await deviceId, id: newUuid(_now()));

  /// [editVisits]와 같고 방문 ID는 [deviceId]를 받은 뒤의 지금 시각으로 만든다. 환승역 토글이 쓴다.
  Future<Change?> editVisitsNow({
    required Iterable<VisitId> remove,
    ({String node, String label, RailTone? tone})? add,
    required Future<String> deviceId,
  }) async =>
      editVisits(remove: remove, add: add, deviceId: await deviceId, id: newUuid(_now()));

  /// 방문 여러 건을 지우고 하나를 남기는 편집을 한 변경으로 저장한다. 환승역 토글이 쓴다.
  /// 되돌리기 한 번으로 지운 방문이 돌아오고 남긴 방문은 삭제 표시가 된다. 바꿀 것이 없으면(이미 지워진 방문뿐이면) null이다.
  Future<Change?> editVisits({
    required Iterable<VisitId> remove,
    ({String node, String label, RailTone? tone})? add,
    required String deviceId,
    required String id,
  }) async {
    final gone = await _liveVisits(remove);
    // 지울 방문이 있었는데 이미 다 지워졌으면 앞의 누름이 끝낸 일이다. 남길 방문만 또 만들지 않는다
    if (gone.isEmpty && (add == null || remove.isNotEmpty)) return null;
    final now = _now();
    return _records.apply(
      Change(
        before: gone,
        after: [
          for (final visit in gone) visit.withDeletedAt(now),
          if (add != null)
            Visit(
              visitId: VisitId(id),
              nodeId: NodeId(add.node),
              nodeLabel: add.label,
              nodeExplicit: true,
              createdAt: now,
              updatedAt: now,
              deviceId: deviceId,
              tone: add.tone,
            ),
        ],
      ),
    );
  }

  /// 역 방문을 지운다.
  Future<Change?> deleteVisit(VisitId id) async {
    final visit = await _records.visit(id);
    if (visit == null || visit.isDeleted) return null;
    return _records.apply(Change(before: [visit], after: [visit.withDeletedAt(_now())]));
  }

  /// 살아 있는 방문만. 이미 지운 것을 또 지우면 그 변경의 되돌리기가 지워진 방문을 되살리지 못한다.
  Future<List<Visit>> _liveVisits(Iterable<VisitId> ids) async => [
        for (final id in ids)
          if (await _records.visit(id) case final visit? when !visit.isDeleted) visit,
      ];

  /// 한 역의 방문을 모두 지운다. 이미 다 지워졌으면 null이다.
  Future<Change?> deleteVisits(Iterable<VisitId> ids) async {
    final visits = await _liveVisits(ids);
    if (visits.isEmpty) return null;
    final at = _now();
    return _records.apply(Change(before: visits, after: [for (final visit in visits) visit.withDeletedAt(at)]));
  }

  /// 방문일을 고친다.
  Future<Change?> setVisitDate(VisitId id, String? date) async {
    final visit = await _records.visit(id);
    if (visit == null) return null;
    return _records.apply(Change(before: [visit], after: [visit.dated(date)]));
  }

  /// 고친 기록을 저장한다. 재해석은 저장과 같은 함수다.
  ///
  /// 한 번에 기록 묶음의 기록이고 끝의 승하차를 바꿨으면, 그 끝에서 맞닿은 이웃 기록이 정확히 하나일 때 이웃의 반대쪽
  /// 승하차도 같은 값으로 바꿔 한 변경으로 저장한다(되돌리기 한 번에 함께 돌아온다). 이웃이 없거나 둘 이상(나누기 조각)이면
  /// 이 기록만 저장한다 (DESIGN §6.1).
  Future<Change> save(Ride before, Ride after) async {
    final journey = after.journeyId;
    final network = this.network;
    final toChanged = after.toAlighted != before.toAlighted;
    final fromChanged = after.fromAlighted != before.fromAlighted;
    if (journey == null || network == null || (!toChanged && !fromChanged)) {
      return _records.apply(Change(before: [before], after: [after]));
    }
    final siblings = await _records.ridesInJourney(journey);
    // 같은 이웃이 두 끝에 모두 걸리면(두 기록 묶음의 처음과 끝이 같은 역) 두 끝 변경을 모아 하나로 만든다
    final pairs = journeyNeighborEdits(before, after, siblings, groupOf: stationGroupOf(network), now: _now(), network: network);
    return _records.apply(Change(
      before: [before, for (final (old, _) in pairs) old],
      after: [after, for (final (_, changed) in pairs) changed],
    ));
  }

  /// [ride]를 나눌 때 만든 시각을 비켜야 할 기록. `splitRide`의 `kin`에 준다.
  Future<List<Ride>> cutKin(Ride ride) => _records.cutKin(ride);

  /// 기록 나누기. 원래 기록과 조각을 한 변경으로 쓴다. 되돌리기 한 번이면 나누기 전 기록 하나로 돌아온다 (DESIGN §8.2).
  /// 조각 사이에 만든 시각이 모자라 옮긴 이웃 조각도 같은 변경이다.
  Future<Change> split(CutDone cut) => _records.apply(Change(
        before: [cut.before, for (final row in cut.moved) row.before],
        after: [...cut.after, for (final row in cut.moved) row.after],
      ));

  /// 되돌리기는 새 변경이다. 그 사이 나간 백업을 이긴다.
  Future<void> undo(Change change) => _records.apply(change.undo(now: _now()));

  /// 방문 끄기를 되돌린다. 끈 뒤 같은 스위치를 다시 켜서 생긴 방문([again])은 같은 변경에서 지운다. 돌아온 방문과 겹치지 않게.
  Future<void> undoVisits(Change change, {Iterable<VisitId> again = const []}) async {
    final extra = await _liveVisits(again);
    final now = _now();
    final back = change.undo(now: now);
    await _records.apply(Change(
      before: [...back.before, ...extra],
      after: [...back.after, for (final visit in extra) visit.withDeletedAt(now)],
    ));
  }
}
