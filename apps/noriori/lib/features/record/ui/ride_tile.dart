import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/date_text.dart';
import '../../../app/session_providers.dart';
import '../../../app/theme/app_theme.dart';
import '../../../i18n/strings.g.dart';
import '../controller/record_list_controller.dart';
import 'session_date.dart' show plannedLabel;

/// 기록 목록과 여정 화면의 한 줄 (DESIGN §8.2 안 B).
///
/// 첫 줄은 `● 탄 역 → ● 내린 역`이다. 꽉 찬 점은 그 역에서 승하차, 빈 점은 지나감이다. 점 색은 그 끝 노선의 갈래로
/// JR이면 초록, JR 외이면 파랑이다. 긴 이름은 흐르지 않고 말줄임한다.
/// 둘째 줄은 `노선 · 거리 · 날짜 · 출처 · 갈아탐 · 상태`다. [onDelete]를 주면 오른쪽 끝에 휴지통 단추(48dp)를 단다.
class RideTile extends ConsumerWidget {
  const RideTile({super.key, required this.ride, this.onDelete, this.stationRole});

  final RideSummary ride;

  /// 휴지통 단추를 눌렀다. 없으면 단추를 그리지 않는다(여정 화면, 고르는 중).
  final VoidCallback? onDelete;

  /// 역 기준 목록(`/rides?station=`)에서 그 역의 역할(승하차·통과). 둘째 줄에 적는다.
  final NodeRole? stationRole;

  String? _badge(BuildContext context) {
    final t = context.t.record.status;
    return switch (ride.status) {
      ResolveStatus.ok => null,
      ResolveStatus.partial => t.partial,
      ResolveStatus.needsInput => t.needsInput,
      ResolveStatus.unknownRef => t.unknownRef,
      ResolveStatus.invalid => t.invalid,
      ResolveStatus.error => t.error,
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.t.record;
    final tokens = context.tokens;
    final km = ride.km10;
    // 탄 역이나 내린 역의 km가 추정값이면 km 자리에 `?`를 보인다 (DESIGN §4.5)
    final network = ref.watch(networkProvider);
    final estimated =
        km != null &&
        rideKmEstimated(
          network,
          fromLine: ride.lineId,
          from: ride.fromNode,
          toLine: ride.toLineId,
          to: ride.toNode,
          date: ride.date == null ? null : DateSpan.parse(ride.date!),
        );
    final raw = ride.shownDate;
    // 끝 역 점은 그 끝 노선의 갈래 색이다. JR 초록·JR 외 파랑, 노선을 모르면 탄 선의 기본 파랑 (DESIGN §8.0)
    final day = raw == null ? null : DateSpan.parse(raw);
    // 예정 기록(「곧 탈 구간」)은 「예정 · D-n」을 앞에 달고 끝 역 점은 점선 색의 빈 점이다 (DESIGN §5.5)
    final planned = plannedLabel(context, ride.dateInput, ref.watch(todayProvider));
    Color? toneColor(String? lineId) => switch (lineEndTone(network, lineId, date: day)) {
          RailTone.jr => planned != null ? tokens.linePlannedJr : tokens.lineRiddenJr,
          RailTone.other => planned != null ? tokens.linePlanned : tokens.lineRiddenOther,
          null => planned != null ? tokens.linePlanned : null,
        };
    final fromColor = toneColor(ride.lineId);
    final toColor = toneColor(ride.toLineId ?? ride.lineId);
    final text = Theme.of(context).textTheme;
    final source = ride.importSource;
    final meta = [
      switch (ride.serviceName) {
        final name? => t.viaService(name: name),
        null => ride.lineLabel,
      },
      if (km != null) t.km(km: kmLabelOf(km * 100, estimated: estimated)),
      if (raw == null) t.dateUnknown else dateText(context.t, raw),
      if (source != null) source.startsWith('noritsubushi') ? t.sourceNoritsubushi : t.sourceImported,
      if (ride.transferCount > 0) t.transfers(n: ride.transferCount),
      ?switch (stationRole) {
        NodeRole.alighted => t.roleAlighted,
        NodeRole.passed => t.rolePassed,
        null => null,
      },
      ?_badge(context),
    ].join(' · ');
    // 끝 점·글은 해석한 역할로 그린다(구조상 서지 않는 끝은 통과). 캐시 전이면 깃발이다 (DESIGN §2.8 해석 규칙)
    final from = ride.fromShownAlighted ? t.boarded(name: ride.fromLabel) : t.passedAt(name: ride.fromLabel);
    final to = ride.toShownAlighted ? t.gotOff(name: ride.toLabel) : t.passedAt(name: ride.toLabel);
    final title = text.titleMedium;
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 12, onDelete == null ? 24 : 4, 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                // 점은 뜻으로 읽는다(「신주쿠 승차, 도쿄 하차」). 검은 원으로 읽히지 않게 그림은 읽기에서 뺀다
                Semantics(
                  label: [?planned, from, to].join(', '),
                  child: ExcludeSemantics(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          WidgetSpan(
                            alignment: PlaceholderAlignment.middle,
                            child: EndDot(filled: planned == null && ride.fromShownAlighted, color: fromColor),
                          ),
                          const WidgetSpan(child: SizedBox(width: 4)),
                          TextSpan(text: ride.fromLabel),
                          const TextSpan(text: ' → '),
                          WidgetSpan(
                            alignment: PlaceholderAlignment.middle,
                            child: EndDot(filled: planned == null && ride.toShownAlighted, color: toColor),
                          ),
                          const WidgetSpan(child: SizedBox(width: 4)),
                          TextSpan(text: ride.toLabel),
                        ],
                      ),
                      style: title,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                if (planned == null)
                  Text(
                    meta,
                    style: text.bodySmall?.copyWith(fontFeatures: tabularFigures),
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                  )
                else
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '$planned · ',
                          style: TextStyle(color: tokens.linePlanned, fontWeight: FontWeight.w700),
                        ),
                        TextSpan(text: meta),
                      ],
                    ),
                    style: text.bodySmall?.copyWith(fontFeatures: tabularFigures),
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          if (onDelete case final delete?)
            IconButton(
              tooltip: t.deleteRide(from: ride.fromLabel, to: ride.toLabel),
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              icon: Icon(Icons.delete_outline, color: tokens.textMuted),
              onPressed: delete,
            ),
        ],
      ),
    );
  }
}

/// 기록 줄 끝 역의 작은 점(7dp). 꽉 차면 그 역에서 승하차, 비면 지나감이다. 읽기에서는 빠진다.
/// [color]는 그 끝 노선의 갈래 색(JR 초록·JR 외 파랑)이고, 없으면(노선을 모르는 기록) 탄 선의 기본 파랑이다.
class EndDot extends StatelessWidget {
  const EndDot({super.key, required this.filled, this.color});

  final bool filled;
  final Color? color;

  static const double size = 7;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final paint = color ?? tokens.lineRidden;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: filled ? paint : tokens.surface,
          border: filled ? null : Border.all(color: paint, width: 1.5),
        ),
      ),
    );
  }
}
