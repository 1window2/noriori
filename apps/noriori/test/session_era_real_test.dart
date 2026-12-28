import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/features/record/controller/record_session_controller.dart';
import 'package:noriori/features/record/ui/session_save_bar.dart' show relocationSpan;
import 'package:noriori_core/noriori_core.dart';

import 'real_pack_rig.dart';

/// 실제 판의 노선 화면에서 고른 구간의 미리 보기와 저장한 기록의 판정이 같은가.
void main() {
  late RealPack rig;
  late ProviderContainer container;

  Future<RecordSessionController> open(String line, {required bool dated}) async {
    container = rig.container();
    addTearDown(container.dispose);
    container.listen(recordSessionProvider, (_, _) {});
    final session = container.read(recordSessionProvider.notifier);
    await session.open(lineId: line, dateUnknown: !dated);
    return session;
  }

  RecordSessionState state() => container.read(recordSessionProvider);

  /// 고를 수 있는 모든 줄. 접힌 줄의 역도 든다.
  List<SelectorRow> rows() => [
        for (final row in [...state().visible, for (final line in state().lines) if (line is FoldLine) ...line.fold.rows.rows])
          if (row.selectable) row,
      ];

  void pick(RecordSessionController session, String from, String to) {
    session.clearPicks();
    final open = rows();
    session.tap(open.firstWhere((row) => row.node == from));
    session.tap(open.firstWhere((row) => row.node == to));
  }

  group('실제 판', skip: noPack, () {
    setUpAll(() async => rig = await RealPack.open());
    tearDownAll(() => rig.close());

    test('이어 그린 옛 자리 줄에서 선로가 둘이던 칸을 고르면 시기를 묻고, 답을 기록에 남긴다', () async {
      final session = await open('l_matsudo_line', dated: false);
      pick(session, 'n_maebara', 'n_shin_tsudanuma_old');
      // 묻기 전에는 어느 선로인지 몰라 완주율을 보이지 않는다
      expect(state().ridePreview, isNull);
      final asked = await session.draft();
      expect(asked, isA<DraftAskRelocation>());
      final options = (asked as DraftAskRelocation).options;
      expect([for (final option in options) relocationSpan(options, option)], ['~1953.11.1', '1961.8.23~1968.5.14']);
      for (final (option, meters) in [(options.first, 1200), (options.last, 1100)]) {
        final ready = await session.draft(asOf: option.asOf) as DraftReady;
        expect(ready.meters, meters);
        expect(ready.legs.single.resolveAsOf, option.asOf);
        expect(ready.expected!.newMeters, meters);
        final read = RideInterpreter(rig.network).expansions(Ride.draft(legs: ready.legs, dateInput: null));
        expect((read.single.status, read.single.meters), (ResolveStatus.ok, meters));
      }
      final unknown = await session.draft(resolveUnknown: true) as DraftReady;
      expect(unknown.legs.single.resolveUnknown, isTrue);
    });

    test('小湊鉄道: 운휴가 끝난 2026-11-21부터 高滝까지 고르고 기록한다. 그 너머는 그대로 운휴다', () async {
      final session = await open('l_kominato_railway_line', dated: true);
      const start = 'n_goi_kominato';
      for (final (day, last, meters, closed) in const [
        ('2026-09-20', 'n_kazusa_nakano_kominato', 39100, <String>[]),
        ('2026-09-21', 'n_kazusa_ushiku', 16400, ['n_kazusa_kawama', 'n_takataki', 'n_satomi', 'n_kazusa_nakano_kominato']),
        ('2026-11-20', 'n_kazusa_ushiku', 16400, ['n_kazusa_kawama', 'n_takataki', 'n_satomi', 'n_kazusa_nakano_kominato']),
        ('2026-11-21', 'n_takataki', 23800, ['n_satomi', 'n_kazusa_nakano_kominato']),
      ]) {
        session.clearPicks();
        expect(await session.setDate(day), isFalse, reason: day);
        final open = {for (final row in rows()) row.node};
        expect(open.intersection(closed.toSet()), isEmpty, reason: day);
        expect({for (final row in state().visible) if (row.state == StopState.suspended) row.node}, containsAll(closed), reason: day);
        pick(session, start, last);
        final ready = await session.draft() as DraftReady;
        expect((ready.dateInput, ready.meters, ready.legs.single.toNode.value), (day, meters, last));
        final read = RideInterpreter(rig.network).expansions(Ride.draft(legs: ready.legs, dateInput: day)).single;
        expect((read.status, read.meters), (ResolveStatus.ok, meters), reason: day);
      }
    });

    test('날짜 모름에서 지나지 않는 옛 역이 사이에 끼어도 고른 구간이 끊기지 않고 칠해진다', () async {
      final session = await open('l_ikawa_line', dated: false);
      pick(session, 'n_okuizumi', 'n_okuoikojo');
      int seq(String node) => state().visible.firstWhere((row) => row.node == node).seq;
      for (var at = seq('n_okuizumi'); at < seq('n_okuoikojo'); at++) {
        expect(state().coversBelow(at), isTrue, reason: '$at');
      }
      expect(state().coversBelow(seq('n_okuoikojo')), isFalse);
      // 옛 역은 지나지 않았다
      expect(state().isPicked(seq('n_okashima')), isFalse);
    });

    test('접힌 옛 선로로 고른 구간은 곁의 새 선로를 칠하지 않는다', () async {
      final session = await open('l_fukuchiyama_line', dated: false);
      pick(session, 'n_namaze', 'n_takedao_fukuchiyama');
      int seq(String node) => state().visible.firstWhere((row) => row.node == node).seq;
      expect(state().coversBelow(seq('n_namaze')), isFalse);
      expect(state().coversBelow(seq('n_nishinomiyanajio')), isFalse);
    });

    test('본선 계통만 폐지되고 나머지가 다니는 노선은 오늘 날짜로 연다', () async {
      final changed = <String>[];
      for (final line in {for (final route in rig.network.routes.values) route.lineId}) {
        bool runs(String route) => SelectorBuilder(rig.network).build(route, DateSpan.parse('2026-12-21')).any((row) => row.selectable);
        final routes = rig.network.routesOfLine(line);
        if (runs(rig.network.mainRouteOf(line)) || !routes.any(runs)) continue;
        changed.add(line);
        await open(line, dated: true);
        expect(state().dateInput, '2026-12-21', reason: line);
        // 오늘 화면의 줄기는 다니는 계통이라 바로 고를 수 있다
        expect(rows(), isNotEmpty, reason: line);
      }
      expect(changed, contains('l_chikuhi_line'));
      // 폐지된 계통을 골라 열면 날짜 모름이다. 노선 상세에서 폐지된 본선 계통을 보다 여는 것도 같다
      for (final route in ['r_chikuhi_line_nijinomatsubara_yamamoto', rig.network.mainRouteOf('l_chikuhi_line')]) {
        await container.read(recordSessionProvider.notifier).open(lineId: 'l_chikuhi_line', routeId: route);
        expect(state().dateInput, isNull, reason: route);
        expect(state().visible.where((row) => row.selectable).length, greaterThan(1), reason: route);
      }
    });

    test('숨은 역을 지나는 줄 사이는 사이의 칸을 다 타야 탄 것이다', () {
      final network = rig.network;
      const route = 'r_nambu_line';
      final all = SelectorBuilder(network).build(route, null);
      final stops = network.stops(route);
      final shown = [all.first, all[2]];
      final inside = [
        for (final span in network.hopSpans(route))
          if (stops[span.lo].seq >= shown.first.seq && stops[span.hi].seq <= shown.last.seq) span,
      ];
      expect(inside.length, greaterThan(1));
      final ridden = {for (final span in inside) for (final edge in span.edges) network.edges[edge]!.n};
      expect(riddenGaps(network, route, shown, const {}, ridden).first, isTrue);
      expect(riddenGaps(network, route, shown, const {}, ridden.difference({for (final edge in inside.last.edges) network.edges[edge]!.n})).first, isFalse);
    });

    test('이어 그린 줄마다 탄 칸을 원래 계통의 칸에서 찾는다', () async {
      // 노선마다 이은 줄의 한 칸만 탔을 때 그 칸만 칠해진다. 거꾸로 이은 계통과 두 계통이 만나는 칸도 같다
      var gaps = 0, joints = 0, flipped = 0;
      final bad = <String>[];
      for (final line in {for (final route in rig.network.routes.values) route.lineId}) {
        if (rig.network.routesOfLine(line).length < 2) continue;
        await open(line, dated: false);
        final shown = state().visible;
        final origin = state().origin;
        if ({for (final row in shown) origin[row.seq]?.routeId}.length < 2) continue;
        for (var at = 0; at + 1 < shown.length; at++) {
          final a = origin[shown[at].seq]!, b = origin[shown[at + 1].seq]!;
          final edges = {
            for (final route in {a.routeId, b.routeId}) ...rig.network.edgesBetween(route, shown[at].node, shown[at + 1].node),
          };
          if (edges.isEmpty) continue;
          gaps++;
          if (a.routeId != b.routeId) joints++;
          if (a.routeId == b.routeId && a.seq > b.seq) flipped++;
          final painted = riddenGaps(rig.network, state().mainRoute!, shown, origin, {for (final edge in edges) rig.network.edges[edge]!.n});
          if (!painted[at]) bad.add('$line ${shown[at].node}–${shown[at + 1].node}: 탄 칸이 안 칠해짐');
          final extra = [for (final (i, on) in painted.indexed) if (on && i != at) i];
          // 같은 두 역 사이를 두 번 지나는 순환만 두 칸이다
          for (final i in extra) {
            if ({shown[i].node, shown[i + 1].node}.containsAll({shown[at].node, shown[at + 1].node})) continue;
            bad.add('$line ${shown[at].node}–${shown[at + 1].node}: ${shown[i].node}–${shown[i + 1].node}도 칠해짐');
          }
        }
      }
      printOnFailure(bad.take(40).join('\n'));
      expect(bad, isEmpty);
      expect((gaps > 100, joints > 10, flipped > 0), (true, true, true), reason: '$gaps $joints $flipped');
    }, timeout: const Timeout(Duration(minutes: 5)));

    test('접힌 선형의 역을 고르면 붙는 역부터 그 역까지의 칸만 고른 구간이다', () async {
      final bad = <String, List<String>>{};
      var folds = 0, back = 0;
      for (final line in {for (final route in rig.network.routes.values) route.lineId}) {
        if (rig.network.routesOfLine(line).length < 2) continue;
        final session = await open(line, dated: false);
        for (final fold in state().lines.whereType<FoldLine>()) {
          final f = fold.fold;
          final frame = f.frame!.rows;
          final anchorAt = frame.indexWhere((row) => row.seq == f.anchor);
          final far = (f.up ? f.rows.rows : f.rows.rows.reversed).where((row) => row.selectable).firstOrNull;
          if (far == null || !fold.at.selectable) continue;
          List<bool> covered(StitchFold of) => [for (var gap = 0; gap + 1 < of.frame!.rows.length; gap++) state().coversFold(of, gap)];
          void check(SelectorRow a, SelectorRow b, bool Function(int gap) want) {
            session.clearPicks();
            session.tap(a);
            session.tap(b);
            if (state().to == null) return;
            if (covered(f).indexed.any((e) => e.$2 != want(e.$1))) (bad[line] ??= []).add('${a.node}–${b.node}: ${covered(f)}');
          }

          folds++;
          final farAt = frame.indexWhere((row) => row.seq == far.seq);
          check(fold.at, far, (gap) => gap >= (f.up ? farAt : anchorAt) && gap < (f.up ? anchorAt : farAt));
          final home = f.rejoin == null ? null : frame.firstWhere((row) => row.seq == f.rejoin);
          if (home == null || !home.selectable) continue;
          back++;
          final homeAt = frame.indexOf(home);
          check(far, home, (gap) => gap >= farAt && gap < homeAt);
        }
      }
      printOnFailure('$bad');
      // 두 역이 새 선형에도 있으면 날짜 모름은 가장 최신 선로로 세고(室蘭本線), 순환은 가까운 쪽으로 돈다(金沢市内線). 접힌 선형을 지나지 않으니 칠하지 않는다
      expect(bad.keys.toSet(), {'l_muroran_main_line', 'l_kanazawashinai_line'});
      expect((folds > 50, back > 20), (true, true), reason: '$folds $back');
    }, timeout: const Timeout(Duration(minutes: 5)));

    test('모든 노선에서 저장할 구간을 다시 읽으면 미리 보기와 같은 칸이고 확인 필요가 되지 않는다', () async {
      final bad = <String>[];
      var tried = 0, asked = 0;
      for (final line in {for (final route in rig.network.routes.values) route.lineId}) {
        if (rig.network.routesOfLine(line).length < 2) continue;
        for (final dated in [false, true]) {
          final session = await open(line, dated: dated);
          // 이어 그린 계통마다 양 끝 역
          final ends = <String, List<String>>{};
          for (final row in rows()) {
            (ends[state().origin[row.seq]?.routeId ?? ''] ??= []).add(row.node);
          }
          final nodes = {for (final list in ends.values) ...[list.first, list.last]}.toList();
          for (final a in nodes) {
            for (final b in nodes) {
              if (a == b) continue;
              pick(session, a, b);
              if (state().to == null) continue;
              tried++;
              var draft = await session.draft();
              if (draft case DraftAskRelocation(:final options)) {
                asked++;
                draft = await session.draft(asOf: options.first.asOf);
              }
              if (draft is DraftAskDirection) draft = await session.draft(direction: seqUp);
              // 끊긴 노선의 두 끝은 오늘 탈 수 없다
              if (dated && draft is DraftUnridable) continue;
              if (draft is! DraftReady) {
                bad.add('$line $a→$b $dated: ${draft is DraftFailed ? draft.reason : draft.runtimeType}');
                continue;
              }
              final read = RideInterpreter(rig.network).expansions(Ride.draft(legs: draft.legs, dateInput: draft.dateInput));
              if (read.any((part) => part.status != ResolveStatus.ok)) bad.add('$line $a→$b $dated: ${[for (final part in read) part.reason]}');
              final shown = state().preview!;
              if (shown.saved && read.expand((part) => part.edges).join(' ') != shown.edges.join(' ')) bad.add('$line $a→$b $dated: 다른 칸');
            }
          }
        }
      }
      printOnFailure(bad.take(60).join('\n'));
      expect(bad, isEmpty);
      expect(tried, greaterThan(1000));
      expect(asked, greaterThan(0));
    }, timeout: const Timeout(Duration(minutes: 5)));
  });
}
