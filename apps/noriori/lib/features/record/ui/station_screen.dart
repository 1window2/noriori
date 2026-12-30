import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/session_providers.dart';
import '../../../app/spotlight_provider.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/load_error.dart';
import '../../../i18n/strings.g.dart';
import '../controller/station_detail_controller.dart';
import 'station_body.dart';

/// 역 상세 화면 (`/station/:id`, DESIGN §8.4). 내용은 지도의 패널과 같다.
class StationScreen extends ConsumerStatefulWidget {
  const StationScreen({super.key, required this.id});

  /// 노드(`n_…`), 환승역(`sh_…`), 열람 전용 역(`a_…`)의 ID.
  final String id;

  @override
  ConsumerState<StationScreen> createState() => _StationScreenState();
}

class _StationScreenState extends ConsumerState<StationScreen> {
  /// 지도에서 돌아왔으면 떠날 때 굴린 자리다.
  double? _left;
  ScrollController? _scroll;
  late final VoidCallback _release;
  double _offset = 0;

  @override
  void initState() {
    super.initState();
    final back = ref.read(spotlightReturnProvider), key = 'station/${widget.id}';
    _left = back.take(key);
    if (_left case final left?) _scroll = ScrollController(initialScrollOffset: _offset = left);
    _release = back.keep(key, () => _offset);
  }

  @override
  void dispose() {
    _release();
    _scroll?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.id;
    final target = StationTarget(id);
    final detail = ref.watch(stationDetailProvider(target));
    final rest = ref.watch(stationMoreProvider(target));
    final more = rest.value ?? StationMore.none;
    // 아래 절이 오기 전에 그리면 내용이 짧아 굴린 자리가 줄어든다
    final waits = _left != null && rest.isLoading && !rest.hasValue;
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
                exitSpotlight(ref);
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
          AsyncValue(value: final found?) when !waits => NotificationListener<ScrollUpdateNotification>(
              onNotification: (note) {
                if (note.depth == 0) _offset = note.metrics.pixels;
                return false;
              },
              child: CustomScrollView(
                controller: _scroll,
                slivers: [
                  SliverToBoxAdapter(child: StationTop(detail: found, titleTop: 0)),
                  SliverToBoxAdapter(child: StationSections(detail: found, more: more)),
                ],
              ),
            ),
          AsyncValue(hasError: true, :final error) => LoadError(error, onRetry: () => ref.invalidate(stationDetailProvider(target))),
          AsyncValue(hasValue: true, value: null) => LoadError.missing(context.t.station.missing),
          _ => const Center(child: CircularProgressIndicator()),
        },
      ),
    );
  }
}
