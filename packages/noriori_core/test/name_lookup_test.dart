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
}
