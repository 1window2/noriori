import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/journey_fill_runner.dart';
import 'package:noriori/features/record/controller/ride_filter.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import 'real_pack_rig.dart';

/// 1.0.4가 쓴 기록을 올린 뒤의 목록 (DESIGN §6.1 옛 기록 채움).
///
/// `fixtures/backup_1_0_4.json`은 1.0.4의 명령(역 선택기 저장·여러 노선 한 번에 기록·기록 나누기·구간 끄고 켜기·여정·삭제)으로 만든
/// 시험 기록의 백업이다. 따로 남긴 기록과 한 번에 기록을 각각 나누지 않은 것, 한 번 나눈 것, 두 번 나눈 것이 들어 있다.
void main() {
  final usual = RealPack.now;
  tearDown(() => RealPack.now = usual);

  test('한 번에 기록만 묶이고, 여러 번 나눈 기록과 한 번에 켠 구간은 따로 남는다. 내용과 시각은 그대로다', skip: noPack, () async {
    // 기록을 만든 다음 날 올린다. 휴지통의 조각과 가운데 기록을 아직 되살릴 수 있어 사슬을 잇는다
    RealPack.now = DateTime.utc(2026, 11, 21, 3).millisecondsSinceEpoch;
    final rig = await RealPack.open();
    addTearDown(rig.close);
    final old = BackupFile.decode(File('test/fixtures/backup_1_0_4.json').readAsStringSync(), upgradeTo: userSchemaVersion).contents;
    await rig.session.records.merge(old);
    await runJourneyFill(rig.session.records, rig.network);

    final rows = await rig.session.records.snapshot();
    expect(rows.rides, hasLength(old.rides.length));
    final was = {for (final ride in old.rides) ride.rideId: ride};
    for (final ride in rows.rides) {
      expect(ride.updatedAt, was[ride.rideId]!.updatedAt);
      expect(sameRecordContent(ride.inJourney(null, null), was[ride.rideId]!), isTrue, reason: ride.id);
    }

    // 노드 ID의 앞머리 `n_`를 뗀다
    String span(RideSummary ride) => '${ride.fromNode!.substring(2)}>${ride.toNode!.substring(2)}';
    final list = await RecordQueries(rig.session.db).watchRides().first;
    final units = arrangeRides(list, const RideQuery(sort: RideSort(descending: false)),
        tonesOf: (_) => const {}, groupOf: (node) => journeyGroupOf(rig.network, node)).units;
    expect([
      for (final unit in units)
        if (unit case JourneyUnit(:final journey)) (journey.shape.kind, [for (final ride in journey.members) span(ride)].join(' ')),
    ], [
      (JourneyShapeKind.ok, 'yokohama>tokyo tokyo>omiya'),
      (
        JourneyShapeKind.ok,
        'tachikawa>nakano nakano_tokyo_metro>monzen_nakacho_tokyo_metro monzen_nakacho_tokyo_metro>nishi_funabashi_tokyo_metro nishi_funabashi>chiba',
      ),
      (JourneyShapeKind.ok, 'kobe>maya maya>nishinomiya nishinomiya>osaka osaka>tennoji tennoji>nara'),
      // 구간 하나를 끈 묶음. 끈 조각은 휴지통에 있다
      (JourneyShapeKind.gap, 'hiroshima>iwakuni iwakuni>kushigahama kushigahama>kagawa_sanyo_main hon_yura>shimonoseki'),
      // 여정을 푼 묶음
      (JourneyShapeKind.ok, 'kobe>osaka osaka>tennoji tennoji>wakayama'),
      // 가운데 기록을 지운 묶음
      (JourneyShapeKind.gap, 'yokohama_tokyu_railways>shibuya_tokyu_railways ikebukuro_tobu>kawagoe_tobu'),
    ]);
    expect({
      for (final unit in units)
        if (unit case SingleUnit(:final ride)) span(ride),
    }, {
      'shinjuku>shibuya',
      // 한 번 나눔
      'osaka>settsu_tonda', 'settsu_tonda>kyoto',
      // 두 번 나눔
      'hakata>fukkodaimae', 'fukkodaimae>orio', 'orio>kokura_old',
      // 구간 두 번 끔
      'nagoya>biwajima', 'kiyosu>owari_ichinomiya', 'kisogawa>gifu',
      // 나중에 여정으로 묶고 두 번 나눔
      'mito>katsuta', 'katsuta>omika', 'omika>hitachi',
      // 노선 하나짜리 한 번에 기록을 두 번 나눔
      'okayama>joto_sanyo_main', 'joto_sanyo_main>aioi', 'aioi>himeji',
      // 노선 상세에서 한 번에 켬
      'mojiko>sendai_hisatsu_orange', 'sendai_hisatsu_orange>kagoshima',
    });
    // 1.0.4는 이 기록 모두를 온전한 기록으로 보였다. 올렸다고 「확인 필요」가 새로 붙지 않는다
    expect(list, hasLength(37));
    expect([for (final ride in list) if (ride.status != ResolveStatus.ok) ride.rideId], isEmpty);
    expect([for (final unit in units) if (unit case JourneyUnit(:final journey) when journey.shape.needsReview) journey.key], isEmpty);
    expect(await rig.session.records.fillOldJourneys((node) => journeyGroupOf(rig.network, node)), 0);
  });

  test('되살릴 수 있는 날이 지난 뒤에 올리면 휴지통의 기록으로 잇던 곳은 묶이지 않는다. 휴지통을 거치지 않는 묶음은 같다', skip: noPack, () async {
    RealPack.now = DateTime.utc(2026, 12, 25, 3).millisecondsSinceEpoch;
    final rig = await RealPack.open();
    addTearDown(rig.close);
    await rig.session.records
        .merge(BackupFile.decode(File('test/fixtures/backup_1_0_4.json').readAsStringSync(), upgradeTo: userSchemaVersion).contents);
    await runJourneyFill(rig.session.records, rig.network);
    final list = await RecordQueries(rig.session.db).watchRides().first;
    final sizes = <String, int>{};
    for (final ride in list) {
      if (ride.journeyId case final journey?) sizes[journey.value] = (sizes[journey.value] ?? 0) + 1;
    }
    expect(sizes.values.toList()..sort(), [2, 3, 3, 4, 5]);
  });
}
