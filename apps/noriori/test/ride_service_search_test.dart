import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/features/record/controller/journey_controller.dart';
import 'package:noriori/features/record/controller/record_list_controller.dart';
import 'package:noriori/features/record/controller/ride_query_controller.dart';
import 'package:noriori/features/record/controller/service_session_controller.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

import 'real_pack_rig.dart';

/// 운행 계통 이름으로 기록 찾기 (DESIGN §6.1 이름 규칙). 목록의 노선 이름은 법적 노선 그대로다.
void main() {
  late RealPack rig;
  final usual = RealPack.now;
  // 기록의 뜻 → 그 묶음이나 기록의 ID
  final saved = <String, Set<RideId>>{};

  setUpAll(() async {
    if (noPack != null) return;
    rig = await RealPack.open();
    final container = rig.container();
    await container.read(deviceIdProvider.future);

    Future<Set<RideId>> journey(String from, String to, {String? date = '2026-05-02', String? pick, int leg = 0}) async {
      RealPack.now += 60000;
      final found = planJourney(rig.network, from, to,
          date: date == null ? null : DateSpan.parse(date), today: '2026-12-21', via: const [], viaChange: const []) as Journey;
      final change = (await container.read(journeyCommandsProvider).save(found,
          title: '$from-$to',
          date: date,
          alight: List.filled(found.legs.length - 1, true),
          services: [for (var i = 0; i < found.legs.length; i++) i == leg ? pick : null])).change;
      return {for (final ride in change!.after.whereType<Ride>()) ride.rideId};
    }

    // 京浜東北線 하나만 덮어 화면이 스스로 그 이름을 붙이는 두 노선 구간
    saved['자동'] = await journey('n_omiya', 'n_yokohama');
    saved['자동, 날짜 모름'] = await journey('n_omiya', 'n_yokohama', date: null);
    // 여러 계통이 겹치는 한 노선 구간
    saved['고름'] = await journey('n_shinagawa', 'n_yokohama', pick: 's_keihin_tohoku');
    saved['고르지 않음'] = await journey('n_shinagawa', 'n_yokohama');
    final service = container.read(serviceSessionProvider.notifier);
    await service.open('s_keihin_tohoku');
    final stops = container.read(serviceSessionProvider).stops;
    service
      ..tap(stops.firstWhere((stop) => stop.node == 'n_ueno'))
      ..tap(stops.firstWhere((stop) => stop.node == 'n_akabane'));
    RealPack.now += 60000;
    saved['계통으로 적음'] = {((await service.save()) as ServiceSaved).change.after.whereType<Ride>().single.rideId};
    saved['다른 곳'] = await journey('n_osaka', 'n_nara');
    container.dispose();
  });
  tearDownAll(() async {
    RealPack.now = usual;
    LocaleSettings.setLocaleSync(AppLocale.ko);
    if (noPack == null) await rig.close();
  });

  ProviderContainer containerIn(AppLocale locale) => ProviderContainer(overrides: [
        ...rig.overrides,
        packReaderProvider.overrideWithValue(PackReader(rig.session.db, languages: nameLanguages(locale))),
      ]);

  Future<RideListResult> search(ProviderContainer container, String text) async {
    container.listen(rideListResultProvider(RideScope.home), (_, _) {});
    container.read(rideQueryProvider(RideScope.home).notifier).setText(text);
    await container.pump();
    await container.read(rideServicesProvider.future);
    await container.pump();
    await container.read(rideSearchIndexProvider.future);
    await container.pump();
    return container.read(rideListResultProvider(RideScope.home)).requireValue;
  }

  const keihin = {'자동', '자동, 날짜 모름', '고름', '계통으로 적음'};

  for (final locale in AppLocale.values) {
    test('어느 언어·읽기·별칭으로 찾아도 그 계통으로 탄 기록만 나온다 (${locale.languageCode})', skip: noPack, () async {
      LocaleSettings.setLocaleSync(locale);
      final container = containerIn(locale);
      addTearDown(container.dispose);
      for (final text in ['京浜東北線', 'けいひんとうほく', '케이힌토호쿠선', '케이힌토호쿠·네기시선', 'keihin-tohoku', 'Keihin', '京浜東北・根岸線']) {
        final found = {for (final ride in (await search(container, text)).rides) ride.rideId};
        final kinds = {
          for (final MapEntry(key: kind, value: ids) in saved.entries)
            if (ids.any(found.contains)) kind,
        };
        expect(kinds, keihin, reason: text);
      }
    });
  }

  test('찾은 기록의 노선 이름은 그대로 법적 노선이다', skip: noPack, () async {
    LocaleSettings.setLocaleSync(AppLocale.ja);
    final container = containerIn(AppLocale.ja);
    addTearDown(container.dispose);
    final rides = (await search(container, '京浜東北線')).rides.where((ride) => saved['자동']!.contains(ride.rideId));
    expect({for (final ride in rides) ride.lineLabel}, {'東北本線', '東海道本線'});
    expect([for (final ride in rides) ride.serviceName], everyElement(isNull));
  });

  test('검색어가 없으면 계통을 정하지 않고, 기록을 지우면 찾기에서도 빠진다', skip: noPack, () async {
    final container = rig.container();
    addTearDown(container.dispose);
    container.listen(rideListResultProvider(RideScope.home), (_, _) {});
    await container.read(rideSummariesProvider.future);
    await container.pump();
    expect(container.exists(rideServicesProvider), isFalse);
    expect((await search(container, '京浜東北線')).rides.map((ride) => ride.rideId), contains(saved['고름']!.single));
    final id = saved['고름']!.single;
    final commands = container.read(recordCommandsProvider);
    final change = await commands.delete(id);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect((await search(container, '京浜東北線')).rides.map((ride) => ride.rideId), isNot(contains(id)));
    await commands.undo(change!);
  });
}
