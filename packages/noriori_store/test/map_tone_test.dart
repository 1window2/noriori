import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 지도의 JR·그 밖 색 갈래 (DESIGN §7.2). 탄 구간의 노선은 기록 캐시에서, 회사는 실제 판에서 본다.
void main() {
  group('탄 구간의 노선', () {
    late Directory scratch;
    late UserDb db;
    late RecordStore store;

    setUp(() {
      scratch = Directory.systemTemp.createTempSync('map_tone');
      db = UserDb(openDirect(File('${scratch.path}/user.sqlite')));
      store = RecordStore(db, interpreter: StubInterpreter(), now: () => 1764700000000);
      addTearDown(() async {
        await db.close();
        scratch.deleteSync(recursive: true);
      });
    });

    // 시험용 해석기는 탑승 구간 순번을 그대로 구간 번호로 쓴다
    Ride ride(String id, List<String> lines) {
      final base = sampleRide(id, legs: lines.length);
      return Ride(
        rideId: base.rideId,
        datasetVersion: base.datasetVersion,
        createdAt: base.createdAt,
        updatedAt: base.updatedAt,
        deviceId: base.deviceId,
        legs: [
          for (final (seq, leg) in base.legs.indexed)
            RideLeg(
              seq: leg.seq,
              lineId: LineId(lines[seq]),
              routeId: leg.routeId,
              fromNode: leg.fromNode,
              toNode: leg.toNode,
              lineLabel: leg.lineLabel,
              fromLabel: leg.fromLabel,
              toLabel: leg.toLabel,
            ),
        ],
      );
    }

    test('구간마다 그 구간을 지난 기록의 노선을 모은다', () async {
      await store.apply(Change(before: const [], after: [ride('r1', ['l_jr', 'l_other']), ride('r2', ['l_other'])]));
      final lines = await RecordQueries(db).watchRiddenEdgeLines(today: '2100-01-01').first;
      expect(lines, {
        0: {'l_jr', 'l_other'},
        1: {'l_other'},
      });
    });
  });

  group('실제 판', () {
    final master = File('../../build/master.sqlite');
    final skip = needsPack([master], '판이 없다');
    const today = '2026-12-14';
    late Network network;

    setUpAll(() async {
      if (skip != null) return;
      final db = UserDb(openDirect(File(':memory:')));
      await db.customStatement("ATTACH 'file:${master.absolute.path}?mode=ro&immutable=1' AS master");
      network = Network(await NetworkReader(db).read());
      await db.close();
    });

    /// 오늘 두 노선이 함께 맡은 구간.
    List<String> shared(String a, String b) {
      final on = <String, Set<String>>{};
      for (final attr in network.data.attrs) {
        if ((attr.lineId == a || attr.lineId == b) && stateOnDay(today, attr.period) == PeriodState.yes) {
          (on[attr.edgeId] ??= {}).add(attr.lineId);
        }
      }
      return [for (final MapEntry(:key, :value) in on.entries) if (value.length == 2) key];
    }

    for (final (jr, other, name) in const [
      ('l_hakubi_line', 'l_ibara_line', '伯備線·井原鉄道'),
      ('l_kansai_airport_line', 'l_nankai_airport_line', '関西空港線·南海空港線'),
      ('l_nanao_line', 'l_nanao_line_noto', '七尾線·のと鉄道'),
    ]) {
      test('함께 쓰는 선로는 탄 노선의 색이고 둘 다 탔으면 JR이다 ($name)', () {
        final edges = shared(jr, other);
        expect(edges, isNotEmpty);
        for (final edge in edges) {
          expect(edgeTone(network, edge, day: today, rode: {jr}), RailTone.jr, reason: edge);
          expect(edgeTone(network, edge, day: today, rode: {other}), RailTone.other, reason: edge);
          expect(edgeTone(network, edge, day: today, rode: {jr, other}), RailTone.jr, reason: edge);
        }
      }, skip: skip);
    }

    test('3섹 전환 구간은 넘기기 전 해는 녹색, 뒤로는 파랑이다 (信越本線 → しなの鉄道 1997-10-01)', () {
      final edges = {
        for (final attr in network.data.attrs)
          if (attr.lineId == 'l_shinano_railway_line') attr.edgeId,
      };
      expect(edges, isNotEmpty);
      for (final edge in edges) {
        expect(edgeTone(network, edge, day: mapToneDay(today: today, year: 1996)), RailTone.jr, reason: edge);
        expect(edgeTone(network, edge, day: mapToneDay(today: today, year: 1997)), RailTone.other, reason: edge);
        expect(edgeTone(network, edge, day: today), RailTone.other, reason: edge);
      }
    }, skip: skip);

    test('분모 밖 연결선(松田連絡線)만 지나는 구간은 그 회사 색이다', () {
      final edges = {
        for (final attr in network.data.attrs)
          if (attr.lineId == 'l_matsuda_connecting_line') attr.edgeId,
      };
      expect(edges, isNotEmpty);
      for (final edge in edges) {
        expect(edgeTone(network, edge, day: today, rode: const {'l_matsuda_connecting_line'}), RailTone.other, reason: edge);
      }
    }, skip: skip);
  });
}
