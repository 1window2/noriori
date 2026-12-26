import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/app/transfer_word.dart';
import 'package:noriori/features/record/controller/journey_display.dart';
import 'package:noriori/features/record/ui/journey_detail.dart';
import 'package:noriori/features/record/ui/walk_text.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';

/// 걸어서 갈아타는 자리의 이름: 같은 이름은 한 번만 적고, 잰 폭과 그린 폭이 같다.
void main() {
  setUpAll(() async {
    final fonts = FontLoader(appFontFamily);
    for (final weight in const ['Regular', 'Medium', 'Bold']) {
      fonts.addFont(Future.value(File('assets/fonts/Pretendard-$weight.otf').readAsBytesSync().buffer.asByteData()));
    }
    await fonts.load();
  });

  test('보이는 두 이름이 같으면 한 번만, 다르면 둘 다 적는다', () {
    expect(StopTitle.change(TransferKind.indirect, '산노미야', '산노미야'), StopTitle.change(TransferKind.indirect, '산노미야', null));
    expect(StopTitle.change(TransferKind.indirect, '산노미야', '산노미야').next, isNull);
    expect(StopTitle.change(TransferKind.indirect, '산노미야', '산노미야').walk, isTrue);
    expect(StopTitle.change(TransferKind.indirect, '三ノ宮', '三宮').next, '三宮');
    expect(StopTitle.change(TransferKind.indirect, '산노미야', null), isNot(const StopTitle('산노미야')));
    // 장음 기호·붙임표·빈칸·대소문자만 다르면 같은 이름이고, 내리는 역의 이름을 적는다
    for (final (off, on) in const [('Shin-Ōsaka', 'Shin-Osaka'), ('Shin-Nagata', 'Shinnagata'), ('Shinkobe', 'Shin-Kōbe'), ('Shimin Hiroba', 'Shimin-hiroba')]) {
      expect(StopTitle.change(TransferKind.indirect, off, on), StopTitle.change(TransferKind.indirect, off, null));
      expect(StopTitle.change(TransferKind.indirect, off, on).name, off);
    }
    for (final (off, on) in const [('Osaka', 'Umeda'), ('Kobe-Sannomiya', 'Sannomiya'), ('三ノ宮', '三宮')]) {
      expect(StopTitle.change(TransferKind.indirect, off, on).next, on);
    }
  });

  test('같은 역의 환승은 두 이름이 달라도 걷는 표시 없이 내리는 역의 이름만이다', () {
    expect(StopTitle.change(TransferKind.direct, '鵜沼', '新鵜沼'), const StopTitle('鵜沼'));
    expect(const StopTitle('鵜沼').walk, isFalse);
    expect(StopTitle.change(TransferKind.walk, '岐阜', '名鉄岐阜').walk, isTrue);
  });

  testWidgets('후보 목록: 이름이 같은 역으로 걸으면 다음 노선의 회사로, 회사가 같으면 노선으로 가른다. 다른 이름과 같은 역은 그대로다', (tester) async {
    const ongoing = NetPeriod.fromRow(fromLo: '1900-01-01', fromHi: '1900-01-01', toLo: DateSpan.maxDate, toHi: DateSpan.maxDate);
    // a –l1– x, y –l2– z. x와 y의 사이는 [kind]다
    ChainStop stopOf(TransferKind kind, String nextOperator, String on) {
      const chain = [('r1', 'l1', 'a', 'x'), ('r2', 'l2', 'y', 'z')];
      final network = Network(NetworkData(
        routes: [for (final (id, line, from, to) in chain) NetRoute(id: id, lineId: line, role: 'main', fromNode: from, toNode: to, closed: false)],
        edges: [for (final (i, (_, _, from, to)) in chain.indexed) NetEdge(id: 'e$i', n: i + 1, from: from, to: to, meters: 1000)],
        routeEdges: [for (final (i, (id, _, _, _)) in chain.indexed) NetRouteEdge(routeId: id, seq: 0, edgeId: 'e$i')],
        stops: const [],
        attrs: [
          for (final (i, (_, line, _, _)) in chain.indexed)
            NetAttr(edgeId: 'e$i', lineId: line, operatorId: i == 0 ? 'o1' : nextOperator, lineageId: line, carryoverGroup: line, period: ongoing),
        ],
        lives: const [],
        units: const [],
        publicNodes: const {'a', 'x', 'y', 'z'},
        nodeGroups: kind == TransferKind.direct ? const {'x': 'g', 'y': 'g'} : const {},
        walks: [if (kind != TransferKind.direct) NetWalk(from: 'x', to: 'y', period: ongoing, kind: kind)],
      ));
      final journey = Journey(
        [for (final (id, line, from, to) in chain) JourneyLeg(lineId: line, routeId: id, from: from, to: to, meters: 1000)],
        day: DateSpan.parse('2026-12-21'),
        dated: true,
        edges: const [['e0'], ['e1']],
      );
      final labels = [(line: '신주쿠선', from: '가', to: '신주쿠'), (line: '오에도선', from: on, to: '나')];
      final marks = [for (final (i, leg) in journey.legs.indexed) LegMark(run: i, source: LegMarkSource.legal, lineId: leg.lineId, shownLineId: leg.lineId)];
      return chainStops(network, journey, displaySegments(network, journey, marks, labels), const [BoundaryCall(BoundaryKind.walk)], labels,
          operators: const {'o1': '도에이', 'o2': 'JR 동일본'}).single;
    }

    late BuildContext context;
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('ko'),
      supportedLocales: AppLocaleUtils.supportedLocales,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Builder(builder: (c) {
        context = c;
        return const SizedBox();
      }),
    ));
    for (final (kind, operator, on, next) in const [
      (TransferKind.indirect, 'o2', '신주쿠', '신주쿠(JR 동일본)'),
      (TransferKind.walk, 'o2', '신주쿠', '신주쿠(JR 동일본)'),
      (TransferKind.indirect, 'o1', '신주쿠', '신주쿠(오에도선)'),
      (TransferKind.indirect, 'o2', '세이부신주쿠', '세이부신주쿠'),
      (TransferKind.direct, 'o2', '신주쿠', null),
    ]) {
      final stop = stopOf(kind, operator, on);
      final title = chainTitle(context, stop);
      expect((title.name, title.next, title.walk), ('신주쿠', next, kind != TransferKind.direct), reason: '$kind $operator $on');
      // 그림과 상세는 같은 이름을 한 번만 적는다
      expect(stop.title.next, on == '신주쿠' ? isNull : on);
    }
  });

  final titles = [
    const StopTitle('산노미야'),
    StopTitle.change(TransferKind.indirect, '산노미야', null),
    StopTitle.change(TransferKind.indirect, '三ノ宮', '三宮'),
    StopTitle.change(TransferKind.indirect, 'Osaka', 'Umeda (Osaka Metro)'),
  ];

  for (final locale in AppLocale.values) {
    testWidgets('${locale.languageCode}: 잰 폭과 그린 폭이 같고, 줄 높이는 그대로다', (tester) async {
      late BuildContext context;
      Future<RenderParagraph> pump(StopTitle title, TextStyle style, double scale, {bool tall = false}) async {
        await tester.pumpWidget(TranslationProvider(
          child: MaterialApp(
            theme: appTheme(Brightness.light),
            locale: locale.flutterLocale,
            supportedLocales: AppLocaleUtils.supportedLocales,
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            builder: (context, child) =>
                MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
            home: Scaffold(
              body: Center(
                child: Builder(builder: (c) {
                  context = c;
                  return WalkText(title, style: style, tall: tall);
                }),
              ),
            ),
          ),
        ));
        return tester.renderObject<RenderParagraph>(find.descendant(of: find.byType(WalkText), matching: find.byType(RichText)).first);
      }

      for (final scale in const [1.0, maxTextScale]) {
        for (final size in const [12.0, 14.0, 16.0]) {
          final style = TextStyle(fontSize: size, fontWeight: FontWeight.w700);
          final plain = (await pump(titles.first, style, scale)).size.height;
          for (final title in titles) {
            for (final tall in const [false, true]) {
              final paragraph = await pump(title, style, scale, tall: tall);
              final full = DefaultTextStyle.of(context).style.merge(style);
              expect(paragraph.size.width, moreOrLessEquals(stopTitleWidth(context, title, full, tall: tall), epsilon: 0.01), reason: '$title $size $scale');
              if (!tall && title.name == '산노미야') expect(paragraph.size.height, plain);
              if (!title.walk) continue;
              // 표시도 글자 배율을 따른다
              final mark = tester.getRect(find.byType(WalkMark));
              expect(mark.width, moreOrLessEquals(WalkMark.sizeOf(size * scale).width, epsilon: 0.01));
            }
          }
        }
      }
    });
  }

  testWidgets('이름과 갈래의 말이 한 줄에 다 들어가지 않으면 말이 줄을 바꾸고, 걷는 표시는 이름과 같은 줄에 남는다', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final (locale, name) in const [(AppLocale.ko, '산노미야'), (AppLocale.en, 'Sannomiya'), (AppLocale.ja, '三ノ宮')]) {
      LocaleSettings.setLocaleSync(locale);
      final title = StopTitle.change(TransferKind.indirect, name, null);
      await tester.pumpWidget(TranslationProvider(
        child: MaterialApp(
          theme: appTheme(Brightness.light),
          locale: locale.flutterLocale,
          supportedLocales: AppLocaleUtils.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(
            body: Column(children: [
              JourneyStationRow(name: title, role: StationRole.boundary, call: const BoundaryCall(BoundaryKind.walk), transfer: title.kind),
            ]),
          ),
        ),
      ));
      expect(tester.getCenter(find.byType(WalkMark)).dy, moreOrLessEquals(tester.getCenter(find.byType(WalkText)).dy, epsilon: 3), reason: name);
      expect(tester.takeException(), isNull);
    }
    LocaleSettings.setLocaleSync(AppLocale.ko);
  });

  testWidgets('화면 읽기는 이름과 환승의 갈래를 읽는다. 같은 역의 환승은 이름만이다', (tester) async {
    for (final locale in AppLocale.values) {
      LocaleSettings.setLocaleSync(locale);
      final words = locale.buildSync().transferKind;
      expect({words.direct, words.indirect, words.walk}, hasLength(3));
      late BuildContext context;
      await tester.pumpWidget(TranslationProvider(
        child: MaterialApp(home: Builder(builder: (c) {
          context = c;
          return Column(children: [
            WalkText(StopTitle.change(TransferKind.indirect, '산노미야', '산노미야')),
            WalkText(StopTitle.change(TransferKind.walk, '기후', '메이테쓰기후')),
            WalkText(StopTitle.change(TransferKind.indirect, '三ノ宮', '三宮'), sayKind: false),
            WalkText(StopTitle.change(null, '나고야', '오사카')),
          ]);
        })),
      ));
      expect(find.bySemanticsLabel('산노미야, ${words.indirect}'), findsOneWidget);
      expect(find.bySemanticsLabel('기후 → 메이테쓰기후, ${words.walk}'), findsOneWidget);
      expect(find.bySemanticsLabel('三ノ宮 → 三宮'), findsOneWidget);
      expect(find.bySemanticsLabel('나고야 → 오사카'), findsOneWidget, reason: '이어지지 않는 두 역은 갈래가 없다');
      expect(spokenTitle(context, const StopTitle('산노미야')), '산노미야');
      expect([for (final kind in TransferKind.values) transferWord(context, kind)], [words.direct, words.indirect, words.walk]);
    }
    LocaleSettings.setLocaleSync(AppLocale.ko);
    final ko = AppLocale.ko.buildSync().transferKind;
    expect((ko.direct, ko.indirect, ko.walk), ('환승', '간접환승', '도보환승'));
  });
}
