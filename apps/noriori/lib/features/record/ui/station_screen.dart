import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/session_providers.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/load_error.dart';
import '../../../i18n/strings.g.dart';
import '../controller/station_detail_controller.dart';
import 'station_body.dart';

/// 역 상세 화면 (`/station/:id`, DESIGN §8.4). 내용은 지도의 패널과 같다.
class StationScreen extends ConsumerWidget {
  const StationScreen({super.key, required this.id});

  /// 노드(`n_…`), 환승역(`sh_…`), 열람 전용 역(`a_…`)의 ID.
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final target = StationTarget(id);
    final detail = ref.watch(stationDetailProvider(target));
    final more = ref.watch(stationMoreProvider(target)).value ?? StationMore.none;
    final found = detail.value;
    // 열람 전용 역은 지도에 점이 없다. 같은 자리에 기록할 수 있는 역이 있으면 그 역을 보인다. 좌표를 모르는 역도 점이 없다
    final node = found == null ? null : (found.unit.viewOnly ? found.archive?.node : found.unit.main);
    return Scaffold(
      backgroundColor: context.tokens.paper,
      appBar: AppBar(
        backgroundColor: context.tokens.paper,
        actions: [
          if (node != null && found!.hasPosition)
            IconButton(
              tooltip: context.t.search.showOnMap,
              icon: const Icon(Icons.map_outlined),
              onPressed: () {
                ref.read(mapFocusProvider.notifier).focus(node);
                ref.read(stationPanelProvider.notifier).open(StationTarget(found.unit.viewOnly ? node : id));
                context.go('/map');
              },
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        top: false,
        child: switch (detail) {
          AsyncValue(value: final found?) => CustomScrollView(
              slivers: [
                SliverToBoxAdapter(child: StationTop(detail: found, titleTop: 0)),
                SliverToBoxAdapter(child: StationSections(detail: found, more: more)),
              ],
            ),
          AsyncValue(hasError: true, :final error) => LoadError(error, onRetry: () => ref.invalidate(stationDetailProvider(target))),
          AsyncValue(hasValue: true) => LoadError.missing(context.t.station.missing),
          _ => const Center(child: CircularProgressIndicator()),
        },
      ),
    );
  }
}
