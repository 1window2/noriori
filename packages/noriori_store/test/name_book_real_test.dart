import 'dart:io';

import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 노선 이름표는 지금 이름을 고른다. 기간이 끝난 옛 이름 행은 지금 이름이 없을 때만 쓴다. 판이 없으면 건너뛴다.
void main() {
  final master = File('../../build/master.sqlite');
  final names = File('../../build/names.sqlite');
  final skip = needsPack([master, names], '판이 없다');

  test('옛 노선 이름(小本線·大阪市営地下鉄御堂筋線)이 아니라 지금 이름 (감사 3회차 tohoku_2-007)', () async {
    final db = UserDb(openDirect(File(':memory:')));
    await db.customStatement("ATTACH 'file:${master.absolute.path}?mode=ro&immutable=1' AS master");
    await db.customStatement("ATTACH 'file:${names.absolute.path}?mode=ro&immutable=1' AS names");
    final book = await PackReader(db, languages: const ['ja']).nameBook();
    await db.close();
    expect(book.lines['l_iwaizumi_line'], '岩泉線');
    expect(book.lines['l_midosuji_line'], 'Osaka Metro御堂筋線');
    expect(book.lines['l_uemachi_line'], '阪堺電気軌道上町線');
  }, skip: skip);

  test('날짜를 고르면 그날의 노선 이름이다', () async {
    final db = UserDb(openDirect(File(':memory:')));
    await db.customStatement("ATTACH 'file:${master.absolute.path}?mode=ro&immutable=1' AS master");
    await db.customStatement("ATTACH 'file:${names.absolute.path}?mode=ro&immutable=1' AS names");
    final book = await PackReader(db, languages: const ['ja']).nameBook();
    await db.close();
    expect(book.on('1955-06-01').lines['l_sakurajima_line'], '西成線');
    expect(book.on('1961-04-25').lines['l_sakurajima_line'], '桜島線');
    expect(book.on('2000-06-01').lines['l_ginza_line'], '営団銀座線');
    expect(book.on('2010-06-01').lines['l_ginza_line'], book.lines['l_ginza_line']);
    expect(book.on('1955-06-01').lines['l_tokaido_main_line'], book.lines['l_tokaido_main_line']);
    expect(identical(book.on(null), book), isTrue);
  }, skip: skip);

  test('노선 전체가 다른 노선에 속했던 날은 그때 속한 노선의 그날 이름 (10-2회차 D2)', () async {
    final db = UserDb(openDirect(File(':memory:')));
    await db.customStatement("ATTACH 'file:${master.absolute.path}?mode=ro&immutable=1' AS master");
    await db.customStatement("ATTACH 'file:${names.absolute.path}?mode=ro&immutable=1' AS names");
    final book = await PackReader(db, languages: const ['ja']).nameBook();
    await db.close();
    expect(book.on('1980-01-01').lines['l_ekimae_line'], book.on('1980-01-01').lines['l_sambashi_line']);
    expect(book.on('1980-01-01').lines['l_ekimae_line'], '土佐電気鉄道桟橋線');
    expect(book.on('2010-01-01').lines['l_ekimae_line'], '土佐電気鉄道駅前線');
    expect(book.on('1960-01-01').lines['l_akabane_line'], book.on('1960-01-01').lines['l_yamanote_line']);
    expect(book.on('1980-01-01').lines['l_akabane_line'], book.lines['l_akabane_line']);
    // 구간만 속했던 노선(大阪環状線 大阪~西九条 = 西成線 ~1961)은 노선 전체 이름을 빌리지 않는다
    expect(book.on('1955-06-01').lines['l_osaka_loop_line'], book.lines['l_osaka_loop_line']);
  }, skip: skip);

  test('일본어판 역 읽기는 한자가 섞인 이름에만 단다 (가나뿐인 이름은 읽기가 이름 그대로)', () async {
    final db = UserDb(openDirect(File(':memory:')));
    await db.customStatement("ATTACH 'file:${master.absolute.path}?mode=ro&immutable=1' AS master");
    await db.customStatement("ATTACH 'file:${names.absolute.path}?mode=ro&immutable=1' AS names");
    final readings = await PackReader(db, languages: const ['ja']).nodeReadings(
      ['n_tamagawa_osaka_metro', 'n_gala_yuzawa', 'n_higashino_danchi', 'n_shima_isobe'],
    );
    await db.close();
    expect(readings['n_tamagawa_osaka_metro'], 'たまがわ');
    expect(readings['n_gala_yuzawa'], 'がーらゆざわ');
    expect(readings['n_higashino_danchi'], 'ひがしのだんち');
    expect(readings['n_shima_isobe'], 'しまいそべ');
  }, skip: skip);
}
