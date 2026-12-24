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
import '../controller/ride_filter.dart' show orderJourneys;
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
        // 이름이 비었거나 빈칸뿐이면 저장할 것이 없다. 켜 두면 눌러도 아무 일이 없었다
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
              children: [Text(t.empty), NoticeText(t.emptyHint, textAlign: TextAlign.center, style: text.bodySmall)],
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
class TripDetailScreen extends ConsumerWidget {
  const TripDetailScreen({super.key, required this.tripId});

  final String tripId;

  Future<void> _rename(BuildContext context, WidgetRef ref, TripSummary trip) async {
    final name = await askTripName(context, current: trip.title);
    if (name == null || !context.mounted) return;
    final commands = ref.read(tripCommandsProvider);
    await guardWrite(ScaffoldMessenger.of(context), () => commands.rename(trip.tripId, name));
  }

  Future<void> _end(
    BuildContext context,
    WidgetRef ref,
    TripSummary trip, {
    required bool withRides,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final t = context.t;
    final commands = ref.read(tripCommandsProvider);
    Change? change;
    final bool ok;
    if (withRides) {
      // 보여 준 건수의 기록만 지운다. 창이 떠 있는 동안 들어온 기록은 여정에서 풀려 남는다
      final rides = await commands.ridesOf(trip.tripId);
      if (!context.mounted) return;
      if (!await confirmDelete(context, title: t.confirmDelete.trip, lines: [
        '${trip.title} · ${t.confirmDelete.tripRides(n: rides.length)}',
        t.deleted.keep(days: restoreDays),
      ])) {
        return;
      }
      if (!context.mounted) return;
      ok = await guardWrite(messenger, () async => change = await commands.deleteWithRides(trip.tripId, only: rides.toSet()));
    } else {
      ok = await guardWrite(messenger, () async => change = await commands.dissolve(trip.tripId));
    }
    if (!ok) return;
    if (context.mounted) router.pop();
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
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.trip;
    final text = Theme.of(context).textTheme;
    final TripSummary trip;
    switch (ref.watch(tripListProvider)) {
      case AsyncValue(hasValue: true, value: final trips?):
        final found = trips.where((item) => item.tripId.value == tripId).firstOrNull;
        if (found == null) return Scaffold(appBar: AppBar(), body: LoadError.missing(t.missing));
        trip = found;
      case AsyncValue(hasError: true, :final error):
        return Scaffold(appBar: AppBar(), body: LoadError(error, onRetry: () => ref.invalidate(tripListProvider)));
      default:
        return Scaffold(appBar: AppBar(), body: const Center(child: CircularProgressIndicator()));
    }
    // 오래된 기록부터. 한 번에 기록 묶음 안은 출발 노선부터 세운다(괄호는 그리지 않는다, DESIGN §6.1)
    final rides = orderJourneys(
      (ref.watch(rideListProvider).value ?? const <RideSummary>[])
          .where((ride) => ride.tripId?.value == tripId)
          .toList()
          .reversed
          .toList(),
    );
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
          ListTile(title: Text(t.rename), onTap: () => _rename(context, ref, trip)),
          ListTile(
            title: Text(t.dissolve),
            subtitle: NoticeText(t.dissolveHint),
            onTap: () => _end(context, ref, trip, withRides: false),
          ),
          ListTile(
            title: Text(t.delete),
            onTap: () => _end(context, ref, trip, withRides: true),
          ),
        ],
      ),
    );
  }
}
