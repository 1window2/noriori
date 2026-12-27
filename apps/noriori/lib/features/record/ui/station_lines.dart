import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/session_providers.dart';
import '../../../app/shown_name.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/long_word.dart';
import '../../../app/widgets/tap_semantics.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';
import '../controller/station_detail_controller.dart';
import 'line_mark.dart';
import 'station_actions.dart';
import 'station_number_mark.dart';

// 역 상세의 노선·운행 계통 줄과 역명판 띠 (DESIGN §8.4).

/// 역 상세의 좌우 여백.
const stationGutter = 20.0;

/// 노선 줄 전부. 회사별 제목은 두지 않고 줄 사이를 가는 선으로만 가른다.
class StationLineList extends ConsumerStatefulWidget {
  const StationLineList({super.key, required this.detail});

  final StationDetail detail;

  @override
  ConsumerState<StationLineList> createState() => _StationLineListState();
}

class _StationLineListState extends ConsumerState<StationLineList> {
  /// 「번호 없는 계통」을 편 노선.
  final _open = <String>{};

  StationDetail get _detail => widget.detail;

  String _serviceName(String id) => nameIn(_detail.serviceNames, id);

  void _openRow(StationLineRow row) {
    if (row.opensService) return openService(context, row.merged!, from: row.node);
    // 열람 전용 역은 고를 수 없어 그 자리로만 옮긴다
    final view = _detail.unit.viewOnly;
    recordLine(
      context,
      ref,
      lineId: row.lineId,
      routeId: row.line.routeId,
      fromNode: view ? null : row.node,
      focusNode: view ? row.node : null,
      dateUnknown: !row.running,
    );
  }

  /// 줄 첫 칸의 기호와 번호. 둘 다 없으면 띠와 같은 색의 네모다.
  List<StationNumberMark> _marksOf(StationLineRow row) {
    if (!row.running) {
      if (row.former.isEmpty) return [StationNumberMark(color: context.tokens.lineClosedUnridden.toARGB32() & 0xFFFFFF)];
      return [for (final number in row.former) StationNumberMark(number: number, former: true)];
    }
    if (row.numbers.isNotEmpty) return [for (final number in row.numbers) _numberMark(number)];
    // 노선에 기호가 없으면 합친 계통의 기호를 쓴다
    final owner = _symbolOwner(row);
    return _symbol(owner ?? row.lineId, owner == null ? _hueOf(row) : _detail.hues[owner] ?? _hueOf(row));
  }

  String? _symbolOwner(StationLineRow row) => [row.lineId, ?row.merged].where(_detail.marks.containsKey).firstOrNull;

  /// 노선 줄의 띠 색. 계통을 여는 줄과, 앞에 단 번호나 기호가 합친 계통의 것인 줄(도카이도 본선의 JK15)은 그 계통의 색이다. 앞의 표시와 띠가 한 색이다.
  int? _hueOf(StationLineRow row) {
    final merged = row.merged;
    final service = merged != null &&
        (row.opensService || (row.numbers.isEmpty ? _symbolOwner(row) == merged : row.numbers.first.serviceId != null));
    return (service ? _detail.hues[merged] : null) ?? _detail.hues[row.lineId];
  }

  List<StationNumberMark> _serviceMarks(StationServiceRow row) => row.numbers.isNotEmpty
      ? [for (final number in row.numbers) _numberMark(number)]
      : _symbol(row.serviceId, _detail.hues[row.serviceId]);

  StationNumberMark _numberMark(StationNumber number) {
    final face = _detail.faces[number]!;
    return StationNumberMark(number: number, mark: face.mark, color: face.color);
  }

  List<StationNumberMark> _symbol(String owner, int? hue) => [StationNumberMark(mark: _detail.marks[owner], color: hue)];

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final detail = _detail;
    final network = ref.watch(networkProvider);
    final visits = ref.watch(stationVisitsProvider(detail.unit));
    final scores = ref.watch(scoreTableProvider(const BasisCurrent())).value?.byLine;
    final marks = {for (final row in detail.rows) row: _marksOf(row)};
    final serviceMarks = {
      for (final row in detail.rows)
        for (final child in [...row.children, ...row.folded]) child: _serviceMarks(child),
    };
    final all = [
      for (final row in detail.rows) if (!row.header) ...marks[row]!,
      ...serviceMarks.values.expand((list) => list),
    ];
    // 이름이 모든 줄에서 같은 자리에서 시작하게 첫 칸을 가장 넓은 번호에 맞춘다. 기호도 번호도 하나 없는 역(増毛)은 첫 칸을 두지 않는다
    final numbered = all.any((mark) => mark.number != null);
    final column = numbered || all.any((mark) => mark.mark?.hasMark ?? false)
        ? [
            if (numbered) 64.0,
            for (final mark in all) StationNumberMark.widthOf(context, number: mark.number, mark: mark.mark, former: mark.former, size: mark.size),
          ].reduce(math.max)
        : null;
    final state = t.session.state;
    final children = <Widget>[];
    // 바로 위가 소제목이면 선을 긋지 않는다
    var bare = false;
    void add(Widget row) {
      if (children.isNotEmpty && !bare) {
        children.add(const Divider(height: 1, indent: stationGutter, endIndent: stationGutter));
      }
      children.add(row);
      bare = false;
    }

    final split = detail.rows.any((row) => row.here) && detail.rows.any((row) => !row.here);
    var headed = false;
    for (final row in detail.rows) {
      if (split && !row.here && !headed) {
        headed = true;
        children
          ..add(const Divider(height: 1))
          ..add(_SubHeading(t.station.otherLines));
        bare = true;
      }
      final name = nameIn(detail.lineNames, row.lineId);
      final tones = lineTones(network, row.lineId, date: DateSpan.parse(row.lastDay ?? detail.day));
      final stepped = visits.stepped(tones);
      final score = !row.running || scores == null ? null : scores[row.lineId];
      final merged = row.merged == null ? null : _serviceName(row.merged!);
      final status = switch (row.line.kind) {
        StationLineKind.stops => null,
        StationLineKind.suspended => row.line.offSeason ? state.offSeason : state.suspended,
        StationLineKind.notHere => t.search.stationIdleNow,
        StationLineKind.closed => detail.unit.viewOnly ? t.search.archive : t.mapSheet.closed,
      };
      final operator = detail.operatorNotes[row.lineId];
      final note = [
        if (merged != null && merged.isNotEmpty && merged != name) merged,
        ?operator,
        ?status,
        if (!row.running && row.lastDay != null) t.station.until(year: row.lastDay!.substring(0, 4)),
      ].join(' · ');
      add(_Row(
        key: ValueKey('station-line-${row.lineId}'),
        name: name,
        note: note.isEmpty ? null : note,
        marks: row.header || column == null ? const [] : marks[row]!,
        column: row.header ? null : column,
        header: row.header,
        percent: score == null ? null : percentLabel(score),
        info: () => openLine(context, row.lineId),
        dim: !row.running,
        track: row.header || row.track.isEmpty
            ? null
            : _TrackLook(
                row.track,
                names: detail.nodeNames,
                color: row.running ? colorOfHex(_hueOf(row)) : null,
                closed: !row.running,
                stepped: stepped,
              ),
        onTap: () => _openRow(row),
      ));
      _Row service(StationServiceRow child) => _Row(
            key: ValueKey('station-service-${row.lineId}-${child.serviceId}'),
            name: _serviceName(child.serviceId),
            marks: column == null ? const [] : serviceMarks[child]!,
            column: column,
            service: true,
            track: child.track.isEmpty
                ? null
                : _TrackLook(child.track, names: detail.nodeNames, color: colorOfHex(detail.hues[child.serviceId]), closed: false, stepped: stepped),
            onTap: () => openService(context, child.serviceId, from: child.node),
          );
      for (final child in row.children) {
        add(service(child));
      }
      if (row.folded.isNotEmpty) {
        final open = _open.contains(row.lineId);
        add(_FoldRow(
          label: t.station.unnumbered(n: row.folded.length),
          open: open,
          column: column,
          onTap: () => setState(() => open ? _open.remove(row.lineId) : _open.add(row.lineId)),
        ));
        if (open) {
          for (final child in row.folded) {
            add(service(child));
          }
        }
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: children);
  }
}

class _SubHeading extends StatelessWidget {
  const _SubHeading(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(stationGutter, 14, stationGutter, 2),
        child: Semantics(
          header: true,
          child: Text(label, style: Theme.of(context).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700)),
        ),
      );
}

/// 띠를 그리는 데 쓰는 것.
final class _TrackLook {
  const _TrackLook(this.track, {required this.names, required this.color, required this.closed, required this.stepped});

  final StationTrack track;
  final Map<String, String> names;

  /// 노선 색. 모르면 null이고 중립 톤으로 그린다.
  final Color? color;
  final bool closed;
  final bool stepped;

  String nameOf(String node) => nameIn(names, node);

  /// 이웃 역 전부(화면 읽기).
  List<String> get neighbours => [
        for (final side in [track.before, track.after])
          if (side != null) ...[nameOf(side.node), for (final other in side.others) nameOf(other.node)],
      ];
}

/// 노선 줄·계통 줄 하나. 첫 줄은 번호·이름·완주율이고 둘째 줄은 역명판 띠다.
class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.name,
    this.note,
    required this.marks,
    required this.column,
    this.header = false,
    this.percent,
    this.info,
    this.dim = false,
    this.service = false,
    required this.track,
    required this.onTap,
  });

  final String name;
  final String? note;
  final List<StationNumberMark> marks;

  /// 번호 칸의 폭. 머리글 줄이거나 역의 어느 줄에도 기호·번호가 없으면 null이고 이름이 맨 앞에서 시작한다.
  final double? column;

  /// 이름만 적는 머리글 줄.
  final bool header;
  final String? percent;
  final VoidCallback? info;
  final bool dim;
  final bool service;
  final _TrackLook? track;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => _build(
          context,
          track == null ? null : _StripPlan.of(context, track!, box.maxWidth - stationGutter * 2),
        ),
      );

  Widget _build(BuildContext context, _StripPlan? plan) {
    final t = context.t;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final color = dim ? tokens.textClosed : tokens.text;
    final nameStyle = text.titleMedium?.copyWith(fontSize: service ? 15 : 16, fontWeight: FontWeight.w500, height: 1.3, color: color);
    final line = lineMarkHeight(context, NumberSize.row);
    final sides = track?.neighbours ?? const <String>[];
    final numbers = [for (final mark in marks) ?mark.number?.text];
    // 갈라진 선로나 여러 줄로 접힌 이웃 역 이름만큼 줄이 높아진다
    final taller = plan == null ? 0.0 : math.max(0.0, plan.height - _StripPlan.flat(context));
    return Stack(
      children: [
        TapSemantics(
          container: true,
          label: [
            if (numbers.isEmpty)
              name
            else if (marks.any((mark) => mark.former))
              t.station.formerNumber(line: name, number: numbers.join(' · '))
            else
              t.station.number(line: name, number: numbers.join(' · ')),
            ?note,
            ?percent,
            if (sides.isNotEmpty) t.station.nextTo(names: sides.join(', ')),
          ].join(', '),
          onTap: onTap,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: header ? 48 : (service ? 63 : (note == null ? 68 : 76)) + taller, minWidth: double.infinity),
              child: Padding(
                padding: EdgeInsets.fromLTRB(stationGutter, header ? 12 : service ? 9 : 10, info == null ? stationGutter : 52, header ? 12 : 0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (column case final width?) ...[
                          SizedBox(
                            width: width,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 4,
                              children: [
                                for (final mark in marks) SizedBox(height: line, child: Align(alignment: AlignmentDirectional.centerStart, widthFactor: 1, child: mark)),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                        ],
                        Expanded(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(minHeight: line),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                LongWordText(name, style: nameStyle),
                                if (note case final note?) NamesText(note, style: text.bodySmall?.copyWith(color: dim ? tokens.textClosed : null)),
                              ],
                            ),
                          ),
                        ),
                        if (percent case final percent?)
                          Container(
                            height: line,
                            padding: const EdgeInsetsDirectional.only(start: 8),
                            alignment: AlignmentDirectional.centerEnd,
                            child: Text(percent, style: text.bodySmall?.copyWith(fontFeatures: tabularFigures)),
                          ),
                      ],
                    ),
                    if (plan != null) ...[
                      const SizedBox(height: 6),
                      // 띠는 정보 단추의 자리를 비우지 않고 화면 가운데에 둔다. 모든 줄의 역 점이 한 세로줄에 선다
                      SizedBox(height: plan.height),
                      SizedBox(height: service ? 9 : 10),
                    ] else if (!header)
                      const SizedBox(height: 10),
                  ],
                ),
              ),
            ),
          ),
        ),
        if ((track, plan) case (final track?, final plan?))
          Positioned(
            left: stationGutter,
            right: stationGutter,
            bottom: service ? 9 : 10,
            child: IgnorePointer(child: ExcludeSemantics(child: _TrackStrip(look: track, plan: plan))),
          ),
        if (info != null)
          Positioned(
            right: 4,
            top: header ? 0 : 10 + line / 2 - 24,
            child: IconButton(
              tooltip: t.mapSheet.lineInfo(line: name),
              constraints: const BoxConstraints.tightFor(width: 48, height: 48),
              padding: EdgeInsets.zero,
              iconSize: 20,
              icon: Icon(Icons.info_outline, color: dim ? tokens.textClosed : tokens.textMuted),
              onPressed: info,
            ),
          ),
      ],
    );
  }
}

/// 번호 없는 계통을 접은 줄.
class _FoldRow extends StatelessWidget {
  const _FoldRow({required this.label, required this.open, required this.column, required this.onTap});

  final String label;
  final bool open;
  final double? column;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return TapSemantics(
      container: true,
      label: label,
      expanded: open,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: EdgeInsets.only(left: stationGutter + (column == null ? 0 : column! + 12), right: stationGutter),
            child: Row(
              children: [
                Expanded(child: NoWidowText(label, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: tokens.textMuted))),
                Icon(open ? Icons.expand_less : Icons.expand_more, size: 20, color: tokens.textMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 역명판 띠의 자리: 선의 폭, 이름 칸의 폭, 가운데 점의 높이.
///
/// 선은 이름이 한 줄에 들 만큼만 양쪽에서 똑같이 줄어 점이 늘 화면 가운데에 선다. 가장 짧게 줄여도 들지 않는 이름은 세 줄까지 접는다.
/// 갈라지는 쪽은 갈래의 이름이 위, 본선의 이름이 곧은 선 끝이다. 갈래가 둘 이상이면 위에 「이름 외 n」으로 적는다.
final class _StripPlan {
  const _StripPlan._({required this.strip, required this.label, required this.up, required this.down, required this.rise, required this.line, required this.before, required this.after, required this.style});

  factory _StripPlan.of(BuildContext context, _TrackLook look, double width) {
    final style = Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.3);
    final scaler = MediaQuery.textScalerOf(context);
    final line = scaler.scale(style?.fontSize ?? 12) * 1.3;
    final forked = look.track.isForked;
    final rise = forked ? scaler.scale(riseHeight) : 0.0;
    final most = math.max(forked ? _forkedLeast : 0.0, math.min(_most, width * 0.4));
    final least = math.min(most, forked ? _forkedLeast : _least);
    _SideNames? names(TrackSide? side) => side == null
        ? null
        : (
            main: (name: look.nameOf(side.node), more: 0),
            upper: side.others.isEmpty ? null : (name: look.nameOf(side.others.first.node), more: side.others.length - 1),
          );
    final before = names(look.track.before), after = names(look.track.after);
    final labels = [for (final side in [before, after]) ...[?side?.main, ?side?.upper]];
    final longest = labels.map((label) => textWidth(context, _full(context, label), style)).fold(0.0, math.max).ceilToDouble() + 1;
    final strip = (width - _gap * 2 - longest * 2).clamp(least, most);
    final label = math.max(0.0, (width - strip - _gap * 2) / 2);
    ({_Label? main, _Label? upper}) placed(_SideNames? side) => (
          main: side == null ? null : _Label.fit(context, side.main, style, label),
          upper: side?.upper == null ? null : _Label.fit(context, side!.upper!, style, label),
        );
    final left = placed(before), right = placed(after);
    // 갈라지는 쪽의 두 이름은 서로 멀어지는 쪽으로 자란다. 갈라지지 않는 쪽은 점의 높이에서 위아래로 고르게 자란다
    var up = scaler.scale(16) / 2, down = up;
    for (final side in [left, right]) {
      final main = (side.main?.lines ?? 0) * line;
      if (side.upper case final upper?) {
        up = math.max(up, rise + math.max(scaler.scale(16) / 2, upper.lines * line - line / 2));
        down = math.max(down, main - line / 2);
      } else {
        up = math.max(up, main / 2);
        down = math.max(down, main / 2);
      }
    }
    return _StripPlan._(strip: strip, label: label, up: up, down: down, rise: rise, line: line, before: left, after: right, style: style);
  }

  /// 선의 가장 긴 폭과 가장 짧은 폭. 갈라지는 선은 굽을 자리가 있어야 해 덜 줄인다.
  static const _most = 140.0, _least = 72.0, _forkedLeast = 96.0;

  /// 선과 이름 사이.
  static const _gap = 6.0;

  /// 갈래가 본선 위로 올라가는 높이(글자 배율 1일 때).
  static const riseHeight = 18.0;

  /// 갈라지지 않고 이름이 한 줄씩인 띠의 높이.
  static double flat(BuildContext context) => MediaQuery.textScalerOf(context).scale(16);

  final double strip;
  final double label;

  /// 점에서 위·아래 끝까지.
  final double up;
  final double down;
  final double rise;

  /// 이름 한 줄의 높이.
  final double line;
  final ({_Label? main, _Label? upper}) before;
  final ({_Label? main, _Label? upper}) after;
  final TextStyle? style;

  double get height => up + down;
}

typedef _Name = ({String name, int more});
typedef _SideNames = ({_Name main, _Name? upper});

/// 이름 뒤에 「외 n」을 붙인 글. 「외 n」은 한 덩어리로 다음 줄에 간다.
String _full(BuildContext context, _Name label) {
  final name = namesOf(context, label.name);
  if (label.more == 0) return name;
  final text = context.t.station.more(name: name, n: label.more);
  final last = text.lastIndexOf(' ');
  return last <= name.length ? text : text.replaceRange(last, last + 1, '\u00A0');
}

/// 띠 끝의 이름 하나: 칸에 맞춘 글과 줄 수.
final class _Label {
  const _Label._(this.text, this.style, this.lines);

  /// [width]에 세 줄까지 접는다. 그래도 넘치면 이름만 줄이고 「외 n」은 남긴다.
  factory _Label.fit(BuildContext context, _Name label, TextStyle? style, double width) {
    final fitted = fitLongWord(context, label.name, style, width);
    var text = _full(context, label);
    var lines = textLines(context, text, fitted, width);
    var name = label.name.characters;
    while (lines > _most && name.length > 1) {
      name = name.skipLast(1);
      text = _full(context, (name: '${name.toString().trimRight()}…', more: label.more));
      lines = textLines(context, text, fitted, width);
    }
    return _Label._(text, fitted, lines);
  }

  static const _most = 3;

  final String text;
  final TextStyle? style;
  final int lines;
}

/// 역명판 띠: 이웃 역 이름 사이에 노선 색 선과 이 역의 점을 둔다. 누를 수 없다.
class _TrackStrip extends StatelessWidget {
  const _TrackStrip({required this.look, required this.plan});

  final _TrackLook look;
  final _StripPlan plan;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final color = look.closed ? tokens.lineClosedUnridden : look.color ?? routeNeutral(context, 0);
    final ink = look.closed ? tokens.textClosed : tokens.textMuted;
    List<Widget> names(({_Label? main, _Label? upper}) side, {required bool left}) {
      Widget at(_Label label, {double? top, double? bottom}) => Positioned(
            left: left ? 0 : null,
            right: left ? null : 0,
            width: plan.label,
            top: top,
            bottom: bottom,
            child: Text(
              label.text,
              semanticsLabel: spoken(label.text),
              style: label.style?.copyWith(color: ink),
              textAlign: left ? TextAlign.end : TextAlign.start,
              maxLines: _Label._most,
              overflow: TextOverflow.ellipsis,
            ),
          );
      return [
        if (side.main case final main?) at(main, top: plan.up - (side.upper == null ? main.lines * plan.line : plan.line) / 2),
        if (side.upper case final upper?) at(upper, bottom: plan.height - (plan.up - plan.rise + plan.line / 2)),
      ];
    }

    return SizedBox(
      height: plan.height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: plan.label + _StripPlan._gap,
            width: plan.strip,
            top: 0,
            bottom: 0,
            child: CustomPaint(
              painter: StationTrackPainter(
                track: look.track,
                color: color,
                edge: look.closed ? null : lineEdgeFor(color, tokens),
                ink: tokens.text,
                paper: tokens.paper,
                stepped: look.stepped,
                y: plan.up,
                rise: plan.rise,
              ),
            ),
          ),
          ...names(plan.before, left: true),
          ...names(plan.after, left: false),
        ],
      ),
    );
  }
}

/// 역명판 띠의 선과 역 점. 역 점은 늘 먹색이다: 노선 색은 선만 맡고, 찬 점은 다녀온 역이라는 뜻이다.
/// 본선은 곧은 4dp 선이고, 갈래는 점에서 위로 굽어 [rise]만큼 올라가 나란히 가는 3dp 선이다. 갈래가 여럿이어도 한 줄로 그린다.
class StationTrackPainter extends CustomPainter {
  const StationTrackPainter({
    required this.track,
    required this.color,
    required this.edge,
    required this.ink,
    required this.paper,
    required this.stepped,
    required this.y,
    this.rise = 0,
  });

  final StationTrack track;
  final Color color;

  /// 바탕에 묻히는 색이면 선 둘레에 두르는 색.
  final Color? edge;
  final Color ink;
  final Color paper;
  final bool stepped;

  /// 본선과 점의 높이(위에서).
  final double y;

  /// 갈래가 본선 위로 올라가는 높이.
  final double rise;

  /// 그릴 선: 길, 굵기, 파선인가. 갈래가 먼저고 본선이 그 위다.
  @visibleForTesting
  List<({Path path, double width, bool dashed})> lines(Size size) {
    final x = size.width / 2;
    final sides = [(track.before, -1.0, 0.0), (track.after, 1.0, size.width)];
    return [
      for (final (side, way, end) in sides)
        if (side != null && side.isForked)
          (
            path: Path()
              ..moveTo(x, y)
              ..cubicTo(x + way * 12, y, x + way * 12, y - rise, x + way * 26, y - rise)
              ..lineTo(end, y - rise),
            width: 3,
            dashed: side.others.every((other) => other.suspended),
          ),
      for (final (side, _, end) in sides)
        if (side != null)
          (
            path: Path()
              ..moveTo(x, y)
              ..lineTo(end, y),
            width: 4,
            dashed: side.suspended,
          ),
    ];
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final center = Offset(size.width / 2, y);
    final drawn = [for (final line in lines(size)) (path: line.dashed ? _dashed(line.path) : line.path, width: line.width)];
    for (final (pen, grow) in [if (edge case final edge?) (edge, 2.0), (color, 0.0)]) {
      for (final line in drawn) {
        canvas.drawPath(
          line.path,
          Paint()
            ..color = pen
            ..style = PaintingStyle.stroke
            ..strokeWidth = line.width + grow,
        );
      }
    }
    canvas
      ..drawCircle(center, 6, Paint()..color = stepped ? ink : paper)
      ..drawCircle(
        center,
        4.5,
        Paint()
          ..color = ink
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
  }

  /// 운휴 선로의 6/4 파선.
  static Path _dashed(Path path) {
    final out = Path();
    for (final metric in path.computeMetrics()) {
      for (var at = 0.0; at < metric.length; at += 10) {
        out.addPath(metric.extractPath(at, (at + 6).clamp(0, metric.length).toDouble()), Offset.zero);
      }
    }
    return out;
  }

  @override
  bool shouldRepaint(StationTrackPainter old) =>
      old.track != track || old.color != color || old.edge != edge || old.ink != ink || old.paper != paper || old.stepped != stepped || old.y != y || old.rise != rise;
}
