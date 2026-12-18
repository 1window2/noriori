import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/widgets/active_tab.dart';

final _count = NotifierProvider<_Count, int>(_Count.new);

final class _Count extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

/// 숨은 탭은 기록이 바뀌어도 다시 구하지 않는다 (13회차 점검).
void main() {
  testWidgets('숨어 있으면(TickerMode 꺼짐) 값이 바뀌어도 다시 그리지 않고, 다시 보이면 새 값으로 그린다', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    var builds = 0;
    final active = ValueNotifier(true);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: ValueListenableBuilder(
            valueListenable: active,
            builder: (context, on, _) => TickerMode(
              enabled: on,
              child: ActiveTabBuilder(builder: (context, ref) {
                builds++;
                return Text('${ref.watch(_count)}');
              }),
            ),
          ),
        ),
      ),
    );
    expect(find.text('0'), findsOneWidget);
    expect(builds, 1);

    active.value = false;
    await tester.pump();
    final hidden = builds;
    for (var i = 0; i < 3; i++) {
      container.read(_count.notifier).bump();
      await tester.pump();
    }
    expect(builds, hidden, reason: '숨은 동안 값이 바뀌어도 그리지 않는다');
    expect(find.text('0'), findsOneWidget, reason: '마지막 그림을 그대로 둔다');

    active.value = true;
    await tester.pump();
    expect(find.text('3'), findsOneWidget);
    expect(builds, hidden + 1);
  });
}
