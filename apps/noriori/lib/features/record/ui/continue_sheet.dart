import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/session_providers.dart';
import '../../../app/shown_name.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/guarded_write.dart';
import '../../../app/widgets/line_strip_bar.dart';
import '../../../app/widgets/tap_semantics.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';
import '../controller/browse_controller.dart';
import '../controller/record_session_controller.dart';
import 'line_tile.dart';

/// 지도 홈 아래 패널 높이의 첫 추정값. 패널이 실제 높이를 재어 [ContinueSheet.height]로 알리기 전까지 카메라가 이만큼 비켜 앉는다.
const continueSheetHeight = 172.0;

/// 이만큼 기록이 있어야 끌어 올려 목록으로 펼친다. 적으면 가로 카드만으로 다 보여 펼칠 것이 없다 (13회차 실기기)
const continueSheetDragMin = 3;

/// 지도 아래의 "이어서 타기".
/// 기록이 [continueSheetDragMin]건보다 적으면 내용 높이에 딱 맞는 고정 패널이다(손잡이 없음, 끌어도 늘지 않음).
/// 그 이상이면 끌어 올려 기록 탭처럼 목록으로 펼치고, 펼친 높이는 목록 내용을 넘지 않는다.
/// 접힌 패널의 실제 높이를 [height]로 알린다. 지도가 카메라 여백·범례·축척·출처 자리를 맞춘다
class ContinueSheet extends ConsumerStatefulWidget {
  const ContinueSheet({super.key, this.height});

  /// 접힌 패널의 잰 높이를 받는 곳.
  final ValueNotifier<double>? height;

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

  @override
  void dispose() {
    _sheet.dispose();
    super.dispose();
  }

  Future<void> _go(String lineId) => guarded(() async {
        await ref.read(recordSessionProvider.notifier).open(lineId: lineId);
        if (mounted) unawaited(context.push('/record/session?back=1'));
      }, failed: context.t.session.saveFailed);

  void _toggle(double rest, double full) => _sheet.animateTo(
        _open ? rest : full,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );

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
    final loading = !loaded.hasValue && !loaded.hasError;
    if (loading || rows.length < continueSheetDragMin) {
      _open = false;
      final fixed = _fixed;
      if (fixed != null) _report(fixed);
      // 내용 높이에 딱 맞는 고정 패널. 끌기 손잡이도 끌어 올릴 목록도 없다
      return Align(
        alignment: Alignment.bottomCenter,
        child: _Measure(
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
                  _firstRide()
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
        final rest = ((known ? collapsed : continueSheetHeight) / box.maxHeight).clamp(0.05, _full);
        if (known) _report(collapsed);
        // 펼친 높이는 목록 내용(머리 + 건수 × 줄 높이)까지다. 더 높이면 아래에 빈 화면이 생긴다
        final tile = _tile;
        final content = tile == null || _head == null ? null : _head! + rows.length * tile;
        final full = content == null ? _full : (content / box.maxHeight).clamp(rest, _full);
        return PopScope(
          canPop: !_open,
          onPopInvokedWithResult: (popped, _) {
            if (!popped) _toggle(rest, full);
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

  /// 패널 바탕. 위 모서리만 둥글고 그림자가 지도 쪽으로 진다
  Widget _panel(Widget child) => Container(
        decoration: BoxDecoration(
          color: context.tokens.paper,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          boxShadow: const [
            BoxShadow(color: Color(0x29000000), offset: Offset(0, -3), blurRadius: 16),
          ],
        ),
        child: child,
      );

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
            child: _Measure(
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
                  _Measure(onSize: (size) => _measured(() => _cards = size.height), child: _cardRow(rows)),
                  // 펼친 목록 한 줄의 높이를 미리 잰다. 그리지 않고 자리도 차지하지 않는다
                  Offstage(child: _Measure(onSize: (size) => _measured(() => _tile = size.height), child: tile(rows.first))),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// 자식의 배치 크기가 바뀌면 다음 프레임 앞에서 알린다
class _Measure extends SingleChildRenderObjectWidget {
  const _Measure({required this.onSize, required super.child});

  final ValueChanged<Size> onSize;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderMeasure(onSize);

  @override
  void updateRenderObject(BuildContext context, _RenderMeasure renderObject) => renderObject.onSize = onSize;
}

class _RenderMeasure extends RenderProxyBox {
  _RenderMeasure(this.onSize);

  ValueChanged<Size> onSize;
  Size? _last;

  @override
  void performLayout() {
    super.performLayout();
    if (size == _last) return;
    final measured = _last = size;
    // 배치 중에는 다시 그려 달라고 할 수 없다. 이 프레임이 끝난 뒤 알린다
    WidgetsBinding.instance.addPostFrameCallback((_) => onSize(measured));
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
