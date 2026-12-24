import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/date_text.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/long_word.dart';
import '../../../app/widgets/meter.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';
import '../controller/record_session_controller.dart';

/// 지금 떠 있는 승차권. 새 표가 오면 먼저 치운다.
OverlayEntry? _shownTicket;

/// 승차권이 자리 잡은 화면 경로. 저장 직후의 화면 이동(기록 화면 닫기)은 표가 다 내려오기 전이라 세지 않고,
/// 그 뒤에 경로가 이것과 달라지면 표를 닫는다. 자동 타이머가 없는 화면 읽기 사용자도 다른 화면에 표가 남지 않는다
String? _ticketHome;

/// 라우터가 마지막으로 알린 경로.
String? _lastLocation;

/// 지금 떠 있는 승차권을 바로 닫는다.
void dismissRideTicket() {
  final entry = _shownTicket;
  _shownTicket = null;
  _ticketHome = null;
  if (entry?.mounted ?? false) entry!.remove();
}

/// 라우터의 경로가 바뀔 때마다 부른다. 승차권이 자리 잡은 뒤 경로가 바뀌면 닫는다.
void rideTicketRouteChanged(String location) {
  _lastLocation = location;
  final home = _ticketHome;
  if (home != null && home != location) dismissRideTicket();
}

/// 앱 라우터(router.dart)의 경로 바뀜을 승차권에 잇는다.
void watchRideTicketRoutes(GoRouter router) {
  String location() => router.routerDelegate.currentConfiguration.uri.toString();
  rideTicketRouteChanged(location());
  router.routerDelegate.addListener(() => rideTicketRouteChanged(location()));
}

/// 저장 확인. 표 한 장이 위에서 내려오고 5초 뒤 사라진다. 흐름을 막지 않는다 (DESIGN §8.0).
/// 닫기 단추로 바로 닫을 수 있고, 다음 저장이 오거나 화면 경로가 바뀌어도 닫힌다.
void showRideTicket(
  BuildContext context,
  RideTicketData data, {
  required VoidCallback onUndo,
}) {
  final overlay = Overlay.of(context, rootOverlay: true);
  dismissRideTicket();
  late final OverlayEntry entry;
  void close() {
    if (identical(_shownTicket, entry)) {
      _shownTicket = null;
      _ticketHome = null;
    }
    if (entry.mounted) entry.remove();
  }

  entry = OverlayEntry(
    builder: (context) => _TicketDrop(
      onDone: close,
      onSettled: () {
        if (identical(_shownTicket, entry)) _ticketHome = _lastLocation;
      },
      child: RideTicket(
        data: data,
        onClose: close,
        onUndo: () {
          close();
          onUndo();
        },
      ),
    ),
  );
  _shownTicket = entry;
  overlay.insert(entry);
}

class _TicketDrop extends StatefulWidget {
  const _TicketDrop({required this.onDone, required this.onSettled, required this.child});

  final VoidCallback onDone;

  /// 다 내려왔다. 이때의 화면 경로를 표의 자리로 삼는다
  final VoidCallback onSettled;
  final Widget child;

  @override
  State<_TicketDrop> createState() => _TicketDropState();
}

class _TicketDropState extends State<_TicketDrop> with SingleTickerProviderStateMixin {
  late final _slide = AnimationController(vsync: this, duration: const Duration(milliseconds: 220));
  Timer? _timer;

  bool _started = false;

  @override
  void initState() {
    super.initState();
    _slide.forward().whenCompleteOrCancel(() {
      if (mounted) widget.onSettled();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // 화면 읽기·스위치 제어를 쓰면 5초 안에 「되돌리기」를 찾아 누르기 어렵다. 스스로 닫지 않는다(9회차 점검 A20)
    if (!MediaQuery.accessibleNavigationOf(context)) _timer = Timer(const Duration(seconds: 5), _leave);
  }

  Future<void> _leave() async {
    _timer?.cancel();
    if (!mounted) return;
    await _slide.reverse();
    widget.onDone();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _slide.dispose();
    super.dispose();
  }

  /// 카드만 차지한다. 아래(bottom)를 두지 않아 닿는 자리와 화면 읽기 영역이 카드 밖 화면을 덮지 않는다
  @override
  Widget build(BuildContext context) => Positioned(
        top: 0,
        left: 0,
        right: 0,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: SlideTransition(
              position: Tween(begin: const Offset(0, -1.4), end: Offset.zero)
                  .animate(CurvedAnimation(parent: _slide, curve: Curves.easeOut)),
              child: GestureDetector(
                onVerticalDragEnd: (drag) {
                  if ((drag.primaryVelocity ?? 0) < 0) _leave();
                },
                // 오버레이에는 글자 기본 모양이 없다. 표가 뜨면 화면 읽기가 내용을 읽는다
                child: Semantics(
                  container: true,
                  liveRegion: true,
                  child: Material(type: MaterialType.transparency, child: widget.child),
                ),
              ),
            ),
          ),
        ),
      );
}

class RideTicket extends StatelessWidget {
  const RideTicket({
    super.key,
    required this.data,
    required this.onUndo,
    this.onClose,
  });

  final RideTicketData data;
  final VoidCallback onUndo;

  /// 닫기 단추(✕). 없으면 단추를 그리지 않는다
  final VoidCallback? onClose;

  static const _stubWidth = 98.0;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final t = context.t.ticket;
    final raw = data.dateInput;
    final before = data.before;
    final after = data.after;
    final close = onClose;
    final daysLeft = data.daysLeft;
    final ticket = PhysicalShape(
      clipper: const _TicketShape(stubWidth: _stubWidth),
      color: tokens.paper,
      elevation: 8,
      shadowColor: Colors.black54,
      child: CustomPaint(
        painter: _Perforation(color: tokens.track, stubWidth: _stubWidth),
        // 「곧 탈 승차권」은 점선 테두리다: 아직 탄 표가 아니다 (DESIGN §5.5)
        foregroundPainter: daysLeft == null ? null : _PlannedBorder(color: tokens.linePlanned, stubWidth: _stubWidth),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 0, 12),
          child: Row(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    spacing: 2,
                    children: [
                      if (daysLeft != null)
                        Text(
                          '${context.t.planned.ticket} · ${context.t.planned.daysLeft(n: daysLeft)}',
                          style: text.labelSmall?.copyWith(color: tokens.linePlanned, fontWeight: FontWeight.w700),
                        ),
                      Text(data.lineName, style: text.labelMedium),
                      // 출발역이 「（臨）…」처럼 전각 여는 괄호로 시작하면 반각 폭으로 그려 위 노선 이름과 왼쪽 끝을 맞춘다 (13회차)
                      // 좁은 폭에서는 줄을 접는다. 한 줄 말줄임이면 영어 이름에서 도착역을 읽을 수 없었다
                      LayoutBuilder(
                        builder: (context, box) => NoWidowText(
                          '${data.fromName} → ${data.toName}',
                          japanese: true,
                          style: fitLongWord(context, '${data.fromName} → ${data.toName}', text.titleLarge?.copyWith(fontSize: 22), box.maxWidth),
                          maxLines: 4,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      NoWidowText(
                        [
                          if (raw == null) t.noDate else dateText(context.t, raw),
                          '${kmLabelOf(data.meters, estimated: data.kmEstimated)} km',
                        ].join(' · '),
                        style: text.bodySmall,
                      ),
                      if (daysLeft != null)
                        NoticeText(
                          data.newMeters > 0 ? context.t.planned.newKm(km: kmLabel(data.newMeters)) : context.t.planned.noNew,
                          style: text.bodySmall?.copyWith(fontWeight: FontWeight.w700, color: tokens.text),
                        ),
                      // 기준일보다 이른 날짜는 날짜 모름으로만 보이고 설명하지 않는다 (DESIGN §4.6)
                      if (before != null && after != null) ...[
                        const SizedBox(height: 6),
                        TweenAnimationBuilder<double>(
                          tween: Tween(begin: before.ratio, end: after.ratio),
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          builder: (context, value, _) => Meter(
                            ratio: value,
                            height: 6,
                            under: after.ratio,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Wrap(
                          spacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              percentChangeLabel(before, after, newMeters: data.newMeters),
                              style: text.bodySmall?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: tokens.text,
                              ),
                            ),
                            // 폐지 구간만 처음 탔으면 역대(폐선 포함) 기준의 완주율이다 (DESIGN §8.0)
                            if (data.allTime)
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  border: Border.all(color: tokens.textMuted),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 4),
                                  child: Text(
                                    t.allTime,
                                    style: text.labelSmall?.copyWith(color: tokens.textMuted),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                      Semantics(
                        button: true,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: onUndo,
                          child: Padding(
                            padding: const EdgeInsets.only(top: 16, bottom: 16, right: 16),
                            child: Text(
                              t.undo,
                              style: text.labelMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: tokens.lineRidden,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(
                width: _stubWidth,
                child: Center(
                  child: RideStamp(
                    label: data.planned ? t.plannedStamp : data.completed ? t.completeStamp : t.rideStamp,
                    date: raw,
                    color: data.planned ? tokens.linePlanned : null,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (close == null) return ticket;
    // 닫기 단추는 표 오른쪽 위 모서리(절취선 너머)에 48dp 터치 영역으로 늘 보인다
    return Stack(
      children: [
        ticket,
        Positioned(
          top: 0,
          right: 0,
          child: IconButton(
            tooltip: t.close,
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            iconSize: 18,
            color: tokens.textMuted,
            icon: const Icon(Icons.close),
            onPressed: close,
          ),
        ),
      ],
    );
  }
}

class RideStamp extends StatelessWidget {
  const RideStamp({super.key, required this.label, required this.date, this.color});

  final String label;
  final String? date;

  /// 도장 색. 없으면 빨강이다. 예정 표는 점선 색이다
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final color = this.color ?? context.tokens.lineClosedRidden;
    final day = date;
    final short = day != null && DateSpan.parse(day).isDay
        ? '${int.parse(day.substring(5, 7))}.${int.parse(day.substring(8, 10))}'
        : null;
    return Transform.rotate(
      angle: -10 * math.pi / 180,
      child: Container(
        width: 62,
        height: 62,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: color, width: 2.5),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // 일본어 글자라 일본어 글꼴 모양으로 그린다
            Text(
              label,
              locale: const Locale('ja'),
              style: TextStyle(
                color: color,
                fontSize: 16,
                fontWeight: FontWeight.w800,
                height: 1.1,
              ),
            ),
            if (short != null)
              Text(
                short,
                style: TextStyle(
                  color: color,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
          ],
          ),
        ),
      ),
    );
  }
}

/// 표의 윤곽. 절취선 양 끝에 구멍이 있다.
class _TicketShape extends CustomClipper<Path> {
  const _TicketShape({required this.stubWidth});

  final double stubWidth;

  static const _radius = 14.0;
  static const _notch = 9.0;

  @override
  Path getClip(Size size) {
    final x = size.width - stubWidth;
    final body = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          const Radius.circular(_radius),
        ),
      );
    final holes = Path()
      ..addOval(Rect.fromCircle(center: Offset(x, 0), radius: _notch))
      ..addOval(
        Rect.fromCircle(center: Offset(x, size.height), radius: _notch),
      );
    return Path.combine(PathOperation.difference, body, holes);
  }

  @override
  bool shouldReclip(_TicketShape old) => old.stubWidth != stubWidth;
}

/// 「곧 탈 승차권」의 점선 테두리. 표 윤곽([_TicketShape])을 따라 짧은 점으로 긋는다.
class _PlannedBorder extends CustomPainter {
  const _PlannedBorder({required this.color, required this.stubWidth});

  final Color color;
  final double stubWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final outline = _TicketShape(stubWidth: stubWidth).getClip(size);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (final metric in outline.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 9) {
        canvas.drawPath(metric.extractPath(d, math.min(d + 4, metric.length)), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_PlannedBorder old) => old.color != color || old.stubWidth != stubWidth;
}

class _Perforation extends CustomPainter {
  const _Perforation({required this.color, required this.stubWidth});

  final Color color;
  final double stubWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width - stubWidth;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5;
    for (var y = 12.0; y < size.height - 10; y += 10) {
      canvas.drawLine(Offset(x, y), Offset(x, y + 5), paint);
    }
  }

  @override
  bool shouldRepaint(_Perforation old) =>
      old.color != color || old.stubWidth != stubWidth;
}
