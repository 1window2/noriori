import 'package:noriori_core/noriori_core.dart';

/// 기록 목록 한 줄. 라벨은 저장 당시 값이고 화면은 [PackReader.currentNames]를 거쳐 받는다.
final class RideSummary {
  const RideSummary({
    required this.rideId,
    required this.status,
    required this.lineLabel,
    required this.fromLabel,
    required this.toLabel,
    this.lineId,
    this.shownLineId,
    this.toLineId,
    this.fromNode,
    this.toNode,
    this.date,
    this.dateInput,
    this.effectiveHi,
    this.tripId,
    this.km10,
    this.serviceId,
    this.serviceName,
    this.namedTrainId,
    this.namedTrainName,
    this.brokenLegs = 0,
    this.demotedLegs = 0,
    this.createdAtMs = 0,
    this.updatedAtMs = 0,
    this.importSource,
    this.fromAlighted = false,
    this.toAlighted = false,
    this.transferCount = 0,
    this.lineIds = const {},
    this.journeyId,
    this.journeySeq,
    this.fromRole,
    this.toRole,
  });

  final RideId rideId;
  final ResolveStatus status;
  final String lineLabel;
  final String fromLabel;
  final String toLabel;
  /// 탄 역이 있는 노선(첫 구간).
  final String? lineId;

  /// 첫 구간의 화면 노선. 그날 구간 한정 소속이면 그 소속 노선이고, 아니면 null이다(이름은 [lineId]로 고름).
  final String? shownLineId;

  /// 내린 역이 있는 노선(끝 구간). 여러 노선에 걸친 기록은 [lineId]와 다르다.
  final String? toLineId;
  final String? fromNode;
  final String? toNode;
  final String? date;
  final String? dateInput;

  /// 이 기록을 이 날짜의 이름으로 보여 준다 (DESIGN §14.2).
  final String? effectiveHi;
  final TripId? tripId;
  final int? km10;

  /// 운행 계통으로 입력한 기록. 표시용이다 (DESIGN §2.7).
  final ServiceId? serviceId;
  final String? serviceName;

  /// 애칭 열차로 입력한 기록(`ride.named_train_id`)과 그 이름. 표시용이다 (DESIGN §2.13).
  final NamedTrainId? namedTrainId;
  final String? namedTrainName;

  /// 풀지 못한 구간 수. 나머지 구간은 살아 있다(기록은 `partial`). 기록 전체를 풀지 못했으면 0이고 [status]가 답이다.
  final int brokenLegs;

  /// 탑승일이 맞지 않아 날짜 모름으로 세는 구간 수. 기록의 날짜는 나머지 구간의 것이다.
  final int demotedLegs;

  /// 기록을 만든 시각과 마지막으로 고친 시각(`ride.created_at`·`updated_at`, 밀리초).
  final int createdAtMs;
  final int updatedAtMs;

  DateTime get createdAt => DateTime.fromMillisecondsSinceEpoch(createdAtMs);
  DateTime get updatedAt => DateTime.fromMillisecondsSinceEpoch(updatedAtMs);

  /// 가져온 기록의 출처(`ride.import_source`). 앱에서 남긴 기록은 null이다.
  final String? importSource;
  bool get imported => importSource != null;

  /// 탄 역·내린 역에서 승하차했다(`ride.from_alighted`·`to_alighted`).
  final bool fromAlighted;
  final bool toAlighted;

  /// 탄 역·내린 역의 해석한 역할(`ride_node`). 캐시가 없거나 저장된 ID가 이 판에서 옮겨졌으면 null이다.
  /// 구조상 서지 않는 끝(분기점·신호장)은 깃발이 켜져 있어도 통과다 (DESIGN §2.8 해석 규칙).
  final NodeRole? fromRole;
  final NodeRole? toRole;

  /// 화면의 끝 점·글. 깃발이 꺼졌거나 해석이 통과로 읽었으면 통과다. 역할을 모르면 깃발이다.
  bool get fromShownAlighted => fromAlighted && fromRole != NodeRole.passed;
  bool get toShownAlighted => toAlighted && toRole != NodeRole.passed;

  /// 여기서 환승으로 찍은 역 수(`ride.transfer_nodes`의 길이).
  final int transferCount;

  /// 이 기록이 지난 노선. 해석한 탑승 구간(`ride_leg_cache`, 직통으로 지난 노선까지)과 입력한 구간(`ride_leg`)의 노선이다.
  /// 노선 거르기와 JR·JR 외 분류가 쓴다.
  final Set<String> lineIds;

  /// 여러 노선 한 번에 기록의 묶음과 그 안 차례(`ride.journey_id`·`journey_seq`). 목록이 괄호로 묶는다.
  final RideId? journeyId;
  final int? journeySeq;

  /// 하루까지 아는 기록. 활동 캘린더는 이것만 찍는다.
  bool get onExactDay {
    final day = date;
    return day != null && dateInput == day && DateSpan.parse(day).isDay;
  }

  /// 화면에 보이는 날짜. 해석한 기록은 캐시가 답이다. 날짜 모름으로 내려갔으면 입력을 보이지 않는다.
  String? get shownDate => status == ResolveStatus.ok || status == ResolveStatus.partial
      ? date
      : date ?? dateInput;

  RideSummary named({String? line, String? from, String? to, String? service, String? namedTrain}) => RideSummary(
        rideId: rideId,
        status: status,
        lineLabel: line ?? lineLabel,
        fromLabel: from ?? fromLabel,
        toLabel: to ?? toLabel,
        lineId: lineId,
        shownLineId: shownLineId,
        toLineId: toLineId,
        fromNode: fromNode,
        toNode: toNode,
        date: date,
        dateInput: dateInput,
        effectiveHi: effectiveHi,
        tripId: tripId,
        km10: km10,
        serviceId: serviceId,
        serviceName: service ?? serviceName,
        namedTrainId: namedTrainId,
        namedTrainName: namedTrain ?? namedTrainName,
        brokenLegs: brokenLegs,
        demotedLegs: demotedLegs,
        createdAtMs: createdAtMs,
        updatedAtMs: updatedAtMs,
        importSource: importSource,
        fromAlighted: fromAlighted,
        toAlighted: toAlighted,
        transferCount: transferCount,
        lineIds: lineIds,
        journeyId: journeyId,
        journeySeq: journeySeq,
        fromRole: fromRole,
        toRole: toRole,
      );
}

/// 기록 하나가 닿은 역. 실시간 검색의 범위(탄 역·내린 역·구간 안의 역)가 쓴다.
final class RideNodeIndex {
  const RideNodeIndex({
    required this.fromNode,
    required this.toNode,
    this.passed = const {},
    this.alighted = const {},
  });

  /// 입력한 첫 구간의 탄 역과 끝 구간의 내린 역.
  final String fromNode;
  final String toNode;

  /// 해석한 경로에서 지나간 역과 승하차한 역(`ride_node`). 해석하지 못한 기록은 비어 있다.
  final Set<String> passed;
  final Set<String> alighted;

  /// 구간에 든 모든 역.
  Set<String> get all => {fromNode, toNode, ...passed, ...alighted};
}

/// 판 하나의 변경 내역.
final class RideChangeReport {
  const RideChangeReport({required this.edition, required this.createdAt, required this.changes});

  final String edition;
  final int createdAt;
  final List<RideChange> changes;
}

/// 여정 한 줄.
final class TripSummary {
  const TripSummary({
    required this.tripId,
    required this.title,
    required this.rides,
    required this.km10,
    this.firstDate,
    this.lastDate,
    this.plannedRides = 0,
    this.plannedKm10 = 0,
    this.undatedRides = 0,
  });

  final TripId tripId;
  final String title;

  /// 묶인 기록 수. 예정 기록도 든다.
  final int rides;

  /// 탄 거리. 예정 기록(「곧 탈 구간」)은 들지 않는다 (DESIGN §5.5).
  final int km10;

  /// 묶인 예정 기록과 그 거리. 화면은 「탄 km (+예정 km)」로 따로 보인다.
  final int plannedRides;
  final int plannedKm10;

  /// 가장 이른 기록과 가장 늦은 기록의 날짜. 기록에 적힌 정밀도 그대로다(`2019-XX-XX`). 모두 모르면 null이다.
  final String? firstDate;
  final String? lastDate;

  /// 날짜를 모르는 기록 수.
  final int undatedRides;
}

/// 역 방문 한 줄.
final class VisitSummary {
  const VisitSummary({
    required this.visitId,
    required this.node,
    required this.label,
    this.dateInput,
    this.date,
    this.note,
    this.tone,
  });

  final VisitId visitId;
  final String node;
  final String label;
  final String? dateInput;

  /// 계산된 날짜. 기준일보다 이르면 입력값이 있어도 없다 (DESIGN §4.6).
  final String? date;
  final String? note;

  /// 이름만 바꾼 값. 저장된 이름표는 그대로다.
  VisitSummary named(String label) =>
      VisitSummary(visitId: visitId, node: node, label: label, dateInput: dateInput, date: date, note: note, tone: tone);

  /// 환승역의 한 갈래만 가 본 방문. null이면 역 전체 방문이다.
  final RailTone? tone;
}
