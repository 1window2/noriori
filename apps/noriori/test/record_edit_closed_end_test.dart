import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/theme/tokens.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';

import 'real_pack_rig.dart';
import 'train_rig.dart';

/// 기록 수정: 그날 서지 않던 끝 역의 승하차 (DESIGN §2.8 J). 스위치는 막지 않고 아래에 알리며, 켜서 저장하면 까닭을 알리고 그대로 둔다. 실제 판으로 본다.
void main() {
  late RealPack rig;
  setUpAll(() async {
    if (noPack == null) rig = await RealPack.open();
  });
  tearDownAll(() async {
    if (noPack == null) await rig.close();
  });

  // 高輪ゲートウェイ는 2020-03-14에 열었다. 그 전날의 기록은 지나가기만 했다
  const day = '2019-05-01';

  Future<Ride> made(WidgetTester tester, {required bool toAlighted}) async => (await tester.runAsync(() async {
        RealPack.now += 60000;
        final route = rig.network.data.stops.firstWhere((stop) => stop.node == 'n_takanawa_gateway' && stop.routeId.contains('tokaido')).routeId;
        final way = RouteResolver(rig.network).record(route, 'n_takanawa_gateway', 'n_shinagawa', date: DateSpan.parse(day));
        final ride = Ride(
          rideId: RideId(newUuid(RealPack.now)),
          legs: [
            RideLeg(
              seq: 0,
              lineId: LineId(rig.network.routes[route]!.lineId),
              routeId: RouteId(route),
              fromNode: const NodeId('n_shinagawa'),
              toNode: const NodeId('n_takanawa_gateway'),
              direction: way.direction == seqUp ? seqDown : seqUp,
              lineLabel: '東海道本線',
              fromLabel: '品川',
              toLabel: '高輪ゲートウェイ',
            ),
          ],
          datasetVersion: rig.session.pack.edition,
          createdAt: RealPack.now,
          updatedAt: RealPack.now,
          deviceId: 'd',
          dateInput: day,
          toAlighted: toAlighted,
        );
        await rig.session.records.apply(Change(before: const [], after: [ride]));
        return (await rig.session.records.ride(ride.rideId))!;
      }))!;

  for (final locale in AppLocale.values) {
    testWidgets('켜면 알리고 저장을 막는다. 끄면 저장된다 (${locale.languageCode})', skip: noPack != null, (tester) async {
      final ride = await made(tester, toAlighted: false);
      expect(RideInterpreter(rig.network).endsOpen(ride), (from: true, to: false));
      await openAt(tester, rig, '/record/${ride.rideId.value}', locale: locale, size: const Size(320, 1600), scale: 1.2, (app) async {
        final t = locale.buildSync();
        final note = shown(t.editRide.endClosed, exact: true);
        expect(note, findsOneWidget);
        expect(tester.widget<Text>(note).style!.color, AppTokens.light.noticeSuspended.title);
        Finder toSwitch() => find.byType(SwitchListTile).at(1);
        expect(tester.widget<SwitchListTile>(toSwitch()).value, isFalse);
        expect(find.descendant(of: toSwitch(), matching: note), findsOneWidget, reason: '내린 역의 스위치 아래');
        Future<void> save() async {
          await tester.ensureVisible(find.text(t.editRide.save));
          await tester.tap(find.text(t.editRide.save));
          await app.settle();
        }

        await tester.tap(toSwitch());
        await app.settle(4);
        expect(tester.widget<SwitchListTile>(toSwitch()).value, isTrue, reason: '스위치는 막지 않는다');
        await save();
        expect(find.descendant(of: find.byType(AlertDialog), matching: shown(t.session.unridableTitle, exact: true)), findsOneWidget);
        await tester.tap(find.text(t.session.unridableOk));
        await app.settle(6);
        expect((await tester.runAsync(() => rig.session.records.ride(ride.rideId)))!.toAlighted, isFalse, reason: '쓰지 않았다');
        await tester.tap(toSwitch());
        await app.settle(4);
        await save();
        expect(find.byType(AlertDialog), findsNothing);
        expect(tester.takeException(), isNull);
      });
    });
  }

  testWidgets('처음부터 그날과 맞지 않던 기록은 메모를 고칠 수 있고, 잘못 켠 승하차를 끌 수 있다', skip: noPack != null, (tester) async {
    for (final off in [false, true]) {
      final ride = await made(tester, toAlighted: true);
      expect(RideInterpreter(rig.network).unridable(ride), isTrue);
      await openAt(tester, rig, '/record/${ride.rideId.value}', size: const Size(390, 1800), (app) async {
        if (off) {
          await tester.tap(find.byType(SwitchListTile).at(1));
        } else {
          await tester.enterText(find.byType(TextField).last, '메모');
        }
        await app.settle(4);
        await tester.ensureVisible(find.text(t.editRide.save));
        await tester.tap(find.text(t.editRide.save));
        await app.settle();
        final now = (await tester.runAsync(() => rig.session.records.ride(ride.rideId)))!;
        expect((now.toAlighted, now.note), off ? (false, null) : (true, '메모'));
        expect(tester.takeException(), isNull);
      });
    }
  });
}
