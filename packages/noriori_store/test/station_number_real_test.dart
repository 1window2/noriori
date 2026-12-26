import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 실제 판의 역 번호 (DESIGN §2.7 「역 번호」): 꼴, 옛 번호, 승강장, 계통이 매긴 번호, 번호와 이어 그릴 기호 그림.
void main() {
  final master = File('../../build/master.sqlite');
  final names = File('../../build/names.sqlite');
  final skip = needsPack([master, names], '판이 없다');
  late UserDb db;
  late Network network;
  late RouteMarks marks;

  setUpAll(() async {
    if (skip != null) return;
    db = UserDb(openDirect(File(':memory:')));
    await db.customStatement("ATTACH 'file:${master.absolute.path}?mode=ro&immutable=1' AS master");
    await db.customStatement("ATTACH 'file:${names.absolute.path}?mode=ro&immutable=1' AS names");
    network = Network(await NetworkReader(db).read());
    marks = await PackReader(db).routeMarks();
  });
  tearDownAll(() async {
    if (skip == null) await db.close();
  });

  List<String> on(String node, {String? day, String? line, String? service}) =>
      [for (final row in network.stationNumbers(node, day: day, lineId: line, serviceId: service)) row.text];

  test('회사가 적는 글자 그대로: 0 채움, JR-, 접미, 숫자만', () {
    expect(on('n_fukuiguchi', line: 'l_mikuni_awara_line'), ['E3']);
    expect(on('n_kizu', line: 'l_katamachi_line'), ['JR-H18']);
    expect(on('n_fuseishi', line: 'l_kotohira_line'), ['K04A']);
    expect(on('n_showamachidori', line: 'l_nagasaki_tram_main_line'), ['13A']);
    expect(on('n_miyazu', line: 'l_miyafuku_line'), ['14']);
    final row = network.stationNumbers('n_kizu', lineId: 'l_katamachi_line').single;
    expect((row.lead, row.symbol, row.body, row.ord, row.suffix), ('JR', 'H', '18', 18, null));
  }, skip: skip);

  test('번호가 바뀐 역은 그날의 번호', () {
    expect(on('n_honancho', day: '2010-01-01'), ['m03']);
    expect(on('n_honancho'), ['Mb03']);
    expect(on('n_honancho', day: '2000-01-01'), isEmpty);
  }, skip: skip);

  test('승강장마다 다른 번호와 계통이 매긴 번호', () {
    expect({for (final row in network.stationNumbers('n_kamiyacho_hiroden')) row.platform: row.text}, {'東': 'M07', '西': 'M08'});
    expect(on('n_takanawa_gateway', service: 's_yamanote_loop'), ['JY26']);
    expect(marks.service('s_kagoshima_1', day: '2017-01-01')?.code, '1');
    expect(marks.service('s_kagoshima_1', day: '2020-01-01')?.code, 'I');
  }, skip: skip);

  test('견본 번호가 든 名鉄의 기호는 번호와 이어 그릴 때 번호 칸 없는 그림을 쓴다', () {
    final emblem = marks.line('l_nagoya_main_line')!.emblem!;
    expect((emblem.vector, emblem.combineVector, emblem.numberVector), ('real/o_meitetsu/NH', 'a/o_meitetsu/NH', 'a/o_meitetsu/NH'));
    expect(on('n_meitetsu_nagoya', line: 'l_nagoya_main_line'), ['NH36']);
    expect(marks.line('l_midosuji_line')!.emblem!.combineVector, isNull);
  }, skip: skip);
}
