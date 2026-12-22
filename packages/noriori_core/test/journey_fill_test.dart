import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

// 옛 기록의 한 번에 기록 묶음 채움 (docs/research/v1.1.0-design.md §4.2·§11.4).

const _day = 24 * 60 * 60 * 1000;
const _now = 400 * _day;
const _t = _now - 10 * _day;

/// 나눈 시각. 조각의 새 ID는 이때 만들어진다.
const _cut = _t + 60 * 1000;

/// 이름 → 1.0.4가 쓰는 꼴의 ID(만든 때가 든 UUIDv7). 견줄 때는 [_name]으로 이름을 되찾는다.
final _ids = <String, String>{};

String _id(String name, int millis) =>
    _ids[name] = uuidV7(millis: millis, randomBytes: [for (final c in name.padRight(10).codeUnits.take(10)) c]);

String _name(String id) => _ids.entries.where((e) => e.value == id).firstOrNull?.key ?? id;

/// 후보 한 행. 만든 시각이 [_t]면 그때 저장한 원래 기록이고, 아니면 나중에([_cut]) 나눈 조각이다. [saved]로 바꾼다.
/// 여정은 1.0.4의 한 번에 기록처럼 같은 시각에 만든 것이다. [trip]이 null이면 여정이 없다.
FillCandidate _row(
  String name,
  String from,
  String to, {
  int at = _t,
  String device = 'd',
  int? deleted,
  String? journey,
  int? seq,
  String? source,
  String? service,
  int legs = 1,
  int? saved,
  int? trip = _t,
  bool alighted = true,
}) {
  final id = _id(name, saved ?? (at == _t ? _t : _cut));
  return FillCandidate(
    rideId: id,
    deviceId: device,
    createdAt: at,
    deletedAt: deleted,
    importSource: source,
    serviceId: service,
    tripId: trip == null ? null : uuidV7(millis: trip, randomBytes: List.filled(10, 9)),
    alighted: alighted,
    legCount: legs,
    fromNode: from,
    toNode: to,
    journeyId: journey == null ? null : _ids[journey] ?? journey,
    journeySeq: seq,
  );
}

List<JourneyFill> _plan(List<FillCandidate> rows, {Map<String, String> groups = const {}}) =>
    planJourneyFill(rows, (node) => groups[node] ?? node, now: _now);

/// 채움 결과를 써 넣은 후보. 두 번째로 돌릴 때 쓴다.
List<FillCandidate> _applied(List<FillCandidate> rows, List<JourneyFill> fills) {
  final by = {for (final fill in fills) fill.rideId: fill};
  return [
    for (final row in rows)
      switch (by[row.rideId]) {
        null => row,
        final fill => FillCandidate(
            rideId: row.rideId,
            deviceId: row.deviceId,
            createdAt: row.createdAt,
            deletedAt: row.deletedAt,
            importSource: row.importSource,
            serviceId: row.serviceId,
            tripId: row.tripId,
            alighted: row.alighted,
            legCount: row.legCount,
            fromNode: row.fromNode,
            toNode: row.toNode,
            journeyId: fill.journeyId,
            journeySeq: fill.seq,
          ),
      },
  ];
}

/// 기록 이름 → (묶음 이름, 차례).
Map<String, (String, int)> _byRide(List<JourneyFill> fills) => {
      for (final fill in fills) _name(fill.rideId): (_name(fill.journeyId), fill.seq),
    };

void main() {
  test('같은 시각 3건이 역으로 이어지면 출발 노선부터 한 묶음이다', () {
    // ID 차례와 역 차례가 다르다
    final rows = [_row('z', 'b', 'c'), _row('a', 'c', 'd'), _row('m', 'a', 'b')];
    final fills = _plan(rows);
    expect(_byRide(fills), {'m': ('m', 0), 'z': ('m', 1), 'a': ('m', 2)});
    expect(_plan(_applied(rows, fills)), isEmpty, reason: '두 번 돌려도 바꿀 것이 없다');
  });

  test('환승역 묶음이 같으면 다른 노드라도 이어진다', () {
    final rows = [_row('r1', 'a', 'b1'), _row('r2', 'b2', 'c')];
    expect(_plan(rows), isEmpty, reason: '묶음을 모르면 끊긴다');
    expect(_byRide(_plan(rows, groups: {'b1': 'g', 'b2': 'g'})), {'r1': ('r1', 0), 'r2': ('r1', 1)});
  });

  test('1.0.4 나누기 조각(+1ms, −1ms, 휴지통 조각)도 사슬에 든다', () {
    final rows = [
      _row('r1', 'a', 'b'),
      // r2를 같은 날 안에서 나눔: 조각은 T, T+1
      _row('r2', 'b', 'x'),
      _row('r2b', 'x', 'c', at: _t + 1),
      // r3를 날짜 경계에서 나눔: 조각은 T−1(끈 조각, 휴지통), T
      _row('r3a', 'c', 'y', at: _t - 1, deleted: _now - 5 * _day),
      _row('r3', 'y', 'd'),
    ];
    final fills = _plan(rows);
    expect(_byRide(fills), {
      'r1': ('r1', 0),
      'r2': ('r1', 1),
      'r2b': ('r1', 2),
      'r3a': ('r1', 3),
      'r3': ('r1', 4),
    });
    expect(_plan(_applied(rows, fills)), isEmpty);
  });

  test('되살릴 수 없는 휴지통 조각이 빠져 사슬이 끊기면 묶지 않는다', () {
    final rows = [
      _row('r1', 'a', 'b'),
      _row('r2a', 'b', 'x', at: _t - 1, deleted: _now - 40 * _day),
      _row('r2', 'x', 'c'),
    ];
    expect(_plan(rows), isEmpty);
  });

  test('이미 묶인 형제 사이에 끼우면 묶음 전체의 차례를 다시 매긴다', () {
    final rows = [
      _row('a', 'p', 'q', journey: 'a', seq: 0),
      _row('c', 'r', 's', journey: 'a', seq: 1),
      // 되살린 나누기 조각 하나(같은 시각 짝이 없다)
      _row('b', 'q', 'r', at: _t + 1),
    ];
    final fills = _plan(rows);
    expect(_byRide(fills), {'b': ('a', 1), 'c': ('a', 2)});
    expect(_plan(_applied(rows, fills)), isEmpty);
  });

  test('병합이 묶음을 null로 덮은 행은 다시 같은 묶음으로 채운다', () {
    final rows = [
      _row('a', 'p', 'q', journey: 'a', seq: 0),
      _row('b', 'q', 'r'),
      _row('c', 'r', 's', journey: 'a', seq: 2),
    ];
    expect(_byRide(_plan(rows)), {'b': ('a', 1)});
  });

  test('갈래가 있으면 사슬이 서지 않아 묶지 않는다', () {
    final rows = [_row('r1', 'a', 'b'), _row('r2', 'b', 'c'), _row('r3', 'b', 'd')];
    expect(_plan(rows), isEmpty);
  });

  test('창 안의 낯선 기록은 사슬에 맞지 않으면 빠진다', () {
    final rows = [
      _row('r1', 'a', 'b'),
      _row('r2', 'b', 'c'),
      _row('odd', 'x', 'y', at: _t + 5),
      // 창 밖의 이어지는 기록도 빠진다
      _row('far', 'c', 'd', at: _t + 33),
    ];
    expect(_byRide(_plan(rows)), {'r1': ('r1', 0), 'r2': ('r1', 1)});
  });

  test('가져온 기록·운행 계통 기록·여러 구간 기록·다른 기기의 기록은 후보가 아니다', () {
    expect(_plan([_row('r1', 'a', 'b', source: 'csv'), _row('r2', 'b', 'c', source: 'csv')]), isEmpty);
    expect(_plan([_row('r1', 'a', 'b', service: 's'), _row('r2', 'b', 'c')]), isEmpty);
    expect(_plan([_row('r1', 'a', 'b', legs: 2), _row('r2', 'b', 'c')]), isEmpty);
    expect(_plan([_row('r1', 'a', 'b'), _row('r2', 'b', 'c', device: 'e')]), isEmpty);
  });

  test('같은 시각 형제 하나라도 사슬에 들지 못하면(여러 구간 기록 포함) 반쪽 묶음을 만들지 않는다', () {
    // 여러 구간 기록은 후보가 아니어도 형제로는 센다
    final merged = [_row('r1', 'a', 'b'), _row('r2', 'b', 'c'), _row('r3', 'c', 'd', legs: 2)];
    expect(_plan(merged), isEmpty);
    // 이어지지 않는 같은 시각 형제
    final stray = [_row('r1', 'a', 'b'), _row('r2', 'b', 'c'), _row('odd', 'x', 'y')];
    expect(_plan(stray), isEmpty);
    // 가져온 기록·운행 계통 기록도 같은 시각 형제다
    expect(_plan([_row('r1', 'a', 'b'), _row('r2', 'b', 'c'), _row('s', 'c', 'd', service: 's')]), isEmpty);
    // 조각 시각(+1ms)의 형제도 사슬 밖이면 묶지 않는다
    final piece = [_row('r1', 'a', 'b'), _row('r2', 'b', 'x'), _row('r2b', 'x', 'c', at: _t + 1), _row('r9', 'p', 'q', at: _t + 1)];
    expect(_plan(piece), isEmpty);
    // 되살릴 수 없는 휴지통 형제는 세지 않는다
    final gone = [_row('r1', 'a', 'b'), _row('r2', 'b', 'c'), _row('old', 'x', 'y', deleted: _now - 40 * _day)];
    final fills = _plan(gone);
    expect(_byRide(fills), {'r1': ('r1', 0), 'r2': ('r1', 1)});
    expect(_plan(_applied(gone, fills)), isEmpty, reason: '두 번 돌려도 바꿀 것이 없다');
    expect(_plan(gone.reversed.toList()).toSet(), fills.toSet(), reason: '차례와 상관없이 같은 답이다');
  });

  test('1.1.0에서 저장한 묶음(모두 값이 있음)은 씨앗이 아니다. 나눈 조각의 같은 차례도 그대로 둔다', () {
    final rows = [
      _row('a', 'p', 'q', journey: 'a', seq: 0),
      _row('b', 'q', 'x', journey: 'a', seq: 1),
      _row('b2', 'x', 'r', at: _t + 1, journey: 'a', seq: 1),
      _row('c', 'r', 's', journey: 'a', seq: 2),
    ];
    expect(_plan(rows), isEmpty);
  });

  test('묶인 형제 둘이 다른 묶음이면 끼우지 않는다', () {
    final rows = [
      _row('a', 'p', 'q', journey: 'a', seq: 0),
      _row('b', 'q', 'r', at: _t + 1),
      _row('c', 'r', 's', journey: 'c', seq: 0),
    ];
    expect(_plan(rows), isEmpty);
  });

  test('기기 둘에서 같은 자료면 차례와 상관없이 같은 답이다', () {
    final rows = [
      _row('r1', 'a', 'b'),
      _row('r2', 'b', 'x'),
      _row('r2b', 'x', 'c', at: _t + 1),
      _row('r3', 'c', 'd'),
      _row('s1', 'k', 'l', device: 'e', at: _t + 3, saved: _t + 3, trip: _t + 3),
      _row('s2', 'l', 'm', device: 'e', at: _t + 3, saved: _t + 3, trip: _t + 3),
    ];
    final one = _plan(rows);
    final other = _plan(rows.reversed.toList());
    expect(other.toSet(), one.toSet());
    expect(_byRide(one), {
      'r1': ('r1', 0),
      'r2': ('r1', 1),
      'r2b': ('r1', 2),
      'r3': ('r1', 3),
      's1': ('s1', 0),
      's2': ('s1', 1),
    });
  });

  test('§7.3: 재구성 새 기록 하나를 묶음 밖으로 되살려도 다시 묶지 않는다(다른 구성원이 사슬 밖)', () {
    // J의 옛 하위 o1(오래전, 다른 기기)과 재구성이 같은 시각에 만든 n1·n2. n1만 묶음 밖(journey null)으로 되살렸다
    final rows = [
      _row('o1', 'a', 'b', at: _t - 5 * _day, device: 'e', journey: 'J', seq: 0),
      _row('n1', 'b', 'c', at: _t, journey: null),
      _row('n2', 'c', 'd', at: _t, journey: 'J', seq: 2),
    ];
    expect(_plan(rows), isEmpty);
    // 여러 구간 기록(채움 대상 밖)이 J의 구성원이어도 같다
    final multi = [
      _row('o1', 'a', 'b', at: _t - 5 * _day, journey: 'J', seq: 0, legs: 2),
      _row('n1', 'b', 'c', at: _t, journey: null),
      _row('n2', 'c', 'd', at: _t, journey: 'J', seq: 2),
    ];
    expect(_plan(multi), isEmpty);
  });

  test('§7.3: 1.0.4 나누기 조각 하나를 되살리면 여전히 묶는다(구성원 모두 같은 창 안)', () {
    final rows = [
      _row('r1', 'a', 'b', journey: 'r1', seq: 0),
      _row('r2', 'b', 'x', at: _t + 1, journey: null),
      _row('r2b', 'x', 'c', at: _t + 2, journey: 'r1', seq: 1),
    ];
    expect(_byRide(_plan(rows)), {'r2': ('r1', 1), 'r2b': ('r1', 2)});
  });

  group('나눈 조각과 한 번에 기록을 가른다', () {
    test('따로 남긴 기록 하나를 두 번 나눈 조각은 같은 시각이 생겨도 묶지 않는다', () {
      // a-d(T)·d-f(T+1)로 나눈 뒤 a-d를 a-b(T)·b-d(T+1)로 나눴다
      final rows = [
        _row('r', 'a', 'b', trip: null),
        _row('p2', 'b', 'd', at: _t + 1, trip: null, saved: _cut + 60000),
        _row('p1', 'd', 'f', at: _t + 1, trip: null),
      ];
      expect(_plan(rows), isEmpty);
      // 구간 끄기 두 번: 끈 조각은 휴지통에 있다
      final off = [
        _row('r', 'a', 'b', trip: null),
        _row('x2', 'b', 'c', at: _t + 1, trip: null, saved: _cut + 60000, deleted: _now - 5 * _day),
        _row('p2', 'c', 'd', at: _t + 2, trip: null, saved: _cut + 60000),
        _row('x1', 'd', 'e', at: _t + 1, trip: null, deleted: _now - 5 * _day),
        _row('p1', 'e', 'f', at: _t + 2, trip: null),
      ];
      expect(_plan(off), isEmpty);
    });

    test('노선 하나짜리 한 번에 기록이나 나중에 여정으로 묶은 기록을 두 번 나눠도 묶지 않는다', () {
      for (final trip in [_t, _t + 5 * 60 * 1000]) {
        final rows = [
          _row('r', 'a', 'b', trip: trip),
          _row('p2', 'b', 'd', at: _t + 1, trip: trip, saved: _cut + 60000),
          _row('p1', 'd', 'f', at: _t + 1, trip: trip),
        ];
        expect(_plan(rows), isEmpty);
      }
    });

    test('한 번에 기록의 하위를 두 번 나눈 조각은 모두 그 묶음이다', () {
      final rows = [
        _row('r1', 'a', 'b'),
        _row('r2', 'b', 'x'),
        _row('q2', 'x', 'y', at: _t + 1, saved: _cut + 60000),
        _row('q1', 'y', 'c', at: _t + 1),
        _row('r3', 'c', 'd'),
      ];
      final fills = _plan(rows);
      expect(_byRide(fills), {'r1': ('r1', 0), 'r2': ('r1', 1), 'q2': ('r1', 2), 'q1': ('r1', 3), 'r3': ('r1', 4)});
      expect(_plan(_applied(rows, fills)), isEmpty);
      expect(_plan(rows.reversed.toList()).toSet(), fills.toSet());
    });

    test('앞쪽을 끄면 원래 기록의 만든 시각이 밀려도 함께 저장한 기록으로 안다', () {
      final rows = [
        _row('r1', 'a', 'b'),
        _row('x', 'b', 'y', saved: _cut, deleted: _now - 5 * _day),
        _row('r2', 'y', 'c', at: _t + 1, saved: _t),
      ];
      expect(_byRide(_plan(rows)), {'r1': ('r1', 0), 'x': ('r1', 1), 'r2': ('r1', 2)});
    });

    test('여정을 풀었거나 옮긴 한 번에 기록도 묶는다', () {
      for (final trip in [null, _t + _day]) {
        final rows = [_row('r1', 'a', 'b', trip: trip), _row('r2', 'b', 'c', trip: trip)];
        expect(_byRide(_plan(rows)), {'r1': ('r1', 0), 'r2': ('r1', 1)}, reason: '$trip');
      }
    });

    test('노선 상세에서 한 번에 켠 구간(여정 없음, 양 끝 통과)은 이어져도 묶지 않는다', () {
      final rows = [
        _row('s1', 'a', 'b', trip: null, alighted: false),
        _row('s2', 'b', 'c', trip: null, alighted: false),
      ];
      expect(_plan(rows), isEmpty);
      // 하나만 승하차로 고쳐도 가를 수 없으면 묶지 않는다
      expect(_plan([rows.first, _row('s2', 'b', 'c', trip: null)]), isEmpty);
    });

    test('만든 때를 읽을 수 없는 ID는 함께 저장했다는 근거가 없어 묶지 않는다', () {
      FillCandidate bare(String id, String from, String to) =>
          FillCandidate(rideId: id, deviceId: 'd', createdAt: _t, legCount: 1, fromNode: from, toNode: to, alighted: true);
      expect(_plan([bare('r1', 'a', 'b'), bare('r2', 'b', 'c')]), isEmpty);
    });
  });
}
