import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/date_text.dart';
import '../../../app/session_providers.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/tap_semantics.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';

/// 날짜는 큰 줄 대신 제목 옆의 칩이다.
class SessionDateChip extends StatelessWidget {
  const SessionDateChip({super.key, required this.label, this.shown, required this.onTap});

  /// 화면 읽기가 읽는 온전한 글.
  final String label;

  /// 좁아서 줄인 글(「예정 · 」을 뺀 날짜). 없으면 [label]을 그대로 보인다.
  final String? shown;
  final VoidCallback onTap;

  /// [label]을 적은 칩의 폭. 머리글이 제목 자리를 잴 때 쓴다. 아래 칩의 여백·화살표·테두리와 같은 값이다
  static double widthOf(BuildContext context, String label) =>
      textWidth(context, label, Theme.of(context).textTheme.labelMedium).ceilToDouble() + 12 + 8 + 2 + 16 + 2;

  /// 칩 곁에 남아야 하는 제목 폭. 노선 이름의 앞 서너 글자를 읽을 수 있다(머리글의 회사 이름 칸도 72다). 이보다 좁으면 흐르는 이름이 한 글자도 안 보이거나 반 글자만 보였다
  static double minTitle(BuildContext context) => MediaQuery.textScalerOf(context).scale(72);

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    return TapSemantics(
      label: label,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: tokens.hairline),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 2,
              children: [
                Text(shown ?? label, maxLines: 1, softWrap: false, style: text.labelMedium?.copyWith(color: tokens.text)),
                Icon(Icons.expand_more, size: 16, color: tokens.textMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

final class DateAnswer {
  const DateAnswer(this.value);

  final String? value;
}

/// 탑승일 대화상자를 열어 답을 받는다. 닫기만 하면 null이다. 부른 화면은 답이 온 뒤에도 떠 있는지(mounted) 본다.
Future<DateAnswer?> askRideDate(BuildContext context, WidgetRef ref, String? current) => showDialog<DateAnswer>(
      context: context,
      builder: (context) => SessionDateDialog(current: current, today: ref.read(todayProvider), firstYear: ref.read(floorYearProvider), allowFuture: true),
    );

/// 하루, 달, 해를 받는다. 달력에 없는 날짜는 받지 않는다.
///
/// [allowFuture]면 1년 뒤까지의 앞날을 하루로 받는다(「곧 탈 구간」, DESIGN §5.5). 아니면 오늘까지다(역 방문).
class SessionDateDialog extends StatefulWidget {
  const SessionDateDialog({
    super.key,
    required this.current,
    required this.today,
    required this.firstYear,
    this.allowFuture = false,
    this.visit = false,
  });

  /// 역 방문의 날짜다. 제목이 「방문일」이고 탑승 기록에만 맞는 안내(직통·환승)는 보이지 않는다.
  final bool visit;

  final String? current;
  final String today;

  /// 달력의 첫 해. 팩이 정한 기준일의 해다.
  final int firstYear;

  /// 앞날(예정 기록)을 받는가.
  final bool allowFuture;

  @override
  State<SessionDateDialog> createState() => _SessionDateDialogState();
}

class _SessionDateDialogState extends State<SessionDateDialog> {
  late final _field = TextEditingController(
    text: dateFieldText(widget.current),
  );

  /// 받지 않은 글([text])과 그 까닭([why]). 글을 고치면 지운다.
  ({String text, String why})? _refused;

  String? get _horizon => widget.allowFuture ? futureHorizon(widget.today) : null;

  /// 지금 적힌 글이 받을 수 있는 예정(앞날 하루)인가. 칩과 한 줄 안내가 따른다.
  bool _planned = false;

  @override
  void initState() {
    super.initState();
    _planned = _plannedNow();
    _field.addListener(_watch);
  }

  bool _plannedNow() {
    if (!widget.allowFuture) return false;
    try {
      return isPlannedInput(parseRideInput(_field.text, today: widget.today, horizon: _horizon), widget.today);
    } on FormatException {
      return false;
    }
  }

  void _watch() {
    final planned = _plannedNow();
    final edited = _refused != null && _refused!.text != _field.text;
    if (planned == _planned && !edited) return;
    setState(() {
      _planned = planned;
      if (edited) _refused = null;
    });
  }

  String _refusal() => rideDateRefusal(context, _field.text, today: widget.today, allowFuture: widget.allowFuture);

  void _apply() {
    final t = context.t.session;
    try {
      final value = parseRideInput(_field.text, today: widget.today, horizon: _horizon);
      // 달력의 첫 해보다 이른 날짜는 받지 않는다. 달력(showDatePicker)은 막는데 글로 적으면 통과해 날짜 모름으로 조용히 바뀌었다 (10-2회차 Q5)
      if (value != null && int.parse(DateSpan.parse(value).lo.substring(0, 4)) < widget.firstYear) {
        setState(() => _refused = (text: _field.text, why: t.dateTooEarly(year: widget.firstYear)));
        return;
      }
      Navigator.pop(context, DateAnswer(value));
    } on FormatException {
      setState(() => _refused = (text: _field.text, why: _refusal()));
    }
  }

  Future<void> _pick() async {
    final now = DateTime.parse(widget.today);
    final raw = widget.current;
    // 달력은 기준일의 해부터다. 그보다 이른 날짜는 날짜 모름이라 고를 것이 없다 (DESIGN §4.6)
    final first = DateTime(widget.firstYear);
    final at = raw == null ? now : DateTime.parse(DateSpan.parse(raw).lo);
    final last = widget.allowFuture ? DateTime.parse(_horizon!) : now;
    final initial = at.isBefore(first) ? first : (at.isAfter(last) ? last : at);
    final picked = await showDatePicker(
      context: context,
      firstDate: first,
      lastDate: last,
      initialDate: initial,
    );
    if (picked == null) return;
    final mm = '${picked.month}'.padLeft(2, '0');
    final dd = '${picked.day}'.padLeft(2, '0');
    _field.text = '${picked.year}-$mm-$dd';
  }

  @override
  void dispose() {
    _field.removeListener(_watch);
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t.session;
    return AlertDialog(
      title: Text(widget.visit ? t.visitDateTitle : t.dateTitle),
      scrollable: true,
      content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _field,
              keyboardType: TextInputType.datetime,
              decoration: InputDecoration(
                hintText: t.dateHint,
                errorText: _refused?.why,
                errorMaxLines: 2,
              ),
            ),
            // 오늘은 누르면 바로 적용한다 (사용자 요청 2026-11-08). 좁은 폭·큰 글자에서는 줄을 바꾼다
            Wrap(
              children: [
                TextButton(onPressed: _pick, child: Text(t.datePick)),
                TextButton(
                  onPressed: () => Navigator.pop(context, DateAnswer(widget.today)),
                  child: Text(t.dateToday),
                ),
              ],
            ),
            // 앞날을 적으면 「예정」과 그날부터 탄 기록이 된다는 한 줄. 달·해로 적은 앞날은 연월일까지 적으라고 알린다
            if (_planned)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  spacing: 8,
                  children: [
                    PlannedPill(label: context.t.planned.badge),
                    Expanded(child: NoticeText(context.t.planned.dateNote, style: Theme.of(context).textTheme.bodySmall)),
                  ],
                ),
              )
            else if (widget.allowFuture)
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: NoticeText(context.t.planned.exactDay, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                ),
              ),
            // 날짜 모름 화면의 기준을 알린다: 역은 모든 시기, 연결(직통·환승)은 마지막 상태 (사용자 결정 2026-11-19)
            if (!widget.visit) Align(
              alignment: Alignment.centerLeft,
              child: NoticeText(t.dateUnknownHint, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
            ),
          ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, const DateAnswer(null)),
          child: Text(t.dateUnknown),
        ),
        TextButton(onPressed: () => Navigator.pop(context), child: Text(t.cancel)),
        FilledButton(onPressed: _apply, child: Text(t.apply)),
      ],
    );
  }
}

/// 탑승일 칸의 글을 받지 않은 까닭. 앞날을 받는 화면은 앞날의 꼴(연월일)과 1년을 따로 알린다 (DESIGN §5.5).
String rideDateRefusal(BuildContext context, String text, {required String today, required bool allowFuture}) {
  final t = context.t;
  if (allowFuture) {
    String? loose;
    try {
      loose = parseTypedDate(text);
    } on FormatException {
      loose = null;
    }
    if (loose != null && isPlannedInput(loose, today)) {
      return DateSpan.parse(loose).lo.compareTo(futureHorizon(today)) > 0 ? t.planned.tooFar : t.planned.exactDay;
    }
  }
  return t.session.dateBad;
}

/// 「예정」 칩. 점선 색의 테두리만 있는 작은 알약이다 (DESIGN §5.5). 기록 목록·여정·날짜 칩이 함께 쓴다.
class PlannedPill extends StatelessWidget {
  const PlannedPill({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: tokens.linePlanned),
      ),
      child: Text(
        label,
        maxLines: 1,
        softWrap: false,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(color: tokens.linePlannedText, fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// 새 기록의 저장 단추 글. 앞날이면 「예정 저장」, 아니면 「기록하기」다 (DESIGN §5.5). 노선 선택기·운행 계통 입력·여러 노선 한 번에 기록이 같이 쓴다.
String saveLabel(BuildContext context, String? dateInput, String today) =>
    isPlannedInput(dateInput, today) ? context.t.planned.save : context.t.session.save;

/// 고른 탑승일의 글. 앞날이면 「예정 · 2027.5.1」이다 (DESIGN §5.5).
String rideDateText(BuildContext context, String dateInput, String today) {
  final day = dateText(context.t, dateInput);
  return isPlannedInput(dateInput, today) ? '${context.t.planned.badge} · $day' : day;
}

/// 예정 기록의 짧은 이름: 「예정 · D-3」. 오늘이 그날이거나 지났으면 null이다.
String? plannedLabel(BuildContext context, String? dateInput, String today) {
  final days = plannedDaysLeft(dateInput, today);
  if (days == null) return null;
  final t = context.t.planned;
  return '${t.badge} · ${t.daysLeft(n: days)}';
}

/// 기본 탑승일이 막차 기준으로 전날일 때의 안내 한 줄 (DESIGN §8.0). 고른 날짜([dateInput])가 기본 탑승일이고
/// 그 값이 오늘(JST 자정 기준)과 다를 때만 보인다. 그 밖에는 자리를 차지하지 않는다.
class LastTrainDayNote extends ConsumerWidget {
  const LastTrainDayNote({super.key, required this.dateInput, this.padding = const EdgeInsets.fromLTRB(24, 4, 24, 8)});

  final String? dateInput;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shown = ref.watch(rideDefaultDateProvider);
    if (dateInput == null || dateInput != shown || shown == ref.watch(todayProvider)) return const SizedBox.shrink();
    return Padding(
      padding: padding,
      child: NoticeText(
        context.t.session.lastTrainDay,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.tokens.textMuted),
      ),
    );
  }
}

/// 그날 그 구간을 탈 수 없다는 경고. 저장이나 날짜 변경을 받지 않았음을 [body]로 알린다 (DESIGN §2.8 J).
Future<void> showUnridable(BuildContext context, String body) {
  final t = context.t.session;
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(t.unridableTitle),
      content: NoticeText(body),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(t.unridableOk)),
      ],
    ),
  );
}
