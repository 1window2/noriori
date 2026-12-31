import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/widgets/pills.dart';
import '../../../app/widgets/tab_title.dart';
import '../../../i18n/strings.g.dart';
import '../controller/browse_controller.dart';
import '../controller/ride_query_controller.dart';
import 'browse_screens.dart';
import 'map_sheets.dart';
import 'record_list_screen.dart';
import 'ride_query_bar.dart';
import 'trip_screens.dart';

/// 기록 탭. 찾아서 고르는 길과 훑어서 고르는 길을 나란히 둔다.
class RecordHomeScreen extends ConsumerWidget {
  const RecordHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(recordViewProvider);
    // 탑승 기록의 찾기·거르기·정렬은 다른 목록을 보다 돌아와도 남는다
    ref.watch(rideQueryProvider(RideScope.home));
    final t = context.t.record;
    // 「+」 단추는 셸(router.dart)의 Scaffold가 단다. 안쪽 Scaffold에 두면 셸의 스낵바가 단추를 가렸다 (13회차)
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 탑승 기록에서는 [필터] [정렬] [검색](목록 안 실시간 검색), 다른 목록에서는 노선·역 찾기 하나다 (DESIGN §8.2)
            TabTitle(
              t.title,
              trailing: view == RecordView.rides
                  ? const RideQueryActions(scope: RideScope.home)
                  : IconButton(
                      tooltip: context.t.map.search,
                      icon: const Icon(Icons.search),
                      onPressed: () => context.push('/search'),
                    ),
              trailingIsIcon: true,
            ),
            UnderlineTabs<RecordView>(
              values: RecordView.values,
              label: (value) => switch (value) {
                RecordView.lines => t.view.lines,
                RecordView.rides => t.view.rides,
                RecordView.trips => t.view.trips,
                RecordView.visits => t.view.visits,
              },
              selected: view,
              onChanged: ref.read(recordViewProvider.notifier).set,
            ),
            Expanded(
              child: switch (view) {
                RecordView.lines => const LineBrowseView(),
                RecordView.rides => const RecordListScreen(),
                RecordView.trips => const TripListView(),
                RecordView.visits => const VisitListView(),
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// 기록 탭 첫 화면의 「+」 단추. 셸 Scaffold의 floatingActionButton으로 달아 스낵바가 뜨면 Material 기본 동작으로 비켜선다.
class RecordAddButton extends StatelessWidget {
  const RecordAddButton({super.key});

  @override
  Widget build(BuildContext context) => FloatingActionButton(
        // 스포트라이트를 끝내고 돌아오는 사이에는 옛 기록 화면과 새 기록 화면이 함께 떠 있어 기본 표식이 겹친다
        heroTag: null,
        tooltip: context.t.record.add,
        onPressed: () => context.push('/search'),
        child: const Icon(Icons.add, size: 28),
      );
}
