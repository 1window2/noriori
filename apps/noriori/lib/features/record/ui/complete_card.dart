import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/date_text.dart';
import '../../../app/file_share.dart';
import '../../../app/session_providers.dart';
import '../../../app/theme/app_theme.dart';
import '../../../i18n/strings.g.dart';
import '../controller/record_list_controller.dart';
import '../controller/record_session_controller.dart';
import 'ride_ticket.dart';
import '../../../app/log.dart';
import '../../../app/widgets/guarded_write.dart';
import '../../../app/widgets/notice_snack.dart';
import '../../../app/widgets/text_rules.dart';

/// 저장한 기록을 알린다: 처음 완주면 축하 카드, 예정 기록이면 안내, 그리고 되돌리기가 달린 승차권.
/// 축하 카드를 닫는 사이 화면이 사라지면 그 뒤는 띄우지 않는다. 새 기록을 저장하는 화면들이 같이 쓴다.
/// [messenger]는 저장한 화면이 닫혀도 남는 알림 자리다: 예정 안내와 되돌리기 실패가 화면이 닫힌 뒤에 보인다.
Future<void> showSavedRide(
  BuildContext context,
  ScaffoldMessengerState messenger,
  RideTicketData ticket,
  Change change,
  RecordCommands commands,
) async {
  if (ticket.completed && context.mounted) await showCompleteCard(context, ticket);
  if (!context.mounted) return;
  if (ticket.planned) showNotice(messenger, context.t.planned.added);
  showRideTicket(
    context,
    ticket,
    onUndo: () => guardWrite(messenger, () => commands.undo(change)),
  );
}

/// 노선을 처음 완주하면 축하 카드를 띄운다. 닫기가 있고 흐름을 막지 않는다 (DESIGN §3.3).
Future<void> showCompleteCard(BuildContext context, RideTicketData data) => showDialog<void>(
      context: context,
      builder: (context) => _CompleteCard(data: data),
    );

class _CompleteCard extends ConsumerStatefulWidget {
  const _CompleteCard({required this.data});

  final RideTicketData data;

  @override
  ConsumerState<_CompleteCard> createState() => _CompleteCardState();
}

class _CompleteCardState extends ConsumerState<_CompleteCard> {
  final _card = GlobalKey();

  /// 보내는 중이다. 거듭 눌러도 공유 시트는 하나다
  bool _sharing = false;

  /// 보이는 카드를 그대로 이미지로 만들어 보낸다.
  Future<void> _share() async {
    if (_sharing) return;
    setState(() => _sharing = true);
    final messenger = ScaffoldMessenger.of(context);
    final failed = context.t.data.exportFailed;
    final name = 'noriori-${ref.read(todayProvider)}.png';
    final share = ref.read(fileShareProvider);
    try {
      final boundary = _card.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 3);
      final ByteData? bytes;
      try {
        bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      } finally {
        image.dispose();
      }
      await share.share(name, bytes!.buffer.asUint8List());
    } on Object catch (error) {
      logFailure('공유 실패', error);
      showNotice(messenger, failed);
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final data = widget.data;
    final raw = data.dateInput;
    final total = data.after?.denMeters ?? data.meters;
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 32),
      // 가로 화면과 큰 글자에서는 굴린다
      child: SingleChildScrollView(child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          RepaintBoundary(
            key: _card,
            child: DecoratedBox(
              decoration: BoxDecoration(color: tokens.paper, borderRadius: BorderRadius.circular(18)),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 28, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: [
                    RideStamp(label: t.ticket.completeStamp, date: raw),
                    const SizedBox(height: 4),
                    Text(data.lineName, textAlign: TextAlign.center, style: text.titleLarge),
                    NoWidowText(
                      [
                        '${kmLabel(total)} km',
                        if (raw != null) dateText(t, raw),
                      ].join(' · '),
                      style: text.bodyMedium,
                    ),
                    Text(t.complete.credit, style: text.bodySmall?.copyWith(color: tokens.textMuted)),
                  ],
                ),
              ),
            ),
          ),
          FilledButton(onPressed: _sharing ? null : _share, child: Text(t.complete.share)),
          TextButton(
            style: TextButton.styleFrom(backgroundColor: tokens.paper),
            onPressed: () => Navigator.pop(context),
            child: Text(t.complete.close),
          ),
        ],
      )),
    );
  }
}
