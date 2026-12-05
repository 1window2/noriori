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
}
