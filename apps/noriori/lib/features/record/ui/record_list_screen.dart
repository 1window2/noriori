import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/widgets/lead_trail_row.dart';
import '../../../app/widgets/load_error.dart';
import '../../../app/widgets/undo_snack.dart';
import '../../../i18n/strings.g.dart';
import '../controller/record_list_controller.dart';
import '../controller/ride_query_controller.dart';
import '../controller/trip_controller.dart';
import 'journey_bracket.dart';
import 'planned_banner.dart';
import 'ride_query_bar.dart';
import 'ride_tile.dart';
import 'trip_screens.dart';
import '../../../app/widgets/notice_snack.dart';
import 'record_layout.dart';

/// 탑승 기록 목록 (DESIGN §8.2). 줄 끝의 휴지통으로 지우고 5초 안에 되돌린다(지운 기록은 30일 동안 삭제함에 남는다).
/// 길게 눌러 여러 개를 고르면 한꺼번에 지우거나 여정으로 묶는다. 밀어서 지우기는 없다.
///
/// [scope]가 목록의 자리다. 기록 탭 첫 화면, 한 노선의 기록, 한 역을 지난 기록(`/rides`)이 같은 화면을 쓴다.
class RecordListScreen extends ConsumerStatefulWidget {
  const RecordListScreen({super.key, this.scope = RideScope.home});

  final RideScope scope;

  @override
  ConsumerState<RecordListScreen> createState() => _RecordListScreenState();
}

class _RecordListScreenState extends ConsumerState<RecordListScreen> {
  final _picked = <RideId>{};

  void _offerUndo(ScaffoldMessengerState messenger, Change change) {
    final t = context.t.record;
    final commands = ref.read(recordCommandsProvider);
    showNotice(messenger, t.deleted, action: SnackBarAction(label: t.undo, onPressed: () => commands.undo(change)));
  }

  Future<void> _delete(RideSummary ride) async {
    final messenger = ScaffoldMessenger.of(context);
    final change = await ref.read(recordCommandsProvider).delete(ride.rideId);
    if (change != null && mounted) _offerUndo(messenger, change);
  }

  Future<void> _deletePicked() async {
    final messenger = ScaffoldMessenger.of(context);
    final change = await ref.read(recordCommandsProvider).deleteAll(_picked);
    if (!mounted) return;
    setState(_picked.clear);
    if (change != null) _offerUndo(messenger, change);
  }

  /// 저장할 때 묻지 않고 나중에 고른 기록을 묶는다 (DESIGN §6.1).
  Future<void> _bundle() async {
    final messenger = ScaffoldMessenger.of(context);
    final t = context.t;
    final name = await askTripName(context);
    if (name == null || !mounted) return;
    final commands = ref.read(tripCommandsProvider);
    final change = await commands.make(name, _picked);
    if (!mounted) return;
    setState(_picked.clear);
    showUndoSnack(
      messenger,
      message: t.trip.made,
      undoLabel: t.record.undo,
      onUndo: () => commands.undo(change),
    );
  }

  void _flip(RideId id) => setState(() {
        if (!_picked.remove(id)) _picked.add(id);
      });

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
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [Text(t.empty), if (widget.scope == RideScope.home) Text(t.emptyHint)],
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
      AsyncValue(hasError: true, :final error) => LoadError(error, onRetry: () => ref.invalidate(rideListProvider)),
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

  /// [first]에서 시작하는 묶음의 줄 수.
  static int _bundleSize(List<RideRow> rows, int first) {
    var last = first;
    while (last < rows.length - 1 && rows[last].part != BracketPart.last) {
      last++;
    }
    return last - first + 1;
  }

  Widget _list(RideListResult found, bool picking) {
    final t = context.t.record;
    final list = found.rides;
    final rows = found.rows;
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
                  FilledButton(onPressed: _deletePicked, child: Text(t.delete)),
                ],
              ),
            ),
          ),
        Expanded(
          child: ListView.separated(
            padding: EdgeInsets.only(bottom: _bottom),
            itemCount: rows.length,
            // 한 번에 기록 묶음 안의 구분선은 괄호 자리를 비워 세로선을 끊지 않는다 (DESIGN §6.1)
            separatorBuilder: (context, index) => switch (rows[index].part) {
              BracketPart.first || BracketPart.middle => const Divider(height: 1, indent: 16),
              _ => const Divider(height: 1),
            },
            itemBuilder: (context, index) {
              final (:ride, :part) = rows[index];
              // 화면 읽기에 누를 수 있는 줄(버튼)로 읽힌다. 고르기 칸·길게 누르기 동작은 그대로 남긴다 (13회차 재검증)
              return Semantics(
                key: ValueKey(ride.rideId),
                container: true,
                button: true,
                // 묶음 첫 줄은 묶음의 건수를 먼저 읽는다
                label: part == BracketPart.first ? t.connectedRides(n: _bundleSize(rows, index)) : null,
                child: Stack(
                  children: [
                    InkWell(
                      onTap: picking ? () => _flip(ride.rideId) : () => context.push('/record/${ride.rideId.value}'),
                      onLongPress: () => _flip(ride.rideId),
                      child: Row(
                        children: [
                          if (picking)
                            // 괄호 가로 표시와 체크 상자 사이를 띄운다. 괄호가 없는 줄도 같이 밀어 줄마다 폭이 같다
                            Padding(
                              padding: const EdgeInsets.only(left: JourneyBracket.pickInset),
                              child: Checkbox(
                                value: _picked.contains(ride.rideId),
                                onChanged: (_) => _flip(ride.rideId),
                              ),
                            ),
                          Expanded(
                            child: RideTile(
                              ride: ride,
                              stationRole: found.roles[ride.rideId],
                              // 고르는 동안에는 줄마다의 휴지통을 숨긴다. 위 줄의 「삭제」가 한꺼번에 지운다
                              onDelete: picking ? null : () => _delete(ride),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (part != BracketPart.none)
                      Positioned(
                        left: JourneyBracket.left,
                        top: 0,
                        bottom: 0,
                        width: JourneyBracket.width,
                        child: JourneyBracket(part: part),
                      ),
                  ],
                ),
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
}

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
        title: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
        actions: [RideQueryActions(scope: scope), const SizedBox(width: 4)],
      ),
      body: SafeArea(top: false, child: RecordListScreen(scope: scope)),
    );
  }
}
