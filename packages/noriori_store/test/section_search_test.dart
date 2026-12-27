import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:sqlite3/sqlite3.dart' as s3;
import 'package:test/test.dart';

import 'support.dart';

/// 구간 찾는 말(노선 한 구간의 애칭, 팩 `alias_section`, DESIGN §2.7 「운행 계통」): 찾으면 그 법적 노선이 나오고 구간이 실린다.
/// 애칭은 어떤 결과에도 글로 실리지 않는다.
void main() {
  group('작은 팩', () {
    late Directory scratch;
    late UserDb db;
    late PackReader reader;

    void line(s3.Database db, String id, List<String> nodes) {
      putRow(db, 'line', {'id': 'l_$id', 'type': 'rail'});
      putRow(db, 'route', {'id': 'r_$id', 'line_id': 'l_$id', 'role': 'main', 'from_node': nodes.first, 'to_node': nodes.last, 'via_nodes': '[]', 'closed': 0, 'map_coverage': 'full'});
      for (final (seq, node) in nodes.indexed) {
        putRow(db, 'route_stop', {
          'route_id': 'r_$id', 'seq': seq, 'node_id': node, 'km_cum': seq.toDouble(), //
          'is_stop': 1, 'is_end_point': 0, 'km_estimated': 0, ...period6('1900-01-01'),
        });
      }
    }

    void section(s3.Database db, String id, int seq, String line, String from, String to) => putRow(db, 'alias_section',
        {'id': id, 'seq': seq, 'line_id': 'l_$line', 'route_id': 'r_$line', 'from_node': from, 'to_node': to});

    void name(s3.Database db, String type, String id, String text) {
      putRow(db, 'name', {'entity_type': type, 'entity_id': id, 'lang': 'ko', 'text': text, 'source': 'hand', 'checked': 1, 'valid_from_lo': NetPeriod.minDate, 'valid_from_hi': NetPeriod.minDate, 'valid_to_lo': DateSpan.maxDate, 'valid_to_hi': DateSpan.maxDate});
      putRow(db, 'search', {'text': text.replaceAll(' ', '').split('').join(' '), 'entity_type': type, 'entity_id': id});
    }

    void alias(s3.Database db, String type, String id, String text) {
      putRow(db, 'alias', {'entity_type': type, 'entity_id': id, 'lang': 'ko', 'text': text, 'kind': 'nickname'});
      putRow(db, 'search', {'text': text.replaceAll(' ', '').split('').join(' '), 'entity_type': type, 'entity_id': id});
    }

    setUp(() async {
      scratch = Directory.systemTemp.createTempSync('alias_section');
      final pack = emptyPack(
        scratch,
        master: (db) {
          line(db, 'sea', ['n_1', 'n_2', 'n_3', 'n_4']);
          line(db, 'hill', ['n_4', 'n_5']);
          section(db, 'sa_love', 0, 'sea', 'n_2', 'n_3');
          section(db, 'sa_long_love', 0, 'sea', 'n_1', 'n_4');
          section(db, 'sa_plateau', 0, 'sea', 'n_3', 'n_4');
          section(db, 'sa_plateau', 1, 'hill', 'n_4', 'n_5');
          section(db, 'sa_sea', 0, 'sea', 'n_1', 'n_2');
          section(db, 'sa_other', 0, 'hill', 'n_5', 'n_4');
        },
        names: (db) {
          name(db, 'line', 'l_sea', '바다선');
          name(db, 'line', 'l_hill', '언덕선');
          alias(db, 'line', 'l_hill', '오솔길');
          alias(db, 'alias_section', 'sa_love', '사랑선');
          alias(db, 'alias_section', 'sa_long_love', '참사랑의 길');
          alias(db, 'alias_section', 'sa_plateau', '고원선');
          alias(db, 'alias_section', 'sa_sea', '바다내음 길');
          alias(db, 'alias_section', 'sa_other', '오솔길 고개');
          name(db, 'node', 'n_2', '사랑');
          name(db, 'named_train', 'nt_express', '바람 특급');
          alias(db, 'named_train', 'nt_express', '사랑');
        },
      );
      db = await attachPack(pack);
      reader = PackReader(db);
    });
    tearDown(() async {
      await db.close();
      scratch.deleteSync(recursive: true);
    });

    Future<List<(String, String, String?)>> rows(String text) async =>
        [for (final hit in await reader.search(text)) (hit.kind, hit.id, hit.section == null ? null : '${hit.section!.from}–${hit.section!.to}')];

    test('애칭으로 찾으면 법적 노선과 구간, 역이 먼저, 애칭 글은 싣지 않는다', () async {
      expect(await rows('사랑선'), [('line', 'l_sea', 'n_2–n_3')]);
      expect(await rows('사랑'), [('node', 'n_2', null), ('line', 'l_sea', 'n_2–n_3')]);
      final hit = (await reader.search('사랑선')).single;
      expect((hit.matchedText, hit.match, hit.name()), (null, SearchMatchKind.alias, '바다선'));
    });

    test('한 노선에 여러 애칭이 맞으면 가장 잘 맞은 것 하나', () async {
      expect(await rows('참사랑'), [('line', 'l_sea', 'n_1–n_4')]);
      expect((await rows('사랑')).where((row) => row.$1 == 'line'), hasLength(1));
    });

    test('노선 여럿에 걸친 애칭은 노선마다 한 줄, 차례대로', () async {
      expect(await rows('고원'), [('line', 'l_sea', 'n_3–n_4'), ('line', 'l_hill', 'n_4–n_5')]);
    });

    test('노선이 제 이름이나 보통 별칭으로도 맞으면 구간을 싣지 않는다', () async {
      expect(await rows('바다'), [('line', 'l_sea', null)]);
      final hit = (await reader.search('오솔길')).single;
      expect((hit.id, hit.section, hit.matchedText), ('l_hill', null, '오솔길'));
      expect(await rows('고개'), [('line', 'l_hill', 'n_5–n_4')]);
    });

    test('구간마다의 노드와 글, 가져오기의 노선 이름', () async {
      final sections = await reader.lineSections(['l_hill']);
      expect({for (final s in sections) (s.lineId, s.nodes.join(','), s.texts.join(','))}, {('l_hill', 'n_4,n_5', '고원선'), ('l_hill', 'n_4,n_5', '오솔길 고개')});
      final names = await reader.importNames();
      expect(names.lines[importKey('고원선')], {'l_sea', 'l_hill'});
      expect(names.services[importKey('고원선')], isNull);
    });

    test('이름 있는 열차는 열 화면이 없어 결과에 나오지 않는다', () async {
      expect(await rows('바람'), isEmpty);
      expect((await rows('사랑')).map((row) => row.$1).toSet(), {'node', 'line'});
    });

    test('이 판에 없는 운행 계통은 이름이 없다(ID가 화면에 나오지 않는다)', () async {
      expect(await reader.serviceNames(['s_gone']), isEmpty);
    });
  });

  group('실제 판', () {
    final master = File('../../build/master.sqlite');
    final names = File('../../build/names.sqlite');
    final skip = needsPack([master, names], '판이 없다');
    late UserDb db;
    late PackReader reader;

    setUpAll(() async {
      if (skip != null) return;
      db = UserDb(openDirect(File(':memory:')));
      await db.customStatement("ATTACH 'file:${master.absolute.path}?mode=ro&immutable=1' AS master");
      await db.customStatement("ATTACH 'file:${names.absolute.path}?mode=ro&immutable=1' AS names");
      reader = PackReader(db);
    });
    tearDownAll(() async {
      if (skip == null) await db.close();
    });

    // 회사의 노선 목록이 한때 그 말을 따로 한 항목으로 실었으면 그 기간의 끝난 계통만 그 이름을 쓴다(docs/rules/service-name.md 2가, 감사 K270a).
    // 지금 다니는 계통과 노선·역 줄에는 실리지 않는다
    test('모든 애칭·다른 표기는 그 법적 노선을 찾고, 끝난 계통 밖의 어떤 결과에도 애칭이 글로 실리지 않는다', () async {
      final ended = {for (final row in await db.customSelect('SELECT id FROM master.service WHERE valid_to <> \'ongoing\'').get()) row.read<String>('id')};
      expect(ended, isNotEmpty);
      final words = <String, Set<String>>{};
      for (final row in await db.customSelect("SELECT entity_id, text FROM names.alias WHERE entity_type = 'alias_section'").get()) {
        (words[row.read<String>('text')] ??= {}).add(row.read('entity_id'));
      }
      final lines = <String, Set<String>>{};
      for (final row in await db.customSelect('SELECT id, line_id FROM master.alias_section').get()) {
        (lines[row.read<String>('id')] ??= {}).add(row.read('line_id'));
      }
      expect(words, isNotEmpty);
      for (final MapEntry(key: word, value: ids) in words.entries) {
        final hits = await reader.search(word);
        final found = {for (final hit in hits) if (hit.kind == 'line' && hit.section != null) hit.id};
        // 노선이 제 이름으로도 맞는 말(フルーツライン左沢線의 左沢線은 아님)은 없다
        expect(found, containsAll({for (final id in ids) ...lines[id]!}), reason: word);
        expect({for (final hit in hits) hit.kind}, isNot(contains('alias_section')), reason: word);
        for (final hit in hits) {
          if (hit.kind == 'service' && ended.contains(hit.id)) continue;
          expect(words.keys, isNot(contains(hit.matchedText)), reason: '$word → ${hit.id}');
          expect(words.keys, isNot(contains(hit.name())), reason: '$word → ${hit.id}');
        }
      }
    }, skip: skip);

    test('하나사키: 이름이 그대로 맞는 역이 먼저, 그 뒤에 根室本線과 구간', () async {
      final hits = await reader.search('하나사키');
      final at = hits.indexWhere((hit) => hit.kind == 'line' && hit.id == 'l_nemuro_main_line');
      expect(at, greaterThan(0));
      expect(hits[at].section, (from: 'n_kushiro_nemuro_main', to: 'n_nemuro'));
      expect(hits.first.kind, anyOf('node', 'archive'));
      expect(hits.first.name(), startsWith('하나사키'));
    }, skip: skip);

    test('운행 계통에서 뺀 ID는 묘비이고, 이름이 없다', () async {
      final gone = [
        for (final row in await db.customSelect("SELECT old_id FROM master.id_redirect WHERE kind = 'service' AND mode = 'tombstone' AND new_id IS NULL").get())
          row.read<String>('old_id'),
      ];
      expect(gone, containsAll(['s_ai_iyonada', 's_chuo_east', 's_ebino_kogen', 's_ako_aioi_okayama']));
      expect(await reader.serviceNames(gone), isEmpty);
      final alive = {for (final row in await db.customSelect('SELECT id FROM master.service').get()) row.read<String>('id')};
      expect(alive.intersection(gone.toSet()), isEmpty);
    }, skip: skip);

    test('구간 기호: 予讃線 向井原–伊予大洲(伊予長浜 경유)은 S, 松山–宇和島의 나머지는 U, 둘에 걸친 구간은 기호가 없다', () async {
      final marks = await reader.routeMarks();
      const day = '2026-12-01';
      Set<String?> badges(String node) => {for (final row in marks.sectionsAt('l_yosan_line', [node], day: day)) if (row.badge) row.code};
      // 갈라지고 만나는 두 역은 번호가 둘(向井原 U·S)이라 기호도 둘이다
      const u = 'U';
      const s = 'S';
      expect({for (final node in ['n_matsuyama', 'n_mukaibara', 'n_shimonada', 'n_iyo_ozu', 'n_uwajima']) node: badges(node)}, {
        'n_matsuyama': {u},
        'n_mukaibara': {u, s},
        'n_shimonada': {s},
        'n_iyo_ozu': {u, s},
        'n_uwajima': {u},
      });
      List<String?> over(String from, String to, [String? on = day]) => [
            for (final row in marks.lineOver('l_yosan_line', routeId: 'r_yosan_line', from: from, to: to, day: on)) row.code,
          ];
      expect(over('n_mukaibara', 'n_shimonada'), ['S']);
      expect(over('n_matsuyama', 'n_yawatahama'), [null, null, null]);
      expect(over('n_mukaibara', 'n_shimonada', '2006-02-28').nonNulls, isEmpty);
      // 기호가 노선 전체에 있는 近江鉄道는 안내 구간에도 그 기호를 그대로 단다
      expect([
        for (final row in marks.lineOver('l_ohmi_main_line', routeId: 'r_ohmi_main_line', from: 'n_maibara_ohmi', to: 'n_yokaichi', day: day)) row.code,
      ], ['OR', 'OR']);
    }, skip: skip);
  });
}
