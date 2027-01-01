# -*- coding: utf-8 -*-
# docs/db-status.md를 빌드 결과에서 만든다. 수치는 손으로 고치지 않는다
import sys,os,json,collections
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from lib import *
from rules import FLOOR,ovr,dhi
from common import open_ro
import schema
# 원천 대조 값(audit_ext, gen_report, n_totals)은 로컬에만 있다. 없으면 그 줄을 빼고 알린다
# --check: 문서를 쓰지 않고 지금 문서가 빌드 결과와 같은지만 알린다(tools/all.sh 끝. 9회차 DB-19: 문서 수치가 판과 달라진 채 남았음)
CHECK='--check' in sys.argv
_args=[a_ for a_ in sys.argv[1:] if a_!='--check']
OUT=_args[0] if _args else os.path.join(ROOT,'docs','db-status.md')
def opt(p):
    return json.load(open(p,encoding='utf-8')) if os.path.exists(p) else None
m=open_ro(os.path.join(BUILD,'master.sqlite'))
n=open_ro(os.path.join(BUILD,'names.sqlite'))
rep=json.load(open(os.path.join(BUILD,'report.json'),encoding='utf-8'))
TABLES={r_[0] for r_ in m.execute("select name from sqlite_master where type='table'")}
ver=json.load(open(os.path.join(BUILD,'verify.json'),encoding='utf-8'))
au=opt(os.path.join(BUILD,'audit_ext.json'))
gen=opt(os.path.join(CAND,'gen_report.json'))
nt=opt(os.path.join(CAND,'n_totals.json'))
def one(q):return m.execute(q).fetchone()[0]
def km(x):return f'{x:,.1f}'
okm=rep['operator_km']
cat=dict(m.execute('select id,category from operator'))
STAGE=[('JR 홋카이도',lambda o:o=='o_jr_hokkaido' or o=='o_1'),
       ('JR 나머지 5사',lambda o:cat.get(o)=='jr' and o not in('o_jr_hokkaido','o_1')),
       ('대형·준대형 사철',lambda o:cat.get(o) in('major_private','semi_major_private')),
       ('공영',lambda o:cat.get(o)=='public'),
       ('그 밖의 사철·3섹',lambda o:cat.get(o)=='general_private'),
       ('모노레일·신교통',lambda o:cat.get(o) in('monorail','agt')),
       ('강삭',lambda o:cat.get(o)=='cable')]
rows=[]
for name,f in STAGE:
    ks=[o for o in okm if f(o)]
    rows.append((name,len(ks),sum(okm[o] for o in ks)))
L=collections.Counter()
TYPE={'rail':'일반 철도','tram':'노면전차','subway':'지하철','monorail':'모노레일','agt':'신교통','guideway_bus':'가이드웨이 버스','maglev':'자기부상','cable':'강삭','trolley':'트롤리','bus':'버스'}
for t,c in m.execute('select type,count(*) from line group by 1'):L[t]=c
closed=one("select count(*) from line l where not exists(select 1 from edge_attr a where a.line_id=l.id and a.valid_to='ongoing')")
# 앱 팩에 드는 노선에서 도로를 달리는 버스 구간(type bus)을 뺀 수. 화물 전용 노선은 팩에 없다
hid=schema.hidden_ids(m).get('line',())
public_lines=sum(t!='bus' and i not in hid for i,t in m.execute('select id,type from line'))
est=n.execute("select count(*) from name where lang='ko' and source='estimated'").fetchone()[0]
wk=ver.get('위키 km 대조')
nm_=ver.get('현행 역 이름')
pos=ver['위치']
# 행은 (선 유무, 출처, 수)다. 출처 열이 생기기 전 판은 (선 유무, 수)였다
geo=collections.Counter()
for row in ver['선형 있는 edge']:geo[row[0] or 'none']+=row[-1]
wcnt=rep.get('warning_counts') or {k:len(v) for k,v in (rep.get('warnings') or {}).items()}
GSRC={'n02':'N02','n05':'N05','osm':'OSM','hand':'손으로 확인한 경로','rule':'규칙 직선(나뉜 역 같은 km 점)',None:'선 없음'}
last=one('select count(*) from edge_life where last_service is not null')
reason=dict(m.execute('select close_reason,count(*) from edge_life where close_reason is not null group by 1'))
out=f"""# noriori DB 현황

`python3 -I tools/status.py`가 빌드 결과로 만든 문서입니다. 기준일 {rep['today']}. 설계는 [DESIGN.md](DESIGN.md), 회차 색인과 주제별 결정은 [research/](research/)에 있습니다.

## 규모

| 항목 | 값 |
|---|---|
| 사업자 | {rep['operators']} |
| 노선 | {rep['lines']} (현행 {rep['lines']-closed}, 현행 멤버십 없음 {closed}) |
| 계통 | {rep['routes']} |
| 앱에 실은 노선(README의 노선 수) / 운행 계통 | {public_lines} / {one('select count(*) from service')} |
| 노드 | {rep['nodes']} (공개 {rep['public_nodes']}) |
| edge | {rep['edges']} |
| 사건 | {rep['events']} |
| 계통 위 역 행 | {rep['route_stop']} |
| 이어짐·분기·환승 링크 | {rep['route_link']} (이어짐 {one("select count(*) from route_link where kind='continue'")}, 분기 {one("select count(*) from route_link where kind='branch'")}, 환승 {one("select count(*) from route_link where kind='transfer'")}) |
| 흐름을 모르는 환승 링크(flow unknown) / 방향 없는 분기 | {one("select count(*) from route_link where kind='transfer' and flow='unknown'")} / {one("select count(*) from route_link where kind='branch' and side is null")} |
| 환승 묶음 | {rep['hubs']} |
| 분기 지점 | {rep['junctions']} |
| 열람 전용 | 역 {one('select count(*) from archive_stop')}, 노선 {one('select count(*) from archive_line')} |
| 역 이전 쌍(node_move) | {one('select count(*) from node_move')} |
| 나뉜 역(station_split) / 나눈 노드(node_split) | {one('select count(*) from station_split')} / {len(ovr('node_split.json'))} |
| 이름 있는 열차: 열차 / 판 / 경로 / 계통 구간 / 정차 (분모·운행 계통과 따로, DESIGN §2.13) | {' / '.join(str(one('select count(*) from named_train'+t_)) for t_ in ('','_edition','_path','_part','_stop'))} |
| 직통 운행 띠: 띠 / 계통 구간 / 정차 | {' / '.join(str(one('select count(*) from through_corridor'+t_)) for t_ in ('','_part','_stop'))} |
| 승계 켬일 때만 보이는 행(구선로 이음 / 폐역 정차) | {one('select count(*) from route_link_carryover')} / {one('select count(*) from route_stop_carryover')} |
| 도도부현 경계를 넘는 구간 | {one('select count(*) from (select edge_id from edge_pref group by 1 having count(*)>1)')} (선형이 없어 반씩 나눈 것 {one('select count(distinct edge_id) from edge_pref where approx=1')}) |

## 구축 단계별 현행 km

| 묶음 | 사업자 | 현행 km |
|---|---|---|
"""
for a,b,c in rows:out+=f'| {a} | {b} | {km(c)} |\n'
out+=f"""| **합계** | {sum(r[1] for r in rows)} | **{km(sum(r[2] for r in rows))}** |

노선 종류: {', '.join(f'{TYPE.get(t,t)} {L[t]}' for t in [*TYPE,*sorted(set(L)-set(TYPE))] if L[t])}.

## 분모

| 기준 | km |
|---|---|
| 현행 | {km(rep['denominators']['current:on'])} |
| 역대, 승계 켬 | {km(rep['denominators']['alltime:on'])} |
| 역대, 승계 끔 | {km(rep['denominators']['alltime:off'])} |
"""
for y in ('1950','1960','1970','1980','1987','2000','2010','2020'):
    if y in ver['연도별 분모']:out+=f"| {y}년 | {km(ver['연도별 분모'][y])} |\n"
bad={k:v for k,v in (nt or {}).items() if abs(okm.get(k,0)-v)>.15}
SKIP='원천이 없어 건너뜀'
# 까닭을 확인한 차이(data/overrides/km_table_diff.json)는 따로 센다. 확인한 때와 차이가 달라졌으면 설명 못 한 차이다
_why={x_['operator']:x_['diff'] for x_ in ovr('km_table_diff.json')['rows']}
told=[k for k,v in bad.items() if k in _why and abs(okm.get(k,0)-v-_why[k])<=.15]
# 이제 표와 다르지 않은 회사가 목록에 남아 있으면 낡은 행이다. 남겨 두면 뒤에 같은 크기로 다시 어긋날 때 설명된 차이로 묻힌다
stale=sorted(set(_why)-set(bad)) if nt else []
if stale:print(f'[경고] km_table_diff.json에 더는 다르지 않은 회사 {len(stale)}행: {", ".join(stale)}. 행을 지웁니다',file=sys.stderr)
out+=f"""
## 검증

| 검사 | 결과 |
|---|---|
| 사업자별 현행 km, 노리츠부시 표 대조 | {f'{len(nt)}개 중 설명된 차이 {len(told)}, 설명 못 한 차이 {len(bad)-len(told)}' if nt else SKIP} |
| 컴파일 구조 검사 오류 | {sum(rep['errors'].values()) if rep['errors'] else 0} |
| 해결 못 한 시드 항목 | {len(gen['pending']) if gen else SKIP} |
| 계통 km 경고 | {f"{wcnt.get('route_km',0)}건 (폐선 계통, 이관 뒤 구간의 km를 현행값으로 쓰면서 생긴 0.5km 이내 차이)" if nt else SKIP} |
| 역 간격, 위키 노선도 대조 | {f"{wk['pairs']}쌍 중 {wk['ok']}쌍 일치 ({wk['rate']*100:.1f}%, 0.25km 기준)" if wk else SKIP} |
| 현행 역 이름, station_database 대조 | {f"우리 {nm_['db']}, 원자료 {nm_['sd']}, 공통 {nm_['both']}" if nm_ else SKIP} |
| JR→타사 이관 | {f"{len(gen['transfers'])}건" if gen else SKIP} |
| 오늘자 이웃 역 쌍, 노리츠부시 표 대조 | {f"{au['E12'].get('ok')}쌍 일치, 표에만 있는 {au['E13']['n']}쌍은 화물·연락선·기간 한정 별선" if au else SKIP} |

남은 지적은 [research/audit9-open.csv](research/audit9-open.csv)에 있습니다. 규칙 검사는 `tools/audit_db.py`, 원자료 전수 대조는 `tools/audit_ext.py`입니다. 역 개업일과 폐지일은 역 문서의 `{{{{駅情報}}}}`를 우선으로 씁니다.

## 위치와 선형

| 항목 | 값 |
|---|---|
| 역 위치 정밀 | {pos.get('precise',0)} |
| 역 위치 근사 (좌표 보간) | {pos.get('approx',0)} |
| 역 위치 없음 | {pos.get('none',0)} |
| 선형 있는 edge | {geo.get('precise',0)} / {rep['edges']} |
| 폐지 구간 가운데 지도에 선이 있는 것 | {one('select sum(map_visible) from closed_section')} / {one('select count(*) from closed_section')} |
| 위치 미확인 구간 표식(선이 없는 폐지 구간, §7.3) | {one('select count(*) from map_marker')} |
| 노선 지도 표시 / 기록 가능 (coverage, §2.11) | {one("select count(*) from coverage where grade='지도 표시'") if 'coverage' in TABLES else '-'} / {one("select count(*) from coverage where grade!='지도 표시'") if 'coverage' in TABLES else '-'} |

선형은 국토지리원 최적화 벡터 타일 철도 중심선(RailCL), N02 2005~2024판, N05에서 만들고, 없는 구간은 OSM 선형을 `rail-osm.pmtiles`로 따로 냅니다. 아래 표는 모든 출처를 세고, `N02`에는 지리원 RailCL 칸이 들어 있습니다(DB의 `geometry_source`는 지리원을 N02 계열로 적음).

| 선형 출처 | edge | km |
|---|---|---|
"""
for s_,c_,k_ in m.execute('select geometry_source,count(*),sum(km) from edge e join edge_km k on k.edge_id=e.id group by 1 order by 2 desc'):out+=f'| {GSRC.get(s_,s_)} | {c_} | {km(k_)} |\n'
def _colors_md():
    """오늘의 노선 색이 어느 갈래에서 왔는지(km)와 기호 행 수. 규칙은 docs/rules/line-colour.md"""
    if 'line_hue' not in TABLES:return '이 판에는 노선 색 표가 없습니다.\n'
    import color_table
    net_=color_table.Net(m);kinds_={}
    for r_,a_,b_,k_ in m.execute("select route_id,from_node,to_node,kind from line_hue where valid_to='ongoing'"):
        for i_ in range(*net_.span(r_,a_,b_)):kinds_[(r_,i_)]=k_
    # 두 계통이 함께 지나는 칸은 한 번만 센다(먼저 나온 계통의 갈래)
    at_={e_:kinds_.get((r_,i_)) for r_ in sorted(net_.edge,reverse=True) for i_,v_ in net_.edge[r_].items() for e_ in v_}
    by_=collections.Counter()
    for e_,k_ in m.execute("select a.edge_id,k.km from edge_attr a join edge_km k on k.edge_id=a.edge_id join edge_life l on l.edge_id=a.edge_id "
                           "where a.valid_to='ongoing' and l.valid_to='ongoing' and l.status='open' and a.denominator_class!='hidden' group by a.edge_id"):by_[at_.get(e_)]+=k_ or 0
    t_=sum(by_.values()) or 1;KIND={'line':'노선의 제 색','article':'문서의 색 칸','single_service':'모든 역에 서는 하나뿐인 계통','company':'회사 색','pinned':'지정','none':'회색(색 없음)',None:'결과 없음'}
    sv_=m.execute("select count(*),sum(code is not null),sum(shape is not null),sum(wide) from service_mark where route_id is null").fetchone()
    em_=dict(m.execute('select show,count(*) from emblem group by 1'))
    on_="node_id in (select node_id from route_stop where is_stop=1 and valid_to='ongoing')"
    nb_=[one('select count(*) from station_number where '+w_) for w_ in ("valid_to='ongoing'","valid_to<>'ongoing' and "+on_,"valid_to<>'ongoing' and not "+on_)]
    out='| 노선 색의 갈래 (오늘, 현행 km) | km | 몫 |\n|---|---|---|\n'+''.join(f'| {KIND[k_]} | {km(by_[k_])} | {100*by_[k_]/t_:.1f}% |\n' for k_ in KIND if by_[k_])
    un_=color_table.unsearched(net_,m.execute("select route_id,from_node,to_node,valid_from_lo,valid_to_hi from line_hue where kind='none'").fetchall(),ovr('color_facts.json'),ovr('company_colors.json'),AS_OF)
    return out+f"""
| 항목 | 값 |
|---|---|
| 색을 아직 찾아보지 않음 | 노선 {len(un_[0])+len(un_[1])}개 (현행 {len(un_[0])}, 폐선 {len(un_[1])}), 회색 구간을 운영한 회사 {len(un_[2])}곳 |
| 색 결과 줄: 노선 구간·기간 / 계통의 제 색 / 노선 전체의 색 | {one('select count(*) from line_hue')} / {one('select count(*) from service_hue')} / {one('select count(*) from line_own_hue')} |
| 노선 기호 행(글자 없는 그림 {one('select count(*) from line_mark where code is null and emblem is not null')} 포함) / 꼴 행 / 구간 행 | {one('select count(*) from line_mark where code is not null or emblem is not null')} / {one('select count(*) from line_mark where shape is not null')} / {one('select count(*) from line_mark where route_id is not null')} |
| 운행 계통 행: 기호 / 꼴 / 넓은 계통 | {sv_[1] or 0} / {sv_[2] or 0} / {sv_[3] or 0} (계통 {one('select count(*) from service')}개) |
| 노선 기호 그림: 운영사 파일 / 벡터 / 공통 배지 | {em_.get('official',0)} / {em_.get('vector',0)} / {em_.get('common_badge',0)} (그림이 붙은 노선 행 {one('select count(*) from line_mark where emblem is not null')}, 계통 행 {one('select count(*) from service_mark where emblem is not null')}) |
| 역 번호 줄: 지금 / 옛 번호 / 없어진 역 | {nb_[0]} / {nb_[1]} / {nb_[2]} (모두 {sum(nb_)}, 번호가 있는 현행 역 {one("select count(distinct node_id) from station_number where valid_to='ongoing'")}) |
"""
# 현행 칸(edge_attr 영업 중, 운휴 포함)의 구성과 지금 그리는 선의 출처. 출처는 원본 선형(data/source/geometry)의 source이고,
# 컴파일이 분기점을 끼워 나눈 칸(edge_insert)은 나누기 전 칸의 선형을 잘라 쓰므로 그 칸의 출처로 센다 (11회차 1차 전수 점검 보완 2)
import lib as _lib
_cur=[r_[0] for r_ in m.execute("select distinct edge_id from edge_attr where valid_to='ongoing'")]
# 손 보정 칸: 시드 동결 때 data/source에 흡수한 옛 source_patch/edges 행(흡수 기록 data/source/provenance/hand_rows.json). 더한 칸은 원본 칸으로 세지 않는다
_hand_e=[x_ for x_ in json.load(open(os.path.join(SRC,'provenance','hand_rows.json'),encoding='utf-8'))['rows'] if x_['module']=='edges' and x_.get('applied') is not False]
_src0={x_['id'] for x_ in _lib._rows(os.path.join(SRC,'edges'))}-{x_['key'] for x_ in _hand_e if x_['op']=='add'}
_gs={g_['edge']:g_.get('source') for g_ in load('geometry')}
_ins={}
for x_ in ovr('edge_insert.json')['rows']:
    if x_.get('merge'):continue
    _ins[x_['new_edge']]=x_['edge']
_zero={r_[0] for r_ in m.execute('select edge_id from edge_km where m=0')}
_rep={x_['key'] for x_ in _hand_e if x_['op']=='replace'}
_cn=collections.Counter()
for e_ in _cur:_cn['ins' if e_ in _ins else 'zero' if e_ in _zero else ('rep' if e_ in _rep else 'src') if e_ in _src0 else 'patch']+=1
_GS={'GSI':'지리원 RailCL','N02':'N02','gsi':'지리원 철도 중심선(손으로 확인한 보정 행)','N05':'N05','osm':'OSM (`rail-osm.pmtiles`)','hand':'손으로 확인한 경로'}
_cs=collections.Counter()
for e_ in _cur:
    if e_ in _zero:continue
    s_=_gs.get(_ins.get(e_,e_)) or '선 없음'
    _cs[next((v_ for k_,v_ in _GS.items() if s_.startswith(k_)),s_)]+=1
out+=f"""
현행 칸(영업·운휴) {len(_cur)}: 원본 칸 {_cn['src']}, 보정 행(`source_patch`)이 끝을 바꾼 원본 칸 {_cn['rep']}, 보정 행이 더한 칸 {_cn['patch']}, 컴파일이 분기점을 끼워 나눈 칸 {_cn['ins']}, 나뉜 역 0 km 칸 {_cn['zero']}(선 없음, 지도에 그리지 않음).
지리원 RailCL 대조(`tools/gen_geometry.py`)는 생성 단계 컴파일(보정 행을 얹기 전)에서 현행인 원본 칸이 대상이고, 결과는 로컬 보고 `data/candidates/geometry_report.json`에 있습니다. 보정 행이 더하거나 끝을 바꿔 현행이 된 칸은 보정 행·원본 선형을 그대로 쓰고, 나눈 칸은 나누기 전 칸의 선형을 끼운 노드 자리에서 잘라 씁니다.

| 현행 칸이 지금 그리는 선 | edge |
|---|---|
"""
for k_,v_ in _cs.most_common():out+=f'| {k_} | {v_} |\n'
# 기준일 전에 여객 영업이 끝나고 다시 열지 않은 구간
gone_=one(f"select count(*) from (select edge_id from edge_life group by edge_id having max(valid_to_hi)<'{FLOOR}')")
out+=f"""
## 날짜

| 항목 | 값 |
|---|---|
| 시작이 범위·해·달인 구간 행 | {one("select count(*) from edge_attr where valid_from_lo<>valid_from_hi")} / {rep['attr']} |
| 끝이 범위·해·달인 폐역 정차 | {one("select count(*) from route_stop where is_stop=1 and valid_to<>'ongoing' and valid_to_lo<>valid_to_hi")} / {ver['폐역']} |
| 기준일 전에 끝난 구간 행 | {ver['기준일 이전 폐지 edge']} (1950년 뒤 다시 영업한 구간의 옛 행. 다시 영업하지 않은 구간은 {gone_}개이고 분모 밖) |
| 마지막 운행일이 따로 있는 edge | {last} |
| 폐지 사유 | 폐지 {reason.get('abolished',0)}, BRT {reason.get('brt',0)}, 정기 영업 없음 {reason.get('no_regular_service',0)}, 이설 {reason.get('relocated',0)} |

## 사람이 정한 값 (`data/overrides/`)

파일마다 읽는 곳과 뜻은 [data/README.md](../data/README.md)에 있습니다. 한자로 추정한 읽기(`kana_est.json`, 한글 이름 출처 `estimated`)는 {est}건, 운행 계통은 {one('select count(*) from service')}개입니다.

## 노선 색·노선 기호 (docs/rules/line-colour.md)

{_colors_md()}
## 알려진 한계

- **폐선 선형**: N02와 OSM 어느 쪽에서도 길이가 맞는 경로를 찾지 못한 폐선 구간은 선이 없습니다. OSM 선형은 ODbL이라 `rail-osm.pmtiles`로 따로 냅니다.
- **배경 지도**: 앱에 넣는 기본 배경(`base.pmtiles`)은 일본 윤곽과 도도부현 경계뿐입니다. 자세한 배경은 인터넷이 있을 때 OpenFreeMap을 씁니다.
- **`manifest.json`**: 파일 해시와 ed25519 서명(`manifest.json.sig`)이 있습니다. 서명은 공개 판(태그)에만 `Release` 워크플로가 붙이고(로컬의 `tools/release_pack.sh`는 예비, ARCHITECTURE §4.5), 이 빌드처럼 서명하지 않은 개발판은 앱이 그대로 씁니다. 최소 앱 버전(`min_app_build`)이 있어 앱 빌드가 낮으면 그 판을 쓰지 않습니다.
- **도도부현 경계 km**: 근사값입니다.
- **운행 계통**: {one('select count(*) from service')}개입니다. 여러 노선에 걸치거나 한 노선의 일부만 다니는 계통 가운데 근거를 찾은 것만 있어 빠진 계통이 있을 수 있습니다(DESIGN §2.7).
- **열람 전용 폐선**: 역 목록·순서·km를 확정하지 못한 노선은 열람 전용이라 기록할 수 없습니다.
- **나무위키**: 한글 이름은 나무위키 표제어 표기를 출처로 씁니다. 표제어 표기만 사실로 취급하고 출처를 표기합니다.
- **1950년 이전 역 개업일**: 일부는 신호장·화물 개설일이 남아 있습니다. 탑승 기준일 전이라 기록과 통계에는 영향이 없고 연도 표시만 다를 수 있습니다.
- **구간 km 이력**: 노선 시대 km는 `edge_km_era`({one('select count(*) from edge_km_era')}행), 날짜로 바뀐 공식 km는 `edge_km_period`({one("select count(*) from edge_km_period where source='km_era_period'")}행)에 있으며 앱이 탑승일·연도 계산에 함께 씁니다.
- **역명 이력**: 역 문서 연혁, N05, 손 개칭(`renames_hand.json`)에서 왔습니다 ({n.execute("select count(*) from name where valid_to is not null").fetchone()[0]}행). 사철 문서 일부는 빠졌습니다. 읽기를 모르는 옛 이름은 지금 이름만 보이고 옛 표기는 검색 별칭으로 둡니다.
- **불통 이력**: 지금 끊긴 구간 {one("select count(distinct edge_id) from edge_life where status='suspended' and valid_to='ongoing'")}개 edge를 포함해 30일 이상 닫힌 불통을 넣었습니다(DESIGN §17). 30일이 안 되는 불통은 없습니다.
- **기준일 뒤 폐지인데 열람 전용**: {sum(1 for (c_,) in m.execute('select valid_to from archive_line') if dhi(c_)>FLOOR)}개 노선은 km를 못 구해 기록할 수 없습니다.

## 다시 만들기

```bash
bash tools/all.sh
python3 -I tools/verify.py
python3 -I tools/audit_db.py
python3 -I tools/audit_ext.py
python3 -I tools/status.py
```
"""
if CHECK:
    old_=open(OUT,encoding='utf-8').read().splitlines() if os.path.exists(OUT) else []
    # 원천(data/imports)이 없는 곳(깨끗한 체크아웃·CI)에서는 원천 대조 줄을 만들 수 없다. 그 줄은 견주지 않는다
    diff_=sum(1 for a_,b_ in zip(old_,out.splitlines()) if a_!=b_ and SKIP not in b_)+abs(len(old_)-len(out.splitlines()))
    print('docs/db-status.md는 빌드 결과와 같습니다' if not diff_ else f'docs/db-status.md가 빌드 결과와 {diff_}줄 다릅니다. python3 -I tools/status.py로 다시 만드세요')
    sys.exit(0)
os.makedirs(os.path.dirname(os.path.abspath(OUT)),exist_ok=True)
open(OUT,'w',encoding='utf-8').write(out)
print(rows,len(bad))
