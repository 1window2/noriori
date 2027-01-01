import 'dart:convert';

import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

const header = BackupHeader(userVersion: 1, edition: '2026-11-02', appBuild: 3, exportedAt: 9);

const fullRide = Ride(
  rideId: RideId('r'),
  datasetVersion: '2026-11-02',
  createdAt: 1,
  updatedAt: 2,
  deletedAt: 3,
  deviceId: 'd',
  tripId: TripId('t'),
  dateInput: '1985-XX-XX',
  times: '10:00',
  trainName: 'はやぶさ3号',
  carNo: '12',
  note: '메모',
  serviceId: ServiceId('s'),
  transferNodes: [NodeId('n_b')],
  fromAlighted: false,
  toAlighted: false,
  importSource: 'csv',
  importRaw: '원문',
  journeyId: RideId('r0'),
  journeySeq: 2,
  legs: [
    RideLeg(
      seq: 0,
      lineId: LineId('l'),
      routeId: RouteId('r'),
      fromNode: NodeId('n_a'),
      toNode: NodeId('n_a'),
      direction: 'seq_up',
      resolveAsOf: '1985-01-01',
      resolveUnknown: true,
      lineLabel: '線',
      fromLabel: 'A',
      toLabel: 'A',
    ),
  ],
);

void main() {
  test('복원 목록의 건수는 살아 있는 탑승 기록만 센다', () {
    Ride ride(String id, {int? deletedAt}) => Ride(
          rideId: RideId(id),
          createdAt: 1,
          updatedAt: 2,
          deletedAt: deletedAt,
          deviceId: 'd',
          datasetVersion: 'e',
          legs: fullRide.legs,
        );
    final contents = BackupContents(
      trips: const [Trip(tripId: TripId('t'), title: '여정', createdAt: 1, updatedAt: 2, deviceId: 'd')],
      rides: [ride('a'), ride('b'), ride('c', deletedAt: 9)],
      visits: const [
        Visit(visitId: VisitId('v'), nodeId: NodeId('n_a'), nodeLabel: 'A', nodeExplicit: false, createdAt: 1, updatedAt: 2, deviceId: 'd'),
      ],
    );
    expect((contents.rideCount, contents.rowCount), (2, 5));
    // 파일에는 건수를 적지 않는다. 옛 파일도 읽은 내용에서 센다
    expect(BackupFile.decode(BackupFile(header: header, contents: contents).encode()).contents.rideCount, 2);
  });

  test('기록의 모든 열이 왕복한다', () {
    const file = BackupFile(
      header: header,
      contents: BackupContents(
        trips: [
          Trip(tripId: TripId('t'), title: '여정', note: 'n', createdAt: 1, updatedAt: 2, deviceId: 'd'),
        ],
        rides: [fullRide],
        visits: [
          Visit(
            visitId: VisitId('v'),
            nodeId: NodeId('n_a'),
            nodeLabel: 'A',
            nodeExplicit: false,
            createdAt: 1,
            updatedAt: 2,
            deviceId: 'd',
            dateInput: '2020-01-01',
            note: 'v',
            tone: RailTone.other,
          ),
        ],
      ),
    );
    final back = BackupFile.decode(file.encode());
    expect(back.contents.visits.single.tone, RailTone.other);
    expect(back.encode(), file.encode());
    expect(back.contents.rowCount, 3);
    expect(back.contents.stamps, {(RecordKind.trip, 't'): 2, (RecordKind.ride, 'r'): 2, (RecordKind.visit, 'v'): 2});
    final ride = back.contents.rides.single;
    expect(ride.deletedAt, 3);
    expect(ride.legs.single.direction, 'seq_up');
    expect(ride.legs.single.resolveUnknown, isTrue);
    expect(ride.transferNodes, [const NodeId('n_b')]);
    expect([ride.journeyId, ride.journeySeq], [const RideId('r0'), 2]);
  });

  test('표가 다르면 ID가 같아도 도장이 서로 덮지 않는다', () {
    const contents = BackupContents(
      trips: [Trip(tripId: TripId('x'), title: '여정', createdAt: 1, updatedAt: 9, deviceId: 'd')],
      rides: [],
      visits: [Visit(visitId: VisitId('x'), nodeId: NodeId('n_a'), nodeLabel: 'A', nodeExplicit: false, createdAt: 1, updatedAt: 2, deviceId: 'd')],
    );
    expect(contents.stamps, {(RecordKind.trip, 'x'): 9, (RecordKind.visit, 'x'): 2});
    // 여정의 도장이 방문의 도장을 덮으면 더 새로운 방문이 든 백업을 「무변경」으로 보고 회전이 지운다
    const newer = Visit(visitId: VisitId('x'), nodeId: NodeId('n_b'), nodeLabel: 'B', nodeExplicit: false, createdAt: 1, updatedAt: 5, deviceId: 'd');
    expect(mergeChangesNothing(incoming: [newer], localStamps: contents.stamps, now: 100), isFalse);
  });

  test('잘린 파일은 거부한다', () {
    final text = const BackupFile(
      header: header,
      contents: BackupContents(trips: [], rides: [fullRide], visits: []),
    ).encode();
    expect(() => BackupFile.decode(text.substring(0, text.length - 20)), throwsFormatException);
  });

  test('내용을 비운 삭제 표시는 구간이 없어도 왕복한다', () {
    const file = BackupFile(
      header: header,
      contents: BackupContents(
        trips: [Trip(tripId: TripId('t'), title: '', createdAt: 1, updatedAt: 2, deletedAt: 3, deviceId: 'd')],
        rides: [
          Ride(
            rideId: RideId('r'),
            legs: [],
            datasetVersion: '',
            createdAt: 1,
            updatedAt: 2,
            deletedAt: 3,
            deviceId: 'd',
            fromAlighted: false,
            toAlighted: false,
          ),
        ],
        visits: [
          Visit(visitId: VisitId('v'), nodeId: NodeId(''), nodeLabel: '', nodeExplicit: false, createdAt: 1, updatedAt: 2, deletedAt: 3, deviceId: 'd'),
        ],
      ),
    );
    final back = BackupFile.decode(file.encode());
    expect(back.header.format, 2);
    expect(back.contents.sameAs(file.contents), isTrue);
    expect(back.contents.rides.single.legs, isEmpty);
    expect(back.contents.rides.single.deletedAt, 3);
  });

  test('살아 있는 기록에 구간이 없으면 거부한다', () {
    final text = const BackupFile(
      header: header,
      contents: BackupContents(
        trips: [],
        rides: [Ride(rideId: RideId('r'), legs: [], datasetVersion: 'e', createdAt: 1, updatedAt: 2, deviceId: 'd')],
        visits: [],
      ),
    ).encode();
    expect(() => BackupFile.decode(text), throwsFormatException);
  });

  test('형식 1 파일은 그대로 읽는다', () {
    final text = const BackupFile(
      header: BackupHeader(userVersion: 1, edition: 'e', appBuild: 1, exportedAt: 1, format: 1),
      contents: BackupContents(trips: [], rides: [fullRide], visits: []),
    ).encode();
    expect(jsonDecode(text), containsPair('format', 1));
    expect(BackupFile.decode(text).contents.rides.single.legs, hasLength(1));
    expect(restorePath(header: BackupFile.decodeHeader(text), appVersion: 1), RestorePath.direct);
  });

  test('다른 JSON은 거부한다', () {
    expect(() => BackupFile.decode('[]'), throwsFormatException);
    expect(() => BackupFile.decode('{"kind":"other"}'), throwsFormatException);
  });

  test('행이 어긋난 파일은 거부한다', () {
    final text = '{"kind":"${BackupHeader.formatName}","format":1,"user_version":1,'
        '"edition":"e","app_build":1,"exported_at":1,'
        '"tables":{"trip":[{"id":1}],"ride":[],"visit":[]}}';
    expect(() => BackupFile.decode(text), throwsFormatException);
  });

  test('행 순서가 달라도 같은 내용이고 값이 다르면 다른 내용이다', () {
    const a = Trip(tripId: TripId('a'), title: 'x', createdAt: 1, updatedAt: 2, deviceId: 'd');
    const b = Trip(tripId: TripId('b'), title: 'y', createdAt: 1, updatedAt: 2, deviceId: 'd');
    const c = Trip(tripId: TripId('b'), title: 'z', createdAt: 1, updatedAt: 2, deviceId: 'd');
    BackupContents of(List<Trip> trips) =>
        BackupContents(trips: trips, rides: const [], visits: const []);
    expect(of(const [a, b]).sameAs(of(const [b, a])), isTrue);
    expect(of(const [a, b]).sameAs(of(const [a, c])), isFalse);
  });

  test('앱보다 새 파일은 머리말만 읽을 수 있다', () {
    const text = '{"kind":"${BackupHeader.formatName}","format":9,"user_version":9,'
        '"edition":"e","app_build":1,"exported_at":1,"tables":{"new":[]}}';
    expect(BackupFile.decodeHeader(text).userVersion, 9);
  });

  group('다른 앱의 파일', () {
    test('우리 이름은 깨졌어도 우리 파일이다', () {
      expect(isOurBackup('noriori-1.json', null), isTrue);
      expect(isOurBackup('noriori-1.json', '{잘림'), isTrue);
    });

    test('이름을 바꾼 사본은 머리말로 알아본다', () {
      final text = const BackupFile(
        header: header,
        contents: BackupContents(trips: [], rides: [], visits: []),
      ).encode();
      expect(isOurBackup('내 백업.json', text), isTrue);
    });

    test('다른 이름의 다른 파일은 우리 파일이 아니다', () {
      expect(isOurBackup('settings.json', '{"theme":"dark"}'), isFalse);
      expect(isOurBackup('report.json', '[1,2]'), isFalse);
      expect(isOurBackup('broken.json', '{'), isFalse);
      expect(isOurBackup('cloud.json', null), isFalse);
    });
  });

  test('앱보다 새 형식은 표를 해석하지 않는다', () {
    final text = const BackupFile(
      header: BackupHeader(
        userVersion: 1,
        edition: 'e',
        appBuild: 1,
        exportedAt: 1,
        format: BackupHeader.currentFormat + 1,
      ),
      contents: BackupContents(trips: [], rides: [], visits: []),
    ).encode();
    expect(() => BackupFile.decode(text), throwsFormatException);
  });

  test('스키마 1의 파일은 올림 단계에서 photo 표를 떼고, 지금 쓰는 파일에는 그 표가 없다', () {
    final text = const BackupFile(
      header: BackupHeader(userVersion: 1, edition: 'e', appBuild: 1, exportedAt: 1),
      contents: BackupContents(
        trips: [Trip(tripId: TripId('t'), title: 'x', createdAt: 1, updatedAt: 2, deviceId: 'd')],
        rides: [],
        visits: [],
      ),
    ).encode();
    final written = jsonDecode(text) as Map<String, Object?>;
    expect((written['tables']! as Map<String, Object?>).keys, isNot(contains('photo')));
    // 스키마 1의 앱은 빈 photo 표를 함께 썼다
    (written['tables']! as Map<String, Object?>)['photo'] = const <Object>[];
    final old = jsonEncode(written);
    Map<String, Object?>? seen;
    final back = BackupFile.decode(
      old,
      upgradeTo: 3,
      steps: {
        ...backupSteps,
        2: (tables) {
          seen = tables;
          return tables;
        },
      },
    );
    expect(seen!.keys, isNot(contains('photo')), reason: '1 → 2 단계가 뗀다');
    expect(back.contents.trips.single.id, 't');
    expect(BackupFile.decode(old, upgradeTo: 2).contents.trips.single.title, 'x');
    expect(() => BackupFile.decode(old, upgradeTo: 2, steps: const {}), throwsFormatException);
  });

  test('방문의 갈래(tone)는 왕복하고, 칸이 없는 옛 파일과 모르는 값은 역 전체 방문(null)이다', () {
    Visit visit(RailTone? tone) => Visit(
          visitId: VisitId('v${tone?.code ?? ''}'),
          nodeId: const NodeId('n_a'),
          nodeLabel: 'A',
          nodeExplicit: true,
          createdAt: 1,
          updatedAt: 2,
          deviceId: 'd',
          tone: tone,
        );
    final text = BackupFile(
      header: const BackupHeader(userVersion: 2, edition: 'e', appBuild: 1, exportedAt: 1),
      contents: BackupContents(trips: const [], rides: const [], visits: [visit(null), visit(RailTone.jr), visit(RailTone.other)]),
    ).encode();
    final written = jsonDecode(text) as Map<String, Object?>;
    final rows = (written['tables']! as Map<String, Object?>)['visit']! as List<Object?>;
    expect([for (final row in rows) (row! as Map<String, Object?>)['tone']], [null, 'jr', 'other']);
    expect([for (final v in BackupFile.decode(text, upgradeTo: 3).contents.visits) v.tone], [null, RailTone.jr, RailTone.other]);
    // 스키마 2의 앱이 쓴 파일에는 tone 칸이 없다
    for (final row in rows) {
      (row! as Map<String, Object?>).remove('tone');
    }
    (rows[1]! as Map<String, Object?>)['tone'] = 'unknown';
    final old = BackupFile.decode(jsonEncode(written), upgradeTo: 3);
    expect([for (final v in old.contents.visits) v.tone], [null, null, null]);
    expect(old.contents.visits.length, 3);
  });

  test('스키마 3의 파일은 올림 단계 3이 기록마다 묶음 칸(null)을 넣고, 지금 파일은 묶음을 왕복한다', () {
    const bound = Ride(
      rideId: RideId('b'),
      datasetVersion: 'e',
      createdAt: 1,
      updatedAt: 2,
      deviceId: 'd',
      journeyId: RideId('a'),
      journeySeq: 1,
      legs: [
        RideLeg(
          seq: 0,
          lineId: LineId('l'),
          routeId: RouteId('r'),
          fromNode: NodeId('n_a'),
          toNode: NodeId('n_b'),
          lineLabel: '線',
          fromLabel: 'A',
          toLabel: 'B',
        ),
      ],
    );
    expect(backupSteps.keys, [1, 2, 3, 4, 5, 6]);
    final text = const BackupFile(
      header: BackupHeader(userVersion: 4, edition: 'e', appBuild: 1, exportedAt: 1),
      contents: BackupContents(trips: [], rides: [bound], visits: []),
    ).encode();
    final now = BackupFile.decode(text, upgradeTo: 4).contents.rides.single;
    expect([now.journeyId, now.journeySeq], [const RideId('a'), 1]);

    // 스키마 3의 앱(1.0.4)이 쓴 파일에는 두 칸이 없다
    final written = jsonDecode(text) as Map<String, Object?>;
    written['user_version'] = 3;
    final rows = (written['tables']! as Map<String, Object?>)['ride']! as List<Object?>;
    for (final row in rows) {
      (row! as Map<String, Object?>)
        ..remove('journey_id')
        ..remove('journey_seq');
    }
    Map<String, Object?>? upgraded;
    final old = BackupFile.decode(
      jsonEncode(written),
      upgradeTo: 4,
      steps: {
        ...backupSteps,
        3: (tables) => upgraded = backupSteps[3]!(tables),
      },
    );
    final ride = (upgraded!['ride']! as List<Object?>).single! as Map<String, Object?>;
    expect(ride.containsKey('journey_id') && ride.containsKey('journey_seq'), isTrue);
    expect([ride['journey_id'], ride['journey_seq']], [null, null]);
    final back = old.contents.rides.single;
    expect([back.journeyId, back.journeySeq, back.legs.single.toLabel], [null, null, 'B']);
    // 한 단계 모자라면 읽지 못한다
    expect(() => BackupFile.decode(jsonEncode(written), upgradeTo: 4, steps: {1: backupSteps[1]!, 2: backupSteps[2]!}),
        throwsFormatException);
  });

  test('스키마 5의 파일은 올림 단계 5가 구간마다 표시용 계통 칸(null)을 넣고, 지금 파일은 그 칸을 왕복한다', () {
    RideLeg leg(int seq, String? service) => RideLeg(
          seq: seq,
          lineId: const LineId('l'),
          routeId: const RouteId('r'),
          fromNode: NodeId('n_$seq'),
          toNode: NodeId('n_${seq + 1}'),
          lineLabel: '線',
          fromLabel: 'A',
          toLabel: 'B',
          shownServiceId: service,
        );
    final ride = Ride(
      rideId: const RideId('s'),
      datasetVersion: 'e',
      createdAt: 1,
      updatedAt: 2,
      deviceId: 'd',
      legs: [leg(0, 's_keihin_tohoku'), leg(1, null)],
    );
    final text = BackupFile(
      header: const BackupHeader(userVersion: 6, edition: 'e', appBuild: 1, exportedAt: 1),
      contents: BackupContents(trips: const [], rides: [ride], visits: const []),
    ).encode();
    final now = BackupFile.decode(text, upgradeTo: 6).contents.rides.single;
    expect([for (final l in now.legs) l.shownServiceId], ['s_keihin_tohoku', null]);
    // 표시용 계통만 다른 기록은 내용이 다르다(병합 미리보기 「바뀜」)
    expect(sameRecordContent(ride, now), isTrue);
    final other = Ride(
      rideId: const RideId('s'),
      datasetVersion: 'e',
      createdAt: 1,
      updatedAt: 3,
      deviceId: 'd',
      legs: [leg(0, null), leg(1, null)],
    );
    expect(sameRecordContent(ride, other), isFalse);

    // 스키마 5의 앱(1.0.x)이 쓴 파일에는 칸이 없다
    final written = jsonDecode(text) as Map<String, Object?>;
    written['user_version'] = 5;
    final rows = (written['tables']! as Map<String, Object?>)['ride']! as List<Object?>;
    for (final row in rows) {
      for (final l in (row! as Map<String, Object?>)['legs']! as List<Object?>) {
        (l! as Map<String, Object?>).remove('shown_service_id');
      }
    }
    Map<String, Object?>? upgraded;
    final old = BackupFile.decode(
      jsonEncode(written),
      upgradeTo: 6,
      steps: {
        ...backupSteps,
        5: (tables) => upgraded = backupSteps[5]!(tables),
      },
    );
    final legs = ((upgraded!['ride']! as List<Object?>).single! as Map<String, Object?>)['legs']! as List<Object?>;
    expect([for (final l in legs) (l! as Map<String, Object?>).containsKey('shown_service_id')], [true, true]);
    expect([for (final l in old.contents.rides.single.legs) l.shownServiceId], [null, null]);
    expect(old.contents.rides.single.legs.last.toLabel, 'B');
    // 고친 기록(이름표만 바꿈)·잘린 기록도 칸을 지닌다
    expect(now.legs.first.labeled(lineLabel: 'x', fromLabel: 'y', toLabel: 'z').shownServiceId, 's_keihin_tohoku');
    expect(now.legs.first.withShownService(null).shownServiceId, isNull);
  });

  test('설정은 왕복하고 옛 파일에 없어도 읽힌다', () {
    const contents = BackupContents(
      trips: [],
      rides: [],
      visits: [],
      settings: {'theme': 'dark', 'show_closed': '0'},
    );
    const header = BackupHeader(userVersion: 1, edition: 'e', appBuild: 1, exportedAt: 1);
    final text = const BackupFile(header: header, contents: contents).encode();
    final back = BackupFile.decode(text).contents;
    expect(back.settings, {'theme': 'dark', 'show_closed': '0'});
    expect(back.sameAs(contents), isTrue);
    expect(back.sameAs(const BackupContents(trips: [], rides: [], visits: [])), isFalse);
    final old = (jsonDecode(text) as Map<String, Object?>);
    (old['tables']! as Map<String, Object?>).remove('setting');
    expect(BackupFile.decode(jsonEncode(old)).contents.settings, isEmpty);
  });

  group('입구 검사', () {
    String file(String date, {bool legs = true}) => jsonEncode({
          ...const BackupHeader(userVersion: 1, edition: 'e', appBuild: 1, exportedAt: 1).toJson(),
          'tables': {
            'trip': const <Object>[],
            'visit': const <Object>[],
            'setting': const <Object>[],
            'photo': const <Object>[],
            'change_report': [
              {
                'id': 'change-e-1',
                'created_at': 1,
                'updated_at': 1,
                'deleted_at': null,
                'device_id': '',
                'edition': 'e',
                'body': '[]',
              },
            ],
            'ride': [
              {
                'id': 'r',
                'created_at': 1,
                'updated_at': 1,
                'deleted_at': null,
                'device_id': 'd',
                'trip_id': null,
                'date_input': date,
                'times': null,
                'train_name': null,
                'car_no': null,
                'note': null,
                'service_id': null,
                'transfer_nodes': const <Object>[],
                'from_alighted': true,
                'to_alighted': true,
                'dataset_version': 'e',
                'import_source': null,
                'import_raw': null,
                'legs': legs
                    ? [
                        {
                          'seq': 0,
                          'line_id': 'l',
                          'route_id': 'r',
                          'from_node': 'a',
                          'to_node': 'b',
                          'direction': null,
                          'resolve_as_of': null,
                          'resolve_unknown': false,
                          'line_label': '',
                          'from_label': '',
                          'to_label': '',
                        },
                      ]
                    : const <Object>[],
              },
            ],
          },
        });

    test('변경 내역이 돌아온다', () {
      final contents = BackupFile.decode(file('2015-03-14')).contents;
      expect(contents.changeNotes.single.edition, 'e');
      expect(contents.stamps, containsPair((RecordKind.changeNote, 'change-e-1'), 1));
    });

    test('읽을 수 없는 날짜는 파일을 거부한다', () {
      expect(() => BackupFile.decode(file('어제')), throwsFormatException);
    });

    test('시각 도장이 범위 밖이면 파일을 거부한다', () {
      final good = file('2015-03-14');
      expect(good.contains('"updated_at":1'), isTrue);
      for (final bad in ['-1', '9223372036854775807', '${maxRecordStamp + 1}']) {
        expect(() => BackupFile.decode(good.replaceFirst('"updated_at":1', '"updated_at":$bad')), throwsFormatException, reason: bad);
      }
    });

    test('구간의 칸은 전체판 CSV와 같은 규칙으로 본다', () {
      final good = file('2015-03-14');
      for (final (from, to) in const [
        ('"seq":0', '"seq":-1'),
        ('"direction":null', '"direction":"sideways"'),
        ('"resolve_as_of":null', '"resolve_as_of":"2015"'),
        ('"resolve_as_of":null', '"resolve_as_of":"그날"'),
        ('"line_id":"l"', '"line_id":""'),
        ('"route_id":"r"', '"route_id":""'),
        ('"from_node":"a"', '"from_node":""'),
        ('"to_node":"b"', '"to_node":""'),
      ]) {
        expect(good.contains(from), isTrue, reason: from);
        expect(() => BackupFile.decode(good.replaceFirst(from, to)), throwsFormatException, reason: to);
      }
      final kept = BackupFile.decode(good.replaceFirst('"resolve_as_of":null', '"resolve_as_of":"2015-03-14"').replaceFirst('"direction":null', '"direction":"seq_up"'));
      expect(kept.contents.rides.single.legs.single.resolveAsOf, '2015-03-14');
    });

    test('구간의 차례 번호가 겹치면 거부하고, 섞여 있으면 번호 순으로 세운다', () {
      final good = file('2015-03-14');
      final leg = RegExp(r'\{"seq":0.*?\}').firstMatch(good)!.group(0)!;
      String legs(int first, int second) =>
          good.replaceFirst(leg, '${leg.replaceFirst('"seq":0', '"seq":$first').replaceFirst('"line_id":"l"', '"line_id":"x"')},${leg.replaceFirst('"seq":0', '"seq":$second')}');
      expect(() => BackupFile.decode(legs(0, 0)), throwsFormatException);
      expect([for (final item in BackupFile.decode(legs(1, 0)).contents.rides.single.legs) item.lineId.value], ['l', 'x']);
    });

    test('구간 없는 기록은 파일을 거부한다', () {
      expect(() => BackupFile.decode(file('2015-03-14', legs: false)), throwsFormatException);
    });
  });
}
