import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 앱에 실린 판에서 역에 서는 열차를 묶는 회사 (DESIGN §8.5).
void main() {
  final master = File('../../apps/noriori/assets/pack/master.sqlite');
  final skip = needsPack([master], '앱에 실을 판이 없다');
  late UserDb db;
  late Network network;
  late DateSpan day;

  setUpAll(() async {
    if (skip != null) return;
    db = UserDb(openDirect(File(':memory:')));
    await db.customStatement("ATTACH 'file:${master.absolute.path}?mode=ro&immutable=1' AS master");
    network = Network(await NetworkReader(db).read());
    day = DateSpan.parse(network.data.asOf!);
  });
  tearDownAll(() async {
    if (skip == null) await db.close();
  });

  test('역에 서는 모든 열차에 회사가 있다. 남의 선로를 잠깐 지나는 열차는 가장 길게 달리는 회사의 것이다', () {
    final trains = NamedTrains.of(network);
    final known = {for (final operator in network.data.operators) operator.id};
    String? at(String node, String id) => trains.operatorAtStation(trains.train(id)!, node, date: day);
    var seen = 0;
    for (final node in {for (final train in network.data.trains) for (final edition in train.editions) for (final path in edition.paths) for (final stop in path.stops) stop.node}) {
      for (final stop in trains.trainsAtStation(node, date: day)) {
        expect(known, contains(trains.operatorAtStation(stop.train, node, date: day)), reason: '$node ${stop.train.id}');
        seen++;
      }
    }
    expect(seen, greaterThan(1000));

    // 선로 주인이 JR이 아니고 절반이 안 되면 옮긴다
    expect(at('n_kanazawa', 'nt_noto_kagaribi'), 'o_jr_west');
    expect(at('n_kanazawa', 'nt_hanayome_noren'), 'o_jr_west');
    expect(at('n_kanazawa', 'nt_ainokaze_liner'), 'o_ainokaze_toyama_railway');
    expect(at('n_izukyu_shimoda', 'nt_odoriko'), 'o_jr_east');
    // JR끼리는 그 역의 회사이고, 경계역은 경로의 앞쪽이다
    expect(at('n_tokyo', 'nt_nozomi'), 'o_jr_central');
    expect(at('n_hakata', 'nt_nozomi'), 'o_jr_west');
    expect(at('n_shin_osaka', 'nt_nozomi'), 'o_jr_central');
    // 절반을 넘게 달리는 회사는 옮기지 않는다
    expect(at('n_tobu_nikko', 'nt_spacia_nikko'), 'o_tobu_railway');
    expect(at('n_shinjuku', 'nt_spacia_nikko'), 'o_jr_east');
  }, skip: skip);
}
