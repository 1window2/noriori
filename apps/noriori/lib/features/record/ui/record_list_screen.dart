import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/date_text.dart';
import '../../../app/session_providers.dart';
import '../../../app/widgets/confirm_delete.dart';
import '../../../app/widgets/guarded_write.dart';
import '../../../app/widgets/lead_trail_row.dart';
import '../../../app/widgets/load_error.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../app/widgets/undo_snack.dart';
import '../../../i18n/strings.g.dart';
import '../controller/record_list_controller.dart';
import '../controller/ride_query_controller.dart';
import '../controller/trip_controller.dart';
import 'journey_rows.dart';
import 'planned_banner.dart';
import 'ride_query_bar.dart';
import 'station_actions.dart';
import 'trip_screens.dart';
import 'record_layout.dart';

/// 탑승 기록 목록 (DESIGN §8.2). 줄 끝의 휴지통은 한 번 묻고 지우며 5초 안에 되돌린다(지운 기록은 30일 동안 삭제함에 남는다).
/// 길게 눌러 여러 개를 고르면 한꺼번에 지우거나 여정으로 묶는다. 밀어서 지우기는 없다.
///
/// 이어 탄 기록(한 번에 기록)은 묶음 줄 하나로 접혀 서고, 누르면 하위 줄이 펼쳐진다. 묶음 줄의 연필이 전체 수정, 휴지통이 묶음째
/// 삭제다 (DESIGN §6.1).
///
/// [scope]가 목록의 자리다. 기록 탭 첫 화면, 한 노선의 기록, 한 역을 지난 기록(`/rides`)이 같은 화면을 쓴다.
class RecordListScreen extends ConsumerStatefulWidget {
  const RecordListScreen({super.key, this.scope = RideScope.home});

  final RideScope scope;

  @override
  ConsumerState<RecordListScreen> createState() => _RecordListScreenState();
}

class _RecordListScreenState extends ConsumerState<RecordListScreen> with GuardedWrite {
  final _picked = <RideId>{};

  void _offerUndo(ScaffoldMessengerState messenger, Change change, {String? message}) {
    final t = context.t.record;
    final commands = ref.read(recordCommandsProvider);
    showUndoSnack(messenger, message: message ?? t.deleted, undoLabel: t.undo, onUndo: () => commands.undo(change));
  }

  Future<void> _delete(RideSummary ride) async {
    final messenger = ScaffoldMessenger.of(context);
    final t = context.t;
    final date = ride.shownDate;
    if (!await confirmDelete(context, title: t.confirmDelete.ride, lines: [
      '${ride.fromLabel} → ${ride.toLabel} · ${date == null ? t.record.dateUnknown : dateText(t, date)}',
      t.deleted.keep(days: restoreDays),
    ])) {
      return;
    }
    if (!mounted) return;
    await guarded(() async {
      final change = await ref.read(recordCommandsProvider).delete(ride.rideId);
      if (change != null && mounted) _offerUndo(messenger, change);
    }, failed: t.confirmDelete.failed);
  }

  Future<void> _deletePicked(List<RideListUnit> units) async {
    final messenger = ScaffoldMessenger.of(context);
    final t = context.t;
    final gone = {..._picked};
    if (!await confirmDelete(context, title: t.confirmDelete.rides(n: gone.length), lines: [t.deleted.keep(days: restoreDays)])) return;
    if (!mounted) return;
    final gap = _breaksJourney(units, gone);
    await guarded(() async {
      final change = await ref.read(recordCommandsProvider).deleteAll(gone);
      if (!mounted) return;
      setState(_picked.clear);
      if (change != null) _offerUndo(messenger, change, message: gap ? t.record.journeyGapDeleted : t.record.deletedCount(n: gone.length));
    }, failed: t.confirmDelete.failed);
  }

  /// 묶음째 지운다. 누른 때의 하위만 지운다 (§5.4).
  Future<void> _deleteJourney(JourneyUnit unit) async {
    final messenger = ScaffoldMessenger.of(context);
    final members = unit.journey.members;
    final t = context.t;
    final message = t.record.journeyDeleted(n: members.length);
    if (!await confirmDelete(context, title: t.confirmDelete.journey, lines: [
      '${members.first.fromLabel} → ${members.last.toLabel} · ${t.trip.rides(n: members.length)}',
      t.deleted.keep(days: restoreDays),
    ])) {
      return;
    }
    if (!mounted) return;
    await guarded(() async {
      final change = await ref.read(recordCommandsProvider).deleteAll([for (final ride in members) ride.rideId]);
      if (change != null && mounted) _offerUndo(messenger, change, message: message);
    }, failed: t.confirmDelete.failed);
  }

  /// [gone]을 지우면 남은 하위가 끊기는 묶음이 있는가. 그때 되돌리기 알림 문구가 「가운데 기록 삭제」다.
  bool _breaksJourney(List<RideListUnit> units, Set<RideId> gone) {
    final network = ref.read(networkProvider);
    final groupOf = stationGroupOf(network);
    final walks = stationWalkOf(network);
    final hops = serviceHopsBetween(network);
    for (final unit in units) {
      if (unit is! JourneyUnit) continue;
      final left = [for (final ride in unit.journey.members) if (!gone.contains(ride.rideId)) ride];
      if (left.length == unit.journey.members.length || left.length < 2) continue;
      final shape = journeyShape([
        for (final ride in left)
          (seq: ride.journeySeq, createdAt: ride.createdAtMs, from: ride.fromNode, to: ride.toNode, fromAlighted: ride.fromAlighted, toAlighted: ride.toAlighted),
      ], groupOf, walks: walks, hops: hops);
      if (shape.kind == JourneyShapeKind.gap && unit.journey.shape.kind != JourneyShapeKind.gap) return true;
    }
    return false;
  }

  /// 저장할 때 묻지 않고 나중에 고른 기록을 묶는다 (DESIGN §6.1).
  Future<void> _bundle() async {
    final messenger = ScaffoldMessenger.of(context);
    final t = context.t;
    final name = await askTripName(context);
    if (name == null || !mounted) return;
    final commands = ref.read(tripCommandsProvider);
    // 저장이 도는 동안 더 고르거나 풀어도 누른 때 고른 것만 묶는다
    final ids = {..._picked};
    await guarded(() async {
      final change = await commands.make(name, ids);
      if (!mounted) return;
      setState(_picked.clear);
      showUndoSnack(
        messenger,
        message: t.trip.made,
        undoLabel: t.record.undo,
        onUndo: () => commands.undo(change),
      );
    }, failed: t.session.saveFailed);
  }

  void _flip(RideId id) => setState(() {
        if (!_picked.remove(id)) _picked.add(id);
      });

  /// 묶음의 보이는(맞은) 하위를 모두 고르거나 모두 푼다.
  void _flipJourney(JourneyUnit unit) => setState(() {
        final ids = [for (final ride in unit.journey.members) if (unit.matched.contains(ride.rideId)) ride.rideId];
        if (ids.every(_picked.contains)) {
          _picked.removeAll(ids);
        } else {
          _picked.addAll(ids);
        }
      });

  /// 묶음 머리 체크 상자 값: 모두·일부(null)·없음.
  bool? _journeyPicked(JourneyUnit unit) {
    final ids = [for (final ride in unit.journey.members) if (unit.matched.contains(ride.rideId)) ride.rideId];
    final count = ids.where(_picked.contains).length;
    return count == 0 ? false : (count == ids.length ? true : null);
  }

  /// 저절로 펼친 묶음의 첫 강조 줄이 화면 밖이면 그 줄로 한 번 옮긴다(검색어·거르기가 바뀔 때 한 번, 사용자가 옮긴 뒤에는 안 함).
  final _firstHit = GlobalKey();
  final _listKey = GlobalKey();
  String? _scrolledFor;

  /// 목록의 스크롤 자리. 목록에 제 컨트롤러를 주면 화면의 기본 스크롤(iOS 상태 막대를 눌러 맨 위로)에서 빠지므로 목록에서 읽는다.
  ScrollPosition? get _position {
    ScrollableState? found;
    void visit(Element element) {
      if (found != null) return;
      if (element is StatefulElement && element.state is ScrollableState) {
        found = element.state as ScrollableState;
      } else {
        element.visitChildElements(visit);
      }
    }

    _listKey.currentContext?.visitChildElements(visit);
    return found?.position;
  }

  void _revealFirstHit(String query) {
    if (_scrolledFor == query) return;
    _scrolledFor = query;
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(query, 12));
  }

  /// 목록은 보이는 줄만 만들므로 강조 줄이 아직 없으면 한 화면씩 내려가며 찾는다. [left]는 남은 화면 수다.
  void _reveal(String query, int left) {
    if (!mounted || _scrolledFor != query) return;
    final position = _position;
    if (position == null || !position.hasContentDimensions) return;
    final target = _firstHit.currentContext;
    if (target == null) {
      if (left == 0 || position.pixels >= position.maxScrollExtent) return;
      position.jumpTo((position.pixels + position.viewportDimension).clamp(0, position.maxScrollExtent));
      WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(query, left - 1));
      return;
    }
    final box = target.findRenderObject()! as RenderBox;
    final reveal = RenderAbstractViewport.of(box);
    final top = reveal.getOffsetToReveal(box, 0).offset;
    final bottom = reveal.getOffsetToReveal(box, 1).offset;
    // 이미 다 보이면 그대로 둔다
    if (position.pixels <= top && position.pixels >= bottom) return;
    Scrollable.ensureVisible(target, alignment: .3, duration: const Duration(milliseconds: 200));
  }

  /// 다시 읽는다. 노선·역 자리는 그 자리의 기록 번호도 따로 읽으므로 함께 다시 읽는다.
  void _retry() {
    ref.invalidate(rideListProvider);
    if (widget.scope.lineId case final lineId?) ref.invalidate(rideIdsForLineProvider(lineId));
    if (widget.scope.station case final station?) ref.invalidate(rideRolesAtStationProvider(station));
  }

  /// 셸의 「+」 단추가 있는 기록 탭 첫 화면만 마지막 줄 아래를 띄운다.
  double get _bottom => _picked.isNotEmpty ? 16 : (widget.scope == RideScope.home ? fabClearance : 24);

  @override
  Widget build(BuildContext context) {
    final result = ref.watch(rideListResultProvider(widget.scope));
    final query = ref.watch(rideQueryProvider(widget.scope));
    final t = context.t.record;
    final picking = _picked.isNotEmpty;
    final body = switch (result) {
      AsyncValue(hasValue: true, value: final found?) when found.total == 0 => Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [NoticeText(t.empty), if (widget.scope == RideScope.home) NoticeText(t.emptyHint, textAlign: TextAlign.center)],
            ),
          ),
        ),
      AsyncValue(hasValue: true, value: final found?) when found.rides.isEmpty => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              Text(t.noMatch),
              if (query.narrowing)
                TextButton(
                  onPressed: ref.read(rideQueryProvider(widget.scope).notifier).resetFilter,
                  child: Text(t.resetFilter),
                ),
            ],
          ),
        ),
      AsyncValue(hasValue: true, value: final found?) => _list(found, picking),
      AsyncValue(hasError: true, :final error) => LoadError(error, onRetry: _retry),
      _ => const Center(child: CircularProgressIndicator()),
    };
    return Column(
      children: [
        if (query.searchOpen) RideSearchBar(scope: widget.scope),
        // 지난 예정의 확인 띠. 기록 탭 첫 화면에만 둔다 (DESIGN §5.5)
        if (widget.scope == RideScope.home && !picking) const PlannedBanner(),
        Expanded(child: body),
      ],
    );
  }

  Widget _list(RideListResult found, bool picking) {
    final t = context.t.record;
    final list = found.rides;
    final expand = ref.watch(journeyExpandProvider(widget.scope));
    final query = ref.watch(rideQueryProvider(widget.scope));
    final items = <_Item>[];
    for (final unit in found.units) {
      switch (unit) {
        case SingleUnit():
          items.add((kind: _Kind.single, unit: unit, child: -1));
        case JourneyUnit(:final journey):
          final open = JourneyExpandController.isOpen(expand, unit);
          items.add((kind: _Kind.head, unit: unit, child: open ? 1 : 0));
          if (open) {
            for (var i = 0; i < journey.members.length; i++) {
              items.add((kind: _Kind.child, unit: unit, child: i));
            }
          }
      }
    }
    // 저절로 펼친 첫 묶음의 첫 강조 하위. 그 앞에 맞은 다른 줄이 있으면 옮기지 않는다: 이미 찾은 것이 보이는데 그것을 지나쳐 버린다
    var firstHit = -1;
    if (found.units.firstOrNull case final JourneyUnit unit when unit.autoExpand && JourneyExpandController.isOpen(expand, unit)) {
      firstHit = 1 + unit.journey.members.indexWhere((ride) => unit.highlight.contains(ride.rideId));
    }
    if (firstHit >= 0) _revealFirstHit('${query.text}\u0000${query.filter.hashCode}');
    return Column(
      children: [
        if (picking)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            // 취소·건수 묶음과 단추 묶음이 한 줄에 들지 않으면(좁은 폭·큰 글자) 단추 묶음을 다음 줄 끝으로 내리고,
            // 단추 둘도 들지 않으면 다시 나눈다. 글자 수가 다른 세 언어에 같은 규칙이다
            child: LeadTrailRow(
              lead: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: context.t.session.cancel,
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(_picked.clear),
                  ),
                  Flexible(child: Text(t.picked(count: _picked.length))),
                ],
              ),
              trail: Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 4,
                children: [
                  TextButton(
                    onPressed: () => setState(() {
                      _picked.addAll(list.map((ride) => ride.rideId));
                    }),
                    child: Text(t.pickAll),
                  ),
                  // 지우기는 어디서나 경고 색의 글 단추다. 꽉 찬 단추는 묻는 창의 마지막 답에만 쓴다
                  TextButton(
                    style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                    onPressed: () => _deletePicked(found.units),
                    child: Text(t.delete),
                  ),
                ],
              ),
            ),
          ),
        Expanded(
          child: ListView.builder(
            key: _listKey,
            padding: EdgeInsets.only(top: items.isEmpty ? 0 : journeyGap, bottom: _bottom),
            itemCount: items.length,
            itemBuilder: (context, index) {
              final item = items[index];
              final row = _row(found, item, picking, index == firstHit ? _firstHit : null);
              // 상자(일반 줄·접힌 묶음·펼친 묶음의 마지막 하위) 사이는 선 없이 간격 8dp다. 펼친 묶음 안의 조각은 붙는다 (§2.2)
              final closes = switch (item.kind) {
                _Kind.single => true,
                _Kind.head => item.child == 0,
                _Kind.child => item.child == (item.unit as JourneyUnit).journey.members.length - 1,
              };
              final after = closes && index + 1 < items.length ? const SizedBox(height: journeyGap) : null;
              final key = switch (item.kind) {
                _Kind.single => ValueKey(('r', (item.unit as SingleUnit).ride.rideId.value)),
                _Kind.head => ValueKey(('j', (item.unit as JourneyUnit).key.value)),
                _Kind.child => ValueKey(('r', (item.unit as JourneyUnit).journey.members[item.child].rideId.value)),
              };
              return KeyedSubtree(
                key: key,
                child: after == null ? row : Column(mainAxisSize: MainAxisSize.min, children: [row, after]),
              );
            },
          ),
        ),
        if (picking)
          Padding(
            // 오른쪽 아래의 기록 추가 단추를 피한다
            padding: EdgeInsets.fromLTRB(16, 8, widget.scope == RideScope.home ? 96 : 16, 16),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(onPressed: _bundle, child: Text(context.t.trip.make)),
            ),
          ),
      ],
    );
  }

  Widget _row(RideListResult found, _Item item, bool picking, Key? hitKey) {
    switch (item.kind) {
      case _Kind.single:
        final ride = (item.unit as SingleUnit).ride;
        return RideCard(
          ride: ride,
          stationRole: found.roles[ride.rideId],
          onTap: () => context.push('/record/${ride.rideId.value}'),
          onLongPress: () => _flip(ride.rideId),
          // 고르는 동안에는 줄마다의 휴지통을 숨긴다. 위 줄의 「삭제」가 한꺼번에 지운다
          onDelete: () => _delete(ride),
          picked: picking ? _picked.contains(ride.rideId) : null,
          onPick: () => _flip(ride.rideId),
        );
      case _Kind.head:
        final unit = item.unit as JourneyUnit;
        return JourneyHead(
          unit: unit,
          open: item.child == 1,
          onTap: () => ref.read(journeyExpandProvider(widget.scope).notifier).toggle(unit),
          onLongPress: () => _flipJourney(unit),
          onEdit: () => context.push('/record/journey/${Uri.encodeComponent(unit.key.value)}'),
          onDelete: () => _deleteJourney(unit),
          picking: picking,
          picked: _journeyPicked(unit),
          onPick: () => _flipJourney(unit),
        );
      case _Kind.child:
        final unit = item.unit as JourneyUnit;
        final ride = unit.journey.members[item.child];
        return JourneyChildRow(
          key: hitKey,
          unit: unit,
          index: item.child,
          highlight: unit.highlight.contains(ride.rideId),
          stationRole: found.roles[ride.rideId],
          onTap: () => context.push('/record/${ride.rideId.value}'),
          onLongPress: () => _flip(ride.rideId),
          picked: picking ? _picked.contains(ride.rideId) : null,
          onPick: () => _flip(ride.rideId),
        );
    }
  }
}

enum _Kind { single, head, child }

/// 목록 항목 하나. [child]는 하위 줄이면 묶음 안 번호, 머리면 펼침(1)·접힘(0)이다.
typedef _Item = ({_Kind kind, RideListUnit unit, int child});

/// 한 노선이나 한 역의 탑승 기록 (`/rides?line=…`·`/rides?station=…`). 앱 바에 같은 [필터] [정렬] [검색]을 단다.
class FilteredRidesScreen extends ConsumerWidget {
  const FilteredRidesScreen({super.key, required this.scope, this.title});

  final RideScope scope;

  /// 앱 바 제목. 없으면 노선·역 이름을 읽는다.
  final String? title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = title ?? ref.watch(rideScopeTitleProvider(scope)).value ?? '';
    return Scaffold(
      appBar: AppBar(
        title: NoWidowText(name, maxLines: 2, overflow: TextOverflow.ellipsis),
        actions: [
          if (scope.station case final station?)
            IconButton(
              tooltip: context.t.station.open,
              icon: const Icon(Icons.info_outline),
              onPressed: () => openStation(context, ref, station),
            ),
          RideQueryActions(scope: scope),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(top: false, child: RecordListScreen(scope: scope)),
    );
  }
}
