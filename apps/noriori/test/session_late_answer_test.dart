import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_store/noriori_store.dart' show SettingStore, plannedAckSetting;

import 'real_pack_rig.dart';

// 늦게 온 읽기 답이 그사이 정한 값을 덮거나, 닫힌 세션에 쓰지 않는다. 실제 판으로 돈다

void main() {
  test('지난 예정을 확인하자마자 옛 확인 날짜를 읽은 답이 와도 오늘 그대로다', () async {
    final rig = await RealPack.open();
    addTearDown(rig.close);
    await SettingStore(rig.session.db).write(plannedAckSetting, '2026-12-01');
    final container = ProviderContainer(overrides: rig.overrides);
    addTearDown(container.dispose);
    // 화면이 듣는 동안 처음 읽는 값은 저장된 날짜다
    final first = container.listen(plannedAckProvider, (_, _) {});
    await pumpEventQueue();
    await SettingStore(rig.session.db).read(plannedAckSetting);
    expect(first.read(), '2026-12-01');

    container.invalidate(plannedAckProvider);
    await container.read(plannedAckProvider.notifier).acknowledge('2026-12-21');
    await pumpEventQueue();
    expect(container.read(plannedAckProvider), '2026-12-21');
    expect(await SettingStore(rig.session.db).read(plannedAckSetting), '2026-12-21');
  }, skip: noPack);

  test('이름을 읽는 사이에 세션이 닫혀도 던지지 않는다', () async {
    final rig = await RealPack.open();
    addTearDown(rig.close);
    final container = ProviderContainer(overrides: [
      sessionProvider.overrideWithValue(rig.session),
      initialNameBooksProvider.overrideWithValue({AppLocale.ko: rig.book}),
    ]);
    final reading = container.read(nameBooksProvider.notifier).ensure(AppLocale.en);
    container.dispose();
    await expectLater(reading, completes);
  }, skip: noPack);
}
