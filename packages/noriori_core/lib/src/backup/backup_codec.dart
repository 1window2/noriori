import 'dart:convert';

import '../date/date_rules.dart';
import '../ids.dart';
import '../network/rail_tone.dart';
import '../records/leg_rules.dart';
import '../records/record.dart';
import '../records/retention.dart';
import 'backup_envelope.dart';

/// 백업에 들어가는 원본. 캐시는 다시 만들 수 있으므로 넣지 않는다.
final class BackupContents {
  const BackupContents({
    required this.trips,
    required this.rides,
    required this.visits,
    this.settings = const {},
    this.changeNotes = const [],
  });

  final List<Trip> trips;
  final List<Ride> rides;
  final List<Visit> visits;
  final List<ChangeNote> changeNotes;

  /// 표시와 테마 설정. 기기에 묶인 값은 빠져 있다.
  final Map<String, String> settings;

  Iterable<UserRecord> get all sync* {
    yield* trips;
    yield* rides;
    yield* visits;
    yield* changeNotes;
  }

  /// 행별 `updated_at`. 회전 판단은 이 값만 있으면 된다.
  Map<String, int> get stamps => {for (final row in all) row.id: row.updatedAt};

  int get rowCount => trips.length + rides.length + visits.length + changeNotes.length;

  /// 살아 있는 탑승 기록 수. 복원 목록이 「기록 n건」으로 보여 준다. 삭제한 기록과 여정·방문은 세지 않는다.
  /// 머리말에는 건수가 없어 옛 파일도 내용에서 센다
  int get rideCount => rides.where((ride) => !ride.isDeleted).length;

  /// 같은 원본인가. 행 순서는 보지 않는다. 바뀐 것이 없으면 자동 백업을 쓰지 않는 근거다.
  bool sameAs(BackupContents other) => _canonical == other._canonical;

  String get _canonical {
    List<Map<String, Object?>> sorted(Iterable<Map<String, Object?>> rows) =>
        rows.toList()..sort((a, b) => (a['id']! as String).compareTo(b['id']! as String));
    return jsonEncode([
      sorted(trips.map(_tripToJson)),
      sorted(rides.map(_rideToJson)),
      sorted(visits.map(_visitToJson)),
      sorted(changeNotes.map(_noteToJson)),
      [for (final key in settings.keys.toList()..sort()) [key, settings[key]]],
    ]);
  }
}

/// 옛 백업의 표를 한 버전 올린다. `from`에서 `from + 1`로 간다.
typedef BackupStep = Map<String, Object?> Function(Map<String, Object?> tables);

/// 스키마를 올릴 때 마이그레이션과 함께 추가한다. 나간 파일은 고칠 수 없다.
const Map<int, BackupStep> backupSteps = {
  1: _withoutPhoto,
  2: _withVisitTone,
  3: _withJourney,
  4: _withShownLineCache,
  5: _withShownService,
  6: _withNamedTrain,
};

/// 6 → 7. 기록에 애칭 열차 칸(`named_train_id`)이 생겼다. 옛 파일의 기록마다 null(고르지 않음)을 넣는다.
Map<String, Object?> _withNamedTrain(Map<String, Object?> tables) {
  final rides = tables['ride'];
  if (rides is! List<Object?>) return tables;
  return {
    ...tables,
    'ride': [
      for (final ride in rides)
        if (ride is Map<String, Object?>) {...ride, 'named_train_id': null} else ride,
    ],
  };
}

/// 5 → 6. 기록 구간에 표시용 운행 계통 칸(`shown_service_id`)이 생겼다. 옛 파일의 구간마다 null(고르지 않음)을 넣는다.
Map<String, Object?> _withShownService(Map<String, Object?> tables) {
  final rides = tables['ride'];
  if (rides is! List<Object?>) return tables;
  return {
    ...tables,
    'ride': [
      for (final ride in rides)
        if (ride is Map<String, Object?> && ride['legs'] is List<Object?>)
          {
            ...ride,
            'legs': [
              for (final leg in ride['legs']! as List<Object?>)
                if (leg is Map<String, Object?>) {...leg, 'shown_service_id': null} else leg,
            ],
          }
        else
          ride,
    ],
  };
}

/// 4 → 5. 해석 캐시에 화면 노선 칸이 생겼다. 백업에는 캐시가 없어 파일의 꼴은 그대로다.
Map<String, Object?> _withShownLineCache(Map<String, Object?> tables) => tables;

/// 1 → 2. 쓰지 않던 `photo` 표를 뺀다. 외래 키는 파일의 꼴을 바꾸지 않는다: 구간은 기록 안에 들어 있고,
/// 없는 여정을 가리키는 기록은 저장이 지금 DB를 보고 묶음을 푼다(파일만 보고는 알 수 없다).
Map<String, Object?> _withoutPhoto(Map<String, Object?> tables) => {...tables}..remove('photo');

/// 2 → 3. 방문에 `tone`(갈래) 칸이 생겼다. 옛 파일의 방문에는 이 칸이 없고, 읽을 때 null(역 전체 방문)이다.
/// 표의 꼴은 그대로라 바꿀 것이 없다.
Map<String, Object?> _withVisitTone(Map<String, Object?> tables) => tables;

/// 3 → 4. 기록에 한 번에 기록 묶음 칸 2개(`journey_id`·`journey_seq`)가 생겼다. 옛 파일의 기록마다 null을 넣는다.
/// 묶음은 병합 뒤 옛 기록 채움이 다시 찾는다 (`planJourneyFill`).
Map<String, Object?> _withJourney(Map<String, Object?> tables) {
  final rides = tables['ride'];
  if (rides is! List<Object?>) return tables;
  return {
    ...tables,
    'ride': [
      for (final ride in rides)
        if (ride is Map<String, Object?>) {...ride, 'journey_id': null, 'journey_seq': null} else ride,
    ],
  };
}

/// 백업 파일 하나. 형식은 첫 공개 뒤에 고칠 수 없으므로 열 이름을 DB 열과 같게 둔다.
final class BackupFile {
  const BackupFile({required this.header, required this.contents});

  final BackupHeader header;
  final BackupContents contents;

  String encode() => jsonEncode({
        ...header.toJson(),
        'tables': {
          'trip': contents.trips.map(_tripToJson).toList(),
          'ride': contents.rides.map(_rideToJson).toList(),
          'visit': contents.visits.map(_visitToJson).toList(),
          'setting': [
            for (final MapEntry(:key, :value) in contents.settings.entries) {'key': key, 'value': value},
          ],
          'change_report': contents.changeNotes.map(_noteToJson).toList(),
        },
      });

  /// 머리말만 읽는다. 앱보다 새 파일은 내용을 해석하지 않는다.
  static BackupHeader decodeHeader(String text) =>
      BackupHeader.fromJson(_object(text));

  /// noriori 백업이 아니거나 잘린 파일이면 [FormatException].
  ///
  /// [upgradeTo]를 주면 옛 파일을 그 버전까지 올린다. 앱의 마이그레이션 순서와 같다.
  factory BackupFile.decode(
    String text, {
    int? upgradeTo,
    Map<int, BackupStep> steps = backupSteps,
  }) {
    final json = _object(text);
    final header = BackupHeader.fromJson(json);
    if (header.format > BackupHeader.currentFormat) {
      throw FormatException('앱보다 새 형식이다: ${header.format}');
    }
    var tables = json['tables'];
    if (tables is! Map<String, Object?>) {
      throw const FormatException('백업에 표가 없다');
    }
    for (var version = header.userVersion; version < (upgradeTo ?? 0); version++) {
      final step = steps[version];
      if (step == null) throw FormatException('$version에서 올리는 단계가 없다');
      tables = step(tables as Map<String, Object?>);
    }
    try {
      return BackupFile(
        header: header,
        contents: BackupContents(
          trips: _rows(tables as Map<String, Object?>, 'trip', _tripFromJson),
          rides: _rows(tables, 'ride', _rideFromJson),
          visits: _rows(tables, 'visit', _visitFromJson),
          changeNotes: tables.containsKey('change_report') ? _rows(tables, 'change_report', _noteFromJson) : const [],
          settings: {
            // 설정을 넣기 전의 파일에는 이 표가 없다
            if (tables.containsKey('setting'))
              for (final row in _rows(tables, 'setting', (json) => json))
                row['key']! as String: row['value']! as String,
          },
        ),
      );
    } on TypeError catch (e) {
      throw FormatException('백업의 행을 읽을 수 없다: $e');
    }
  }

  /// 표마다, 행마다 따로 읽는다. 백업을 읽을 때와 같은 검사(형식·필수 칸)에 걸린 행만 버린다.
  /// 격리한 `user.sqlite`에서 기록을 살릴 때 쓴다. [tables]의 꼴은 백업 파일의 `tables`와 같다.
  static ({BackupContents contents, int dropped}) decodeRows(Map<String, List<Map<String, Object?>>> tables) {
    var dropped = 0;
    List<T> rows<T>(String name, T Function(Map<String, Object?>) read) {
      final out = <T>[];
      for (final row in tables[name] ?? const <Map<String, Object?>>[]) {
        try {
          out.add(read(row));
        } on TypeError {
          dropped++;
        } on FormatException {
          dropped++;
        }
      }
      return out;
    }

    final contents = BackupContents(
      trips: rows('trip', _tripFromJson),
      rides: rows('ride', _rideFromJson),
      visits: rows('visit', _visitFromJson),
      changeNotes: rows('change_report', _noteFromJson),
      settings: Map.fromEntries(rows('setting', (json) => MapEntry(json['key']! as String, json['value']! as String))),
    );
    return (contents: contents, dropped: dropped);
  }

  static Map<String, Object?> _object(String text) {
    final Object? value = jsonDecode(text);
    if (value is! Map<String, Object?>) {
      throw const FormatException('백업이 객체가 아니다');
    }
    return value;
  }

  static List<T> _rows<T>(
    Map<String, Object?> tables,
    String name,
    T Function(Map<String, Object?>) read,
  ) =>
      [
        for (final row in tables[name]! as List<Object?>)
          read(row! as Map<String, Object?>),
      ];
}

/// 백업 폴더에 다른 앱의 파일이 섞일 수 있다. 그런 파일은 읽지 못한 백업이 아니라 없는 파일이다.
///
/// 우리 이름이면 깨졌어도 우리 파일이다. 이름을 바꾼 사본은 머리말로 알아본다.
bool isOurBackup(String name, String? text) {
  if (name.startsWith(BackupHeader.namePrefix)) return true;
  if (text == null) return false;
  try {
    final Object? value = jsonDecode(text);
    return value is Map<String, Object?> && value['kind'] == BackupHeader.formatName;
  } on FormatException {
    return false;
  }
}

/// 내용이 같은 행인가. `updated_at`만 다른 행은 같은 행이다. 병합 미리보기가 「바뀜」을 가린다.
bool sameRecordContent(UserRecord a, UserRecord b) {
  String text(UserRecord row) => jsonEncode(
        switch (row) {
          Ride() => _rideToJson(row),
          Visit() => _visitToJson(row),
          Trip() => _tripToJson(row),
          ChangeNote() => _noteToJson(row),
        }
          ..remove('updated_at'),
      );
  return a.runtimeType == b.runtimeType && text(a) == text(b);
}

Map<String, Object?> _meta(UserRecord row) => {
      'id': row.id,
      'created_at': row.createdAt,
      'updated_at': row.updatedAt,
      'deleted_at': row.deletedAt,
      'device_id': row.deviceId,
    };

Map<String, Object?> _noteToJson(ChangeNote note) => {
      ..._meta(note),
      'edition': note.edition,
      'body': note.body,
    };

ChangeNote _noteFromJson(Map<String, Object?> json) => ChangeNote(
      noteId: _key(json, 'id'),
      edition: json['edition']! as String,
      body: json['body']! as String,
      createdAt: _stamp(json, 'created_at')!,
      updatedAt: _stamp(json, 'updated_at')!,
      deletedAt: _stamp(json, 'deleted_at', optional: true),
      deviceId: json['device_id']! as String,
    );

Map<String, Object?> _tripToJson(Trip trip) => {
      ..._meta(trip),
      'title': trip.title,
      'note': trip.note,
    };

Trip _tripFromJson(Map<String, Object?> json) => Trip(
      tripId: TripId(_key(json, 'id')),
      title: json['title']! as String,
      note: json['note'] as String?,
      createdAt: _stamp(json, 'created_at')!,
      updatedAt: _stamp(json, 'updated_at')!,
      deletedAt: _stamp(json, 'deleted_at', optional: true),
      deviceId: json['device_id']! as String,
    );

Map<String, Object?> _legToJson(RideLeg leg) => {
      'seq': leg.seq,
      'line_id': leg.lineId,
      'route_id': leg.routeId,
      'from_node': leg.fromNode,
      'to_node': leg.toNode,
      'direction': leg.direction,
      'resolve_as_of': leg.resolveAsOf,
      'resolve_unknown': leg.resolveUnknown,
      'line_label': leg.lineLabel,
      'from_label': leg.fromLabel,
      'to_label': leg.toLabel,
      'shown_service_id': leg.shownServiceId,
    };

RideLeg _legFromJson(Map<String, Object?> json, {required String where}) {
  final seq = json['seq']! as int;
  final direction = json['direction'] as String?;
  final asOf = checkLegCells(seq: seq, direction: direction, resolveAsOf: json['resolve_as_of'] as String?, where: where);
  return RideLeg(
    seq: seq,
    lineId: LineId(json['line_id']! as String),
    routeId: RouteId(json['route_id']! as String),
    fromNode: NodeId(json['from_node']! as String),
    toNode: NodeId(json['to_node']! as String),
    direction: direction,
    resolveAsOf: asOf,
    resolveUnknown: json['resolve_unknown']! as bool,
    lineLabel: json['line_label']! as String,
    fromLabel: json['from_label']! as String,
    toLabel: json['to_label']! as String,
    shownServiceId: json['shown_service_id'] as String?,
  );
}

Map<String, Object?> _rideToJson(Ride ride) => {
      ..._meta(ride),
      'trip_id': ride.tripId,
      'date_input': ride.dateInput,
      'times': ride.times,
      'train_name': ride.trainName,
      'car_no': ride.carNo,
      'note': ride.note,
      'service_id': ride.serviceId,
      'transfer_nodes': ride.transferNodes,
      'from_alighted': ride.fromAlighted,
      'to_alighted': ride.toAlighted,
      'dataset_version': ride.datasetVersion,
      'import_source': ride.importSource,
      'import_raw': ride.importRaw,
      'journey_id': ride.journeyId,
      'journey_seq': ride.journeySeq,
      'named_train_id': ride.namedTrainId,
      'legs': ride.legs.map(_legToJson).toList(),
    };

Ride _rideFromJson(Map<String, Object?> json) => Ride(
      rideId: RideId(_key(json, 'id')),
      createdAt: _stamp(json, 'created_at')!,
      updatedAt: _stamp(json, 'updated_at')!,
      deletedAt: _stamp(json, 'deleted_at', optional: true),
      deviceId: json['device_id']! as String,
      tripId: _map(json['trip_id'], TripId.new),
      dateInput: fileDate(json['date_input'] as String?),
      times: json['times'] as String?,
      trainName: json['train_name'] as String?,
      carNo: json['car_no'] as String?,
      note: json['note'] as String?,
      serviceId: _map(json['service_id'], ServiceId.new),
      transferNodes: [
        for (final node in json['transfer_nodes']! as List<Object?>)
          NodeId(node! as String),
      ],
      fromAlighted: json['from_alighted']! as bool,
      toAlighted: json['to_alighted']! as bool,
      datasetVersion: json['dataset_version']! as String,
      importSource: json['import_source'] as String?,
      importRaw: json['import_raw'] as String?,
      journeyId: _map(json['journey_id'], RideId.new),
      journeySeq: json['journey_seq'] as int?,
      namedTrainId: _map(json['named_train_id'], NamedTrainId.new),
      legs: _legs(json),
    );

/// 살아 있는 기록에 구간이 없으면 파일이 잘못된 것이다. 앱은 그런 기록을 만들지 않는다.
/// 삭제 표시 행은 구간이 비어도 된다: 삭제 뒤 [restoreDays]일이 지나면 내용을 비운다 (형식 2).
List<RideLeg> _legs(Map<String, Object?> json) {
  final where = '${json['id']}';
  final legs = [
    for (final leg in json['legs']! as List<Object?>) _legFromJson(leg! as Map<String, Object?>, where: where),
  ];
  if (legs.isEmpty && json['deleted_at'] == null) throw FormatException('구간이 없는 기록이다: $where');
  return checkedLegs(legs, where: where);
}

Map<String, Object?> _visitToJson(Visit visit) => {
      ..._meta(visit),
      'node_id': visit.nodeId,
      'node_label': visit.nodeLabel,
      'node_explicit': visit.nodeExplicit,
      'date_input': visit.dateInput,
      'note': visit.note,
      'tone': visit.tone?.code,
    };

Visit _visitFromJson(Map<String, Object?> json) => Visit(
      visitId: VisitId(_key(json, 'id')),
      // 삭제 표시 행은 내용을 비워 역도 비어 있다
      nodeId: NodeId(json['deleted_at'] == null ? _key(json, 'node_id') : json['node_id']! as String),
      nodeLabel: json['node_label']! as String,
      nodeExplicit: json['node_explicit']! as bool,
      createdAt: _stamp(json, 'created_at')!,
      updatedAt: _stamp(json, 'updated_at')!,
      deletedAt: _stamp(json, 'deleted_at', optional: true),
      deviceId: json['device_id']! as String,
      dateInput: fileDate(json['date_input'] as String?),
      note: json['note'] as String?,
      tone: _tone(json['tone']),
    );

/// 방문의 갈래. 칸이 없는 옛 파일은 null이다. 모르는 값은 행을 버리지 않고 역 전체 방문으로 읽는다.
RailTone? _tone(Object? value) => value is String ? RailTone.parse(value) : null;

/// 시각 도장의 상한(9999-12-31, 밀리초). 병합은 도장이 큰 쪽이 이기고 수정은 도장에 1을 더한다.
/// 음수나 터무니없이 큰 값이 든 파일은 우리 앱이 쓴 것이 아니다(보안 점검 2026-12-03)
const maxRecordStamp = 253402300799999;

/// 비면 안 되는 ID 칸. 빈 ID는 다른 행과 겹치거나 어느 역인지 알 수 없다.
String _key(Map<String, Object?> json, String key) {
  final value = json[key]! as String;
  if (value.isEmpty) throw FormatException('$key가 비었다: ${json['id']}');
  return value;
}

int? _stamp(Map<String, Object?> json, String key, {bool optional = false}) {
  final value = json[key];
  if (value == null && optional) return null;
  final stamp = value! as int;
  if (stamp < 0 || stamp > maxRecordStamp) throw FormatException('시각이 범위 밖이다: ${json['id']} $key');
  return stamp;
}

T? _map<T>(Object? value, T Function(String) wrap) =>
    value == null ? null : wrap(value as String);
