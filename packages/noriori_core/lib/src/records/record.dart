import '../ids.dart';
import '../network/rail_tone.dart';

/// 기록이 드는 표. 병합·되돌리기처럼 여러 표의 행을 한데 다룰 때 ID와 함께 쓴다.
enum RecordKind { trip, ride, visit, changeNote }

/// 여러 표의 행을 함께 담을 때의 열쇠. ID는 표 안에서만 하나라 ID만으로 담으면 다른 표의 행이 서로 덮는다.
typedef RecordKey = (RecordKind kind, String id);

/// 사용자 기록의 공통 부분. 이 값들이 원본이고 나머지는 전부 다시 계산한다.
sealed class UserRecord {
  const UserRecord({
    required this.createdAt,
    required this.updatedAt,
    required this.deletedAt,
    required this.deviceId,
  });

  String get id;

  RecordKind get kind;

  RecordKey get key => (kind, id);

  /// UTC 밀리초. 날짜가 없는 기록의 유효 범위 상한이기도 하다.
  final int createdAt;
  final int updatedAt;
  final int? deletedAt;
  final String deviceId;

  bool get isDeleted => deletedAt != null;

  /// 시각 두 개만 다른 사본. 나머지 열이 빠지지 않도록 한 곳에서만 복사한다.
  UserRecord withMeta({required int updatedAt, required int? deletedAt, int? createdAt});

  UserRecord withDeletedAt(int? at) => withMeta(updatedAt: updatedAt, deletedAt: at);

  UserRecord stamped(int at) => withMeta(updatedAt: at, deletedAt: deletedAt);
}

/// 판이 바뀌며 달라진 기록의 내역. 옛 판이 없어지면 다시 만들 수 없어 원본이다.
final class ChangeNote extends UserRecord {
  const ChangeNote({
    required this.noteId,
    required this.edition,
    required this.body,
    required super.createdAt,
    required super.updatedAt,
    required super.deviceId,
    super.deletedAt,
  });

  final String noteId;
  final String edition;
  final String body;

  @override
  String get id => noteId;

  @override
  RecordKind get kind => RecordKind.changeNote;

  @override
  ChangeNote withMeta({required int updatedAt, required int? deletedAt, int? createdAt}) => ChangeNote(
        noteId: noteId,
        edition: edition,
        body: body,
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt,
        deviceId: deviceId,
        deletedAt: deletedAt,
      );
}

final class Trip extends UserRecord {
  const Trip({
    required this.tripId,
    required this.title,
    required super.createdAt,
    required super.updatedAt,
    required super.deviceId,
    super.deletedAt,
    this.note,
  });

  final TripId tripId;
  final String title;
  final String? note;

  @override
  String get id => tripId;

  @override
  RecordKind get kind => RecordKind.trip;

  Trip named(String title) => Trip(
        tripId: tripId,
        title: title,
        createdAt: createdAt,
        updatedAt: updatedAt,
        deviceId: deviceId,
        deletedAt: deletedAt,
        note: note,
      );

  @override
  Trip withMeta({required int updatedAt, required int? deletedAt, int? createdAt}) => Trip(
        tripId: tripId,
        title: title,
        note: note,
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt,
        deviceId: deviceId,
        deletedAt: deletedAt,
      );
}

/// 기록의 한 구간. 경로는 저장하지 않는다. 판이 바뀌어도 다시 펼칠 수 있어야 한다.
final class RideLeg {
  const RideLeg({
    required this.seq,
    required this.lineId,
    required this.routeId,
    required this.fromNode,
    required this.toNode,
    required this.lineLabel,
    required this.fromLabel,
    required this.toLabel,
    this.direction,
    this.resolveAsOf,
    this.resolveUnknown = false,
    this.shownServiceId,
  });

  final int seq;
  final LineId lineId;
  final RouteId routeId;
  final NodeId fromNode;
  final NodeId toNode;

  /// `seq_up` 또는 `seq_down`. 순환의 한 바퀴는 출발과 도착이 같고 이 값이 있다.
  final String? direction;
  final String? resolveAsOf;
  final bool resolveUnknown;

  /// 저장 당시의 표시 이름. ID가 사라져도 기록을 보여 줄 수 있어야 한다.
  final String lineLabel;
  final String fromLabel;
  final String toLabel;

  /// 표시용 운행 계통(사용자가 겹치는 구간에서 고른 계통, 스키마 6). 보이는 이름·색만 바꾸고 해석·진행률·통계는 [lineId] 구간
  /// 그대로다. 판이 바뀌어 그 계통이 구간을 덮지 않으면 표시에서 무시한다 (DESIGN §6.1).
  final String? shownServiceId;

  /// 표시용 운행 계통만 바꾼 사본.
  RideLeg withShownService(String? serviceId) => RideLeg(
        seq: seq,
        lineId: lineId,
        routeId: routeId,
        fromNode: fromNode,
        toNode: toNode,
        direction: direction,
        resolveAsOf: resolveAsOf,
        resolveUnknown: resolveUnknown,
        lineLabel: lineLabel,
        fromLabel: fromLabel,
        toLabel: toLabel,
        shownServiceId: serviceId,
      );

  /// 표시 이름만 바꾼 사본. 기록 수정이 고친 탑승일의 이름으로 다시 적는다.
  RideLeg labeled({required String lineLabel, required String fromLabel, required String toLabel}) => RideLeg(
        seq: seq,
        lineId: lineId,
        routeId: routeId,
        fromNode: fromNode,
        toNode: toNode,
        direction: direction,
        resolveAsOf: resolveAsOf,
        resolveUnknown: resolveUnknown,
        lineLabel: lineLabel,
        fromLabel: fromLabel,
        toLabel: toLabel,
        shownServiceId: shownServiceId,
      );

  /// 답한 선형을 지운 사본. 답은 그날의 선로를 두고 고른 것이라 탑승일이 달라지면 다시 펼친다 (DESIGN §2.8 J). 도는 쪽([direction])은 날짜와 상관없어 둔다.
  RideLeg unanswered() => _answered(direction: direction, asOf: null, unknown: false);

  /// 경로 답만 바꾼 사본.
  RideLeg _answered({required String? direction, required String? asOf, required bool unknown}) => RideLeg(
        seq: seq,
        lineId: lineId,
        routeId: routeId,
        fromNode: fromNode,
        toNode: toNode,
        direction: direction,
        resolveAsOf: asOf,
        resolveUnknown: unknown,
        lineLabel: lineLabel,
        fromLabel: fromLabel,
        toLabel: toLabel,
        shownServiceId: shownServiceId,
      );
}

/// 한 바퀴 기록의 바퀴 수 한도. 구간을 이 수만큼 저장한다 (DESIGN §2.8 G).
/// 화면의 늘리기 단추는 여기서 꺼진다(조용히 잘리지 않는다).
const maxLaps = 99;

/// 바퀴 수를 1~[maxLaps]로 맞춘다. 역 선택기와 운행 계통 입력이 함께 쓴다.
int clampLaps(int laps) => laps < 1 ? 1 : (laps > maxLaps ? maxLaps : laps);

final class Ride extends UserRecord {
  const Ride({
    required this.rideId,
    required this.legs,
    required this.datasetVersion,
    required super.createdAt,
    required super.updatedAt,
    required super.deviceId,
    super.deletedAt,
    this.tripId,
    this.dateInput,
    this.times,
    this.trainName,
    this.carNo,
    this.note,
    this.serviceId,
    this.transferNodes = const [],
    this.fromAlighted = true,
    this.toAlighted = true,
    this.importSource,
    this.importRaw,
    this.journeyId,
    this.journeySeq,
    this.namedTrainId,
  });

  /// 판정용 기록. 저장하지 않는다: 고른 구간을 그날 탈 수 있는지, 거리가 얼마인지 해석에 물을 때만 쓴다.
  /// ID·시각·이름은 판정에 들지 않아 비워 둔다. 역 선택기와 운행 계통 입력이 함께 쓴다.
  const Ride.draft({
    required List<RideLeg> legs,
    required String? dateInput,
    bool fromAlighted = true,
    bool toAlighted = true,
    ServiceId? serviceId,
    NamedTrainId? namedTrainId,
  }) : this(
          rideId: const RideId('draft'),
          legs: legs,
          datasetVersion: '',
          createdAt: 0,
          updatedAt: 0,
          deviceId: '',
          dateInput: dateInput,
          fromAlighted: fromAlighted,
          toAlighted: toAlighted,
          serviceId: serviceId,
          namedTrainId: namedTrainId,
        );

  final RideId rideId;
  final TripId? tripId;

  /// 입력 원문. 날짜를 모르면 null. `date`는 계산 값이라 저장하지 않는다.
  final String? dateInput;
  final String? times;
  final String? trainName;
  final String? carNo;
  final String? note;
  final ServiceId? serviceId;
  final List<NodeId> transferNodes;
  final bool fromAlighted;
  final bool toAlighted;
  final String datasetVersion;
  final String? importSource;
  final String? importRaw;
  final List<RideLeg> legs;

  /// 여러 노선 한 번에 기록의 묶음. 그때 만든 첫 기록의 ID다. 따로 남긴 기록은 null이다 (DESIGN §6.1).
  /// 여정(`tripId`)과 달리 화면에서 묶거나 풀지 않고, 목록이 묶음 줄 하나로 접고 전체 수정이 함께 고치는 근거다.
  final RideId? journeyId;

  /// 묶음 안 차례(출발 노선 0부터). 나눈 조각은 원래 값을 물려받아 같은 값이 둘 이상일 수 있다.
  final int? journeySeq;

  /// 사용자가 고른 애칭 열차(스키마 7). 이름표일 뿐이라 칸·거리·완주율·배지는 [legs]만 보고, 이 값이 있든 없든 같다 (DESIGN §2.13).
  /// 운행 계통([serviceId])과 달리 한 노선만 남은 조각도 그 열차로 탄 것이라 나누기가 지우지 않는다. 구간·날짜를 고쳤을 때
  /// 지킬지는 `NamedTrains.keeps`가 정한다. 사람이 적은 열차 이름은 [trainName]이다.
  final NamedTrainId? namedTrainId;

  @override
  String get id => rideId;

  @override
  RecordKind get kind => RecordKind.ride;

  /// 사용자가 고친 사본. 날짜를 바꾸면 경로 답을 지우고 다시 펼친다 (DESIGN §2.8 J).
  ///
  /// [legs]를 주면 구간을 그것으로 바꾼다. 경로 답도 준 그대로다: 그 답이 [dateInput]의 것인지는 부르는 쪽이 본다([RideLeg.unanswered]).
  /// 빈 구간은 받지 않는다. [clearService]면 운행 계통을 지운다(구간을 바꾸면 그 계통의 기록이 아니다).
  /// [clearNamedTrain]이면 애칭 열차를 지운다: 고친 구간·날짜가 그 열차의 것이 아닐 때 부르는 쪽이 켠다(`NamedTrains.keeps`).
  /// ID·여정·가져온 원문·만든 시각·판·기기는 그대로다.
  Ride edited({
    required String? dateInput,
    required String? times,
    required String? trainName,
    required String? carNo,
    required String? note,
    required bool fromAlighted,
    required bool toAlighted,
    List<NodeId>? transferNodes,
    List<RideLeg>? legs,
    bool clearService = false,
    NamedTrainId? namedTrain,
    bool clearNamedTrain = false,
  }) {
    if (legs != null && legs.isEmpty) throw ArgumentError.value(legs, 'legs', '구간이 없다');
    final moved = dateInput != this.dateInput;
    return Ride(
      rideId: rideId,
      legs: legs ??
          [
            for (final leg in this.legs) moved ? leg.unanswered() : leg,
          ],
      datasetVersion: datasetVersion,
      createdAt: createdAt,
      updatedAt: updatedAt,
      deviceId: deviceId,
      deletedAt: deletedAt,
      tripId: tripId,
      dateInput: dateInput,
      times: times,
      trainName: trainName,
      carNo: carNo,
      note: note,
      serviceId: clearService ? null : serviceId,
      transferNodes: transferNodes ?? this.transferNodes,
      fromAlighted: fromAlighted,
      toAlighted: toAlighted,
      importSource: importSource,
      importRaw: importRaw,
      journeyId: journeyId,
      journeySeq: journeySeq,
      namedTrainId: clearNamedTrain ? null : namedTrain ?? namedTrainId,
    );
  }

  /// 경로 답을 그 구간에만 붙인다. 운행 계통은 구간마다 답이 다르다 (DESIGN §2.8 D).
  Ride answered(
    bool Function(RideLeg leg) where, {
    String? direction,
    String? asOf,
    bool unknown = false,
  }) =>
      piece(
        id: rideId,
        legs: [
          for (final leg in legs)
            if (where(leg))
              leg._answered(direction: direction ?? leg.direction, asOf: asOf, unknown: unknown)
            else
              leg,
        ],
        transferNodes: transferNodes,
        fromAlighted: fromAlighted,
        toAlighted: toAlighted,
        updatedAt: updatedAt,
        deletedAt: deletedAt,
      );

  /// 여정만 바꾼 사본. 기록의 내용은 그대로다.
  Ride inTrip(TripId? trip) => Ride(
        rideId: rideId,
        legs: legs,
        datasetVersion: datasetVersion,
        createdAt: createdAt,
        updatedAt: updatedAt,
        deviceId: deviceId,
        deletedAt: deletedAt,
        tripId: trip,
        dateInput: dateInput,
        times: times,
        trainName: trainName,
        carNo: carNo,
        note: note,
        serviceId: serviceId,
        transferNodes: transferNodes,
        fromAlighted: fromAlighted,
        toAlighted: toAlighted,
        importSource: importSource,
        importRaw: importRaw,
        journeyId: journeyId,
        journeySeq: journeySeq,
        namedTrainId: namedTrainId,
      );

  /// 한 번에 기록 묶음만 바꾼 사본. 저장과 옛 기록 채움이 쓴다. 기록의 내용은 그대로다.
  Ride inJourney(RideId? journey, int? seq) => Ride(
        rideId: rideId,
        legs: legs,
        datasetVersion: datasetVersion,
        createdAt: createdAt,
        updatedAt: updatedAt,
        deviceId: deviceId,
        deletedAt: deletedAt,
        tripId: tripId,
        dateInput: dateInput,
        times: times,
        trainName: trainName,
        carNo: carNo,
        note: note,
        serviceId: serviceId,
        transferNodes: transferNodes,
        fromAlighted: fromAlighted,
        toAlighted: toAlighted,
        importSource: importSource,
        importRaw: importRaw,
        journeyId: journey,
        journeySeq: seq,
        namedTrainId: namedTrainId,
      );

  /// 애칭 열차만 뗀 사본.
  Ride withoutTrain() => edited(
        dateInput: dateInput,
        times: times,
        trainName: trainName,
        carNo: carNo,
        note: note,
        fromAlighted: fromAlighted,
        toAlighted: toAlighted,
        clearNamedTrain: true,
      );

  /// 만든 시각만 바꾼 사본. 나눈 조각 사이에 시각이 모자랄 때 이웃 조각을 옮긴다 (`pieceTimes`).
  Ride madeAt(int createdAt) => piece(
        id: rideId,
        legs: legs,
        transferNodes: transferNodes,
        fromAlighted: fromAlighted,
        toAlighted: toAlighted,
        updatedAt: updatedAt,
        deletedAt: deletedAt,
        createdAt: createdAt,
      );

  /// 구간 끄기·기록 나누기의 조각. ID, 시각, 구간, 잘린 끝 말고는 전부 복사한다 (ARCHITECTURE §3.4).
  /// 한 번에 기록 묶음과 그 차례, 애칭 열차도 같은 값을 물려받는다.
  ///
  /// 나눈 조각은 [createdAt]으로 같은 날 안에서 차례를 받고(`pieceTimes`), 한 노선만 남으면 운행 계통을 지우고([dropService]),
  /// 가져온 원문을 버린다([dropImportRaw]: 원문은 나누기 전 한 줄이라 조각마다 남기면 내보내기가 그 줄을 되풀이한다).
  Ride piece({
    required RideId id,
    required List<RideLeg> legs,
    required List<NodeId> transferNodes,
    required bool fromAlighted,
    required bool toAlighted,
    required int updatedAt,
    required int? deletedAt,
    int? createdAt,
    bool dropService = false,
    bool dropImportRaw = false,
  }) =>
      Ride(
        rideId: id,
        legs: legs,
        datasetVersion: datasetVersion,
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt,
        deviceId: deviceId,
        deletedAt: deletedAt,
        tripId: tripId,
        dateInput: dateInput,
        times: times,
        trainName: trainName,
        carNo: carNo,
        note: note,
        serviceId: dropService ? null : serviceId,
        transferNodes: transferNodes,
        fromAlighted: fromAlighted,
        toAlighted: toAlighted,
        importSource: importSource,
        importRaw: dropImportRaw ? null : importRaw,
        journeyId: journeyId,
        journeySeq: journeySeq,
        namedTrainId: namedTrainId,
      );

  @override
  Ride withMeta({required int updatedAt, required int? deletedAt, int? createdAt}) => piece(
        id: rideId,
        legs: legs,
        transferNodes: transferNodes,
        fromAlighted: fromAlighted,
        toAlighted: toAlighted,
        updatedAt: updatedAt,
        deletedAt: deletedAt,
        createdAt: createdAt,
      );
}

final class Visit extends UserRecord {
  const Visit({
    required this.visitId,
    required this.nodeId,
    required this.nodeLabel,
    required this.nodeExplicit,
    required super.createdAt,
    required super.updatedAt,
    required super.deviceId,
    super.deletedAt,
    this.dateInput,
    this.note,
    this.tone,
  });

  final VisitId visitId;
  final NodeId nodeId;
  final String nodeLabel;
  final bool nodeExplicit;
  final String? dateInput;
  final String? note;

  /// 환승역의 한 갈래(JR·JR 외)만 가 본 방문. null이면 역 전체 방문이다(지도는 그 역에 서는 갈래를 모두 칠한다).
  final RailTone? tone;

  @override
  String get id => visitId;

  @override
  RecordKind get kind => RecordKind.visit;

  /// 방문일을 고친 사본.
  Visit dated(String? input) => Visit(
        visitId: visitId,
        nodeId: nodeId,
        nodeLabel: nodeLabel,
        nodeExplicit: nodeExplicit,
        createdAt: createdAt,
        updatedAt: updatedAt,
        deviceId: deviceId,
        deletedAt: deletedAt,
        dateInput: input,
        note: note,
        tone: tone,
      );

  @override
  Visit withMeta({required int updatedAt, required int? deletedAt, int? createdAt}) => Visit(
        visitId: visitId,
        nodeId: nodeId,
        nodeLabel: nodeLabel,
        nodeExplicit: nodeExplicit,
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt,
        deviceId: deviceId,
        deletedAt: deletedAt,
        dateInput: dateInput,
        note: note,
        tone: tone,
      );
}
