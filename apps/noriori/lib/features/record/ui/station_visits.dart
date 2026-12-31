import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/date_text.dart';
import '../../../app/session_providers.dart';
import '../../../app/shown_name.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../app/widgets/guarded_write.dart';
import '../../../app/widgets/notice_snack.dart';
import '../../../app/widgets/tap_semantics.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../app/widgets/undo_snack.dart';
import '../../../i18n/strings.g.dart';
import '../controller/record_list_controller.dart';
import '../controller/ride_query_controller.dart' show rideRolesAtStationProvider, ridesLocation;
import '../controller/station_detail_controller.dart';
import 'session_date.dart';

// 역 방문의 저장과, 역 상세 머리글 아래의 내 기록 띠 (DESIGN §5.2·§8.4).

/// 「승하차 기록으로 표시된 역」 안내와 그 역을 지난 기록으로 가는 「기록 보기」 (DESIGN §8.2).
/// 갈 곳을 알리는 안내라 떠 있는 시트·카드를 먼저 닫는다(시트·카드는 탭 안의 내비게이터에 뜬다). 라우터가 없는 자리(시험 화면)에서는 안내만 띄운다.
void showVisitByRide(BuildContext context, {required String station, String? title}) {
  final router = GoRouter.maybeOf(context);
  final messenger = ScaffoldMessenger.of(context);
  final t = context.t;
  Navigator.of(context).popUntil((route) => route is! PopupRoute);
  showNotice(
    messenger,
    t.lineDetail.visitByRide,
    action: router == null
        ? null
        : SnackBarAction(
            label: t.record.showRides,
            onPressed: () => router.push(ridesLocation(station: station, title: title)),
          ),
  );
}

/// 방문 토글을 저장 중인 역·환승역. 시트·카드가 열린 채라 저장이 끝나기 전에 또 누를 수 있는데,
/// 그때의 화면 상태는 아직 옛것이라 같은 방문을 두 번 남기게 된다. 끝날 때까지 거듭 누름을 무시한다.
final _visitsInFlight = <String, Completer<void>>{};

/// 저장하지 못하면 알린다.
Future<void> _guardVisit(ScaffoldMessengerState messenger, String key, Future<void> Function() save) async {
  if (_visitsInFlight.containsKey(key)) return;
  final done = _visitsInFlight[key] = Completer<void>();
  await guardWrite(messenger, save);
  _visitsInFlight.remove(key);
  done.complete();
}

/// 되돌릴 수 있는 방문 끄기 하나. 알림이 떠 있는 동안만 산다.
final class _VisitOff {
  _VisitOff(this.change, this.tone);

  final Change change;

  /// 끈 갈래. null이면 역 전체 스위치다.
  final RailTone? tone;

  /// 알림이 뜬 채 같은 스위치를 다시 켜서 생긴 방문. 되돌리면 옛 방문과 겹치므로 함께 지운다.
  final again = <VisitId>[];
}

final _visitOffs = <String, _VisitOff>{};

/// 방문 스위치를 저장한다. 끈 방문은 되돌리기를 띄우고, 켤 때는 띄우지 않는다 (DESIGN §8.2).
///
/// 시트·카드는 연 채 저장하고, 닫거나 다른 역을 연 뒤에도 되돌릴 수 있게 필요한 것은 먼저 다 읽어 둔다.
Future<void> _saveVisits(
  BuildContext context,
  WidgetRef ref,
  String key, {
  required bool on,
  RailTone? tone,
  required Future<Change?> Function(RecordCommands commands) save,
}) {
  final messenger = ScaffoldMessenger.of(context);
  final t = context.t.lineDetail;
  final commands = ref.read(recordCommandsProvider);
  final before = _visitOffs[key];
  return _guardVisit(messenger, key, () async {
    final change = await save(commands);
    if (change == null) return;
    if (on) {
      if (before != null && before.tone == tone) before.again.addAll([for (final visit in change.after.whereType<Visit>()) visit.visitId]);
      return;
    }
    if (!messenger.mounted) return;
    final off = _visitOffs[key] = _VisitOff(change, tone);
    final snack = showUndoSnack(
      messenger,
      message: t.visitRemoved,
      undoLabel: t.undo,
      onUndo: () => _undoVisits(messenger, commands, key, off),
    );
    unawaited(snack.closed.then((_) {
      if (identical(_visitOffs[key], off)) _visitOffs.remove(key);
    }));
  });
}

/// 끈 방문을 되살린다. 같은 역의 저장이 끝나기를 기다린 뒤 한 변경으로 쓴다.
Future<void> _undoVisits(ScaffoldMessengerState messenger, RecordCommands commands, String key, _VisitOff off) async {
  for (var saving = _visitsInFlight[key]; saving != null; saving = _visitsInFlight[key]) {
    await saving.future;
  }
  await _guardVisit(messenger, key, () => commands.undoVisits(off.change, again: off.again));
}

/// 방문일을 고친다. 역 방문 목록과 역 상세의 방문 기록이 함께 쓴다.
Future<void> editVisitDate(BuildContext context, WidgetRef ref, VisitSummary visit) async {
  final commands = ref.read(recordCommandsProvider);
  final result = await showDialog<DateAnswer>(
    context: context,
    builder: (context) => SessionDateDialog(current: visit.dateInput, today: ref.read(todayProvider), firstYear: ref.read(floorYearProvider), visit: true),
  );
  if (result == null || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  Change? change;
  await guardWrite(messenger, () async => change = await commands.setVisitDate(visit.visitId, result.value));
  final done = change;
  if (done == null || !context.mounted) return;
  final t = context.t.lineDetail;
  showUndoSnack(
    messenger,
    message: t.visitDated,
    undoLabel: t.undo,
    onUndo: () => commands.undo(done),
  );
}

/// 방문의 날짜 글.
String visitDateText(BuildContext context, VisitSummary visit) =>
    visit.date == null ? context.t.record.dateUnknown : dateText(context.t, visit.dateInput!);

/// 머리글 아래의 내 기록 띠: 왼쪽은 「가 봤음」 토글, 오른쪽은 지난 기록으로 가는 길 (DESIGN §8.4).
///
/// JR과 JR 외가 함께 서는 환승역은 「가 봤음」 뒤에 갈래마다 토글 하나씩이다. 승하차로 켜진 토글은 자물쇠를 달고, 누르면 기록에서 고치라고 알린다.
class StationRecordStrip extends ConsumerWidget {
  const StationRecordStrip({super.key, required this.unit, required this.name});

  final StationUnit unit;
  final String name;

  static const height = 48.0;

  /// 저장 중·되돌리기를 가리는 열쇠. 떨어진 옛 자리는 지금 역과 따로다.
  String get _key => unit.site.isEmpty ? unit.key : '${unit.key}@${(unit.site.toList()..sort()).first}';

  /// 저장하는 동안에도 화면은 그대로다. 토글이 곧 바뀌고 지도 점도 그 자리에서 갱신된다. 끄면 날짜까지 지워지므로 되돌리기를 띄운다
  /// (DESIGN §8.2). 저장이 끝나기 전의 거듭 누름은 무시한다.
  Future<void> _toggle(BuildContext context, WidgetRef ref, StationVisits state, RailTone? tone, bool on) {
    if (_visitsInFlight.containsKey(_key)) return Future.value();
    final deviceId = ref.read(deviceIdProvider.future);
    final hub = state.hub;
    if (hub == null) {
      return _saveVisits(
        context,
        ref,
        _key,
        on: on,
        save: (commands) => on
            ? commands.addVisitNow(node: unit.main, label: name, deviceId: deviceId)
            : commands.deleteVisits(state.visits.map((visit) => visit.visitId)),
      );
    }
    final edit = hubVisitToggle(hub, tone: tone, on: on);
    if (edit.isEmpty) return Future.value();
    final stationName = ref.read(stationNameProvider);
    return _saveVisits(context, ref, _key, on: on, tone: tone, save: (commands) async {
      final add = edit.add;
      final label = add == null ? null : await stationName(add.node);
      return commands.editVisitsNow(
        remove: [for (final id in edit.remove) VisitId(id)],
        add: add == null ? null : (node: add.node, label: nameOr(label, add.node), tone: add.tone),
        deviceId: deviceId,
      );
    });
  }

  void _press(BuildContext context, WidgetRef ref, StationVisits state, RailTone? tone) {
    if (tone == null) {
      if (state.visits.isNotEmpty) return unawaited(_toggle(context, ref, state, null, false));
      if (state.locked.isEmpty) return unawaited(_toggle(context, ref, state, null, true));
    } else if (!state.locked.contains(tone)) {
      return unawaited(_toggle(context, ref, state, tone, !state.hub!.visitedAs(tone)));
    }
    showVisitByRide(context, station: unit.scope, title: name);
  }

  static Color toneColor(AppTokens tokens, Set<RailTone> tones) => tones.isEmpty
      ? tokens.lineClosedRidden
      : tones.contains(RailTone.other)
          ? tokens.lineRiddenOther
          : tokens.lineRiddenJr;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final t = context.t;
    final state = ref.watch(stationVisitsProvider(unit));
    final rideIds = ref.watch(rideRolesAtStationProvider(unit.scope)).value?.keys.toSet() ?? const <RideId>{};
    final planned = rideIds.intersection(ref.watch(plannedRideIdsProvider)).length;
    final past = rideIds.length - planned;
    final rides = [
      if (past > 0) t.station.rides(n: past),
      if (planned > 0) t.planned.plus(n: planned),
    ].join(' · ');
    void openRides() => unawaited(GoRouter.of(context).push(ridesLocation(station: unit.scope, title: name)));
    final text = Theme.of(context).textTheme;
    final ridesStyle = text.bodyMedium?.copyWith(fontFeatures: tabularFigures);
    final toggles = !state.split
        ? [
            _VisitToggle(
              label: t.station.visited,
              semantics: t.mapSheet.visited,
              color: toneColor(tokens, state.tones),
              on: state.anyOn,
              locked: state.visits.isEmpty && state.locked.isNotEmpty,
              onTap: () => _press(context, ref, state, null),
            ),
          ]
        : [
            for (final tone in const [RailTone.jr, RailTone.other])
              _VisitToggle(
                label: tone == RailTone.jr ? t.common.jr : t.common.nonJr,
                semantics: t.mapSheet.visitedTone(tone: tone == RailTone.jr ? t.common.jr : t.common.nonJr),
                color: toneColor(tokens, {tone}),
                on: state.isOn(tone),
                locked: state.locked.contains(tone),
                onTap: () => _press(context, ref, state, tone),
              ),
          ];
    // 갈래만 적힌 두 토글은 무엇을 켜는지 알 수 없어 앞에 「가 봤음」을 적는다. 화면 읽기는 토글마다 이미 읽는다
    final lead = state.split ? t.station.visited : null;
    final leadStyle = text.bodySmall?.copyWith(color: tokens.textMuted);
    return Container(
      constraints: const BoxConstraints(minHeight: height),
      decoration: BoxDecoration(border: Border.symmetric(horizontal: BorderSide(color: tokens.hairline))),
      child: LayoutBuilder(
        builder: (context, box) {
          // 한 줄에 다 들지 않으면(320dp) 「가 봤음」은 토글 위의 작은 글로 올라간다. 지난 기록의 글을 알아보기 어렵게 줄이지 않는다
          final leadWidth = lead == null ? 0.0 : _edge + textWidth(context, lead, leadStyle).ceilToDouble();
          final needed = leadWidth +
              [for (final (i, toggle) in toggles.indexed) toggle.widthOf(context, start: i == 0 && lead != null ? _afterLead : null)].fold(0.0, (a, b) => a + b) +
              (rides.isEmpty ? 0 : _ridesPadding.horizontal + (textWidth(context, rides, ridesStyle) + _chevron) * _ridesShrink);
          final above = lead != null && needed > box.maxWidth;
          final top = above ? _captionRoom : 0.0;
          final row = Row(
            children: [
              if (lead != null && !above)
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: _edge),
                  child: ExcludeSemantics(child: Text(lead, maxLines: 1, softWrap: false, style: leadStyle)),
                ),
              for (final (i, toggle) in toggles.indexed) ...[
                if (i > 0) Container(width: 1, height: 20, margin: EdgeInsets.only(top: top), color: tokens.hairline),
                toggle.at(start: i > 0 ? 12 : lead != null && !above ? _afterLead : _edge, top: top),
              ],
              Expanded(
                child: rides.isEmpty
                    ? const SizedBox.shrink()
                    : Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: TapSemantics(
                          label: rides,
                          onTap: openRides,
                          child: InkWell(
                            onTap: openRides,
                            child: Container(
                              constraints: const BoxConstraints(minHeight: height),
                              padding: _ridesPadding.add(EdgeInsets.only(top: top)),
                              // 좁은 폭에서 예정까지 적히면 접지 않고 줄인다
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: AlignmentDirectional.centerEnd,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(rides, style: ridesStyle),
                                    Icon(Icons.chevron_right, size: _chevron, color: tokens.textMuted),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
              ),
            ],
          );
          if (!above) return row;
          return Stack(
            children: [
              row,
              PositionedDirectional(
                start: _edge,
                top: 3,
                child: IgnorePointer(child: ExcludeSemantics(child: Text(lead, maxLines: 1, softWrap: false, style: text.labelSmall?.copyWith(color: tokens.textMuted)))),
              ),
            ],
          );
        },
      ),
    );
  }

  /// 줄의 앞 여백. 머리글과 같은 선이다.
  static const _edge = 20.0;

  /// 앞의 「가 봤음」과 첫 토글의 원 사이.
  static const _afterLead = 10.0;

  /// 「가 봤음」이 토글 위로 올라갔을 때 토글과 지난 기록이 내려앉는 몫.
  static const _captionRoom = 14.0;
  static const _chevron = 20.0;
  static const _ridesPadding = EdgeInsetsDirectional.only(start: 12, end: 16);

  /// 지난 기록의 글은 이 비율까지만 줄이고 한 줄에 둔다.
  static const _ridesShrink = 0.85;
}

/// 「가 봤음」 토글 하나. 원이 비면 아직, 차면 다녀온 것이다. 탑승 기록이 켠 것은 자물쇠를 단다.
class _VisitToggle extends StatelessWidget {
  const _VisitToggle({
    required this.label,
    required this.semantics,
    required this.color,
    required this.on,
    required this.locked,
    required this.onTap,
    this.start = 12,
    this.top = 0,
  });

  /// 줄에 앉힌 토글. [start]는 앞 여백, [top]은 위에 적힌 글의 자리다.
  _VisitToggle at({required double start, required double top}) =>
      _VisitToggle(label: label, semantics: semantics, color: color, on: on, locked: locked, onTap: onTap, start: start, top: top);

  TextStyle? _style(BuildContext context) => Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: on ? FontWeight.w700 : FontWeight.w400);

  /// 토글의 폭. 아래 여백·원·자물쇠와 같은 값이다.
  double widthOf(BuildContext context, {double? start}) =>
      (start ?? this.start) + 12 + 8 + textWidth(context, label, _style(context)).ceilToDouble() + (on && locked ? 4 + 14 : 0) + 12;

  final String label;
  final String semantics;
  final Color color;
  final bool on;
  final bool locked;
  final VoidCallback onTap;

  final double start;
  final double top;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return TapSemantics(
      label: semantics,
      toggled: on,
      enabled: true,
      hint: context.t.mapSheet.visitedHint,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: StationRecordStrip.height, minWidth: 48),
          padding: EdgeInsetsDirectional.only(start: start, top: top, end: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: on ? color : null,
                  border: Border.all(color: color, width: 3),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                label,
                style: _style(context),
              ),
              if (on && locked) ...[
                const SizedBox(width: 4),
                Icon(Icons.lock_outline, size: 14, color: tokens.textMuted),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
