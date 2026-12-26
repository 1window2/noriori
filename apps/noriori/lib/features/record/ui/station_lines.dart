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

  /// 줄 첫 칸의 기호와 번호. 없으면 비어 있다.
  List<StationNumberMark> _marksOf(StationLineRow row) {
    if (!row.running) {
      return [for (final number in row.former) StationNumberMark(number: number, former: true)];
    }
    if (row.numbers.isNotEmpty) return [for (final number in row.numbers) _numberMark(number, NumberSize.line)];
    // 노선에 기호가 없으면 합친 계통의 기호를 쓰고, 둘 다 없으면 색 점이 띠와 같은 색이다
    final owner = [row.lineId, ?row.merged].where(_detail.marks.containsKey).firstOrNull;
    return _symbol(owner ?? row.lineId, owner == null ? _hueOf(row) : _detail.hues[owner] ?? _hueOf(row), NumberSize.line);
  }

  /// 노선 줄의 띠 색. 계통을 여는 줄은 그 계통의 색이다.
  int? _hueOf(StationLineRow row) => (row.opensService ? _detail.hues[row.merged!] : null) ?? _detail.hues[row.lineId];

  List<StationNumberMark> _serviceMarks(StationServiceRow row) => row.numbers.isNotEmpty
      ? [for (final number in row.numbers) _numberMark(number, NumberSize.service)]
      : _symbol(row.serviceId, _detail.hues[row.serviceId], NumberSize.service);

  StationNumberMark _numberMark(StationNumber number, double size) {
    final face = _detail.faces[number]!;
    return StationNumberMark(number: number, mark: face.mark, color: face.color, size: size);
  }

  List<StationNumberMark> _symbol(String owner, int? hue, double size) {
    final mark = _detail.marks[owner];
    return mark == null && hue == null ? const [] : [StationNumberMark(mark: mark, color: hue, size: size)];
  }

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
    // 이름이 모든 줄에서 같은 자리에서 시작하게 첫 칸을 가장 넓은 번호에 맞춘다
    var column = 64.0;
    for (final mark in [...marks.values, ...serviceMarks.values].expand((list) => list)) {
      final width = StationNumberMark.widthOf(context, number: mark.number, mark: mark.mark, former: mark.former, size: mark.size);
      if (width > column) column = width;
    }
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
        marks: row.header ? const [] : marks[row]!,
        column: row.header ? null : column,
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
            marks: serviceMarks[child]!,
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

  String? name(BuildContext context, TrackSide? side) {
    if (side == null) return null;
    final name = nameIn(names, side.node);
    return side.isForked ? context.t.station.more(name: name, n: side.extraCount) : name;
  }
}

/// 노선 줄·계통 줄 하나. 첫 줄은 번호·이름·완주율이고 둘째 줄은 역명판 띠다.
class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.name,
    this.note,
    required this.marks,
    required this.column,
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

  /// 번호 칸의 폭. 머리글 줄이면 null이고 이름이 맨 앞에서 시작한다.
  final double? column;
  final String? percent;
  final VoidCallback? info;
  final bool dim;
  final bool service;
  final _TrackLook? track;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final color = dim ? tokens.textClosed : tokens.text;
    final nameStyle = text.titleMedium?.copyWith(fontSize: service ? 15 : 16, fontWeight: FontWeight.w500, height: 1.3, color: color);
    final line = lineMarkHeight(context, service ? NumberSize.service : NumberSize.line);
    final track = this.track;
    final sides = track == null ? const <String>[] : [?track.name(context, track.track.before), ?track.name(context, track.track.after)];
    final numbers = [for (final mark in marks) ?mark.number?.text];
    final header = column == null;
    return Stack(
      children: [
        TapSemantics(
          container: true,
          label: [
            numbers.isEmpty ? name : t.station.number(line: name, number: numbers.join(' · ')),
            ?note,
            ?percent,
            if (sides.isNotEmpty) t.station.nextTo(names: sides.join(', ')),
          ].join(', '),
          onTap: onTap,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: header ? 48 : service ? 63 : (note == null ? 68 : 76), minWidth: double.infinity),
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
                    if (track != null) ...[
                      const SizedBox(height: 6),
                      // 띠는 정보 단추의 자리를 비우지 않고 화면 가운데에 둔다. 모든 줄의 역 점이 한 세로줄에 선다
                      SizedBox(height: _TrackStrip.heightOf(context)),
                      SizedBox(height: service ? 9 : 10),
                    ] else if (!header)
                      const SizedBox(height: 10),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (track != null)
          Positioned(
            left: stationGutter,
            right: stationGutter,
            bottom: service ? 9 : 10,
            child: IgnorePointer(child: ExcludeSemantics(child: _TrackStrip(look: track))),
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
  final double column;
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
            padding: EdgeInsets.only(left: stationGutter + column + 12, right: stationGutter),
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

/// 역명판 띠: 이웃 역 이름 사이에 노선 색 선과 이 역의 점을 둔다. 누를 수 없다.
class _TrackStrip extends StatelessWidget {
  const _TrackStrip({required this.look});

  final _TrackLook look;

  static double heightOf(BuildContext context) => MediaQuery.textScalerOf(context).scale(16);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final style = Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.3, color: look.closed ? tokens.textClosed : tokens.textMuted);
    final width = MediaQuery.sizeOf(context).width <= 340 ? 96.0 : 140.0;
    final color = look.closed ? tokens.lineClosedUnridden : look.color ?? routeNeutral(context, 0);
    Widget name(TrackSide? side, TextAlign align) => Expanded(
          child: Text(look.name(context, side) ?? '', style: style, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: align),
        );
    return SizedBox(
      height: heightOf(context),
      child: Row(
        spacing: 6,
        children: [
          name(look.track.before, TextAlign.end),
          CustomPaint(
            size: Size(width, 16),
            painter: StationTrackPainter(
              track: look.track,
              color: color,
              edge: look.closed ? null : lineEdgeFor(color, tokens),
              ink: tokens.text,
              paper: tokens.paper,
              stepped: look.stepped,
            ),
          ),
          name(look.track.after, TextAlign.start),
        ],
      ),
    );
  }
}

/// 역명판 띠의 선과 역 점. 역 점은 늘 먹색이다: 노선 색은 선만 맡고, 찬 점은 다녀온 역이라는 뜻이다.
class StationTrackPainter extends CustomPainter {
  const StationTrackPainter({required this.track, required this.color, required this.edge, required this.ink, required this.paper, required this.stepped});

  final StationTrack track;
  final Color color;

  /// 바탕에 묻히는 색이면 선 둘레에 두르는 색.
  final Color? edge;
  final Color ink;
  final Color paper;
  final bool stepped;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final center = size.center(Offset.zero);
    void side(TrackSide? side, double end) {
      if (side == null) return;
      final way = end < center.dx ? -1.0 : 1.0;
      final width = side.isForked ? 3.0 : 4.0;
      final paths = side.isForked
          ? [
              for (final y in [center.dy - 5, center.dy + 5])
                Path()
                  ..moveTo(center.dx, center.dy)
                  ..lineTo(center.dx + way * 10, center.dy)
                  ..cubicTo(center.dx + way * 18, center.dy, center.dx + way * 18, y, center.dx + way * 26, y)
                  ..lineTo(end, y),
            ]
          : [
              Path()
                ..moveTo(center.dx, center.dy)
                ..lineTo(end, center.dy),
            ];
      for (final (pen, grow) in [if (edge case final edge?) (edge, 2.0), (color, 0.0)]) {
        final paint = Paint()
          ..color = pen
          ..style = PaintingStyle.stroke
          ..strokeWidth = width + grow;
        for (final path in paths) {
          canvas.drawPath(side.suspended ? _dashed(path) : path, paint);
        }
      }
    }

    side(track.before, 0);
    side(track.after, size.width);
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
      old.track != track || old.color != color || old.edge != edge || old.ink != ink || old.paper != paper || old.stepped != stepped;
}
