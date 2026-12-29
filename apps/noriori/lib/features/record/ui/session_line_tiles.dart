// 노선 선택기의 분기·끝·열람 전용 역·안내 줄 타일. session_lines.dart의 한 부분이다.
part of 'session_lines.dart';

class _BranchTile extends ConsumerWidget {
  const _BranchTile({required this.line, required this.trunk});

  final BranchLine line;
  final TrunkPiece? trunk;

  Future<void> _open(BuildContext context, WidgetRef ref, String name) async {
    final t = context.t.session;
    final messenger = ScaffoldMessenger.of(context);
    final session = ref.read(recordSessionProvider.notifier);
    final link = line.item.link;
    if (line.archive != null || !session.canOpen(link.otherLineId)) {
      showNotice(messenger, t.archiveLine(name: name), noWidow: true);
      return;
    }
    if (await confirmLeave(context, ref)) await session.jumpTo(link, line.at);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(recordSessionProvider);
    final book = ref.watch(nameBookOnProvider(state.day));
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final item = line.item;
    final link = item.link;
    final archive = line.archive;
    final name = archive != null
        ? nameIn(state.archiveNames, archive.id)
        : nameIn(book.lines, link.otherLineId);
    final next = link.nextStop == null ? null : state.linkNameOf(link, link.nextStop!);
    final last = link.terminal == null ? null : state.linkNameOf(link, link.terminal!);
    final arrow = next == null ? null : (last == null || last == next ? next : '$next › $last');
    final at = state.nameOf(line.at.node);
    final other = link.otherNode == null ? '' : state.linkNameOf(link, link.otherNode!);
    final station = other == at ? '' : parenthesized(context, other);
    final tail = archive != null ? untilYearText(context, archive.closedYear) : linkYearTail(context, link, gone: item.gone, suspended: item.suspended);
    final color = item.gone ? tokens.textClosed : tokens.textMuted;
    // 옛 이름 줄의 높이는 글자 크기를 따른다. 그림의 곡선 위치가 이 값을 쓴다
    // 옛 이름은 노선 이름과 같은 크기로 적는다(위아래 줄 글자 크기가 달라 보이던 것, 실화면 2026-11-19)
    final oldHeight = MediaQuery.textScalerOf(context).scale(19);
    final centerY = 24.0 + item.before.length * oldHeight;
    // 바깥 접힌 선형까지 고른 구간이면 이 줄을 지나는 줄기도 탑승 색이다
    final picked = foldCompact(context, line) ? null : foldStemOf(context, line)?.color;
    void onTap() => _open(context, ref, name);
    // 화면에 적는 글을 다 읽는다: 다른 이름 역, 끝난 해·운휴, 이관 앞 노선 (9회차 4차 점검 R4B-17)
    final spoken = [
      spokenBranchLabel(context.t, '$name$station', arrow),
      ?tail,
      for (final old in item.before) '${book.lines[old.otherLineId] ?? ''} ${linkYearTail(context, old, gone: true) ?? ''}'.trim(),
    ].join(', ');
    return TapSemantics(
      container: true,
      label: spoken,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: CustomPaint(
          painter: foldPaint(context, line, BranchPainter(
            compact: foldCompact(context, line),
            goneColor: tokens.selectorGone,
            trunk: trunk,
            color: item.gone ? tokens.selectorGone : tokens.lineUnridden,
            stem: !line.parallel && picked != null ? picked : (line.stemGone ? tokens.selectorGone : tokens.lineUnridden),
            through: !line.parallel && picked != null ? picked : (line.throughGone ? tokens.selectorGone : tokens.lineUnridden),
            background: tokens.surface,
            up: line.up,
            stacked: line.stacked,
            endThrough: switch (line.endThrough) {
              null => null,
              true => tokens.selectorGone,
              false => tokens.lineUnridden,
            },
            centerY: centerY,
            fromTrunk: link.midway,
            parallel: line.parallel,
            stemPast: switch (line.stemPast) {
              null => null,
              _ when picked != null => picked,
              true => tokens.selectorGone,
              false => tokens.lineUnridden,
            },
            lanes: line.lanes,
            laneStyle: laneStyleOf(tokens),
          ), centerY: centerY, branchY: centerY),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: 48 + item.before.length * oldHeight),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(SelectorRuler.textX, 0, 12, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // 이 줄의 높이가 곡선 자리(centerY)를 정하므로 한 줄로 못 박는다. 좁은 폭에서 긴 노선 이름이 두 줄로 접혀
                  // 아래 줄과 겹치지 않게 이름만 줄이고(…) 끝난 해는 남긴다 (9회차 4차 점검 R4B-09)
                  for (final old in item.before)
                    SizedBox(
                      height: oldHeight,
                      child: Row(
                        // 글자는 전처럼 줄 위쪽에 붙는다
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Flexible(
                            child: Text(
                              book.lines[old.otherLineId] ?? '',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.bodyMedium?.copyWith(fontSize: 13, color: tokens.textClosed),
                            ),
                          ),
                          Text(
                            ' ${linkYearTail(context, old, gone: true) ?? ''}',
                            maxLines: 1,
                            softWrap: false,
                            style: text.bodyMedium?.copyWith(fontSize: 13, color: tokens.textClosed),
                          ),
                        ],
                      ),
                    ),
                  Row(
                    spacing: 8,
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: 10,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            NamesText(
                              '$name$station',
                              style: text.bodyMedium?.copyWith(fontSize: 13, color: color),
                            ),
                            if (arrow != null)
                              NamesText(arrow, style: text.bodySmall?.copyWith(fontSize: 11.5, color: color)),
                          ],
                        ),
                      ),
                      if (tail != null)
                        Text(tail, style: text.bodySmall?.copyWith(fontSize: 11.5, color: color)),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EndTile extends ConsumerWidget {
  const _EndTile({required this.line, required this.trunk});

  final EndLine line;
  final TrunkPiece? trunk;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(recordSessionProvider);
    final book = ref.watch(nameBookOnProvider(state.day));
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final first = line.items.first.link;
    final name = nameIn(book.lines, first.otherLineId);
    final nexts = {
      for (final item in line.items)
        if (item.link.nextStop != null) state.linkNameOf(item.link, item.link.nextStop!),
    }.toList();
    final where = nexts.length > 1
        ? context.t.session.bound(names: nexts.join('·'))
        : nexts.firstOrNull;
    final session = ref.read(recordSessionProvider.notifier);
    // 임시 운행만 있는 계통의 끝 이어짐(직통)은 상대 노선이 살아 있으면 어느 날에도 살아 있게 그린다 (사용자 결정 2026-11-19)
    final gone = !state.isTemporary && line.items.every((item) => item.gone);
    final color = gone ? tokens.textClosed : tokens.textMuted;
    // 끝난 이어짐은 분기 줄처럼 끝난 해를 붙인다 (실화면 검수 2026-11-08, 川内의 宮之城線)
    final tail = gone ? linkYearTail(context, first, gone: true, suspended: line.items.first.suspended) : null;
    // 그날(날짜 모름이면 어느 때든) 진행 방향을 바꿔 들어가는 직통(스위치백)이 있던 끝 이어짐이면 선 왼쪽에 표식을 둔다.
    // 문구는 걸리는 표식 기간이 모두 끝났으면 「있었습니다」다 (11회차 S3)
    final date = state.date;
    final reverse = [for (final item in line.items) ?reverseOn(item.link, date)];
    final t = context.t.session;
    // 한국어 문구는 조사까지 노선 이름에 붙여 넘긴다(「도호쿠 본선으로」·「모노레일로」)
    final toLine = koDirectional(context, name);
    final mark = reverse.isEmpty
        ? null
        : SwitchbackMark(
            color: color,
            spoken: t.spokenReverse,
            message: reverse.contains(ReverseState.now) ? t.reverseNow(line: toLine) : t.reverseUsed(line: toLine),
          );
    final tile = InkWell(
      onTap: session.canOpen(first.otherLineId)
          ? () async {
              if (await confirmLeave(context, ref)) await session.jumpTo(first, line.at);
            }
          : null,
      child: CustomPaint(
        painter: foldPaint(context, line, EndPainter(
          compact: foldCompact(context, line),
          // 묶음의 선은 그 묶음에 현행이 하나라도 있으면 현행색 하나로 옅어진다. 글줄(번호·이름)은 줄마다 제 색이다 (사용자 결정 2026-11-20)
          color: (line.stackOf > 1 ? !line.stackLive : gone) ? tokens.selectorGone : tokens.lineUnridden,
          up: line.up,
          parallel: line.parallel,
          trunkThrough: line.trunkThrough,
          trunkColor: line.trunkGone && !state.isTemporary ? tokens.selectorGone : tokens.lineUnridden,
          stackAt: line.stackAt,
          stackOf: line.stackOf,
          trunk: trunk,
          lanes: line.lanes,
          laneStyle: laneStyleOf(tokens),
          background: tokens.surface,
        )),
        child: ConstrainedBox(
          // 같은 끝의 직통이 여럿이면 줄마다 속이 찬 번호를 붙이고, 번호 옆 스위치백 표식과 헷갈리지 않게 줄 간격을 넉넉히 둔다 (사용자 결정 2026-11-19)
          constraints: const BoxConstraints(minHeight: 48),
          child: line.stackOf > 1
              ? Stack(
                  // 글줄이 줄 높이(48) 안에서 가운데에 오게 제약을 그대로 넘긴다. 번호도 같은 가운데다
                  fit: StackFit.passthrough,
                  children: [
                    Positioned(
                      left: SelectorRuler.textX - 27,
                      top: 0,
                      bottom: 0,
                      child: Center(
                        child: Container(
                          width: 18,
                          height: 18,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(shape: BoxShape.circle, color: gone ? tokens.textClosed : tokens.textMuted),
                          // 원 크기가 고정이라 숫자도 글자 크기 설정을 따르지 않는다(환승 캡슐 번호와 같다). 큰 글자에서 숫자가 원 밖으로 잘렸다 (실화면 2026-11-19)
                          child: Text(
                            '${line.stackAt + 1}',
                            textScaler: TextScaler.noScaling,
                            style: text.labelSmall?.copyWith(fontSize: 11, height: 1, fontWeight: FontWeight.w700, color: tokens.surface),
                          ),
                        ),
                      ),
                    ),
                    _endText(context, text, tokens, book.lines, name, where, tail, color),
                  ],
                )
              : _endText(context, text, tokens, book.lines, name, where, tail, color),
        ),
      ),
    );
    if (mark == null) return tile;
    // 표식 오른쪽 끝은 이어짐 선에서 6 떨어진다. 눌림 영역은 표식과 같은 중심이다
    // 접힌 선형 안에서는 이어짐 선이 그 선형 칸에 선다. 본선 자리로 재면 표식이 본선 줄기 위에 겹쳤다 (四日市あすなろう鉄道内部線 諏訪, 1.1.0)
    final compact = foldCompact(context, line);
    final dash = (trunk == null ? SelectorRuler.trunkX : SelectorRuler.stem(compact)) + (compact ? foldShift - foldTextShift : 0);
    const hit = SwitchbackMark.hit;
    final center = dash - 6 - SwitchbackMark.sideOf(context) / 2;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        tile,
        Positioned(left: center - hit / 2, top: 0, bottom: 0, width: hit, child: Center(child: mark)),
      ],
    );
  }

  Widget _endText(BuildContext context, TextTheme text, AppTokens tokens, Map<String, String> lineNames, String name, String? where, String? tail, Color color) =>
      Padding(
            padding: const EdgeInsets.fromLTRB(SelectorRuler.textX, 0, 12, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              // 이어받기 전 노선(같은 사슬)은 같은 줄 묶음 안에서 바로 위에 이름과 끝난 해만 적는다. 간격 없이 붙여 한 노선의 이어짐으로 읽힌다
              // (佐世保: 松浦線 ~1988 / 松浦鉄道西九州線 ~2020 → 환승, 사용자 결정 2026-11-19)
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final old in line.items.first.before)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: NoWidowText(
                        '${nameIn(lineNames, old.otherLineId)}  ${linkYearTail(context, old, gone: true) ?? ''}',
                        style: text.bodyMedium?.copyWith(fontSize: 13, color: tokens.textClosed),
                      ),
                    ),
                  // 폭이 모자라면 방면 역부터, 그다음 노선 이름을 말줄임하고 끝난 해는 끝까지 보인다.
                  // 끝난 해는 줄 폭의 60%까지만 차지해 아주 좁거나 글자가 클 때도 넘치지 않는다 (실화면 2026-11-19)
                  LayoutBuilder(
                    builder: (context, box) => Row(
                      spacing: 10,
                      children: [
                        // 노선 이름과 방면 역을 한 글줄로 이어 남는 폭을 다 쓰고, 넘치면 끝(방면 역)부터 말줄임한다.
                        // 비율로 폭을 나누면 자리가 남아도 방면 역이 일찍 잘린다 (실화면 2026-11-19 新潟)
                        Flexible(
                          child: Text.rich(
                            TextSpan(
                              style: text.bodyMedium?.copyWith(fontSize: 13, color: color),
                              children: [
                                TextSpan(text: namesOf(context, name)),
                                if (where != null) ...[
                                  const WidgetSpan(child: SizedBox(width: 10)),
                                  TextSpan(text: namesOf(context, where), style: text.bodySmall?.copyWith(fontSize: 11.5, color: color)),
                                ],
                              ],
                            ),
                            // 방면 역이 「Nishitetsu Tenjin-Omuta Line K…」로 잘리지 않게 네 줄까지 접는다. 긴 영어 노선 이름은 이름만으로 두 줄을 써서
                            // 기본 글자에서도 두 줄로는 방면 역이 잘렸다 (Osaka City Tram Uehommachishimoajiharacho Line). 줄 높이는 최소 48에서 늘어난다 (기기 순회 2026-11-26·27)
                            maxLines: 4,
                            overflow: TextOverflow.ellipsis,
                            // 말줄임한 글의 실제 폭만 차지한다. 부모 폭을 다 잡으면 꼬리(끝 역) 앞에 빈칸이 벌어진다
                            textWidthBasis: TextWidthBasis.longestLine,
                          ),
                        ),
                        if (tail != null)
                          ConstrainedBox(
                            constraints: BoxConstraints(maxWidth: box.maxWidth * .6),
                            child: Text(tail, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.bodySmall?.copyWith(fontSize: 11.5, color: color)),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
}

class _ArchiveTile extends ConsumerWidget {
  const _ArchiveTile({required this.line, required this.above, required this.below});

  final ArchiveLine line;
  final TrunkPiece? above;
  final TrunkPiece? below;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(recordSessionProvider);
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final stop = line.stop;
    final name = nameIn(state.archiveNames, stop.id);
    final aside = state.archiveAside[stop.id];
    final year = untilYearText(context, stop.closedYear);
    final now = state.archiveNow[stop.id];
    // 폐지 해를 모르면(「?」) 해 없는 문장을 쓴다. 「closed in ?」「（?年廃止）」로 보였다 (기기 순회 2026-11-26)
    final noYear = stop.closedYear.isEmpty || stop.closedYear == '?';
    final message = now == null
        ? (noYear ? context.t.session.archiveStopNoYear(name: name) : context.t.session.archiveStop(name: name, year: stop.closedYear))
        : (noYear
            ? context.t.session.archiveStopNowNoYear(name: name, now: now)
            : context.t.session.archiveStopNow(name: name, year: stop.closedYear, now: now));
    final km = stop.km;
    final style = closedNameStyle(text, tokens);
    void onTap() => showNotice(ScaffoldMessenger.of(context), message, noWidow: true);
    // 열람 전용 역 줄도 km를 단위와 함께 말로 읽는다(기록 대상 역 줄과 같은 [spokenKm], 13회차)
    return TapSemantics(
      container: true,
      label: [
        name,
        ?aside,
        if (noYear) context.t.session.closedUnknown else context.t.session.spokenClosed(year: stop.closedYear),
        if (km != null) spokenKm(context, km),
      ].join(', '),
      onTap: onTap,
      child: InkWell(
      onTap: onTap,
      child: CustomPaint(
        painter: foldPaint(context, line, PlainPainter(
          above: above,
          below: below,
          node: tokens.textClosed,
          lanes: line.lanes,
          laneStyle: laneStyleOf(tokens),
          compact: foldCompact(context, line),
        )),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 36),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(SelectorRuler.textX, 8, 12, 8),
            child: Row(
              spacing: 10,
              children: [
                // 일본어 이름·읽기는 기록 대상 역 줄과 같은 규칙: 이름 마지막 줄에 통째로 들어가면 바로 뒤, 넘치면 다음 줄 맨 앞부터 (사용자 결정 2026-11-16)
                Expanded(
                  child: LayoutBuilder(builder: (context, box) {
                    // 긴 로마자 낱말은 기록 대상 역 줄과 같이 줄인다 (fitLongWord)
                    final fit = fitLongWord(context, name, style, box.maxWidth);
                    final nameSpan = japaneseTextSpan(
                      noWidow(name),
                      style: japaneseOnlyLocale(name0: name) == null ? fit : japaneseStyle(fit),
                      locale: japaneseOnlyLocale(name0: name),
                    );
                    final asideStyle = japaneseStyle(text.bodySmall?.copyWith(color: tokens.textClosed));
                    final beside = aside == null ||
                        fitsAfterLastLine(context, nameSpan, japaneseTextSpan('  ${noWidow(aside)}', style: asideStyle, locale: const Locale('ja')), box.maxWidth);
                    return Text.rich(
                      TextSpan(children: [
                        nameSpan,
                        if (aside != null)
                          japaneseTextSpan(beside ? '  ${noWidow(aside)}' : '\n${noWidow(aside)}', style: asideStyle, locale: const Locale('ja')),
                      ]),
                    );
                  }),
                ),
                Text(year, style: text.bodySmall?.copyWith(color: tokens.textClosed)),
                Text(
                  km == null ? '?' : km.toStringAsFixed(1),
                  style: text.bodySmall?.copyWith(
                    color: tokens.textClosed,
                    fontFeatures: tabularFigures,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }
}

/// 괄호 맨 위 역 바로 아래의 안내 상자 (사용자 결정 2026-11-19). 이관이면 넘어간 날과 노선, 「노선 보기」, 그 노선으로 기록된다는 말을,
/// 폐지·운휴·개업 전이면 그 해 한 줄만 적는다 (사용자 지시 2026-12-01). 줄기는 상자 왼쪽으로 그대로 지나간다
class _NoticeTile extends ConsumerWidget {
  const _NoticeTile({required this.line, required this.piece, required this.trunk});

  final NoticeLine line;

  /// 상자 왼쪽으로 지나가는 줄기 ([TrunkStyle.notice])
  final TrunkPiece? piece;
  final TrunkStyle trunk;

  /// 괄호 안에서 위치를 몰라 지도에 그리지 못한 구간들(위 역, 아래 역). 이어진 것은 합친다. 괄호 전체면 빈 짝 하나다
  List<(String, String)?> _unlocated(WidgetRef ref) {
    final style = trunk;
    final rows = style is FoldTrunk ? (style.fold.fold.frame ?? style.fold.fold.rows).rows : style.state.visible;
    final top = line.top.seq == null ? -1 : rows.indexWhere((row) => row.seq == line.top.seq);
    final bottom = line.bottom.seq == null ? -1 : rows.indexWhere((row) => row.seq == line.bottom.seq);
    if (top < 0 || bottom < top) return const [];
    int at(String node) => rows.indexWhere((row) => row.node == node, top);
    final found = <(int, int)>{
      for (final m in ref.watch(mapMarkersProvider).value ?? const <MapMarker>[])
        if (m.lineId == style.state.lineId)
          if ((at(m.anchorNode), at(m.toNode)) case (final a, final b) when a >= 0 && b >= 0 && a <= bottom && b <= bottom) (math.min(a, b), math.max(a, b)),
    }.toList()
      ..sort((a, b) => a.$1.compareTo(b.$1));
    final merged = <(int, int)>[];
    for (final part in found) {
      if (merged.isNotEmpty && part.$1 <= merged.last.$2) {
        merged.last = (merged.last.$1, math.max(merged.last.$2, part.$2));
      } else {
        merged.add(part);
      }
    }
    return [
      for (final (a, b) in merged)
        if (a == top && b == bottom) null else (rows[a].node, rows[b].node),
    ];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final t = context.t.session;
    final colors = noticeTone(line.kind, tokens);
    final book = ref.watch(nameBookOnProvider(ref.watch(recordSessionProvider.select((s) => s.day))));
    final session = ref.read(recordSessionProvider.notifier);
    final lineId = line.lineId;
    final year = line.year ?? '?';
    final title = switch (line.kind) {
      // 이관 날짜가 없으면 날짜 자리를 비운 문장(「부터 ○○선」)이 아니라 노선 이름만 적는다
      NoticeKind.hand => (line.on ?? '').isEmpty
          ? nameIn(book.lines, lineId)
          : t.handSince(date: handDateText(context.t, line.on!), line: nameIn(book.lines, lineId)),
      // 지도에 선형이 없는 폐지 구간이면 함께 적는다 (DESIGN §8.0.1, §7.3)
      NoticeKind.closed => () {
          final note = closedNote(context, year), parts = _unlocated(ref);
          if (parts.isEmpty) return note;
          if (parts.contains(null)) return t.closedOffMap(note: note);
          final state = trunk.state;
          return t.closedPartOffMap(
            note: note,
            parts: [for (final (from, to) in parts.nonNulls) t.stretch(from: state.nameOf(from), to: state.nameOf(to))].join(', '),
          );
        }(),
      NoticeKind.suspended => line.year == null ? t.suspendedSection : t.state.suspendedSince(year: line.year!),
      // 개업 해를 모르면 「?년 개업」이 아니라 해 없는 글이다(폐지 쪽 closedNote와 같은 꼴)
      NoticeKind.before => year == '?' ? t.spokenNotOpen : t.openedSection(year: year),
      NoticeKind.season => t.seasonSection,
    };
    final body = switch (line.kind) {
      NoticeKind.hand => t.handNote,
      NoticeKind.closed || NoticeKind.suspended || NoticeKind.before => null,
      NoticeKind.season => () {
          final months = year.split('-');
          // 달 이름은 번역 파일의 것을 쓴다(영어는 Jan…, 한국어·일본어는 숫자). 코드에 영어 이름을 따로 두지 않는다
          String month(String m) {
            final n = int.tryParse(m) ?? 0;
            return n < 1 || n > 12 ? m : context.t.date.months[n - 1];
          }
          return line.anyDate ? t.noticeSeasonAnySub(from: month(months.first), to: month(months.last)) : t.noticeSeasonSub(from: month(months.first), to: month(months.last));
        }(),
    };
    final open = lineId != null && session.canOpen(lineId);
    Future<void> go() async {
      final at = line.at;
      if (lineId == null || at == null) return;
      if (await confirmLeave(context, ref)) await session.jumpToLine(lineId, at.node);
    }

    return CustomPaint(
      painter: foldPaint(context, line, PlainPainter(above: piece, below: piece, lanes: line.lanes, laneStyle: laneStyleOf(tokens), compact: foldCompact(context, line))),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(SelectorRuler.textX - 12, 6, 12, 8),
        child: InkWell(
          onTap: open ? go : null,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
            decoration: BoxDecoration(color: colors.box, borderRadius: BorderRadius.circular(10)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 3,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 8,
                  children: [
                    // 폐지 띠 「… 지도에 없/음」처럼 마지막 줄에 한 글자만 남지 않게 묶는다 (F4 2026-12-07)
                    Expanded(child: NoWidowText(title, style: text.bodySmall?.copyWith(color: colors.title, fontWeight: FontWeight.w700))),
                    if (open) Text(t.handOpen, style: text.bodySmall?.copyWith(color: tokens.lineRidden)),
                  ],
                ),
                if (body != null) NoWidowText(body, style: text.bodySmall?.copyWith(color: colors.body)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
