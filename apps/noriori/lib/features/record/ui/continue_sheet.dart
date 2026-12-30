import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/session_providers.dart';
import '../../../app/shown_name.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/guarded_write.dart';
import '../../../app/widgets/line_strip_bar.dart';
import '../../../app/widgets/measure_size.dart';
import '../../../app/widgets/tap_semantics.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';
import '../controller/browse_controller.dart';
import '../controller/record_session_controller.dart';
import 'line_tile.dart';
import 'map_panel_look.dart';

/// 지도 홈 아래 패널 높이의 첫 추정값. 패널이 실제 높이를 재어 [ContinueSheet.height]로 알리기 전까지 카메라가 이만큼 비켜 앉는다.
const continueSheetHeight = 172.0;

/// 이만큼 기록이 있어야 끌어 올려 목록으로 펼친다. 적으면 가로 카드만으로 다 보여 펼칠 것이 없다 (13회차 실기기)
const continueSheetDragMin = 3;

/// 지도 아래의 "이어서 타기".
/// 기록이 [continueSheetDragMin]건보다 적으면 내용 높이에 딱 맞는 고정 패널이다(손잡이 없음, 끌어도 늘지 않음).
/// 그 이상이면 끌어 올려 기록 탭처럼 목록으로 펼치고, 펼친 높이는 목록 내용을 넘지 않는다.
/// 접힌 패널의 실제 높이를 [height]로 알린다. 지도가 카메라 여백·범례·축척·출처 자리를 맞춘다
class ContinueSheet extends ConsumerStatefulWidget {
  const ContinueSheet({super.key, this.height, this.suspended = false, this.hidden = false});

  /// 접힌 패널의 잰 높이를 받는 곳.
  final ValueNotifier<double>? height;

  /// 역 상세 패널이 앞에 떠 있다. 펼친 목록을 접고, 뒤로를 받지 않는다. 누름과 화면 읽기는 [MapPanelHost]가 막는다.
  final bool suspended;

  /// 스포트라이트가 가렸다. 펼친 목록은 그대로 두고 뒤로만 받지 않는다.
  final bool hidden;

  @override
  ConsumerState<ContinueSheet> createState() => _ContinueSheetState();
}

class _ContinueSheetState extends ConsumerState<ContinueSheet> with GuardedWrite {
  static const _full = 0.92;

  final _sheet = DraggableScrollableController();
  bool _open = false;

  /// 잰 높이: 손잡이·제목 줄, 가로 카드 줄, 목록 한 줄, 고정 패널 전체
  double? _head;
  double? _cards;
  double? _tile;
  double? _fixed;

  /// 접힌 높이의 비율.
  double _rest = 0;

  @override
  void didUpdateWidget(ContinueSheet old) {
    super.didUpdateWidget(old);
    if (!widget.suspended || old.suspended || !_open) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _sheet.isAttached) _sheet.jumpTo(_rest);
    });
  }

  @override
  void dispose() {
    _sheet.dispose();
    super.dispose();
  }

  Future<void> _go(String lineId) => guarded(() async {
        await ref.read(recordSessionProvider.notifier).open(lineId: lineId);
        if (mounted) unawaited(context.push('/record/session?back=1'));
      }, failed: context.t.app.loadFailed);

  void _toggle(double rest, double full) {
    // 시트가 붙기 전이나 떼어진 뒤의 누름은 옮길 것이 없다
    if (!_sheet.isAttached) return;
    unawaited(_sheet.animateTo(
      _open ? rest : full,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    ));
  }

  /// 잰 값을 고친다. 다시 지으며 접힌 높이를 알린다
  void _measured(void Function() change) {
    if (!mounted) return;
    setState(change);
  }

  /// 접힌 높이를 알린다. 짓는 중에 알리면 듣는 지도가 짓는 도중 다시 지어 달라고 하므로 이 프레임이 끝난 뒤 알린다
  void _report(double collapsed) {
    final height = widget.height;
    if (height == null || (height.value - collapsed).abs() < 0.5) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) height.value = collapsed;
    });
  }

  @override
  Widget build(BuildContext context) {
    final loaded = ref.watch(continueRowsProvider);
    final rows = loaded.value ?? const <LineRow>[];
    // 읽는 동안은 「첫 탑승 기록」 안내를 보이지 않는다. 기록이 있는데도 안내가 잠깐 비쳤다 (13회차)
    // 타는 중인 노선이 없어도 기록이 있으면(다 탄 노선이나 폐선만 탐) 첫 탑승이 아니다
    final any = rows.isEmpty ? ref.watch(anyRideProvider) : const AsyncData(true);
    final loading = !loaded.hasValue && !loaded.hasError || !any.hasValue && !any.hasError;
    if (loading || rows.length < continueSheetDragMin) {
      _open = false;
      final fixed = _fixed;
      if (fixed != null) _report(fixed);
      // 내용 높이에 딱 맞는 고정 패널. 끌기 손잡이도 끌어 올릴 목록도 없다
      return Align(
        alignment: Alignment.bottomCenter,
        child: MeasureSize(
          onSize: (size) => _measured(() => _fixed = size.height),
          child: _panel(
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 8),
                _header(),
                if (loading)
                  // 안내와 같은 높이의 빈자리. 패널 높이가 읽기 전후로 출렁이지 않는다
                  Visibility(visible: false, maintainSize: true, maintainAnimation: true, maintainState: true, child: _firstRide())
                else if (rows.isEmpty)
                  any.value ?? false ? _noneStarted() : _firstRide()
                else
                  _cardRow(rows),
              ],
            ),
          ),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        final collapsed = (_head ?? 0) + (_cards ?? 0);
        final known = _head != null && _cards != null;
        final rest = _rest = ((known ? collapsed : continueSheetHeight) / box.maxHeight).clamp(0.05, _full);
        if (known) _report(collapsed);
        // 펼친 높이는 목록 내용(머리 + 건수 × 줄 높이)까지다. 더 높이면 아래에 빈 화면이 생긴다
        final tile = _tile;
        final content = tile == null || _head == null ? null : _head! + rows.length * tile;
        final full = content == null ? _full : (content / box.maxHeight).clamp(rest, _full);
        return PopScope(
          canPop: !_open || widget.suspended || widget.hidden,
          onPopInvokedWithResult: (popped, _) {
            // 앞에 뜬 역 상세가 뒤로를 막았을 때도 불린다
            if (!popped && !widget.suspended && !widget.hidden) _toggle(rest, full);
          },
          child: NotificationListener<DraggableScrollableNotification>(
            onNotification: (note) {
              final open = note.extent > rest + 0.05;
              if (open != _open) setState(() => _open = open);
              return false;
            },
            child: DraggableScrollableSheet(
              controller: _sheet,
              initialChildSize: rest,
              minChildSize: rest,
              maxChildSize: full,
              snap: true,
              builder: (context, scroll) => _body(scroll, rows, rest, full),
            ),
          ),
        );
      },
    );
  }

  /// 패널 바탕. 역 상세 패널과 같다
  Widget _panel(Widget child) => DecoratedBox(decoration: mapPanelDecoration(context), child: child);

  /// 기록이 없을 때의 안내. 안내 문구 아래 여백은 12다
  Widget _firstRide() {
    final text = Theme.of(context).textTheme;
    final t = context.t.map;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 2,
        children: [
          Text(t.firstRide, style: text.titleMedium),
          NoticeText(t.firstRideHint, style: text.bodySmall),
        ],
      ),
    );
  }

  /// 기록은 있으나 타는 중인 노선이 없을 때. 남은 구간 화면과 같은 말이다
  Widget _noneStarted() => Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
        child: NoticeText(context.t.remaining.noneStarted, style: Theme.of(context).textTheme.bodyMedium),
      );

  /// 「이어서 타기」 제목과 추가 단추
  Widget _header() {
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final t = context.t.map;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 16, 0),
      child: Row(
        children: [
          Expanded(
            child: Text(
              t.continueTitle,
              style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          TapSemantics(
            label: t.add,
            onTap: () => context.push('/search'),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => context.push('/search'),
              // 단추는 작게 보여도 누르는 곳은 48dp다
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Material(
                  color: tokens.lineRidden,
                  borderRadius: BorderRadius.circular(999),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () => context.push('/search'),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 7, 14, 7),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 4,
                        children: [
                          Icon(Icons.add, size: 18, color: tokens.onAccent),
                          Text(
                            t.add,
                            style: text.labelLarge?.copyWith(
                              fontSize: 14,
                              color: tokens.onAccent,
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
        ],
      ),
    );
  }

  /// 가로로 넘기는 노선 카드 줄
  Widget _cardRow(List<LineRow> rows) {
    final book = ref.watch(nameBookProvider);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      // 카드 높이는 내용이 정한다. 가장 큰 카드에 맞춰 나란히 선다
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            for (final row in rows)
              _LineCard(
                row: row,
                name: nameIn(book.lines, row.line.lineId),
                onTap: () => _go(row.line.lineId),
              ),
          ],
        ),
      ),
    );
  }

  Widget _body(ScrollController scroll, List<LineRow> rows, double rest, double full) {
    final tokens = context.tokens;
    final t = context.t.map;
    final book = ref.watch(nameBookProvider);
    LineTile tile(LineRow row) => LineTile(
          row: row,
          title: nameIn(book.lines, row.line.lineId),
          onTap: () => _go(row.line.lineId),
        );
    return _panel(
      CustomScrollView(
        controller: scroll,
        slivers: [
          SliverToBoxAdapter(
            child: MeasureSize(
              onSize: (size) => _measured(() => _head = size.height),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TapSemantics(
                    label: t.sheetHandle,
                    onTap: () => _toggle(rest, full),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _toggle(rest, full),
                      child: Center(
                        child: Container(
                          margin: const EdgeInsets.only(top: 8, bottom: 6),
                          width: 36,
                          height: 4,
                          decoration: BoxDecoration(
                            color: tokens.track,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                    ),
                  ),
                  _header(),
                ],
              ),
            ),
          ),
          if (_open)
            SliverList.builder(
              itemCount: rows.length,
              itemBuilder: (context, index) => tile(rows[index]),
            )
          else
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MeasureSize(onSize: (size) => _measured(() => _cards = size.height), child: _cardRow(rows)),
                  // 펼친 목록 한 줄의 높이를 미리 잰다. 그리지 않고 자리도 차지하지 않는다
                  Offstage(child: MeasureSize(onSize: (size) => _measured(() => _tile = size.height), child: tile(rows.first))),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _LineCard extends StatelessWidget {
  const _LineCard({required this.row, required this.name, required this.onTap});

  final LineRow row;
  final String name;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final score = row.line.score;
    final left = context.t.map.left(km: kmLabel(score.remainingMeters));
    // 화면 읽기에 누를 수 있는 카드(버튼)로 노선·비율·남은 거리를 한 번에 읽힌다 (13회차 재검증)
    return TapSemantics(
      container: true,
      label: '$name, ${percentLabel(score)}, $left',
      onTap: onTap,
      child: Material(
      color: tokens.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: tokens.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          width: 214,
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 5,
            children: [
              Row(
                spacing: 6,
                children: [
                  Expanded(
                    child: Text(
                      name,
                      style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w500),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(percentLabel(score), style: text.titleSmall),
                ],
              ),
              LineStripBar(strip: row.strip),
              Text(left, style: text.labelSmall?.copyWith(color: tokens.textMuted)),
            ],
          ),
        ),
      ),
      ),
    );
  }
}
