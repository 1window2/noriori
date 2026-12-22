import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

// 한 번에 기록의 경로 후보를 작업 isolate에서 찾는다 (v1.1.0 경로 후보 설계 §3.5).
// 후보 찾기는 찾기를 열 번 넘게 돌아 길게는 수백 ms라 UI isolate에서 돌리지 않는다.
// isolate는 팩을 읽기 전용으로 따로 열어 자기 선로망을 만든다(메인의 선로망을 복사해 보내지 않음).
// 같은 isolate 그룹이라 결과 객체는 그대로 넘어온다.

/// 한 번에 기록의 질의. 경유와 「여기서 갈아탐」까지 같아야 같은 질의다.
final class JourneyQuery {
  JourneyQuery({
    required this.from,
    required this.to,
    this.date,
    List<String> via = const [],
    List<bool> viaChange = const [],
  })  : via = List.unmodifiable(via),
        viaChange = List.unmodifiable(viaChange);

  final String from;
  final String to;

  /// 탑승일 원문. null이면 날짜 모름이다.
  final String? date;
  final List<String> via;
  final List<bool> viaChange;

  DateSpan? get span => date == null ? null : DateSpan.parse(date!);

  @override
  bool operator ==(Object other) =>
      other is JourneyQuery &&
      other.from == from &&
      other.to == to &&
      other.date == date &&
      other.via.join('\u0000') == via.join('\u0000') &&
      other.viaChange.join(',') == viaChange.join(',');

  @override
  int get hashCode => Object.hash(from, to, date, Object.hashAll(via), Object.hashAll(viaChange));
}

/// 후보와 후보마다의 경계 판정([JourneyChoices.all] 차례).
final class ChoicesAnswer {
  const ChoicesAnswer(this.choices, this.calls);

  final JourneyChoices choices;
  final List<List<BoundaryCall>> calls;
}

/// 계통의 선로 연결을 읽는 함수. [carry]면 승계 표 연결까지다.
typedef LinksOf = Future<List<SelectorLink>> Function(String routeId, bool carry);

/// 후보를 찾고 경계를 판정한다. 작업 isolate와 시험이 같은 함수를 쓴다. [stale]이 참이 되면(새 질의가 옴) 찾기 사이에서 멈추고
/// null을 준다.
Future<ChoicesAnswer?> computeChoices(
  Network network,
  LinksOf links,
  JourneyQuery query, {
  required String today,
  bool Function()? stale,
}) async {
  final run = JourneyChoiceRun(network, query.from, query.to,
      date: query.span, today: today, via: query.via, viaChange: query.viaChange);
  while (run.step()) {
    // 찾기 사이에 메시지를 받아 낡은 질의인지 본다
    await Future<void>.delayed(Duration.zero);
    if (stale?.call() ?? false) return null;
  }
  final choices = run.result;
  final calls = [for (final choice in choices.all) await journeyCalls(network, links, choice.journey)];
  return ChoicesAnswer(choices, calls);
}

/// 경로의 경계마다 판정. 연결 없이 정할 수 있으면(P·S·V) 연결을 읽지 않는다. 날짜 모름 경로([Journey.day]가 null)는 승계 표
/// 연결까지 읽는다(목록의 「환승 n」과 상세의 처음 스위치 값이 같게, 설계 §10-3). 읽지 못하면 U다.
Future<List<BoundaryCall>> journeyCalls(Network network, LinksOf links, Journey journey) async {
  final out = <BoundaryCall>[];
  for (var i = 0; i + 1 < journey.legs.length; i++) {
    final a = journey.legs[i];
    final b = journey.legs[i + 1];
    final seam = journey.seamAt(i);
    final via = journey.viaAt(i);
    final early = judgeBoundaryEarly(network, a, b, day: journey.day, dated: journey.dated, seam: seam, via: via);
    if (early != null) {
      out.add(early);
      continue;
    }
    try {
      final carry = journey.day == null;
      final (linksA, linksB) = await (links(a.routeId, carry), links(b.routeId, carry)).wait;
      out.add(judgeBoundary(network, a, b,
          linksA: linksA, linksB: linksB, day: journey.day, dated: journey.dated, seam: seam, via: via));
    } on Object {
      out.add(BoundaryCall(BoundaryKind.unknown, seam: seam));
    }
  }
  return out;
}

/// 조합 경로 검증의 답 (구현 설계 §1). 통과하면 [check]에 경로가 있고 [calls]가 그 경로의 경계 판정이다.
final class ComboAnswer {
  const ComboAnswer(this.check, this.calls);

  final ComboCheck check;
  final List<BoundaryCall> calls;
}

/// 경로 그림에서 고른 갈래를 이은 칸 열 [steps]를 검증하고, 통과하면 경계를 판정한다. 작업 isolate와 시험이 같은 함수를 쓴다.
/// [first]는 이 질의의 첫 후보다(날·날짜 있음·우회 상한을 거기서 받음).
Future<ComboAnswer> computeCombo(
  Network network,
  LinksOf links,
  JourneyQuery query,
  List<ComboStep> steps, {
  required Journey first,
}) async {
  final check = verifyJourneyCombo(network, query.from, query.to, steps,
      first: first, date: query.span, via: query.via, viaChange: query.viaChange);
  final journey = check.journey;
  return ComboAnswer(check, journey == null ? const [] : await journeyCalls(network, links, journey));
}

/// 작업 isolate. [start]로 띄우고 [close]로 끈다.
final class JourneyWorker {
  JourneyWorker._(this._isolate, this._requests, this._replies);

  final Isolate _isolate;

  /// 시험이 isolate가 정말 끝났는지 본다.
  @visibleForTesting
  Isolate get isolate => _isolate;

  final SendPort _requests;
  final ReceivePort _replies;
  final _waiting = <int, Completer<ChoicesAnswer?>>{};
  final _combos = <int, Completer<ComboAnswer?>>{};
  var _generation = 0;
  var _comboId = 0;
  var _closed = false;

  /// 팩을 읽기 전용으로 여는 isolate를 띄운다. 선로망을 다 읽은 뒤에 돌아온다. 그 전에 isolate가 죽으면(팩을 열 수 없음 등)
  /// 기다리지 않고 던진다.
  static Future<JourneyWorker> start(PackDatabases pack) async {
    final hello = ReceivePort();
    try {
      final isolate = await Isolate.spawn(_main, (hello.sendPort, pack),
          debugName: 'journey', onError: hello.sendPort, onExit: hello.sendPort);
      switch (await hello.first) {
        case final SendPort requests:
          final replies = ReceivePort();
          final worker = JourneyWorker._(isolate, requests, replies);
          replies.listen(worker._take);
          return worker;
        case [final Object error, final Object? stack]:
          throw RemoteError('$error', '${stack ?? ''}');
        default:
          throw StateError('작업 isolate가 준비되기 전에 끝났다');
      }
    } finally {
      hello.close();
    }
  }

  void _take(Object? message) {
    switch (message) {
      case (final int generation, final ChoicesAnswer? answer):
        _waiting.remove(generation)?.complete(answer);
      case ('combo', final int id, final ComboAnswer? answer):
        _combos.remove(id)?.complete(answer);
    }
  }

  /// 조합 경로를 검증한다. 검증은 허용 칸만 보는 찾기 한 번이라(실측 최대 9 ms) 후보 찾기를 낡게 하지 않는다.
  Future<ComboAnswer?> verify(JourneyQuery query, List<ComboStep> steps, {required Journey first}) {
    if (_closed) return Future.value();
    final id = ++_comboId;
    final done = Completer<ComboAnswer?>();
    _combos[id] = done;
    _requests.send(('combo', id, query, steps, first, _replies.sendPort));
    return done.future;
  }

  /// 후보를 묻는다. 새 질의가 먼저 오면 이 질의는 null로 끝난다.
  Future<ChoicesAnswer?> ask(JourneyQuery query, {required String today}) {
    if (_closed) return Future.value();
    final generation = ++_generation;
    // 앞의 질의는 낡았다. isolate는 찾기 사이에서 버린다
    for (final waiting in _waiting.values) {
      waiting.complete(null);
    }
    _waiting.clear();
    final done = Completer<ChoicesAnswer?>();
    _waiting[generation] = done;
    _requests.send((generation, query, today, _replies.sendPort));
    return done.future;
  }

  void close() {
    if (_closed) return;
    _closed = true;
    for (final waiting in _waiting.values) {
      waiting.complete(null);
    }
    _waiting.clear();
    for (final waiting in _combos.values) {
      waiting.complete(null);
    }
    _combos.clear();
    _requests.send(null);
    _replies.close();
    _isolate.kill(priority: Isolate.beforeNextEvent);
  }
}

Future<void> _main((SendPort, PackDatabases) start) async {
  final (hello, pack) = start;
  final requests = ReceivePort();
  final db = UserDb(openDirect(File(':memory:'), pack: pack));
  final network = Network(await NetworkReader(db).read());
  // 날짜 모름 찾기도 두 날이면 된다. 메모리를 아끼려고 그날 망은 둘만 기억한다
  keepJourneyGraphs(network, 2);
  final reader = PackReader(db);
  hello.send(requests.sendPort);
  var latest = 0;
  await for (final message in requests) {
    if (message == null) break;
    if (message case ('combo', final int id, final JourneyQuery query, final List<ComboStep> steps, final Journey first, final SendPort reply)) {
      unawaited(() async {
        ComboAnswer? answer;
        try {
          answer = await computeCombo(network, (route, carry) => reader.routeLinks(route, carryover: carry), query, steps, first: first);
        } on Object {
          answer = null;
        }
        reply.send(('combo', id, answer));
      }());
      continue;
    }
    final (int generation, JourneyQuery query, String today, SendPort reply) = message as (int, JourneyQuery, String, SendPort);
    latest = generation;
    unawaited(() async {
      ChoicesAnswer? answer;
      try {
        answer = await computeChoices(
          network,
          (route, carry) => reader.routeLinks(route, carryover: carry),
          query,
          today: today,
          stale: () => latest != generation,
        );
      } on Object {
        answer = null;
      }
      reply.send((generation, latest == generation ? answer : null));
    }());
  }
  requests.close();
  await db.close();
}
