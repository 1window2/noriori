import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

void main() {
  test('읽기는 한자가 섞인 이름에만 단다', () {
    expect(needsReading('玉川'), isTrue);
    expect(needsReading('ガーラ湯沢'), isTrue);
    expect(needsReading('霞ヶ関'), isTrue);
    expect(needsReading('佐々'), isTrue);
    expect(needsReading('ひがしのだんち'), isFalse);
    expect(needsReading('テレコムセンター'), isFalse);
    expect(needsReading('JR'), isFalse);
  });

  test('읽기는 이름과 같은 행에서 고른다 (날짜에 맞는 옛 이름이면 옛 이름의 읽기)', () {
    const rows = [
      NameRow(text: '玉川', kana: 'たまがわ'),
      NameRow(text: '旧名', kana: 'きゅうめい', period: NetPeriod.fromRow(fromLo: NetPeriod.minDate, fromHi: NetPeriod.minDate, toLo: '1960-01-01', toHi: '1960-01-01')),
    ];
    expect(pickNameRow(rows, floor: defaultFloorDate)?.kana, 'たまがわ');
    expect(pickNameRow(rows, date: '1950-06-01', floor: defaultFloorDate)?.kana, 'きゅうめい');
    expect(pickName(rows, date: '1950-06-01', floor: defaultFloorDate), '旧名');
  });

  group('화면 안 역 찾기', () {
    test('지금 언어 이름, 일본어 이름, 읽기 가운데 하나에 들어 있으면 맞는다', () {
      const names = ['도쿄', '東京', 'とうきょう'];
      expect(matchesStationQuery('도쿄', names), isTrue);
      expect(matchesStationQuery('京', names), isTrue);
      expect(matchesStationQuery('うきょ', names), isTrue);
      expect(matchesStationQuery('오사카', names), isFalse);
    });

    test('가타카나로 쳐도 히라가나 읽기에 맞고, 대소문자와 빈칸은 가리지 않는다', () {
      expect(matchesStationQuery('トウキョウ', const ['東京', 'とうきょう']), isTrue);
      expect(matchesStationQuery('shin osaka', const ['Shin-Osaka']), isFalse, reason: '붙임표는 글자다');
      expect(matchesStationQuery('SHIN', const ['Shin-Osaka']), isTrue);
      expect(matchesStationQuery('미나미 센주', const ['미나미센주']), isTrue);
      // 쵸/초처럼 갈리는 음차는 같은 글자로 본다
      expect(matchesStationQuery('쵸시', const ['조시', '초시']), isTrue);
      for (final (query, name) in const [
        ('쓰바사', '츠바사'),
        ('쓰쿠바', '츠쿠바'),
        ('마쓰모토', '마츠모토'),
        ('하마마쓰', '하마마츠'),
        ('메이테쓰', '메이테츠 나고야'),
        ('소테쓰', '소테츠 본선'),
        ('긴테쓰나고야', '긴테츠나고야'),
      ]) {
        expect(matchesStationQuery(query, [name]), isTrue, reason: query);
      }
    });

    test('영어 이름의 장음 기호는 붙여 쳐도 떼고 쳐도 맞는다', () {
      for (final query in ['anjo', 'Anjō', 'ANJŌ']) {
        expect(matchesStationQuery(query, const ['Anjō', '安城', 'あんじょう']), isTrue, reason: query);
      }
    });

    test('읽기가 없는 역(다른 언어판)은 이름으로만 찾고, 빈 검색어는 모두 맞는다', () {
      expect(matchesStationQuery('とう', const ['Tokyo', '東京', null]), isFalse);
      expect(matchesStationQuery('', const <String?>[null]), isTrue);
      expect(matchesStationQuery('  ', const ['東京']), isTrue);
    });
  });

  group('전체 찾기 견주기 (SearchMatcher)', () {
    test('검색어의 붙임표는 글자이고, 이름 쪽 부호는 검색어에 없으면 건너뛴다', () {
      final hyphen = SearchMatcher('Nishi-');
      expect(hyphen.matches('Nishi-Oi'), isTrue);
      expect(hyphen.matches('Nishiu'), isFalse);
      expect(hyphen.matches('Nishi'), isFalse);
      expect(hyphen.matches('n i s h i u', spaced: true), isFalse);
      expect(hyphen.matches('n i s h i - o i', spaced: true), isTrue);
      expect(SearchMatcher('hamanomachi arcade').matches('Hamano-machi Arcade'), isTrue);
      expect(SearchMatcher('Minami-Uryu (temp').matches('Minami-Uryu (temp.)'), isTrue);
    });

    test('로마자 검색어는 낱말 첫머리에서만 맞고, 장음 기호는 떼고 본다', () {
      final uryu = SearchMatcher('Uryu');
      expect(uryu.latin, isTrue);
      expect(uryu.matches('Uryū'), isTrue);
      expect(uryu.matches('Minami-Uryū'), isTrue);
      expect(uryu.matches('Shin-Uryū'), isTrue);
      expect(uryu.matches('Hōryūji'), isFalse);
      expect(uryu.matches('Kuzuryūko'), isFalse);
      expect(uryu.matches('h o u r y u u j i', spaced: true), isFalse);
      expect(uryu.matches('u r y u u', spaced: true), isTrue);
      expect(SearchMatcher('Main').matches('Keikyū Main Line'), isTrue);
      expect(SearchMatcher('Ozone').match('Ōzone')?.exact, isTrue);
      // 한자 뒤 로마자는 낱말 첫머리다
      expect(SearchMatcher('Uryu').matches('雨竜Uryu'), isTrue);
    });

    test('한자·가나 검색어는 어디에 맞아도 되고, 맞은 자리로 순위를 가린다', () {
      final ueno = SearchMatcher('上野');
      expect(ueno.latin, isFalse);
      expect(ueno.match('上野')?.rank, 0);
      expect(ueno.match('上野原')?.rank, 1);
      expect(ueno.match('京成上野')?.rank, 2);
      expect(ueno.match('上 野', spaced: true)?.exact, isTrue);
      expect(SearchMatcher('ゆいレール').match('ゆ い れ ー る', spaced: true)?.exact, isTrue);
      expect(SearchMatcher('하마마츠쵸').matches('하마마츠초'), isTrue);
      expect(SearchMatcher('Mt. Takao').matches('Takaosanguchi'), isTrue);
    });

    test('장음·곡절 기호와 전각 부호, 괄호 꼴이 달라도 같은 글이다', () {
      for (final (a, b) in const [
        ('Tōkyō', 'Tokyo'),
        ('Okuôi Kozyô', 'Okuoi Kozyo'),
        ('To\u0304kyo\u0304', 'Tokyo'),
        ('（臨）張碓', '(臨)張碓'),
        ('あそぼーい！', 'あそぼーい!'),
        ('明治神宮前〈原宿〉', '明治神宮前（原宿）'),
        ('【旧】高岡駅前', '(旧)高岡駅前'),
        ('쓰쿠바', '츠쿠바'),
      ]) {
        expect(foldSearchText(a), foldSearchText(b), reason: a);
      }
      // 부호 없이 치면 이름 쪽 부호를 건너뛴다
      expect(SearchMatcher('rapit').match('Rapi:t')?.exact, isTrue);
      expect(SearchMatcher('Koshino ShuKura').match('Koshino Shu*Kura')?.exact, isTrue);
      expect(SearchMatcher('明治神宮前原宿').match('明治神宮前〈原宿〉')?.exact, isTrue);
      expect(SearchMatcher('大阪難波賢島').match('大阪難波⇔賢島')?.exact, isTrue);
      expect(SearchMatcher('のはなし').match('○○のはなし')?.exact, isTrue);
    });

    test('로마자 b·p·m 앞의 ん은 m·n 어느 쪽으로 쳐도 맞고, 맞음새만 한 칸 뒤다', () {
      final honmachi = SearchMatcher('Honmachi');
      expect((honmachi.match('Hommachi')!.rank, honmachi.match('Hommachi')!.fit), (0, 1));
      expect((honmachi.match('Honmachi')!.rank, honmachi.match('Honmachi')!.fit), (0, 0));
      for (final (typed, name) in const [('Nanba', 'Namba'), ('Shinbashi', 'Shimbashi'), ('Nihonbashi', 'Nihombashi'), ('Hommachi', 'Honmachi')]) {
        expect(SearchMatcher(typed).match(name)?.exact, isTrue, reason: typed);
      }
      // 치는 도중에도 맞는다
      expect(SearchMatcher('Hon').match('Hommachi')?.prefix, isTrue);
      // b·p·m 앞이 아니면 다른 글자다
      expect(SearchMatcher('Mamao').match('Manao'), isNull);
      expect(SearchMatcher('Kamamura').match('Kanamura'), isNull);
    });

    test('로마자만 친 검색어를 가린다', () {
      expect(isLatinSearch('Uryu'), isTrue);
      expect(isLatinSearch('Mt. Takao'), isTrue);
      expect(isLatinSearch('JR東日本'), isFalse);
      expect(isLatinSearch('우류'), isFalse);
      expect(isLatinSearch('123'), isFalse);
      expect(foldedHasPunctuation(foldSearchText('Nishi-')), isTrue);
      expect(foldedHasPunctuation(foldSearchText('Nishi')), isFalse);
    });
  });

  // 13회차: 한국어 음차의 낱말 첫소리 예사소리·거센소리(다치카와/타치카와)
  group('한국어 첫소리 바꾼 꼴', () {
    test('2음절 이상이면 낱말 첫 음절의 ㄱ↔ㅋ·ㄷ↔ㅌ·ㅂ↔ㅍ·ㅈ↔ㅊ을 바꾼다', () {
      expect(koreanInitialVariants('다치카와키타'), ['타치카와키타']);
      expect(koreanInitialVariants('타치카와키타'), ['다치카와키타']);
      expect(koreanInitialVariants('가가와'), ['카가와']);
      expect(koreanInitialVariants('카가와'), ['가가와']);
      expect(koreanInitialVariants('부산'), ['푸산']);
      expect(koreanInitialVariants('지바'), ['치바']);
    });

    test('빈칸 뒤 낱말 첫 음절도 바꾸고 조합을 모두 만든다', () {
      expect(koreanInitialVariants('다치카와 기타'), unorderedEquals(['타치카와 기타', '다치카와 키타', '타치카와 키타']));
    });

    test('1음절 검색어와 낱말 가운데 음절, 짝이 없는 첫소리는 바꾸지 않는다', () {
      expect(koreanInitialVariants('가'), isEmpty);
      expect(koreanInitialVariants('역'), isEmpty);
      // 치(ㅊ)·카(ㅋ)는 낱말 가운데라 그대로다
      expect(koreanInitialVariants('다치카와').single, '타치카와');
      expect(koreanInitialVariants('신주쿠'), isEmpty);
      expect(koreanInitialVariants('Tachikawa'), isEmpty);
      expect(koreanInitialVariants('立川'), isEmpty);
    });

    test('FTS 검색어와 접은 꼴에는 바꾼 꼴이 뒤에 붙고, 검색어 그대로의 견주기에는 들지 않는다', () {
      expect(searchFoldedVariants('다치카와키타'), [foldSearchText('다치카와키타'), foldSearchText('타치카와키타')]);
      expect(searchQuery('다치카와키타'), '"${foldSearchText('다치카와키타')}" OR "${foldSearchText('타치카와키타')}"');
      expect(searchQuery('가'), '"${foldSearchText('가')}"');
      expect(SearchMatcher('다치카와키타').matches('타치카와키타'), isFalse);
      final initials = SearchMatcher.initialVariants('다치카와키타');
      expect(initials.isEmpty, isFalse);
      expect(initials.match('타치카와키타')?.exact, isTrue);
      expect(initials.matches('다치카와키타'), isFalse);
      expect(SearchMatcher.initialVariants('신주쿠').isEmpty, isTrue);
    });
  });

  // 14회차: 같은 순위 안에서는 낱말 끝에서 깨끗하게 맞은 이름이 먼저다(맞음새 fit)
  group('맞음새(clean)', () {
    test('Tokaido는 Tokaido Main Line에 깨끗하게, Tokai-dori에는 부호를 건너뛰어 맞는다', () {
      final tokaido = SearchMatcher('Tokaido');
      final main = tokaido.match('Tokaido Main Line')!;
      final dori = tokaido.match('Tokai-dori')!;
      // 순위(rank)는 그대로다: 둘 다 첫머리
      expect((main.rank, dori.rank), (1, 1));
      expect(main.clean, isTrue);
      expect(dori.clean, isFalse);
      expect(main.fit, lessThan(dori.fit));
      // 낱말 가운데서 끝나도 깨끗하지 않다
      expect(tokaido.match('Tokaidori')!.clean, isFalse);
      // 이름 끝·부호 앞에서 끝나면 깨끗하다
      expect(tokaido.match('Tokaido')!.clean, isTrue);
      expect(tokaido.match('Tokaido-sen')!.clean, isTrue);
    });

    test('부호를 건너뛰는 찾기는 그대로 맞되 깨끗하지 않다: hamanomachi → Hamano-machi', () {
      final found = SearchMatcher('hamanomachi').match('Hamano-machi')!;
      expect(found.exact, isTrue);
      expect(found.rank, 0);
      expect(found.clean, isFalse);
      // 부호 없이 같은 이름이 있으면 그 꼴이 고른다
      expect(SearchMatcher('hamanomachi').match('Hamanomachi')!.clean, isTrue);
    });

    test('검색어의 붙임표는 글자다(E3): Nishi-는 Nishi-Oi에 깨끗하게 맞고 Nishiu·Nishi에는 안 맞는다', () {
      final hyphen = SearchMatcher('Nishi-');
      final oi = hyphen.match('Nishi-Ōi')!;
      expect(oi.rank, 1);
      expect(oi.clean, isTrue);
      expect(hyphen.match('Nishiu'), isNull);
      expect(hyphen.match('Nishi'), isNull);
    });

    test('색인 꼴(빈칸 없는 꼴)은 낱말 경계를 모르므로 이름 끝이나 부호 앞에서만 깨끗하다', () {
      final tokaido = SearchMatcher('Tokaido');
      expect(tokaido.match('t o k a i d o m a i n l i n e', spaced: true)!.clean, isFalse);
      expect(tokaido.match('t o k a i d o', spaced: true)!.clean, isTrue);
    });
  });
}
