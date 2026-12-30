import 'dart:io';

import 'package:noriori_core/noriori_core.dart';
import 'package:noriori_store/noriori_store.dart';
import 'package:test/test.dart';

import 'support.dart';

/// 노선 상세의 기록 목록을 앱에 실린 판으로 본다 (DESIGN §6.1): 넘긴 뒤에 탄 기록은 옛 노선으로 적혔어도 그날 노선에만 걸린다.
void main() {
  final master = File('../../apps/noriori/assets/pack/master.sqlite');
  final names = File('../../apps/noriori/assets/pack/names.sqlite');
  final skip = needsPack([master, names], '앱에 실을 판이 없다');

  test('江差線의 기록 목록에 道南いさりび鉄道가 된 뒤의 기록이 섞이지 않는다', () async {
    final dir = Directory.systemTemp.createTempSync('line-rides');
    addTearDown(() => dir.deleteSync(recursive: true));
    final db = UserDb(openDirect(File('${dir.path}/user.sqlite')));
    addTearDown(db.close);
    await db.customStatement("ATTACH 'file:${master.absolute.path}?mode=ro&immutable=1' AS master");
    await db.customStatement("ATTACH 'file:${names.absolute.path}?mode=ro&immutable=1' AS names");
    final store = RecordStore(db, interpreter: RideInterpreter(Network(await NetworkReader(db).read())), now: () => 1000);
    Ride ride(String id, String? date) => Ride(
          rideId: RideId(id),
          datasetVersion: 'e',
          createdAt: 1,
          updatedAt: 1,
          deviceId: 'd',
          dateInput: date,
          legs: const [
            RideLeg(
              seq: 0,
              lineId: LineId('l_esashi_line'),
              routeId: RouteId('r_esashi_line'),
              fromNode: NodeId('n_goryokaku'),
              toNode: NodeId('n_kikonai'),
              lineLabel: '江差線',
              fromLabel: '五稜郭',
              toLabel: '木古内',
            ),
          ],
        );
    await store.apply(Change(before: const [], after: [ride('jr', '2010-05-01'), ride('last', '2016-03-25'), ride('first', '2016-03-26'), ride('late', '2020-05-01')]));
    final queries = RecordQueries(db);
    expect(await queries.watchRideIdsForLine('l_esashi_line').first, {const RideId('jr'), const RideId('last')});
    expect(await queries.watchRideIdsForLine('l_donan_isaribi_railway_line').first, {const RideId('first'), const RideId('late')});
  }, skip: skip);
}
