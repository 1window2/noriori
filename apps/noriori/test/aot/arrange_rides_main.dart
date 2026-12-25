import 'dart:io';

import 'package:noriori/features/record/controller/ride_filter.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';

// arrangeRides의 AOT 확인용 실행 파일. 시험이 아니라 ../arrange_rides_aot_test.dart가 기계어로 컴파일해 경우마다 따로 돌린다.
// Flutter를 불러오지 않는 파일만 쓴다.

/// 1건은 따로 남긴 기록, 3건은 이어 탄 기록 묶음이다. 묶음이 있어야 안쪽 루프(연결 역)가 돈다.
List<RideSummary> _rides() => [
      _ride('single', 'n_a', 'n_b'),
      for (var i = 0; i < 3; i++) _ride('j$i', 'n_$i', 'n_${i + 1}', seq: i),
    ];

RideSummary _ride(String id, String from, String to, {int? seq}) => RideSummary(
      rideId: RideId(id),
      status: ResolveStatus.ok,
      lineLabel: '노선',
      fromLabel: from,
      toLabel: to,
      fromNode: from,
      toNode: to,
      date: '2026-12-01',
      journeyId: seq == null ? null : const RideId('j'),
      journeySeq: seq,
    );

/// 앱처럼 검색어가 있을 때만 내용 있는 색인을 넣는다. 상수 색인 하나만 쓰면 컴파일러가 읽기를 접어 문제의 코드가 나오지 않는다.
RideSearchIndex _index(List<RideSummary> rides) => RideSearchIndex(
      nodes: {for (final ride in rides) ride.rideId: RideNodeIndex(fromNode: ride.fromNode!, toNode: ride.toNode!)},
      nodeNames: {for (final ride in rides) ride.fromNode!: [ride.fromLabel], for (final ride in rides) ride.toNode!: [ride.toLabel]},
    );

void main(List<String> args) {
  final name = args.single;
  final (:rides, :text, :within) = switch (name) {
    'all' => (rides: _rides(), text: '', within: null),
    'station' => (rides: _rides(), text: '', within: {const RideId('j1')}),
    'empty' => (rides: <RideSummary>[], text: '', within: null),
    'text' => (rides: _rides(), text: 'n_2', within: null),
    _ => throw ArgumentError.value(name),
  };
  final arranged = arrangeRides(
    rides,
    RideQuery(text: text),
    tonesOf: (_) => const {},
    index: text.isEmpty ? const RideSearchIndex() : _index(rides),
    today: '2026-12-26',
    within: within,
  );
  stdout.writeln([for (final ride in arranged.rides) ride.rideId.value].join(','));
}
