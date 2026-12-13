import 'dart:io';

import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 찾기는 일본어(한자·가나), 한국어, 영어로 된다. 검색어는 바인딩 값이라 SQL이나 FTS 문법이 되지 않는다. 판이 없으면 건너뛴다.
void main() {
  final master = File('../../build/master.sqlite');
  final names = File('../../build/names.sqlite');
  final skip = needsPack([master, names], '판이 없다');
  late UserDb db;
  late PackReader reader;

  setUpAll(() async {
    if (skip != null) return;
    db = UserDb(openDirect(File(':memory:')));
    await db.customStatement("ATTACH 'file:${master.absolute.path}?mode=ro&immutable=1' AS master");
    await db.customStatement("ATTACH 'file:${names.absolute.path}?mode=ro&immutable=1' AS names");
    reader = PackReader(db);
  });
  tearDownAll(() async {
    if (skip == null) await db.close();
  });

  Future<Set<String>> ids(String text) async => {for (final hit in await reader.search(text)) hit.id};

  test('열람 전용 역·노선도 찾고, 그 자리(계통·앞 역)를 안다', () async {
    final hits = await reader.search('稚内桟橋');
    final archive = [for (final hit in hits) if (hit.kind == 'archive') hit.id];
    expect(archive, isNotEmpty);
    final place = (await reader.archivePlaces(archive))[archive.first];
    expect(place?.routeId, 'r_soya_main_line');
    expect(await ids('왓카나이잔교'), contains(archive.first));
    final line = [for (final hit in await reader.search('安倍鉄道')) if (hit.kind == 'archive') hit.id];
    expect((await reader.archivePlaces(line))[line.single]?.node, isNotNull);
  }, skip: skip);

  test('한자·히라가나·가타카나·한국어·영어로 같은 역과 노선을 찾는다', () async {
    for (final text in ['大曽根', 'おおぞね', 'オオゾネ', '오조네', 'Ozone', 'ozone']) {
      expect(await ids(text), contains('n_ozone'), reason: text);
    }
    for (final text in ['三江線', '산코선', 'Sanko']) {
      expect(await ids(text), contains('l_sanko_line'), reason: text);
    }
  });

  test('한국어 음차의 쵸/초·죠/조는 어느 쪽으로 쳐도 찾는다', () async {
    for (final text in ['하마마츠쵸', '하마마츠초']) {
      expect(await ids(text), contains('n_hamamatsucho'), reason: text);
    }
  });

  test('같은 길이로 맞으면 지금 이름이 옛 이름보다 먼저다', () async {
    // 手取温泉의 옛 이름이 上野(かみの)다
    final hits = [for (final hit in await reader.search('上野')) hit.id];
    expect(hits, containsAll(['n_ueno', 'n_tedori_onsen']));
    expect(hits.indexOf('n_ueno'), lessThan(hits.indexOf('n_tedori_onsen')));
  });

  test('버스 구간의 통칭으로 찾으면 이어지는 기록 노선이 나온다', () async {
    for (final text in ['ゆとりーと', 'ゆとりーとライン', '유토리토', 'Yutorito']) {
      expect(await ids(text), contains('l_guideway_bus_shidami_line'), reason: text);
    }
  });

  test('지금 이어지는 노선 한정 이름은 지금 이름이다: 浜町アーケード가 맨 위', () async {
    for (final text in ['浜町アーケード', 'はまのまちあーけーど', '하마노마치아케이드', 'Hamano-machi Arcade', 'hamanomachi arcade']) {
      final hits = await reader.search(text);
      expect(hits.first.id, 'n_nishihamanomachi', reason: text);
      expect(hits.first.match, SearchMatchKind.current, reason: text);
      expect(hits.first.matchedOld, isFalse, reason: text);
      expect(hits.first.matchedLines, {'l_hotarujaya_branch_line'}, reason: text);
      expect(hits.first.matchedText, '하마노마치아케이드', reason: text);
    }
    // 노선 공통 지금 이름으로 맞으면 까닭이 없다
    final plain = (await reader.search('西浜町')).firstWhere((hit) => hit.id == 'n_nishihamanomachi');
    expect(plain.matchedText, isNull);
    expect(plain.matchedLines, isEmpty);
  }, skip: skip);

  test('검색어의 붙임표는 글자다: Nishi-는 Nishiu·Nishi에 맞지 않는다', () async {
    final found = await ids('Nishi-');
    expect(found, containsAll(['n_nishi_oi', 'n_nishi_ozu']));
    expect(found, isNot(contains('n_koboke')));
    expect(found, isNot(contains('n_nishi')));
    expect(found, isNot(contains('n_onishi')));
    // 붙임표를 빼고 쳐도 이름 쪽 붙임표를 건너뛰어 찾는다
    expect(await ids('Nishioi'), contains('n_nishi_oi'));
  }, skip: skip);

  test('로마자 검색어는 낱말 첫머리에서만 맞는다: Uryu는 Hōryūji·Kuzuryūko가 아니다', () async {
    final found = await ids('Uryu');
    expect(found, containsAll(['n_uryu', 'n_minamiuryu', 'n_shinuryu']));
    for (final id in ['n_horyuji', 'n_kuzuryuko', 'n_uzumasakoryuji']) {
      expect(found, isNot(contains(id)), reason: id);
    }
    // 지금 이름 전체가 맞는 역이 맨 위다
    expect((await reader.search('Uryu')).first.id, 'n_uryu');
    for (final text in ['Mt. Takao', 'Ozone', 'Sanko', 'Yutorito', 'Keikyu Main']) {
      expect(await ids(text), isNotEmpty, reason: text);
    }
    expect(await ids('Mt. Takao'), contains('n_takaosan'));
  }, skip: skip);

  test('옛 이름으로만 맞으면 까닭(옛 이름)을 앱 언어로 준다', () async {
    final tedori = (await reader.search('上野')).firstWhere((hit) => hit.id == 'n_tedori_onsen');
    expect(tedori.matchedOld, isTrue);
    expect(tedori.matchedText, isNotNull);
    expect((await reader.search('上野')).firstWhere((hit) => hit.id == 'n_ueno').matchedOld, isFalse);
    final yuen = (await reader.search('手取遊園')).single;
    expect((yuen.id, yuen.match, yuen.matchedText), ('n_tedori_onsen', SearchMatchKind.old, '테도리유엔'));
    final english = PackReader(db, languages: PackReader.englishFirst);
    expect((await english.search('手取遊園')).single.matchedText, 'Tedoriyuen');
    final line = (await reader.search('営団銀座線')).single;
    expect((line.id, line.matchedOld, line.matchedText), ('l_ginza_line', true, '에이단 긴자선'));
    final sakurajima = (await reader.search('西成線')).firstWhere((hit) => hit.id == 'l_sakurajima_line');
    expect(sakurajima.matchedOld, isTrue);
  }, skip: skip);

  test('별칭으로만 맞으면 까닭(별칭)을 준다. 지금 이름의 읽기·다른 언어로 맞으면 없다', () async {
    final yui = (await reader.search('ゆいレール')).single;
    expect((yui.id, yui.match, yui.matchedText), ('l_okinawa_urban_monorail_line', SearchMatchKind.alias, 'ゆいレール'));
    final yutori = (await reader.search('ゆとりーと')).firstWhere((hit) => hit.id == 'l_guideway_bus_shidami_line');
    expect(yutori.match, SearchMatchKind.alias);
    expect(yutori.matchedText, isNotNull);
    for (final text in ['大曽根', 'おおぞね', '오조네', 'Ozone']) {
      final hit = (await reader.search(text)).firstWhere((hit) => hit.id == 'n_ozone');
      expect((hit.match, hit.matchedText), (SearchMatchKind.current, null), reason: text);
    }
  }, skip: skip);

  test('상한은 순위를 매긴 뒤에 자른다: 짧은 검색어도 이름 전체가 맞는 역이 맨 위', () async {
    final hits = await reader.search('上野', limit: 3);
    expect(hits, hasLength(3));
    expect(hits.first.id, 'n_ueno');
    expect([for (final hit in hits) hit.id], isNot(contains('n_tedori_onsen')));
  }, skip: skip);

  test('SQL·FTS 문법이 든 검색어도 오류 없이 글자로만 찾는다', () async {
    for (final text in [
      "' OR 1=1 --",
      '"; DROP TABLE ride; --',
      'a" OR "b',
      'NEAR(大 曽)',
      '大曽根*',
      'text:大曽根',
      '大曽根 OR 三江線',
      '^大',
      '(',
      '"',
      '\u0000',
    ]) {
      await expectLater(reader.search(text), completes, reason: text);
    }
    expect(await ids('大曽根 OR 三江線'), isEmpty);
    expect(await ids("' OR 1=1 --"), isEmpty);
  });
}
