import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 수동 선택 화면(ManualMatchScreen)의 노선 후보 차례를 앱이 싣는 팩(build/pack-master.sqlite)으로 본다 (DESIGN §10.2).
/// 「JR東日本,中央線,東京,高尾」에서 오사카 메트로 中央線(이름만 맞음, 역 0, 회사 다름)이 JR 中央本線보다 앞에 왔다
/// (iOS 시뮬레이터 v2 재검증 2026-12-16).
void main() {
  final masterFile = File('../../build/pack-master.sqlite');
  final namesFile = File('../../build/names.sqlite');
  final skip = needsPack([masterFile, namesFile], '팩이 없다');

  late Network network;
  late ImportNames names;

  setUpAll(() async {
    if (skip != null) return;
    final dir = masterFile.absolute.parent.path;
    final db = UserDb(openDirect(File(':memory:')));
    await db.customStatement("ATTACH 'file:$dir/names.sqlite?mode=ro&immutable=1' AS names");
    await db.customStatement("ATTACH 'file:$dir/pack-master.sqlite?mode=ro&immutable=1' AS master");
    network = Network(await NetworkReader(db).read());
    names = await PackReader(db).importNames();
    await db.close();
  });

  CsvRide ride(String line) => parseNoritsubushiCsv('会社名,路線名,乗車開始駅,乗車終了駅,乗車キロ,乗車日\r\n$line\r\n').rides.single;

  test('JR東日本,中央線,東京,高尾: JR 中央本線이 1순위이고 오사카 메트로 中央線보다 위다', () {
    final candidates = CsvMatcher(network, names).routeCandidates(ride('JR東日本,中央線,東京,高尾,53.1,0000-00-00'));
    final jr = candidates.indexOf('r_chuo_main_line');
    final osaka = candidates.indexOf('r_osaka_metro_chuo_line');
    expect(jr, 0, reason: '$candidates');
    expect(osaka, greaterThan(jr), reason: '$candidates');
  }, skip: skip);

  test('오사카 메트로 中央線 행은 그대로 오사카 메트로 中央線이 1순위다', () {
    final candidates = CsvMatcher(network, names).routeCandidates(ride('大阪市高速電気軌道,中央線,本町,森ノ宮,2.4,0000-00-00'));
    expect(candidates.first, 'r_osaka_metro_chuo_line', reason: '$candidates');
    expect(candidates.indexOf('r_chuo_main_line'), anyOf(-1, greaterThan(0)));
  }, skip: skip);

  test('회사도 역도 가리지 못하면 이름이 꼭 맞는 계통이 먼저다', () {
    final candidates = CsvMatcher(network, names).routeCandidates(ride('모르는회사,中央線,없는역,없는역,1.0,0000-00-00'));
    expect(candidates.first, 'r_osaka_metro_chuo_line', reason: '$candidates');
  }, skip: skip);
}
