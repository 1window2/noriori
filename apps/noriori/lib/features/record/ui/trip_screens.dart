import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/date_text.dart';
import '../../../app/widgets/confirm_delete.dart';
import '../../../app/widgets/guarded_write.dart';
import '../../../app/widgets/load_error.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../app/widgets/undo_snack.dart';
import '../../../i18n/strings.g.dart';
import '../controller/record_list_controller.dart';
import '../controller/ride_filter.dart' show oldestFirst, orderJourneys;
import '../controller/trip_controller.dart';
import 'ride_tile.dart';
import 'record_layout.dart';

/// 여정 이름을 묻는다. 취소하면 null.
Future<String?> askTripName(BuildContext context, {String? current}) => showDialog<String>(
      context: context,
      builder: (context) => _NameDialog(current: current),
    );

class _NameDialog extends StatefulWidget {
  const _NameDialog({this.current});

  final String? current;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _field = TextEditingController(text: widget.current);

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _done() {
    final value = _field.text.trim();
    if (value.isNotEmpty) Navigator.pop(context, value);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t.trip;
    return AlertDialog(
      // 낮은 화면에 자판까지 올라오면 제목과 입력 칸이 밀린다. 단추는 늘 보인다
      scrollable: true,
      title: Text(t.nameTitle),
      content: TextField(
        controller: _field,
        autofocus: true,
        decoration: InputDecoration(hintText: t.nameHint),
        onSubmitted: (_) => _done(),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(context.t.session.cancel)),
        // 이름이 비었거나 빈칸뿐이면 저장할 것이 없으므로 끈다
        ValueListenableBuilder(
          valueListenable: _field,
          builder: (context, value, _) => FilledButton(onPressed: value.text.trim().isEmpty ? null : _done, child: Text(t.save)),
        ),
      ],
    );
  }
}

String _meta(BuildContext context, TripSummary trip) {
  final t = context.t;
  final first = trip.firstDate;
  final last = trip.lastDate;
  final dates = first == null
      ? null
      : (first == last ? dateText(t, first) : '${dateText(t, first)} – ${dateText(t, last!)}');
  return [
    ?dates,
    // 날짜를 모르는 기록이 섞이면 그 범위가 전부는 아니다. 이어 탄 기록의 묶음 줄과 같은 말이다 (DESIGN §6.1)
    if (dates != null && trip.undatedRides > 0) t.record.journeyDateSome,
    t.trip.rides(n: trip.rides),
    // 예정 기록(「곧 탈 구간」)이 섞이면 탄 거리와 예정 거리를 나눠 적는다 (DESIGN §5.5)
    if (trip.plannedRides > 0)
      t.planned.tripKm(ridden: kmLabel(trip.km10 * 100), planned: kmLabel(trip.plannedKm10 * 100))
    else
      t.record.km(km: kmLabel(trip.km10 * 100)),
  ].join(' · ');
}

/// 기록 탭의 여정 목록.
class TripListView extends ConsumerWidget {
  const TripListView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.trip;
    final text = Theme.of(context).textTheme;
    return switch (ref.watch(tripListProvider)) {
      AsyncValue(hasValue: true, value: final list?) when list.isEmpty => Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [NoticeText(t.empty), NoticeText(t.emptyHint, textAlign: TextAlign.center, style: text.bodySmall)],
            ),
          ),
        ),
      AsyncValue(hasValue: true, value: final list?) => ListView.separated(
          padding: const EdgeInsets.only(bottom: fabClearance),
          itemCount: list.length,
          separatorBuilder: (context, index) => const Divider(height: 1),
          itemBuilder: (context, index) {
            final trip = list[index];
            return ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              title: NoWidowText(trip.title),
              subtitle: NoWidowText(_meta(context, trip)),
              onTap: () => context.push('/trip/${trip.tripId.value}'),
            );
          },
        ),
      AsyncValue(hasError: true, :final error) => LoadError(error, onRetry: () => ref.invalidate(tripListProvider)),
      _ => const Center(child: CircularProgressIndicator()),
    };
  }
}

/// 여정 하나. 묶인 기록과 이름 바꾸기, 풀기.
class TripDetailScreen extends ConsumerStatefulWidget {
  const TripDetailScreen({super.key, required this.tripId});

  final String tripId;

  @override
  ConsumerState<TripDetailScreen> createState() => _TripDetailScreenState();
}

class _TripDetailScreenState extends ConsumerState<TripDetailScreen> {
  /// 여정을 풀거나 지우는 중이거나 끝나서 화면이 닫히는 중이다. 한 번만 돌고 한 번만 닫는다
  bool _ending = false;

  /// 마지막으로 그린 여정과 기록. 닫히는 동안 「여정 없음」이 비치지 않게 이것을 그대로 둔다
  (TripSummary, List<RideSummary>)? _shown;

  Future<void> _rename(TripSummary trip) async {
    final name = await askTripName(context, current: trip.title);
    if (name == null || !mounted) return;
    final commands = ref.read(tripCommandsProvider);
    await guardWrite(ScaffoldMessenger.of(context), () => commands.rename(trip.tripId, name));
  }

  Future<void> _end(TripSummary trip, {required bool withRides}) async {
    if (_ending) return;
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final t = context.t;
    final commands = ref.read(tripCommandsProvider);
    Change? change;
    final bool ok;
    if (withRides) {
      // 보여 준 건수의 기록만 지운다. 창이 떠 있는 동안 들어온 기록은 여정에서 풀려 남는다
      final rides = await commands.ridesOf(trip.tripId);
      if (!mounted) return;
      if (!await confirmDelete(context, title: t.confirmDelete.trip, lines: [
        '${trip.title} · ${t.confirmDelete.tripRides(n: rides.length)}',
        t.deleted.keep(days: restoreDays),
      ])) {
        return;
      }
      if (!mounted) return;
      _ending = true;
      ok = await guardWrite(messenger, () async => change = await commands.deleteWithRides(trip.tripId, only: rides.toSet()), failed: context.t.confirmDelete.failed);
    } else {
      _ending = true;
      ok = await guardWrite(messenger, () async => change = await commands.dissolve(trip.tripId));
    }
    if (!ok) {
      _ending = false;
      return;
    }
    if (mounted) router.pop();
    if (change case final done?) {
      showUndoSnack(
        messenger,
        message: withRides ? t.trip.deleted : t.trip.dissolved,
        undoLabel: t.record.undo,
        onUndo: () => commands.undo(done),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t.trip;
    final text = Theme.of(context).textTheme;
    final TripSummary trip;
    final last = _ending ? _shown : null;
    switch (ref.watch(tripListProvider)) {
      case AsyncValue(hasValue: true, value: final trips?):
        final found = trips.where((item) => item.tripId.value == widget.tripId).firstOrNull;
        if (found == null && last == null) return Scaffold(appBar: AppBar(), body: LoadError.missing(t.missing));
        trip = found ?? last!.$1;
      case AsyncValue(hasError: true, :final error):
        return Scaffold(appBar: AppBar(), body: LoadError(error, onRetry: () => ref.invalidate(tripListProvider)));
      default:
        return Scaffold(appBar: AppBar(), body: const Center(child: CircularProgressIndicator()));
    }
    // 오래된 기록부터. 한 번에 기록 묶음 안은 출발 노선부터 세운다(괄호는 그리지 않는다, DESIGN §6.1)
    final list = ref.watch(rideListProvider).value ?? const <RideSummary>[];
    final rides = last?.$2 ?? orderJourneys(oldestFirst([for (final ride in list) if (ride.tripId?.value == widget.tripId) ride]));
    _shown = (trip, rides);
    return Scaffold(
      appBar: AppBar(title: Text(trip.title)),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 12),
            child: NoWidowText(_meta(context, trip), style: text.bodyMedium),
          ),
          const Divider(height: 1),
          for (final ride in rides) ...[
            Semantics(
              container: true,
              button: true,
              child: InkWell(
                onTap: () => context.push('/record/${ride.rideId.value}'),
                child: RideTile(ride: ride),
              ),
            ),
            const Divider(height: 1),
          ],
          ListTile(title: Text(t.rename), onTap: () => _rename(trip)),
          ListTile(
            title: Text(t.dissolve),
            subtitle: NoticeText(t.dissolveHint),
            onTap: () => _end(trip, withRides: false),
          ),
          ListTile(
            title: Text(t.delete),
            onTap: () => _end(trip, withRides: true),
          ),
        ],
      ),
    );
  }
}
