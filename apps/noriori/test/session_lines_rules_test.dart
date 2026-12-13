import 'package:flutter_test/flutter_test.dart';
import 'package:noriori/app/theme/tokens.dart';
import 'package:noriori/features/record/controller/record_session_controller.dart';
import 'package:noriori/features/record/ui/session_lines.dart';
import 'package:noriori/i18n/strings.g.dart';
import 'package:noriori_core/noriori_core.dart';

SelectorRow _row(int seq) => SelectorRow(seq: seq, node: 'n$seq', state: StopState.open, selectable: true, kmCum: seq * 1.0, links: const []);

StopLine _stop(int index) => StopLine(index: index, row: _row(index + 1), transfers: const [], branchUp: false, branchDown: false, small: false);

ArchiveLine _archive(int gap, String id) =>
    ArchiveLine(gap: gap, stop: ArchiveStop(id: id, afterNode: null, beforeNode: null, closedYear: '1960', km: null));

NoticeLine _notice(NoticeKind kind, {int? top, String? topArchive, int? bottom, String? bottomArchive}) => NoticeLine(
      kind: kind,
      top: BracketAnchor(seq: top, archive: topArchive),
      bottom: BracketAnchor(seq: bottom, archive: bottomArchive),
      year: '1960',
    );

TrunkStyle _trunk(int stops, List<SelectorLine> lines, {List<bool>? open}) => TrunkStyle(
      RecordSessionState(
        floorDate: defaultFloorDate,
        lineId: 'me',
        routeId: 'r',
        visible: [for (var i = 0; i < stops; i++) _row(i + 1)],
        lines: lines,
        openGaps: open ?? List.filled(stops - 1, true),
      ),
      const [],
      AppTokens.light,
    );

void main() {
  group('안내 상자 줄기는 끊기지 않는다', () {
    test('첫 역 앞 열람 전용 역 괄호(맨 위가 역 번호 없는 열람 전용 역)', () {
      final notice = _notice(NoticeKind.closed, topArchive: 'a1', bottom: 1);
      final lines = [_archive(-1, 'a1'), notice, _archive(-1, 'a2'), _stop(0), _stop(1), _stop(2)];
      final trunk = _trunk(3, lines);
      expect(noticeGap(lines, notice, trunk.state.visible), -1);
      // 역 사이 칸은 없지만(gap(-1)) 끝 너머 폐지 줄기로 잇는다
      expect(trunk.gap(-1), isNull);
      final piece = trunk.notice(notice, prev: lines[0]);
      expect(piece, isNotNull);
      expect(piece!.color, trunk.tail.color);
      expect(piece.width, trunk.tail.width);
    });

    test('끝 역 뒤 열람 전용 역 괄호(맨 위가 끝 역, 칸 번호 = 마지막 역 번호)', () {
      final notice = _notice(NoticeKind.closed, top: 3, bottomArchive: 'b2');
      final lines = [_stop(0), _stop(1), _stop(2), notice, _archive(2, 'b1'), _archive(2, 'b2')];
      final trunk = _trunk(3, lines);
      final gap = noticeGap(lines, notice, trunk.state.visible);
      expect(gap, trunk.state.visible.length - 1);
      expect(trunk.gap(gap!), isNull);
      expect(trunk.notice(notice, prev: lines[2])?.color, trunk.tail.color);
    });

    test('보통 괄호는 맨 위 역 아래 칸의 줄기다', () {
      final notice = _notice(NoticeKind.hand, top: 2, bottom: 3);
      final lines = [_stop(0), _stop(1), notice, _stop(2)];
      final trunk = _trunk(3, lines);
      expect(noticeGap(lines, notice, trunk.state.visible), 1);
      final piece = trunk.notice(notice, prev: lines[1]);
      expect(piece, isNotNull);
      expect(piece!.color, trunk.gap(1)!.color);
    });

    test('노선 위쪽 끝 개업 전·폐지 괄호(atTop): 안내가 맨 아래 역 바로 위에 놓여도, 둘이 잇달아 놓여도 그 자리 칸의 줄기다', () {
      // 0–1–2 칸이 닫혔고 3번째 칸부터 열린다. 안내 둘이 역 2 아래(역 3 바로 위)에 잇달아 놓인다
      final before = _notice(NoticeKind.before, top: 1, bottom: 3);
      final closed = _notice(NoticeKind.closed, top: 1, bottom: 3);
      final lines = [_stop(0), _stop(1), before, closed, _stop(2), _stop(3)];
      final trunk = _trunk(4, lines, open: [false, false, true]);
      for (final (notice, prev) in [(before, lines[1]), (closed, before)]) {
        expect(noticeGap(lines, notice, trunk.state.visible), 1);
        final piece = trunk.notice(notice, prev: prev);
        expect(piece, isNotNull);
        expect(piece!.color, trunk.gap(1)!.color);
      }
    });

    test('목록에 없는 안내는 맨 위 역, 그것도 없으면 바로 위 줄로 찾는다', () {
      final notice = _notice(NoticeKind.closed, topArchive: 'x', bottom: 1);
      final lines = <SelectorLine>[_archive(-1, 'x'), _stop(0), _stop(1)];
      final trunk = _trunk(2, lines);
      expect(noticeGap(lines, notice, trunk.state.visible, prev: lines[0]), -1);
      expect(trunk.notice(notice, prev: lines[0])?.color, trunk.tail.color);
      expect(noticeGap(lines, _notice(NoticeKind.hand, top: 2, bottom: 2), trunk.state.visible), 1);
    });
  });

  group('환승 목록 같은 회사 앞머리', () {
    test('로마자 회사 이름 바로 뒤에 한자가 붙어도 앞머리를 통째로 뗀다', () {
      expect(withoutSharedPrefix('Osaka Metro四つ橋線', 'Osaka Metro御堂筋線'), '四つ橋線');
      expect(withoutSharedPrefix('Osaka Metro Yotsubashi Line', 'Osaka Metro Midosuji Line'), 'Yotsubashi Line');
      expect(withoutSharedPrefix('고베 전철 고베 고속선', '고베 전철 아리마선'), '고베 고속선');
    });

    test('겹치지 않거나 다 겹치면 그대로다', () {
      expect(withoutSharedPrefix('神戸電鉄粟生線', '神戸電鉄有馬線'), '神戸電鉄粟生線');
      expect(withoutSharedPrefix('Hankyu Kobe Line', 'Hanshin Main Line'), 'Hankyu Kobe Line');
      expect(withoutSharedPrefix('Osaka Metro', 'Osaka Metro'), 'Osaka Metro');
      expect(withoutSharedPrefix('Osaka Metro', 'Osaka Metro四つ橋線'), 'Osaka Metro');
      expect(withoutSharedPrefix('Metro', 'Osaka Metro'), 'Metro');
      // 낱말 중간은 자르지 않는다
      expect(withoutSharedPrefix('Osakako Line', 'Osaka Line'), 'Osakako Line');
    });
  });

  test('이관 날짜는 앱의 언어별 날짜 꼴이다', () {
    addTearDown(() => LocaleSettings.setLocaleSync(AppLocale.ko));
    for (final (locale, day, month, year) in [
      (AppLocale.ko, '2002.12.1', '2002.12', '2002'),
      (AppLocale.en, 'Dec 1, 2002', 'Dec 2002', '2002'),
      (AppLocale.ja, '2002.12.1', '2002.12', '2002'),
    ]) {
      LocaleSettings.setLocaleSync(locale);
      expect(handDateText(t, '2002-12-01'), day, reason: locale.languageCode);
      expect(handDateText(t, '2002-12'), month, reason: locale.languageCode);
      expect(handDateText(t, '2002-12-??'), month, reason: locale.languageCode);
      expect(handDateText(t, '2002'), year, reason: locale.languageCode);
    }
    // 언어와 상관없는 짧은 꼴(이설 기간 칩)은 그대로다
    expect(handDate('2002-12-01'), '2002.12.1');
  });
}
