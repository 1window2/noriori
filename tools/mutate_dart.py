# -*- coding: utf-8 -*-
# 규칙을 하나씩 깨뜨려 Dart 시험이 실패하는지 본다. tools/model_check.py --mutate의 실제 코드판이다
# 안 실패하면 그 규칙을 지키는 시험이 없는 것이다. 파일은 끝나면 원래대로 돌린다
import os,subprocess,sys
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CORE='packages/noriori_core/lib/src/'
STORE='packages/noriori_store/lib/src/'
M=[
 ('updated_at 단조 증가',CORE+'records/change.dart',"  if (previous == null || now > previous) return now;\n  return previous + 1;","  return now;"),
 ('되돌린 새 행은 삭제 표시',CORE+'records/change.dart',"byId[row.id] ?? row.withDeletedAt(now)","byId[row.id] ?? row"),
 ('같은 시각이면 로컬',CORE+'records/merge.dart',"incoming > local","incoming >= local"),
 ('읽지 못한 파일은 지우지 않음',CORE+'backup/rotation.dart',"if (file.readable && file.mergeChangesNothing) {","if (!file.readable || file.mergeChangesNothing) {"),
 ('병합이 무변경일 때만 지움',CORE+'backup/rotation.dart',"if (file.readable && file.mergeChangesNothing) {","if (file.readable) {"),
 ('읽을 수 있는 파일만 셈',CORE+'backup/rotation.dart',"var readable = files.where((f) => f.readable).length;","var readable = files.length;"),
 ('격리 파일이 있으면 멈춤',CORE+'startup/user_db_decision.dart',"  if (quarantinePresent) return UserDbAction.holdRestoreOnly;\n",""),
 ('다른 오류는 손상이 아님',CORE+'startup/user_db_decision.dart',"UserDbUnavailable() => UserDbAction.retryLater,","UserDbUnavailable() => UserDbAction.quarantine,"),
 ('지원 스키마만 고름',CORE+'pack/pack_choice.dart',"    if (pack.schemaVersion != supportedSchema) continue;\n",""),
 ('한 기록의 실패 격리',CORE+'records/derived.dart',"  } on Object {\n    return const RideDerived.error();\n  }","  } on Never {\n    return const RideDerived.error();\n  }"),
 ('검사는 읽기 전용',STORE+'startup/user_db_file.dart',"s3.OpenMode.readOnly","s3.OpenMode.readWrite"),
 ('-wal까지 격리',STORE+'startup/user_db_file.dart',"sidecars = ['-wal', '-shm', '']","sidecars = ['']"),
 ('사본 임시 파일 먼저 삭제',STORE+'startup/user_db_file.dart',"    if (temp.existsSync()) temp.deleteSync();\n",""),
 ('사본을 남김',STORE+'startup/cold_start.dart',"      file.copyBeforeMigration(fromVersion);\n",""),
 ('버전을 같은 트랜잭션에',STORE+'db/user_db.dart',"          await _dropCaches(m);\n          await _writeVersion(to);\n","          await _dropCaches(m);\n"),
 ('마이그레이션 때 캐시를 비움',STORE+'db/user_db.dart',"          await _dropCaches(m);\n",""),
 ('병합은 시각을 지킴',STORE+'records/record_store.dart',"              stamps.put(row);\n              _write(batch, row);","              stamps.put(row);\n              _write(batch, row.stamped(at));"),
 ('삭제한 기록의 캐시 제거',STORE+'records/record_store.dart',"    if (ride.isDeleted) return _caches.clearRide(batch, ride.id);\n",""),
 ('옛 구간 제거',STORE+'records/record_store.dart',"    batch.deleteWhere(_db.rideLegTable, (t) => t.rideId.equals(ride.id));\n",""),
 ('백업을 다시 읽어 확인',STORE+'backup/auto_backup.dart',"      if (await folder.read(name) == text) return true;\n      await folder.delete(name);\n      return false;\n","      return true;\n"),
 ('쓰지 못하면 지우지 않음',STORE+'backup/auto_backup.dart',"    if (!written) {\n","    if (false) {\n"),
 ('새 스키마 파일은 읽지 못함',STORE+'backup/auto_backup.dart',"      if (restorePath(header: header, appVersion: appUserVersion) == RestorePath.refuse) {\n        return null;\n      }\n",""),
 ('깨진 판은 버림',STORE+'pack/pack_folder.dart',"      if ((choice.fromAssets || await _folderTrusted(pack, bundled: bundled, assetSigned: bundledSignature != null)) && _isIntact(pack)) return pack;\n      pack.directory.deleteSync(recursive: true);\n","      return pack;\n"),
 ('내려받은 판은 서명 필수',STORE+'pack/pack_folder.dart',"    if (!signature.existsSync()) return bundledCopy;","    if (!signature.existsSync()) return true;"),
 ('공개 키 없으면 서명 판 거부',STORE+'pack/pack_folder.dart',"    if (publicKeys.isEmpty) return false;","    if (publicKeys.isEmpty) return true;"),
 ('서명 있는 자산 판은 서명 필수',STORE+'pack/pack_folder.dart',"    final bundledCopy = !assetSigned && pack.edition == bundled.edition && pack.manifest.sameFiles(bundled);","    final bundledCopy = pack.edition == bundled.edition && pack.manifest.sameFiles(bundled);"),
 ('본 최고 판보다 낮은 판 거부',STORE+'pack/pack_downloader.dart',"    if (seen != null && compareEditions(manifest.edition, seen) < 0) {","    if (false) {"),
 ('팩 묶음 크기 상한',STORE+'pack/pack_downloader.dart',"        if (size > limit) {","        if (false) {"),
 ('팩 공간은 묶음과 풀린 파일',STORE+'pack/pack_downloader.dart',"final needed = archiveLimit + total + _spareBytes;","final needed = total + _spareBytes;"),
 ('팩 묶음 이름 검사(zip slip)',STORE+'pack/pack_unzip.dart',"        if (unsafeEntryName(entry.name)) throw","        if (false) throw"),
 ('팩 묶음 같은 이름 두 번 거부',STORE+'pack/pack_unzip.dart',"        if (found.containsKey(entry.name)) throw","        if (false) throw"),
 ('팩 묶음 빠진 파일 거부',STORE+'pack/pack_unzip.dart',"      if (missing.isNotEmpty) throw","      if (false) throw"),
 ('팩 묶음 선언 크기 넘으면 즉시 멈춤(zip bomb)',STORE+'pack/pack_unzip.dart',"      if (written > want.size) throw","      if (false) throw"),
 ('팩 묶음 해시 확인',STORE+'pack/pack_unzip.dart',"    if (digest.value.toString() != want.sha256) throw","    if (false) throw"),
 ('자산 해시 확인',STORE+'pack/pack_folder.dart',"      if (sha256.convert(bytes).toString() != expected.sha256) {","      if (false) {"),
 ('분모는 normal 단위만',CORE+'score/scorer.dart',"  if (!unit.normal) return false;\n",""),
 ('연도 기준은 그해 말까지 끝난 기록',CORE+'score/scorer.dart',"effectiveHi != null && effectiveHi.compareTo('$year-12-31') <= 0","true"),
 ('완주율 표시는 내림',CORE+'score/scorer.dart',"numMeters * 1000 ~/ denMeters","(numMeters * 1000 / denMeters).round()"),
 ('하루로 정한 날짜가 as_of를 이김',CORE+'network/route_resolver.dart',"date != null && date.isDay ? date : (asOf ?? date)","asOf ?? date"),
 ('그날 경로가 없으면 날짜 모름',CORE+'network/route_resolver.dart',"      demoted = true;\n",""),
 ('그날 노선으로 맞춤',CORE+'network/route_resolver.dart',"(byLine[_lineOn(edge, line, date)] ??= []).add(edge);","(byLine[line] ??= []).add(edge);"),
 ('영업 중단은 탈 수 없음',CORE+'network/network.dart',"      LifeState.suspended => Usable.suspended,\n      LifeState.offSeason => Usable.offSeason,\n      LifeState.maybeSuspended => Usable.maybe,\n      LifeState.before || LifeState.closed => Usable.no,\n      _ when attr == null","      LifeState.suspended => Usable.ok,\n      LifeState.offSeason => Usable.offSeason,\n      LifeState.maybeSuspended => Usable.maybe,\n      LifeState.before || LifeState.closed => Usable.no,\n      _ when attr == null"),
 ('이관 전 역은 앞 노선으로',CORE+'network/selector.dart',"if (savedAs != null) (state, selectable) = _savedState(savedAs, around, day);",""),
 ('유효 범위는 승하차역까지',CORE+'network/ride_interpreter.dart',"      cap(_latestEnd(stops.map((stop) => stop.period)));\n",""),
 ('검색 가나 정규화',CORE+'name/name_lookup.dart',"if (code >= 0x30A1 && code <= 0x30F6) code -= 0x60;\n",""),
 ('바뀐 것이 없으면 쓰지 않음',STORE+'backup/auto_backup.dart',"      if (file.contents.sameAs(contents)) heldAt = file.header.exportedAt;\n",""),
 ('빈 DB는 쓰지 않음',STORE+'backup/auto_backup.dart',"if (heldAt != null || contents.rowCount == 0) {","if (heldAt != null) {"),
 ('앱보다 새 파일은 복원 거부',STORE+'backup/backup_restore.dart',"    if (inspected.state != CandidateState.ready) return RestoreRefused(inspected.state);\n",""),
 ('닫아도 격리 파일을 지우지 않음',STORE+'startup/user_db_file.dart',"entry.renameSync(p.join(_closed.path, p.basename(entry.path)));","entry.deleteSync(recursive: true);"),
 ('격리 이름이 겹쳐도 덮어쓰지 않음',STORE+'startup/user_db_file.dart',"for (var i = 1; dir.existsSync(); i++) {","for (var i = 1; false; i++) {"),
 ('복원 세션만 격리를 넘어감',STORE+'startup/cold_start.dart',"quarantinePresent: !restoring && file.hasQuarantine","quarantinePresent: file.hasQuarantine"),
 ('사본은 하나만',STORE+'startup/cold_start.dart',"      file.pruneCopies(keep: fromVersion);\n",""),
 ('공간 부족을 구분',STORE+'startup/cold_start.dart',"static const _noSpaceCodes = {28, 69, 122};","static const _noSpaceCodes = {29, 69, 122};"),
 ('폐선은 마지막 소유자에게',CORE+'score/browse_tree.dart',"if (held == null || _end(attr).compareTo(_end(held)) > 0) last[unit] = attr;","last[unit] = attr;"),
 ('현행 구간은 폐선이 아님',CORE+'score/browse_tree.dart',"    if (unitCounts(unit, const BasisCurrent(), today: today)) continue;\n",""),
 ('현행은 오늘의 소속으로',CORE+'score/browse_tree.dart',"    if (stateOfPeriod(day, attr.period) != PeriodState.yes) continue;\n",""),
 ('탄 구간이 있으면 0%가 아님',CORE+'score/score_format.dart',"  if (hundredths > 0) return '0.0$hundredths%';\n  return '<0.01%';","  return '0%';"),
 ('표시는 내림',CORE+'score/score_format.dart',"final tenths = numerator * 1000 ~/ denominator;","final tenths = (numerator * 1000 / denominator).round();"),
 ('100%는 다 탔을 때만',CORE+'score/score_format.dart',"  if (numerator >= denominator) return '100%';\n",""),
 ('이어진 구간은 합침',CORE+'score/line_strip.dart',"if (segments.isNotEmpty && segments.last.to == at) {","if (segments.isEmpty) {"),
 ('띠는 그 줄의 구간만',CORE+'score/line_strip.dart',"if (!line.edgeIds.contains(edge) || !seen.add(edge)) continue;","if (!seen.add(edge)) continue;"),
 ('숨은 역 사이도 다 타야',CORE+'network/selector.dart',"return inside.every((open) => open);","return inside.any((open) => open);"),
 ('이미 탄 구간은 새 구간이 아님',CORE+'score/ride_preview.dart',"if (unit != null && unit.normal && !hits.containsKey(unit.n)) fresh[unit.n] = unit;","if (unit != null) fresh[unit.n] = unit;"),
 ('현 경계는 나눠 셈',CORE+'score/pref_scores.dart',"den[pref] = (den[pref] ?? 0) + meters;","den[pref] = (den[pref] ?? 0) + unit.meters;"),
 ('곧 완주에 다 탄 노선 없음',CORE+'score/browse_tree.dart',"if (!line.outside && line.score.started && !line.score.complete) line,","if (!line.outside && line.score.started) line,"),
 ('순환 방향은 파일 거리로',CORE+'importing/csv_import.dart',"final ring = route.closed && row.meters != null;","final ring = route.closed && row.meters == null;"),
 ('가져온 끝은 통과',CORE+'importing/csv_import.dart',"    fromAlighted: alighted,\n    toAlighted: alighted,\n    importSource","    importSource"),
 ('지운 기록은 저절로 안 살아남',CORE+'importing/csv_import.dart',"true => ImportState.deleted,","true => ImportState.fresh,"),
 ('같은 행은 따로 센다',CORE+'importing/csv_import.dart',"final occurrence = seen[key] = (seen[key] ?? 0) + 1;","final occurrence = seen[key] = 1;"),
 ('거리 차이는 0.1km 단위',CORE+'importing/csv_import.dart',"return (matched.meters + 50) ~/ 100 != (file + 50) ~/ 100;","return false;"),
 ('날짜 모름 표시를 읽음',CORE+'importing/noritsubushi_csv.dart',"fields[5].trim() == _noDate ? null : parseDateInput(fields[5])","parseDateInput(fields[5])"),
 ('깨진 행을 버리지 않음',CORE+'importing/noritsubushi_csv.dart',"      broken.add(record.raw);\n",""),
 ('CP932 뒤 바이트 표',CORE+'importing/cp932.dart',"if (byte >= 0x80 && byte <= 0xFC) return byte - 0x80 + 63;","if (byte >= 0x80 && byte <= 0xFC) return byte - 0x80 + 64;"),
 ('내용 ID는 판 5',STORE+'records/content_id.dart',"bytes[6] = 0x50 | (bytes[6] & 0x0f);","bytes[6] = 0x40 | (bytes[6] & 0x0f);"),
 ('맡은 회사를 모두 표시',CORE+'network/network.dart',"if (running.isNotEmpty) return running.toList();","if (running.isNotEmpty) return [running.first];"),
 ('끝난 노선은 마지막 회사',CORE+'network/network.dart',"return [?attrAtEnd(rows, latest: true)?.operatorId];","return [?attrAtEnd(rows, latest: false)?.operatorId];"),
 ('두 회사 노선은 하나로 셈',CORE+'score/browse_tree.dart',"int get lineCount => _byLine.length;","int get lineCount => lines.length;"),
 ('캐시 키 비교',STORE+'records/cache_rebuild.dart',"    if (state != null && state.edition == edition && state.appBuild == appBuild) {\n      return false;\n    }\n","    if (state != null) return false;\n"),
 ('-wal을 본체보다 먼저 옮김',STORE+'startup/user_db_file.dart',"sidecars = ['-wal', '-shm', '']","sidecars = ['', '-wal', '-shm']"),
 ('데이터 페이지 손상을 찾음',STORE+'startup/user_db_file.dart',"      if (verdict != 'ok') return const UserDbCorrupt();\n",""),
 ('세션 중 손상은 격리',STORE+'startup/cold_start.dart',"      if (_isCorrupt(e)) {","      if (false) {"),
 ('드리프트가 싼 오류를 푼다',STORE+'startup/cold_start.dart',"error is DriftRemoteException ? error.remoteCause : error","error"),
 ('앞선 형식은 거부',CORE+'backup/backup_envelope.dart',"  if (header.format > BackupHeader.currentFormat) return RestorePath.refuse;\n",""),
 ('앞선 형식은 해석 안 함',CORE+'backup/backup_codec.dart',"    if (header.format > BackupHeader.currentFormat) {","    if (false) {"),
 ('다른 앱 파일은 없는 파일',STORE+'backup/auto_backup.dart',"      if (!isOurBackup(other, text)) continue;\n",""),
 ('복원 목록에도 다른 앱 파일 없음',STORE+'backup/backup_restore.dart',"if (isOurBackup(name, text)) found.add(_inspect(name, text));","found.add(_inspect(name, text));"),
 ('분모 밖은 저장 전 값에 없음',CORE+'score/ride_preview.dart',"unit != null && unit.normal && !hits","unit != null && !hits"),
 ('범위 날짜는 입력 노선 유지',CORE+'network/route_resolver.dart',"return mine ? line : attr.lineId;","return attr.lineId;"),
 ('범위 날짜는 연결과 겹침으로 판단',CORE+'date/period.dart',"  if (_lt(hi, p.fromLo)) return PeriodState.before;","  if (_lt(lo, p.fromLo)) return PeriodState.before;"),
 ('유효 범위가 비면 날짜 모름',CORE+'network/ride_interpreter.dart',"    if (dated != null && !_fits(ride, dated, expansions)) dated = null;\n",""),
 ('leg 경계는 통과',CORE+'network/ride_interpreter.dart',"final alighted = ((first && ride.fromAlighted) ||","final alighted = ((at == path.length - 1 || first && ride.fromAlighted) ||"),
 ('구조상 서지 않는 끝은 통과',CORE+'network/ride_interpreter.dart',") &&\n            _endOk(expansion, route, node);",");"),
 ('경계 정차는 방향을 봄',CORE+'network/network.dart',"    if (direction == null || departing == null) return true;\n","    return true;\n"),
 ('통과 고정은 같은 노드만',CORE+'network/journey_boundary.dart',"  if (x == y) {\n    final (:arrive, :depart)","  if (true) {\n    final (:arrive, :depart)"),
 ('경계 기본값은 켜짐',CORE+'network/journey_boundary.dart',"    if (kind == BoundaryKind.via) return viaChange;\n    return true;\n","    if (kind == BoundaryKind.via) return viaChange;\n    return !through;\n"),
 ('경유 경계 처음 값은 여기서 환승',CORE+'network/journey_boundary.dart',"    if (kind == BoundaryKind.via) return viaChange;\n","    if (kind == BoundaryKind.via) return true;\n"),
 ('같은 계통 다시 타기는 경유 노드에서만',CORE+'network/journey_finder.dart',"viaChange[layer] && via[layer].contains(place.node) && rules.arrives","viaChange[layer] && rules.arrives"),
 ('갈아타지 않는 경유는 지나며 층을 올림',CORE+'network/journey_finder.dart',"(changing || !viaChange[layer])","(changing)"),
 ('경유역 되짚기는 환승 무게',CORE+'network/journey_finder.dart',"        turn\n            ? (","        false\n            ? ("),
 ('계통 가운데 되짚기는 막 지난 경유역에서만',CORE+'network/journey_finder.dart',"      if (turn && !passed) continue;\n","      if (turn) continue;\n"),
 ('같은 계통이 이어질 때만 경유로 쪼갬',CORE+'network/journey_finder.dart',"if (pending != null && legs.last.routeId == first.route) {","if (pending != null) {"),
 ('닫힌 계통 후보는 방향을 실음',CORE+'network/journey_finder.dart',"const [null, seqUp, seqDown]","const [null]"),
 ('동률이면 운행계통 이음이 많은 길',CORE+'network/journey_finder.dart',"  _CostKind.first => (t.weighted, t.stale, t.joins, t.shink),","  _CostKind.first => (t.weighted, t.stale, 0, t.shink),"),
 ('新幹線 줄기는 거리 상한 안',CORE+'network/journey_finder.dart',"      if (cap != null && tally.alt > cap) return;\n",""),
 ('날짜가 있으면 다른 후보도 운휴 제외',CORE+'network/journey_choices.dart',"    final allow = !first.dated;","    final allow = true;"),
 ('근소한 변형은 후보가 아님',CORE+'network/journey_choices.dart',"      if (own < nearOwnMeters && own < total * nearOwnShare) return false;\n",""),
 ('역 묶음 다시 지나기는 후보가 아님',CORE+'network/journey_choices.dart',"    if (_revisits(network, journey)) return false;\n",""),
 ('新幹線 승격은 첫 후보 100 km 이상만',CORE+'network/journey_choices.dart',"    if (first.meters < preferMinMeters || trunk.pathKey == first.pathKey) return false;","    if (trunk.pathKey == first.pathKey) return false;"),
 ('新幹線 승격은 추정 시간 30분 단축부터',CORE+'network/journey_choices.dart',"    return estimatedMinutes(network, first) - estimatedMinutes(network, trunk) >= preferMinutes;","    return true;"),
 ('올릴 수 있는 新幹線 줄기는 시간 무게로 찾는다',CORE+'network/journey_choices.dart',"first.meters < preferMinMeters ? _CostKind.trunk : _CostKind.timedTrunk;","_CostKind.trunk;"),
 ('조합은 우회 상한 안만',CORE+'network/journey_choices.dart',"  if (found.cost > _Pick(network, first).trunkCap) return const ComboCheck.failed(ComboFailure.detour);\n",""),
 ('조합은 같은 역 두 번 지나지 않음',CORE+'network/journey_choices.dart',"      if (!seen.add(g)) return ComboCheck.failed(ComboFailure.revisit, g);\n",""),
 ('경로 그림은 노드에서만 갈래를 바꿔 잇는다',CORE+'network/route_tree.dart',"                if ((knot.via || knot.end || halts[2 * y]) && !been.contains(tailOf(y)) && meets(here, y)) y,","                if (!been.contains(tailOf(y)) && meets(here, y)) y,"),
 ('경로 그림의 조합은 걷는 쌍만 건넌다',CORE+'network/route_tree.dart'," && meets(here, y)) y,",") y,"),
 ('법적 노선도 기본 계통',CORE+'network/leg_marks.dart',"      if (!own.any((s) => sameNamed.exact[s] == line)) own.add('\\u0000$line');\n",""),
 ('넓은 계통은 구간 이름이 되지 않음',CORE+'network/leg_marks.dart',"        if (!marks.wide(s) && covers(s, routeId, edges)) s,","        if (covers(s, routeId, edges)) s,"),
 ('고리 계통은 폐지가 아님',CORE+'network/leg_marks.dart',"            if (day != null || !edition.period.ended) edition,","            if (!found.closed && (day != null || !edition.period.ended)) edition,"),
 ('사용자가 내림을 켠 경계는 계통 묶기가 넘지 않음',CORE+'network/leg_marks.dart',"      !(touched.contains(b) && b < alighted.length && alighted[b]);","      true;"),
 ('구간 나누기는 같은 계통 조각에 고른 계통을 남김',CORE+'network/ride_cut.dart',"shownServiceId: sameRoute ? leg.shownServiceId : null","shownServiceId: null"),
 ('갈아타지 않은 경유는 저장 때 붙임',CORE+'records/journey_pair.dart',"  if (viaSplits.any((split) => split.glue && !alight[split.boundary])) {","  if (false) {"),
 ('이관 이음매 경계는 처음 꺼짐',CORE+'network/journey_boundary.dart',"    if (seam != null) return false;\n",""),
 ('길찾기는 그날 주인 노선만',CORE+'network/journey_finder.dart',"      final state = network.edgeOwned(route, hop.edge, day);\n      final suspended","      final state = network.edgeUsable(route, hop.edge, day);\n      final suspended"),
 ('이음매는 앞날 사슬로 소급하지 않음',CORE+'network/journey_finder.dart',"          if (!handed(h1.edge) || !handed(h2.edge)) continue;\n",""),
 ('막 탄 자리에서 다시 갈아타지 않음',CORE+'network/journey_finder.dart',"    if (step.fresh) continue;\n",""),
 ('쉬는 노드에서 갈아타지 않음',CORE+'network/journey_finder.dart',"!identical(a.place, b.place) ? stands(a) && stands(b) : !idle(a) && !idle(b);","true;"),
 ('날짜 모름 ①½은 함께 선 마지막 날',CORE+'network/journey_finder.dart',"    if (half != null) return half.journey;\n",""),
 ('화면 노선은 구간 한정 소속',CORE+'network/ride_interpreter.dart',"shownLineId: shown == leg.lineId ? null : LineId(shown),","shownLineId: null,"),
 ('요약 이름 날은 목록과 같음',CORE+'records/journey_pair.dart',"final day = derived.effectiveHi ?? (journey.dated ? journey.day?.hi : null);","final day = journey.dated ? journey.day?.hi : null;"),
 ('역의 노선: 그날 서면 stops',CORE+'network/station_lines.dart',"          kind = StationLineKind.stops;","          kind = StationLineKind.notHere;"),
 ('같은 노선 구간은 한 기록',CORE+'records/journey_pair.dart',"final merge = i < legs.length && legs[i].lineId == legs[i - 1].lineId && legs[i].from == legs[i - 1].to;","final merge = false;"),
 ('이웃이 둘이면 바꾸지 않음',CORE+'records/journey_pair.dart',"return found.length == 1 ? found.single : null;","return found.isEmpty ? null : found.first;"),
 ('한 바퀴는 고른 역에서',CORE+'network/route_resolver.dart',"final at = nodes.indexOf(start);","final at = 0;"),
 ('한 바퀴는 방향을 따름',CORE+'network/route_resolver.dart',"if (direction != seqDown) return turned;","return turned;"),
 ('이번 달에서 날짜 모름 제외',CORE+'score/pref_scores.dart',"if (!hits.containsKey(unit.n) || undated.contains(unit.n)) continue;","if (!hits.containsKey(unit.n)) continue;"),
 ('없는 달은 형식 오류',CORE+'date/date_span.dart',"      if (int.parse(mm) case < 1 || > 12) throw FormatException('달이 아니다', raw);\n",""),
 ('환승 번호는 둘 이상일 때',CORE+'network/display_rules.dart',"number: kinds.length > 1 ? at + 1 : null,","number: at + 1,"),
 ('같은 회사 먼저',CORE+'network/display_rules.dart',"return (sameCompany(other, lineId, day: end.compareTo(day) < 0 ? end : day) ? 0 : 2) + (item.gone ? 1 : 0);","return item.gone ? 1 : 0;"),
 ('이어받은 노선은 이름만',CORE+'network/display_rules.dart',"        ..addAll(earlier)\n        ..addAll(pieces);","        ..addAll(pieces);"),
 ('열람 전용은 체크박스를 따름',CORE+'network/display_rules.dart',"    final archive = options.showClosed && options.showArchive;\n    bool early(SelectorLink link)","    const archive = true;\n    bool early(SelectorLink link)"),
 ('폐역을 끄면 숨김',CORE+'network/display_rules.dart',"if ((options.showClosed || !_isGoneStop(row) || branch(row)) &&","if ((true) &&"),
 ('현행 분기 폐역은 남김',CORE+'network/display_rules.dart',"(options.showClosed || !_isGoneStop(row) || branch(row))","(options.showClosed || !_isGoneStop(row))"),
 ('역 사이 분기는 어깨가 없음',CORE+'network/display_rules.dart',"final downs = inner.where((item) => item.link.side != 'up' && !item.link.midway).toList();","final downs = inner.where((item) => item.link.side != 'up').toList();"),
 ('식별 색은 그날 행이 먼저',CORE+'network/route_marks.dart',"      if (state == PeriodState.yes) return row;\n",""),
 ('바뀐 날이 불확실하면 기호 없이 색만',CORE+'network/route_marks.dart',"    return maybe == null ? null : _colorOnly(maybe);","    return maybe;"),
 ('정차 행이 끝난 분기점도 선로 연결을 봄',CORE+'network/journey_boundary.dart',"    return open.isEmpty ? {for (final stop in rows) stop.seq} : open;","    return open;"),
 ('고리가 되기 전 판은 고리로 돌지 않음',CORE+'network/service_splitter.dart',"service.closed && stops.length > 1 && network.sameStation(stops.first.node, stops.last.node);","service.closed;"),
 ('한 방향 고리는 한쪽으로만 돔',CORE+'network/service_splitter.dart',"      if (!_passes(stops[at + 1], stops[at], routeOf, stops.last.part, date)) return const [true];\n",""),
 ('한 방향 칸을 거스르면 돌아가는 길',CORE+'network/service_splitter.dart',"    if (!refused) return straight;","    return straight;"),
 ('화면에 없는 점도 부분이 바뀌면 남김',CORE+'network/service_splitter.dart',"        if (!shown && !joint) continue;","        if (!shown) continue;"),
 ('역 배지는 그 역에 서는 계통만',CORE+'network/station_services.dart',"        if (!stop.halts) continue;\n",""),
 ('역 배지에서 넓은 계통 뺌',CORE+'network/station_services.dart',"      if (!rows.wide(id)) (id: id,","      if (true) (id: id,"),
 ('역 배지는 노선과 이름이 같은 계통 먼저',CORE+'network/station_services.dart',"    if (a.twin != b.twin) return a.twin ? -1 : 1;\n",""),
 ('흐린 역 줄은 마지막으로 선 날',CORE+'network/station_services.dart',"  return dayBefore(latest!);","  return latest;"),
 ('노선 이름에는 그 노선의 기호 그림',CORE+'network/leg_marks.dart',"          emblem: own?.emblem,\n",""),
 ('계통 이름에는 그 계통의 기호 그림',CORE+'network/leg_marks.dart',"            emblem: badge?.emblem,\n",""),
 ('기호 그림은 구간의 행들이 같은 그림일 때만',CORE+'network/route_marks.dart',"emblem: emblems.length == 1 ? emblems.single : null","emblem: emblems.nonNulls.firstOrNull"),
 ('식별 색 구간 행이 노선 전체 행보다 먼저',CORE+'network/route_marks.dart',"    if (span == null || sections.isEmpty) return [whole];","    return [whole];"),
 ('계통은 타고 내리는 역에 서야 함',CORE+'network/leg_marks.dart',"      if ((boardFree || cover.halts(edition, legs[lo].from)) &&\n          (alightFree || cover.halts(edition, legs[hi].to)) &&\n          [","      if (["),
 ('계속 탄 경계는 지나기만 해도 됨',CORE+'network/leg_marks.dart',"  final alightFree = hi + 1 < legs.length && !alightAt(hi);","  const alightFree = false;"),
 ('자동 이름도 두 끝에 서야 함',CORE+'network/leg_marks.dart',"    common!.removeWhere((s) => !s.startsWith('\\u0000') && !surelyCovered(on, _boards(network, journey, cover, s, (lo, hi), alightAt)));\n",""),
 ('정차역 목록이 없으면 덮음만으로',CORE+'network/leg_marks.dart',"      edition.stops == null || edition.halts(node) || network.stationNodes(node).any(edition.halts);","      edition.stops != null && (edition.halts(node) || network.stationNodes(node).any(edition.halts));"),
 ('불확실한 계통은 배지·이름에 쓰지 않음',CORE+'network/leg_marks.dart',"if (surelyCovered(on, cover.periods(s, legs[i].routeId, legEdges[i]))) s","s"),
 ('불확실한 계통은 고를 거리에 그 사실을 적음',CORE+'network/leg_marks.dart',"final maybe = !surelyCovered(on, periods);","const maybe = false;"),
 ('운행 시기 불확실: 민영화 앞은 적음',CORE+'network/leg_marks.dart',"later(later(_jrStart, cover.settledFrom(edition)), day.lo)","later(cover.settledFrom(edition), day.lo)"),
 ('운행 시기 불확실: 경로의 선로가 바뀌기 전은 적음',CORE+'network/leg_marks.dart',"later(later(_jrStart, cover.settledFrom(edition)), day.lo)","later(_jrStart, day.lo)"),
 ('운행 시기 불확실: 시작의 하한이 있으면 적음',CORE+'network/leg_marks.dart',"        edition.period.startUnknown &&\n        !edition.period.ended &&","        !edition.period.ended &&"),
 ('운행 시기 불확실: 끝난 판은 적음',CORE+'network/leg_marks.dart',"        !edition.period.ended &&\n        periods","        periods"),
 ('법적 노선을 되풀이하는 계통은 고를 거리에서 뺌',CORE+'network/leg_marks.dart',"  if (line == null) return false;\n  final (lo, hi) = reach;","  if (line != '') return false;\n  final (lo, hi) = reach;"),
 ('다른 노선으로 이어지는 되풀이 계통은 남김',CORE+'network/leg_marks.dart',"  if ([for (var i = lo; i <= hi; i++) journey.legs[i].lineId].any((id) => id != line)) return false;\n",""),
 ('제 기호·색이 있는 되풀이 계통은 남김',CORE+'network/leg_marks.dart',"  return own.every((row) =>","  return own.isEmpty || own.every((_) => true) || own.every((row) =>"),
 ('바뀐 날이 범위면 판을 잇지 않음',CORE+'date/period.dart',"run != null && follows(run, p) == Sure.yes;","run != null && follows(run, p) != Sure.no;"),
 ('확실한 날이 없는 판은 날짜를 몰라도 불확실',CORE+'date/period.dart',"  if (date == null) return rows.any(everSure);","  if (date == null) return rows.isNotEmpty;"),
 ('같은 역의 다른 노드는 다음 정차역까지 맞아야 직통',CORE+'network/journey_boundary.dart',"(net.sameStation(mine, theirs) && r.nextStop != null && ok(r))","net.sameStation(mine, theirs)"),
 ('기호는 구간 전체를 덮을 때만',CORE+'network/route_marks.dart',"      if (!layers.any((cells) => cells[cells.length == 1 ? 0 : i]?.code == code)) return null;\n",""),
 ('계통 색은 구간 전체의 색일 때만',CORE+'network/route_marks.dart',"    return (colors.length == 1 ? colors.single : null) ?? service(serviceId, day: day)?.color;","    return colors.nonNulls.firstOrNull;"),
 ('경로 그림: 갈래와 캡슐은 닿지 않는 캡슐 앞에서 비킴',CORE+'network/route_figure_layout.dart',"(a >= 0 && b >= 0 ? figureCapsuleGap : figureNodeGap)","-9"),
 ('경로 그림: 갈아타는 역도 한 번만 그림',CORE+'network/route_tree.dart',"      if (drawn[g]! > 1) again =","      if (drawn[g]! > 99) again ="),
 ('경로 그림: 교차가 가장 적은 차례만',CORE+'network/route_figure_layout.dart',"if (cost == least) order].take","if (true) order].take"),
 ('왕복은 똑같이 펼쳐질 때만',CORE+'records/journey_way_back.dart',"  return differs ? other : null;","  return null;"),
 ('왕복은 돌아오는 방향의 한 방향 칸을 막음',CORE+'records/journey_way_back.dart',"      if (path.reason == ExpandReason.oneWay) return (block: WayBackBlock.oneWay, node: null);\n",""),
 ('왕복은 고리의 도는 방향을 바꿈',CORE+'records/journey_way_back.dart',"{ seqUp => seqDown, seqDown => seqUp, final other => other }","{ final other => other }"),
 ('계통으로 찾기: 구간에 고른 계통도',CORE+'records/ride_services.dart',"?ride.serviceId?.value, for (final leg in ride.legs) ?leg.shownServiceId","?ride.serviceId?.value"),
 ('계통으로 찾기: 노선과 이름이 같은 계통은 스스로 붙지 않음',CORE+'records/ride_services.dart'," when !sameNamed.exact.containsKey(serviceId)",""),
 ('묶음 모양: 같은 차례만 겹침',CORE+'records/journey_shape.dart',"      } else if (split) {\n        return JourneyShape(JourneyShapeKind.overlap, b);\n",""),
 ('묶음 모양: 나누기 조각은 겹침이 아님',CORE+'records/journey_shape.dart',"    final joined = groupOf(x) == groupOf(y) || (!split && (walks?.call(x, y) ?? false));","    final joined = (groupOf(x) == groupOf(y) && !split) || (!split && (walks?.call(x, y) ?? false));"),
 ('묶음 모양: 걷는 쌍은 이어진 것',CORE+'records/journey_shape.dart',"    final joined = groupOf(x) == groupOf(y) || (!split && (walks?.call(x, y) ?? false));","    final joined = groupOf(x) == groupOf(y);"),
 ('묶음 모양: 같은 차례의 조각은 걷지 않음',CORE+'records/journey_shape.dart',"    final joined = groupOf(x) == groupOf(y) || (!split && (walks?.call(x, y) ?? false));","    final joined = groupOf(x) == groupOf(y) || (walks?.call(x, y) ?? false);"),
 ('한 열차로 적힌 두 역은 걷지 않음',CORE+'network/journey_boundary.dart',"  if (!service.possible && !net.sameStation(x, y))","  if (!net.sameStation(x, y))"),
 ('선로가 이어진 날에는 걷지 않음',CORE+'network/network.dart',"    return rows.any((row) => !row.track && stateOfPeriod(day, row.period).possible) &&\n        !rows.any((row) => row.track && stateOfPeriod(day, row.period) == PeriodState.yes);","    return rows.any((row) => !row.track && stateOfPeriod(day, row.period).possible);"),
 ('도착역으로 걸어 들어가지 않음',CORE+'network/journey_finder.dart',"      if (onward == via.length && (goal.contains(far) || nearGoal.contains(place))) continue;\n",""),
 ('출발역에서 걸어갈 역으로 나중에 걷지 않음',CORE+'network/journey_finder.dart',"      if (layer == 0 && nearStart.contains(far)) continue;\n",""),
 ('늦고 환승도 적지 않은 걷는 길은 1번이 아님',CORE+'network/journey_finder.dart',"        estimatedMinutes(network, found) >= estimatedMinutes(network, dry) &&\n        rankingTransfers(network, found) >= rankingTransfers(network, dry)) {","        false) {"),
 ('더 빠른 걷는 길은 1번',CORE+'network/journey_finder.dart',"        estimatedMinutes(network, found) >= estimatedMinutes(network, dry) &&\n",""),
 ('환승이 적은 걷는 길은 1번',CORE+'network/journey_finder.dart'," &&\n        rankingTransfers(network, found) >= rankingTransfers(network, dry)) {",") {"),
 ('걷는 길은 같은 날의 망끼리만 견줌',CORE+'network/journey_finder.dart',"        dry.day == found.day &&\n",""),
 ('걷는 환승에는 걷는 시간이 붙음',CORE+'network/journey_finder.dart',"int _walkMeters(int minutes) => minutes * railKmh * 1000 ~/ 60;","int _walkMeters(int minutes) => 0;"),
 ('묶음 모양: 끊김이 짝 어긋남보다 먼저',CORE+'records/journey_shape.dart',"  return gap ?? emptied ?? mismatch ?? JourneyShape.ok;","  return mismatch ?? gap ?? emptied ?? JourneyShape.ok;"),
 ('전체 수정 짝: 노선 열이 같아야',CORE+'records/journey_edit.dart',"      if (a.lines[k] != b.lines[k]) return null;\n",""),
 ('전체 수정 짝: 겹침 비율이 점수',CORE+'records/journey_edit.dart',"    return 1 + ratio;","    return 1;"),
 ('전체 수정 짝: 닿지 않으면 짝이 아님',CORE+'records/journey_edit.dart',"    if (shared == 0 && !{a.from, a.to}.any({b.from, b.to}.contains)) return null;\n",""),
 ('전체 수정 짝: 절반이 안 겹치면 메모 확인',CORE+'records/journey_edit.dart',"scores[o][k]! - 1 < journeyMoveRatio","scores[o][k]! < journeyMoveRatio"),
 ('채움: 사슬 밖 살아 있는 구성원이 있으면 끼우지 않음',CORE+'records/journey_fill.dart',"((fixedLive[journey] ?? 0) > 0 ||","(false ||"),
 ('되살린 경로: 이관 이음매',CORE+'network/stored_journey.dart',"        if (s.to.routeId == c.routeId && s.edge == edges[b + 1].first) {","        if (false) {"),
 ('되살린 경로: 같은 계통 이음은 경유 쪼갬',CORE+'network/stored_journey.dart',"    if (a.routeId == c.routeId && a.to == c.from && a.direction == c.direction) {","    if (false) {"),
]
# 규칙을 깨뜨린 코드는 끝나지 않을 수 있다(동기 코드가 맴돌면 시험 러너의 제한 시간도 끊지 못한다). 꾸러미마다 제한 시간을 두고, 넘으면 그 프로세스 묶음을
# 끝내고 「잡음(끝나지 않음)」으로 센다. 제한은 고치지 않은 코드에서 걸린 시간의 4배(적어도 120초)
import signal,time
LIMIT={}
def tests():
    """core·store 시험이 모두 통과하는가. 돌려주는 값: True 통과, False 실패, 'timeout' 제한 시간 넘음"""
    for pkg in ('packages/noriori_core','packages/noriori_store'):
        t=time.time()
        p=subprocess.Popen(['dart','test','-r','silent','-x','crash'],cwd=os.path.join(ROOT,pkg),stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,start_new_session=True)
        try:rc=p.wait(timeout=LIMIT.get(pkg))
        except subprocess.TimeoutExpired:
            os.killpg(p.pid,signal.SIGKILL);p.wait();return 'timeout'
        if pkg not in LIMIT:LIMIT[pkg]=max(120,4*(time.time()-t))
        if rc!=0:return False
    return True
# 먼저 모든 규칙의 원본 문자열이 지금 코드에 꼭 한 번 있는지 본다. 하나라도 없거나 여러 번 나오면 시험을 돌리기 전에 실패한다:
# 코드가 바뀌어 문자열이 사라진 규칙은 「못 잡음」이 아니라 이 도구가 낡은 것이다(전에는 91개 가운데 16개를 못 찾은 채 돌았다, 9회차).
# --check면 이 대조만 하고 끝낸다(Dart 파일을 고치지 않는다)
CHECK='--check' in sys.argv
only=[a for a in sys.argv[1:] if a!='--check']
gone=[(name,path,open(os.path.join(ROOT,path),encoding='utf-8').read().count(old) if os.path.exists(os.path.join(ROOT,path)) else -1) for name,path,old,new in M]
gone=[x for x in gone if x[2]!=1]
if gone:
    for name,path,c in gone:print('  원본 문자열이 코드에',('없음' if c==0 else '파일 없음' if c<0 else f'{c}번 나옴'),name,path)
    sys.exit(f'변이 규칙 {len(M)}개 가운데 {len(gone)}개의 원본 문자열이 지금 코드와 맞지 않습니다. tools/mutate_dart.py의 문자열을 고치세요')
if CHECK:print('변이 규칙',len(M),'개의 원본 문자열이 모두 코드에 한 번씩 있음');sys.exit(0)
# 고치지 않은 코드에서 시험이 통과해야 한다. 이미 실패하는 상태면 어떤 변이든 「잡음」으로 나와 결과가 뜻이 없다(실제 팩이 없거나 앱이 그 판을 못 읽을 때) (10회차 FB3-4)
if tests() is not True:sys.exit('고치지 않은 코드에서 시험(core·store)이 실패합니다. 시험을 먼저 통과시킨 뒤 돌리세요')
lost=[]
for name,path,old,new in M:
    if only and not any(o in name for o in only):continue
    full=os.path.join(ROOT,path);src=open(full,encoding='utf-8').read()
    open(full,'w',encoding='utf-8').write(src.replace(old,new,1))
    try:
        ok=tests()
    finally:
        open(full,'w',encoding='utf-8').write(src)
    print('  못 잡음' if ok is True else '  잡음(끝나지 않음)' if ok=='timeout' else '  잡음',name,flush=True)
    if ok is True:lost.append(name)
print('규칙',len(M),'못 잡음',len(lost),lost)
sys.exit(1 if lost else 0)
