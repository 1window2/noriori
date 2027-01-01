import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/location.dart';
import '../../../app/session_providers.dart';
import '../../../app/spotlight_provider.dart';
import '../../../app/shown_name.dart';
import '../../../app/widgets/line_strip_bar.dart';
import '../../../app/widgets/load_error.dart';
import '../../../app/widgets/long_word.dart';
import '../../../app/widgets/nav_tile.dart' show pageGutter;
import '../../../app/widgets/pills.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';
import '../controller/remaining_controller.dart';
import '../../../app/log.dart';
import '../../../app/widgets/app_bar_title.dart';

enum _View { shortest, near, operators }

/// 노선 머리 아래 구간 줄의 들여쓰기.
const double _sectionIndent = 40;

/// 남은 구간. 안 탄 곳을 이어 붙여 보여 주고 누르면 지도에서 그 노선을 본다.
class RemainingScreen extends ConsumerStatefulWidget {
  const RemainingScreen({super.key});

  @override
  ConsumerState<RemainingScreen> createState() => _RemainingScreenState();
}

class _RemainingScreenState extends ConsumerState<RemainingScreen> {
  _View _view = _View.shortest;
  (double, double)? _here;
  LocationResult? _failed;
  bool _locating = false;

  /// 설정을 열러 갔다. 돌아오면 한 번 다시 찾는다.
  bool _away = false;
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onResume: () {
      if (!_away) return;
      _away = false;
      if (_view == _View.near && _failed != null) _near();
    });
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  /// 위치 권한은 `가까운 곳`을 처음 누를 때만 묻는다. 보고 있는 `가까운 곳`을 또 누르면 위치를 다시 찾는다(멀리 옮긴 뒤).
  Future<void> _near() async {
    if (_view == _View.near && !_locating) _here = null;
    setState(() {
      _view = _View.near;
      _failed = null;
    });
    // 찾는 동안 또 누르면 앞의 것을 기다린다
    if (_here != null || _locating) return;
    setState(() => _locating = true);
    // 권한과 위치 서비스는 [LocationSource.current]가 가려 준다. 그 밖의 실패는 위치를 찾지 못한 것이다
    LocationResult result = const LocationUnavailable();
    try {
      result = await ref.read(locationProvider).current();
    } on Object catch (error) {
      logFailure('위치 실패', error);
    }
    if (!mounted) return;
    setState(() {
      if (result case LocationOk(:final lat, :final lon)) {
        _here = (lat, lon);
      } else {
        _failed = result;
      }
      _locating = false;
    });
  }

  /// 위치를 못 얻은 까닭과, 고칠 수 있으면 그 설정으로 가는 단추.
  Widget _locationFailed(LocationResult? failed) {
    final t = context.t.remaining;
    final location = ref.read(locationProvider);
    final (message, action, open) = switch (failed) {
      LocationDeniedForever() => (t.nearDenied, t.openSettings, location.openAppSettings),
      LocationServiceOff() => (t.nearOff, t.openLocation, location.openLocationSettings),
      LocationDenied() => (t.nearDenied, null, null),
      _ => (t.nearFailed, null, null),
    };
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        spacing: 12,
        children: [
          NoticeText(message, textAlign: TextAlign.center),
          if (action != null && open != null)
            OutlinedButton(
              onPressed: () async {
                // 설정을 연 뒤에야 답이 오므로 돌아오는 일이 답보다 먼저일 수 있다. 미리 켜 두고 열지 못했으면 끈다
                _away = true;
                var opened = false;
                try {
                  opened = await open();
                } on Object catch (error) {
                  logFailure('위치 설정 열기 실패', error);
                }
                if (!opened) _away = false;
              },
              child: Text(action),
            ),
          OutlinedButton(key: const ValueKey('near-retry'), onPressed: _near, child: Text(context.t.start.retry)),
        ],
      ),
    );
  }

  /// 0건에서 「남은 구간 없음」은 다 탔다는 말로 읽힌다. 정말 다 탔을 때만 쓴다
  String _emptyText(RemainingEmpty empty) {
    final t = context.t.remaining;
    return switch (empty) {
      RemainingEmpty.noneRidden => t.noneRidden,
      RemainingEmpty.allDone => t.empty,
      RemainingEmpty.noneStarted => t.noneStarted,
    };
  }

  void _showOnMap(String lineId) {
    exitSpotlight(ref);
    ref.read(soloLineIdProvider.notifier).set(lineId);
    context.go('/map');
  }

  Widget _tile(Map<String, String> names, RemainingSection section, {String? trailing}) {
    final book = ref.watch(nameBookProvider);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: pageGutter),
      title: LongWordText(nameIn(book.lines, section.lineId)),
      subtitle: LongWordText('${nameIn(names, section.from)} – ${nameIn(names, section.to)}'),
      trailing: Text(_withState(section, trailing ?? '${kmLabel(section.meters)} km')),
      onTap: () => _showOnMap(section.lineId),
    );
  }

  /// 노선 머리 아래의 구간 한 줄. 노선 이름은 머리에 있으므로 구간만 쓴다.
  Widget _sectionTile(Map<String, String> names, RemainingSection section) => ListTile(
        contentPadding: const EdgeInsetsDirectional.only(start: _sectionIndent, end: pageGutter),
        dense: true,
        title: LongWordText('${nameIn(names, section.from)} – ${nameIn(names, section.to)}'),
        trailing: Text(_withState(section, '${kmLabel(section.meters)} km')),
        onTap: () => _showOnMap(section.lineId),
      );

  /// 운휴 중인 구간은 지금 가도 탈 수 없다. 거리 앞에 그렇다고 적는다.
  String _withState(RemainingSection section, String text) =>
      section.suspended ? '${context.t.session.state.suspended} · $text' : text;

  List<Widget> _rows(RemainingData data) {
    final t = context.t.remaining;
    final text = Theme.of(context).textTheme;
    Widget center(String message) => Padding(
          padding: const EdgeInsets.all(32),
          child: Center(child: NoticeText(message, textAlign: TextAlign.center)),
        );
    switch (_view) {
      case _View.shortest:
        final rows = data.byShortest;
        if (rows.isEmpty) return [center(_emptyText(data.empty))];
        // 노선 머리(이름·남은 km·위치 띠) 아래에 그 노선의 구간을 들여 둔다. 정렬 기준(노선 전체의 남은 km)이 보인다
        final book = ref.watch(nameBookProvider);
        return [
          for (final (line, sections) in rows) ...[
            _LineHead(
              name: nameIn(book.lines, line.lineId),
              line: line,
              strip: data.strips[line.lineId],
              onTap: () => _showOnMap(line.lineId),
            ),
            for (final section in sections) _sectionTile(data.names, section),
          ],
        ];
      case _View.near:
        const loading = [Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))];
        if (_locating) return loading;
        final here = _here;
        if (here == null) return [_locationFailed(_failed)];
        // 모든 노선의 남은 구간과 역 좌표는 위치를 얻은 뒤에만 읽는다
        final NearbyData nearby;
        switch (ref.watch(remainingNearbyProvider)) {
          case AsyncValue(hasValue: true, value: final value?):
            nearby = value;
          case AsyncValue(hasError: true, :final error):
            return [LoadError(error, onRetry: () => ref.invalidate(remainingNearbyProvider))];
          default:
            return loading;
        }
        final rows = nearbySections(nearby.all, positions: nearby.positions, lat: here.$1, lon: here.$2);
        if (rows.isEmpty) return [center(t.nearNone(km: nearbyKm.round()))];
        return [
          for (final (section, km) in rows)
            _tile(nearby.names, section, trailing: t.nearAway(km: km.toStringAsFixed(km < 10 ? 1 : 0))),
        ];
      case _View.operators:
        if (data.groups.isEmpty) return [center(_emptyText(data.empty))];
        final book = ref.watch(nameBookProvider);
        return [
          for (final (operator, sections) in data.groups) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(pageGutter, 16, pageGutter, 4),
              child: Text(nameIn(book.operators, operator), style: text.titleSmall),
            ),
            for (final section in sections) _tile(data.names, section),
          ],
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t.remaining;
    return Scaffold(
      appBar: AppBar(title: AppBarTitle(t.title)),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FilterPillRow(
            pills: [
              FilterPill(
                label: t.shortest,
                selected: _view == _View.shortest,
                onTap: () => setState(() => _view = _View.shortest),
              ),
              FilterPill(label: t.near, selected: _view == _View.near, onTap: _near),
              FilterPill(
                label: t.operators,
                selected: _view == _View.operators,
                onTap: () => setState(() => _view = _View.operators),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Expanded(
            child: switch (ref.watch(remainingProvider)) {
              AsyncValue(hasValue: true, value: final data?) => ListView(children: _rows(data)),
              AsyncValue(hasError: true, :final error) => LoadError(error, onRetry: () {
                  // 탄 단위를 읽다 실패했으면 그것부터 다시 읽는다
                  ref.invalidate(unitHitsProvider);
                  ref.invalidate(remainingProvider);
                }),
              _ => const Center(child: CircularProgressIndicator()),
            },
          ),
        ],
      ),
    );
  }
}

/// 곧 완주의 노선 머리. 통계 홈의 곧 완주 줄과 같은 꼴이다: 이름, 노선 전체의 남은 km, 위치 띠.
class _LineHead extends StatelessWidget {
  const _LineHead({required this.name, required this.line, required this.strip, required this.onTap});

  final String name;
  final BrowseLine line;
  final LineStrip? strip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(pageGutter, 14, pageGutter, 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 3,
          children: [
            Row(
              spacing: 8,
              children: [
                Expanded(
                  child: LongWordText(name, style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w500)),
                ),
                Text(context.t.stats.left(km: kmLabel(line.score.remainingMeters)), style: text.labelMedium),
              ],
            ),
            if (strip case final strip?) LineStripBar(strip: strip),
          ],
        ),
      ),
    );
  }
}
