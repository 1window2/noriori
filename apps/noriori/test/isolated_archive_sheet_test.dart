import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/app_theme.dart';
import 'package:noriori/features/record/controller/line_search_controller.dart';
import 'package:noriori/features/record/ui/line_search_screen.dart';
import 'package:noriori/i18n/strings.g.dart';

/// 갈 화면이 없는 열람 전용 노선의 시트. 바깥을 누르면 닫힌다는 것을 세 언어로 읽는다.
void main() {
  for (final locale in AppLocale.values) {
    testWidgets('열람 전용 시트의 바깥은 닫기로 읽힌다 (${locale.languageCode})', (tester) async {
      LocaleSettings.setLocaleSync(locale);
      late BuildContext context;
      await tester.pumpWidget(TranslationProvider(
        child: MaterialApp(
          theme: appTheme(Brightness.light),
          locale: Locale(locale.languageCode),
          supportedLocales: AppLocaleUtils.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Builder(builder: (inner) {
            context = inner;
            return const Scaffold();
          }),
        ),
      ));
      final label = MaterialLocalizations.of(context).modalBarrierDismissLabel;
      unawaited(showIsolatedArchive(context, const SearchRow(title: '試験軌道', subtitle: '', lineId: '', archivePeriod: '~1944')));
      await tester.pumpAndSettle();
      expect(find.text('~1944'), findsOneWidget);
      expect(tester.widget<ModalBarrier>(find.byType(ModalBarrier).last).semanticsLabel, label);
      expect({'ko': '닫기', 'ja': '閉じる', 'en': 'Dismiss'}[locale.languageCode], label);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.text('~1944'), findsNothing);
    });
  }
}
