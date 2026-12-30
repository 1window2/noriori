import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/session_providers.dart';
import 'package:noriori/app/widgets/text_rules.dart' show spoken;
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';

import 'real_pack_rig.dart';
import 'station_rig.dart';

// 애칭 열차 시험이 함께 쓰는 것.

/// [at]을 지도 위에 열고 [body]를 돌린다. 실패해도 앱을 닫는다(닫지 않으면 DB 닫기가 끝나지 않는다).
Future<void> openAt(WidgetTester tester, RealPack rig, String at, Future<void> Function(StationApp app) body,
    {AppLocale locale = AppLocale.ko, Size size = const Size(390, 844), double scale = 1, List<Override> overrides = const []}) async {
  final app = await pumpStationApp(tester, rig, locale: locale, size: size, scale: scale, overrides: overrides);
  try {
    unawaited(app.router.push<void>(at));
    await app.settle();
    await body(app);
  } finally {
    await app.close();
  }
}

/// 화면에 보이는 글. 줄바꿈용 이음표는 빼고 견준다.
Finder shown(String text, {bool exact = false}) => find.byWidgetPredicate((widget) {
      final data = widget is Text ? widget.data ?? widget.textSpan?.toPlainText() : null;
      return data != null && (exact ? spoken(data) == text : spoken(data).contains(text));
    });

/// [target]이 나올 때까지 기다렸다가 누른다. 앞서 누른 것의 답을 다시 읽는 동안에는 없을 수 있고, 느린 기기에서는 그 사이가 길다.
Future<void> tapShown(StationApp app, Finder target) async {
  bool there() {
    try {
      return target.evaluate().isNotEmpty;
    } on StateError {
      // `.first`는 하나도 없으면 던진다
      return false;
    }
  }

  for (var i = 0; i < 40 && !there(); i++) {
    await app.settle(10);
  }
  await app.tester.ensureVisible(target);
  await app.settle(2);
  await app.tester.tap(target);
  await app.settle(30);
}

Finder keyed(String key) => find.byKey(ValueKey(key));

/// 살아 있는 기록을 모두 읽는다. 이어 탄 차례다.
Future<List<Ride>> savedRides(StationApp app, RealPack rig) async => (await app.tester.runAsync(() async {
      final found = <Ride>[];
      for (final item in await app.container.read(recordQueriesProvider).watchRides().first) {
        final ride = await rig.session.records.ride(item.rideId);
        if (ride != null) found.add(ride);
      }
      return found..sort(compareJourneyMembers);
    }))!;
