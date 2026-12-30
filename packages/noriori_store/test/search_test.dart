import 'dart:io';

import 'package:noriori_core/noriori_core.dart' show SearchMatcher;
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

  test('사슬로 이어진 열람 전용 역도 지도에 있는 역을 안다', () async {
    final rows = await db.customSelect('SELECT id, after_id, before_id FROM master.archive_stop').get();
    final own = {for (final row in rows) row.read<String>('id')};
    final places = await reader.archivePlaces(own);
    final nodes = {for (final row in await db.customSelect('SELECT id FROM master.node').get()) row.read<String>('id')};
    expect(places.keys.toSet(), own);
    expect([for (final MapEntry(:key, :value) in places.entries) if (!nodes.contains(value.node)) key], isEmpty);
    // 앞 역이 지도에 있으면 그 역 그대로다
    for (final row in rows) {
      final near = row.readNullable<String>('after_id') ?? row.readNullable<String>('before_id');
      if (!own.contains(near)) expect(places[row.read<String>('id')]!.node, near);
    }
    expect([for (final row in rows) if (own.contains(row.readNullable<String>('after_id') ?? row.readNullable<String>('before_id'))) 1], hasLength(greaterThan(43)));
    // 都電 恵比寿線의 白金三光町: 앞뒤가 모두 열람 전용이라 노선이 갈라지는 天現寺橋
    expect(places['a_shirokanesankouchou']!.node, 'n_tengenjibashi');
    expect(places['a_koguro']!.node, 'n_inashi');
  }, skip: skip);

  test('애칭 열차는 달라고 할 때만 찾는다. 읽기·다른 언어·별칭으로도 찾는다', () async {
    Future<Set<String>> trains(String text) async =>
        {for (final hit in await reader.search(text, trains: true)) if (hit.kind == 'named_train') hit.id};
    for (final text in ['はるか', 'ハルカ', '하루카', 'haruka']) {
      expect(await trains(text), contains('nt_haruka'), reason: text);
      expect(await ids(text), isNot(contains('nt_haruka')), reason: text);
    }
    expect(await trains('JR西日本 新快速'), contains('nt_special_rapid_west'));
    expect(await reader.namedTrainNames(['nt_haruka', 'nt_none']), {'nt_haruka': '하루카'});
    expect((await reader.nameTexts('named_train', ['nt_special_rapid_west'])).values.single, contains('JR 서일본 신쾌속'));
  }, skip: skip);

  test('이름이 똑같이 맞으면 열차가 역보다 먼저다', () async {
    for (final name in ['하루카', '하야부사', '히카리', '사쿠라', '미즈호', '카이지', '미도리']) {
      final hits = await reader.search(name, trains: true);
      final station = hits.indexWhere((hit) => hit.kind == 'node');
      expect(hits.first.kind, 'named_train', reason: name);
      if (station >= 0) expect(hits.take(station).any((hit) => hit.kind == 'named_train'), isTrue, reason: name);
    }
  }, skip: skip);

  test('이제 다니지 않는 열차는 앞세우지 않는다: 지금 열차와 지금 역이 먼저다', () async {
    final running = {
      for (final row in await db.customSelect("SELECT train_id FROM master.named_train_edition WHERE valid_to_hi = '9999-12-31'").get()) row.read<String>('train_id'),
    };
    final sakura = [for (final hit in await reader.search('사쿠라', trains: true)) if (hit.kind == 'named_train') hit.id];
    expect(running, contains(sakura.first));
    expect(sakura.where((id) => !running.contains(id)), isNotEmpty);
    for (final name in ['후지', '하치오지', '오메']) {
      final hits = await reader.search(name, trains: true);
      final old = hits.indexWhere((hit) => hit.kind == 'named_train' && !running.contains(hit.id));
      final station = hits.indexWhere((hit) => hit.kind == 'node');
      expect(station, isNonNegative, reason: name);
      if (old >= 0) expect(station, lessThan(old), reason: name);
    }
    expect((await reader.search('후지', trains: true)).any((hit) => hit.kind == 'named_train' && !running.contains(hit.id)), isTrue);
  }, skip: skip);

  test('열람 전용 항목의 문을 연 해와 닫은 해를 안다. 이어지는 자리가 없는 것은 노선뿐이다', () async {
    final all = {for (final table in ['archive_stop', 'archive_line']) for (final row in await db.customSelect('SELECT id FROM master.$table').get()) row.read<String>('id'): table};
    final places = await reader.archivePlaces(all.keys);
    final alone = [for (final MapEntry(:key, :value) in places.entries) if (value.node == null) key];
    expect(alone, isNotEmpty);
    expect({for (final id in alone) all[id]}, {'archive_line'});
    for (final id in alone) {
      expect(places[id]!.closeYear, isNotNull, reason: id);
    }
  }, skip: skip);

  test('한자·히라가나·가타카나·한국어·영어로 같은 역과 노선을 찾는다', () async {
    for (final text in ['大曽根', 'おおぞね', 'オオゾネ', '오조네', 'Ozone', 'ozone']) {
      expect(await ids(text), contains('n_ozone'), reason: text);
    }
    for (final text in ['三江線', '산코선', 'Sanko']) {
      expect(await ids(text), contains('l_sanko_line'), reason: text);
    }
  });

  test('기록 목록 찾기의 이름 글: 고른 역·노선만, 모든 언어의 이름과 읽기를 싣고 판에 없는 ID는 뺀다', () async {
    final nodes = await reader.nameTexts('node', ['n_ozone', 'n_does_not_exist']);
    expect(nodes.keys, ['n_ozone']);
    final matchers = {for (final text in ['大曽根', 'おおぞね', '오조네', 'Ozone']) text: SearchMatcher(text)};
    for (final MapEntry(key: text, value: matcher) in matchers.entries) {
      expect(nodes['n_ozone']!.any(matcher.matches), isTrue, reason: text);
    }
    final lines = await reader.nameTexts('line', ['l_sanko_line']);
    for (final text in ['三江線', '산코선', 'Sanko']) {
      expect(lines['l_sanko_line']!.any(SearchMatcher(text).matches), isTrue, reason: text);
    }
    // 종류가 다르면 읽지 않는다
    expect(await reader.nameTexts('line', ['n_ozone']), isEmpty);
    expect(await reader.nameTexts('node', const []), isEmpty);
  }, skip: skip);

  test('최근 검색: (종류, ID)로 까닭 없는 결과를 고르고, 판에 없는 ID는 뺀다', () async {
    final hits = await reader.searchHitsFor([
      ('node', 'n_tedori_onsen'),
      ('line', 'l_ginza_line'),
      ('node', 'n_does_not_exist'),
      ('line', 'n_ozone'),
    ]);
    expect([for (final hit in hits) (hit.kind, hit.id)], [('node', 'n_tedori_onsen'), ('line', 'l_ginza_line')]);
    for (final hit in hits) {
      expect(hit.match, SearchMatchKind.current);
      expect(hit.matchedText, isNull);
      expect(hit.name(), isNot(hit.id));
    }
    // 같은 이름 행을 고른다: 찾아서 나온 결과와 이름이 같다
    final found = (await reader.search('手取温泉')).firstWhere((hit) => hit.id == 'n_tedori_onsen');
    expect(hits.first.name(), found.name());
    final archive = [for (final hit in await reader.search('稚内桟橋')) if (hit.kind == 'archive') hit.id];
    expect((await reader.searchHitsFor([('archive', archive.first)])).single.name(), isNot(archive.first));
    expect(await reader.searchHitsFor(const []), isEmpty);
  }, skip: skip);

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

  test('지금 이어지는 노선 한정 이름은 지금 이름이다: 新線新宿는 京王線·都営新宿線의 新宿역', () async {
    for (final text in ['新線新宿', 'しんせんしんじゅく', '신센신주쿠']) {
      final hits = await reader.search(text);
      expect(hits.first.id, 'n_shinjuku_keio_new_line', reason: text);
      expect(hits.first.match, SearchMatchKind.current, reason: text);
      expect(hits.first.matchedOld, isFalse, reason: text);
      expect(hits.first.matchedLines, {'l_keio_line', 'l_shinjuku_line_toei'}, reason: text);
      expect(hits.first.matchedText, '신센신주쿠', reason: text);
    }
    // 노선 공통 지금 이름으로 맞으면 까닭이 없다
    final plain = (await reader.search('新宿')).firstWhere((hit) => hit.id == 'n_shinjuku_keio_new_line');
    expect(plain.matchedText, isNull);
    expect(plain.matchedLines, isEmpty);
  }, skip: skip);

  test('나뉜 정류장은 제 이름으로 따로 찾는다: 浜町アーケード와 西浜町', () async {
    for (final text in ['浜町アーケード', 'はまのまちあーけーど', '하마노마치아케이드', 'Hamano-machi Arcade', 'hamanomachi arcade']) {
      final hits = await reader.search(text);
      expect(hits.first.id, 'n_hamanomachi_arcade', reason: text);
      expect(hits.first.match, SearchMatchKind.current, reason: text);
      expect(hits.first.matchedText, isNull, reason: text);
    }
    final found = await ids('西浜町');
    expect(found, contains('n_nishihamanomachi'));
    expect(found, isNot(contains('n_hamanomachi_arcade')));
  }, skip: skip);

  group('이름 사각지대', () {
    Future<List<SearchHit>> find(String text) => reader.search(text, trains: true);
    Future<void> finds(Map<String, String> cases) async {
      for (final MapEntry(key: text, value: id) in cases.entries) {
        expect([for (final hit in await find(text)) hit.id], contains(id), reason: text);
      }
    }

    test('이름이 똑같이 맞으면 지금 서는 역, 폐역, 열람 전용 차례다', () async {
      final rows = await db.customSelect("""
SELECT n.id AS id, x.text AS ja,
  EXISTS (SELECT 1 FROM master.route_stop s WHERE s.node_id = n.id AND s.is_stop = 1 AND s.valid_to_hi = '9999-12-31') AS open
FROM master.node n JOIN names.name x ON x.entity_type = 'node' AND x.entity_id = n.id AND x.lang = 'ja' AND x.valid_to_hi = '9999-12-31'
WHERE n.kind = 'station'""").get();
      final open = <String>{}, byName = <String, List<String>>{};
      for (final row in rows) {
        final id = row.read<String>('id');
        if (row.read<int>('open') == 1) open.add(id);
        (byName[row.read<String>('ja')] ??= []).add(id);
      }
      final mixed = [
        for (final MapEntry(key: name, value: ids) in byName.entries)
          if (ids.any(open.contains) && ids.any((id) => !open.contains(id))) name,
      ];
      expect(mixed.length, greaterThan(100));
      final wrong = <String>[];
      for (final name in {...mixed, '五反田', '両国', '中津', '本町', '住吉', '別府', '市役所前', '県庁前', '天神', '東大前', '東雲', '桂川', '玉出', '琴平'}) {
        final same = (byName[name] ?? const <String>[]).toSet();
        // 이름이 똑같은 역과 열람 전용만 견준다
        final hits = await reader.search(name, limit: 1000);
        final ranks = [
          for (final hit in hits)
            if (hit.kind == 'archive' && hit.names.values.expand((rows) => rows).any((row) => row.text == name)) 2 else if (same.contains(hit.id)) open.contains(hit.id) ? 0 : 1,
        ];
        for (var i = 1; i < ranks.length; i++) {
          if (ranks[i] < ranks[i - 1]) {
            wrong.add('$name $ranks');
            break;
          }
        }
      }
      expect(wrong, isEmpty);
    }, skip: skip);

    test('한국어 쓰·츠는 어느 쪽으로 쳐도 같은 것을 찾는다', () async {
      for (final (a, b) in const [
        ('쓰바사', '츠바사'),
        ('쓰쿠바', '츠쿠바'),
        ('마쓰모토', '마츠모토'),
        ('하마마쓰', '하마마츠'),
        ('메이테쓰', '메이테츠'),
        ('소테쓰', '소테츠'),
        ('긴테쓰', '긴테츠'),
      ]) {
        final left = [for (final hit in await find(a)) hit.id], right = [for (final hit in await find(b)) hit.id];
        expect(left, isNotEmpty, reason: a);
        expect(left, right, reason: a);
      }
    }, skip: skip);

    test('장음 기호·부호·전각·옛 로마자 꼴로도 찾는다', () => finds(const {
          'Tōkyō': 'n_tokyo',
          'Ｔｏｋｙｏ': 'n_tokyo',
          'Ōtemachi': 'n_otemachi_tokyo_metro',
          'Okuoi Kozyo': 'n_okuoikojo',
          'Jikken-bashidori': 'a_jukkenbashidoori',
          '明治神宮前': 'n_meiji_jingumae',
          '明治神宮前〈原宿〉': 'n_meiji_jingumae',
          '明治神宮前(原宿)': 'n_meiji_jingumae',
          'muSKY': 'nt_mu_sky',
          'μSKY': 'nt_mu_sky',
          'ShuKura': 'nt_shukura',
          '슈쿠라': 'nt_shukura',
          '코시노 슈쿠라': 'nt_shukura',
          'Futatsuboshi': 'nt_futatsuboshi',
          '베르몬타': 'nt_belmonta',
          'Belmonta': 'nt_belmonta',
        }), skip: skip);

    test('숫자와 한자 숫자, ヶ·ケ·が를 가리지 않는다', () async {
      for (final (a, b) in const [('本町6丁目', '本町六丁目'), ('혼마치6초메', '혼마치로쿠초메'), ('西4丁目', '西四丁目'), ('市が谷', '市ケ谷'), ('茅が崎', '茅ケ崎'), ('市ヶ谷', '市ケ谷')]) {
        final left = {for (final hit in await reader.search(a)) hit.id}, right = {for (final hit in await reader.search(b)) hit.id};
        expect(left.intersection(right), isNotEmpty, reason: '$a / $b');
      }
    }, skip: skip);

    test('노선에서만 쓰는 이름(仮乗降場)으로도 그 역을 찾는다', () async {
      final rows = await db.customSelect("SELECT DISTINCT entity_id AS id, text FROM names.name_route WHERE lang = 'ja' AND entity_type = 'node'").get();
      expect(rows, isNotEmpty);
      for (final row in rows) {
        final text = row.read<String>('text');
        expect(await ids(text), contains(row.read<String>('id')), reason: text);
      }
      expect(await ids('神崎乗降場'), isNotEmpty);
    }, skip: skip);

    test('기록할 수 없는 버스 도로 구간은 어느 이름으로도 나오지 않는다', () async {
      for (final text in ['ゆとりーと', 'ゆとりーとライン', '유토리토', 'Yutorito']) {
        expect(await ids(text), isNot(contains('l_yutorito_line_bus')), reason: text);
      }
      expect((await db.customSelect("SELECT 1 FROM names.search WHERE entity_id = 'l_yutorito_line_bus'").get()), isEmpty);
    }, skip: skip);

    test('b·p·m 앞의 n으로 쳐도 그 역이 맨 위다', () async {
      Future<String> first(String text) async => (await reader.search(text)).first.name()!;
      final names = {for (final text in ['Hommachi', 'Namba', 'Shimbashi', 'Nihombashi']) text: await first(text)};
      expect(await first('Honmachi'), names['Hommachi']);
      expect(await first('Nanba'), names['Namba']);
      expect(await first('Shinbashi'), names['Shimbashi']);
      expect(await first('Nihonbashi'), names['Nihombashi']);
    }, skip: skip);

    test('종류를 주면 그 종류만, 상한까지 찾는다', () async {
      final hits = await reader.search('ま', kind: 'node', limit: 200);
      expect({for (final hit in hits) hit.kind}, {'node'});
      expect(hits, hasLength(200));
    }, skip: skip);
  });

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

  // 13회차 찾기 최적화: 이름 행·별칭을 한 문장으로 읽고 후보를 색인 순위로 좁혀도 결과가 같아야 한다
  group('찾기 최적화의 회귀', () {
    const queries = [
      // 한국어
      '신주쿠', '야마노테선', '오조네', '하마마츠초', '왓카나이잔교', '역', '신', '다치카와키타', '가나가와',
      // 영어
      'Shinjuku', 'ozone', 'Yamanote', 'Nishi-', 'hamanomachi', 'Uryu', 'a', 'Tokyo',
      // 일본어
      '新宿', '上野', 'おおぞね', '山手線', '駅', '東', '大蔵',
      // 옛 이름·별칭·노선 한정 이름
      '西成線', '営団銀座線', 'ゆいレール', '新線新宿', '稚内桟橋',
    ];
    String key(SearchHit hit) =>
        '${hit.kind}|${hit.id}|${hit.match.name}|${hit.matchedText}|${(hit.matchedLines.toList()..sort()).join(',')}';

    test('후보를 색인 순위로 좁혀도(약 100개) 다 읽은 것과 결과·차례·까닭이 같다', () async {
      for (final text in queries) {
        final narrow = [for (final hit in await reader.search(text)) key(hit)];
        final full = [for (final hit in await reader.search(text, narrow: 100000)) key(hit)];
        expect(narrow, full, reason: text);
        expect(narrow, isNotEmpty, reason: text);
      }
    });

    test('결과에 실은 이름은 이름을 따로 읽은 것과 같다', () async {
      for (final text in queries) {
        final hits = await reader.search(text);
        final nodes = [for (final hit in hits) if (hit.kind == 'node') hit];
        final services = [for (final hit in hits) if (hit.kind == 'service') hit];
        final archives = [for (final hit in hits) if (hit.kind == 'archive') hit];
        final lineIds = {for (final hit in hits) if (hit.kind == 'line') hit.id};
        final asks = [
          for (final hit in nodes) (ids: [hit.id], lineId: null, date: null),
          for (final lineId in lineIds.take(3))
            for (final hit in nodes.take(5)) (ids: [hit.id], lineId: lineId, date: null),
        ];
        final answers = await reader.nodeNamesFor(asks);
        for (final (i, ask) in asks.indexed) {
          final hit = nodes.firstWhere((hit) => hit.id == ask.ids.single);
          expect(hit.name(lineId: ask.lineId), answers[i][hit.id], reason: '$text ${hit.id} ${ask.lineId}');
        }
        final serviceNames = await reader.serviceNames([for (final hit in services) hit.id]);
        for (final hit in services) {
          expect(hit.name(), serviceNames[hit.id], reason: '$text ${hit.id}');
        }
        final archiveNames = await reader.archiveNames([for (final hit in archives) hit.id]);
        for (final hit in archives) {
          expect(hit.name(), archiveNames[hit.id], reason: '$text ${hit.id}');
        }
      }
      // 영어 차례로 읽는 판도 같은 차례로 고른다
      final english = PackReader(db, languages: PackReader.englishFirst);
      final hit = (await english.search('大曽根')).firstWhere((hit) => hit.id == 'n_ozone');
      expect(hit.name(), (await english.nodeNames(['n_ozone']))['n_ozone']);
    });
  }, skip: skip);

  // 13회차: 한국어 낱말 첫소리를 바꾼 꼴로도 찾되, 검색어 그대로 맞은 것이 늘 먼저다
  test('다치카와키타로 쳐도 타치카와키타를 찾고, 첫소리를 바꾼 꼴로만 맞은 것은 맨 뒤다', () async {
    expect(await ids('다치카와키타'), contains('n_tachikawa_kita'));
    expect((await reader.search('타치카와키타')).first.id, 'n_tachikawa_kita');
    for (final (typed, swapped) in [('가가와', '카가와'), ('카가와', '가가와'), ('가나가와', '카나가와')]) {
      final hits = await reader.search(typed);
      expect(hits, isNotEmpty, reason: typed);
      // 바꾼 꼴의 이름(카가와 역 등)도 나온다
      final plain = await reader.search(swapped);
      expect({for (final hit in hits) hit.id}, contains(plain.first.id), reason: typed);
      // 검색어 그대로 맞은 이름이 있는 결과는 모두 첫소리를 바꾼 꼴로만 맞은 결과보다 앞이다
      final literal = SearchMatcher(typed);
      bool direct(SearchHit hit) => hit.names.values.expand((rows) => rows).any((row) => literal.matches(row.text) || (row.kana != null && literal.matches(row.kana!)));
      final kinds = [for (final hit in hits) direct(hit)];
      final lastDirect = kinds.lastIndexOf(true);
      final firstSwapped = kinds.indexOf(false);
      if (lastDirect >= 0 && firstSwapped >= 0) expect(lastDirect, lessThan(firstSwapped), reason: '$typed $kinds');
    }
  }, skip: skip);

  // 14회차: 같은 순위 안에서는 낱말 끝에서 깨끗하게 맞은 이름(맞음새 0)이 짧은 이름보다 먼저다
  test('Tokaido는 Tokaido Main Line이 Tokai-dori보다 먼저다', () async {
    final hits = [for (final hit in await reader.search('Tokaido')) hit.id];
    expect(hits, containsAll(['l_tokaido_main_line', 'n_tokai_dori']));
    expect(hits.indexOf('l_tokaido_main_line'), lessThan(hits.indexOf('n_tokai_dori')));
    // 부호를 건너뛰는 찾기와 붙임표 규칙(E3)은 그대로다
    expect(await ids('hamanomachi'), contains('n_hamanomachi_arcade'));
    expect(await ids('Nishi-'), isNot(contains('n_nishi')));
  }, skip: skip);

  test('끊어 읽기(후보를 나눠 읽기)도 (순위, 맞음새, 길이, 차례)를 지킨다', () async {
    String key(SearchHit hit) => '${hit.kind}|${hit.id}|${hit.match.name}';
    for (final text in ['Tokaido', 'Tokai', 'Nishi', 'hamanomachi', 'Main']) {
      for (final limit in [5, 20, 60]) {
        // 아주 작게 나눠 읽어도 다 읽은 것과 같다
        final small = [for (final hit in await reader.search(text, limit: limit, narrow: 3)) key(hit)];
        final full = [for (final hit in await reader.search(text, limit: limit, narrow: 100000)) key(hit)];
        expect(small, full, reason: '$text $limit');
      }
    }
  }, skip: skip);
}
