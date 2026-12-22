import 'dart:math' as math;

// 경로 그림의 배치 (docs/research/v1.1.0-display-impl.md §2.2). 띠(접점이 서는 높이)와 띠 사이의 줄(갈래가 세로로 달리는 높이)로 나눈
// 층 그림이다. 갈래는 줄마다 세로로 달리고, 닿지 않는 접점이 있는 띠에서는 캡슐 사이 빈자리로 굽어 지난다.
//
// 1. 차례: 띠마다 접점과 지나가는 갈래의 좌우 차례를 정한다. 교차가 가장 적은 차례만 남긴다. 선은 이 차례를 지키므로 접점 자리로
//    들어갈 수 없다.
// 2. 자리: 차례가 준 「왼쪽 + 간격 ≤ 오른쪽」 조건만으로 가로 자리를 푼다. 곧게 펼 수 있는 갈래는 곧게, 폭 상한([figureLaneGoal])을
//    넘기면 굽힌다. 조건이 늘 풀리므로 침범과 겹침은 생기지 않는다.
// 길이 단위는 모두 레인이다. 갈래 자리는 막대의 가운데다.

/// 이름표가 오른쪽에 서는 줄에서 옆 막대까지의 간격.
const figureLabelGap = 0.95;

/// 이름표가 없는 줄에서 옆 막대까지의 간격.
const figureBarGap = 0.5;

/// 띠를 나란히 지나는 두 갈래의 간격.
const figurePassGap = 0.4;

/// 캡슐 끝에서 닿지 않는 막대까지의 간격.
const figureNodeGap = 0.18;

/// 이웃한 두 캡슐의 간격.
const figureCapsuleGap = 0.12;

/// 캡슐이 닿는 막대 바깥으로 늘 나오는 길이. 가로 미니 그림의 점도 이 안에 든다.
const figureCapsulePad = 0.36;

/// 묶음 안 막대의 간격.
const figureBundleGap = 0.13;

/// 고리 갈래(떠난 역으로 돌아옴)의 두 막대 간격.
const figureLoopGap = 0.45;

/// 첫 막대 왼쪽과 마지막 막대 오른쪽에서 캡슐이 쓸 수 있는 자리.
const _leftRoom = 0.24;
const _rightRoom = 0.7;

/// 갈래를 펴느라 넓어져도 되는 그림 폭. 이보다 넓어지면 굽힌다. 수의 까닭은 기록에 없다.
const figureLaneGoal = 5.0;

/// 레인 순열을 모두 재 보는 후보 수 상한. 넘으면 1번이 가운데인 한 차례에서 시작한다.
const _exhaustive = 6;

/// 자리까지 풀어 견주는 차례 수.
const _finalists = 6;

/// 접점: 서는 띠와 이름이 다 들어가는 캡슐 폭(모르면 0).
typedef FigureKnot = ({int band, double width});

/// 갈래 막대. [upper]·[lower]는 위·아래 접점(같으면 고리)이다. 묶음은 [lead]가 대표 갈래이고 대표의 [count]가 막대 수다.
typedef FigureBar = ({int upper, int lower, Set<int> candidates, int lead, int count});

/// 배치 결과. [rowX]는 갈래마다 지나는 줄의 자리, [bandX]는 위 접점부터 아래 접점까지 띠마다의 자리(두 끝은 닿는 자리)다.
/// 고리는 둘 다 내려가는 막대와 올라오는 막대다. [lo]·[hi]는 접점에 닿는 자리의 양 끝이다.
typedef FigurePlacement = ({
  List<List<double>> rowX,
  List<List<double>> bandX,
  List<double> lo,
  List<double> hi,
  double lanes,
  List<FigureCrossing> crossings,
});

/// 두 갈래의 교차. 띠 [band] 바로 위 굽이에서 한 번 만난다.
typedef FigureCrossing = ({int band, int a, int b});

FigurePlacement placeRouteFigure({
  required int candidates,
  required List<FigureKnot> knots,
  required List<FigureBar> bars,
  required List<List<int>> paths,
}) {
  final leads = [for (var b = 0; b < bars.length; b++) if (bars[b].lead == b) b];
  final (_, orders) = _orders(candidates, knots, bars, leads);
  _Solved? best;
  for (final order in orders) {
    final solved = _solve(knots, bars, leads, paths, order);
    if (best == null || solved.cost < best.cost - 1e-9) best = solved;
  }
  final solved = best!;
  final lo = List.filled(knots.length, double.infinity);
  final hi = List.filled(knots.length, double.negativeInfinity);
  void touch(int knot, double x) {
    lo[knot] = math.min(lo[knot], x);
    hi[knot] = math.max(hi[knot], x);
  }

  for (final b in leads) {
    touch(bars[b].upper, solved.bandX[b]!.first);
    touch(bars[b].lower, solved.bandX[b]!.last);
  }
  return (
    rowX: [for (final bar in bars) solved.rowX[bar.lead]!],
    bandX: [for (final bar in bars) solved.bandX[bar.lead]!],
    lo: lo,
    hi: hi,
    lanes: solved.width + 1,
    crossings: solved.crossings,
  );
}

/// 이 띠 나누기에서 가장 적은 교차 수([placeRouteFigure]의 crossings 길이). 자리는 풀지 않는다.
int fewestCrossings({required int candidates, required List<FigureKnot> knots, required List<FigureBar> bars}) =>
    _orders(candidates, knots, bars, [for (var b = 0; b < bars.length; b++) if (bars[b].lead == b) b]).$1;

/// 띠마다의 차례. 접점은 번호 그대로, 지나가는 갈래 b는 −1 − b다.
typedef _Order = List<List<int>>;

/// 줄 하나의 막대: 위 띠와 아래 띠에서의 차례 자리.
typedef _Piece = ({int bar, int up, int down});

final class _Solved {
  _Solved(this.rowX, this.bandX, this.width, this.cost, this.crossings);

  final Map<int, List<double>> rowX;
  final Map<int, List<double>> bandX;
  final double width;
  final double cost;
  final List<FigureCrossing> crossings;
}

int _rowsOf(List<FigureKnot> knots) => knots.fold(0, (most, knot) => math.max(most, knot.band));

/// 줄(띠 r − 1과 r 사이)의 막대. 고리는 없다.
List<_Piece> _pieces(List<FigureKnot> knots, List<FigureBar> bars, List<int> leads, List<Map<int, int>> at, int r) => [
      for (final b in leads)
        if (knots[bars[b].upper].band < r && knots[bars[b].lower].band >= r)
          (
            bar: b,
            up: at[r - 1][knots[bars[b].upper].band == r - 1 ? bars[b].upper : -1 - b]!,
            down: at[r][knots[bars[b].lower].band == r ? bars[b].lower : -1 - b]!,
          ),
    ];

List<Map<int, int>> _index(_Order order) => [
      for (final band in order) {for (final (i, item) in band.indexed) item: i},
    ];

int _crossed(List<_Piece> row) {
  var count = 0;
  for (var i = 0; i < row.length; i++) {
    for (var j = i + 1; j < row.length; j++) {
      if ((row[i].up - row[j].up) * (row[i].down - row[j].down) < 0) count++;
    }
  }
  return count;
}

/// 교차가 가장 적은 차례들(서로 다른 것, [_finalists]까지). 후보마다 집 레인을 주고 띠의 접점·갈래를 지나는 후보 레인의 평균으로
/// 세운 뒤, 이웃한 둘을 바꾸어 교차가 줄면 받는다.
(int, List<_Order>) _orders(int count, List<FigureKnot> knots, List<FigureBar> bars, List<int> leads) {
  final rows = _rowsOf(knots);
  final through = [for (final _ in knots) <int>{}];
  for (final bar in bars) {
    through[bar.upper].addAll(bar.candidates);
    through[bar.lower].addAll(bar.candidates);
  }
  final ofLead = {for (final b in leads) b: {for (final bar in bars) if (bar.lead == b) ...bar.candidates}};
  final items = [
    for (var band = 0; band <= rows; band++)
      [
        for (var k = 0; k < knots.length; k++) if (knots[k].band == band) k,
        for (final b in leads) if (knots[bars[b].upper].band < band && knots[bars[b].lower].band > band) -1 - b,
      ],
  ];
  int crossings(_Order order) {
    final at = _index(order);
    var sum = 0;
    for (var r = 1; r <= rows; r++) {
      sum += _crossed(_pieces(knots, bars, leads, at, r));
    }
    return sum;
  }

  final kept = <String, (int, _Order)>{};
  final tried = <String>{};
  void consider(List<int> lanes) {
    double mean(Set<int> own) => own.map((c) => lanes[c]).reduce((a, b) => a + b) / own.length;
    final order = [
      for (final band in items)
        [...band]..sort((a, b) {
            final x = mean(a < 0 ? ofLead[-1 - a]! : through[a]);
            final y = mean(b < 0 ? ofLead[-1 - b]! : through[b]);
            return x != y ? x.compareTo(y) : a.compareTo(b);
          }),
    ];
    if (!tried.add(order.join('|'))) return;
    var cost = crossings(order);
    for (var better = cost > 0; better;) {
      better = false;
      for (final band in order) {
        for (var i = 0; i + 1 < band.length; i++) {
          final held = band[i];
          band[i] = band[i + 1];
          band[i + 1] = held;
          final now = crossings(order);
          if (now < cost) {
            cost = now;
            better = true;
          } else {
            band[i + 1] = band[i];
            band[i] = held;
          }
        }
      }
    }
    kept.putIfAbsent(order.join('|'), () => (cost, order));
  }

  if (count <= _exhaustive) {
    final lanes = [for (var i = 0; i < count; i++) i];
    void permute(int k) {
      if (k == count) return consider(lanes);
      for (var i = k; i < count; i++) {
        final held = lanes[k];
        lanes[k] = lanes[i];
        lanes[i] = held;
        permute(k + 1);
        lanes[i] = lanes[k];
        lanes[k] = held;
      }
    }

    permute(0);
  } else {
    // 1번을 가운데에 두고 나머지를 차례대로 양옆에
    final lanes = List.filled(count, 0);
    for (final flip in [1, -1]) {
      for (var c = 0; c < count; c++) {
        lanes[c] = flip * (c.isOdd ? -((c + 1) ~/ 2) : (c + 1) ~/ 2);
      }
      consider(lanes);
    }
    consider([for (var c = 0; c < count; c++) c]);
  }
  final least = kept.values.map((k) => k.$1).reduce(math.min);
  return (least, [for (final (cost, order) in kept.values) if (cost == least) order].take(_finalists).toList());
}

/// 차례 하나를 자리로 푼다.
_Solved _solve(List<FigureKnot> knots, List<FigureBar> bars, List<int> leads, List<List<int>> paths, _Order order) {
  final rows = _rowsOf(knots);
  final at = _index(order);
  bool loop(int b) => bars[b].upper == bars[b].lower;
  double extra(int b) => (bars[b].count - 1) * figureBundleGap;
  // 자리 변수: 갈래마다 [위 접점, 줄, 띠, 줄, …, 아래 접점](고리는 내려가는 막대와 올라오는 막대), 접점마다 캡슐의 왼쪽·오른쪽
  final points = <int, List<int>>{};
  var size = 0;
  for (final b in leads) {
    final count = loop(b) ? 2 : 2 * (knots[bars[b].lower].band - knots[bars[b].upper].band) + 1;
    points[b] = [for (var i = 0; i < count; i++) size++];
  }
  final left = [for (final _ in knots) size++];
  final right = [for (final _ in knots) size++];
  // 접점마다 이름 폭 조건의 번호
  final names = <int>[];
  final gaps = _Gaps(size);
  int rowPoint(int b, int r) => points[b]![2 * (r - knots[bars[b].upper].band) - 1];
  int bandPoint(int b, int band) => points[b]![2 * (band - knots[bars[b].upper].band)];

  final crossings = <FigureCrossing>[];
  final uppers = [for (final _ in knots) <int>[]];
  final lowers = [for (final _ in knots) <int>[]];
  for (var r = 1; r <= rows; r++) {
    // 줄의 차례는 위 띠를 따른다. 아래 띠와 어긋난 만큼 아래 굽이에서 교차한다
    final row = _pieces(knots, bars, leads, at, r)
      ..sort((a, b) => a.up != b.up ? a.up - b.up : (a.down != b.down ? a.down - b.down : a.bar - b.bar));
    for (var i = 0; i < row.length; i++) {
      for (var j = i + 1; j < row.length; j++) {
        if ((row[i].up - row[j].up) * (row[i].down - row[j].down) < 0) crossings.add((band: r, a: row[i].bar, b: row[j].bar));
      }
    }
    // 위 접점에서 내려오는 고리는 그 접점의 막대 가운데 맨 오른쪽이다
    final line = <(int, int, int, double)>[
      for (final piece in row) (piece.up, 0, rowPoint(piece.bar, r), (r == knots[bars[piece.bar].upper].band + 1 ? figureLabelGap : figureBarGap) + extra(piece.bar)),
      for (final b in leads)
        if (loop(b) && knots[bars[b].upper].band == r - 1) ...[
          (at[r - 1][bars[b].upper]!, 1 + b, points[b]!.first, figureLoopGap),
          (at[r - 1][bars[b].upper]!, 1 + b, points[b]!.last, figureLabelGap),
        ],
    ];
    final spots = [for (var i = 0; i < line.length; i++) i]
      ..sort((a, b) => line[a].$1 != line[b].$1 ? line[a].$1 - line[b].$1 : (line[a].$2 != line[b].$2 ? line[a].$2 - line[b].$2 : a - b));
    for (var i = 0; i + 1 < spots.length; i++) {
      gaps.add(line[spots[i]].$3, line[spots[i + 1]].$3, line[spots[i]].$4);
    }
    for (final piece in row) {
      if (knots[bars[piece.bar].upper].band == r - 1) lowers[bars[piece.bar].upper].add(piece.bar);
      if (knots[bars[piece.bar].lower].band == r) uppers[bars[piece.bar].lower].add(piece.bar);
    }
  }
  for (var k = 0; k < knots.length; k++) {
    final loops = [for (final b in leads) if (loop(b) && bars[b].upper == k) b];
    for (final own in [
      [for (final b in uppers[k]) (points[b]!.last, extra(b))],
      [
        for (final b in lowers[k]) (points[b]!.first, extra(b)),
        for (final b in loops) ...[(points[b]!.first, 0.0), (points[b]!.last, 0.0)],
      ],
    ]) {
      for (var i = 0; i < own.length; i++) {
        gaps
          ..add(left[k], own[i].$1, figureCapsulePad)
          ..add(own[i].$1, right[k], figureCapsulePad + own[i].$2);
        if (i + 1 < own.length) gaps.add(own[i].$1, own[i + 1].$1, figurePassGap + own[i].$2);
      }
    }
    names.add(gaps.sep.length);
    gaps
      ..add(left[k], right[k], knots[k].width)
      ..low[left[k]] = -_leftRoom
      ..high[right[k]] = _rightRoom;
  }
  for (final (band, items) in order.indexed) {
    for (var i = 0; i + 1 < items.length; i++) {
      final (a, b) = (items[i], items[i + 1]);
      gaps.add(
        a < 0 ? bandPoint(-1 - a, band) : right[a],
        b < 0 ? bandPoint(-1 - b, band) : left[b],
        (a < 0 ? extra(-1 - a) : 0) + (a < 0 && b < 0 ? figurePassGap : (a >= 0 && b >= 0 ? figureCapsuleGap : figureNodeGap)),
      );
    }
  }
  // 이름 폭까지 지키면 상한보다 넓어지는 그림은 이름 자리를 조금씩 줄인다(캡슐의 최소 폭은 닿는 막대가 정한다)
  var limit = gaps.width();
  for (final scale in _nameScales) {
    if (limit + 1 <= figureLaneGoal) break;
    for (var k = 0; k < knots.length; k++) {
      gaps.sep[names[k]] = knots[k].width * scale;
    }
    limit = gaps.width();
  }
  limit = math.max(limit, figureLaneGoal - 1);

  // 펴기: 여러 띠를 지나는 갈래부터 통째로, 안 되면 이웃한 자리끼리. 다음은 후보가 접점을 지나는 자리를 위아래로 맞춘다
  final long = [...leads]..sort((a, b) {
      final d = points[b]!.length - points[a]!.length;
      if (d != 0) return d;
      final x = bars[a].candidates.reduce(math.min), y = bars[b].candidates.reduce(math.min);
      return x != y ? x - y : a - b;
    });
  for (final b in long) {
    if (loop(b)) continue;
    final own = points[b]!;
    if (gaps.merge(own, limit)) continue;
    // 줄과 그 위아래 자리를 먼저 맞추면 굽이가 줄마다 하나로 모인다
    for (var i = 0; i + 1 < own.length; i++) {
      gaps.merge([own[i], own[i + 1]], limit);
    }
  }
  for (final path in paths) {
    for (var i = 0; i + 1 < path.length; i++) {
      final a = bars[path[i]].lead, b = bars[path[i + 1]].lead;
      if (loop(a) || loop(b) || bars[a].lower != bars[b].upper) continue;
      gaps.merge([points[a]!.last, points[b]!.first], limit);
    }
  }
  final links = <(int, int, double)>[
    for (final b in leads)
      for (var i = 0; i + 1 < points[b]!.length; i++) (points[b]![i], points[b]![i + 1], 2),
    for (final path in paths)
      for (var i = 0; i + 1 < path.length; i++)
        if (bars[bars[path[i]].lead].lower == bars[bars[path[i + 1]].lead].upper)
          (points[bars[path[i]].lead]!.last, points[bars[path[i + 1]].lead]!.first, 0.5),
    for (var k = 0; k < knots.length; k++) (left[k], right[k], 0.2),
  ];
  final x = gaps.settle(links);
  var bends = 0;
  var slant = 0.0;
  for (final b in leads) {
    if (loop(b)) continue;
    for (var i = 0; i + 1 < points[b]!.length; i++) {
      final d = (x[points[b]![i]] - x[points[b]![i + 1]]).abs();
      if (d > 0.01) bends++;
      slant += d;
    }
  }
  final width = gaps.width();
  final first = [for (final b in paths.first) x[points[bars[b].lead]![1]]];
  final middle = first.reduce((a, b) => a + b) / first.length;
  final spread = [
    for (var k = 0; k < knots.length; k++) x[right[k]] - x[left[k]],
  ].fold(0.0, (sum, w) => sum + w);
  return _Solved(
    {
      for (final b in leads)
        b: loop(b)
            ? [for (final p in points[b]!) x[p]]
            : [for (var i = 1; i < points[b]!.length; i += 2) x[points[b]![i]]],
    },
    {
      for (final b in leads)
        b: loop(b)
            ? [for (final p in points[b]!) x[p]]
            : [for (var i = 0; i < points[b]!.length; i += 2) x[points[b]![i]]],
    },
    width,
    bends * 4 + slant * 2 + width * 2 + spread * 0.5 + (middle - width / 2).abs() * 0.5,
    crossings,
  );
}

/// 이름 자리를 줄여 보는 차례.
const _nameScales = [0.85, 0.7, 0.5, 0.0];

/// 「a + 간격 ≤ b」 조건들. 자리를 같게 맞춘 변수는 한 무리다.
final class _Gaps {
  _Gaps(this.size)
      : root = [for (var i = 0; i < size; i++) i],
        low = List.filled(size, 0),
        high = List.filled(size, 0);

  final int size;
  List<int> root;
  final from = <int>[];
  final to = <int>[];
  final sep = <double>[];

  /// 첫 자리(0)보다 얼마나 왼쪽까지, 그림 폭보다 얼마나 오른쪽까지 갈 수 있나.
  final List<double> low;
  final List<double> high;

  void add(int a, int b, double gap) {
    from.add(a);
    to.add(b);
    sep.add(gap);
  }

  /// 무리마다 왼쪽 끝부터의 가장 긴 길. 조건이 돌면(함께 풀 수 없으면) null.
  List<double>? _longest({required bool back}) {
    final dist = List.filled(size, 0.0);
    for (var v = 0; v < size; v++) {
      final r = root[v];
      dist[r] = math.max(dist[r], back ? -high[v] : low[v]);
      // 폭 밖 여유가 있는 변수만의 무리는 0보다 왼쪽(오른쪽)일 수 있다
      if (r == v && (back ? high[v] > 0 : low[v] < 0)) dist[r] = back ? -high[v] : low[v];
    }
    final waits = List.filled(size, 0);
    final next = List.generate(size, (_) => <int>[]);
    for (var i = 0; i < from.length; i++) {
      final a = root[back ? to[i] : from[i]];
      final b = root[back ? from[i] : to[i]];
      if (a == b) {
        if (sep[i] > 0) return null;
        continue;
      }
      next[a].add(i);
      waits[b]++;
    }
    final ready = [for (var v = 0; v < size; v++) if (root[v] == v && waits[v] == 0) v];
    var seen = 0;
    while (ready.isNotEmpty) {
      final a = ready.removeLast();
      seen++;
      for (final i in next[a]) {
        final b = root[back ? from[i] : to[i]];
        dist[b] = math.max(dist[b], dist[a] + sep[i]);
        if (--waits[b] == 0) ready.add(b);
      }
    }
    var groups = 0;
    for (var v = 0; v < size; v++) {
      if (root[v] == v) groups++;
    }
    return seen == groups ? dist : null;
  }

  double? _widthOf(List<double>? dist) {
    if (dist == null) return null;
    var most = 0.0;
    for (var v = 0; v < size; v++) {
      most = math.max(most, dist[root[v]] - high[v]);
    }
    return most;
  }

  /// 지금 무리로 풀리는 가장 좁은 폭.
  double width() => _widthOf(_longest(back: false))!;

  /// 변수들을 한 자리로 맞춘다. 풀 수 없거나 폭이 [limit]을 넘으면 그대로 두고 false다.
  bool merge(List<int> variables, double limit) {
    final held = [...root];
    final head = root[variables.first];
    for (final v in variables.skip(1)) {
      final other = root[v];
      if (other == head) continue;
      for (var i = 0; i < size; i++) {
        if (root[i] == other) root[i] = head;
      }
    }
    final now = _widthOf(_longest(back: false));
    if (now != null && now <= limit + 1e-9) return true;
    root = held;
    return false;
  }

  /// 자리를 정한다: 맨 왼쪽 답과 맨 오른쪽 답의 가운데에서 시작해, [links]로 이은 자리끼리 가깝게 조건 안에서 옮긴다.
  List<double> settle(List<(int, int, double)> links) {
    final least = _longest(back: false)!;
    final most = _longest(back: true)!;
    final width = _widthOf(least)!;
    final x = [for (var v = 0; v < size; v++) (least[root[v]] + width - most[root[v]]) / 2];
    for (var round = 0; round < 16; round++) {
      var moved = 0.0;
      for (var g = 0; g < size; g++) {
        if (root[g] != g) continue;
        var pull = 0.0;
        var weight = 0.0;
        for (final (a, b, w) in links) {
          if (root[a] == root[b]) continue;
          if (root[a] == g) {
            pull += w * x[root[b]];
            weight += w;
          } else if (root[b] == g) {
            pull += w * x[root[a]];
            weight += w;
          }
        }
        if (weight == 0) continue;
        var lo = double.negativeInfinity;
        var hi = double.infinity;
        for (var v = 0; v < size; v++) {
          if (root[v] != g) continue;
          lo = math.max(lo, low[v]);
          hi = math.min(hi, width + high[v]);
        }
        for (var i = 0; i < from.length; i++) {
          if (root[from[i]] == g && root[to[i]] != g) hi = math.min(hi, x[root[to[i]]] - sep[i]);
          if (root[to[i]] == g && root[from[i]] != g) lo = math.max(lo, x[root[from[i]]] + sep[i]);
        }
        if (lo > hi) continue;
        final spot = (pull / weight).clamp(lo, hi);
        moved = math.max(moved, (spot - x[g]).abs());
        x[g] = spot;
      }
      if (moved < 0.005) break;
    }
    return [for (var v = 0; v < size; v++) x[root[v]]];
  }
}
