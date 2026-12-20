import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import '../../../app/session_providers.dart';

final class StopPick {
  const StopPick(this.seq, this.node);

  final int seq;
  final String node;
}

/// 고른 경로가 지나는 줄. 순환 계통의 짧은 쪽은 seq 끝을 넘으므로 범위로 셀 수 없다.
final class PickedPath {
  const PickedPath({required this.stops, required this.below});

  final Set<int> stops;

  /// 아래쪽 선이 경로에 드는 줄의 seq.
  final Set<int> below;

  /// [rows]는 줄기에 서는 줄이다. 접힌 줄 안의 줄까지 지나는 줄로 보려면 [all]을 준다.
  factory PickedPath.of(List<SelectorRow> rows, List<String> nodes, {List<SelectorRow>? all}) {
    String pair(String a, String b) => a.compareTo(b) < 0 ? '$a\u0000$b' : '$b\u0000$a';
    final shown = {for (final row in rows) row.node};
    final walked = nodes.where(shown.contains).toList();
    final joined = {
      for (var i = 0; i + 1 < walked.length; i++) pair(walked[i], walked[i + 1]),
    };
    final below = <int>{
      for (var i = 0; i + 1 < rows.length; i++)
        if (joined.contains(pair(rows[i].node, rows[i + 1].node))) rows[i].seq,
    };
    return PickedPath(
      stops: {
        for (final row in all ?? rows)
          if (nodes.contains(row.node)) row.seq,
      },
      below: below,
    );
  }
}

/// 입력 상태는 이 값 하나가 소유한다 (ARCHITECTURE §2.4).
final class RecordSessionState {
  const RecordSessionState({
    required this.floorDate,
    this.lineId,
    this.routeId,
    this.dateInput,
    this.from,
    this.to,
    this.rows = const [],
    this.visible = const [],
    this.lines = const [],
    this.openGaps = const [],
    this.names = const {},
    this.japanese = const {},
    this.readings = const {},
    this.pastMarks = const {},
    this.archiveNames = const {},
    this.archiveAside = const {},
    this.archiveNow = const {},
    this.movedNotes = const {},
    this.tempWindows = const [],
    this.tempRoutes = const {},
    this.stopDirections = const {},
    this.oneWayGaps = const [],
    this.preview,
    this.ridePreview,
    this.path,
    this.direction,
    this.ways,
    this.split = const [],
    this.laps = 1,
    this.focus,
    this.depth = 0,
    this.chips = const [],
    this.origin = const {},
    this.mainRoute,
    this.foreignKm = const {},
    this.reachable,
    this.editPristine = false,
    this.editReselect = false,
    this.editingRideId,
  });

  /// 기록 수정으로 연 선택기가 고치는 기록. 노선·계통·날짜를 바꿔도 남는다.
  /// 탄 구간 칠하기·머리의 진행률·저장 미리 보기가 이 기록을 빼고 센다(고친 구간으로 바꿔 넣은 값이다).
  final RideId? editingRideId;

  /// 기록 수정으로 연 선택기에서 아직 미리 고른 두 역 그대로다. 다시 고르기 안내는 저장 줄의 한 줄이 맡는다(위에 따로 띄우지 않는다).
  final bool editPristine;

  /// 기록 수정으로 열었으나 원래 도착역을 그날 고를 수 없어 출발역만 골라 두었다. 도착역을 다시 고르라고 알린다.
  final bool editReselect;

  /// 출발역만 골랐을 때 그 역에서 갈 수 있는 역 줄(순번). 한 방향 운행·정차로 [RecordSessionController.tap]이 받지 않을 역은 빠진다.
  /// null이면 막는 것이 없다(모두 갈 수 있다). 「+N」 힌트가 갈 수 없는 반대 방향 역에 붙지 않게 한다
  final Set<int>? reachable;

  /// 팩이 정한 기준일. 이보다 이른 날짜는 날짜 모름과 같다.
  final String floorDate;
  final String? lineId;
  final String? routeId;

  /// EDTF. null은 날짜 모름이다.
  final String? dateInput;
  final StopPick? from;
  final StopPick? to;

  /// 그 계통의 모든 역 줄.
  final List<SelectorRow> rows;

  /// 체크박스를 거친 역 줄. 줄기 칸의 번호가 이 순서다.
  final List<SelectorRow> visible;

  /// 화면에 그리는 줄 (DESIGN §8.1).
  final List<SelectorLine> lines;

  /// 보이는 역 사이가 그날 영업했는가.
  final List<bool> openGaps;
  final Map<String, String> names;

  /// 역 이름 곁에 작게 적는 일본어 이름.
  final Map<String, String> japanese;

  /// 일본어판에서 역 이름 옆에 다는 읽기(히라가나). 다른 언어판과 읽기 근거가 없는 역은 비어 있다
  final Map<String, String> readings;

  /// 날짜 모름일 때 예전에만 仮乗降場·臨時駅이었던 역 → kari·rinji (작은 표식).
  final Map<String, String> pastMarks;
  final Map<String, String> archiveNames;

  /// 열람 전용 역 이름 옆에 작게 다는 글: 다른 언어판은 일본어 이름(현지 이름과 다를 때), 일본어판은 읽기. 역 줄과 같은 규칙이다 (2026-11-18 사용자 지적)
  final Map<String, String> archiveAside;

  /// 같은 자리이거나 계승한 기존 노드가 있는 열람 전용 역 → 그 노드의 지금 이름 (5회차 2026-11-26)
  final Map<String, String> archiveNow;

  /// 이름까지 바뀐 옛 자리의 이전 표시(옛 자리 노드 → 새 역 이름·옮긴 해)
  final Map<String, ({String name, String year})> movedNotes;

  /// 임시 운행만 있는 계통이면 그 운행 토막 [from, to). 비어 있으면 보통 계통이다 (사용자 결정 2026-11-19)
  final List<({String from, String to})> tempWindows;

  bool get isTemporary => tempWindows.isNotEmpty;

  /// 화면의 날. 기준일보다 이른 날짜는 날짜 모름과 같다 (DESIGN §4.6, §8.0.1). 저장에는 [dateInput]을 그대로 쓴다
  DateSpan? get date => dateInput == null ? null : normalizeRideDate(DateSpan.parse(dateInput!), floor: floorDate);

  /// 화면의 날(범위면 첫날). 날짜를 모르면 null
  String? get day => date?.lo;

  /// 이 노선의 계통 가운데 임시 운행만 있는 것(칩의 「임시」 표시)
  final Set<String> tempRoutes;

  /// 고른 날이 임시 열차 운행일인가. 날짜를 모르면 거짓이다
  bool tempRunsOn(String? day) => day != null && tempWindows.any((w) => w.from.compareTo(day) <= 0 && day.compareTo(w.to) < 0);

  /// 그날 한 방향 열차만 서는 역 줄(순번) → 그 행 (DESIGN §8 한 방향 정차).
  final Map<int, NetStopDirection> stopDirections;

  /// 보이는 역 사이가 그날 한 방향이면 그 방향. 참이면 목록 아래로, 거짓이면 위로 간다 (DESIGN §8 한 방향 운행).
  final List<bool?> oneWayGaps;

  /// 두 역을 고르면 만들어지는 펼친 결과.
  final Expansion? preview;

  /// 저장하면 얼마나 오르는가.
  final RidePreview? ridePreview;

  /// 펼친 경로. 아직 경로가 하나로 정해지지 않았으면 없다.
  final PickedPath? path;

  /// 순환에서 고른 방향. 없으면 짧은 쪽이다.
  final String? direction;

  /// 순환에서 두 방향의 거리.
  final ({int up, int down})? ways;

  /// 고른 구간이 여러 공식 노선으로 나뉘면 노선별 거리 (DESIGN §2.8 F).
  final List<({String lineId, int meters})> split;

  /// 한 바퀴를 몇 번 돌았는가. leg를 이 수만큼 저장한다 (DESIGN §2.8 G).
  final int laps;

  /// 화면을 옮겨 보여 줄 역 줄. 한 번 쓰는 요청이다: 화면이 받으면 비운다([RecordSessionController.focusTaken]).
  final int? focus;

  /// 분기로 넘어온 횟수. 0이 아니면 뒤로 가기가 직전 노선으로 돌아간다.
  final int depth;

  /// 그날 따로 보일 계통 칩 (본선 제외). 같은 노선 이어 그리기로 본선 줄에 들어간 계통은 빠진다 (DESIGN §8.3)
  final List<String> chips;

  /// 화면 행 seq → 원래 계통과 seq (DESIGN §8.3). 여러 계통을 이은 줄의 기록을 계통마다 나눌 때 쓴다
  final Map<int, StitchOrigin> origin;

  /// 이 노선의 본선 계통. [routeId]가 이것이면 본선 칩이다
  final String? mainRoute;

  /// km가 이어받은 노선의 km인 행(이관 띠 안). 흐리게 적는다 (DESIGN §8.3)
  final Set<int> foreignKm;

  /// 고른 두 역 중 하나의 km가 추정값이다. 승차 km는 숫자 뒤에 `?`를 붙인다 (DESIGN §4.5).
  bool get kmEstimated => rows.any((row) => row.kmEstimated && (row.seq == from?.seq || row.seq == to?.seq));

  /// 주지 않은 값은 그대로 둔다. null을 넘겨서는 비울 수 없으므로 비울 때는 깃발을 쓴다:
  /// 날짜는 [clearDate], 고른 역과 거기서 나온 값(미리 보기·경로·방향·두 방향 거리·노선별 거리·바퀴 수)은 [clearPicks],
  /// 화면을 옮길 역 줄은 [clearFocus]다.
  RecordSessionState copyWith({
    String? routeId,
    String? dateInput,
    bool clearDate = false,
    StopPick? from,
    StopPick? to,
    bool clearPicks = false,
    bool clearFocus = false,
    List<SelectorRow>? rows,
    List<SelectorRow>? visible,
    List<SelectorLine>? lines,
    List<bool>? openGaps,
    Map<String, String>? names,
    Map<String, String>? japanese,
    Map<String, String>? readings,
    Map<String, String>? pastMarks,
    Map<String, String>? archiveNames,
    Map<String, String>? archiveAside,
    Map<String, String>? archiveNow,
    Map<String, ({String name, String year})>? movedNotes,
    List<({String from, String to})>? tempWindows,
    Set<String>? tempRoutes,
    Map<int, NetStopDirection>? stopDirections,
    List<bool?>? oneWayGaps,
    Expansion? preview,
    RidePreview? ridePreview,
    PickedPath? path,
    String? direction,
    ({int up, int down})? ways,
    int? laps,
    int? focus,
    List<String>? chips,
    Map<int, StitchOrigin>? origin,
    String? mainRoute,
    Set<int>? foreignKm,
    List<({String lineId, int meters})>? split,
    Set<int>? reachable,
    bool? editPristine,
    bool? editReselect,
  }) =>
      RecordSessionState(
        floorDate: floorDate,
        lineId: lineId,
        routeId: routeId ?? this.routeId,
        dateInput: clearDate ? null : dateInput ?? this.dateInput,
        from: clearPicks ? null : from ?? this.from,
        to: clearPicks ? null : to ?? this.to,
        rows: rows ?? this.rows,
        visible: visible ?? this.visible,
        lines: lines ?? this.lines,
        openGaps: openGaps ?? this.openGaps,
        names: names ?? this.names,
        japanese: japanese ?? this.japanese,
        readings: readings ?? this.readings,
        pastMarks: pastMarks ?? this.pastMarks,
        archiveNames: archiveNames ?? this.archiveNames,
        archiveAside: archiveAside ?? this.archiveAside,
        archiveNow: archiveNow ?? this.archiveNow,
        movedNotes: movedNotes ?? this.movedNotes,
        tempWindows: tempWindows ?? this.tempWindows,
        tempRoutes: tempRoutes ?? this.tempRoutes,
        stopDirections: stopDirections ?? this.stopDirections,
        oneWayGaps: oneWayGaps ?? this.oneWayGaps,
        preview: clearPicks ? null : preview ?? this.preview,
        ridePreview: clearPicks ? null : ridePreview ?? this.ridePreview,
        path: clearPicks ? null : path ?? this.path,
        direction: clearPicks ? null : direction ?? this.direction,
        ways: clearPicks ? null : ways ?? this.ways,
        split: clearPicks ? const [] : split ?? this.split,
        laps: clearPicks ? 1 : laps ?? this.laps,
        focus: clearFocus ? null : focus ?? this.focus,
        depth: depth,
        chips: chips ?? this.chips,
        origin: origin ?? this.origin,
        mainRoute: mainRoute ?? this.mainRoute,
        foreignKm: foreignKm ?? this.foreignKm,
        reachable: clearPicks ? null : reachable ?? this.reachable,
        editPristine: editPristine ?? this.editPristine,
        editReselect: editReselect ?? this.editReselect,
        editingRideId: editingRideId,
      );

  bool isPicked(int seq) =>
      seq == from?.seq || seq == to?.seq || (path?.stops.contains(seq) ?? _between(seq));

  /// 고른 두 줄 사이(두 끝 포함)의 줄. 접힌 줄 안의 줄은 붙는 본선 역을 거쳐 간다.
  /// 접힌 줄의 순번은 본선 뒤에 이어 매겨지므로 순번 크기로 사이를 세지 않는다 (DESIGN §8.3)
  List<SelectorRow> rowsBetween(int a, int b) {
    // 줄의 자리: 본선 줄의 번호와, 접힌 줄이면 붙는 역에서부터 그 줄까지의 줄들
    ({int at, StitchFold? fold, List<SelectorRow> inner})? place(int seq) {
      final at = visible.indexWhere((row) => row.seq == seq);
      if (at >= 0) return (at: at, fold: null, inner: const []);
      for (final line in lines) {
        if (line is! FoldLine) continue;
        final ordered = line.fold.up ? line.fold.rows.rows.reversed.toList() : line.fold.rows.rows;
        final inside = ordered.indexWhere((row) => row.seq == seq);
        if (inside < 0) continue;
        return (at: visible.indexWhere((row) => row.seq == line.fold.anchor), fold: line.fold, inner: ordered.sublist(0, inside + 1));
      }
      return null;
    }

    final x = place(a), y = place(b);
    if (x == null || y == null) return const [];
    if (x.fold != null && identical(x.fold, y.fold)) {
      final (short, long) = x.inner.length < y.inner.length ? (x.inner, y.inner) : (y.inner, x.inner);
      return long.sublist(short.length - 1);
    }
    return [...x.inner, ...visible.sublist(min(x.at, y.at), max(x.at, y.at) + 1), ...y.inner];
  }

  bool _between(int seq) {
    final a = from?.seq;
    final b = to?.seq;
    return a != null && b != null && rowsBetween(a, b).any((row) => row.seq == seq);
  }

  /// 이 역 아래쪽 선이 고른 구간에 드는가.
  bool coversBelow(int seq) {
    final known = path;
    if (known != null) return known.below.contains(seq);
    final at = visible.indexWhere((row) => row.seq == seq);
    return at >= 0 && at + 1 < visible.length && _between(seq) && _between(visible[at + 1].seq);
  }

  String nameOf(String node) => names[node] ?? node;

  /// 연결 줄의 상대 역 이름. 끝난 연결이면 그 연결이 끝난 날 전날, 상대 노선의 이름이다 (4회차 kyushu_2-007)
  String linkNameOf(SelectorLink link, String node) {
    final day = endedLinkNameDay(link, date);
    return (day == null ? null : names[endedLinkNameKey(node, link.otherLineId, day)]) ?? nameOf(node);
  }

  /// 출발역을 고른 뒤 도착역 후보까지 몇 역인가 (DESIGN §1.5). 고를 수 있는 역만 센다.
  int? stopsAway(SelectorRow row) {
    final start = from;
    if (start == null || to != null || !row.selectable || row.seq == start.seq) return null;
    // 그 방향으로 갈 수 없는 역(한 방향 운행·정차)에는 거리를 달지 않는다. 눌러도 받지 않는다
    if (reachable case final open? when !open.contains(row.seq)) return null;
    final between = rowsBetween(start.seq, row.seq);
    return between.isEmpty ? null : between.where((r) => r.selectable && r.seq != start.seq).length;
  }

  /// 한 바퀴를 골랐는가.
  bool get isLap => from != null && from?.node == to?.node;

  /// 출발과 도착을 맞바꿀 수 있는가. 두 역이 다 이 줄에 있고 한 바퀴가 아니어야 한다.
  /// 다른 계통에서 넘겨받은 출발역은 이 줄에 없어 도착역이 될 수 없다.
  bool get canSwap => from != null && to != null && !isLap && from!.seq != RecordSessionController._carried && to!.seq != RecordSessionController._carried;

  /// 하단에 세는 역 수. 고를 수 있는 역만 센다 (DESIGN §8).
  int get pickedStops => {
        for (final row in rows)
          if (row.selectable && isPicked(row.seq)) row.seq,
      }.length;
}

sealed class SaveOutcome {
  const SaveOutcome();
}

final class SaveDone extends SaveOutcome {
  const SaveDone(this.change, {required this.ticket});

  final Change change;
  final RideTicketData ticket;
}

/// 승차권에 찍는 값.
final class RideTicketData {
  const RideTicketData({
    required this.lineName,
    required this.fromName,
    required this.toName,
    required this.dateInput,
    required this.meters,
    this.kmEstimated = false,
    this.before,
    this.after,
    this.newMeters = 0,
    this.allTime = false,
    this.daysLeft,
  });

  final String lineName;
  final String fromName;
  final String toName;
  final String? dateInput;
  final int meters;

  /// 탄 역이나 내린 역의 km가 추정값이다 (DESIGN §4.5).
  final bool kmEstimated;
  final Score? before;
  final Score? after;

  /// 이 기록으로 처음 탄 km. 완주율 글자가 반올림으로 앞뒤 같게 보일 때 덧붙인다 (DESIGN §8.0)
  final int newMeters;

  /// [before]·[after]가 역대(폐선 포함) 기준이다. 폐지 구간만 처음 탄 기록이다 (DESIGN §8.0)
  final bool allTime;

  /// 예정 기록(「곧 탈 구간」)이면 그날까지 남은 날. 완주율이 오르지 않으므로 [before]·[after]는 없고
  /// [newMeters]는 「타면 새 구간」이다 (DESIGN §5.5).
  final int? daysLeft;
  bool get planned => daysLeft != null;

  /// 이 기록으로 처음 완주했는가. 예정은 아직 탄 것이 아니다.
  bool get completed => !planned && (after?.complete ?? false) && !(before?.complete ?? false);
}

/// 경로가 둘이다. 어느 쪽으로 탔는지 묻는다.
final class SaveAskDirection extends SaveOutcome {
  const SaveAskDirection({required this.upMeters, required this.downMeters});

  final int upMeters;
  final int downMeters;
}

/// 이설 구간이다. 어느 시기의 선로였는지 묻는다.
final class SaveAskRelocation extends SaveOutcome {
  const SaveAskRelocation(this.options);

  final List<RelocationOption> options;
}

/// 그날 그 구간을 탈 수 없다. 경고하고 저장하지 않는다 (DESIGN §2.8 J).
final class SaveUnridable extends SaveOutcome {
  const SaveUnridable();
}

/// 노선·계통·날짜를 바꾸는 중이거나 앞선 저장이 끝나지 않았다. 받지 않았고 화면은 아무것도 하지 않는다.
final class SaveBusy extends SaveOutcome {
  const SaveBusy();
}

final class SaveFailed extends SaveOutcome {
  const SaveFailed(this.reason);

  final ExpandReason? reason;
}

/// 고른 구간을 기록으로 만들기 전의 판정. 저장과 기록 수정의 「적용」이 함께 쓴다.
sealed class DraftOutcome {
  const DraftOutcome();
}

/// 그대로 기록할 수 있는 구간. 구간은 비어 있지 않고 이름은 탑승일의 이름이다.
final class DraftReady extends DraftOutcome {
  DraftReady({
    required this.legs,
    required this.fromAlighted,
    required this.toAlighted,
    required this.dateInput,
    required this.meters,
    required this.kmEstimated,
    this.demoted = false,
    this.expected,
    this.preserveService = false,
  }) : assert(legs.isNotEmpty);

  /// 운행 계통 입력으로 다시 고른 구간이다. 기록 수정은 운행 계통을 지우지 않고 저장한다.
  final bool preserveService;

  final List<RideLeg> legs;
  final bool fromAlighted;
  final bool toAlighted;

  /// 선택기의 탑승일(EDTF). null은 날짜 모름이다. 기록 수정은 이 날짜를 칸에 되돌려 적는다.
  final String? dateInput;

  /// 바퀴 수까지 곱한 거리.
  final int meters;
  final bool kmEstimated;

  /// 기준일보다 이른 날짜라 날짜 모름으로 펼쳤다.
  final bool demoted;

  /// 저장하면 얼마나 오르는가. 승차권이 쓴다.
  final RidePreview? expected;
}

/// 경로가 둘이다. 어느 쪽으로 탔는지 묻는다.
final class DraftAskDirection extends DraftOutcome {
  const DraftAskDirection({required this.upMeters, required this.downMeters});

  final int upMeters;
  final int downMeters;
}

/// 이설 구간이다. 어느 시기의 선로였는지 묻는다.
final class DraftAskRelocation extends DraftOutcome {
  const DraftAskRelocation(this.options);

  final List<RelocationOption> options;
}

/// 그날 그 구간을 탈 수 없다 (DESIGN §2.8 J).
final class DraftUnridable extends DraftOutcome {
  const DraftUnridable();
}

/// 줄을 다시 읽는 중이거나 앞선 판정이 끝나지 않았다. 받지 않았다.
final class DraftBusy extends DraftOutcome {
  const DraftBusy();
}

final class DraftFailed extends DraftOutcome {
  const DraftFailed(this.reason);

  final ExpandReason? reason;
}

/// 기록 수정이 선택기를 여는 값. 저장된 구간의 첫 계통과 두 끝 역이다 (ARCHITECTURE §2.3 `/record/:rideId`).
final class EditRouteSeed {
  const EditRouteSeed({
    required this.lineId,
    required this.routeId,
    this.fromNode,
    this.toNode,
    this.lastRouteId,
    this.dateInput,
    this.direction,
    this.laps = 1,
    this.editingRideId,
  });

  final String lineId;
  final String? routeId;

  /// 고치는 기록. 선택기는 이 기록을 빼고 탄 구간과 미리 보기를 센다.
  final RideId? editingRideId;
  final String? fromNode;
  final String? toNode;

  /// 마지막 구간의 계통. 같은 노선의 다른 계통으로 끝났으면 그 계통에서 도착역을 찾는다.
  final String? lastRouteId;

  /// 기록 수정 화면의 탑승일(EDTF). 하루·달·해·날짜 모름 그대로 연다.
  final String? dateInput;

  /// 순환에서 탄 방향.
  final String? direction;

  /// 한 바퀴 기록의 바퀴 수.
  final int laps;
}

/// 노선 화면 머리의 길이를 재는 그날의 단위. 노선·날짜·승계가 같으면 같은 값이라 한 번만 구한다:
/// 구하려면 팩의 구간 소속 행 전부를 훑는다. 화면이 역을 누를 때마다 다시 구하지 않는다.
final lineUnitsProvider = Provider.autoDispose.family<Set<NetUnit>, ({String line, String day, bool carryover})>(
  (ref, key) => lineUnits(ref.watch(networkProvider), key.line, key.day, carryover: key.carryover, running: true).$1,
);

final recordSessionProvider =
    NotifierProvider<RecordSessionController, RecordSessionState>(RecordSessionController.new);

final class RecordSessionController extends Notifier<RecordSessionState> {
  /// 지금 계통에 없는 출발역의 seq.
  static const _carried = -1;

  /// 넘어오기 전의 노선들. 뒤로 가기가 하나씩 되돌아간다.
  final _trail = <({String lineId, String routeId, String node})>[];

  @override
  RecordSessionState build() {
    // 체크박스를 바꾸면 줄이 달라지므로 고른 것을 푼다
    // 전환 중이면 그 전환의 읽기는 버려지고(부른 쪽 뒤처리도 멈춘다) 이 읽기가 새 설정으로 줄을 채운다
    ref.listen(displayOptionsProvider, (_, next) {
      if (state.routeId == null) return;
      state = state.copyWith(clearPicks: true);
      unawaited(_refresh());
    });
    return RecordSessionState(floorDate: _network.floorDate);
  }

  Network get _network => ref.read(networkProvider);
  RouteResolver get _resolver => RouteResolver(_network);

  bool get isLoop {
    final routeId = state.routeId;
    return routeId != null && _network.routes[routeId]!.closed;
  }

  /// 노선을 연다. 기본 날짜는 현행 노선이면 오늘, 폐선이면 날짜 모름이다.
  ///
  /// 일부만 폐지된 노선을 폐선 목록에서 열면 [dateUnknown]이다. 오늘이면 그 구간을 고를 수 없다.
  Future<void> open({
    required String lineId,
    String? routeId,
    String? fromNode,
    String? focusNode,
    bool dateUnknown = false,
  }) async {
    final route = routeId ?? _mainRoute(lineId);
    final today = ref.read(todayProvider);
    _trail.clear();
    final opened = SelectorBuilder(_network).build(route, DateSpan.parse(today));
    final current = opened.any((row) => row.selectable);
    state = RecordSessionState(
      floorDate: _network.floorDate,
      lineId: lineId,
      routeId: route,
      dateInput: current && !dateUnknown ? today : null,
    );
    // 여는 일은 진행 중인 전환을 밀어낸다(다른 화면에서 다른 노선을 열었다). 밀려난 쪽은 뒤처리를 하지 않는다
    if (!await _refresh()) return;
    _pickNode(fromNode);
    // 열람 전용을 찾아 왔으면 고르지 않고 그 자리로만 옮긴다
    if (focusNode != null) {
      for (final row in state.rows) {
        if (row.node == focusNode) state = state.copyWith(focus: row.seq);
      }
    }
  }

  /// 기록 수정으로 선택기를 연다. 탑승일은 기록 수정 화면의 값 그대로다(오늘로 바꾸지 않는다).
  /// 출발역을 고르고 도착역을 눌러 본다. 그날 도착역을 고를 수 없으면 출발역만 남기고 [RecordSessionState.editReselect]를 세운다.
  /// 고른 두 역 가운데 위쪽 역으로 화면을 옮겨 고른 구간이 아래로 펼쳐지게 한다.
  Future<void> openForEdit(EditRouteSeed seed) async {
    final network = _network;
    final known = seed.routeId != null && network.routes.containsKey(seed.routeId);
    final lineId = known ? network.routes[seed.routeId]!.lineId : seed.lineId;
    if (!canOpen(lineId)) return;
    _trail.clear();
    state = RecordSessionState(
      floorDate: network.floorDate,
      lineId: lineId,
      routeId: known ? seed.routeId : _mainRoute(lineId),
      dateInput: seed.dateInput,
      editingRideId: seed.editingRideId,
    );
    await _loadEditHits();
    if (!await _refresh()) return;
    // 칩이 없는 계통(본선 줄에 이어 그린 계통)이면 화면은 본선 줄이다
    final main = state.mainRoute;
    if (main != null && state.routeId != main && !state.chips.contains(state.routeId)) state = state.copyWith(routeId: main);
    final fromNode = seed.fromNode;
    final toNode = seed.toNode;
    if (fromNode == null) return;
    _pickNode(fromNode);
    final from = state.from;
    if (from == null || toNode == null) {
      if (from != null) state = state.copyWith(editReselect: true);
      return;
    }
    var reached = _tapTo(toNode);
    final last = seed.lastRouteId;
    if (!reached && last != null && last != state.routeId && network.routes.containsKey(last)) {
      await selectRoute(last);
      reached = state.from != null && _tapTo(toNode);
    }
    if (!reached) {
      if (state.from case final picked?) state = state.copyWith(editReselect: true, focus: picked.seq);
      return;
    }
    if (isLoop && seed.direction != null && (state.ways != null || state.isLap)) setDirection(seed.direction!);
    if (state.isLap && seed.laps > 1) setLaps(seed.laps);
    final a = state.from?.seq, b = state.to?.seq;
    if (a != null && b != null) {
      final top = a == _carried ? b : (b == _carried ? a : min(a, b));
      state = state.copyWith(focus: top);
    }
    state = state.copyWith(editPristine: true);
  }

  /// 기록 수정에서 다른 노선을 골랐다. 고르던 탑승일을 그대로 두고 연다. 고치는 기록([editingRideId])은 주지 않으면 그대로다.
  Future<void> openLineForEdit({required String lineId, String? routeId, String? fromNode, String? dateInput, RideId? editingRideId}) async {
    if (!canOpen(lineId)) return;
    _trail.clear();
    state = RecordSessionState(
      floorDate: _network.floorDate,
      lineId: lineId,
      routeId: routeId ?? _mainRoute(lineId),
      dateInput: dateInput,
      editingRideId: editingRideId ?? state.editingRideId,
    );
    await _loadEditHits();
    if (!await _refresh()) return;
    _pickNode(fromNode);
  }

  /// 고치는 기록을 뺀 탄 단위를 읽어 둔다. 미리 보기가 고르는 순간 이 값을 쓴다.
  /// 선택기가 살아 있는 동안 듣고 있어 다시 읽지 않는다. 읽지 못하면 빈 값으로 센다(미리 보기만 틀린다).
  Future<void> _loadEditHits() async {
    final id = state.editingRideId;
    if (id == null) return;
    ref.listen(unitHitsExcludingProvider(id), (_, _) {});
    try {
      await ref.read(unitHitsExcludingProvider(id).future);
    } on Object {
      // 미리 보기만 쓰는 값이다
    }
  }

  /// 탄 단위. 기록 수정이면 고치는 기록을 뺀 값이다.
  Map<int, String?> get _hits {
    final id = state.editingRideId;
    final hits = id == null ? ref.read(unitHitsProvider) : ref.read(unitHitsExcludingProvider(id));
    return hits.value ?? const {};
  }

  /// 출발역을 고른 채 [node]를 도착역으로 눌러 본다. 받았으면 참이다.
  /// 같은 역이 여러 줄이면(순환·올가미) 받는 줄을 찾는다. 출발역과 같은 역이면 순환에서 한 바퀴다
  bool _tapTo(String node) {
    final from = state.from;
    if (from == null) return false;
    if (from.node == node) {
      if (!isLoop) return false;
      pickLap();
      return state.to != null;
    }
    final candidates = <SelectorRow>[
      for (final row in state.rows)
        if (row.node == node && row.selectable && row.seq != from.seq) row,
      for (final line in state.lines)
        if (line is FoldLine)
          for (final row in line.fold.rows.rows)
            if (row.node == node && row.selectable && row.seq != from.seq) row,
    ];
    for (final row in candidates) {
      tap(row);
      if (state.to != null) return true;
      // 받지 않았으면 출발역만 남아 있다. 다음 줄을 눌러 본다
      if (state.from?.seq != from.seq) return false;
    }
    return false;
  }

  /// 그 역 줄로 화면을 옮긴다
  void focusOn(int seq) => state = state.copyWith(focus: seq);

  /// 화면이 그 역 줄로 옮기기 시작했다. 요청을 비워 같은 줄을 다시 청해도 다시 옮기게 한다.
  void focusTaken() {
    if (state.focus != null) state = state.copyWith(clearFocus: true);
  }

  void _pickNode(String? node) {
    if (node == null) return;
    for (final row in state.rows) {
      if (row.node == node && row.selectable) {
        state = state.copyWith(focus: row.seq);
        tap(row);
        return;
      }
    }
  }

  String _mainRoute(String lineId) => _network.mainRouteOf(lineId);

  List<String> get routeChoices => _network.routesOfLine(state.lineId ?? '');

  /// 그날의 노선. 화면 제목과 km가 이 값을 따른다.
  String get shownLine {
    final routeId = state.routeId;
    return routeId == null ? '' : _network.lineOnDate(routeId, state.date);
  }

  /// 그날의 회사들. 폐선이면 마지막 회사다.
  String get operatorName {
    final day = state.date ?? DateSpan.parse(ref.read(todayProvider));
    final names = ref.read(nameBookProvider).operators;
    return [
      for (final id in _network.operatorsOn(shownLine, day)) names[id] ?? '',
    ].join(' · ');
  }

  bool canOpen(String? lineId) =>
      lineId != null && _network.routesOfLine(lineId).isNotEmpty;

  /// 분기나 끝 줄로 다른 노선에 넘어간다. 고르던 역은 사라지고 날짜는 이어진다 (DESIGN §8).
  ///
  /// 화면은 고른 역이 있으면 먼저 묻는다.
  /// 넘어간 노선에서는 갈림 역으로 옮긴다. 다른 이름 역이면 상대 노선의 그 역([SelectorLink.otherNode])이고,
  /// 돌아올 때는 이 노선의 그 역([at])이다. 상대 역을 보지 않으면 이름이 다른 갈림 역(新八代 ↔ 八代 등)에서 넘어간 노선의 맨 위에 머물렀다 (13회차)
  Future<void> jumpTo(SelectorLink link, SelectorRow at) async {
    final lineId = link.otherLineId;
    if (busy || !canOpen(lineId)) return;
    final node = link.otherNode ?? at.node;
    _trail.add((lineId: state.lineId!, routeId: state.routeId!, node: at.node));
    await _move(lineId!, _routeFor(lineId, node, link.otherRouteId), node);
  }

  /// 이관 구간의 구분선에서 이어받은 노선으로 넘어간다 (DESIGN §8.0.1). [node] 역으로 스크롤한다.
  Future<void> jumpToLine(String lineId, String node) async {
    if (busy || !canOpen(lineId)) return;
    _trail.add((lineId: state.lineId!, routeId: state.routeId!, node: node));
    await _move(lineId, _routeFor(lineId, node, null), node);
  }

  /// 넘어갈 노선에서 [node]가 서는 계통. 연결이 가리킨 계통([preferred])이 그 역에 서면 그것이고, 아니면 그 역에 서는
  /// 그 노선의 계통 가운데 본선이 앞선다. 서는 계통이 없으면 가리킨 계통, 그것도 없으면 본선이다
  String _routeFor(String lineId, String node, String? preferred) {
    bool stopsAt(String routeId) => _network.stops(routeId).any((stop) => stop.node == node);
    if (preferred != null && _network.routes.containsKey(preferred) && stopsAt(preferred)) return preferred;
    final at = _network.routesAt(node);
    for (final routeId in _network.routesOfLineMainFirst(lineId)) {
      if (at.contains(routeId)) return routeId;
    }
    return preferred ?? _mainRoute(lineId);
  }

  /// 넘어온 노선으로 돌아간다. 돌아갈 곳이 없으면 거짓이다. 전환 중이면 받지 않고 그대로 둔다(참: 화면을 닫지 않는다).
  Future<bool> jumpBack() async {
    if (_trail.isEmpty) return false;
    if (busy) return true;
    final back = _trail.removeLast();
    await _move(back.lineId, back.routeId, back.node);
    return true;
  }

  Future<void> _move(String lineId, String routeId, String node) async {
    final date = state.dateInput;
    state = RecordSessionState(
      floorDate: _network.floorDate,
      lineId: lineId,
      routeId: routeId,
      dateInput: date,
      depth: _trail.length,
      editingRideId: state.editingRideId,
    );
    if (!await _refresh()) return;
    // 칩이 없는 계통(본선 줄에 이어 그리거나 접은 계통)을 골랐으면 화면은 본선 줄이다. 계통도 본선으로 맞춘다(탄 칸·뒤로 가기가 화면과 같은 계통을 본다)
    final main = state.mainRoute;
    if (main != null && state.routeId != main && !state.chips.contains(state.routeId)) state = state.copyWith(routeId: main);
    final seq = _rowOf(node);
    if (seq != null) state = state.copyWith(focus: seq);
  }

  /// [node]로 옮길 줄. 보이는 본선 줄이 먼저이고, 없으면 접힌 선형 안의 줄(화면이 그 선형을 편다), 그다음 같은 역 묶음의 다른 노드다.
  /// 고를 수 있는 줄만 찾지 않는다(그날 폐역인 갈림 역도 그 자리로 옮긴다). 어디에도 없으면(그 역을 숨겼다) 옮기지 않는다
  int? _rowOf(String node) {
    final group = _network.data.nodeGroups[node];
    bool same(String other) => other == node;
    bool grouped(String other) => group != null && _network.data.nodeGroups[other] == group;
    for (final test in [same, grouped]) {
      for (final row in state.visible) {
        if (test(row.node)) return row.seq;
      }
      for (final line in state.lines) {
        if (line is! FoldLine) continue;
        for (final inner in line.lines) {
          if (inner is StopLine && test(inner.row.node)) return inner.row.seq;
        }
      }
    }
    return null;
  }

  /// 계통 칩을 바꿔도 출발역을 유지한다 (DESIGN §8).
  ///
  /// 앞선 전환(날짜·계통·노선 바꾸기)이나 저장이 끝나지 않았으면 받지 않는다. 칩 연타가 낡은 줄 위에서 출발역을 옮기지 않게 한다.
  Future<void> selectRoute(String routeId) async {
    if (busy) return;
    final node = state.from?.node;
    final name = node == null ? null : state.nameOf(node);
    state = RecordSessionState(
      floorDate: state.floorDate,
      lineId: state.lineId,
      routeId: routeId,
      dateInput: state.dateInput,
      depth: _trail.length,
      editingRideId: state.editingRideId,
    );
    if (!await _refresh() || node == null) return;
    if (state.rows.any((row) => row.node == node && row.selectable)) return _pickNode(node);
    // 이 계통에 없는 출발역은 줄이 없어도 고른 채로 둔다. 도착역은 계통을 넘어 찾는다
    state = state.copyWith(names: {...state.names, node: name!});
    _setPicks(StopPick(_carried, node), null);
  }

  /// 탑승일을 바꾸면 상태표만 다시 적용한다.
  ///
  /// 고른 구간을 그날 탈 수 없으면 날짜 변경을 받지 않는다. 고른 역과 원래 날짜는 그대로다
  /// (DESIGN §8.0.1 탑승일, §2.8 J). 받지 않았으면 참이고 화면이 경고한다.
  ///
  /// 앞선 전환이나 저장이 끝나지 않았으면 아무것도 바꾸지 않고 거짓이다(경고할 일이 아니다).
  /// 겹쳐 돌면 뒤처리가 옛 날짜의 줄과 새 날짜를 섞어 판정한다 (9회차 4차 점검 R4B-01).
  Future<bool> setDate(String? raw) async {
    if (busy) return false;
    final previous = state.dateInput;
    final origin = state.origin;
    final from = state.from;
    final to = state.to;
    final direction = state.direction;
    // 줄을 비우지 않는다. 비우면 DB를 다녀오는 사이에 목록이 맨 위로 돌아간다
    state = state.copyWith(dateInput: raw, clearDate: raw == null);
    // 다른 전환이 밀어냈으면(노선을 새로 열었거나 표시 설정이 바뀌었다) 그쪽이 상태를 맡는다
    if (!await _refresh()) return false;
    final nextFrom = from == null ? null : _carry(from, origin);
    final nextTo = to == null ? null : _carry(to, origin);
    bool open(StopPick pick) => pick.seq == _carried || state.rows.any((row) => row.seq == pick.seq && row.selectable);
    final lost = [(from, nextFrom), (to, nextTo)].any((pick) => pick.$1 != null && (pick.$2 == null || !open(pick.$2!)));
    if (raw != null && (lost || (nextFrom != null && nextTo != null && _unridable(nextFrom, nextTo, direction)))) {
      state = state.copyWith(dateInput: previous, clearDate: previous == null);
      if (!await _refresh()) return false;
      _setPicks(from, to, direction: direction);
      return true;
    }
    _setPicks(nextFrom, nextTo, direction: direction);
    return false;
  }

  /// 탑승일을 바꾸면 줄의 순번이 새로 매겨진다(DESIGN §8.3). 고른 역을 새 줄의 같은 역으로 옮긴다.
  /// 같은 역이 두 번 나오면(순환·올가미) 원래 계통과 순번이 같은 줄이고, 줄이 없어졌으면 null이다
  StopPick? _carry(StopPick pick, Map<int, StitchOrigin> before) {
    if (pick.seq == _carried) return pick;
    SelectorRow? hit;
    for (final row in state.rows) {
      if (row.node != pick.node) continue;
      if (state.origin[row.seq] == before[pick.seq]) return StopPick(row.seq, row.node);
      hit ??= row;
    }
    return hit == null ? null : StopPick(hit.seq, hit.node);
  }

  /// 고른 구간을 탑승일에 탈 수 없는가 (DESIGN §2.8 J). 기준일 이전은 기록 범위 밖이라 아니다.
  bool _unridable(StopPick from, StopPick to, String? direction) {
    if (_network.rideDate(_date) == null) return false;
    final result = _record(from, to, direction: direction);
    if (result.status == ResolveStatus.invalid) return false;
    if (result.demoted) return true;
    if (!result.saved) return false;
    return RideInterpreter(_network).unridable(_draft(result, from, to, direction));
  }

  /// 고른 끝이 승하차 불가 끝 노드(분기점·신호장, 그날 서지 않는 계통 끝 역)인가. 그 끝은 내리지 않고 지나간 것으로 저장한다.
  /// 그래야 그날 서지 않는 역 정차 기간으로 기록이 막히지 않는다 (5번 결정 junction-nodes-rule, 2026-11-19)
  bool _passes(StopPick pick) => state.visible.any((row) => row.seq == pick.seq && (row.passing || row.noBoarding));

  /// 판정용 기록. 이름은 비워 둔다.
  Ride _draft(Expansion result, StopPick from, StopPick to, String? direction) => Ride.draft(
        dateInput: state.dateInput,
        fromAlighted: !_passes(from),
        toAlighted: !_passes(to),
        legs: _isAcross(from, to)
            ? [
                for (final (seq, leg) in result.legs.indexed)
                  RideLeg(
                    seq: seq,
                    lineId: LineId(leg.lineId),
                    routeId: RouteId(leg.routeId),
                    fromNode: NodeId(leg.from!),
                    toNode: NodeId(leg.to!),
                    direction: _network.routes[leg.routeId]!.closed
                        ? _resolver.record(leg.routeId, leg.from!, leg.to!).direction
                        : null,
                    lineLabel: '',
                    fromLabel: '',
                    toLabel: '',
                  ),
              ]
            : [
                RideLeg(
                  seq: 0,
                  lineId: LineId(_network.routes[_pickRoute(from, to)]!.lineId),
                  routeId: RouteId(_pickRoute(from, to)),
                  fromNode: NodeId(from.node),
                  toNode: NodeId(to.node),
                  direction: direction ??
                      (_network.routes[_pickRoute(from, to)]!.closed ? result.direction : null),
                  lineLabel: '',
                  fromLabel: '',
                  toLabel: '',
                ),
              ],
      );

  /// 앞선 새로 읽기가 늦게 끝나 다른 노선의 줄을 덮지 않게 한다.
  int _generation = 0;

  /// 끝난(적용했거나 실패한) 마지막 세대. [_generation]과 다르면 줄을 읽는 중이다.
  int _settled = 0;

  /// 저장이 도는 중이다. 저장은 고른 역·날짜를 읽은 뒤 DB를 다녀온다.
  bool _saving = false;

  /// 줄을 다시 읽는 중이거나 저장하는 중이다. 이 동안 상태의 날짜·계통과 줄(rows)이 서로 다른 때의 것일 수 있어
  /// 역 누르기·계통과 날짜 바꾸기·분기 넘어가기·저장을 받지 않는다. 노선 열기([open])만 받는다(앞선 전환을 밀어낸다).
  bool get busy => _settled != _generation || _saving;

  /// 줄을 다시 읽어 상태에 넣는다. 읽는 사이 다른 읽기가 시작됐으면 결과를 버리고 거짓이다.
  /// 부른 쪽은 거짓이면 뒤처리(고른 역 옮기기·화면 옮기기)를 하지 않는다: 줄이 자기 것이 아니다.
  Future<bool> _refresh() async {
    final generation = ++_generation;
    try {
      return await _read(generation);
    } finally {
      // 읽기가 실패해도 다음 누름은 받는다. 밀려난 읽기는 새 읽기가 끝날 때까지 풀지 않는다
      if (generation == _generation) _settled = generation;
    }
  }

  Future<bool> _read(int generation) async {
    final date = state.date;
    final reader = ref.read(packReaderProvider);
    final network = _network;
    final screen = await SessionScreenBuilder(network, reader, ref.read(displayRulesProvider))
        .build(state.lineId!, routeId: state.routeId, date: date, options: ref.read(displayOptionsProvider));
    final SessionScreen(:chip, :chips, :stitched, :visible, :rows, :lines, :parallels, :stops, :branches) = screen;
    // 화면 단계에서 만든 연결(직통 노선의 반대 방향 환승)의 역도 이름을 가져온다. 데이터 연결만 모으면 노드 ID가 보였다 (5회차 R18)
    Iterable<String> drawnStops(List<SelectorLine> ls) sync* {
      for (final l in ls) {
        if (l is StopLine) {
          for (final g in l.transfers) {
            for (final d in g.items) {
              yield* [?d.link.otherNode, ?d.link.nextStop, ?d.link.terminal];
            }
          }
        } else if (l is FoldLine) {
          yield* drawnStops(l.lines);
        }
      }
    }

    final ids = <String>{
      ...drawnStops(lines),
      for (final run in parallels) ...[?run.inNext, ?run.inTerminal, ?run.outNext, ?run.outTerminal],
      for (final l in lines)
        if (l is StopLine)
          for (final end in l.laneEnds) ?end.item.link.otherNode,
      for (final row in rows) row.node,
      for (final row in rows)
        for (final link in [...row.links, ...row.goneLinks]) ...[
          ?link.otherNode,
          ?link.nextStop,
          ?link.terminal,
        ],
    };
    // 끝난 연결 줄의 상대 역은 그 연결이 끝난 날 전날, 상대 노선의 이름이다 (4회차 kyushu_2-007: 臼ノ浦線 「松浦線 다음 上佐々」)
    final endedIds = <(String?, String), Set<String>>{};
    // 병주 끝 이름표의 상대 역도 함께
    final ends = [for (final l in lines) if (l is StopLine) for (final end in l.laneEnds) end.item.link];
    for (final links in [for (final row in rows) [...row.links, ...row.goneLinks], ends]) {
      for (final link in links) {
        final day = endedLinkNameDay(link, date);
        if (day == null) continue;
        (endedIds[(link.otherLineId, day)] ??= {}).addAll([?link.otherNode, ?link.nextStop, ?link.terminal]);
      }
    }
    final endedKeys = endedIds.keys.toList();
    final japaneseUi = reader.languages.first == 'ja';
    final rowNodes = [for (final row in rows) row.node];
    final archiveIds = [
      for (final stop in stops) stop.id,
      for (final branch in branches) branch.id,
    ];
    final plainIds = [for (final id in archiveIds) if (!id.startsWith('link:')) id];
    // 기존 노드와 이은 열람 전용 역은 누르면 「지금의 ○○」를 덧붙인다
    final nowNodes = {for (final stop in stops) if (stop.node != null) stop.id: stop.node!};
    const none = <String, String>{};
    // 서로 기대지 않는 읽기는 한꺼번에 보낸다. 차례로 기다리면 읽기 수만큼 DB 격리를 오간다.
    // 끝난 연결의 이름은 (상대 노선, 날)마다 따로 읽지 않고 한 문장으로 읽는다 (9회차 4차 점검 R4B-15)
    final baseRead = reader.nodeNames(ids, lineId: state.lineId, routeId: chip, date: date?.lo);
    final endedRead = reader.nodeNamesFor([for (final key in endedKeys) (ids: endedIds[key]!, lineId: key.$1, date: key.$2)]);
    final japaneseRead = reader.nodeNames(rowNodes, lineId: state.lineId, routeId: chip, date: date?.lo, languages: const ['ja']);
    final readingsRead = japaneseUi ? reader.nodeReadings(rowNodes, lineId: state.lineId, routeId: chip, date: date?.lo) : Future.value(none);
    // 날짜를 모를 때만 작은 표식을 단다. 날짜가 있으면 그날 이름에 표시가 붙는다
    final pastRead = date == null && state.lineId != null ? reader.pastTempMarks(rowNodes, state.lineId!, routeId: chip) : Future.value(none);
    final plainRead = reader.archiveNames(plainIds);
    final labelRead = reader.archiveLinkLabels(archiveIds);
    final nowRead = reader.nodeNames(nowNodes.values);
    final asideRead = japaneseUi ? reader.archiveReadings(plainIds) : reader.archiveNames(plainIds, languages: const ['ja']);
    final movedRead = reader.movedNotes(rowNodes, lineId: state.lineId, date: date?.lo);
    // 그날 아직 열지 않았거나 쉬다가 뒤에 다시 서는 역은 그날 이름이 없다. 그날 날짜로 고르면 지금 이름으로 떨어지므로
    // (1952 京急本線의 京急富岡, 1970 京津線의 びわ湖浜大津) 여는 날의 이름으로 적는다. 같은 역이 그날 다른 행으로도 있으면 그날 이름 그대로다 (10-2회차 C2)
    final openDays = date == null ? const <String, String>{} : openingDays(rows, date.lo);
    final openRead = reader.nodeNamesOn(openDays, lineId: state.lineId, routeId: chip);
    // 모두 끝나기를 기다린다. 하나가 실패하면 그 오류가 그대로 나가고 나머지 오류는 버려지지 않게 여기서 받는다
    await Future.wait<void>([baseRead, endedRead, japaneseRead, readingsRead, pastRead, plainRead, labelRead, nowRead, asideRead, movedRead, openRead]);
    final opened = await openRead;
    final names = {...await baseRead, ...opened.names};
    for (final (at, found) in (await endedRead).indexed) {
      final (other, day) = endedKeys[at];
      for (final MapEntry(key: node, value: name) in found.entries) {
        names[endedLinkNameKey(node, other, day)] = name;
      }
    }
    final japanese = {...await japaneseRead, ...opened.japanese};
    final readings = {
      for (final MapEntry(:key, :value) in (await readingsRead).entries)
        if (!openDays.containsKey(key)) key: value,
      if (japaneseUi) ...opened.readings,
    };
    final pastMarks = await pastRead;
    final plainNames = await plainRead;
    final linkLabels = await labelRead;
    final nowNames = await nowRead;
    final aside = await asideRead;
    final movedNotes = await movedRead;
    final archiveNames = {...plainNames, ...linkLabels};
    final archiveNow = {for (final MapEntry(key: id, value: node) in nowNodes.entries) id: nowNames[node] ?? node};
    // 다른 언어판은 현지 이름과 다른 일본어 이름만 곁에 단다. 일본어판은 읽기다
    final archiveAside = japaneseUi
        ? aside
        : {
            for (final MapEntry(key: id, value: ja) in aside.entries)
              if (ja != archiveNames[id]) id: ja,
          };
    // 한 방향 정차역과 한 방향 칸 (DESIGN §8 한 방향 운행·한 방향 정차)
    String routeOf(SelectorRow row) => stitched.origin[row.seq]?.routeId ?? chip;
    final stopDirections = <int, NetStopDirection>{
      for (final row in visible)
        row.seq: ?network.stopDirectionOf(routeOf(row), row.node, date),
    };
    final oneWayGaps = [
      for (var at = 0; at + 1 < visible.length; at++)
        routeOf(visible[at]) == routeOf(visible[at + 1])
            ? network.oneWayBetween(routeOf(visible[at + 1]), visible[at].node, visible[at + 1].node, date)
            : null,
    ];
    if (generation != _generation) return false;
    state = state.copyWith(
      rows: rows,
      visible: visible,
      lines: lines,
      openGaps: stitched.main.openGaps,
      stopDirections: stopDirections,
      oneWayGaps: oneWayGaps,
      names: {
        ...names,
        if (state.from case StopPick(seq: _carried, :final node)) node: state.nameOf(node),
      },
      japanese: japanese,
      readings: readings,
      pastMarks: pastMarks,
      archiveNames: archiveNames,
      archiveAside: archiveAside,
      archiveNow: archiveNow,
      movedNotes: movedNotes,
      tempWindows: screen.tempWindows,
      tempRoutes: screen.tempRoutes,
      chips: chips,
      origin: stitched.origin,
      mainRoute: screen.mainRoute,
      foreignKm: stitched.foreignKm,
      path: state.preview == null || state.preview!.nodes.isEmpty
          ? null
          : PickedPath.of(visible, state.preview!.nodes, all: rows),
    );
    return true;
  }

  /// 첫 탭은 출발역, 두 번째 탭은 도착역이다. 범위가 있을 때 다시 탭하면 처음부터다.
  ///
  /// 한 방향 운행·정차 때문에 그 방향으로 갈 수 없으면 두 번째 탭을 받지 않고(출발역만 남음), 순환에서 돌아가는 길로
  /// 받았으면 그렇다고 알린다. 화면은 돌려준 값으로 말풍선을 띄운다 (DESIGN §8 한 방향 운행·한 방향 정차).
  ///
  /// 줄을 다시 읽는 중이거나 저장 중이면 받지 않는다([busy]). 화면의 줄이 곧 바뀌어 누른 순번이 다른 역이 될 수 있다.
  OneWayNote? tap(SelectorRow row) {
    if (busy || !row.selectable) return null;
    // 기록 수정의 안내는 사용자가 처음 누르면 거둔다
    if (state.editPristine || state.editReselect) state = state.copyWith(editPristine: false, editReselect: false);
    final from = state.from;
    final to = state.to;
    final pick = StopPick(row.seq, row.node);
    if (from == null || to != null) {
      // 하차전용 역은 출발역이 될 수 없다. 첫 탭에서 바로 알리고 받지 않는다 (DESIGN §8 한 방향 정차)
      final only = state.stopDirections[row.seq];
      if (only?.use == 'alight') {
        return OneWayNote.stop(
          node: row.node,
          label: only!.label,
          down: only.direction == seqUp,
          alight: true,
          from: pick,
          to: pick,
          canReverse: false,
        );
      }
      _setPicks(pick, null);
    } else if (from.seq == row.seq) {
      _setPicks(null, null);
    } else {
      _setPicks(from, pick);
      final preview = state.preview;
      switch (preview?.reason) {
        case ExpandReason.stopDirection:
          _setPicks(from, null);
          final refused = state.stopDirections[row.seq] ?? state.stopDirections[from.seq];
          // 누른 역이 한 방향 정차가 아니면 막힌 곳은 출발역이다. 넘겨받은 출발역은 이 계통에 줄이 없어 줄을 찾지 않고 노드로 적는다
          final atFrom = !state.stopDirections.containsKey(row.seq);
          return OneWayNote.stop(
            node: atFrom ? from.node : row.node,
            label: refused?.label,
            down: refused?.direction == seqUp,
            alight: refused?.use == 'alight' && atFrom,
            from: from,
            to: pick,
            canReverse: from.seq != _carried,
          );
        case ExpandReason.oneWay:
          _setPicks(from, null);
          // 넘겨받은 출발역은 줄이 없어 뒤집어 고를 수 없다
          return OneWayNote.section(down: pick.seq < from.seq, from: from, to: pick, canReverse: from.seq != _carried);
        default:
          if (preview?.around ?? false) {
            return OneWayNote.around(meters: preview!.meters ?? 0, down: preview.direction == seqUp, from: from, to: pick);
          }
      }
    }
    return null;
  }

  /// 말풍선의 `방향 바꾸기`. 출발과 도착을 뒤집어 고른다.
  ///
  /// 두 역의 줄이 지금 줄에 없으면(넘겨받은 출발역, 말풍선이 떠 있는 사이 날짜·계통이 바뀜) 고른 것을 그대로 둔다.
  /// 순환이면 탄 쪽을 반대로 돌린다(같은 선로를 거꾸로 간다). 고른 바퀴 수는 그대로다. 한 방향 순환처럼 반대로 돌 수 없으면 갈 수 있는 쪽이다.
  OneWayNote? reverse(OneWayNote note) {
    if (busy) return null;
    final from = _rowAt(note.to), to = _rowAt(note.from);
    if (from == null || to == null) return null;
    final way = state.direction ?? (state.to == null ? null : state.preview?.direction);
    return _repick(from, to, way: way, laps: state.laps);
  }

  /// 저장 줄의 `⇄`. 출발역과 도착역을 맞바꾼다. 역을 누를 때와 같은 판정이다(한 방향 운행·정차, 하차전용 역).
  ///
  /// 받지 않으면 고른 것을 그대로 두고 까닭을 돌려준다. 화면은 말풍선으로 알린다(`방향 바꾸기`는 없다: 원래 고른 것이 그 방향이다).
  /// 순환이면 탄 쪽을 반대로 돌려 같은 선로를 거꾸로 간 기록이 된다.
  OneWayNote? swap() {
    if (busy || !state.canSwap) return null;
    final from = state.from!, to = state.to!;
    final a = _rowAt(to), b = _rowAt(from);
    if (a == null || b == null) return null;
    final direction = state.direction;
    final laps = state.laps;
    final note = _repick(a, b, way: direction ?? state.preview?.direction, laps: laps);
    if (state.from?.seq == a.seq && state.to?.seq == b.seq) return note;
    _setPicks(from, to, direction: direction);
    state = state.copyWith(laps: laps);
    return note?.withoutReverse;
  }

  /// 지금 줄(접힌 줄 포함)에서 고른 역의 줄.
  SelectorRow? _rowAt(StopPick pick) {
    bool same(SelectorRow row) => row.seq == pick.seq && row.node == pick.node;
    return state.rows.where(same).firstOrNull ??
        [
          for (final line in state.lines)
            if (line is FoldLine) ...line.fold.rows.rows.where(same),
        ].firstOrNull;
  }

  /// [from]에서 [to]로 다시 고른다. 순환에서 [way]로 탔으면 반대쪽으로 돌고, 한 바퀴면 [laps]를 지킨다.
  OneWayNote? _repick(SelectorRow from, SelectorRow to, {required String? way, required int laps}) {
    _setPicks(null, null);
    final first = tap(from);
    if (state.from?.seq != from.seq) return first;
    final note = tap(to);
    final picked = state.from;
    final reached = state.to;
    if (picked == null || reached == null) return note;
    if (way != null && isLoop && state.ways != null) {
      final flipped = way == seqUp ? seqDown : seqUp;
      final reason = _record(picked, reached, direction: flipped).reason;
      if (reason != ExpandReason.oneWay && reason != ExpandReason.stopDirection) {
        setDirection(flipped);
        return null;
      }
    }
    if (state.isLap) state = state.copyWith(laps: laps);
    return note;
  }

  /// 순환에서 같은 역을 다시 누르면 해제와 한 바퀴 중에 고른다 (DESIGN §8).
  bool asksLap(SelectorRow row) =>
      isLoop && row.selectable && state.from?.seq == row.seq && state.to == null;

  void pickLap() {
    final from = state.from;
    if (from != null && !busy) _setPicks(from, from);
  }

  /// 고른 것을 모두 푼다. 줄을 다시 읽는 중이면 받지 않는다: 읽기가 끝나면 전환이 읽기 전에 고른 역을 다시 세운다.
  void clearPicks() {
    if (!busy) _setPicks(null, null);
  }

  /// 순환의 방향을 바꾼다.
  void setDirection(String direction) {
    if (!busy) _setPicks(state.from, state.to, direction: direction);
  }

  void _setPicks(StopPick? from, StopPick? to, {String? direction}) {
    if (from == null) {
      state = state.copyWith(clearPicks: true);
      return;
    }
    final preview = to == null ? null : _record(from, to, direction: direction);
    ({int up, int down})? ways;
    if (isLoop && to != null && from.node != to.node) {
      final up = _record(from, to, direction: seqUp).meters;
      final down = _record(from, to, direction: seqDown).meters;
      if (up != null && down != null) ways = (up: up, down: down);
    }
    // 날짜나 방향만 바꿨으면 고른 바퀴 수를 그대로 둔다
    final laps = from.seq == state.from?.seq && to?.seq == state.to?.seq ? state.laps : 1;
    state = state.copyWith(clearPicks: true).copyWith(
          from: from,
          to: to,
          preview: preview,
          ridePreview: preview == null ? null : _preview(preview),
          path: preview == null || preview.nodes.isEmpty ? null : PickedPath.of(state.visible, preview.nodes, all: state.rows),
          direction: direction,
          ways: ways,
          split: _split(preview),
          laps: laps,
          reachable: to == null ? _reachableFrom(from) : null,
        );
  }

  /// 출발역 [from]에서 갈 수 있는 역 줄. [tap]과 같은 판정이다: 펼친 결과가 한 방향 운행·정차로 막히면 갈 수 없다.
  /// 순환은 막히지 않은 방향으로 돌아 닿으면 갈 수 있다. 이 노선에 한 방향 칸·정차가 없으면 펼쳐 보지 않고 null(모두 갈 수 있다)이다
  Set<int>? _reachableFrom(StopPick from) {
    final network = _network;
    final routes = {
      ?state.routeId,
      if (state.lineId case final line?) ...network.routesOfLine(line),
      for (final origin in state.origin.values) origin.routeId,
    };
    final directional = state.stopDirections.isNotEmpty ||
        routes.any((route) => network.hasOneWay(route) || network.data.stopDirections.any((row) => row.routeId == route));
    if (!directional) return null;
    final rows = <int, SelectorRow>{
      for (final row in state.rows) row.seq: row,
      for (final line in state.lines)
        if (line is FoldLine)
          for (final row in line.fold.rows.rows) row.seq: row,
    };
    return {
      for (final row in rows.values)
        if (row.selectable && row.seq != from.seq)
          if (_record(from, StopPick(row.seq, row.node)).reason case final reason
              when reason != ExpandReason.oneWay && reason != ExpandReason.stopDirection)
            row.seq,
    };
  }

  List<({String lineId, int meters})> _split(Expansion? expansion) {
    if (expansion == null || !expansion.saved) return const [];
    final byLine = <String, int>{};
    for (final leg in expansion.legs) {
      final meters = _network.metersOf(leg.edges, lineId: leg.lineId, date: expansion.date);
      byLine.update(leg.lineId, (m) => m + meters, ifAbsent: () => meters);
    }
    if (byLine.length < 2) return const [];
    return [for (final MapEntry(:key, :value) in byLine.entries) (lineId: key, meters: value)];
  }

  /// 두 바퀴 이상은 저장 화면의 횟수로 받는다 (DESIGN §8).
  void setLaps(int laps) => state = state.copyWith(laps: clampLaps(laps));

  RidePreview? _preview(Expansion expansion) {
    if (!expansion.saved) return null;
    return previewRide(
      _network,
      lineIds: [state.lineId!],
      expansions: [expansion],
      hits: _hits,
      today: ref.read(todayProvider),
      carryover: ref.read(carryoverProvider),
    );
  }

  /// 입력한 날짜 그대로. 펼치기와 저장이 기준일 앞을 날짜 모름으로 내린다.
  DateSpan? get _date {
    final raw = state.dateInput;
    return raw == null ? null : DateSpan.parse(raw);
  }

  /// 날짜 모름에서 이관 뒤 새 역을 골랐는가. 그 역은 이어받은 노선에만 서므로 그 노선 계통을 넘어 저장한다.
  /// 날짜가 있으면 이 계통으로 펼쳐도 그날 노선(이어받은 노선)으로 저장된다 (DESIGN §8.0.1 B안, §2.8 D)
  bool _handAcross(StopPick from, StopPick to) =>
      state.date == null && state.rows.any((row) => row.handedOnly && (row.seq == from.seq || row.seq == to.seq));

  /// 계통을 넘어 구간마다 나눠 저장하는가.
  bool _isAcross(StopPick from, StopPick to) => from.seq == _carried || _handAcross(from, to) || _stitchedRoutes(from, to) != null;

  /// 고른 두 행 사이가 같은 노선의 여러 계통을 이은 줄이면 그 계통들 (DESIGN §8.3). 한 계통 안이면 null.
  /// 접힌 줄 안의 역은 붙는 본선 역 자리로 보고 그 선형 계통을 더한다
  List<String>? _stitchedRoutes(StopPick from, StopPick to) {
    final origin = state.origin;
    if (origin.isEmpty || from.seq == _carried) return null;
    final visible = state.visible;
    final folds = [for (final line in state.lines) if (line is FoldLine) line];
    final routes = <String>{};
    int place(StopPick pick) {
      final at = visible.indexWhere((row) => row.seq == pick.seq);
      if (at >= 0) return at;
      for (final f in folds) {
        if (f.fold.rows.rows.any((row) => row.seq == pick.seq)) {
          routes.addAll({for (final row in f.fold.rows.rows) ?origin[row.seq]?.routeId});
          return visible.indexWhere((row) => row.seq == f.fold.anchor);
        }
      }
      return -1;
    }

    final a = place(from), b = place(to);
    if (a < 0 || b < 0) return null;
    for (var k = min(a, b); k <= max(a, b); k++) {
      if (origin[visible[k].seq]?.routeId case final r?) routes.add(r);
    }
    return routes.length > 1 ? routes.toList() : null;
  }

  /// 고른 두 행이 한 계통 안이면 그 계통. 이은 줄에서 본선 아닌 계통일 수 있다 (DESIGN §8.3)
  String _pickRoute(StopPick from, StopPick to) =>
      state.origin[from.seq]?.routeId ?? state.origin[to.seq]?.routeId ?? state.routeId!;

  Expansion _record(
    StopPick from,
    StopPick to, {
    String? direction,
    String? asOf,
    bool resolveUnknown = false,
  }) {
    if (from.seq == _carried) return _resolver.across(state.lineId!, from.node, to.node, date: _date);
    // 같은 노선의 여러 계통을 이은 줄이면 계통마다 나눠 저장한다 (DESIGN §8.3, §2.8 F)
    if (_stitchedRoutes(from, to) case final routes?) return _resolver.acrossRoutes(routes, from.node, to.node, date: _date);
    final route = _pickRoute(from, to);
    if (_handAcross(from, to)) {
      return _resolver.acrossRoutes([route, ...SelectorBuilder(_network).handRoutes(route)], from.node, to.node, date: _date);
    }
    return _resolver.record(
      route,
      from.node,
      to.node,
      date: _date,
      // 같은 역 두 줄이면 한 바퀴다. 방향이 있어야 펼쳐진다. 한 방향 순환은 운행 방향으로 돈다 (DESIGN §8)
      direction: direction ?? (isLoop && from.node == to.node ? _lapDirection(from.node) : null),
      asOf: asOf == null ? null : DateSpan.parse(asOf),
      resolveUnknown: resolveUnknown,
    );
  }

  String _lapDirection(String node) =>
      _resolver.record(state.routeId!, node, node, date: _date, direction: seqUp).reason == ExpandReason.oneWay
          ? seqDown
          : seqUp;

  /// 기록에 남길 노선. 펼친 구간이 모두 한 노선이면 그 노선이고, 여러 노선에 걸치면 그날의 노선이다.
  String _labelLine(Expansion result) {
    final lines = {for (final leg in result.legs) leg.lineId};
    return lines.length == 1 ? lines.single : shownLine;
  }

  /// 계통마다 한 구간으로 나눈다 (DESIGN §2.8 F).
  Future<List<RideLeg>> _acrossLegs(Expansion result) async {
    // 상태는 DB를 다녀오기 전에 읽는다. 다녀온 뒤의 상태는 다른 노선일 수 있다
    final book = ref.read(nameBookOnProvider(state.day));
    final date = _date;
    final lineId = state.lineId;
    final shown = shownLine;
    final names = await ref.read(packReaderProvider).nodeNames(result.nodes, date: state.day);
    return [
      for (final (seq, leg) in result.legs.indexed)
        RideLeg(
          seq: seq,
          lineId: LineId(leg.lineId),
          routeId: RouteId(leg.routeId),
          fromNode: NodeId(leg.from!),
          toNode: NodeId(leg.to!),
          direction: _network.routes[leg.routeId]!.closed
              ? _resolver.record(leg.routeId, leg.from!, leg.to!, date: date).direction
              : null,
          // 이어받은 노선 구간은 그 노선 이름이다
          lineLabel: book.lines[leg.lineId == lineId ? shown : leg.lineId] ?? leg.lineId,
          fromLabel: names[leg.from] ?? leg.from!,
          toLabel: names[leg.to] ?? leg.to!,
        ),
    ];
  }

  /// 저장 때 묻는 것이 있으면 묻는 값을 돌려준다. 답을 넣어 다시 부른다.
  ///
  /// 줄을 다시 읽는 중이거나 앞선 저장이 끝나지 않았으면 [SaveBusy]다. 저장이 도는 동안은 역 누르기와 전환을 받지 않는다:
  /// 저장은 DB를 다녀오는 사이에도 고른 역·날짜가 그대로라고 본다 (9회차 4차 점검 R4B-01).
  Future<SaveOutcome> save({
    String? direction,
    String? asOf,
    bool resolveUnknown = false,
  }) async {
    if (busy) return const SaveBusy();
    _saving = true;
    try {
      return await _save(direction: direction, asOf: asOf, resolveUnknown: resolveUnknown);
    } finally {
      _saving = false;
    }
  }

  /// 고른 구간을 기록할 구간으로 만든다. 저장하지 않는다. 묻는 것이 있으면 묻는 값을 돌려주고 답을 넣어 다시 부른다.
  /// 기록 수정의 「적용」이 이것만 부르고 구간을 기록 수정 화면에 돌려준다 (ARCHITECTURE §2.3 `/record/:rideId`).
  Future<DraftOutcome> draft({String? direction, String? asOf, bool resolveUnknown = false}) async {
    if (busy) return const DraftBusy();
    _saving = true;
    try {
      return await _drafted(direction: direction, asOf: asOf, resolveUnknown: resolveUnknown);
    } finally {
      _saving = false;
    }
  }

  Future<DraftOutcome> _drafted({String? direction, String? asOf, required bool resolveUnknown}) async {
    final from = state.from;
    final to = state.to;
    if (from == null || to == null) return const DraftFailed(null);
    final chosen = direction ?? state.direction;
    final result =
        _record(from, to, direction: chosen, asOf: asOf, resolveUnknown: resolveUnknown);
    // 그날 경로가 없으면 날짜 모름으로 내리지 않고 경고한다. 기준일 이전은 내린다 (DESIGN §2.8 J)
    if (result.demoted && result.status != ResolveStatus.invalid && _network.rideDate(_date) != null) {
      return const DraftUnridable();
    }
    switch (result) {
      case Expansion(reason: ExpandReason.ambiguousPath):
        final up = _record(from, to, direction: seqUp);
        final down = _record(from, to, direction: seqDown);
        if (up.meters == null || down.meters == null) return DraftFailed(result.reason);
        return DraftAskDirection(upMeters: up.meters!, downMeters: down.meters!);
      case Expansion(reason: ExpandReason.relocatedParallel):
        return DraftAskRelocation(result.options);
      case Expansion(saved: false):
        return DraftFailed(result.reason);
      default:
    }
    final lineId = state.lineId!;
    final route = _pickRoute(from, to);
    final closed = _network.routes[route]!.closed;
    // 상태에서 읽을 것은 DB를 다녀오기 전에 모두 읽는다. 노선 열기는 저장 중에도 받으므로 다녀온 뒤의 상태는 다른 노선일 수 있다
    final dateInput = state.dateInput;
    final laps = state.isLap ? state.laps : 1;
    final kmEstimated = state.kmEstimated;
    final fromAlighted = !_passes(from);
    final toAlighted = !_passes(to);
    final expected = _preview(result);
    // 계통을 넘는 구간은 역 이름을 읽으러 DB를 다녀온다. 읽기 전의 상태 읽기는 여기서(부르는 순간) 끝난다
    final legsRead = _isAcross(from, to)
        ? _acrossLegs(result)
        : Future.value([
            for (var lap = 0; lap < laps; lap++)
              RideLeg(
                seq: lap,
                lineId: LineId(_network.routes[route]!.lineId),
                routeId: RouteId(route),
                fromNode: NodeId(from.node),
                toNode: NodeId(to.node),
                // 닫힌 계통은 방향이 없으면 그 판의 짧은 쪽이다. 판이 바뀌어도 탄 쪽이 남아야 한다
                direction: chosen ?? (closed ? result.direction : null),
                resolveAsOf: asOf,
                resolveUnknown: resolveUnknown,
                // 기록에는 그날의 노선 이름을 남긴다 (DESIGN §8). 이관 구간 안만 탔으면 이어받은 노선이다
                lineLabel: ref.read(nameBookOnProvider(state.day)).lines[_labelLine(result)] ?? lineId,
                fromLabel: state.nameOf(from.node),
                toLabel: state.nameOf(to.node),
              ),
          ]);
    final legs = await legsRead;
    if (legs.isEmpty) return DraftFailed(result.reason);
    // 유효 범위가 비거나 고른 역에 그날 서지 않으면 기록하지 않는다
    final check = Ride.draft(legs: legs, dateInput: dateInput, fromAlighted: fromAlighted, toAlighted: toAlighted);
    if (RideInterpreter(_network).unridable(check)) return const DraftUnridable();
    return DraftReady(
      legs: legs,
      fromAlighted: fromAlighted,
      toAlighted: toAlighted,
      dateInput: dateInput,
      meters: (result.meters ?? 0) * laps,
      kmEstimated: kmEstimated,
      demoted: result.demoted,
      expected: expected,
    );
  }

  Future<SaveOutcome> _save({String? direction, String? asOf, required bool resolveUnknown}) async {
    final drafted = await _drafted(direction: direction, asOf: asOf, resolveUnknown: resolveUnknown);
    final DraftReady ready;
    switch (drafted) {
      case DraftReady():
        ready = drafted;
      case DraftAskDirection(:final upMeters, :final downMeters):
        return SaveAskDirection(upMeters: upMeters, downMeters: downMeters);
      case DraftAskRelocation(:final options):
        return SaveAskRelocation(options);
      case DraftUnridable():
        return const SaveUnridable();
      case DraftBusy():
        return const SaveBusy();
      case DraftFailed(:final reason):
        return SaveFailed(reason);
    }
    final session = ref.read(sessionProvider);
    final now = ref.read(nowProvider)();
    final ride = Ride(
      rideId: RideId(uuidV7(millis: now, randomBytes: secureRandomBytes())),
      datasetVersion: session.pack.edition,
      createdAt: now,
      updatedAt: now,
      deviceId: await ref.read(deviceIdProvider.future),
      dateInput: ready.dateInput,
      fromAlighted: ready.fromAlighted,
      toAlighted: ready.toAlighted,
      legs: ready.legs,
    );
    final change = await session.records.apply(Change(before: const [], after: [ride]));
    final expected = ready.expected;
    // 예정 기록은 완주율이 오르지 않는다: 「곧 탈 승차권」에 남은 날과 타면 새 구간만 싣는다 (DESIGN §5.5)
    final daysLeft = plannedDaysLeft(ready.dateInput, ref.read(todayProvider));
    return SaveDone(
      change,
      ticket: RideTicketData(
        lineName: ride.legs.first.lineLabel,
        fromName: ride.legs.first.fromLabel,
        toName: ride.legs.first.toLabel,
        // 기준일보다 이른 날짜는 설명 없이 날짜 모름이다 (DESIGN §4.6)
        dateInput: ready.demoted ? null : ready.dateInput,
        meters: ready.meters,
        kmEstimated: ready.kmEstimated,
        before: daysLeft == null ? expected?.before : null,
        after: daysLeft == null ? expected?.after : null,
        newMeters: expected?.newMeters ?? 0,
        allTime: daysLeft == null && (expected?.allTime ?? false),
        daysLeft: daysLeft,
      ),
    );
  }
}

/// 한 방향 운행·정차 때문에 화면이 알릴 것 (DESIGN §8 한 방향 운행·한 방향 정차).
final class OneWayNote {
  const OneWayNote.stop({
    required String this.node,
    required this.label,
    required this.down,
    required this.from,
    required this.to,
    this.alight = false,
    this.canReverse = true,
  })  : kind = OneWayKind.stop,
        meters = null;
  const OneWayNote.section({required this.down, required this.from, required this.to, this.canReverse = true})
      : kind = OneWayKind.section,
        alight = false,
        node = null,
        label = null,
        meters = null;
  const OneWayNote.around({required int this.meters, required this.down, required this.from, required this.to})
      : kind = OneWayKind.around,
        alight = false,
        canReverse = true,
        node = null,
        label = null;

  const OneWayNote._copy({
    required this.kind,
    required this.node,
    required this.label,
    required this.down,
    required this.alight,
    required this.canReverse,
    required this.meters,
    required this.from,
    required this.to,
  });

  /// `방향 바꾸기`가 없는 같은 알림. 맞바꾸기를 받지 않았을 때 쓴다: 고른 것이 이미 그 반대다.
  OneWayNote get withoutReverse => OneWayNote._copy(
        kind: kind,
        node: node,
        label: label,
        down: down,
        alight: alight,
        canReverse: false,
        meters: meters,
        from: from,
        to: to,
      );

  final OneWayKind kind;

  /// 한 방향 열차만 서는 역.
  final String? node;

  /// 상·하행 이름(`down`·`up`). 없으면 한 방향이라고만 적는다.
  final String? label;

  /// 탈 수 있는 방향이 목록 아래쪽인가.
  final bool down;

  /// 하차전용 역(仮降車場)을 출발역으로 골랐다.
  final bool alight;

  /// `방향 바꾸기`로 풀 수 있는가. 하차전용 역을 첫 탭으로 고른 때와, 출발역을 다른 계통에서 넘겨받아 이 계통에 줄이 없을 때는 아니다.
  final bool canReverse;

  /// 순환에서 돌아가는 길로 센 거리.
  final int? meters;

  /// 사용자가 고른 출발과 도착. `방향 바꾸기`가 뒤집는다.
  final StopPick from;
  final StopPick to;
}

enum OneWayKind {
  /// 한 방향 열차만 서는 역을 반대 방향으로 골랐다. 받지 않는다.
  stop,

  /// 한 방향으로만 다니는 구간을 거꾸로 골랐다. 받지 않는다.
  section,

  /// 한 방향으로만 도는 순환에서 거꾸로 골라 돌아가는 길로 받았다.
  around,
}

/// 그날([day]) 서지 않고 그 뒤에 여는 역의 노드 → 여는 날. 아직 열지 않은 역([StopState.beforeOpen])은 연 날,
/// 정차 공백에 든 역(폐역 모양에 다시 서는 해)은 다시 서는 날이다. 이 역들은 여는 날의 이름으로 적는다.
/// 접힌 줄의 행([rows]에 함께 있다)도 같다. 같은 역이 그날 다른 행으로도 있으면 그날 이름을 그대로 쓰므로 넣지 않는다.
/// 한 역이 여는 날이 다른 두 행이면 이른 날이다 (10-2회차 C2)
Map<String, String> openingDays(Iterable<SelectorRow> rows, String day) {
  final out = <String, String>{};
  final dated = <String>{};
  for (final row in rows) {
    final open = switch (row.state) {
      StopState.beforeOpen => row.openDate,
      StopState.closed => row.reopenDate,
      _ => null,
    };
    if (open != null && open.compareTo(day) > 0) {
      if (out[row.node] case final seen? when seen.compareTo(open) <= 0) continue;
      out[row.node] = open;
    } else {
      dated.add(row.node);
    }
  }
  out.removeWhere((node, _) => dated.contains(node));
  return out;
}
