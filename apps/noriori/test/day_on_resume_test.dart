import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/day_on_resume.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/settings_providers.dart';

/// 잠들었다 돌아온 앱의 날짜 (DESIGN §8.0). 잠든 동안 타이머가 돌지 않은 것처럼 시계만 옮긴다.
void main() {
  Future<({String shown, int builds})> sleep(WidgetTester tester, {required DateTime from, required DateTime to}) async {
    var now = from.millisecondsSinceEpoch;
    var builds = 0;
    await tester.pumpWidget(ProviderScope(
      overrides: [nowProvider.overrideWithValue(() => now)],
      child: DayOnResume(
        child: Consumer(builder: (context, ref, _) {
          builds++;
          return Text('${ref.watch(todayProvider)} ${ref.watch(rideDefaultDateProvider)}', textDirection: TextDirection.ltr);
        }),
      ),
    ));
    builds = 0;
    for (final state in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    now = to.millisecondsSinceEpoch;
    for (final state in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
    final shown = tester.widget<Text>(find.byType(Text)).data!;
    final drawn = builds;
    // 걸어 둔 자정·04:00 타이머를 거둔다
    await tester.pumpWidget(const SizedBox());
    return (shown: shown, builds: drawn);
  }

  // JST 12월 21일 02:00
  final night = DateTime.utc(2026, 12, 20, 17);

  testWidgets('자정 뒤에 잠들어 04:00을 넘기면 기본 탑승일이 오늘로 바뀐다', (tester) async {
    final woke = await sleep(tester, from: night, to: DateTime.utc(2026, 12, 21));
    expect(woke.shown, '2026-12-21 2026-12-21');
  });

  testWidgets('04:00 전에 돌아오면 기본 탑승일은 전날 그대로이고 다시 그리지 않는다', (tester) async {
    final woke = await sleep(tester, from: night, to: DateTime.utc(2026, 12, 20, 18, 59));
    expect(woke.shown, '2026-12-21 2026-12-20');
    expect(woke.builds, 0);
  });

  testWidgets('자정을 넘기면 오늘이 바뀌고, 04:00 전이면 기본 탑승일은 전날이다', (tester) async {
    final woke = await sleep(tester, from: DateTime.utc(2026, 12, 20, 14), to: night);
    expect(woke.shown, '2026-12-21 2026-12-20');
  });
}
