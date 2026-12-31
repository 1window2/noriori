import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/session_providers.dart';
import '../../../app/shown_name.dart';
import '../../../app/spotlight_provider.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/long_word.dart';
import '../../../app/widgets/tap_semantics.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';
import '../controller/station_detail_controller.dart';
import 'emblem_art.dart';
import 'line_mark.dart';
import 'spotlight_button.dart';
import 'station_actions.dart';
import 'station_number_mark.dart';

// 역 상세의 노선·운행 계통 줄과 역명판 띠 (DESIGN §8.4).

/// 역 상세의 좌우 여백.
const stationGutter = 20.0;

/// 노선 줄 전부. 회사별 제목은 두지 않는다. 노선에 딸린 운행 계통은 그 노선 밑에 세로 줄기로 묶고, 가는 선은 노선 묶음 사이에만 긋는다.
class StationLineList extends ConsumerWidget {
  const StationLineList({super.key, required this.detail});

  final StationDetail detail;

  String _serviceName(String id) => nameIn(detail.serviceNames, id);

  void _openRow(BuildContext context, WidgetRef ref, StationLineRow row) {
    if (row.opensService) return openService(context, row.merged!, from: row.node);
    // 열람 전용 역은 고를 수 없어 그 자리로만 옮긴다
    final view = detail.unit.viewOnly;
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

  /// 줄을 누르면 열리는 것을 지도에 비춘다. 닫힌 노선은 이 역에 서던 마지막 날의 모습이다. 열람 전용 역은 지도에 점이 없어 기준역이 없다.
  ///
  /// 그날을 쓸 수 없으면 지금 모습이고, 이 역은 경로 밖의 기준역(흐린 고리)으로 보인다: 승객을 받은 적이 해마다 잠깐뿐인 역(黒部峡谷 猫又·笹平)은
  /// 마지막 날이 없고, 기준일 전에 끝난 역(屯鶴峰)은 [Network.rideDate]가 그날을 날짜 모름으로 읽는다.
  void _showOnMap(BuildContext context, WidgetRef ref, SpotlightRef target, {required String node, String? lastDay, String? routeId, bool dateUnknown = false}) => openSpotlight(
        context,
        ref,
        MapSpotlightTarget(
          ref: target,
          day: lastDay == null ? null : DateSpan.parse(lastDay),
          anchorNodeId: detail.unit.viewOnly ? null : node,
          routeId: routeId,
          dateUnknown: dateUnknown,
        ),
      );

  /// 한 줄로 합친 운행 계통 [merged]의 말. 노선 이름과 구간만 다른 이름(게이비선 (미요시–히로시마))이면 구간만 적는다. 노선과 같은 이름이면 없다.
  static String? _mergedNote(BuildContext context, String line, String merged) {
    if (merged.isEmpty || merged == line) return null;
    final t = context.t.station;
    final match = _spanned.firstMatch(merged);
    if (match != null && line.endsWith(match.group(1)!)) return t.runsSpan(span: match.group(2)!.replaceAll(RegExp('[~〜～]'), '–'));
    return t.runsAs(name: merged);
  }

  static final _spanned = RegExp(r'^(.+?)\s*[(（]([^()（）]+[–~〜～][^()（）]+)[)）]$');

  /// 줄 첫 칸의 기호와 번호. 둘 다 없으면 띠와 같은 색의 네모다.
  List<StationNumberMark> _marksOf(BuildContext context, StationLineRow row) {
    if (!row.running) {
      if (row.former.isEmpty) return [StationNumberMark(color: context.tokens.lineClosedUnridden.toARGB32() & 0xFFFFFF)];
      return [for (final number in row.former) StationNumberMark(number: number, former: true)];
    }
    return _runningMarks(row);
  }

  List<StationNumberMark> _runningMarks(StationLineRow row) {
    if (row.numbers.isNotEmpty) return [for (final number in row.numbers) _numberMark(number, row.lineId == number.lineId ? null : row.merged, _hueOf(row))];
    // 노선에 기호가 없으면 합친 계통의 기호를 쓴다
    final owner = _symbolOwner(row);
    return _symbol(owner ?? row.lineId, owner == null ? _hueOf(row) : detail.hues[owner] ?? _hueOf(row));
  }

  String? _symbolOwner(StationLineRow row) => [row.lineId, ?row.merged].where(detail.marks.containsKey).firstOrNull;

  /// 노선 줄의 띠 색. 계통을 여는 줄과, 앞에 단 번호나 기호가 합친 계통의 것인 줄(도카이도 본선의 JK15)은 그 계통의 색이다. 앞의 표시와 띠가 한 색이다.
  int? _hueOf(StationLineRow row) {
    final merged = row.merged;
    final service = merged != null &&
        (row.opensService || (row.numbers.isEmpty ? _symbolOwner(row) == merged : row.numbers.first.serviceId != null));
    return (service ? detail.hues[merged] : null) ?? detail.hues[row.lineId];
  }

  List<StationNumberMark> _serviceMarks(StationServiceRow row) => row.numbers.isNotEmpty
      ? [for (final number in row.numbers) _numberMark(number, row.serviceId, detail.hues[row.serviceId])]
      : _symbol(row.serviceId, detail.hues[row.serviceId]);

  /// 번호의 그림. 운행 계통 [service]가 지나는 노선의 번호를 빌려 적었고 제 기호의 글자가 같으면, 숫자만 빌리고 그림과 색은 계통의 것이다
  /// (難波의 南海高野線은 초록 NK, 梅田의 阪急京都線은 초록 HK). 기호 없이 색 네모만인 번호도 그 줄의 띠([strip])와 같은 색이다(博多의 篠栗線 00은 노랑).
  /// 기호 그림이 있는 남의 번호(広島駅의 M12, 富山의 C10)는 회사의 그림 그대로다.
  StationNumberMark _numberMark(StationNumber number, String? service, int? strip) {
    final face = detail.faces[number]!;
    if (service != null && number.serviceId != service) {
      final own = detail.marks[service]?.where((symbol) => symbol.mark.code != null && symbol.mark.code == number.symbol).firstOrNull;
      if (own != null) return StationNumberMark(number: number, mark: own.mark, color: own.color ?? face.color);
      if (face.mark == null) return StationNumberMark(number: number, color: strip ?? face.color);
    }
    return StationNumberMark(number: number, mark: face.mark, color: face.color);
  }

  /// 다니는 노선 줄과 그 아래 계통 줄마다 앞에 단 표시와 띠의 색. 빌린 번호면 [borrower]가 그 계통이다. 화면을 그리지 않고 전국의 역을 견줄 때 쓴다.
  @visibleForTesting
  Iterable<({String line, String? borrower, List<StationNumberMark> marks, int? strip})> get looks sync* {
    for (final row in detail.rows) {
      if (!row.running) continue;
      yield (
        line: row.lineId,
        borrower: row.numbers.any((number) => row.lineId != number.lineId && number.serviceId != row.merged) ? row.merged : null,
        marks: _runningMarks(row),
        strip: _hueOf(row),
      );
      for (final child in row.children) {
        yield (
          line: row.lineId,
          borrower: child.numbers.any((number) => number.serviceId != child.serviceId) ? child.serviceId : null,
          marks: _serviceMarks(child),
          strip: detail.hues[child.serviceId],
        );
      }
    }
  }

  List<StationNumberMark> _symbol(String owner, int? hue) => switch (detail.marks[owner]) {
        final symbols? => [for (final symbol in symbols) StationNumberMark(mark: symbol.mark, color: symbol.color ?? hue)],
        null => [StationNumberMark(color: hue)],
      };

  /// 기호 그림을 다 읽으면 번호의 꼴(기호 + 숫자, 색 네모 + 숫자)이 바뀔 수 있어 첫 칸의 폭을 다시 잰다
  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ListenableBuilder(listenable: EmblemArts.instance.ready, builder: (context, _) => _lines(context, ref));

  Widget _lines(BuildContext context, WidgetRef ref) {
    final t = context.t;
    final network = ref.watch(networkProvider);
    final visits = ref.watch(stationVisitsProvider(detail.unit));
    final visitNodes = visitNodesOf(network, detail.unit);
    // 떨어진 옛 자리와 지금 역의 노선이 한 화면에 함께 나온다. 줄의 역 점은 그 줄이 서는 자리의 방문을 본다
    StationVisits visitsOf(StationLineRow row) => switch (visitNodes.contains(row.node) ? null : stationUnitOf(network, row.node)) {
          final other? => ref.watch(stationVisitsProvider(other)),
          null => visits,
        };
    final scores = ref.watch(scoreTableProvider(const BasisCurrent())).value?.byLine;
    final marks = {for (final row in detail.rows) row: _marksOf(context, row)};
    final serviceMarks = {
      for (final row in detail.rows)
        for (final child in row.children) child: [for (final mark in _serviceMarks(child)) mark.sized(NumberSize.transfer)],
    };
    final all = [
      for (final row in detail.rows) if (!row.header) for (final mark in marks[row]!) (mark, 0.0),
      for (final mark in serviceMarks.values.expand((list) => list)) (mark, _serviceIndent),
    ];
    // 이름이 모든 줄에서 같은 자리에서 시작하게 첫 칸을 가장 넓은 번호에 맞춘다. 계통의 번호는 작고 안으로 들어간다. 기호도 번호도 하나 없는 역(増毛)은 첫 칸을 두지 않는다
    final numbered = all.any((item) => item.$1.number != null);
    final column = numbered || all.any((item) => item.$1.mark?.hasMark ?? false)
        ? [
            if (numbered) 64.0,
            for (final (mark, indent) in all)
              indent + StationNumberMark.widthOf(context, number: mark.number, mark: mark.mark, former: mark.former, size: mark.size),
          ].reduce(math.max)
        : null;
    final state = t.session.state;
    final unmapped = ref.watch(unmappedLinesProvider).value ?? const <String>{};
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
      final stepped = visitsOf(row).stepped(tones);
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
        if (score != null) percentLabel(score),
        ?operator,
        if (merged != null) ?_mergedNote(context, name, merged),
        ?status,
        if (!row.running && row.lastDay != null) t.station.until(year: row.lastDay!.substring(0, 4)),
      ].join(' · ');
      final line = _Row(
        // 떨어진 옛 자리로 연 역은 같은 노선이 그 자리와 지금 역에 한 줄씩 나온다
        key: ValueKey(row.here && detail.unit.site.isNotEmpty ? 'station-site-${row.lineId}' : 'station-line-${row.lineId}'),
        name: name,
        // 완주율이 오기 전에도 둘째 줄의 자리를 지킨다. 읽고 나서 줄이 높아지면 누르려던 줄이 밀린다
        note: note.isNotEmpty ? note : row.running && scores == null ? '\u00A0' : null,
        marks: row.header || column == null ? const [] : marks[row]!,
        column: row.header ? null : column,
        header: row.header,
        info: () => openLine(context, row.lineId),
        map: unmapped.contains(row.lineId)
            ? null
            : () => _showOnMap(
                  context,
                  ref,
                  row.opensService ? SpotService(row.merged!) : SpotLine(row.lineId),
                  node: row.node,
                  lastDay: row.running ? null : row.lastDay,
                  routeId: row.opensService ? null : row.line.routeId,
                  dateUnknown: !row.running,
                ),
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
        onTap: () => _openRow(context, ref, row),
      );
      _Row service(StationServiceRow child) => _Row(
            key: ValueKey('station-service-${row.lineId}-${child.serviceId}'),
            name: _serviceName(child.serviceId),
            marks: column == null ? const [] : serviceMarks[child]!,
            column: column,
            service: true,
            track: child.track.isEmpty
                ? null
                : _TrackLook(child.track, names: detail.nodeNames, color: colorOfHex(detail.hues[child.serviceId]), closed: false, stepped: stepped),
            map: () => _showOnMap(context, ref, SpotService(child.serviceId), node: child.node),
            onTap: () => openService(context, child.serviceId, from: child.node),
          );
      add(row.children.isEmpty
          ? line
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [line, _ServiceGroup(key: ValueKey('station-services-${row.lineId}'), children: [for (final child in row.children) service(child)])],
            ));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: children);
  }
}

/// 계통 줄의 번호를 노선의 번호보다 안으로 들이는 폭.
const _serviceIndent = 12.0;

/// 한 노선에 딸린 운행 계통 줄들. 왼쪽 여백의 세로 줄기가 묶고, 줄기 위 끝 바로 옆에 「운행 계통」을 적는다. 낱낱의 줄이 읽기 글에 「운행 계통」을 넣으므로
/// 이 글은 읽지 않는다.
class _ServiceGroup extends StatelessWidget {
  const _ServiceGroup({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Stack(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(stationGutter, 2, stationGutter, 0),
              child: ExcludeSemantics(
                child: Text(
                  context.t.station.services(n: children.length),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(color: tokens.textMuted, fontWeight: FontWeight.w700),
                ),
              ),
            ),
            ...children,
          ],
        ),
        Positioned(
          key: const ValueKey('station-services-stem'),
          left: 8,
          top: 3,
          bottom: 10,
          width: 2,
          child: DecoratedBox(decoration: BoxDecoration(color: tokens.textClosed, borderRadius: BorderRadius.circular(1))),
        ),
      ],
    );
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

/// 노선 줄·계통 줄 하나. 번호·이름과 덧말(완주율이 맨 앞) 아래에 역명판 띠가 있고, 오른쪽에 노선 상세와 지도 단추가 선다.
class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.name,
    this.note,
    required this.marks,
    required this.column,
    this.header = false,
    this.info,
    this.map,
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
  final VoidCallback? info;

  /// 지도 단추. 노선 상세 단추가 없는 계통 줄에서도 같은 세로줄에 선다.
  final VoidCallback? map;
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
    final color = dim ? tokens.textMuted : tokens.text;
    final nameStyle = text.titleMedium?.copyWith(fontSize: service ? 15 : 16, fontWeight: service ? FontWeight.w400 : FontWeight.w500, height: 1.3, color: color);
    final line = lineMarkHeight(context, service ? NumberSize.transfer : NumberSize.row);
    // 단추(48)의 가운데를 첫 줄의 가운데에 맞춘다. 줄 밖으로 나간 단추는 그만큼 눌리지 않으므로, 위 여백을 늘려 단추가 줄 안에 다 들게 한다
    final top = header ? 12.0 : math.max(service ? 9.0 : 10.0, info == null && map == null ? 0.0 : 24 - line / 2);
    final buttonTop = header ? 0.0 : top + line / 2 - 24;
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
            if (service) t.service.kind,
            if (note case final note? when note.trim().isNotEmpty) note,
            if (sides.isNotEmpty) t.station.nextTo(names: sides.join(', ')),
          ].join(', '),
          onTap: onTap,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: header ? 48 : (service ? 63 : (note == null && dim ? 68 : 76)) + taller, minWidth: double.infinity),
              child: Padding(
                padding: EdgeInsets.fromLTRB(stationGutter, top, info != null ? 100 : map != null ? 52 : stationGutter, header ? 12 : 0),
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
                            child: Padding(
                              padding: EdgeInsetsDirectional.only(start: service ? _serviceIndent : 0),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: 4,
                                children: [
                                  for (final mark in marks) SizedBox(height: line, child: Align(alignment: AlignmentDirectional.centerStart, widthFactor: 1, child: mark)),
                                ],
                              ),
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
                                if (note case final note?) NamesText(note, style: text.bodySmall?.copyWith(color: dim ? tokens.textClosed : null, fontFeatures: tabularFigures)),
                              ],
                            ),
                          ),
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
            right: 52,
            top: buttonTop,
            child: IconButton(
              tooltip: t.mapSheet.lineInfo(line: name),
              constraints: const BoxConstraints.tightFor(width: 48, height: 48),
              padding: EdgeInsets.zero,
              iconSize: 20,
              icon: Icon(Icons.info_outline, color: dim ? tokens.textClosed : tokens.textMuted),
              onPressed: info,
            ),
          ),
        if (map != null)
          Positioned(
            right: 4,
            top: buttonTop,
            child: SpotlightButton(label: t.spotlight.mapOf(name: name), size: 20, color: dim ? tokens.textClosed : tokens.textMuted, onPressed: map),
          ),
      ],
    );
  }
}

/// 역명판 띠의 자리: 선의 폭, 이름 칸의 폭, 가운데 점의 높이.
///
/// 선은 이름이 한 줄에 들 만큼만 양쪽에서 똑같이 줄어 점이 늘 화면 가운데에 선다. 가장 짧게 줄여도 들지 않는 이름은 세 줄까지 접는다.
/// 갈라지는 쪽은 갈래의 이름이 위, 본선의 이름이 곧은 선 끝이다. 갈래가 둘 이상이면 위에 「이름 외 n」으로 적는다.
final class _StripPlan {
  const _StripPlan._({required this.strip, required this.label, required this.up, required this.down, required this.rise, required this.line, required this.before, required this.after});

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
    return _StripPlan._(strip: strip, label: label, up: up, down: down, rise: rise, line: line, before: left, after: right);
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
