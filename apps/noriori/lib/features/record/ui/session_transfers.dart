// 역 줄의 환승 목록과 병주 끝 이름표, 그것을 읽는 글. session_lines.dart의 한 부분이다.
part of 'session_lines.dart';

/// 연결의 상대 역 이름. 같은 이름이거나 없으면 빈 글이다 (DESIGN §8.1 다른 이름 역)
String _linkStation(SelectorLink link, RecordSessionState state, String stop) {
  final other = link.otherNode == null ? '' : state.linkNameOf(link, link.otherNode!);
  return other == stop ? '' : other;
}

/// 연결 뒤의 끝난 해·운휴 중. 임시 운행만 있는 계통은 붙이지 않는다
String? _itemTail(BuildContext context, DisplayLink item, RecordSessionState state, {bool chained = false}) =>
    state.isTemporary ? null : linkYearTail(context, item.link, gone: item.gone, chained: chained, suspended: item.suspended);

/// 병주 끝 이름표의 상대 노선 이름(다른 이름 역이면 괄호)과 이어지는 노선 이름들
(String, List<String>) _laneEndNames(BuildContext context, LaneEnd end, RecordSessionState state, Map<String, String> lines, String stop) {
  final link = end.item.link;
  final station = _linkStation(link, state, stop);
  final name = nameIn(lines, link.otherLineId);
  return (
    _Entry(name, station, null, gone: false, lineId: link.otherLineId, language: Localizations.maybeLocaleOf(context)?.languageCode).text,
    // 그날 이름이 같은 노선으로 이어지면(2000년까지의 目蒲線: 지금의 目黒線과 多摩川線) 이름을 한 번만 적는다
    [for (final next in end.nexts) nameIn(lines, next.otherLineId)]..removeWhere((next) => next == name),
  );
}

/// 이관으로 이어받은 노선 [item]의 줄들: 이관 앞 노선마다 「이름 ~끝난 해」, 이어받은 노선은 「이름 해~」(이관 뒤 폐지됐으면 끝난 해)다.
/// `closed`면 폐선색으로 적는다. 이관이 없으면 비어 있다.
List<({String text, bool closed})> _handedTexts(
  BuildContext context,
  DisplayLink item, {
  required String stop,
  required RecordSessionState state,
  required Map<String, String> lines,
}) {
  if (item.before.isEmpty) return const [];
  String line(SelectorLink link, String tail) =>
      '${nameIn(lines, link.otherLineId)}${parenthesized(context, _linkStation(link, state, stop))} $tail'.trim();
  return [
    for (final old in item.before) (text: line(old, linkYearTail(context, old, gone: true) ?? ''), closed: true),
    (
      text: line(
        item.link,
        item.gone
            ? linkYearTail(context, item.link, gone: true, chained: true, suspended: item.suspended) ?? ''
            : context.t.session.state.since(year: yearOfRaw(item.link.validFromLo) ?? '?'),
      ),
      closed: item.gone,
    ),
  ];
}

/// 역 줄의 환승을 읽는 글. 화면의 환승 목록([_Transfers])과 같은 글이다: 이관 앞 노선과 끝난 해, 묶음마다의 노선 이름.
/// 병주 끝 이름표로 이미 읽는 노선은 되풀이하지 않는다.
List<String> _transferSpoken(
  BuildContext context,
  StopLine line,
  String stop,
  RecordSessionState state,
  Map<String, String> lines,
  DisplayRules rules,
) {
  final drawn = {for (final end in line.laneEnds) if (!end.item.gone) lines[end.item.link.otherLineId] ?? ''};
  final out = <String>[];
  for (final group in line.transfers) {
    for (final item in group.items) {
      out.addAll([for (final line in _handedTexts(context, item, stop: stop, state: state, lines: lines)) line.text]);
    }
    final entries = _entriesOf(
      context,
      group.items,
      stop: stop,
      state: state,
      lines: lines,
      sameCompany: (a, b) => rules.sameCompany(a, b, day: state.day),
      isJr: rules.isJr,
    )..removeWhere((e) => !e.gone && e.station.isEmpty && e.names.length == 1 && drawn.contains(e.first));
    out.addAll([for (final entry in entries) entry.text]);
  }
  return out;
}

/// 병주 끝 이름표를 읽는 글: 「○○선 종점」, 「○○선, △△선으로 이어짐」과 끝난 해
String _laneEndSpoken(BuildContext context, LaneEnd end, RecordSessionState state, Map<String, String> lines, String stop) {
  final t = context.t.session;
  final (name, nexts) = _laneEndNames(context, end, state, lines, stop);
  return [
    nexts.isNotEmpty
        ? t.spokenLaneNext(line: name, next: koDirectional(context, nexts.join(', ')))
        : end.terminus
            ? '$name ${t.laneTerminus}'
            : name,
    ?_itemTail(context, end.item, state),
  ].join(' ');
}

/// 병주 선이 역으로 꺾여 닫히는 상대의 이름표. 환승 목록 위에 두고 왼쪽 그림과 같은 모양의 표식을 단다 (DESIGN §8.1).
/// 상대가 거기서 끝나면 「○○선 종점」, 다른 노선으로 이어지면 「○○선 › △△선」이다. 위아래는 표식이 보여 준다.
/// 둘 이상이 함께 닫혀도 노선마다 한 줄이다 (사용자 결정 2026-12-01)
class _LaneEnds extends StatelessWidget {
  const _LaneEnds({required this.stop, required this.ends, required this.state, required this.lines});

  final String stop;
  final List<LaneEnd> ends;
  final RecordSessionState state;
  final Map<String, String> lines;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final style = Theme.of(context).textTheme.bodySmall;
    return LayoutBuilder(builder: (context, box) {
      final labels = <(LaneEnd, String)>[];
      for (final end in ends) {
        final label = _label(context, end, style, box.maxWidth - 18);
        // 그날 이름이 같은 노선은 한 줄이다
        if (!labels.any((x) => x.$1.start == end.start && x.$2 == label)) labels.add((end, label));
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 1,
        children: [
          for (final (end, label) in labels)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                SizedBox(
                  width: 14,
                  height: 16,
                  child: CustomPaint(painter: _HookPainter(start: end.start, color: end.faded ? tokens.selectorGone : tokens.lineUnridden)),
                ),
                Expanded(
                  child: Text(
                    label,
                    style: style?.copyWith(color: end.item.gone && !state.isTemporary ? tokens.textClosed : tokens.textMuted),
                  ),
                ),
              ],
            ),
        ],
      );
    });
  }

  /// 줄은 「›」 앞뒤와 이름 사이에서만 바뀌고, 줄 끝에 「·」을 남기지 않는다([nameLines]). 맨 뒤 이름에 「종점」과 끝난 해를 붙여 떨어지지 않게 한다
  String _label(BuildContext context, LaneEnd end, TextStyle? style, double room) {
    final (name, nexts) = _laneEndNames(context, end, state, lines, stop);
    final words = [name, ...nexts];
    words.last = [words.last, if (end.terminus) context.t.session.laneTerminus, ?_itemTail(context, end.item, state)].join(' ');
    final items = [for (final (i, word) in words.indexed) NameItem(word, joint: i == 1 ? NameJoint.arrow : NameJoint.dot)];
    return [for (final line in nameLines(context, items, style, room)) line.map((span) => span.text).join()].join('\n');
  }
}

/// 병주 선이 역으로 꺾이는 모양을 그대로 줄인 표식
class _HookPainter extends CustomPainter {
  const _HookPainter({required this.start, required this.color});

  final bool start;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    const x = 11.5;
    final y = start ? 5.0 : 11.0;
    canvas.drawCircle(Offset(3.6, y), 2.6, paint..strokeWidth = 1.6);
    canvas.drawPath(
      Path()
        ..moveTo(6.6, y)
        ..lineTo(x - 3, y)
        ..quadraticBezierTo(x, y, x, y + (start ? 3 : -3))
        ..lineTo(x, start ? 12.5 : 3.5),
      paint..strokeWidth = 1.8,
    );
  }

  @override
  bool shouldRepaint(_HookPainter old) => old.start != start || old.color != color;
}

/// 글자 한 조각. 같은 역의 같은 회사 노선은 한 조각으로 묶는다.
final class _Entry {
  _Entry(this.first, this.station, this.tail, {required this.gone, required this.lineId, required this.language})
      : shown = [first],
        names = {first};

  /// 화면에 적는 노선 이름들. 뒤 이름은 앞 노선과 같은 회사 앞머리를 뗀다
  final List<String> shown;

  /// 묶기 전 첫 노선 이름. 회사 앞머리를 비교한다.
  final String first;

  /// 한 줄에 모은 노선 이름(앞머리를 떼기 전)
  final Set<String> names;
  final String? lineId;
  final String station;
  final String? tail;
  final bool gone;

  /// 화면 언어. 괄호 꼴을 정한다: 영어는 앞을 띄우고(F8 2026-12-07), 일본어는 전각 괄호다(10-2회차 C5) ([parenText])
  final String? language;

  String get text => parts.join('·');

  /// [text]를 「·」에서 나눈 조각. 역 이름 괄호와 끝난 해는 맨 뒤 이름에 붙는다
  List<String> get parts => [
        ...shown.take(shown.length - 1),
        '${shown.last}${parenText(station, language)}${tail == null ? '' : ' $tail'}',
      ];
}

/// 같은 역의 같은 회사 노선을 묶은 글 조각들. 이관 앞 노선이 있는 것은 따로 적으므로 뺀다
List<_Entry> _entriesOf(
  BuildContext context,
  Iterable<DisplayLink> items, {
  required String stop,
  required RecordSessionState state,
  required Map<String, String> lines,
  required bool Function(String? a, String? b) sameCompany,
  required bool Function(String? line) isJr,
}) {
  final out = <_Entry>[];
  for (final item in items) {
    if (item.before.isNotEmpty) continue;
    final link = item.link;
    final station = _linkStation(link, state, stop);
    final name = nameIn(lines, link.otherLineId);
    final tail = _itemTail(context, item, state);
    final gone = item.gone && !state.isTemporary;
    // 그날 이름이 같은 노선(1988년까지 면허 보유자가 한 회사이던 神戸高速鉄道東西線의 세 노선)은 한 번만 적는다
    if (out.any((e) => e.station == station && e.gone == gone && e.tail == tail && e.names.contains(name))) continue;
    _Entry? same;
    for (final entry in out) {
      if (station.isNotEmpty &&
          !item.gone &&
          !entry.gone &&
          entry.station == station &&
          sameCompany(entry.lineId, link.otherLineId)) {
        same = entry;
      }
    }
    if (same != null) {
      // 앞 노선과 같은 회사 앞머리(낱말 단위)는 한 번만 적는다. 「고베 전철 아리마선·고베 고속선」
      same.shown.add(isJr(link.otherLineId) ? name : withoutSharedPrefix(name, same.first));
      same.names.add(name);
    } else {
      out.add(_Entry(name, station, tail, gone: gone, lineId: link.otherLineId, language: Localizations.maybeLocaleOf(context)?.languageCode));
    }
  }
  return out;
}

/// 역 이름 아래의 환승 목록. 묶음이 둘 이상이면 번호를 붙인다 (DESIGN §8.1).
class _Transfers extends StatelessWidget {
  const _Transfers({
    this.indent = 0,
    required this.stop,
    required this.groups,
    this.drawn = const {},
    required this.state,
    required this.lines,
    required this.sameCompany,
    required this.isJr,
  });

  /// 병주 끝 이름표가 있는 역에서 번호 없는 환승 글을 그 글과 맞춘다
  final double indent;
  final String stop;
  final List<TransferGroup> groups;

  /// 병주 끝 이름표에 이미 적은 노선 이름. 이름이 같은 다른 노선은 되풀이하지 않는다
  final Set<String> drawn;
  final RecordSessionState state;
  final Map<String, String> lines;
  final bool Function(String? a, String? b) sameCompany;
  final bool Function(String? line) isJr;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final children = <Widget>[];
    for (final group in groups) {
      for (final item in group.items) {
        // 이관 뒤 폐지되면 선은 3단계이고 글자는 폐선색이다 (DESIGN §8.1)
        for (final line in _handedTexts(context, item, stop: stop, state: state, lines: lines)) {
          children.add(NamesText(line.text, style: text.bodySmall?.copyWith(color: line.closed ? tokens.textClosed : tokens.textMuted)));
        }
      }
      final entries = _entriesOf(context, group.items, stop: stop, state: state, lines: lines, sameCompany: sameCompany, isJr: isJr)
        ..removeWhere((e) => !e.gone && e.station.isEmpty && e.names.length == 1 && drawn.contains(e.first));
      if (entries.isEmpty) continue;
      final body = NameList.items(
        [
          for (final entry in entries)
            for (final (i, part) in entry.parts.indexed)
              NameItem(part, color: entry.gone ? tokens.textClosed : tokens.textMuted, joint: i == 0 ? NameJoint.dot : NameJoint.tight),
        ],
        style: text.bodySmall,
        dotColor: tokens.textClosed,
        semanticsLabel: entries.map((e) => e.text).join(' · '),
      );
      final number = group.number;
      children.add(
        number == null
            ? Padding(padding: EdgeInsets.only(left: indent), child: body)
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  _NumberMark(number: number, gone: group.gone),
                  Expanded(child: body),
                ],
              ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 1,
      children: children,
    );
  }
}

/// 목록의 번호. 왼쪽 점의 번호와 같다.
class _NumberMark extends StatelessWidget {
  const _NumberMark({required this.number, required this.gone});

  final int number;
  final bool gone;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final color = gone ? tokens.selectorGone : tokens.lineUnridden;
    // 왼쪽 그림의 번호와 같은 크기로 둔다. 원 안의 숫자는 글자 배율을 따르지 않는다
    return MediaQuery.withNoTextScaling(child: Container(
      width: SelectorRuler.dotRadius * 2 + SelectorRuler.dotWidth,
      height: SelectorRuler.dotRadius * 2 + SelectorRuler.dotWidth,
      margin: const EdgeInsets.only(top: 1.5),
      alignment: Alignment.center,
      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: color, width: SelectorRuler.dotWidth)),
      child: Text(
        '$number',
        style: TextStyle(fontSize: SelectorRuler.numberSize, height: 1, fontWeight: FontWeight.w700, color: color),
      ),
    ));
  }
}
