import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 이름 규칙(docs/rules/service-name.md)으로 뺀 계통과 이름을 바꾼 계통의 ID를 적어 둔 옛 기록이 그대로 열리는가.
void main() {
  final master = File('../../build/master.sqlite');
  final names = File('../../build/names.sqlite');
  final skip = needsPack([master, names], '판이 없다');

  late UserDb db;
  late PackReader reader;
  late Network network;

  setUpAll(() async {
    if (skip != null) return;
    db = UserDb(openDirect(File(':memory:')));
    await db.customStatement("ATTACH 'file:${master.absolute.path}?mode=ro&immutable=1' AS master");
    await db.customStatement("ATTACH 'file:${names.absolute.path}?mode=ro&immutable=1' AS names");
    reader = PackReader(db);
    network = Network(await NetworkReader(db).read());
  });

  tearDownAll(() async {
    if (skip == null) await db.close();
  });

  // (계통, 탄 역, 내린 역, 날, 목록에 보일 계통 이름, 경로에서 고른 계통으로 남는가)
  const gone = 'gone';
  for (final (service, from, to, day, name, kept) in [
    // 검색어가 되거나 구간 계통 둘로 나뉘거나 정식 노선과 같아져 뺀 계통
    ('s_chuo_east', 'n_takao', 'n_kobuchizawa', '2026-11-01', gone, false),
    ('s_yosan_matsuyama_uwajima', 'n_matsuyama', 'n_uwajima', '2026-11-01', gone, false),
    ('s_fukuen_fukuyama_miyoshi', 'n_fukuyama', 'n_miyoshi', '2026-11-01', gone, false),
    ('s_ako_aioi_okayama', 'n_aioi', 'n_okayama', '2026-11-01', gone, false),
    ('s_tobu_isesaki_north', 'n_kazo', 'n_ota_tobu', '2026-11-01', gone, false),
    // 이름만 바뀐 계통
    ('s_shiomibashi', 'n_shiomibashi', 'n_kishinosato_tamade', '2026-11-01', '난카이 고야선 (시오미바시–키시노사토타마데)', true),
    ('s_hanasaki', 'n_kushiro_nemuro_main', 'n_nemuro', '2026-11-01', '네무로 본선 (쿠시로–네무로)', true),
    ('s_yamagata_line', 'n_fukushima_ou_main', 'n_shinjo_ou_main', '2026-11-01', '오우 본선 (후쿠시마–신조)', true),
    // 그 이름의 첫 판보다 앞의 날. 목록에는 새 이름, 경로에서는 정식 노선이다
    ('s_yamagata_line', 'n_fukushima_ou_main', 'n_yamagata', '2010-05-01', '오우 본선 (후쿠시마–신조)', false),
    ('s_hanasaki', 'n_kushiro_nemuro_main', 'n_nemuro', '2010-05-01', '네무로 본선 (쿠시로–네무로)', false),
  ]) {
    test('$service $day: 구간·거리는 그대로이고 ${name == gone ? '정식 노선으로' : '새 이름으로'} 보인다', () async {
      final journey = findJourney(network, from, to, date: DateSpan.parse(day), today: '2026-12-21')!;
      Ride ride(String id, String? service) => Ride(
            rideId: RideId(id),
            serviceId: service == null ? null : ServiceId(service),
            legs: [
              for (final (seq, leg) in journey.legs.indexed)
                RideLeg(
                  seq: seq,
                  lineId: LineId(leg.lineId),
                  routeId: RouteId(leg.routeId),
                  fromNode: NodeId(leg.from),
                  toNode: NodeId(leg.to),
                  lineLabel: leg.lineId,
                  fromLabel: leg.from,
                  toLabel: leg.to,
                  shownServiceId: service,
                ),
            ],
            dateInput: day,
            datasetVersion: 'old',
            createdAt: 1,
            updatedAt: 1,
            deviceId: 'd',
          );
      final interpreter = RideInterpreter(network);
      final old = interpreter.ride(ride('a', service));
      final plain = interpreter.ride(ride('b', null));
      expect(old.status, ResolveStatus.ok);
      expect([for (final hit in old.edges) hit.edge], [for (final hit in plain.edges) hit.edge]);
      expect((old.km10, old.km10! > 0), (plain.km10, true));

      final row = RideSummary(
        rideId: const RideId('a'),
        status: ResolveStatus.ok,
        lineLabel: '저장된 노선',
        fromLabel: 'a',
        toLabel: 'b',
        lineId: journey.legs.first.lineId,
        fromNode: from,
        toNode: to,
        dateInput: day,
        serviceId: ServiceId(service),
      );
      final named = (await reader.currentNames([row])).single;
      expect(named.serviceName, name == gone ? isNull : name);
      expect(named.lineLabel, isNot('저장된 노선'));
      expect(network.resolveId(service).fate, name == gone ? IdFate.tombstone : isNot(IdFate.tombstone));

      final calls = [
        for (var i = 0; i + 1 < journey.legs.length; i++)
          judgeBoundary(network, journey.legs[i], journey.legs[i + 1],
              linksA: await reader.routeLinks(journey.legs[i].routeId), linksB: await reader.routeLinks(journey.legs[i + 1].routeId), day: journey.day),
      ];
      final marks = legMarks(network, journey, calls, picks: [for (final _ in journey.legs) service], marks: await reader.routeMarks());
      expect({for (final m in marks) m.serviceId}, kept ? {service} : isNot(contains(service)));
      for (final m in marks) {
        expect(m.serviceId ?? m.shownLineId, isNotNull);
      }
    }, skip: skip);
  }

  // 회사와 승객이 줄여 부르는 이름, 전각 숫자. 색인 표가 아니라 앱의 찾기로 본다(색인에 있어도 이름과 맞지 않으면 결과에서 빠진다)
  for (final (word, kind, id) in [
    ('広電1号線', 'service', 's_hiroden_1'),
    ('広電１号線', 'service', 's_hiroden_1'),
    ('伊予鉄1号線', 'service', 's_iyotetsu_1'),
    ('松山市内線', 'service', 's_iyotetsu_1'),
    ('長崎電軌', 'service', 's_nagasaki_1'),
    ('都営浅草線', 'line', 'l_asakusa_line'),
    ('函館線', 'line', 'l_hakodate_main_line'),
    ('日豊線', 'line', 'l_nippo_main_line'),
  ]) {
    test('「$word」로 찾으면 $id가 나온다', () async {
      final hits = await reader.search(word);
      expect([for (final hit in hits) (hit.kind, hit.id)], contains((kind, id)));
    }, skip: skip);
  }
}
