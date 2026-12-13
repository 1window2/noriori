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

  group('옮긴 역과 그날 아직 열지 않은 역의 이름 (10-2회차 C2)', () {
    late UserDb db;
    late PackReader reader;
    setUpAll(() async {
      if (skip != null) return;
      db = UserDb(openDirect(File(':memory:')));
      await db.customStatement("ATTACH 'file:${master.absolute.path}?mode=ro&immutable=1' AS master");
      await db.customStatement("ATTACH 'file:${names.absolute.path}?mode=ro&immutable=1' AS names");
      reader = PackReader(db, languages: const ['ja']);
    });
    tearDownAll(() async {
      if (skip == null) await db.close();
    });

    test('옮기기 전 날짜 화면의 이전 표시는 지금 이름이 아니라 옮긴 날의 새 역 이름이다', () async {
      // 1970 京津線의 浜大津 → 1981 浜大津(지금 びわ湖浜大津). 이름이 같아 관계가 보이므로 표시하지 않는다. 전에는 「びわ湖浜大津로 이전」이었다
      expect(await reader.movedNotes(['n_hamaotsu'], lineId: 'l_keishin_line', date: '1970-06-01'), isEmpty);
      // 1952 京急本線 湘南富岡 → 1955 湘南富岡(지금 京急富岡). 전에는 「京急富岡로 이전」이었다
      expect(await reader.movedNotes(['n_keikyu_tomioka_old'], lineId: 'l_keikyu_main_line', date: '1952-06-01'), isEmpty);
      // 이름이 다르면 옮긴 날 이름으로 적는다: 1993 羽田(지금 天空橋), 1956 近畿日本四日市(지금 近鉄四日市), 1985 新逗子(지금 逗子・葉山)
      expect(await reader.movedNotes(['n_haneda_airport_keikyu_old'], lineId: 'l_keikyu_airport_line', date: '1992-01-01'),
          {'n_haneda_airport_keikyu_old': (name: '羽田', year: '1993')});
      expect(await reader.movedNotes(['n_suwa_kintetsu'], lineId: 'l_nagoya_line', date: '1955-06-01'),
          {'n_suwa_kintetsu': (name: '近畿日本四日市', year: '1956')});
      expect(await reader.movedNotes(['n_keihin_zushi'], lineId: 'l_zushi_line', date: '1984-06-01'),
          {'n_keihin_zushi': (name: '新逗子', year: '1985')});
    }, skip: skip);

    test('옮긴 뒤 날짜는 그날 이름, 날짜 모름은 지금 이름이다 (화면에 그 역이 적힌 이름)', () async {
      expect(await reader.movedNotes(['n_keihin_zushi'], lineId: 'l_zushi_line', date: '2000-06-01'),
          {'n_keihin_zushi': (name: '新逗子', year: '1985')});
      expect(await reader.movedNotes(['n_keihin_zushi'], lineId: 'l_zushi_line'), {'n_keihin_zushi': (name: '逗子・葉山', year: '1985')});
      expect(await reader.movedNotes(['n_hamaotsu'], lineId: 'l_keishin_line'), {'n_hamaotsu': (name: 'びわ湖浜大津', year: '1981')});
      // 날짜 모름의 京急富岡（旧）은 지금 京急富岡과 「（旧）」만 달라 그대로 표시하지 않는다
      expect(await reader.movedNotes(['n_keikyu_tomioka_old'], lineId: 'l_keikyu_main_line'), isEmpty);
    }, skip: skip);

    test('역마다 다른 날의 이름·일본어 이름·읽기를 한 번에 읽는다', () async {
      final ko = PackReader(db);
      final on = await ko.nodeNamesOn(
        {'n_keikyu_tomioka': '1955-12-01', 'n_biwako_hamaotsu': '1981-04-12'},
        lineId: 'l_keikyu_main_line',
      );
      expect(on.japanese, {'n_keikyu_tomioka': '湘南富岡', 'n_biwako_hamaotsu': '浜大津'});
      expect(on.names['n_keikyu_tomioka'], (await ko.nodeNames(['n_keikyu_tomioka'], lineId: 'l_keikyu_main_line', date: '1955-12-01'))['n_keikyu_tomioka']);
      expect(on.names['n_keikyu_tomioka'], isNot((await ko.nodeNames(['n_keikyu_tomioka']))['n_keikyu_tomioka']));
      expect(on.readings['n_keikyu_tomioka'], 'しょうなんとみおか');
      expect((await ko.nodeNamesOn(const {})).names, isEmpty);
    }, skip: skip);
  });
}
