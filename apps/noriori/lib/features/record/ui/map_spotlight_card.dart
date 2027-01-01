import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/session_providers.dart';
import '../../../app/spotlight_provider.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/long_word.dart';
import '../../../app/widgets/measure_size.dart';
import '../../../app/widgets/notice_snack.dart';
import '../../../app/widgets/pills.dart';
import '../../../app/widgets/tap_semantics.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';
import '../controller/journey_display.dart' show serviceNamesProvider;
import '../controller/spotlight_card_controller.dart';
import '../controller/train_catalog.dart';
import 'line_mark.dart';
import 'map_panel_look.dart';
import 'route_strip.dart';
import 'station_actions.dart';

/// 지도 스포트라이트의 카드 (DESIGN §7.2 「지도 스포트라이트」). 이어서 타기·역 상세와 같은 자리에 뜨고 끌지 않는다.
///
/// 뒤로는 세 걸음이다: 고른 역을 놓고, 펼친 노선 목록을 접고, 스포트라이트를 끝낸다.
class MapSpotlightCard extends ConsumerStatefulWidget {
  const MapSpotlightCard({super.key, required this.height, required this.shownHeight});

  /// 노선 목록을 접은 카드의 높이. 목록을 펼치고 접을 때는 바뀌지 않아 지도가 움직이지 않는다.
  final ValueNotifier<double> height;

  /// 지금 보이는 카드의 높이. 펼친 노선 목록도 든다. 지도 위의 단추와 출처(i)가 이 위로 비켜서고, 대상이나 기준역을 맞출 때 이만큼 비운다.
  final ValueNotifier<double> shownHeight;

  /// 카드가 차지할 수 있는 가장 큰 몫. 넘으면 안에서 굴린다.
  static const maxShare = 0.6;

  @override
  ConsumerState<MapSpotlightCard> createState() => _MapSpotlightCardState();
}

class _MapSpotlightCardState extends ConsumerState<MapSpotlightCard> {
  bool _open = false;

  void _back() {
    if (ref.read(spotlightPickProvider) != null) return ref.read(spotlightPickProvider.notifier).pick(null);
    if (_open) return setState(() => _open = false);
    leaveSpotlight(context, ref);
  }

  /// 꼴과 카드가 기다리는 표. 다른 화면도 쓰는 표라 실패하면 스스로 다시 읽고(38초까지), 그동안 꼴과 카드는 읽는 중으로 남는다.
  List<AsyncValue<Object?>> _tables = const [];

  /// 「다시 시도」를 누를 때 이미 알린 실패. 새로 읽은 결과가 올 때까지는 읽는 중으로 보인다.
  Set<StackTrace> _seen = const {};

  /// 읽지 못했는가. 스스로 다시 읽으며 기다리는 중([AsyncValue.retrying])이어도 실패는 바로 알린다.
  bool _failedNow(AsyncValue<Object?> value) =>
      value.hasError && (!value.isLoading || value.retrying) && !_seen.contains(value.stackTrace);

  /// 다시 읽는다. 꼴과 카드가 함께 읽는 표부터 비운다: 실패한 표가 남아 있으면 다시 읽어도 같은 실패다.
  void _retry() {
    setState(() => _seen = {
          for (final table in _tables) ?table.stackTrace,
        });
    ref
      ..invalidate(routeMarksProvider)
      ..invalidate(spotPlacesProvider)
      ..invalidate(serviceNamesProvider)
      ..invalidate(trainCatalogProvider)
      ..invalidate(spotlightResolverProvider)
      ..invalidate(spotlightCardProvider);
  }

  void _measured(Size size) {
    if (!mounted) return;
    widget.shownHeight.value = size.height;
    if (!_open) widget.height.value = size.height;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(spotlightProvider, (before, next) {
      if (_open && (next == null || !next.sameSubject(before))) setState(() => _open = false);
    });
    final loaded = ref.watch(spotlightCardProvider);
    final card = loaded.value;
    final shape = ref.watch(spotlightShapeProvider);
    final target = ref.watch(spotlightProvider)?.ref;
    _tables = [
      ref.watch(routeMarksProvider),
      if (target is SpotService) ref.watch(serviceNamesProvider),
      if (target is SpotTrain) ref.watch(trainCatalogProvider),
    ];
    final failed = [loaded, shape, ..._tables].any(_failedNow);
    final t = context.t.spotlight;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final picked = ref.watch(spotlightPickProvider);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _back();
      },
      child: LayoutBuilder(
        builder: (context, box) => Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: box.maxHeight * MapSpotlightCard.maxShare, minWidth: box.maxWidth),
            child: MeasureSize(
              onSize: _measured,
              child: DecoratedBox(
                decoration: mapPanelDecoration(context),
                child: Material(
                  type: MaterialType.transparency,
                  child: SafeArea(
                    top: false,
                    child: NoticeInset(
                      builder: (context, inset) => Padding(
                        padding: EdgeInsets.only(bottom: inset),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                const SizedBox(width: _gutter),
                                Expanded(child: Text(t.mode, style: text.labelSmall?.copyWith(color: tokens.textMuted))),
                                IconButton(
                                  key: const ValueKey('spotlight-close'),
                                  tooltip: t.close,
                                  constraints: const BoxConstraints.tightFor(width: 48, height: 48),
                                  padding: EdgeInsets.zero,
                                  iconSize: 20,
                                  icon: Icon(Icons.close, color: tokens.textMuted),
                                  onPressed: () => leaveSpotlight(context, ref),
                                ),
                                const SizedBox(width: 8),
                              ],
                            ),
                            if (card != null) ...[
                              Flexible(child: SingleChildScrollView(child: _Body(card: card, open: _open, onToggle: () => setState(() => _open = !_open)))),
                              _Foot(card: card, picked: picked),
                            ] else if (!failed && (loaded.isLoading || shape.isLoading))
                              const SizedBox(
                                key: ValueKey('spotlight-loading'),
                                height: 96,
                                child: Center(child: SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 3))),
                              )
                            else
                              // 읽지 못했거나, 그릴 선로가 없는 대상이다
                              Padding(
                                padding: EdgeInsets.fromLTRB(_gutter, 0, failed ? 8 : _gutter, failed ? 8 : 16),
                                child: Row(
                                  children: [
                                    Expanded(child: NoticeText(failed ? context.t.app.loadFailed : t.noPosition, style: text.bodyMedium)),
                                    if (failed)
                                      TextButton(
                                        key: const ValueKey('spotlight-retry'),
                                        style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
                                        onPressed: _retry,
                                        child: Text(context.t.start.retry),
                                      ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

const _gutter = 20.0;

/// 이름부터 경로 띠까지.
class _Body extends ConsumerWidget {
  const _Body({required this.card, required this.open, required this.onToggle});

  final SpotlightCard card;
  final bool open;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final shape = card.shape, branch = card.branch;
    final muted = text.bodySmall?.copyWith(color: tokens.textMuted);
    final mark = card.mark;
    final title = text.titleMedium?.copyWith(fontWeight: FontWeight.w700, height: 1.3);
    final sub = [card.operators, card.span].where((part) => part.isNotEmpty).join(' · ');
    final branches = shape.branches;
    final strip = branch.stripSegments;
    final coloured = {for (final segment in strip) segment.hue}.length > 1;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: _gutter),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (shape.ref is! SpotTrain) ...[
                  SizedBox(
                    height: MediaQuery.textScalerOf(context).scale(title?.fontSize ?? 16) * 1.3,
                    child: Center(child: LineMark(code: mark?.code, shape: mark?.shape, emblem: mark?.emblem, color: card.hue)),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: LayoutBuilder(builder: (context, box) {
                    final (name, style) = fitNameWithin(context, card.title, title, box.maxWidth, maxLines: 2);
                    return Semantics(
                      header: true,
                      child: Text.rich(
                        TextSpan(children: [
                          TextSpan(text: name),
                          for (final label in [?card.tag, ?card.era]) KindTag.span(label),
                        ]),
                        key: const ValueKey('spotlight-title'),
                        style: style,
                      ),
                    );
                  }),
                ),
              ],
            ),
          ),
          if (sub.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(_gutter, 2, _gutter, 0),
              child: NamesText(sub, style: muted),
            ),
          if (branches.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: FilterPillRow(
                key: const ValueKey('spotlight-branches'),
                left: _gutter,
                pills: [
                  for (final (i, other) in branches.indexed)
                    FilterPill(
                      label: other.label(card.nameOf),
                      selected: i == shape.activeBranch,
                      onTap: () => ref.read(spotlightProvider.notifier).showBranch(i),
                    ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: _gutter),
            child: _Counts(card: card, open: open, onToggle: onToggle),
          ),
          if (open)
            Padding(
              key: const ValueKey('spotlight-line-list'),
              padding: const EdgeInsets.fromLTRB(_gutter, 0, _gutter, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 6,
                children: [
                  for (final line in card.lines)
                    Row(
                      spacing: 8,
                      children: [
                        LineMarkSlot.of(line.mark, line.hue),
                        Expanded(child: LongWordText(line.name, style: text.bodySmall)),
                        if (line.meters case final meters?) Text('${kmLabel(meters)} km', style: muted?.copyWith(fontFeatures: tabularFigures)),
                      ],
                    ),
                ],
              ),
            ),
          if (coloured)
            Padding(
              padding: const EdgeInsets.fromLTRB(_gutter, 0, _gutter, 4),
              // 색을 모르는 구간은 지도와 같은 첫째 중립 톤이다
              child: RouteStrip(
                key: const ValueKey('spotlight-strip'),
                height: 8,
                pieces: [StripPiece([for (final segment in strip) (weight: segment.meters, color: colorOfHex(segment.hue) ?? tokens.routeNeutral)])],
                cuts: const [],
              ),
            ),
        ],
      ),
    );
  }
}

/// 정차·통과 역의 수와 거리, 경유 노선의 수. 노선이 둘 이상이면 눌러 카드 안에서 목록을 펼친다.
class _Counts extends StatelessWidget {
  const _Counts({required this.card, required this.open, required this.onToggle});

  final SpotlightCard card;
  final bool open;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final t = context.t.spotlight;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final branch = card.branch;
    // 이 노선이 이제 서지 않는 역은 지도에만 있고 역 수에는 들지 않는다
    final stops = branch.stops.length - branch.closedStops.length + branch.partialStops.length, passes = branch.passes.length;
    final km = '${kmLabel((branch.totalKm * 1000).round())} km';
    final style = text.bodySmall?.copyWith(color: tokens.textMuted);
    // 기호는 지도의 점과 같은 뜻이다. 화면 읽기에서는 빼고 읽는다. 통과의 점 앞에는 가운뎃점 대신 빈칸(U+2003)만 둔다: 점 둘이 나란해진다
    final (shown, said) = !card.shape.stopsKnown
        ? ([t.stations(n: stops + passes), t.unknown, km], null)
        : card.shape.ref is SpotLine
            ? ([t.stations(n: stops), km], null)
            : (['○ ${t.stops(n: stops)}${passes > 0 ? '\u2003• ${t.passes(n: passes)}' : ''}', km], [t.stops(n: stops), if (passes > 0) t.passes(n: passes), km]);
    final lines = card.lines.length;
    return Wrap(
      spacing: 12,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: lines > 1 ? 48 : 32),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            widthFactor: 1,
            child: NoWidowText(shown.join(' · '), style: style, semanticsLabel: said?.join(', ')),
          ),
        ),
        if (lines > 1)
          TapSemantics(
            label: '${t.lines(n: lines)}, ${open ? t.linesClose : t.linesOpen}',
            expanded: open,
            onTap: onToggle,
            child: InkWell(
              key: const ValueKey('spotlight-lines'),
              borderRadius: BorderRadius.circular(8),
              onTap: onToggle,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(t.lines(n: lines), style: style?.copyWith(color: tokens.text)),
                    Icon(open ? Icons.expand_less : Icons.expand_more, size: 20, color: tokens.textMuted),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// 맨 아래 줄: 기준역과 기록·노선 상세 단추, 역을 눌렀으면 그 역과 역 상세 단추.
class _Foot extends ConsumerWidget {
  const _Foot({required this.card, required this.picked});

  final SpotlightCard card;
  final String? picked;

  String _role(BuildContext context, String node, AnchorRole role) {
    final t = context.t.spotlight;
    return switch (role) {
      AnchorRole.stop => t.stop,
      AnchorRole.partial => context.t.train.partial,
      AnchorRole.pass => t.pass,
      AnchorRole.outside => t.outside,
      AnchorRole.unknown => t.unknown,
      // 다른 노선이 지금도 서는 역(筑肥線의 博多)은 폐역이 아니라 폐선 구간의 역이다
      AnchorRole.closed => card.closedStations.contains(node) ? context.t.station.closed : t.legendClosed,
    };
  }

  void _record(BuildContext context, WidgetRef ref) {
    final from = card.shape.matchedAnchorNodeId;
    final target = card.target;
    switch (card.shape.ref) {
      case SpotLine(:final lineId):
        // 역 상세의 줄에서 왔으면 그 줄을 눌렀을 때와 같은 것을 연다
        recordLine(
          context,
          ref,
          lineId: lineId,
          routeId: target.routeId,
          fromNode: target.routeId == null ? from : target.anchorNodeId,
          dateUnknown: card.closed || target.dateUnknown,
        );
      case SpotService(:final serviceId):
        openService(context, serviceId, from: from);
      case SpotTrain(:final trainId):
        openTrain(context, trainId, from: from);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.spotlight;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final shape = card.shape;
    final node = picked, anchor = shape.matchedAnchorNodeId ?? shape.anchorNodeId;
    Widget station(String name, List<String> notes, {VoidCallback? onTap, String? label}) {
      final row = ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.only(left: _gutter, right: 8),
          child: Row(
            children: [
              CustomPaint(size: const Size.square(16), painter: _StationDot(color: tokens.text, anchor: node == null)),
              const SizedBox(width: 8),
              Expanded(
                child: Text.rich(
                  TextSpan(children: [
                    TextSpan(text: namesOf(context, name), style: const TextStyle(fontWeight: FontWeight.w700)),
                    TextSpan(text: ' · ${notes.join(' · ')}', style: TextStyle(color: tokens.textMuted, fontSize: text.bodySmall?.fontSize)),
                  ]),
                  style: text.bodyMedium,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      );
      return onTap == null
          ? row
          : TapSemantics(
              label: [name, ...notes, ?label].join(', '),
              onTap: onTap,
              child: InkWell(key: const ValueKey('spotlight-anchor'), onTap: onTap, child: row),
            );
    }

    final record = card.target.recordable
        ? FilledButton(key: const ValueKey('spotlight-record'), onPressed: () => _record(context, ref), child: Text(context.t.session.save))
        : null;
    final info = shape.ref is SpotLine
        ? IconButton(
            tooltip: context.t.mapSheet.lineInfo(line: card.title),
            constraints: const BoxConstraints.tightFor(width: 48, height: 48),
            padding: EdgeInsets.zero,
            iconSize: 20,
            icon: Icon(Icons.info_outline, color: tokens.textMuted),
            onPressed: () => openLine(context, (shape.ref as SpotLine).lineId),
          )
        : null;
    final row = node != null
        ? station(card.nameOf(node), [_role(context, node, card.roleOf(node))])
        : anchor == null
            ? null
            : station(
                card.nameOf(anchor),
                [
                  t.anchor,
                  if (shape.anchorRole case final role? when role != AnchorRole.stop) _role(context, anchor, role),
                  if (!shape.anchorHasPosition) t.noPosition,
                ],
                label: t.refocus(name: card.nameOf(anchor)),
                onTap: shape.anchorHasPosition ? ref.read(spotlightRefocusProvider.notifier).ask : null,
              );
    final actions = node != null
        ? [
            TextButton(
              key: const ValueKey('spotlight-station'),
              onPressed: () => openStation(context, ref, node),
              child: Row(mainAxisSize: MainAxisSize.min, children: [Text(context.t.station.open), const Icon(Icons.chevron_right, size: 18)]),
            ),
          ]
        : [?info, ?record];
    if (row == null && actions.isEmpty) return const SizedBox(height: 12);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 1, indent: _gutter, endIndent: _gutter),
        Padding(
          // 채운 단추는 위의 구분선·경로 띠와 오른쪽 끝을 맞춘다. 바탕 없는 단추는 제 안쪽 여백이 있어 글과 그림이 그 끝에 온다(닫기 단추와 같다)
          padding: EdgeInsets.fromLTRB(0, 4, node == null && record != null ? _gutter : 8, 4),
          child: Row(children: [Expanded(child: row ?? const SizedBox(height: 48)), ...actions]),
        ),
      ],
    );
  }
}

/// 맨 아래 줄 앞의 표시. 지도의 점과 같은 뜻이다: 누른 역은 고리, 기준역([anchor])은 떨어진 고리를 두른 점이다.
class _StationDot extends CustomPainter {
  const _StationDot({required this.color, required this.anchor});

  final Color color;
  final bool anchor;

  @override
  void paint(Canvas canvas, Size size) {
    final at = size.center(Offset.zero), line = Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 1.8;
    canvas.drawCircle(at, anchor ? 7 : 5, line);
    if (anchor) canvas.drawCircle(at, 3.2, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_StationDot old) => old.color != color || old.anchor != anchor;
}
