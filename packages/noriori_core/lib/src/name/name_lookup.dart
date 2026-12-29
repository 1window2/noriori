import '../date/period.dart';

/// 이름 후보 한 행.
final class NameRow {
  const NameRow({required this.text, this.lineId, this.period, this.kana});

  final String text;
  final String? lineId;

  /// 그 이름을 쓴 기간. 없으면 기본 행(「지금 이름」)이다: 그날을 덮는 기간 행이 없을 때의 이름이고, 날짜 모름 화면의 이름이다.
  /// 팩의 기본 행에도 4열은 있지만(옛 이름이 끝난 날부터) 고를 때는 쓰지 않는다: 첫 이름보다 앞선 날, 기간 행 사이의 빈 날에도 지금 이름이 나와야 한다.
  final NetPeriod? period;

  /// 일본어 이름의 읽기(히라가나). 근거 없는 읽기는 비어 있다
  final String? kana;
}

/// 노선 고유 + 날짜 > 노선 고유 > 기본 + 날짜 > 기본 (DESIGN §14.2).
String? pickName(Iterable<NameRow> rows, {String? lineId, String? date, required String floor}) =>
    pickNameRow(rows, lineId: lineId, date: date, floor: floor)?.text;

/// [pickName]이 고르는 행. 그 이름의 읽기를 함께 쓸 때 쓴다.
///
/// 기간 행은 시작(가장 이른 날)부터 [nameEndDay] 전날까지 그날 이름이다. 경계가 정해진 범위라 앞뒤 두 행이 함께 걸리는 날은
/// 앞 이름(먼저 시작한 행)이다: 행의 차례가 아니라 기간으로 고른다. [floor]는 기준일이다.
NameRow? pickNameRow(Iterable<NameRow> rows, {String? lineId, String? date, required String floor}) {
  NameRow? best;
  var rank = 9;
  for (final row in rows) {
    final period = row.period;
    if (row.lineId != null && row.lineId != lineId) continue;
    if (period != null && date == null) {
      // 날짜를 모를 때도 지금 이어지는 노선 고유 이름(지금 臨時駅인 역의 (臨) 표시)은 쓴다 (사용자 결정 2026-11-07)
      if (row.lineId != null && !period.ended && 0 < rank) {
        best = row;
        rank = 0;
      }
      continue;
    }
    if (period != null && !nameOnDay(date!, period, floor: floor)) continue;
    final level = row.lineId != null ? (period != null ? 0 : 1) : (period != null ? 2 : 3);
    final sooner = level == rank && period != null && comparePeriods(period, best!.period!) < 0;
    if (level < rank || sooner) {
      best = row;
      rank = level;
    }
  }
  return best;
}

/// 일본어판에서 이름 옆에 읽기를 다는가. 한자가 섞인 이름만 단다. 가나·로마자뿐인 이름은 읽기가 이름 그대로다
/// (역 표지·노선도의 후리가나처럼 한자에만 읽기가 필요하다).
bool needsReading(String name) => RegExp(r'[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff\u3005\u3006\u30f6]').hasMatch(name);

/// 색인과 같은 정규화(`tools/compile/c6_names.py` `fold`). 가나는 히라가나로, `ヶ`류는 한 형태로 맞추고, 장음 기호(ō·ô)를 떼며,
/// 전각 부호와 괄호는 반각 `(`·`)`로 모은다 (ARCHITECTURE §4.3). 색인과 검색어가 같은 규칙을 지나므로 「Tōkyō」로 Tokyo가,
/// 「明治神宮前(原宿)」로 明治神宮前〈原宿〉이 찾아진다.
String foldSearchText(String text) {
  final out = <String>[];
  for (final rune in text.toLowerCase().runes) {
    final char = _foldRune(rune);
    if (char == null || char.trim().isEmpty || char == '・' || char == '·') continue;
    out.add(char);
  }
  return out.join(' ');
}

/// 소문자로 바꾼 글자 하나를 색인 꼴로 접는다. 제어 문자는 null이다. [foldSearchText]와 [SearchMatcher]가 함께 쓴다.
String? _foldRune(int rune) {
  var code = rune;
  // 제어 문자(NUL 등)는 이름에 없고, FTS 구 안에 들면 검색어가 끊긴다
  if (code < 0x20 || code == 0x7F) return null;
  // 따로 붙은 장음·곡절 기호(o + ̄)는 없는 글자다
  if (code >= 0x300 && code <= 0x36F) return null;
  // 일본어 자판의 전각 숫자·로마자·부호(「１号線」, 「ＪＲ難波」, 「（臨）」, 「！」)는 반각과 같은 글자다
  if (code >= 0xFF01 && code <= 0xFF5E) code -= 0xFEE0;
  if (code >= 0x30A1 && code <= 0x30F6) code -= 0x60;
  if (code == 0x3095) code = 0x304B;
  if (code == 0x3096) code = 0x3051;
  // 한국어 음차는 쵸/초·죠/조·쓰/츠처럼 갈린다 (DESIGN §9.2). 찾을 때는 같은 글자로 본다
  code = _koFold[code] ?? _latinFold[code] ?? (_open.contains(code) ? 0x28 : _close.contains(code) ? 0x29 : code);
  return String.fromCharCode(code);
}

/// 화면 안 역 찾기 (DESIGN §8 역 찾기). [query]가 [names](지금 언어 이름, 일본어 이름, 읽기) 가운데 하나에 들어 있는가.
///
/// 색인 검색과 같은 정규화([foldSearchText])로 견준다. 대소문자, 히라가나·가타카나, 쵸/초를 같게 보고
/// 빈칸과 가운뎃점, 장음 기호(anjo → Anjō)는 무시한다. 일본어판에서 가나로 치면 읽기로 한자 이름을 찾는다.
bool matchesStationQuery(String query, Iterable<String?> names) {
  final want = foldSearchText(query);
  if (want.isEmpty) return true;
  return names.nonNulls.any((name) => foldSearchText(name).contains(want));
}

/// 쵸초 죠조 쥬주 츄추 챠차 쟈자 쓰츠
const _koFold = {0xCD78: 0xCD08, 0xC8E0: 0xC870, 0xC96C: 0xC8FC, 0xCE04: 0xCD94, 0xCC60: 0xCC28, 0xC7C8: 0xC790, 0xC4F0: 0xCE20};

/// āīūēō·âîûêô → aiueo
const _latinFold = {
  0x101: 0x61, 0x12B: 0x69, 0x16B: 0x75, 0x113: 0x65, 0x14D: 0x6F, //
  0xE2: 0x61, 0xEE: 0x69, 0xFB: 0x75, 0xEA: 0x65, 0xF4: 0x6F,
};

/// 일본어 괄호의 여는 쪽(〈《「『【〔)과 닫는 쪽
const _open = {0x3008, 0x300A, 0x300C, 0x300E, 0x3010, 0x3014};
const _close = {0x3009, 0x300B, 0x300D, 0x300F, 0x3011, 0x3015};

/// FTS 검색어. 비면 null. 한 글자 토큰의 구로 찾는다.
/// 영어로 「Mt. Takao」처럼 산을 앞에 붙여 치면 역 이름의 산 읽기(-san·-zan·-yama·-dake)로도 찾는다:
/// 「Mt. Takao」 → Takaosan·Takaosanguchi. 색인에 「Mt.」 별칭을 넣지 않는 것은 金山(광산)·成田山(절)처럼
/// 산이 아닌 〜山 이름에 틀린 별칭이 붙기 때문이다 (6회차 2026-11-27).
///
/// 한국어 음차는 낱말 첫소리의 예사소리·거센소리가 갈린다(다치카와/타치카와, 가나가와/카가와). 2음절 이상 한국어 검색어는
/// 낱말 첫 음절의 ㄱ↔ㅋ·ㄷ↔ㅌ·ㅂ↔ㅍ·ㅈ↔ㅊ을 바꾼 꼴로도 찾는다([koreanInitialVariants], 13회차).
String? searchQuery(String text) {
  final variants = searchFoldedVariants(text);
  if (variants.isEmpty) return null;
  return [for (final variant in variants) '"$variant"'].join(' OR ');
}

/// 검색어가 들어맞을 수 있는 접은 꼴들. 옛 이름으로만 맞았는지 가리는 데 쓴다(searchQuery와 같은 「Mt.」 규칙).
/// 한국어 첫소리를 바꾼 꼴([koreanInitialVariants])은 맨 뒤에 둔다
List<String> searchFoldedVariants(String text) {
  final primary = _primaryVariants(text);
  if (primary.isEmpty) return const [];
  return [
    ...primary,
    for (final variant in koreanInitialVariants(text.replaceAll('"', ''))) ?_unlessIn(primary, foldSearchText(variant)),
  ];
}

String? _unlessIn(List<String> list, String value) => list.contains(value) ? null : value;

/// 검색어 그대로의 접은 꼴(「Mt.」 꼴 포함). 첫소리를 바꾼 꼴은 들지 않는다
List<String> _primaryVariants(String text) {
  final plain = text.replaceAll('"', '');
  final folded = foldSearchText(plain);
  if (folded.isEmpty) return const [];
  final mount = _mount.firstMatch(plain.trim());
  final rest = mount == null ? '' : foldSearchText(mount.group(1)!);
  return [folded, if (rest.isNotEmpty) for (final tail in _mountTails) '$rest $tail'];
}

/// 첫소리를 서로 바꾸는 짝(초성 번호): ㄱ↔ㅋ, ㄷ↔ㅌ, ㅂ↔ㅍ, ㅈ↔ㅊ.
const _initialSwap = {0: 15, 15: 0, 3: 16, 16: 3, 7: 17, 17: 7, 12: 14, 14: 12};

/// 바꾼 꼴의 상한. 낱말이 많아도 검색어가 끝없이 늘지 않게 한다
const _initialVariantMax = 7;

/// 한국어 검색어의 낱말 첫 음절(글 첫 음절과 빈칸 바로 뒤 음절)에서 ㄱ↔ㅋ·ㄷ↔ㅌ·ㅂ↔ㅍ·ㅈ↔ㅊ을 바꾼 꼴들(원래 꼴은 빼고).
/// 한글 음절이 둘 미만인 검색어는 없다(1음절은 너무 많이 맞는다). 낱말 가운데 음절은 바꾸지 않는다 (13회차)
List<String> koreanInitialVariants(String text) {
  final runes = text.runes.toList();
  bool syllable(int rune) => rune >= 0xAC00 && rune <= 0xD7A3;
  if (runes.where(syllable).length < 2) return const [];
  final heads = <int>[];
  for (var i = 0; i < runes.length; i++) {
    final head = i == 0 || runes[i - 1] == 0x20 || runes[i - 1] == 0x3000;
    if (head && syllable(runes[i]) && _initialSwap.containsKey((runes[i] - 0xAC00) ~/ 588)) heads.add(i);
  }
  final out = <String>[];
  for (var mask = 1; mask < 1 << heads.length && out.length < _initialVariantMax; mask++) {
    final next = [...runes];
    for (final (bit, at) in heads.indexed) {
      if (mask & (1 << bit) == 0) continue;
      final code = next[at] - 0xAC00;
      next[at] = 0xAC00 + _initialSwap[code ~/ 588]! * 588 + code % 588;
    }
    out.add(String.fromCharCodes(next));
  }
  return out;
}

final _mount = RegExp(r'^(?:mt\.|mt\s|mount\s)\s*(.*\S)$', caseSensitive: false);
const _mountTails = ['s a n', 'z a n', 'y a m a', 'd a k e', 't a k e'];

/// 검색어가 이름 하나에 맞은 꼴 ([SearchMatcher]).
final class SearchTextMatch {
  const SearchTextMatch({required this.exact, required this.prefix, this.clean = true});

  /// 이름 전체가 검색어다(이름 쪽 문장 부호는 빼고 본다).
  final bool exact;

  /// 이름 첫머리부터 맞는다.
  final bool prefix;

  /// 맞은 자리가 낱말 끝에서 끝나고(이름 끝, 빈칸, 부호, 다음 글자가 낱말 첫머리) 그 사이에서 건너뛴 부호도 바꿔 읽은 ん(m·n)도 없다.
  /// 같은 순위 안에서 깨끗하게 맞은 이름이 먼저다: 「Tokaido」는 Tokaido Main Line이 Tokai-dori보다 앞이다 (14회차).
  /// 색인 꼴(빈칸이 없는 꼴)은 낱말 경계를 모르므로 이름 끝이나 부호 앞에서 끝날 때만 깨끗하다.
  final bool clean;

  /// 순위 값. 작을수록 앞이다: 전체 0, 첫머리 1, 그 밖 2.
  int get rank => exact ? 0 : (prefix ? 1 : 2);

  /// 같은 순위 안의 맞음새. 작을수록 앞이다: 깨끗함 0, 그 밖 1.
  int get fit => clean ? 0 : 1;
}

/// 로마자만으로 친 검색어인가(한자·가나·한글이 없고 로마자가 있다). 이런 검색어는 낱말 첫머리에서만 맞는다:
/// 「Uryu」가 Hōryūji·Kuzuryūko 낱말 가운데에 맞지 않는다 (E3).
bool isLatinSearch(String text) => _latin.hasMatch(text) && !_eastAsian.hasMatch(text);

final _latin = RegExp('[A-Za-z]');
final _eastAsian = RegExp(r'[ᄀ-ᇿ぀-ヿ㄰-㆏㐀-䶿一-鿿가-힯豈-﫿]');
final _wordChar = RegExp(r'[\p{L}\p{N}\p{M}]', unicode: true);

/// 접은 글자 하나. [punct]는 글자·숫자가 아닌 부호, [boundary]는 그 앞이 로마자 글자가 아님이다.
typedef _Unit = ({String ch, bool punct, bool boundary});

/// 이름을 접은 글자 줄로. [spaced]면 색인 꼴(접은 글자 사이 빈칸)이라 빈칸을 낱말 경계로 보지 않는다.
List<_Unit> _units(String text, {bool spaced = false}) {
  final out = <_Unit>[];
  var afterLetter = false;
  for (final rune in text.toLowerCase().runes) {
    final char = _foldRune(rune);
    if (char == null) continue;
    if (char.trim().isEmpty || char == '・' || char == '·') {
      if (!spaced) afterLetter = false;
      continue;
    }
    out.add((ch: char, punct: !_wordChar.hasMatch(char), boundary: !afterLetter));
    afterLetter = _latin.hasMatch(char);
  }
  return out;
}

/// 전체 찾기(노선·역 검색)의 이름 견주기. 색인 검색([searchQuery])으로 후보를 모은 뒤 이름마다 맞은 꼴을 가린다.
///
/// 대소문자·가나·쵸/초·장음 기호(ō→o)를 같게 보고 빈칸과 가운뎃점은 무시한다. 이름 쪽 문장 부호(붙임표·괄호·마침표)는
/// 검색어에 그 자리 글자가 없으면 건너뛴다(「hamanomachi」→ Hamano-machi). 검색어에 든 부호는 그대로 맞아야 한다:
/// 「Nishi-」는 Nishi-Oi에만 맞고 Nishiu·Nishi에는 안 맞는다 (E3). 로마자 검색어는 낱말 첫머리에서만 맞는다([isLatinSearch]).
/// 로마자로 적은 b·p·m 앞의 ん(m·n)은 출처마다 갈려 같게 본다(Honmachi ↔ Hommachi). 맞음새만 한 칸 뒤다.
final class SearchMatcher {
  /// 검색어 그대로(「Mt.」 꼴 포함)로 견준다. 첫소리를 바꾼 꼴은 [SearchMatcher.initialVariants]가 따로 본다
  SearchMatcher(String query)
      : latin = isLatinSearch(query),
        _queries = [
          for (final variant in _primaryVariants(query))
            [for (final unit in _units(variant, spaced: true)) unit.ch],
        ];

  /// 한국어 첫소리를 바꾼 꼴([koreanInitialVariants])로만 견준다. 이 꼴로만 맞은 이름은 검색어 그대로 맞은 이름보다 늘 뒤다.
  /// 바꿀 꼴이 없으면 [isEmpty]다
  SearchMatcher.initialVariants(String query)
      : latin = false,
        _queries = [
          for (final variant in koreanInitialVariants(query.replaceAll('"', '')))
            [for (final unit in _units(foldSearchText(variant), spaced: true)) unit.ch],
        ];

  /// 견줄 꼴이 없다.
  bool get isEmpty => _queries.isEmpty;

  /// 로마자 검색어인가. 그러면 낱말 첫머리가 아닌 자리는 맞지 않은 것으로 본다.
  final bool latin;
  final List<List<String>> _queries;

  /// [text]에 맞은 가장 좋은 꼴. 안 맞으면 null. [spaced]면 색인 꼴(`n i s h i - o i`)이다.
  SearchTextMatch? match(String text, {bool spaced = false}) {
    final units = _units(text, spaced: spaced);
    SearchTextMatch? best;
    for (final query in _queries) {
      if (query.isEmpty) continue;
      for (var start = 0; start < units.length; start++) {
        if (units[start].ch != query.first && !(latin && _sameNasal(units, start, query.first))) continue;
        if (latin && !units[start].boundary) continue;
        var at = start;
        var k = 0;
        var skipped = 0;
        var swapped = false;
        while (k < query.length && at < units.length) {
          if (units[at].ch == query[k]) {
            at++;
            k++;
          } else if (latin && _sameNasal(units, at, query[k])) {
            at++;
            k++;
            swapped = true;
          } else if (units[at].punct && k > 0) {
            at++;
            skipped++;
          } else {
            break;
          }
        }
        if (k < query.length) continue;
        final prefix = units.take(start).every((unit) => unit.punct);
        final exact = prefix && units.skip(at).every((unit) => unit.punct);
        final ends = at >= units.length || units[at].punct || units[at].boundary;
        final found = SearchTextMatch(
          exact: exact,
          prefix: prefix,
          clean: ends && skipped == 0 && !swapped,
        );
        if (best == null || found.rank < best.rank || (found.rank == best.rank && found.fit < best.fit)) best = found;
        if (best.exact && best.clean) return best;
      }
    }
    return best;
  }

  /// 이름의 [at]째 글자가 b·p·m 앞의 ん(m이나 n)이고 검색어 글자 [want]가 그 다른 쪽인가.
  static bool _sameNasal(List<_Unit> units, int at, String want) =>
      (want == 'm' || want == 'n') &&
      (units[at].ch == 'm' || units[at].ch == 'n') &&
      at + 1 < units.length &&
      const {'b', 'p', 'm'}.contains(units[at + 1].ch);

  /// [text]에 맞는가.
  bool matches(String text, {bool spaced = false}) => match(text, spaced: spaced) != null;
}

/// 색인 검색 문장에서 문장 부호를 건너뛰고 견줄 글자들. 앱의 [SearchMatcher]와 같은 규칙을 SQL로 앞당겨 걸러
/// 후보 상한에 엉뚱한 이름이 차지 않게 한다. 검색어에 부호가 있으면 원문 그대로만 견준다.
/// 접은 꼴([foldSearchText])의 부호다: 전각 부호는 반각으로, 〈〉·「」·【】는 `(`·`)`로 이미 바뀌어 있다.
const searchSkippablePunctuation = ['-', '‐', '–', '(', ')', '.', "'", '’', '/', ',', '&', '!', '~', '〜', ':', '*', '⇔', '○', '•'];

/// 검색어의 접은 꼴에 부호가 있는가 ([searchSkippablePunctuation]으로 건너뛸 수 없는 검색어).
bool foldedHasPunctuation(String folded) => folded.split(' ').any((char) => char.isNotEmpty && !_wordChar.hasMatch(char));
