import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/record_names.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/shown_name.dart' show trainTag;
import 'package:noriori/features/data/controller/deleted_controller.dart';
import 'package:noriori/features/data/controller/import_controller.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import 'real_pack_rig.dart';

// 기록에 남은 이름표는 저장할 때의 언어다. 화면은 지금 언어의 그날 이름을 기록 목록과 같은 규칙으로 보인다.

final class _Ready extends ImportController {
  _Ready(this.plan);

  final ImportPlan plan;

  @override
  ImportStep build() => ImportReady('a.csv', plan);
}

void main() {
  test('열차 이름에 종별이 다른 말로 이미 있으면 태그를 붙이지 않는다', () {
    addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
    for (final (locale, kind, name, tag) in const [
      (AppLocale.en, 'ltd_exp', 'Kyushu Odan Tokkyu', null),
      (AppLocale.en, 'ltd_exp', 'Fujisan Express', null),
      (AppLocale.en, 'ltd_exp', 'Morning Express Takamatsu', null),
      (AppLocale.en, 'ltd_exp', 'μSKY Limited Express', null),
      (AppLocale.en, 'rapid', 'Holiday-Kaisoku-Okutama', null),
      (AppLocale.en, 'ltd_exp', 'Haruka', 'Ltd. Exp.'),
      (AppLocale.en, 'rapid', 'Miyako', 'Rapid'),
      (AppLocale.ko, 'ltd_exp', '하루카', '특급'),
      (AppLocale.ja, 'rapid', 'ホリデー快速おくたま', null),
      (AppLocale.ja, 'ltd_exp', 'はるか', '特急'),
    ]) {
      LocaleSettings.setLocaleSync(locale);
      expect(trainTag(kind, name), tag, reason: '$locale $name');
    }
  });

  for (final locale in [AppLocale.ko, AppLocale.en, AppLocale.ja]) {
    test('삭제한 기록·역 방문·가져오기 중복의 이름은 기록 목록과 같다 (${locale.languageCode})', skip: noPack, () async {
      final rig = await RealPack.open();
      addTearDown(rig.close);
      final network = rig.network;
      // 이름표는 어느 언어에도 없는 글이라, 그대로 새면 바로 드러난다
      const old = '옛 이름표';
      Ride ride(String id, String lineId, {String? date, List<int> at = const [0, 1]}) {
        final route = network.routes.values.firstWhere((r) => r.lineId == lineId);
        final stops = [for (final stop in network.stops(route.id)) if (network.isShown(stop.node)) stop.node];
        return Ride(
          rideId: RideId(id),
          legs: [
            RideLeg(
              seq: 0,
              lineId: LineId(lineId),
              routeId: RouteId(route.id),
              fromNode: NodeId(stops[at.first]),
              toNode: NodeId(stops[at.last]),
              direction: null,
              lineLabel: old,
              fromLabel: old,
              toLabel: old,
            ),
          ],
          dateInput: date,
          datasetVersion: rig.session.pack.edition,
          createdAt: 1,
          updatedAt: 1,
          deviceId: 'd',
        );
      }

      Visit visit(String id, String node, {String? date}) => Visit(
            visitId: VisitId(id),
            nodeId: NodeId(node),
            nodeLabel: old,
            nodeExplicit: true,
            createdAt: 1,
            updatedAt: 1,
            deviceId: 'd',
            dateInput: date,
          );

      RideLeg leg(int seq, String lineId, String routeId, String from, String to) => RideLeg(
            seq: seq,
            lineId: LineId(lineId),
            routeId: RouteId(routeId),
            fromNode: NodeId(from),
            toNode: NodeId(to),
            lineLabel: old,
            fromLabel: old,
            toLabel: old,
          );
      Ride rideOf(String id, List<RideLeg> legs, {String? date}) => Ride(
            rideId: RideId(id),
            legs: legs,
            dateInput: date,
            datasetVersion: rig.session.pack.edition,
            createdAt: 1,
            updatedAt: 1,
            deviceId: 'd',
          );

      final split = [
        leg(0, 'l_ekimae_line', 'r_ekimae_line', 'n_kochi_ekimae', 'n_harimayabashi'),
        leg(1, 'l_sambashi_line', 'r_sambashi_line', 'n_harimayabashi', 'n_sambashi_dori_5_chome'),
      ];
      // 이름이 바뀐 노선을 옛 날짜로 탄 기록도 넣는다
      final renamed = rig.book.lineRows.keys.firstWhere((id) => network.routes.values.any((r) => r.lineId == id));
      final rides = [
        ride('r1', network.routes.values.first.lineId, date: '2024-05-01'),
        ride('r2', renamed),
        ride('r3', renamed, date: '2020-01-01'),
        // 두 노선에 걸친 한 기록. 내린 역은 끝 구간의 것이다
        rideOf('split', split, date: '2020-05-05'),
        // 그날은 다른 노선에 속한 구간. 화면 노선은 会津線이다
        rideOf('member', [leg(0, 'l_tadami_line', 'r_tadami_line', 'n_aizu_wakamatsu', 'n_aizu_bange')], date: '1960-05-05'),
      ];
      // 나눈 구간을 따로 탄 기록. 이름을 견줄 답이다
      final halves = [for (final (i, part) in split.indexed) rideOf('half$i', [leg(0, part.lineId.value, part.routeId.value, part.fromNode.value, part.toNode.value)], date: '2020-05-05')];
      final node = rides.first.legs.first.fromNode.value;
      final visits = [visit('v1', node, date: '2024-05-01'), visit('v2', node), visit('v3', 'n_not_in_this_pack')];
      await rig.session.records.apply(Change(before: const [], after: [...rides, ...halves, ...visits]));

      rig.book = await PackReader(rig.session.db, languages: nameLanguages(locale)).nameBook();
      final container = ProviderContainer(overrides: [
        ...rig.overrides,
        initialLanguageProvider.overrideWithValue(locale),
        importControllerProvider.overrideWith(() => _Ready(ImportPlan(broken: const [], rows: [
              ImportRow(
                row: const CsvRide(company: '', line: 'l', from: 'a', to: 'b', meters: 0, dateInput: null, comment: '', raw: ''),
                result: const RowMissed(MissReason.line),
                rideId: const RideId('new'),
                state: ImportState.fresh,
                duplicates: [ExistingRide.of(rides.first, network)!],
              ),
            ]))),
      ]);
      addTearDown(container.dispose);
      container.listen(rideSummariesProvider, (_, _) {});
      container.listen(visitsProvider, (_, _) {});
      container.listen(deletedNamesProvider, (_, _) {});
      container.listen(duplicateNamesProvider, (_, _) {});
      final list = {for (final row in await container.read(rideSummariesProvider.future)) row.rideId.value: row};

      ({List<String> lines, String from, String to}) of(String id) =>
          (
            lines: id == 'split' ? [for (final half in halves) list[half.id]!.lineLabel] : [list[id]!.lineLabel],
            from: list[id]!.fromLabel,
            to: list[id]!.toLabel,
          );
      void same(RecordName? name, String id) {
        expect(name?.lines, of(id).lines);
        expect((name?.from, name?.to), (of(id).from, of(id).to));
        expect([...name!.lines, name.from, name.to], everyElement(isNot(old)));
      }

      expect(of('split').lines.toSet(), hasLength(2));
      expect(of('split').to, list['half1']!.toLabel);
      expect(of('split').to, isNot(list['half0']!.toLabel));
      expect((list['member']!.lineId, list['member']!.shownLineId), ('l_tadami_line', 'l_aizu_line'));
      same((await container.read(duplicateNamesProvider.future))['r1'], 'r1');
      // 역 방문: 그날의 역 이름. 판에 없는 역만 저장된 이름표다
      final shown = {for (final row in await container.read(visitsProvider.future)) row.visitId.value: row.label};
      expect(shown['v1'], of('r1').from);
      expect(shown['v2'], isNot(old));
      expect(shown['v3'], old);

      await container.read(deletedCommandsProvider).deleteAll(rides);
      final trash = await rig.session.records.deletedRides();
      expect(trash, hasLength(rides.length));
      final names = await container.read(recordNamesProvider)([...trash, ...visits]);
      for (final (i, ride) in trash.indexed) {
        same(names[i], ride.id);
      }
      expect([for (final name in names.skip(rides.length)) name.from], [shown['v1'], shown['v2'], old]);
      container.invalidate(deletedRecordsProvider);
      final deleted = await container.read(deletedNamesProvider.future);
      for (final ride in trash) {
        same(deleted[ride.id], ride.id);
      }
      // 앞 구간의 그날 노선이 둘이어도 뒤 구간은 제 노선이다. 판에 없는 내린 역은 끝 구간의 저장된 이름표다
      final (from, to) = (network.routes['r_yamada_line']!.fromNode, network.routes['r_yamada_line']!.toNode);
      final crossed = rideOf('crossed', [leg(0, 'l_yamada_line', 'r_yamada_line', from, to), split.last], date: '2026-10-01');
      final away = rideOf('away', [
        split.first,
        const RideLeg(
          seq: 1,
          lineId: LineId('l_sambashi_line'),
          routeId: RouteId('r_sambashi_line'),
          fromNode: NodeId('n_harimayabashi'),
          toNode: NodeId('n_not_in_this_pack'),
          lineLabel: old,
          fromLabel: old,
          toLabel: '끝 이름표',
        ),
      ], date: '2020-05-05');
      final [crossing, going] = await container.read(recordNamesProvider)([crossed, away]);
      expect(RideInterpreter(network).ride(crossed).legs, hasLength(3));
      expect(crossing.lines.last, list['half1']!.lineLabel);
      expect(going.to, '끝 이름표');
      // 저장된 이름표는 그대로다
      expect([for (final ride in trash) for (final leg in ride.legs) leg.lineLabel], everyElement(old));
    });
  }
}
