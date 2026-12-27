import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;
import 'package:test/test.dart';

import 'support.dart';

/// 앱에 실린 판의 애칭 열차 전부를 실제로 풀어 본다 (DESIGN §2.13).
void main() {
  final master = File('../../apps/noriori/assets/pack/master.sqlite');
  final names = File('../../apps/noriori/assets/pack/names.sqlite');
  final skip = needsPack([master, names], '앱에 실을 판이 없다');

  late UserDb db;
  late Network network;
  late NamedTrains trains;
  late RideInterpreter interpreter;

  setUpAll(() async {
    if (skip != null) return;
    db = UserDb(openDirect(File(':memory:')));
    await db.customStatement("ATTACH 'file:${master.absolute.path}?mode=ro&immutable=1' AS master");
    await db.customStatement("ATTACH 'file:${names.absolute.path}?mode=ro&immutable=1' AS names");
    network = Network(await NetworkReader(db).read());
    trains = NamedTrains.of(network);
    interpreter = RideInterpreter(network);
  });

  tearDownAll(() async {
    if (skip == null) await db.close();
  });

  /// 경로가 지나는 칸. 계통의 역 차례에서 부분의 두 끝 사이다.
  Set<String> edgesOf(NetTrainPath path) => {
        for (final part in path.parts)
          if (network.stops(part.routeId).map((stop) => stop.node).toList() case final nodes)
            if ([nodes.indexOf(part.from), nodes.indexOf(part.to)]..sort() case [final lo, final hi] when lo >= 0)
              for (var i = lo; i < hi; i++) ...network.edgesBetween(part.routeId, nodes[i], nodes[i + 1]),
      };

  /// 판의 마지막 날(다니는 판이면 기준일). 그날 철이 지나 쉬는 노선(ガーラ湯沢支線)을 지나는 경로와, 재난 운휴 중에 끝난 판
  /// (SLやまぐち 2013, ゆふいんの森 2018)은 쉬기 전날이다.
  String dayOf(NetTrainEdition edition, NetTrainPath path) {
    final asOf = network.data.asOf!;
    var day = edition.period.ended ? earlier(dayBefore(edition.period.toLo), asOf) : asOf;
    final routes = {for (final part in path.parts) part.routeId};
    for (final off in network.data.seasonOff) {
      if (routes.contains(off.routeId) || routes.any((r) => off.routeId == null && network.routes[r]?.lineId == off.lineId)) {
        if (stateOnDay(day, off.period).possible) return dayBefore(off.period.fromLo);
      }
    }
    final halts = [for (final edge in edgesOf(path)) for (final life in network.livesOf(edge)) if (life.suspended) life.period];
    for (var i = 0; i < halts.length; i++) {
      if (!stateOnDay(day, halts[i]).possible) continue;
      day = dayBefore(halts[i].fromLo);
      i = -1;
    }
    return day;
  }

  /// 한 방향으로 고를 역들: 타는 끝, 가운데 셋, 내리는 끝.
  List<(String, String)> pairs(List<TrainStation> stations, {required bool back}) {
    final way = back ? stations.reversed.toList() : stations;
    TrainStopUse use(TrainStation s) => back ? s.use.reversed : s.use;
    final from = way.indexWhere((s) => use(s).boards);
    final to = way.lastIndexWhere((s) => use(s).alights);
    return [
      (way[from].node, way[to].node),
      for (final share in const [1, 2, 3])
        if (from + (to - from) * share ~/ 4 case final mid when mid > from && mid < to) ...[
          if (use(way[mid]).alights) (way[from].node, way[mid].node),
          if (use(way[mid]).boards) (way[mid].node, way[to].node),
        ],
    ];
  }

  test('열차 274개의 모든 판·경로·방향이 두 끝과 가운데 역 쌍에서 법적 노선 구간으로 풀린다', () {
    expect(network.data.trains, hasLength(274));
    final bad = <String>[];
    var checked = 0;
    final seen = <String>{};
    for (final date in [true, false]) {
      for (final train in network.data.trains) {
        for (final edition in train.editions) {
          // 날짜를 모르면 마지막 판만 푼다
          if (!date && edition != train.editions.last) continue;
          // 기준일보다 이른 날은 날짜 모름으로 풀므로, 그 앞에서 끝난 판(1929년의 富士)은 고를 일이 없다
          if (stateOnDay(network.floorDate, edition.period) == PeriodState.after) continue;
          for (final path in edition.paths) {
            final day = date ? dayOf(edition, path) : null;
            final span = day == null ? null : DateSpan.parse(day);
            final stations = trains.stationsOf(edition, path, date: span);
            for (final back in [false, if (!path.forward) true]) {
              final label = '${train.id}#${train.editions.indexOf(edition)}/${path.index}${back ? '←' : '→'} ${day ?? '날짜 모름'}';
              if (stations.length < 2) {
                bad.add('$label 고를 역이 없음');
                continue;
              }
              for (final (from, to) in pairs(stations, back: back)) {
                checked++;
                final answer = trains.resolve(train.id, from, to, date: span, path: path.index);
                final way = answer.initial;
                if (way == null || answer.ways.length != 1) {
                  bad.add('$label $from>$to ${answer.block} ${answer.ways.length}');
                  continue;
                }
                final ride = Ride.draft(legs: way.legs, dateInput: day);
                final derived = interpreter.ride(ride);
                if (derived.status != ResolveStatus.ok || derived.date != day || derived.edges.isEmpty || interpreter.unridable(ride)) {
                  bad.add('$label $from>$to ${derived.status} ${derived.date} ${[for (final l in way.legs) '${l.routeId}:${l.fromNode}>${l.toNode}']}');
                  continue;
                }
                if (derived.edges.length != way.edges.length) bad.add('$label $from>$to 칸 수');
                if (trains.keeps(train.id, way.legs, date: span) case final why?) bad.add('$label $from>$to 제 기록을 떼어 냄 $why');
                // 안쪽 경계는 내린 역이 아니다
                final alighted = {for (final hit in derived.nodes) if (hit.role == NodeRole.alighted) hit.node.value};
                if (!alighted.every((n) => n == way.legs.first.fromNode.value || n == way.legs.last.toNode.value)) bad.add('$label $from>$to 중간 하차');
                seen.add(train.id);
              }
            }
          }
        }
      }
    }
    printOnFailure('$checked쌍');
    expect(bad, isEmpty, reason: bad.take(60).join('\n'));
    expect(seen, hasLength(274));
  }, skip: skip, timeout: const Timeout(Duration(minutes: 5)));

  const day = '2026-11-20'; // 금요일
  TrainAnswer ask(String train, String from, String to, [String? date = day]) =>
      trains.resolve(train, from, to, date: date == null ? null : DateSpan.parse(date));
  List<String> routes(TrainWay way) => [for (final leg in way.legs) leg.routeId.value];
  List<String> bends(TrainWay way) => [for (final leg in way.legs) leg.routeId.value, for (final leg in way.legs) leg.toNode.value];

  test('新快速: 고른 두 역 사이의 선로가 같은 경로는 하나로 합치고, 다르면 묻는다', () {
    final near = ask('nt_special_rapid_west', 'n_kyoto', 'n_himeji');
    expect(near.ways, hasLength(1));
    expect(near.ways.single.paths, hasLength(4));
    expect((near.initial?.meters, near.initial?.legs.length), (130700, 2));
    final far = ask('nt_special_rapid_west', 'n_kyoto', 'n_tsuruga');
    expect([for (final way in far.ways) way.meters], [94100, 113600]);
    expect(routes(far.ways.first), contains('r_kosei_line'));
    expect(routes(far.ways.last), isNot(contains('r_kosei_line')));
    expect(far.initial, isNull, reason: '기본 경로가 없어 사용자가 고른다');
  }, skip: skip);

  test('湘南: 내려갈 때는 본선 하나, 올라올 때는 본선과 品鶴線이 갈린다', () {
    expect([for (final way in ask('nt_shonan', 'n_tokyo', 'n_odawara').ways) routes(way)], [
      ['r_tokaido_main_line'],
    ]);
    final up = ask('nt_shonan', 'n_odawara', 'n_tokyo');
    expect([for (final way in up.ways) way.meters], [83900, 87800]);
    expect(routes(up.ways.last), contains('r_tokaido_main_line_shinagawa_tsurumi'));
  }, skip: skip);

  test('しらさぎ·ひだ: 방향마다 제 선로다(新垂井와 垂井)', () {
    const branch = 'r_tokaido_main_line_ogaki_sekigahara';
    expect(routes(ask('nt_shirasagi', 'n_nagoya', 'n_tsuruga').ways.single), contains(branch));
    expect(routes(ask('nt_shirasagi', 'n_tsuruga', 'n_nagoya').ways.single), isNot(contains(branch)));
    final out = ask('nt_hida', 'n_osaka', 'n_takayama').ways.single;
    final back = ask('nt_hida', 'n_takayama', 'n_osaka').ways.single;
    expect([routes(out).contains(branch), routes(back).contains(branch)], [false, true]);
  }, skip: skip);

  test('名阪特急: 날짜로 판을 고르고, 판 밖의 날은 가장 가까운 판과 까닭을 준다', () {
    for (final (date, edition, note, link) in const [
      ('1959-01-01', 0, TrainDateNote.beforeStart, false),
      ('1960-06-01', 0, TrainDateNote.none, false),
      ('1965-01-01', 1, TrainDateNote.none, true),
      (day, null, TrainDateNote.none, true),
      (null, null, TrainDateNote.undated, true),
    ]) {
      final found = ask('nt_meihan', 'n_osaka_uehommachi', 'n_kintetsu_nagoya', date);
      expect(found.edition, edition ?? found.train!.editions.length - 1, reason: '$date');
      expect(found.note, note, reason: '$date');
      expect(routes(found.ways.single).contains('r_nakagawa_connecting_line'), link, reason: '$date ${bends(found.ways.single)}');
    }
    final ended = ask('nt_super_view_odoriko', 'n_tokyo', 'n_izukyu_shimoda');
    expect((ended.note, ended.note.notRunning, ended.ways.isNotEmpty), (TrainDateNote.afterEnd, true, true));
  }, skip: skip);

  test('실제로 다닌 날은 막지 않는다: 앞 판을 찾은 열차와, 첫 판이 그 앞의 운행을 모르는 열차', () {
    for (final (train, date, want) in const [
      ('nt_tsugaru', '2005-08-01', TrainDateNote.none),
      ('nt_rakuraku', '2013-04-06', TrainDateNote.none),
      ('nt_kitami', '1988-05-01', TrainDateNote.none),
      ('nt_musashino', '2008-05-01', TrainDateNote.none),
      ('nt_unazuki', '1975-08-01', TrainDateNote.beforeConfirmed),
      ('nt_shinjuku_sazanami', '1996-08-03', TrainDateNote.beforeConfirmed),
    ]) {
      final note = trains.editionOn(trains.train(train)!, DateSpan.parse(date)).note;
      expect((note, note.notRunning), (want, false), reason: '$train $date');
    }
  }, skip: skip);

  test('노조미 1949-12-31: 기준일보다 이른 날도 다니기 전이라 막는다', () {
    for (final date in const ['1949-12-31', '1949-XX-XX', '194X-XX-XX', '1950-01-01', '1992-03-13']) {
      final found = ask('nt_nozomi', 'n_tokyo', 'n_shin_osaka', date);
      expect((found.edition, found.note), (0, TrainDateNote.beforeStart), reason: date);
    }
    final legs = ask('nt_nozomi', 'n_tokyo', 'n_shin_osaka', null).initial!.legs;
    expect(trains.keeps('nt_nozomi', legs, date: DateSpan.parse('1949-12-31')), TrainRelease.notRunning);
    expect(trains.trainsBetween('n_tokyo', 'n_shin_osaka', date: DateSpan.parse('1949-12-31')), isEmpty);
    // 시작을 모르는 열차는 기준일보다 이른 날도 막지 않는다
    expect(trains.editionOn(trains.train('nt_unazuki')!, DateSpan.parse('1940-05-01')).note, TrainDateNote.beforeConfirmed);
  }, skip: skip);

  test('옮기기 전의 高松역: 그날 서던 역에서 타고 내린다', () {
    const old = 'n_takamatsu_kotoku_old', now = 'n_takamatsu_kotoku';
    for (final (train, from, to, date) in const [
      ('nt_nanpu', old, 'n_kochi_dosan', '1980-08-01'),
      ('nt_nanpu', 'n_kochi_dosan', old, '1988-02-01'),
      ('nt_uzushio', old, 'n_tokushima', '1991-08-01'),
      ('nt_sunrise_seto', 'n_tokyo', old, '2000-08-01'),
      ('nt_sunrise_seto', 'n_tokyo', now, '2001-05-13'),
      ('nt_sunrise_seto', now, 'n_tokyo', '2005-08-01'),
    ]) {
      final found = ask(train, from, to, date);
      expect((found.note, found.block, found.ways.isNotEmpty), (TrainDateNote.none, null, true), reason: '$train $date');
      expect(trains.keeps(train, found.initial!.legs, date: DateSpan.parse(date)), isNull, reason: '$train $date');
    }
    // 옮긴 역은 그 앞의 판에 없다
    final before = trains.train('nt_sunrise_seto')!.editions.first;
    expect([for (final path in before.paths) for (final stop in path.stops) stop.node], isNot(contains(now)));
  }, skip: skip);

  test('S-TRAIN: 평일 길과 토휴일 길을 요일로 가른다', () {
    // 平日 所沢→豊洲, 土休日 西武秩父→元町・中華街
    TrainBlock? block(String from, String to, String date) => ask('nt_s_train', from, to, date).block;
    expect(block('n_tokorozawa', 'n_toyosu_tokyo_metro', '2026-11-20'), isNull);
    final sunday = ask('nt_s_train', 'n_tokorozawa', 'n_toyosu_tokyo_metro', '2026-11-22');
    expect(sunday.ways.map((way) => way.fits), everyElement(Sure.no), reason: '맞는 길이 없으면 남기되 맞지 않는다고 알린다');
    expect(TrainDays.of('平日のみ運転').fits(DateSpan.parse('2026-11-23')), Sure.yes, reason: '공휴일 표가 없다');
    expect(TrainDays.of('土休日のみ運転').fits(DateSpan.parse('2026-11-23')), Sure.maybe);
  }, skip: skip);

  test('탈 수 없는 까닭', () {
    expect(ask('nt_none', 'n_kyoto', 'n_osaka').block, TrainBlock.unknownTrain);
    expect(ask('nt_haruka', 'n_kyoto', 'n_kyoto').block, TrainBlock.sameStation);
    expect(ask('nt_haruka', 'n_kyoto', 'n_sapporo').block, TrainBlock.offPath);
    expect(ask('nt_haruka', 'n_kyoto', 'n_mozu').block, TrainBlock.noAlighting, reason: '지나지만 서지 않는다');
    expect(ask('nt_haruka', 'n_mozu', 'n_kansai_airport').block, TrainBlock.noBoarding);
    expect(ask('nt_shirasagi', 'n_nagoya', 'n_tsuruga', '1950-01-01').block, isNotNull);
  }, skip: skip);

  test('역 상세: 정차역을 모르는 판과 그날 다니지 않은 열차는 빠진다', () {
    Set<String> at(String node, [String? date = day]) =>
        {for (final found in trains.trainsAtStation(node, date: date == null ? null : DateSpan.parse(date))) found.train.id};
    expect(at('n_kyoto'), containsAll(['nt_haruka', 'nt_special_rapid_west']));
    expect(at('n_kyoto', null), contains('nt_haruka'));
    expect(at('n_mozu'), isNot(contains('nt_haruka')));
    expect(at('n_osaka_uehommachi', '1965-01-01'), isNot(contains('nt_meihan')), reason: '정차역을 모르는 판');
    expect(at('n_osaka_uehommachi'), contains('nt_meihan'));
    for (final train in network.data.trains) {
      for (final edition in train.editions) {
        expect(edition.stopsKnown, edition.paths.every((path) => path.stops.isNotEmpty), reason: train.id);
      }
    }
  }, skip: skip);

  test('열차를 지킬지 한 규칙으로 정한다', () {
    final span = DateSpan.parse(day);
    final legs = ask('nt_haruka', 'n_kyoto', 'n_kansai_airport').ways.single.legs;
    TrainRelease? keeps(List<RideLeg> legs, {String train = 'nt_haruka', DateSpan? date, bool from = true, bool to = true}) =>
        trains.keeps(train, legs, date: date ?? span, fromAlighted: from, toAlighted: to);
    expect(keeps(legs), isNull);
    // 한 노선만 남은 토막: 天王寺에서 내렸으면 서는 역이라 지킨다
    final hanwa = legs.singleWhere((leg) => leg.routeId.value == 'r_hanwa_line');
    expect(keeps([hanwa]), isNull);
    // 서지 않는 역에서 내렸으면 떼고, 통과로 적힌 끝이면 지킨다
    RideLeg cut(RideLeg leg, String to) => RideLeg(
        seq: 0, lineId: leg.lineId, routeId: leg.routeId, fromNode: leg.fromNode, toNode: NodeId(to), lineLabel: '', fromLabel: '', toLabel: '');
    expect(keeps([cut(hanwa, 'n_mozu')]), TrainRelease.notAStop);
    expect(keeps([cut(hanwa, 'n_mozu')], to: false), isNull);
    expect(keeps([cut(hanwa, 'n_wakayama')]), TrainRelease.offPath);
    expect(keeps(legs, date: DateSpan.parse('2026-01-01')), isNull, reason: '다니기 시작한 날을 모르는 열차는 확인된 첫날 앞이어도 지킨다');
    final meihan = ask('nt_meihan', 'n_osaka_uehommachi', 'n_kintetsu_nagoya', '1960-06-01').ways.single.legs;
    expect(keeps(meihan, train: 'nt_meihan', date: DateSpan.parse('1960-06-01')), isNull);
    expect(keeps(meihan, train: 'nt_meihan', date: DateSpan.parse('1959-01-01')), TrainRelease.notRunning);
    expect(keeps(meihan, train: 'nt_meihan', date: DateSpan.parse('1965-01-01')), TrainRelease.offPath, reason: '그 판은 短絡線을 지난다');
    expect(keeps(legs, train: 'nt_none'), TrainRelease.unknownTrain);
    // しらさぎ가 내려갈 때 지나는 新垂井를 거꾸로 타면 그 열차가 아니다
    final down = ask('nt_shirasagi', 'n_nagoya', 'n_tsuruga').ways.single.legs;
    List<RideLeg> turned(List<RideLeg> legs) => [
          for (final (seq, leg) in legs.reversed.indexed)
            RideLeg(seq: seq, lineId: leg.lineId, routeId: leg.routeId, fromNode: leg.toNode, toNode: leg.fromNode, lineLabel: '', fromLabel: '', toLabel: ''),
        ];
    expect(keeps(down, train: 'nt_shirasagi'), isNull);
    expect(keeps(turned(down), train: 'nt_shirasagi'), TrainRelease.wrongWay);
    // 선로는 양방향인데 열차가 한 방향으로만 다닌다
    final morning = trains.train('nt_morning_exp_takamatsu')!;
    final stops = trains.stationsOf(morning.editions.last, morning.editions.last.paths.single, date: span);
    final up = ask(morning.id, stops.first.node, stops.last.node).ways.single.legs;
    expect(keeps(up, train: morning.id), isNull);
    expect(keeps(turned(up), train: morning.id), TrainRelease.wrongWay);
    expect(ask(morning.id, stops.last.node, stops.first.node).block, TrainBlock.wrongWay);
  }, skip: skip);

  test('고친 기록: 구간·날짜·승하차를 고쳤을 때만 다시 보고, 맞지 않으면 열차만 뗀다', () {
    final legs = ask('nt_meihan', 'n_osaka_uehommachi', 'n_kintetsu_nagoya').ways.single.legs;
    final before = Ride(
      rideId: const RideId('r'),
      legs: legs,
      datasetVersion: 'v',
      createdAt: 1,
      updatedAt: 1,
      deviceId: 'd',
      dateInput: day,
      trainName: 'ひのとり',
      namedTrainId: const NamedTrainId('nt_meihan'),
    );
    Ride edit(Ride ride, {String? date = day, String? note}) => ride.edited(
        dateInput: date, times: null, trainName: ride.trainName, carNo: null, note: note, fromAlighted: ride.fromAlighted, toAlighted: ride.toAlighted);
    expect(trains.settle(before, edit(before, note: '메모')).namedTrainId, 'nt_meihan');
    expect(trains.settle(before, edit(before, date: '2020-01-01')).namedTrainId, 'nt_meihan');
    final moved = trains.settle(before, edit(before, date: '1959-01-01'));
    expect((moved.namedTrainId, moved.dateInput, moved.trainName, moved.legs.length), (null, '1959-01-01', 'ひのとり', legs.length));
    // 다니기 전의 날로 알고 고른 열차도 메모를 고쳤다고 떼지 않는다
    final early = edit(before, date: '1959-01-01');
    expect(trains.settle(early, edit(early, date: '1959-01-01', note: '메모')).namedTrainId, 'nt_meihan');
    // 이 판에 없는 열차는 구간을 고쳤을 때만 뗀다. 날짜나 승하차만 고치면 남는다 (DESIGN §2.13)
    Ride gone({List<RideLeg>? legs, String? date = day}) => before.edited(
        dateInput: date, times: null, trainName: null, carNo: null, note: null, fromAlighted: true, toAlighted: true, legs: legs, namedTrain: const NamedTrainId('nt_none'));
    expect(trains.settle(gone(), gone(date: '2020-01-01')).namedTrainId, 'nt_none');
    expect(trains.settle(gone(), gone(legs: [legs.first])).namedTrainId, isNull);
  }, skip: skip);

  test('역 상세: 선로가 없던 날과 운행일이 아닌 요일의 열차는 나오지 않는다', () {
    Set<String> at(String node, String date) => {for (final found in trains.trainsAtStation(node, date: DateSpan.parse(date))) found.train.id};
    final bullet = {
      for (final train in network.data.trains)
        if (train.editions.any((e) => e.paths.any((p) => p.parts.any((part) => network.data.shinkansenLines.contains(network.routes[part.routeId]?.lineId))))) train.id,
    };
    expect(bullet, isNotEmpty);
    expect(at('n_kyoto', '1955-06-01').intersection(bullet), isEmpty);
    expect(at('n_kyoto', day).intersection(bullet), isNotEmpty);
    // 평일에만 다니는 열차. 2026-11-20은 금요일, 11-22는 일요일이다
    expect(at('n_shinagawa_keikyu', day), contains('nt_evening_wing'));
    expect(at('n_shinagawa_keikyu', '2026-11-22'), isNot(contains('nt_evening_wing')));
  }, skip: skip);

  test('해만 아는 날짜는 그해의 모든 판과 견준다', () {
    // 名阪特急은 1961년 3월에 短絡線으로 길을 바꿨다
    List<RideLeg> way(String date) => ask('nt_meihan', 'n_osaka_uehommachi', 'n_kintetsu_nagoya', date).ways.single.legs;
    for (final (legs, year, kept) in [
      (way('1960-06-01'), '1961-XX-XX', true),
      (way('1965-01-01'), '1961-XX-XX', true),
      (way('1960-06-01'), '1965-XX-XX', false),
      (way('1965-01-01'), '1960-XX-XX', false),
    ]) {
      expect(trains.keeps('nt_meihan', legs, date: DateSpan.parse(year)), kept ? isNull : TrainRelease.offPath, reason: year);
    }
  }, skip: skip);

  test('나누기·이웃 고치기도 서지 않는 역에서 내리면 열차를 뗀다', () {
    final legs = ask('nt_nozomi', 'n_tokyo', 'n_kyoto').ways.single.legs;
    final ride = Ride(
      rideId: const RideId('r'),
      legs: legs,
      datasetVersion: 'v',
      createdAt: 1,
      updatedAt: 1,
      deviceId: 'd',
      dateInput: day,
      namedTrainId: const NamedTrainId('nt_nozomi'),
    );
    List<String?> split(String station, {required bool alight}) {
      final at = splittableStops(ride, network).stops.singleWhere((stop) => network.groupOf(stop.node) == network.groupOf(station)).index;
      var next = 0;
      final cut = splitRide(ride, network, cutAt: {at}, alightAtCuts: alight, nameOf: (node) => node, newId: () => 'new-${next++}', now: 9);
      return [for (final piece in (cut as CutDone).after) piece.namedTrainId?.value];
    }

    expect(split('n_shizuoka', alight: true), [null, null], reason: '静岡에는 서지 않는다');
    expect(split('n_shizuoka', alight: false), ['nt_nozomi', 'nt_nozomi']);
    expect(split('n_nagoya', alight: true), ['nt_nozomi', 'nt_nozomi']);

    // 이웃: 앞 기록의 끝을 통과에서 내림으로 고치면 뒤 기록의 앞 끝도 내림이 된다
    RideLeg leg(String from, String to) => RideLeg(
        seq: 0, lineId: legs.first.lineId, routeId: legs.first.routeId, fromNode: NodeId(from), toNode: NodeId(to), lineLabel: '', fromLabel: '', toLabel: '');
    Ride piece(String id, int seq, RideLeg leg, {bool from = true, bool to = true}) => Ride(
          rideId: RideId(id),
          legs: [leg],
          datasetVersion: 'v',
          createdAt: 1,
          updatedAt: 1,
          deviceId: 'd',
          dateInput: day,
          fromAlighted: from,
          toAlighted: to,
          journeyId: const RideId('a'),
          journeySeq: seq,
          namedTrainId: const NamedTrainId('nt_nozomi'),
        );
    List<String?> neighbor(String station) {
      final before = piece('a', 0, leg('n_tokyo', station), to: false);
      final after = piece('a', 0, leg('n_tokyo', station));
      final edits = journeyNeighborEdits(before, after, [after, piece('b', 1, leg(station, 'n_kyoto'), from: false)],
          groupOf: network.groupOf, now: 9, network: network);
      return [for (final (_, changed) in edits) changed.namedTrainId?.value];
    }

    expect(neighbor('n_shizuoka'), [null]);
    expect(neighbor('n_nagoya'), ['nt_nozomi']);
  }, skip: skip);

  test('은퇴한 열차 ID는 읽을 때만 옮긴다', () async {
    final data = network.data;
    expect(data.trains.map((train) => train.id), isNot(contains('nt_old')));
    final folder = Directory.systemTemp.createTempSync('noriori_redirect');
    addTearDown(() => folder.deleteSync(recursive: true));
    final copy = master.copySync('${folder.path}/master.sqlite');
    sqlite3.open(copy.path)
      ..execute("INSERT INTO id_redirect VALUES ('nt_old', 'named_train', 'redirect', 'nt_haruka')")
      ..close();
    final other = await attachPack((master: copy.path, names: names.absolute.path));
    addTearDown(other.close);
    final moved = NamedTrains.of(Network(await NetworkReader(other).read()));
    expect(moved.train('nt_old')?.id, 'nt_haruka');
    final way = moved.resolve('nt_old', 'n_kyoto', 'n_kansai_airport', date: DateSpan.parse(day)).initial!;
    expect(moved.keeps('nt_old', way.legs, date: DateSpan.parse(day)), isNull);
    expect(await PackReader(other).namedTrainNames(['nt_old']), {'nt_old': '하루카'});
  }, skip: skip);
}
