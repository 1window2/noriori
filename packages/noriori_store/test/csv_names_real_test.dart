import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 실제 판으로 내보낸 호환판 CSV 파일의 이름 칸 (DESIGN §10.3). 회사와 노선은 탄 날 그 구간을 맡은 것의 이름이고,
/// 역은 노리츠부시와 같이 그 계통에서 마지막으로 영업한 날의 이름이다. 저장할 때의 이름표는 판이 아는 기록에 쓰지 않는다.
void main() {
  final masterFile = File('../../build/master.sqlite');
  final skip = needsPack([masterFile], '판이 없다');

  Ride ride(String id, String line, String route, String from, String to, String? date) => Ride(
        rideId: RideId(id),
        datasetVersion: 'e',
        createdAt: 1,
        updatedAt: 1,
        deviceId: 'd',
        dateInput: date,
        legs: [
          RideLeg(
            seq: 0,
            lineId: LineId(line),
            routeId: RouteId(route),
            fromNode: NodeId(from),
            toNode: NodeId(to),
            lineLabel: '저장된 노선',
            fromLabel: '저장된 출발',
            toLabel: '저장된 도착',
          ),
        ],
      );

  test('이관된 노선은 탄 날의 회사·노선 이름으로, 날짜 없는 기록은 기록한 노선 이름으로 내보낸다', () async {
    final dir = masterFile.absolute.parent.path;
    final db = UserDb(openDirect(File(':memory:')));
    addTearDown(db.close);
    await db.customStatement("ATTACH 'file:$dir/names.sqlite?mode=ro&immutable=1' AS names");
    await db.customStatement("ATTACH 'file:$dir/master.sqlite?mode=ro&immutable=1' AS master");
    final exporter = CsvExporter(Network(await NetworkReader(db).read()), await PackReader(db).exportNames());
    final rides = [
      ride('jr', 'l_esashi_line', 'r_esashi_line', 'n_goryokaku', 'n_kikonai', '2010-05-01'),
      ride('jnr', 'l_esashi_line', 'r_esashi_line', 'n_goryokaku', 'n_kikonai', '1980-05-01'),
      ride('isaribi', 'l_donan_isaribi_railway_line', 'r_donan_isaribi_railway_line', 'n_goryokaku', 'n_kikonai', '2020-05-01'),
      ride('late', 'l_esashi_line', 'r_esashi_line', 'n_goryokaku', 'n_kikonai', '2020-05-01'),
      ride('undated', 'l_esashi_line', 'r_esashi_line', 'n_goryokaku', 'n_kikonai', null),
      ride('old', 'l_shizuoka_shimizu_line', 'r_shizuoka_shimizu_line', 'n_shin_shizuoka', 'n_kitsunegasaki', '1975-05-01'),
      ride('new', 'l_shizuoka_shimizu_line', 'r_shizuoka_shimizu_line', 'n_shin_shizuoka', 'n_kitsunegasaki', '2020-05-01'),
    ];
    final text = decodeCsvBytes(compatBytes(exporter.compat(rides, today: '2026-12-22')).bytes);
    expect(text.trim().split('\n').map((line) => line.trim()).toList(), [
      '会社名,路線名,乗車開始駅,乗車終了駅,乗車キロ,乗車日',
      'JR北海道,江差線,五稜郭,木古内,37.8,2010-05-01',
      '日本国有鉄道,江差線,五稜郭,木古内,37.8,1980-05-01',
      '道南いさりび鉄道,道南いさりび鉄道線,五稜郭,木古内,37.8,2020-05-01',
      // 넘긴 뒤의 날짜인데 옛 노선으로 남은 기록도 그날 노선으로 적는다
      '道南いさりび鉄道,道南いさりび鉄道線,五稜郭,木古内,37.8,2020-05-01',
      'JR北海道,江差線,五稜郭,木古内,37.8,0000-00-00',
      // 1975년에는 狐ヶ崎ヤングランド前였지만 역 이름은 마지막 영업일의 것이다
      '静岡鉄道,静岡清水線,新静岡,狐ヶ崎,8.3,1975-05-01',
      '静岡鉄道,静岡清水線,新静岡,狐ヶ崎,8.3,2020-05-01',
    ]);
  }, skip: skip);
}
