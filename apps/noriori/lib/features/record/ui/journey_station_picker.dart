import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart';

import '../../../app/session_providers.dart';
import '../../../app/shown_name.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/load_error.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';
import '../controller/line_search_controller.dart';

/// 한 번에 기록의 역 고르기 (DESIGN §6.1). 역 묶음(같은 역)당 한 줄이고, 부제는 판정일에 그 역에 서는 노선을
/// 노선 표 차례로 「 · 」로 잇는다(두 줄을 넘으면 「외 n」). 서는 노선이 없고 운휴만 있으면 그 노선과 「운휴」·「휴무」,
/// 둘 다 없으면 흐리게 목록 아래로 내리고 「그날 정차 없음」을 붙인다. 흐린 줄도 고를 수 있다(길찾기가 까닭을 안내).
///
/// 판정일은 하루·범위 날짜면 그 날, 날짜 모름이면 오늘, 기준일 이전 원문이면 기준일이다.
class JourneyStationPicker extends ConsumerStatefulWidget {
  const JourneyStationPicker({super.key, required this.date});

  /// 한 번에 기록 화면의 탑승일 원문. null이면 날짜 모름이다.
  final String? date;

  @override
  ConsumerState<JourneyStationPicker> createState() => _PickerState();
}

class _PickerState extends ConsumerState<JourneyStationPicker> {
  String _text = '';

  @override
  Widget build(BuildContext context) {
    final t = context.t.journey;
    final tokens = context.tokens;
    final value = _text.trim();
    final found = value.isEmpty ? null : ref.watch(stationSearchProvider(value));
    final rows = found?.value ?? const <SearchRow>[];
    final network = ref.watch(networkProvider);
    final raw = widget.date;
    final dated = raw == null ? null : network.rideDate(DateSpan.parse(raw));
    final day = dated ?? DateSpan.parse(raw == null ? ref.watch(todayProvider) : network.floorDate);
    final book = ref.watch(nameBookOnProvider(dated?.hi));
    final session = context.t.session.state;
    final idle = dated == null ? t.stationIdleNow : (dated.isDay ? t.stationIdleDay : t.stationIdlePeriod);
    // 같은 역이 회사·승강장마다 따로 있어도 한 줄이다. 이름만 같은 다른 역은 노선으로 구분한다
    final seen = <String>{};
    final standing = <({String node, String name, List<String> lines, String? tail, bool dim})>[];
    final idleRows = <({String node, String name, List<String> lines, String? tail, bool dim})>[];
    for (final row in rows) {
      final node = row.fromNode;
      if (node == null || !seen.add(network.groupOf(node))) continue;
      final lines = stationLinesOn(network, node, day);
      String name(StationLine line) => nameIn(book.lines, line.lineId);
      final stops = [for (final line in lines) if (line.kind == StationLineKind.stops) name(line)];
      final suspended = [for (final line in lines) if (line.kind == StationLineKind.suspended) line];
      if (stops.isNotEmpty) {
        standing.add((node: node, name: row.title, lines: stops, tail: null, dim: false));
      } else if (suspended.isNotEmpty) {
        final off = suspended.every((line) => line.offSeason);
        standing.add((
          node: node,
          name: row.title,
          lines: [for (final line in suspended) name(line)],
          tail: off ? session.offSeason : session.suspended,
          dim: false,
        ));
      } else {
        idleRows.add((node: node, name: row.title, lines: [for (final line in lines) name(line)], tail: idle, dim: true));
      }
    }
    final stations = [...standing, ...idleRows];
    // Dialog.fullscreen은 키보드 높이만큼 안쪽으로 줄어 iOS 키보드의 둥근 모서리 뒤로 어두운 막이 비친다. Scaffold만 두면 바탕이 끝까지 깔린다
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          autofocus: true,
          autocorrect: false,
          // enableSuggestions: false는 안드로이드에서 visiblePassword 입력이 되어 Gboard가 한국어·일본어를 끈다
          decoration: InputDecoration(hintText: t.stationHint, border: InputBorder.none),
          onChanged: (value) => setState(() => _text = value),
        ),
      ),
      body: switch (found) {
        AsyncValue(hasValue: false, hasError: true, :final error) => LoadError(error, onRetry: () => ref.invalidate(stationSearchProvider(value))),
        AsyncValue(hasValue: true) when stations.isEmpty => Center(
            child: SingleChildScrollView(padding: const EdgeInsets.all(24), child: Text(context.t.search.none, textAlign: TextAlign.center)),
          ),
        _ => ListView.builder(
            itemCount: stations.length,
            itemBuilder: (context, index) {
              final station = stations[index];
              final color = station.dim ? tokens.textClosed : null;
              return ListTile(
                title: Text(station.name, style: TextStyle(color: station.dim ? tokens.textMuted : null)),
                subtitle: LineNamesText(
                  names: station.lines,
                  tail: station.tail,
                  more: (n) => t.linesMore(n: n),
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: color ?? tokens.textMuted),
                ),
                onTap: () => Navigator.pop(context, (node: station.node, name: station.name)),
              );
            },
          ),
      },
    );
  }
}

/// 노선 이름들을 「 · 」로 잇고 [maxLines]줄을 넘으면 뒤를 「외 n」으로 줄인다. [tail]은 줄이지 않고 끝에 붙인다.
@visibleForTesting
class LineNamesText extends StatelessWidget {
  const LineNamesText({super.key, required this.names, required this.more, this.tail, this.style, this.maxLines = 2});

  final List<String> names;
  final String? tail;
  final String Function(int n) more;
  final TextStyle? style;
  final int maxLines;

  static const separator = ' · ';

  /// [count]개를 보이고 나머지를 줄인 글.
  String _text(int count) => [
        ...names.take(count),
        if (count < names.length) more(names.length - count),
        ?tail,
      ].join(separator);

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, constraints) {
        final scaler = MediaQuery.textScalerOf(context);
        final direction = Directionality.of(context);
        bool fits(String text) {
          final painter = TextPainter(
            text: TextSpan(text: text, style: drawnStyle(context, style ?? DefaultTextStyle.of(context).style)),
            textDirection: direction,
            textScaler: scaler,
            // 글자 언어를 넣어야 화면과 같은 글꼴로 잰다
            locale: Localizations.maybeLocaleOf(context),
            maxLines: maxLines,
          )..layout(maxWidth: constraints.maxWidth);
          final over = painter.didExceedMaxLines;
          painter.dispose();
          return !over;
        }

        var count = names.length;
        // 다 들어가지 않으면 「외 n」을 붙이고 들어갈 때까지 줄인다. 하나도 못 넣으면 하나에 말줄임이다
        while (count > 1 && !fits(namesOf(context, _text(count)))) {
          count--;
        }
        return NamesText(_text(count), style: style, maxLines: maxLines, overflow: TextOverflow.ellipsis);
      });
}
