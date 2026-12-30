import 'dart:async' show scheduleMicrotask, unawaited;
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/gestures.dart' show VelocityTracker;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/spotlight_provider.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/measure_size.dart';
import '../../../app/widgets/notice_snack.dart';
import '../../../app/widgets/tap_semantics.dart';
import '../../../i18n/strings.g.dart';
import '../controller/station_detail_controller.dart';
import 'continue_sheet.dart';
import 'map_panel_look.dart';
import 'map_spotlight_card.dart';
import 'station_body.dart';
import 'station_panel_detent.dart';

// 지도 아래의 패널 자리 (DESIGN §7.2·§7.5·§8.4). 이어서 타기 패널·역 상세 패널·스포트라이트 카드가 한 자리를 나눠 쓴다.
//
// 역 상세 패널은 지도를 막지 않는다. 뜬 채로 다른 역을 누르면 내용만 바뀌고, 지도의 빈 곳이나 선로를 누르면 닫힌다.
// 멈추는 자리는 넷이다: 닫힘(0), 요약(머리글·내 기록), 접힘(노선 줄까지 다 보이는 높이, 지도의 60%까지), 펼침(내용 전부, 검색창·칩에 걸리면 상태
// 표시줄 아래까지). 손을 떼면 빠르기와 끈 거리로 자리를 고른다([resolveDetent]).
// 접힌 패널은 펼친 내용의 맨 위 그대로라 끄는 동안 내용이 다시 놓이지 않는다. 아래 절은 접힌 채로 미리 읽어 둔다.

/// 지도 아래 패널의 자리. 하나만 살아 있다: 역 상세가 뜨면 이어서 타기는 접히고 누름과 화면 읽기에서 빠진다.
/// 스포트라이트 동안에는 둘 다 그대로 둔 채 감춘다: 끝내면 펼친 높이와 굴린 자리까지 앞의 모습이다.
class MapPanelHost extends ConsumerStatefulWidget {
  const MapPanelHost({super.key, required this.height, this.liveHeight, this.settled, this.overlay});

  /// 지도가 비켜 앉을 높이. 패널이 멈춘 뒤에만 바뀌고, 다 펼쳤을 때도 펼치기 전 높이 그대로다(지도가 뒤에서 움직이지 않게).
  final ValueNotifier<double> height;

  /// 끄는 동안에도 따라가는 높이. 지도의 오른쪽 단추가 패널 위 끝을 따라간다. 접힌 높이를 넘지 않는다.
  final ValueNotifier<double>? liveHeight;

  /// 역 상세가 멈출 때마다 하나씩 는다. 지도가 고른 역이 가렸는지 다시 본다.
  final ValueNotifier<int>? settled;

  /// 지도 위쪽 검색창·필터 칩의 아래 끝(안전 여백에서, dp). 펼친 역 상세가 칩을 자르지 않게 한다.
  final ValueNotifier<double>? overlay;

  @override
  ConsumerState<MapPanelHost> createState() => _MapPanelHostState();
}

class _MapPanelHostState extends ConsumerState<MapPanelHost> {
  final _continue = ValueNotifier<double>(continueSheetHeight);

  /// 스포트라이트 카드의 높이. 아직 재지 않았으면 0이다.
  final _card = ValueNotifier<double>(0);
  bool _spot = false;

  /// 역 상세 패널이 자리에 있다. 닫히는 동안에도 참이다.
  bool _mounted = false;

  /// 역 상세가 멈춰 이어서 타기를 가렸다. 움직이는 동안에는 뒤에 그려 두어 빈자리가 비치지 않는다.
  bool _covering = false;

  /// 마지막으로 멈춘 요약·접힘 높이.
  double? _rest;

  @override
  void initState() {
    super.initState();
    _continue.addListener(_tell);
    _card.addListener(_tell);
    _spot = ref.read(spotlightProvider) != null;
    _mounted = ref.read(stationPanelProvider) != null;
  }

  @override
  void dispose() {
    _continue.dispose();
    _card.dispose();
    super.dispose();
  }

  void _tell() {
    if (_spot && _card.value == 0) return;
    widget.height.value = _spot ? _card.value : (_mounted ? _rest : null) ?? _continue.value;
    widget.liveHeight?.value = widget.height.value;
  }

  /// 스포트라이트를 켜고 껐다. 짓는 도중이라 높이는 이 프레임이 끝난 뒤 알린다.
  void _spotlit(bool on) {
    if (_spot == on) return;
    _spot = on;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_spot) _card.value = 0;
      _tell();
    });
  }

  void _cover(bool on) {
    if (_covering != on) setState(() => _covering = on);
  }

  /// 역 상세가 [height]까지 올라와 움직인다. 이어서 타기보다 낮은 동안에만 이어서 타기가 뒤에 비친다.
  void _moved(double height) {
    final bare = height < _continue.value;
    _cover(!bare);
    if (!_spot) widget.liveHeight?.value = bare ? _continue.value : height;
  }

  void _settled(double height) {
    _rest = height;
    _tell();
    _cover(true);
    if (widget.settled case final tick?) tick.value++;
  }

  void _closed() {
    setState(() {
      _mounted = false;
      _covering = false;
      _rest = null;
    });
    _tell();
  }

  @override
  Widget build(BuildContext context) {
    _spotlit(ref.watch(spotlightProvider) != null);
    final target = ref.watch(stationPanelProvider);
    if (target != null) _mounted = true;
    final busy = _mounted;
    final spot = _spot;
    return Stack(
      fit: StackFit.expand,
      children: [
        Visibility(
          visible: !_covering && !spot,
          maintainState: true,
          maintainAnimation: true,
          maintainSize: true,
          child: ExcludeSemantics(
            excluding: busy || spot,
            child: IgnorePointer(ignoring: busy || spot, child: ContinueSheet(height: _continue, suspended: busy, hidden: spot)),
          ),
        ),
        if (busy)
          Visibility(
            visible: !spot,
            maintainState: true,
            maintainAnimation: true,
            maintainSize: true,
            child: StationPanel(
              target: target,
              overlay: widget.overlay,
              hidden: spot,
              onSettled: _settled,
              onMoving: _moved,
              onClosed: _closed,
            ),
          ),
        if (spot) MapSpotlightCard(height: _card),
      ],
    );
  }
}

/// 역 상세 패널. [target]이 없어지면 내려가고 다 내려간 뒤 [onClosed]를 부른다.
class StationPanel extends ConsumerStatefulWidget {
  const StationPanel({super.key, required this.target, this.overlay, this.hidden = false, required this.onSettled, required this.onMoving, required this.onClosed});

  final StationTarget? target;

  /// 지도 위쪽 검색창·필터 칩의 아래 끝(안전 여백에서, dp). 펼친 높이가 여기에 걸리면 화면 끝까지 펼친다.
  final ValueNotifier<double>? overlay;

  /// 스포트라이트가 가렸다. 뒤로를 받지 않는다.
  final bool hidden;

  /// 자리에 멈췄다. 지도가 비켜 앉을 높이(dp)를 알린다. 펼쳤으면 펼치기 전 자리의 높이다.
  final ValueChanged<double> onSettled;

  /// 움직이고 있다. 지금 높이(dp)를 알린다. 접힌 높이를 넘지 않는다.
  final ValueChanged<double> onMoving;
  final VoidCallback onClosed;

  /// 접힌 패널이 차지할 수 있는 가장 큰 몫.
  static const halfShare = 0.6;

  /// [SpotlightReturn]에 자리를 떠 두는 이름.
  static const returnKey = 'station-panel';

  @override
  ConsumerState<StationPanel> createState() => _StationPanelState();
}

/// 패널이 멈추는 높이(dp).
typedef _Stops = ({double? peek, double half, double full, double box, bool toTop});

/// 손이 닿은 동안의 기록. 처음 닿은 손가락만 따라간다.
final class _Grab {
  _Grab(PointerDownEvent event, {required this.px, required this.scrolled})
      : pointer = event.pointer,
        startY = event.position.dy,
        y = event.position.dy,
        tracker = VelocityTracker.withKind(event.kind)..addPosition(event.timeStamp, event.position);

  final int pointer;
  final double startY;
  double y;
  final VelocityTracker tracker;

  /// 닿을 때의 높이.
  final double px;

  /// 목록이 굴러가 있었다.
  bool scrolled;

  /// 손을 뗄 때의 빠르기(dp/s, 아래가 양수).
  double velocity = 0;
}

class _StationPanelState extends ConsumerState<StationPanel> with SingleTickerProviderStateMixin {
  static const _barHeight = 56.0;
  static const _titleTop = 19.0;

  final _sheet = DraggableScrollableController();
  ScrollController? _scroll;
  final _titleKey = GlobalKey();
  final _topKey = GlobalKey();

  StationTarget? _target;
  StationDetail? _detail;
  StationMore _more = StationMore.none;

  /// 잰 높이: 요약(머리글·내 기록 띠), 접힌 패널에 다 보이는 위쪽, 그 아래 절.
  double? _summary;
  double? _top;
  double _rest = 0;

  /// 큰 역 이름의 아래 끝(내용 맨 위에서).
  double _titleBottom = 0;

  /// 떠 있는 알림의 높이. 그만큼 올라가 방문 토글을 가리지 않는다.
  double _notice = 0;

  _Stops? _stops;

  /// 가려는 자리. 그 자리가 없는 역이면 [_at]이 대신할 자리를 정한다.
  StationPanelDetent _detent = StationPanelDetent.half;

  /// 펼치기 전에 멈췄던 자리. 펼친 동안 지도는 이 높이를 지킨다.
  StationPanelDetent _base = StationPanelDetent.half;

  /// 처음으로 자리까지 올라왔다.
  bool _opened = false;
  bool _gone = false;
  int _pointers = 0;
  _Grab? _grab;

  /// 위 막대를 끌고 있다. 놓은 뒤 자리에 닿을 때까지 막대를 남긴다.
  bool _barHeld = false;
  late final VoidCallback _release;

  /// 고른 역이 바뀐 차례. 다 내려간 뒤의 마무리([_dismissed])가 그사이 새로 고른 역을 닫지 않게 견준다
  int _targets = 0;

  /// 프로그램이 옮기는 중인 차례. 0이면 옮기지 않는다.
  int _moving = 0;
  int _moves = 0;
  late final _drive = AnimationController.unbounded(vsync: this)..addListener(() => _step?.call());
  VoidCallback? _step;

  /// 손을 뗀 패널의 용수철. 임계 감쇠라 튀지 않는다.
  static final _spring = SpringDescription.withDampingRatio(mass: 1, stiffness: 380, ratio: 1);

  /// 자리에 이만큼 다가오면 손끝에 알린다.
  static const _clickReach = 8.0;

  bool get _expandable => _stops != null && _stops!.full - _stops!.half > 0.5;
  bool get _summarizable => _stops?.peek != null;

  /// 이 역에서 실제로 서는 자리.
  StationPanelDetent get _at => switch (_detent) {
        StationPanelDetent.peek when !_summarizable => StationPanelDetent.half,
        StationPanelDetent.full when !_expandable => StationPanelDetent.half,
        final detent => detent,
      };
  bool get _full => _at == StationPanelDetent.full;

  double _heightOf(StationPanelDetent detent) => switch (detent) {
        StationPanelDetent.peek => _stops!.peek ?? _stops!.half,
        StationPanelDetent.half => _stops!.half,
        StationPanelDetent.full => _stops!.full,
      };

  @override
  void initState() {
    super.initState();
    _target = widget.target;
    _sheet.addListener(_followed);
    noticeHeight.addListener(_noticed);
    widget.overlay?.addListener(_overlaid);
    _notice = noticeHeight.value;
    final back = ref.read(spotlightReturnProvider);
    _detent = back.take<StationPanelDetent>(StationPanel.returnKey) ?? _detent;
    _release = back.keep(StationPanel.returnKey, () => _at);
  }

  @override
  void didUpdateWidget(StationPanel old) {
    super.didUpdateWidget(old);
    if (widget.overlay != old.overlay) {
      old.overlay?.removeListener(_overlaid);
      widget.overlay?.addListener(_overlaid);
    }
    // 스포트라이트에서 돌아왔다. 감춰진 채 그대로 있었어도 떠 둔 자리를 받는다
    final back = old.hidden && !widget.hidden ? ref.read(spotlightReturnProvider).take<StationPanelDetent>(StationPanel.returnKey) : null;
    final target = widget.target;
    if (target == null) {
      if (old.target != null) unawaited(_goTo(0));
      return;
    }
    if (back != null && back != _at) {
      _detent = back;
      WidgetsBinding.instance.addPostFrameCallback((_) => _retarget());
    }
    if (target != old.target) {
      _target = target;
      _targets++;
      // 요약으로 보던 중이면 새 역도 요약이다
      _detent = _at == StationPanelDetent.peek ? StationPanelDetent.peek : StationPanelDetent.half;
      // 다 내려간 그 프레임에 새 역을 골랐다. 바닥에서 다시 올라온다
      if (_gone) _gone = _opened = false;
      // 같은 역을 다시 눌렀거나 닫히던 중에 다시 열었으면 새로 잴 것이 없어 바로 제자리로 간다
      WidgetsBinding.instance.addPostFrameCallback((_) => _retarget());
    }
  }

  @override
  void dispose() {
    noticeHeight.removeListener(_noticed);
    widget.overlay?.removeListener(_overlaid);
    _release();
    _drive.dispose();
    _sheet.dispose();
    super.dispose();
  }

  void _noticed() {
    if (mounted && noticeHeight.value != _notice) setState(() => _notice = noticeHeight.value);
  }

  void _overlaid() {
    if (mounted) setState(() {});
  }

  double get _px => _sheet.isAttached ? _sheet.pixels : 0;

  /// 패널이 움직였다. 손을 뗀 채 멈추는 자리에 닿으면 멈춘 것이다.
  void _followed() {
    final stops = _stops;
    if (stops == null || !mounted || _gone) return;
    // 멈추는 자리가 바뀌어 높이가 잘리면 짓는 도중에 불린다. 그때는 이 프레임이 끝난 뒤 본다
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _followed());
      return;
    }
    final px = _px;
    void moving() => widget.onMoving(math.max(0, math.min(px, stops.half) - _notice));
    if (_pointers > 0 || _moving != 0) return moving();
    if (px <= 0.5) {
      if (_opened) _dismissed();
      return;
    }
    (px - _heightOf(_at)).abs() < 0.5 ? _rested() : moving();
  }

  void _rested() {
    _opened = true;
    if (_barHeld) setState(() => _barHeld = false);
    if (!_full) _base = _at;
    widget.onSettled(_heightOf(_base) - _notice);
  }

  /// 다 내려갔다. 끌어 내려 닫았으면 고른 역도 놓는다.
  void _dismissed() {
    if (_gone) return;
    _gone = true;
    final closing = _targets;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || closing != _targets) return;
      if (widget.target != null) ref.read(stationPanelProvider.notifier).close();
      widget.onClosed();
    });
  }

  /// 높이 [px]로 옮긴다. [flung]이면 손을 뗀 빠르기(dp/s, 위가 양수)를 이어받는 용수철이고, 목표에 다가오면 [onNear]를 한 번 부른다. 시트의 `animateTo`는 쓰지 않는다: 굴리던 관성이 끝나며 옮기기를 끊으면 중간에 선 채 끝났다는 소식도 오지 않는다.
  Future<void> _goTo(double px, {double? flung, VoidCallback? onNear, bool dismiss = false}) async {
    if (!mounted || !_sheet.isAttached || _stops == null) {
      if (px == 0 && mounted) _dismissed();
      return;
    }
    final turn = _moving = ++_moves;
    final from = _px;
    var near = onNear;
    void follow(double at) {
      _jump(at);
      if (near != null && (at - px).abs() <= _clickReach) {
        near!();
        near = null;
      }
    }

    if (MediaQuery.disableAnimationsOf(context) || (from - px).abs() < 0.5) {
      follow(px);
    } else if (flung != null) {
      // 끌어 내린 목록은 패널과 함께 맨 위로 돌아온다
      final scroll = _scroll, offset = scroll != null && scroll.hasClients && px < _stops!.full - 0.5 ? scroll.offset : 0.0;
      void slide(double at) {
        if (offset > 0 && scroll!.hasClients) scroll.jumpTo(offset * ((at - px) / (from - px)).clamp(0.0, 1.0));
        follow(at);
      }

      _step = () {
        final at = _drive.value;
        // 세게 놓아도 자리를 지나치지 않는다
        final past = from < px ? at >= px : at <= px;
        slide(past ? px : at);
        if (past) _drive.stop(canceled: false);
      };
      await _drive
          .animateWith(SpringSimulation(_spring, from, px, flung, tolerance: const Tolerance(distance: 0.5, velocity: 20)))
          .orCancel
          .catchError((_) {});
      if (mounted && turn == _moving) slide(px);
    } else {
      _step = () => follow(lerpDouble(from, px, Curves.easeOutCubic.transform(_drive.value))!);
      _drive.value = 0;
      // 손이 닿거나 다른 자리로 옮기면 여기서 끊긴다
      await _drive.animateTo(1, duration: const Duration(milliseconds: 220)).orCancel.catchError((_) {});
    }
    if (!mounted || turn != _moving) return;
    _moving = 0;
    // 내려가는 사이 새 역을 골랐으면 그 역의 자리로 간다([didUpdateWidget])
    if (px == 0) return dismiss || widget.target == null ? _dismissed() : null;
    _followed();
  }

  void _jump(double px) {
    if (_sheet.isAttached) _sheet.jumpTo((px / _stops!.box).clamp(0.0, 1.0));
  }

  /// 지금 가려는 자리로 맞춘다. 내용이 바뀌거나 잰 높이가 달라졌을 때 부른다.
  void _retarget() {
    final stops = _stops;
    if (!mounted || _gone || stops == null || stops.half <= 0 || widget.target == null || _pointers > 0 || !_sheet.isAttached) return;
    unawaited(_goTo(_heightOf(_at)));
  }

  void _settleAt(StationPanelDetent detent) {
    setState(() => _detent = detent);
    unawaited(_goTo(_heightOf(_at)));
  }

  /// 한 자리 펼친다.
  void _expand() {
    if (_stops == null) return;
    if (_at == StationPanelDetent.peek) return _settleAt(StationPanelDetent.half);
    if (_expandable && !_full) _settleAt(StationPanelDetent.full);
  }

  /// 접는다. 굴린 내용을 먼저 맨 위로 되돌려 접힌 패널이 머리글부터 보이게 한다.
  Future<void> _collapse([StationPanelDetent to = StationPanelDetent.half]) async {
    final scroll = _scroll;
    if (scroll != null && scroll.hasClients && scroll.offset > 0) {
      if (MediaQuery.disableAnimationsOf(context)) {
        scroll.jumpTo(0);
      } else {
        await scroll.animateTo(0, duration: const Duration(milliseconds: 160), curve: Curves.easeOut);
      }
      if (!mounted) return;
    }
    _settleAt(to);
  }

  void _close() => ref.read(stationPanelProvider.notifier).close();

  void _measuredSummary(Size size) {
    if (mounted && size.height != _summary) setState(() => _summary = size.height);
  }

  void _measuredTop(Size size) {
    if (!mounted) return;
    final title = _titleKey.currentContext?.findRenderObject();
    final top = _topKey.currentContext?.findRenderObject();
    final bottom = title is RenderBox && top is RenderBox && title.hasSize && title.attached
        ? title.localToGlobal(Offset(0, title.size.height), ancestor: top).dy
        : _titleBottom;
    setState(() {
      _top = size.height;
      _titleBottom = bottom;
    });
  }

  _Stops _stopsFor(BoxConstraints box, double statusBar) {
    final height = box.maxHeight;
    final cap = math.max(1.0, height - statusBar);
    final top = _top;
    if (top == null) return (peek: null, half: 0, full: cap, box: height, toTop: false);
    var all = math.min(top + _rest + _notice, cap);
    var half = math.min(math.min(top, height * StationPanel.halfShare) + _notice, all);
    if (all - half < detentFullReach) {
      half = all;
    } else if (height - all < statusBar + (widget.overlay?.value ?? 0)) {
      // 검색창·칩 가운데에 걸쳐 멈추면 칩이 반으로 잘려 보인다. 위까지 다 덮는다
      all = cap;
    }
    final peek = switch (_summary) { final summary? => math.min(summary + _notice, half), null => half };
    return (peek: half - peek < detentPeekReach ? null : peek, half: half, full: all, box: height, toTop: all >= cap - 0.5);
  }

  @override
  Widget build(BuildContext context) {
    final target = _target;
    if (target == null) return const SizedBox.shrink();
    ref.listen(stationDetailProvider(target), (_, next) {
      // 읽지 못했거나 이 판에 없는 역이면 빈 패널로 남지 않는다
      if (next.isLoading || next.value != null) return;
      if (next.hasError) showNotice(ScaffoldMessenger.of(context), context.t.app.loadFailed);
      _close();
      if (!_opened) _dismissed();
    });
    final loaded = ref.watch(stationDetailProvider(target)).value;
    final more = ref.watch(stationMoreProvider(target)).value;
    if (loaded != null) {
      final swapped = _detail != null && _detail!.target != loaded.target;
      _detail = loaded;
      _more = more ?? (swapped ? StationMore.none : _more);
      if (swapped) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scroll case final scroll? when mounted && scroll.hasClients && scroll.offset != 0) scroll.jumpTo(0);
          _retarget();
        });
      }
    }
    final detail = _detail;
    if (detail == null) return const SizedBox.shrink();
    return PopScope(
      canPop: widget.target == null || widget.hidden,
      onPopInvokedWithResult: (popped, _) {
        if (popped || widget.target == null || widget.hidden) return;
        if (_full) {
          unawaited(_collapse());
        } else {
          _close();
        }
      },
      child: IgnorePointer(
        ignoring: widget.target == null,
        child: LayoutBuilder(
          builder: (context, box) {
            // 끄는 동안에는 멈추는 자리를 바꾸지 않는다
            final stops = _pointers > 0 && _stops != null && _stops!.box == box.maxHeight ? _stops! : _stopsFor(box, MediaQuery.paddingOf(context).top);
            if (stops != _stops) {
              _stops = stops;
              WidgetsBinding.instance.addPostFrameCallback((_) => _retarget());
            }
            return Listener(
              onPointerDown: _touched,
              onPointerMove: _dragged,
              onPointerUp: _lifted,
              onPointerCancel: _lifted,
              child: DraggableScrollableSheet(
                controller: _sheet,
                initialChildSize: 0,
                minChildSize: 0,
                maxChildSize: (stops.full / stops.box).clamp(0.0, 1.0),
                builder: (context, scroll) {
                  _scroll = scroll;
                  return _surface(context, scroll, detail, stops);
                },
              ),
            );
          },
        ),
      ),
    );
  }

  double get _offset => switch (_scroll) { final scroll? when scroll.hasClients => scroll.offset, _ => 0 };

  void _touched(PointerDownEvent event) {
    _pointers++;
    _moving = 0;
    _drive.stop();
    if (_pointers == 1) _grab = _Grab(event, px: _px, scrolled: _offset > 0.5);
  }

  void _dragged(PointerMoveEvent event) {
    final grab = _grab;
    if (grab == null || event.pointer != grab.pointer) return;
    grab
      ..y = event.position.dy
      ..tracker.addPosition(event.timeStamp, event.position)
      ..scrolled |= _offset > 0.5;
  }

  void _lifted(PointerEvent event) {
    _pointers = math.max(0, _pointers - 1);
    final grab = _grab;
    if (grab != null && event.pointer == grab.pointer && event is PointerUpEvent) grab.velocity = grab.tracker.getVelocity().pixelsPerSecond.dy;
    if (_pointers > 0) return;
    _grab = null;
    // 목록의 끌기는 이 뒤에 끝나며 시트를 관성으로 민다. 그다음에 자리를 정해야 관성이 끊긴다
    if (grab != null) scheduleMicrotask(() => _settle(grab));
  }

  /// 손을 뗐다. 갈 자리를 정하고 그 빠르기를 이어받아 간다.
  void _settle(_Grab grab) {
    final stops = _stops;
    if (!mounted || _pointers > 0 || stops == null || _gone || widget.target == null || !_sheet.isAttached) return;
    // 끄는 동안 미뤄 둔 높이를 다시 잡는다
    setState(() {});
    final px = _px, from = _at;
    // 패널이 움직이지 않았거나, 다 펼친 채 목록만 굴렀다. 목록의 관성은 그대로 둔다
    if ((px - _heightOf(from)).abs() < 0.5 && ((px - grab.px).abs() < 0.5 || _offset > 0.5)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _followed());
      return;
    }
    final rolling = _expandable && stops.full - px < 0.5 && _offset > 0.5;
    final to = rolling
        ? StationPanelDetent.full
        : resolveDetent(
            heights: (peek: stops.peek, half: stops.half, full: stops.full),
            from: from,
            px: px,
            velocity: grab.velocity,
            travel: grab.y - grab.startY,
            scrolled: grab.scrolled,
          );
    if (to == null) {
      unawaited(_goTo(0, flung: -grab.velocity, dismiss: true));
      return;
    }
    _detent = to;
    final click = to == from ? null : HapticFeedback.selectionClick;
    if (rolling) {
      unawaited(click?.call());
      WidgetsBinding.instance.addPostFrameCallback((_) => _followed());
      return;
    }
    unawaited(_goTo(_heightOf(to), flung: -grab.velocity, onNear: click == null ? null : () => unawaited(click())));
  }

  /// 화면 위 끝까지 펼치는 마지막 15%에서 0→1. 검색창·칩 아래에서 멈추는 짧은 내용이면 늘 0이다.
  ///
  /// 다 펼친 자리는 꼭 1이다. 시트는 높이를 비율로 들고 있어 되돌린 높이가 [_Stops.full]보다 아주 조금 모자랄 수 있고, 그대로 두면 0.9999…에 멈춰
  /// 위 막대와 뒤의 지도를 막는 일이 켜지지 않는다. 멈춘 것으로 보는 폭은 [_followed]와 같다.
  double _morph(_Stops stops) {
    if (!stops.toTop || stops.full - stops.half < 1) return 0;
    final span = (stops.full - stops.half) * 0.15;
    final morph = ((_px - (stops.full - span)) / span).clamp(0.0, 1.0);
    return morph >= 0.999 || stops.full - _px < 0.5 ? 1 : morph;
  }

  Widget _surface(BuildContext context, ScrollController scroll, StationDetail detail, _Stops stops) {
    final t = context.t.station;
    final content = Material(
      type: MaterialType.transparency,
      child: CustomScrollView(
        controller: scroll,
        slivers: [
          SliverToBoxAdapter(
            child: MeasureSize(
              onSize: _measuredTop,
              child: Stack(
                key: _topKey,
                children: [
                  StationTop(
                    detail: detail,
                    titleKey: _titleKey,
                    titleTop: _titleTop,
                    closeRoom: 56,
                    onHeaderTap: _full ? null : _expand,
                    onSummarySize: _measuredSummary,
                  ),
                  Positioned(top: 0, left: 0, right: 0, child: Center(child: _handle(stops))),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: MeasureSize(
              onSize: (size) {
                if (mounted && size.height != _rest) setState(() => _rest = size.height);
              },
              child: StationSections(detail: detail, more: _more),
            ),
          ),
          SliverToBoxAdapter(child: SizedBox(height: _notice)),
        ],
      ),
    );
    return AnimatedBuilder(
      animation: Listenable.merge([_sheet, scroll]),
      builder: (context, child) {
        final morph = _morph(stops);
        final radius = lerpDouble(mapPanelRadius, 0, morph)!;
        final offset = scroll.hasClients ? scroll.offset : 0.0;
        // 큰 이름이 위로 다 나갈 무렵 막대가 작은 이름을 이어받는다. 두 이름이 겹쳐 보이지 않는다
        final bar = morph < 1 && !_barHeld ? 0.0 : ((offset - (_titleBottom - 10)) / 10).clamp(0.0, 1.0);
        final panel = DecoratedBox(
          decoration: mapPanelDecoration(context, radius: radius),
          child: ClipRRect(
            borderRadius: BorderRadius.vertical(top: Radius.circular(radius)),
            child: Stack(
              fit: StackFit.expand,
              children: [
                child!,
                if (bar > 0) Positioned(top: 0, left: 0, right: 0, height: _barHeight, child: Opacity(opacity: bar, child: _bar(detail.name))),
                Positioned(
                  key: const ValueKey('station-close'),
                  top: 4,
                  right: 8,
                  child: IconButton(
                    tooltip: t.close,
                    constraints: const BoxConstraints.tightFor(width: 48, height: 48),
                    padding: EdgeInsets.zero,
                    iconSize: 20,
                    icon: Icon(Icons.close, color: context.tokens.textMuted),
                    onPressed: _close,
                  ),
                ),
              ],
            ),
          ),
        );
        // 다 펼치면 뒤의 지도는 읽지 않는다. 감싸는 꼴을 바꾸면 끌던 내용이 새로 지어져 손을 놓치므로 늘 감싼다
        return BlockSemantics(blocking: morph == 1, child: panel);
      },
      child: content,
    );
  }

  /// 접는 단추와 작은 역 이름. 오른쪽 닫기 단추는 패널의 것이 그대로 앞에 있다.
  Widget _bar(String name) {
    final tokens = context.tokens;
    // 막대는 목록 위에 떠 있어 목록의 끌기가 닿지 않는다. 막대를 끌면 패널을 바로 옮긴다
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onVerticalDragStart: (_) => setState(() => _barHeld = true),
      onVerticalDragUpdate: (drag) => _jump(math.min(_px - drag.delta.dy, _stops!.full)),
      child: DecoratedBox(
        decoration: BoxDecoration(color: tokens.paper, border: Border(bottom: BorderSide(color: tokens.hairline))),
        child: Row(
          children: [
            const SizedBox(width: 4),
            IconButton(
              tooltip: context.t.station.collapse,
              constraints: const BoxConstraints.tightFor(width: 48, height: 48),
              padding: EdgeInsets.zero,
              iconSize: 24,
              icon: Icon(Icons.expand_more, color: tokens.text),
              onPressed: () => unawaited(_collapse()),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: ExcludeSemantics(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ),
            const SizedBox(width: 60),
          ],
        ),
      ),
    );
  }

  /// 끄는 손잡이. 보이는 것은 36×4이고 누르는 곳은 48dp다. 화면 끝까지 펼치면 접는 꺾쇠로 바뀐다.
  /// 화면 읽기에는 끌지 않고 요약 자리로 가는 동작도 있다.
  Widget _handle(_Stops stops) {
    final t = context.t.station;
    final summary = _summarizable && _at != StationPanelDetent.peek ? () => unawaited(_collapse(StationPanelDetent.peek)) : null;
    final opens = _at == StationPanelDetent.peek || _expandable && !_full;
    // 펼칠 것이 없으면 누르면 요약으로 접힌다. 요약도 없으면 끄는 손잡이일 뿐이다
    final (label, press) = _full ? (t.collapse, () => unawaited(_collapse())) : opens ? (t.expand, _expand) : (t.summary, summary);
    if (press == null) {
      return ExcludeSemantics(child: _grip(stops));
    }
    return TapSemantics(
      label: label,
      expanded: !opens,
      onTap: press,
      actions: summary == null ? null : {CustomSemanticsAction(label: t.summary): summary},
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: press,
        child: SizedBox(width: 96, height: 48, child: Align(alignment: Alignment.topCenter, child: _grip(stops))),
      ),
    );
  }

  Widget _grip(_Stops stops) => AnimatedBuilder(
        animation: _sheet,
        builder: (context, _) => CustomPaint(
          size: const Size(36, 16),
          painter: _GripPainter(color: context.tokens.track, ink: context.tokens.textMuted, morph: _morph(stops)),
        ),
      );
}

/// 손잡이(가로 막대)와 접기 꺾쇠(⌄) 사이.
class _GripPainter extends CustomPainter {
  const _GripPainter({required this.color, required this.ink, required this.morph});

  final Color color;
  final Color ink;
  final double morph;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final center = size.center(Offset.zero);
    final half = lerpDouble(16, 7, morph)!;
    final drop = lerpDouble(0, 3.5, morph)!;
    canvas.drawPath(
      Path()
        ..moveTo(center.dx - half, center.dy - drop)
        ..lineTo(center.dx, center.dy + drop)
        ..lineTo(center.dx + half, center.dy - drop),
      Paint()
        ..color = Color.lerp(color, ink, morph)!
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = lerpDouble(4, 2, morph)!,
    );
  }

  @override
  bool shouldRepaint(_GripPainter old) => old.color != color || old.ink != ink || old.morph != morph;
}
