import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/long_word.dart';
import '../../../app/widgets/name_value_text.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';

// 한 번에 기록 화면의 줄들: 출발·도착·날짜, 왕복, 경유, 경로.

/// 도착 줄의 「왕복」 체크 상자. 글자까지 한 단추이고 줄(역 고르기)을 누르지 않는다. [onChanged]가 null이면 끌 수도 켤 수도 없다.
class JourneyRoundTripBox extends StatelessWidget {
  const JourneyRoundTripBox({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final onChanged = this.onChanged;
    final text = Theme.of(context).textTheme;
    // 체크 상자와 글자를 한 칸으로 읽는다
    return MergeSemantics(
      child: InkWell(
        key: const ValueKey('journey-round-trip'),
        borderRadius: BorderRadius.circular(8),
        // 막혔을 때도 누름을 여기서 받는다. 비워 두면 줄이 받아 역 고르기가 열린다
        onTap: () => onChanged?.call(!value),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [
                SizedBox.square(
                  dimension: 24,
                  child: Checkbox(value: value, onChanged: onChanged == null ? null : (_) => onChanged(!value)),
                ),
                Flexible(
                  child: Text(
                    context.t.journey.roundTrip,
                    style: text.bodyMedium?.copyWith(color: onChanged == null ? context.tokens.textClosed : context.tokens.text),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 고르는 줄 하나(출발역·도착역·날짜). 고른 값은 본문 색, 아직 고르지 않았으면 흐린 「선택」이고 오른쪽에 화살표가 있다.
/// 세 줄이 같은 꼴이라 어느 것이 눌리는 줄인지 한눈에 보인다
class JourneyPickRow extends StatelessWidget {
  const JourneyPickRow({super.key, required this.label, required this.value, required this.placeholder, required this.onTap, this.option});

  final String label;

  /// 고른 값. null이면 아직 고르지 않았다
  final String? value;
  final String placeholder;
  final VoidCallback onTap;

  /// 이름 바로 오른쪽의 단추(도착 줄의 「왕복」). 있으면 역 이름은 남는 폭만 쓰고 모자라면 두 줄이다.
  final Widget? option;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    if (option case final option?) {
      return ListTile(
        minVerticalPadding: 4,
        title: LayoutBuilder(
          builder: (context, box) => Row(
            children: [
              Text(label),
              const SizedBox(width: 4),
              // 글자가 아주 넓어도 역 이름 자리를 남긴다. 모자라면 단추 이름이 줄을 바꾼다
              ConstrainedBox(constraints: BoxConstraints(maxWidth: box.maxWidth * .6), child: option),
              const SizedBox(width: 4),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, room) => Text(
                    value == null ? placeholder : noWidow(value!),
                    semanticsLabel: value ?? placeholder,
                    maxLines: 2,
                    textAlign: TextAlign.end,
                    overflow: TextOverflow.ellipsis,
                    // 긴 로마자 낱말은 낱말 가운데서 끊지 않게 줄인다(「Shimonosek/i」)
                    style: fitLongWord(context, value ?? placeholder,
                        text.bodyMedium?.copyWith(color: value == null ? tokens.textMuted : tokens.text), room.maxWidth),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right, color: tokens.textMuted),
            ],
          ),
        ),
        onTap: onTap,
      );
    }
    return ListTile(
      title: Text(label),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          // 긴 역 이름이 줄 이름을 밀어내지 않게 줄 폭의 절반까지만 쓴다
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .5),
            child: Text(
              value ?? placeholder,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.bodyMedium?.copyWith(color: value == null ? tokens.textMuted : tokens.text),
            ),
          ),
          Icon(Icons.chevron_right, color: tokens.textMuted),
        ],
      ),
      onTap: onTap,
    );
  }
}

/// 경유 줄 (DESIGN §6.1). 역 이름(폭 40%까지), 「여기서 환승」 작은 스위치, 빼기 단추. 큰 글자·좁은 폭에서는 스위치와
/// 그 이름이 다음 줄로 내려간다.
class JourneyViaRow extends StatelessWidget {
  const JourneyViaRow({super.key, required this.label, required this.name, required this.change, required this.onChange, required this.onRemove});

  final String label;
  final String name;
  final bool change;
  final ValueChanged<bool> onChange;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final t = context.t.journey;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final nameStyle = text.bodyMedium?.copyWith(color: tokens.text);
    final noteStyle = text.labelSmall?.copyWith(color: tokens.textMuted);
    final shown = Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.end, style: nameStyle);
    final toggle = MergeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          Flexible(child: Text(t.viaChange, style: noteStyle)),
          Switch(value: change, onChanged: onChange, materialTapTargetSize: MaterialTapTargetSize.shrinkWrap),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 4, 8, 4),
      child: LayoutBuilder(builder: (context, box) {
        // 이름과 스위치가 한 줄에 들지 않으면 스위치만 다음 줄로 내린다. 이름은 늘 「경유 n」과 같은 줄이다.
        // 스위치 60, 닫기 단추 48, 사이 8·8·8·4
        final room = box.maxWidth - textWidth(context, label, text.bodyLarge) - textWidth(context, t.viaChange, noteStyle) - 60 - 48 - 28 - 2;
        final one = textWidth(context, name, nameStyle) <= room;
        final head = Row(
          spacing: 8,
          children: [
            Text(label, style: text.bodyLarge),
            Expanded(child: shown),
            if (one) toggle,
            IconButton(icon: const Icon(Icons.close), tooltip: t.viaRemove, onPressed: onRemove),
          ],
        );
        if (one) return head;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [head, Padding(padding: const EdgeInsetsDirectional.only(end: 56), child: toggle)],
        );
      }),
    );
  }
}

/// 경로 줄 (DESIGN §6.1). 경로가 있으면 처음부터 있고, 찾는 동안·찾은 뒤 높이가 같다.
/// 찾는 중이면 오른쪽에 작은 진행 표시이고 누를 수 없다. 찾지 못하고 실패하면 「다시 시도」다. 다 찾으면 「i/n ›」이고, 후보가 하나면 화살표·누름이 없다(처음 쓰는 사용자 단순화).
/// 선택 해제면 요약이 흐린 「경로 미선택」이고 번호 없이 화살표만 있다.
class JourneyChoiceRow extends StatelessWidget {
  const JourneyChoiceRow({
    super.key,
    required this.label,
    required this.summary,
    required this.count,
    required this.index,
    required this.onTap,
    this.muted = false,
    this.failed = false,
  });

  final String label;

  /// 노선 이름과 「외 n · km」. 좁으면 이름만 줄인다.
  final ({String name, String value}) summary;

  /// 후보 수. null이면 찾는 중이다.
  final int? count;

  /// 고른 후보 번호. null이면 선택 해제다.
  final int? index;
  final VoidCallback? onTap;
  final bool muted;

  /// 다른 후보를 읽지 못했다. 오른쪽이 「다시 시도」이고 [onTap]이 다시 찾는다.
  final bool failed;

  @override
  Widget build(BuildContext context) {
    final t = context.t.journey;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final count = this.count;
    final index = this.index;
    final end = failed
        ? Text(context.t.start.retry, semanticsLabel: '${context.t.app.loadFailed}, ${context.t.start.retry}', style: text.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.primary))
        : count == null
        ? Semantics(
            label: t.routesLoading,
            child: const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)),
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 4,
            children: [
              if (count > 1 && index != null) Text(t.routeOf(i: index + 1, n: count), style: text.bodyMedium?.copyWith(color: tokens.textMuted)),
              if (onTap != null) Icon(Icons.chevron_right, color: tokens.textMuted),
            ],
          );
    // 끝의 「i/n ›」도 제목 줄 안에 둔다. 이름표가 폭의 절반을 넘는 큰 글자에서는 요약을 빼고 이름표가 줄을 바꾼다
    // (요약은 아래 상세에 그대로 있다)
    return ListTile(
      key: const ValueKey('journey-route-row'),
      contentPadding: const EdgeInsets.fromLTRB(24, 0, 16, 0),
      title: LayoutBuilder(builder: (context, box) {
        final roomy = textWidth(context, label, DefaultTextStyle.of(context).style) < box.maxWidth / 2;
        return Row(
          spacing: 12,
          children: [
            if (roomy) ...[
              Text(label),
              Expanded(
                child: NameValueText(
                    name: summary.name,
                    value: summary.value,
                    textAlign: TextAlign.end,
                    style: text.bodyMedium?.copyWith(color: muted ? tokens.textMuted : tokens.text)),
              ),
            ] else
              Expanded(child: Text(label)),
            end,
          ],
        );
      }),
      onTap: onTap,
    );
  }
}

/// 「경로」 줄 바로 아래의 「열차」 줄 (DESIGN §6.1). 이 두 역을 한 번에 잇는 열차가 있을 때만 있다. [value]가 null이면 「정하지 않음」이다.
class JourneyTrainRow extends StatelessWidget {
  const JourneyTrainRow({super.key, required this.label, required this.value, required this.onTap});

  final String label;
  final String? value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    return ListTile(
      key: const ValueKey('journey-train-row'),
      contentPadding: const EdgeInsets.fromLTRB(24, 0, 16, 0),
      title: Row(
        spacing: 12,
        children: [
          Text(label),
          Expanded(
            child: Text(
              namesOf(context, value ?? context.t.train.unset),
              semanticsLabel: spoken(value ?? context.t.train.unset),
              textAlign: TextAlign.end,
              style: text.bodyMedium?.copyWith(color: value == null ? tokens.textMuted : tokens.text),
            ),
          ),
          Icon(Icons.chevron_right, color: tokens.textMuted),
        ],
      ),
      onTap: onTap,
    );
  }
}
