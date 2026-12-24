import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/widgets/text_rules.dart';

/// 화면에 그려진 글로 찾는다. 그리는 글에는 줄바꿈용 묶음 표식(U+2060·U+00A0)이 섞여 있어([NoWidowText]·[NoticeText])
/// `find.text`에 원래 글을 주면 놓친다. 표식을 뺀 글([spoken])끼리 견준다. 기기 시험(integration_test)도 같이 쓴다
Finder findShown(String text, {bool skipOffstage = true}) => findShownWhere((shown) => shown == spoken(text), skipOffstage: skipOffstage);

/// 화면에 그려진 글(표식을 뺀 것)에 [text]가 들어 있는 것을 찾는다
Finder findShownContaining(String text) => findShownWhere((shown) => shown.contains(spoken(text)));

/// [type] 안에 [text]가 그려진 것을 찾는다(`find.widgetWithText`와 같다)
Finder findWithShown(Type type, String text, {bool skipOffstage = true}) =>
    find.ancestor(of: findShown(text, skipOffstage: skipOffstage), matching: find.byType(type, skipOffstage: skipOffstage));

/// 화면에 그려진 글(표식을 뺀 것)이 [test]에 맞는 것을 찾는다
Finder findShownWhere(bool Function(String shown) test, {bool skipOffstage = true}) => find.byWidgetPredicate(
      (w) => w is Text && test(spoken(w.data ?? w.textSpan!.toPlainText())),
      description: '화면에 그려진 글',
      skipOffstage: skipOffstage,
    );
