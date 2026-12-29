# -*- coding: utf-8 -*-
# 의존 방향을 검사한다 (ARCHITECTURE §1, §2.2). 어기면 CI가 실패한다
#   apps → store → core. core는 순수 Dart, store는 Flutter를 모른다
#   기능끼리 직접 import하지 않고, 화면은 저장소를 모른다
#   화면과 라우터는 저장소 객체를 내주는 provider도 직접 쓰지 않는다. controller가 감싼 값만 본다
#   팩의 `node` 표는 pack_export_names.dart만 읽는다. 나머지는 `node_public`이다 (DESIGN §14.1)
#   기간 판정은 core의 date/period.dart에만 둔다. core·store·앱(CMP_DIRS)에서 그 밖의 `compareTo`는 아래 허용 목록의 개수와 꼭 같아야 한다 (ARCHITECTURE §3.3)
#   기준일 상수(defaultFloorDate)는 시험 기본값이다. 앱 코드는 팩이 정한 값을 쓴다
import os,re,sys
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
IMP=re.compile(r"""^\s*(?:import|export)\s+['"]([^'"]+)['"]""",re.M)
# 조건부 import의 뒤쪽 대상까지 본다
COND=re.compile(r"""\bif\s*\([^)]*\)\s*['"]([^'"]+)['"]""")
PURE={'dart:core','dart:convert','dart:collection','dart:math','dart:typed_data'}
def dart_files(*parts):
    base=os.path.join(ROOT,*parts)
    for d,_,fs in os.walk(base):
        for f in fs:
            if f.endswith('.dart') and not f.endswith('.g.dart'):yield os.path.join(d,f)
def imports(path):
    text=open(path,encoding='utf-8').read()
    return IMP.findall(text)+COND.findall(text)
# 저장소 객체(PackReader·RecordQueries·AppSession)를 그대로 내주는 provider. import 검사만으로는
# 화면이 ref.read(packReaderProvider).nodeNames(...)처럼 쿼리를 직접 드는 것을 못 잡는다
STORE_REFS=re.compile(r'\b(packReaderProvider|recordQueriesProvider|sessionProvider)\b')
def store_refs(path):
    # 주석에 적힌 이름은 세지 않는다
    text=re.sub(r'//.*','',open(path,encoding='utf-8').read())
    return sorted(set(STORE_REFS.findall(text)))
def resolved(path,target):
    return '' if ':' in target else os.path.normpath(os.path.join(os.path.dirname(path),target))
bad=[]
def fail(path,target,why):bad.append(f'{os.path.relpath(path,ROOT)}: {target} ({why})')
for f in dart_files('packages','noriori_core','lib'):
    for t in imports(f):
        if t.startswith('dart:') and t not in PURE:fail(f,t,'core는 I/O가 없다')
        if t.startswith('package:'):fail(f,t,'core는 의존이 없다')
        if resolved(f,t) and not resolved(f,t).startswith(os.path.join(ROOT,'packages','noriori_core')):fail(f,t,'core 밖을 보지 않는다')
for f in dart_files('packages','noriori_store','lib'):
    for t in imports(f):
        if t.startswith('package:flutter') or t.startswith('package:noriori/'):fail(f,t,'store는 앱을 모른다')
        if resolved(f,t).startswith(os.path.join(ROOT,'apps')):fail(f,t,'store는 앱을 모른다')
FEATURES=os.path.join(ROOT,'apps','noriori','lib','features')
for f in dart_files('apps','noriori','lib','features'):
    rel=os.path.relpath(f,FEATURES).split(os.sep);own=rel[0];layer=rel[1]
    for t in imports(f):
        full=resolved(f,t)
        if full.startswith(FEATURES+os.sep) and os.path.relpath(full,FEATURES).split(os.sep)[0]!=own:
            fail(f,t,'기능끼리 직접 import하지 않는다')
        if t.startswith('package:noriori/features/') and t.split('/')[2]!=own:fail(f,t,'기능끼리 직접 import하지 않는다')
        # 기능 바로 아래 파일은 화면과 같이 본다. controller와 플랫폼 어댑터만 저장소를 안다
        if layer not in ('controller','platform') and re.match(r'package:(noriori_store|drift|sqlite3)',t):fail(f,t,'화면은 저장소를 모른다')
        if layer not in ('controller','platform') and full.startswith(os.path.join(ROOT,'packages','noriori_store')):fail(f,t,'화면은 저장소를 모른다')
    if layer not in ('controller','platform'):
        for name in store_refs(f):fail(f,name,'화면은 저장소 객체를 직접 부르지 않는다')
# 공용 위젯은 기능과 저장소를 모른다
for f in dart_files('apps','noriori','lib','app','widgets'):
    for t in imports(f):
        if t.startswith('package:noriori/features/') or resolved(f,t).startswith(FEATURES+os.sep):fail(f,t,'공용 위젯은 기능을 모른다')
        if re.match(r'package:(noriori_store|drift|sqlite3)',t):fail(f,t,'공용 위젯은 저장소를 모른다')
    for name in store_refs(f):fail(f,name,'공용 위젯은 저장소 객체를 직접 부르지 않는다')
# 라우터는 기능을 잇기만 한다. 저장소 객체는 기능의 controller를 거친다
ROUTER=os.path.join(ROOT,'apps','noriori','lib','app','router.dart')
for name in store_refs(ROUTER):fail(ROUTER,name,'라우터는 저장소 객체를 직접 부르지 않는다')
# ---- 팩의 node 표는 한 파일만 읽는다. node_public·node_position·node_move는 다른 표다
NODE=re.compile(r'\bmaster\.node\b(?!_)')
for part in (('packages','noriori_store','lib'),('apps','noriori','lib')):
    for f in dart_files(*part):
        if os.path.basename(f)=='pack_export_names.dart':continue
        if NODE.search(re.sub(r'//.*','',open(f,encoding='utf-8').read())):fail(f,'master.node','팩의 node 표는 pack_export_names.dart만 읽는다')
# ---- 기준일 상수는 값을 든 자료형의 기본값으로만 쓴다(손으로 만든 선로망·이름 책). 판정에 직접 쓰지 않는다
FLOOR_OK={'date_rules.dart','network_data.dart','pack_reader.dart'}
for part in (('packages','noriori_core','lib'),('packages','noriori_store','lib'),('apps','noriori','lib')):
    for f in dart_files(*part):
        if os.path.basename(f) in FLOOR_OK:continue
        if 'defaultFloorDate' in re.sub(r'//.*','',open(f,encoding='utf-8').read()):fail(f,'defaultFloorDate','기준일은 팩이 정한 값(Network.floorDate)을 쓴다')
# ---- 기간 판정은 period.dart에만. 그 밖의 compareTo는 파일마다 아래 수와 같아야 한다(늘어도 줄어도 여기를 고친다).
# 남은 것은 「그날 유효한가·잇닿는가·겹치는가」가 아닌 비교다: 정렬, 가장 이른·늦은 날 고르기, 하루와 하루의 앞뒤
CMP={
 'packages/noriori_core/lib/src/backup/backup_codec.dart':(1,'백업 파일 이름 정렬'),
 'packages/noriori_core/lib/src/date/date_rules.dart':(8,'기준일과의 앞뒤 2, 탑승일이 오늘·1년 뒤인지 2, 예정인지 1, 지난 예정(그날이 왔는가·그 전에 저장했는가·확인한 날 뒤인가) 3'),
 'packages/noriori_core/lib/src/date/date_span.dart':(1,'범위 원문이 거꾸로인지'),
 'packages/noriori_core/lib/src/network/leg_marks.dart':(1,'고를 계통 정렬(계통 ID)'),
 'packages/noriori_core/lib/src/network/route_tree.dart':(1,'경로 그림 한 띠의 노드 정렬(자리)'),
 'packages/noriori_core/lib/src/network/route_figure_layout.dart':(2,'경로 그림 한 띠의 차례 정렬(레인 평균, 번호)'),
 'packages/noriori_core/lib/src/importing/csv_import.dart':(2,'후보 계통 정렬(본선 먼저, ID)'),
 'packages/noriori_core/lib/src/network/display_rules.dart':(48,'화면 날과 연결 끝의 앞뒤(끝났는가·아직 없는가), 토막 가운데 가장 늦게 끝난 것 고르기와 그 정렬, 범위 끝 안에서 시작한 다른 종류 연결(_oneOnDay), 엇갈린 토막(_onePerLine), 운행 토막(하루 원문)과의 겹침, 순번·km·등급 정렬'),
 'packages/noriori_core/lib/src/network/line_stitch.dart':(6,'해 글자(개업·폐지 해)와 속한 기간이 끝난 해의 앞뒤 3, 옛 선형이 닫힌 뒤까지 열린 칸 1, 역마다 가장 이른 개업 해 2'),
 'packages/noriori_core/lib/src/network/line_diagram.dart':(1,'뒤 노선 안내: 넘긴 구간이 가장 긴 노선 고르기(거리 정렬)'),
 'packages/noriori_core/lib/src/network/map_tone.dart':(1,'환승역 대표 승강장 노드의 노드 ID 사전순 정렬'),
 'packages/noriori_core/lib/src/network/network.dart':(15,'정렬(본선 먼저, 노드 쌍, 노선 순서·ID) 4, 가장 늦은 끝 고르기 3, 기간의 처음·끝 행 고르기(attrAtEnd) 4, 열린 끝인지 1, 비시즌 행이 만들어진 범위의 끝과의 앞뒤 2, 단위마다 가장 늦게 시작한 소속 행(latestOwners) 1'),
 'packages/noriori_core/lib/src/network/network_news.dart':(6,'소식 정렬 3, 이어지는 영업 기간 잇기(범위 끝을 상한·하한 쌍으로 듦) 2, 오늘까지의 소식만 1'),
 'packages/noriori_core/lib/src/network/ride_interpreter.dart':(3,'유효 날짜 범위의 끝(가장 이른 끝 고르기) 3'),
 'packages/noriori_core/lib/src/network/route_resolver.dart':(2,'기준일보다 이른 이설 날짜 빼기 1, 경로의 칸이 함께 있던 날이 있는지(가장 늦은 시작이 가장 이른 끝보다 이른가) 1'),
 'packages/noriori_core/lib/src/network/selector.dart':(10,'끝난 연결의 이름 날 1, 가장 늦게 끝난·가장 먼저 시작한 기간 고르기 4, 이관일과의 앞뒤 2, 그날 뒤에 시작하는 칸의 첫 개업 3'),
 'packages/noriori_core/lib/src/network/tapped_lines.dart':(2,'누른 선의 노선 정렬 2'),
 'packages/noriori_core/lib/src/network/station_history.dart':(8,'연혁의 날 정렬 2, 가장 이른 정차 시작·가장 늦은 정차 끝 고르기 4, 연 날과 이설일의 앞뒤 1, 같은 날 연 노선의 정렬(노선 표의 차례) 1'),
 'packages/noriori_core/lib/src/network/station_rows.dart':(2,'역 상세의 노선 정렬(갈래·노선 순서)'),
 'packages/noriori_core/lib/src/network/station_unit.dart':(2,'같은 역의 다른 자리 정렬(거리, 노드 ID)'),
 'packages/noriori_core/lib/src/network/station_lines.dart':(2,'역의 노선 정렬(갈래·노선 순서)'),
 'packages/noriori_core/lib/src/network/station_services.dart':(4,'역 줄 계통 배지: 그 역에서 노선이 마지막으로 선 날(정차·칸 소속 끝 가운데 가장 늦은 것) 고르기 3, 계통 ID 정렬 1'),
 'packages/noriori_core/lib/src/network/journey_finder.dart':(9,'찾기 줄의 차례 비교(비용·자리 번호·경유 층은 뺄셈과 < 비교) 정의 1과 자리 번호 매기기(계통·노드) 2, 힙 3, 운휴 노선 정렬 1, 날짜 모름 ①½의 날이 오늘보다 이르고 기준일 뒤인지 2, 두 이관일 가운데 늦은 것 고르기 1'),
 'packages/noriori_core/lib/src/network/journey_choices.dart':(2,'후보 정렬의 칸 열 사전순 1, 뺄 칸 묶음의 계통 ID 정렬 1'),
 'packages/noriori_core/lib/src/pack/pack_choice.dart':(2,'판 이름(날짜·고침 번호) 순서'),
 'packages/noriori_core/lib/src/records/journey_fill.dart':(4,'채움 후보·사슬 시작점 정렬(만든 시각, 기록 ID)'),
 'packages/noriori_core/lib/src/records/journey_shape.dart':(3,'이어 탄 기록 하위의 묶음 차례 정렬(seq, 만든 시각, 기록 ID)'),
 'packages/noriori_core/lib/src/records/ride_services.dart':(1,'이어 볼 묶음을 탑승일 원문 차례로 세움(같은 날을 모으는 정렬)'),
 'packages/noriori_core/lib/src/records/leg_rules.dart':(1,'구간의 순번 정렬'),
 'packages/noriori_core/lib/src/score/activity.dart':(3,'폐지 해·노선 ID 정렬'),
 'packages/noriori_core/lib/src/score/browse_tree.dart':(3,'남은 거리·노선 순서 정렬 2, 가장 늦게 끝난 소속 행 1'),
 'packages/noriori_core/lib/src/score/collection.dart':(5,'완주율·순서·거리 정렬'),
 'packages/noriori_core/lib/src/score/pref_scores.dart':(1,'기록의 유효 날짜가 기준 날 뒤인지'),
 'packages/noriori_core/lib/src/score/scorer.dart':(1,'기록의 유효 날짜가 그해 말까지인지'),
 'packages/noriori_store/lib/src/pack/pack_folder.dart':(1,'폴더 이름 정렬'),
 'packages/noriori_store/lib/src/pack/pack_unzip.dart':(1,'묶음 항목을 파일 안 자리(로컬 머리 오프셋) 순서로 정렬'),
 'packages/noriori_store/lib/src/pack/pack_reader.dart':(3,'臨·仮 표식이 끝난 뒤에도 서는 기간이 있는지 1, 통합 찾기 이름 행 기간 정렬(byPeriodOrder와 같은 차례) 2'),
 'packages/noriori_store/lib/src/backup/backup_restore.dart':(1,'백업 정렬(내보낸 시각)'),
 'packages/noriori_store/lib/src/backup/premerge_snapshot.dart':(1,'병합 전 사본 정렬(만든 시각)'),
 'packages/noriori_store/lib/src/records/record_queries.dart':(6,'여정의 가장 이른·늦은 탑승일 고르기 4, 그 날짜로 여정 정렬 2'),
 'packages/noriori_store/lib/src/records/record_store.dart':(1,'확인한 날 설정은 늦은 쪽을 남김(하루와 하루)'),
 'packages/noriori_store/lib/src/startup/quarantine_salvage.dart':(1,'구간 정렬(순번)'),
 'packages/noriori_store/lib/src/startup/user_db_file.dart':(5,'격리·사본 파일 정렬(경로·이름·시각)'),
 'apps/noriori/lib/app/session_providers.dart':(1,'확인한 날이 오늘보다 앞인지(하루와 하루)'),
 'apps/noriori/lib/features/data/controller/deleted_controller.dart':(1,'지운 기록 정렬(지운 시각)'),
 'apps/noriori/lib/features/record/controller/line_search_controller.dart':(2,'찾기 결과 정렬(갈래·노선 순서)'),
 'apps/noriori/lib/features/record/controller/record_session_controller.dart':(3,'이설 시점 고르기(시점 이하 가운데 마지막) 1, 역마다 고른 날 뒤의 첫 개업일 고르기 2'),
 'apps/noriori/lib/features/record/controller/record_session_types.dart':(1,'두 역의 짝 열쇠(ID 사전순)'),
 'apps/noriori/lib/features/record/controller/ride_filter.dart':(13,'기록 정렬(시각·날짜·ID·순번) 11, 묶음의 가장 이른·늦은 탑승일 고르기 2'),
 'apps/noriori/lib/features/record/ui/route_figure.dart':(4,'경로 그림의 배치 정렬(화면 자리, ID)'),
 'apps/noriori/lib/features/record/ui/route_mini_map.dart':(1,'그리는 차례 정렬(켜진 가지)'),
 'apps/noriori/lib/features/record/ui/session_date.dart':(1,'적은 날짜가 예정 한도보다 뒤인지(하루와 하루)'),
 'apps/noriori/lib/features/record/ui/session_line_tiles.dart':(1,'지나간 구간 표식의 줄 정렬'),
 'apps/noriori/lib/features/record/ui/session_save_bar.dart':(2,'이설 선택지의 시점끼리 앞뒤(가장 이른 것인지, 옛 선로인지)'),
 'apps/noriori/lib/features/stats/controller/remaining_controller.dart':(4,'남은 거리·노선 순서 정렬'),
 'apps/noriori/lib/features/stats/ui/activity_screen.dart':(2,'날짜 정렬 1, 마지막 탑승일 고르기 1'),
 'apps/noriori/lib/features/stats/ui/collection_screen.dart':(1,'없어진 노선·회사 배지의 이름순 정렬'),
 'apps/noriori/lib/features/stats/ui/stats_screen.dart':(1,'완주율 줄 정렬(탄 거리)'),
}
CMP_DIRS=(('packages','noriori_core','lib'),('packages','noriori_store','lib'),('apps','noriori','lib'))
for part in CMP_DIRS:
    for f in dart_files(*part):
        rel=os.path.relpath(f,ROOT).replace(os.sep,'/')
        if rel.endswith('date/period.dart'):continue
        n=len(re.findall(r'\.compareTo\(',re.sub(r'//.*','',open(f,encoding='utf-8').read())))
        want=CMP.get(rel,(0,''))[0]
        if n!=want:fail(f,f'compareTo {n}곳(허용 {want})','기간 판정은 date/period.dart의 함수로. 정렬 같은 다른 비교면 허용 목록에 사유와 함께')
for rel in CMP:
    if not os.path.exists(os.path.join(ROOT,rel)):bad.append(f'{rel}: 허용 목록에만 있는 파일')
for b in bad:print(b)
print('경계 위반',len(bad))
sys.exit(1 if bad else 0)
