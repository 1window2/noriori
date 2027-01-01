import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/date_text.dart';
import '../../../app/shown_name.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/long_word.dart';
import '../../../app/widgets/measure_size.dart';
import '../../../app/widgets/tap_semantics.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';
import '../controller/record_list_controller.dart' show VisitSummary;
import '../controller/station_detail_controller.dart';
import '../controller/train_catalog.dart' show StationTrainGroup, stationTrainsProvider;
import 'browse_screens.dart' show categoryName;
import 'emblem_art.dart';
import 'station_actions.dart';
import 'station_lines.dart';
import 'station_number_mark.dart';
import 'station_visits.dart';
import 'train_list.dart';

// 역 상세의 내용 (DESIGN §8.4). 지도의 패널과 `/station/:id` 화면이 같은 위젯을 쓴다.
// 위쪽([StationTop])은 접힌 패널에도 보이는 머리글·내 기록 띠·노선 줄이고, 아래([StationSections])는 펼쳤을 때의 절이다.

/// 머리글, 내 기록 띠, 노선 줄.
class StationTop extends StatelessWidget {
  const StationTop({super.key, required this.detail, this.titleKey, this.titleTop = 8, this.closeRoom = 0, this.onHeaderTap, this.onSummarySize});

  final StationDetail detail;

  /// 큰 역 이름의 자리. 패널이 이름이 가려졌는지 잴 때 쓴다.
  final Key? titleKey;

  /// 역 이름 위의 여백.
  final double titleTop;

  /// 이름 오른쪽에 비워 두는 닫기 단추 자리.
  final double closeRoom;

  /// 접힌 패널의 머리글을 눌렀다. 화면 읽기의 펼치기는 손잡이가 맡으므로 여기는 읽히지 않는다.
  final VoidCallback? onHeaderTap;

  /// 머리글과 내 기록 띠의 크기. 패널의 요약 자리가 이 높이다.
  final ValueChanged<Size>? onSummarySize;

  @override
  Widget build(BuildContext context) {
    final summary = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: onHeaderTap,
          child: StationHeader(detail: detail, titleKey: titleKey, top: titleTop, closeRoom: closeRoom),
        ),
        if (!detail.unit.viewOnly) StationRecordStrip(unit: detail.unit, name: detail.name) else const Divider(height: 1),
      ],
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (onSummarySize case final onSize?) MeasureSize(onSize: onSize, child: summary) else summary,
        StationLineList(detail: detail),
      ],
    );
  }
}

/// 역 이름, 한자(읽기)·영어, 상태와 번호.
class StationHeader extends StatelessWidget {
  const StationHeader({super.key, required this.detail, this.titleKey, this.top = 8, this.closeRoom = 0});

  final StationDetail detail;
  final Key? titleKey;
  final double top;
  final double closeRoom;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    const ja = Locale('ja');
    final japanese = detail.japanese;
    // 가나뿐인 이름(さっぽろ, トマム)의 읽기는 같은 말을 되풀이한다
    final reading = needsReading(japanese ?? detail.name) ? detail.reading : null;
    final small = text.labelMedium?.copyWith(fontSize: 13, fontWeight: FontWeight.w400, color: tokens.textMuted);
    final status = switch (detail.status) {
      StationStatus.open => null,
      StationStatus.suspended => (t.session.state.suspended, tokens.noticeSuspended),
      StationStatus.offSeason => (t.session.state.offSeason, tokens.noticeSeason),
      StationStatus.closed => (t.station.closed, tokens.noticeClosed),
      StationStatus.before => (t.station.before, tokens.noticeBefore),
    };
    final sub = [
      // 읽기는 한자 뒤 괄호에 적는다. 화면 이름이 한자면(일본어판) 괄호 없이 읽기만 남는다
      if (japanese != null)
        Text.rich(
          TextSpan(children: [
            TextSpan(text: japanese, style: text.titleMedium?.copyWith(fontSize: 16, fontWeight: FontWeight.w500, color: tokens.text)),
            if (reading != null) TextSpan(text: ' ($reading)', style: small),
          ]),
          locale: ja,
        )
      else if (reading != null)
        Text(reading, locale: ja, style: small),
      if (detail.english case final english?) Text(english, style: small?.copyWith(fontWeight: FontWeight.w500)),
    ];
    final pill = status == null
        ? null
        : Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(color: status.$2.box, borderRadius: BorderRadius.circular(4)),
            child: Text(status.$1, style: text.bodySmall?.copyWith(fontWeight: FontWeight.w700, color: status.$2.title)),
          );
    return Padding(
      padding: EdgeInsets.fromLTRB(stationGutter, top, stationGutter, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsetsDirectional.only(end: math.max(0, closeRoom - stationGutter)),
            child: LayoutBuilder(
              builder: (context, box) => Semantics(
                header: true,
                child: LongWordText(detail.name, key: titleKey, style: _titleStyle(context, box.maxWidth)),
              ),
            ),
          ),
          if (sub.isNotEmpty) ...[
            const SizedBox(height: 4),
            Wrap(spacing: 10, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.end, children: sub),
          ],
          // 상태 알약은 번호의 칸에 들지 않는다
          if (pill != null) ...[
            const SizedBox(height: 10),
            Align(alignment: AlignmentDirectional.centerStart, child: pill),
          ],
          if (detail.numbers.isNotEmpty) ...[
            const SizedBox(height: 10),
            StationNumberGrid(numbers: detail.numbers, former: detail.former),
          ],
        ],
      ),
    );
  }

  /// 역 이름은 28pt이고, 그 크기로 3줄이 되거나 낱말이 끊길 이름만 20pt로 낮춘다. 말줄임하지 않는다.
  TextStyle? _titleStyle(BuildContext context, double width) {
    final text = Theme.of(context).textTheme;
    final big = text.headlineMedium?.copyWith(height: 1.25);
    final latin = !RegExp(r'[\u3040-\u30ff\u4e00-\u9fff\uac00-\ud7af]').hasMatch(detail.name);
    final fits = textLines(context, detail.name, big, width) <= 2 && (!latin || longestPieceWidth(context, detail.name, big) <= width);
    return fits ? big : text.titleLarge;
  }
}

/// 머리글의 번호들. 한 줄에 다 들면 크게 한 줄이고, 작게 줄여 한 줄에 들면 작은 한 줄이고, 그래도 넘치면 작은 번호를 칸에 맞춘 표다.
///
/// 표의 칸은 모두 가장 넓은 번호의 폭이고, 칸 사이를 벌려 줄의 양 끝이 좌우 여백에 닿는다. 마지막 줄은 덜 차도 같은 칸에 선다.
/// 번호가 한 줄의 칸 수보다 적으면 벌리지 않는다.
class StationNumberGrid extends StatelessWidget {
  const StationNumberGrid({super.key, required this.numbers, required this.former});

  final List<StationNumberFace> numbers;
  final bool former;

  /// 큰 번호 한 줄의 사이와, 작은 번호 한 줄의 사이·표의 가장 좁은 칸 사이·줄 사이.
  static const _rowGap = 14.0, _gridGap = 10.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => ListenableBuilder(
          // 기호 그림을 읽은 뒤에야 폭이 정해지는 번호가 있다
          listenable: EmblemArts.instance.ready,
          builder: (context, _) => _grid(context, box.maxWidth),
        ),
      );

  String? _until(BuildContext context, StationNumberFace face) =>
      former && face.number.period.ended ? context.t.station.until(year: face.number.period.toHi.substring(0, 4)) : null;

  Widget _grid(BuildContext context, double width) {
    List<double> widths(double size) => [
          for (final face in numbers)
            StationNumberMark.widthOf(context, number: face.number, mark: face.mark, former: former, until: _until(context, face), size: size),
        ];
    final single = widths(NumberSize.header).reduce((a, b) => a + b) + _rowGap * (numbers.length - 1);
    if (single <= width) {
      return Row(spacing: _rowGap, children: [for (final face in numbers) _mark(context, face, NumberSize.header)]);
    }
    final small = widths(NumberSize.headerGrid);
    // 표로 나누기 전에 작은 번호 한 줄을 본다. 칸 폭을 맞추지 않으면 드는 번호가 있다(天王寺의 다섯)
    if (small.reduce((a, b) => a + b) + _gridGap * (numbers.length - 1) <= width) {
      return Row(spacing: _gridGap, children: [for (final face in numbers) _mark(context, face, NumberSize.headerGrid)]);
    }
    final cell = small.reduce(math.max);
    final columns = math.max(1, ((width + _gridGap) / (cell + _gridGap)).floor());
    final gap = numbers.length < columns ? _gridGap : (columns > 1 ? (width - columns * cell) / (columns - 1) : 0.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: _gridGap,
      children: [
        for (var from = 0; from < numbers.length; from += columns)
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: gap,
            children: [
              for (final face in numbers.skip(from).take(columns))
                SizedBox(
                  width: cell,
                  child: Align(alignment: AlignmentDirectional.centerStart, child: _mark(context, face, NumberSize.headerGrid)),
                ),
            ],
          ),
      ],
    );
  }

  Widget _mark(BuildContext context, StationNumberFace face, double size) {
    final t = context.t.station;
    return StationNumberMark(
      number: face.number,
      mark: face.mark,
      color: face.color,
      former: former,
      until: _until(context, face),
      size: size,
      label: former
          ? t.formerNumber(line: face.owner, number: face.number.text)
          : face.owner.isEmpty
              ? t.numberOnly(number: face.number.text)
              : t.number(line: face.owner, number: face.number.text),
    );
  }
}

/// 펼쳤을 때의 절: 방문 기록, 간접환승, 연혁, 역 정보. 보일 것이 없는 절은 제목까지 없다.
class StationSections extends ConsumerWidget {
  const StationSections({super.key, required this.detail, required this.more});

  final StationDetail detail;
  final StationMore more;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t;
    final visits = ref.watch(stationVisitsProvider(detail.unit)).visits;
    // 정차역을 아는 열차만이다. 읽는 동안과 지금 서는 열차가 없는 역에는 절이 없다 (DESIGN §8.4)
    final trains = ref.watch(stationTrainsProvider(detail.unit)).value ?? const <StationTrainGroup>[];
    // 열람 전용 역은 모두 지도에 없어 따로 적지 않는다
    final unlocated = !detail.unit.viewOnly && !detail.hasPosition;
    final sections = [
      if (visits.isNotEmpty) _Section(title: t.station.visits, child: _VisitList(visits: visits)),
      if (trains.isNotEmpty)
        _Section(title: t.train.atStation, child: StationTrainList(key: const ValueKey('station-trains'), groups: trains, gutter: stationGutter)),
      if (more.transfers.isNotEmpty) _Section(title: t.transferKind.indirect, child: _Transfers(transfers: more.transfers)),
      if (more.history.isNotEmpty) _Section(title: t.station.history, child: _History(key: ValueKey(detail.unit.key), detail: detail, more: more)),
      if (more.hasInfo || detail.pref != null || unlocated)
        _Section(title: t.station.info, child: _Info(more: more, pref: detail.pref, unlocated: unlocated)),
    ];
    if (sections.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [const Divider(height: 1), ...sections, const SizedBox(height: 24)],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(stationGutter, 0, stationGutter, 6),
              child: Semantics(header: true, child: Text(title, style: Theme.of(context).textTheme.titleSmall)),
            ),
            child,
          ],
        ),
      );
}

class _VisitList extends ConsumerWidget {
  const _VisitList({required this.visits});

  final List<VisitSummary> visits;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t;
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final visit in visits)
          Padding(
            padding: const EdgeInsets.only(left: stationGutter, right: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    [
                      if (visit.tone case final tone?) tone == RailTone.jr ? t.common.jr : t.common.nonJr,
                      visitDateText(context, visit),
                    ].join(' · '),
                    style: text.bodyMedium?.copyWith(fontFeatures: tabularFigures),
                  ),
                ),
                IconButton(
                  tooltip: t.station.editDate,
                  constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                  iconSize: 20,
                  icon: Icon(Icons.edit_calendar_outlined, color: context.tokens.textMuted),
                  onPressed: () => editVisitDate(context, ref, visit),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: stationGutter),
          child: NoticeText(t.mapSheet.visitedHint, style: text.bodySmall),
        ),
      ],
    );
  }
}

class _Transfers extends ConsumerWidget {
  const _Transfers({required this.transfers});

  final List<StationTransferView> transfers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final t = context.t;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final transfer in transfers)
          TapSemantics(
            container: true,
            label: [transfer.name, if (transfer.numbers.isNotEmpty) t.station.numberOnly(number: transfer.numbers.map((face) => face.number.text).join(' · '))].join(', '),
            onTap: () => openStation(context, ref, transfer.node),
            child: InkWell(
              onTap: () => openStation(context, ref, transfer.node),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: stationGutter),
                child: CustomPaint(
                  painter: _WalkBarPainter(tokens.walkTransfer),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 52),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 8, 0, 8),
                      child: Row(
                        spacing: 8,
                        children: [
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 5,
                              children: [
                                LongWordText(transfer.name, style: Theme.of(context).textTheme.titleMedium),
                                if (transfer.numbers.isNotEmpty)
                                  Wrap(spacing: 10, runSpacing: 4, children: [
                                    for (final face in transfer.numbers)
                                      StationNumberMark(number: face.number, mark: face.mark, color: face.color, size: NumberSize.transfer),
                                  ]),
                              ],
                            ),
                          ),
                          Icon(Icons.chevron_right, size: 20, color: tokens.textMuted),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// 간접환승 줄 왼쪽의 2dp 파선. 노선도의 간접환승 선과 같은 색이다.
class _WalkBarPainter extends CustomPainter {
  const _WalkBarPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final pen = Paint()
      ..color = color
      ..strokeWidth = 2;
    for (var y = 4.0; y < size.height - 4; y += 7) {
      canvas.drawLine(Offset(1, y), Offset(1, math.min(y + 4, size.height - 4)), pen);
    }
  }

  @override
  bool shouldRepaint(_WalkBarPainter old) => old.color != color;
}

/// 연혁. 6건이 넘으면 처음 1건과 최근 4건만 보이고 펼친다.
class _History extends ConsumerStatefulWidget {
  const _History({super.key, required this.detail, required this.more});

  final StationDetail detail;
  final StationMore more;

  static const most = 6;

  @override
  ConsumerState<_History> createState() => _HistoryState();
}

class _HistoryState extends ConsumerState<_History> {
  bool _all = false;

  /// 날짜 글. 하루를 모르면 아는 만큼(달·해·해의 범위)만 적는다.
  String _date(StationHistoryRow row) {
    final t = context.t;
    if (row.exact) return dateText(t, row.lo);
    if (row.lo == NetPeriod.minDate) return t.station.until(year: row.hi.substring(0, 4));
    if (row.lo.substring(0, 7) == row.hi.substring(0, 7)) return dateText(t, '${row.lo.substring(0, 7)}-XX');
    if (sameYear(row.lo, row.hi)) return row.lo.substring(0, 4);
    return '${row.lo.substring(0, 4)}~${row.hi.substring(0, 4)}';
  }

  String _lines(StationEvent event) => [
        for (final id in event.lines) nameIn(widget.detail.lineNames, id),
        for (final id in event.services) nameIn(widget.detail.serviceNames, id),
      ].join('·');

  String _text(StationEvent event) {
    final t = context.t.station;
    String on(String what) => event.lines.isEmpty ? what : t.onLines(lines: _lines(event), what: what);
    return switch (event.kind) {
      StationEventKind.opened => event.lines.isEmpty && event.services.isEmpty ? t.opened : t.lineOpened(lines: _lines(event)),
      StationEventKind.closed => event.lines.isEmpty ? t.closing : t.lineClosed(lines: _lines(event)),
      StationEventKind.downgraded => on(t.downgraded),
      StationEventKind.moved || StationEventKind.movedAway => on(t.moved),
      StationEventKind.renamed => t.renamed(from: event.from ?? '', to: event.to ?? ''),
      StationEventKind.renumbered => t.renumbered(from: event.from ?? '', to: event.to ?? ''),
      StationEventKind.suspended => on(t.suspended),
      StationEventKind.resumed => on(t.resumed),
    };
  }

  @override
  Widget build(BuildContext context) {
    final rows = widget.more.history;
    final folded = !_all && rows.length > _History.most;
    final shown = folded ? [rows.first, ...rows.skip(rows.length - 4)] : rows;
    // 지금도 여는 역이면 선이 마지막 일 아래로 이어진다
    final open = widget.detail.status != StationStatus.closed || widget.detail.rows.any((row) => row.running);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, row) in shown.indexed) ...[
          _event(row, first: i == 0, last: i == shown.length - 1 && !open),
          if (folded && i == 0) _more(rows.length),
        ],
      ],
    );
  }

  double get _scale => MediaQuery.textScalerOf(context).scale(100) / 100;

  TextStyle? get _dateStyle => Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.5, fontFeatures: tabularFigures);

  /// 날짜 칸의 폭. 72에 글자 배율을 곱하고, 더 긴 날짜(영어 「Dec 19, 1997」)가 있으면 그만큼 넓혀 날짜가 접히지 않는다.
  double get _dateWidth => [
        72 * _scale,
        for (final row in widget.more.history) textWidth(context, _date(row), _dateStyle).ceilToDouble(),
      ].reduce(math.max);

  Widget _more(int count) {
    final label = context.t.station.allEvents(n: count);
    final tokens = context.tokens;
    final painter = _TimelinePainter(line: tokens.track, ink: tokens.text, paper: tokens.paper, scale: _scale, dateWidth: _dateWidth);
    return CustomPaint(
      painter: painter,
      child: Padding(
        padding: EdgeInsets.only(left: painter.textLeft - 12, right: stationGutter),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48), padding: const EdgeInsets.symmetric(horizontal: 12)),
            onPressed: () => setState(() => _all = true),
            child: Text(label),
          ),
        ),
      ),
    );
  }

  Widget _event(StationHistoryRow row, {required bool first, required bool last}) {
    final t = context.t.station;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final date = _date(row);
    final lines = <Widget>[];
    for (final event in row.events) {
      lines.add(NamesText(_text(event), style: text.bodyMedium));
      if (event.lastDay case final day? when event.lines.isEmpty) {
        lines.add(Text(t.lastDay(date: dateText(context.t, day)), style: text.bodySmall?.copyWith(fontFeatures: tabularFigures)));
      }
      if (event.other case final other?) {
        final label = event.kind == StationEventKind.movedAway ? t.afterMove : t.beforeMove;
        lines.add(TapSemantics(
          label: '$label, ${nameIn(widget.more.nodeNames, other)}',
          onTap: () => openStation(context, ref, other),
          child: InkWell(
            onTap: () => openStation(context, ref, other),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                widthFactor: 1,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(child: Text(label, style: text.labelMedium?.copyWith(color: tokens.text))),
                    Icon(Icons.chevron_right, size: 18, color: tokens.textMuted),
                  ],
                ),
              ),
            ),
          ),
        ));
      }
    }
    final painter = _TimelinePainter(line: tokens.track, ink: tokens.text, paper: tokens.paper, scale: _scale, dateWidth: _dateWidth, precision: row.precision, first: first, last: last);
    return CustomPaint(
      painter: painter,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(stationGutter, 7, stationGutter, 7),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: painter.dateWidth,
              child: Text(date, textAlign: TextAlign.end, style: _dateStyle),
            ),
            const SizedBox(width: _TimelinePainter.textGap),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 2, children: lines)),
          ],
        ),
      ),
    );
  }
}

/// 연혁의 세로선과 점: 하루로 아는 일은 고리, 달·해·범위로 아는 일은 세로 알약, 폐역은 차막이다.
class _TimelinePainter extends CustomPainter {
  const _TimelinePainter({required this.line, required this.ink, required this.paper, required this.scale, required this.dateWidth, this.precision, this.first = false, this.last = false});

  /// 날짜 칸과 글 사이. 가운데에 세로선이 선다.
  static const textGap = 36.0;

  /// 글이 시작하는 자리.
  double get textLeft => stationGutter + dateWidth + textGap;
  double get _x => stationGutter + dateWidth + textGap / 2;

  /// 첫 글줄의 가운데.
  double get _y => 7 + 9 * scale;

  final Color line;
  final Color ink;
  final Color paper;
  final double scale;

  /// 날짜 칸의 폭.
  final double dateWidth;
  final StationEventPrecision? precision;
  final bool first;
  final bool last;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rail = Paint()
      ..color = line
      ..strokeWidth = 4;
    canvas.drawLine(Offset(_x, first ? _y : 0), Offset(_x, last ? _y : size.height), rail);
    final at = Offset(_x, _y);
    final fill = Paint()..color = paper;
    final pen = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    switch (precision) {
      case null:
        break;
      case StationEventPrecision.exactDay:
        canvas
          ..drawCircle(at, 6, fill)
          ..drawCircle(at, 4.5, pen);
      case StationEventPrecision.approxOrRange:
        final capsule = RRect.fromRectAndRadius(Rect.fromCenter(center: at, width: 12, height: 20), const Radius.circular(6));
        canvas
          ..drawRRect(capsule, fill)
          ..drawRRect(capsule.deflate(1.5), pen);
      case StationEventPrecision.closure:
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromCenter(center: at, width: 16, height: 4), const Radius.circular(1)),
          Paint()..color = ink,
        );
    }
  }

  @override
  bool shouldRepaint(_TimelinePainter old) =>
      old.line != line || old.ink != ink || old.paper != paper || old.scale != scale || old.dateWidth != dateWidth || old.precision != precision || old.first != first || old.last != last;
}

class _Info extends StatelessWidget {
  const _Info({required this.more, required this.pref, required this.unlocated});

  final StationMore more;

  /// 도도부현(JIS 코드). 모르면 null이다.
  final int? pref;

  /// 좌표를 몰라 지도에 점이 없다.
  final bool unlocated;

  @override
  Widget build(BuildContext context) {
    final t = context.t.station;
    final text = Theme.of(context).textTheme;
    final rows = [
      if (pref case final pref?) (t.pref, [context.t.prefNames[pref - 1]]),
      if (unlocated) (t.location, [context.t.mapSheet.unlocated]),
      if (more.operators.isNotEmpty) (t.operators, more.operators),
      if (more.categories.isNotEmpty) (t.lineTypes, [for (final id in more.categories) categoryName(context, id)]),
      if (more.lineNames.isNotEmpty) (t.lineNames, [[for (final item in more.lineNames) t.listed(line: item.line, name: item.name)].join('\n')]),
      if (more.aliases.isNotEmpty) (t.aliases, more.aliases),
      if (more.formerNames.isNotEmpty) (t.formerNames, more.formerNames),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: stationGutter),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (label, names) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: MergeSemantics(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(width: 92, child: Text(label, style: text.bodySmall?.copyWith(height: 1.5))),
                    const SizedBox(width: 12),
                    Expanded(child: NameList(names, style: text.bodyMedium)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
