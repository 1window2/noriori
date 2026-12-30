import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/session_providers.dart';
import '../../../app/spotlight_provider.dart';
import '../../../app/widgets/app_bar_title.dart';
import '../../../i18n/strings.g.dart';
import 'session_date.dart';
import 'spotlight_button.dart';

// 열차·운행 계통 입력이 함께 쓰는 지도 스포트라이트 드나들기 (DESIGN §7.2 「지도 스포트라이트」): 떠날 때 상태를 뜨고, 돌아오면 되돌리고, 머리글에 지도 단추를 둔다.

/// 머리글에 지도 단추·이름·날짜 칩을 놓는 자리.
typedef SessionBarRoom = ({bool mapFits, double titleRoom, bool chipFits});

/// 스포트라이트로 떠났다 돌아오는 기록 화면. [L]은 떠날 때 뜨는 화면의 상태다.
mixin SpotlightSession<W extends ConsumerStatefulWidget, L extends Object> on ConsumerState<W> {
  /// 상태를 떠 두는 이름. 지도로 가지 않는 화면(기록 수정)이면 null이다.
  String? get spotlightKey;

  /// 지금 상태를 뜬다. 아직 다 열지 않았으면 null이고, 돌아오면 처음부터 연다.
  L? leave();

  /// 지도에서 돌아왔으면 떠날 때의 상태다. 있으면 새로 열지 않는다.
  L? left;
  VoidCallback? _release;

  /// 스포트라이트 위에 열렸다. 지도 단추를 두지 않는다: 누르면 고르던 것을 잃은 채 스포트라이트와 기록을 끝없이 오가고, 뒤로 한 번이면 보던 지도다.
  late final bool _overSpotlight;

  @override
  void initState() {
    super.initState();
    _overSpotlight = ref.read(spotlightProvider) != null;
    if (spotlightKey case final key?) {
      final back = ref.read(spotlightReturnProvider);
      left = back.take<L>(key);
      _release = back.keep(key, leave);
    }
  }

  @override
  void dispose() {
    _release?.call();
    super.dispose();
  }

  /// 이 화면의 대상을 지도에 비춘다. 기준역은 고른 출발역이 아니라 이 화면을 연 역([anchor])이다.
  void showOnMap(SpotlightRef target, {required String? dateInput, required String? anchor}) => openSpotlight(
        context,
        ref,
        MapSpotlightTarget(
          ref: target,
          day: dateInput == null ? null : ref.read(networkProvider).rideDate(DateSpan.parse(dateInput)),
          anchorNodeId: anchor,
          recordable: false,
        ),
      );

  /// 머리글의 지도 단추. 두지 않는 화면이면 null이다. [station]은 이 화면을 연 역의 이름이고, 아직 여는 중이면 [onPressed]가 null이다.
  Widget? mapButton({required Key key, required String? station, required VoidCallback? onPressed}) => spotlightKey == null || _overSpotlight
      ? null
      : SpotlightButton(key: key, label: station == null ? null : context.t.spotlight.mapFrom(station: station), onPressed: onPressed);

  /// 날짜 칩([dateChip])까지 두고 이름이 몇 글자 남을 때만 지도 단추를 머리글에 둔다. 좁으면 목록 위 줄의 오른쪽 끝이다.
  SessionBarRoom barRoom({required bool map, required String dateChip}) {
    final wide = appBarTitleWidth(context, extra: NavigationToolbar.kMiddleSpacing * 2 + 8);
    final chip = SessionDateChip.widthOf(context, dateChip);
    final mapFits = map && SpotlightButton.fits(context, wide - chip);
    final titleRoom = wide - (mapFits ? SpotlightButton.side : 0);
    return (mapFits: mapFits, titleRoom: titleRoom, chipFits: titleRoom - chip >= SessionDateChip.minTitle(context));
  }
}
