# -*- coding: utf-8 -*-
# 선로 원천에서 edge별 선형을 찾는다. N02 최신판부터 옛 판 순서로, 없으면 OSM, 폐선은 N05에서 찾고, 지리원 RailCL과 대응이 맞은 칸은 그 선으로 바꾼다
# 시드를 통째로 다시 만들 때만 돈다. 아래에서 보는 옛 보정 층(source_patch)은 동결 때 data/source에 흡수돼 이제 비어 있다
# OSM 유래 선형은 geometry/osm.yaml에만 쓴다. ODbL이라 master.sqlite, rail.pmtiles와 섞지 않는다
# 역 좌표가 보간값인 노드는 선로 위 km 비율 지점으로 옮긴다. OSM 경로로는 옮기지 않는다
import sys,os,re,json,struct,zipfile,math,heapq,collections,gzip,sqlite3,glob,bisect
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from lib import *
Z=os.path.join(IMP,'n02')

def read_shp(z,shp,dbf,enc):
    b=z.read(shp);d=z.read(dbf)
    nrec=struct.unpack('<I',d[4:8])[0];hl,rl=struct.unpack('<HH',d[8:12])
    fields=[];p=32
    while d[p]!=0x0d:
        nm=d[p:p+11].split(b'\0')[0].decode('ascii');ln=d[p+16];fields.append((nm,ln));p+=32
    recs=[]
    for i in range(nrec):
        o=hl+i*rl+1;r={}
        for nm,ln in fields:
            r[nm]=d[o:o+ln].decode(enc,'ignore').strip();o+=ln
        recs.append(r)
    out=[];p=100;i=0
    while p<len(b):
        num,ln=struct.unpack('>II',b[p:p+8]);p+=8
        c=b[p:p+ln*2];p+=ln*2
        st=struct.unpack('<i',c[:4])[0]
        if st==3:
            np_,nq=struct.unpack('<ii',c[36:44])
            parts=list(struct.unpack('<%di'%np_,c[44:44+4*np_]))+[nq]
            q=44+4*np_
            pts=struct.unpack('<%dd'%(2*nq),c[q:q+16*nq])
            for a,e in zip(parts,parts[1:]):
                out.append((recs[i],[(pts[2*k],pts[2*k+1]) for k in range(a,e)]))
        i+=1
    return out
def load_year(y):
    f=os.path.join(Z,f'N02-{y}_GML.zip');zz=zipfile.ZipFile(f)
    names=zz.namelist()
    gj=[n for n in names if n.endswith('RailroadSection.geojson') and 'UTF-8' in n]
    out=[]
    if gj:
        d=json.loads(zz.read(gj[0]).decode('utf-8'))
        for ft in d['features']:
            p=ft['properties'];g=ft['geometry']
            ls=g['coordinates'] if g['type']=='MultiLineString' else [g['coordinates']]
            for l in ls:out.append((p.get('N02_003',''),p.get('N02_004',''),[tuple(c[:2]) for c in l]))
        return out
    shp=[n for n in names if n.endswith('RailroadSection.shp') and '_v1.0' in n] or [n for n in names if n.endswith('RailroadSection.shp')]
    shp=shp[0];dbf=shp[:-3]+'dbf'
    for r,l in read_shp(zz,shp,dbf,'cp932'):
        out.append((r.get('N02_003',''),r.get('N02_004',''),l))
    return out
def load_stations(y):
    """판별 역 점. 승강장 선분의 가운데를 노선별로 돌려준다"""
    f=os.path.join(Z,f'N02-{y}_GML.zip');zz=zipfile.ZipFile(f)
    names=zz.namelist();out=collections.defaultdict(list)
    gj=[n for n in names if n.endswith('Station.geojson') and 'UTF-8' in n]
    if gj:
        for ft in json.loads(zz.read(gj[0]).decode('utf-8'))['features']:
            p=ft['properties'];g=ft['geometry']
            c=g['coordinates'] if g['type']=='LineString' else [g['coordinates']]
            out[znorm(p.get('N02_005',''))].append((p.get('N02_003',''),p.get('N02_004',''),[tuple(x[:2]) for x in c]))
        return out
    shp=[n for n in names if n.endswith('Station.shp') and '_v1.0' in n] or [n for n in names if n.endswith('Station.shp')]
    shp=shp[0]
    for r,l in read_shp(zz,shp,shp[:-3]+'dbf','cp932'):
        out[znorm(r.get('N02_005',''))].append((r.get('N02_003',''),r.get('N02_004',''),l))
    return out
LICENSE='''# 선형의 이용 조건

이 폴더의 선형은 원 자료의 조건을 따르고 다시 허락하지 않습니다. 파일마다 조건이 달라 나눴습니다.

| 파일 | 원 자료 | 조건 |
|---|---|---|
| `n02.yaml` | 国土数値情報 鉄道データ (N02) 2020·2024·2025판 | CC BY 4.0 |
| `n02_legacy.yaml` | 国土数値情報 鉄道データ (N02) 2005·2008·2015판 | 国土数値情報 이용 조건 (商用可). CC BY 4.0 아님 |
| `n05.yaml` | 国土数値情報 鉄道時系列データ (N05) 2024판. 폐선 구간 중 N02·OSM·RailCL에 없는 것만 | 国土数値情報 이용 조건 (非商用). CC BY 4.0 아님 |
| `gsi.yaml` | 国土地理院最適化ベクトルタイル (optimal_bvmap-v1, z16) 鉄道中心線(RailCL), 2026-12-14 수집(2026-12-21 보충 타일 449장 추가). 전국 현행 구간 가운데 대응이 맞은 것과, 선로가 지금도 남아 RailCL에 그려진 폐선 구간 가운데 대응이 맞은 것 | 国土地理院コンテンツ利用規約 (公共データ利用規約 第1.0版, PDL1.0), 출처 표시 |
| `osm.yaml` | OpenStreetMap | Open Database License (ODbL) 1.0 |
| `gsi_experimental.yaml` | 国土地理院 ベクトルタイル 鉄道中心線 (experimental_railcl, 2026-11 수집)에서 손으로 뽑은 행(출처 `gsi`) | 国土地理院コンテンツ利用規約 (CC BY 4.0 호환, 출처 표시) |
| `hand.yaml` | 사람이 지도·사진·문헌으로 확인해 그린 선형(출처 `hand`). 행마다 근거는 `data/source/provenance/hand_rows.json` | 사실 정보로 CC BY-SA 4.0. 판독에 쓴 자료의 조건은 그 근거 글 |

N02 표시: 「国土数値情報（鉄道データ）」（国土交通省）を加工して作成。このデータは国土交通省が作成したものではありません。

지리원 표시: 出典：国土地理院ベクトルタイル（鉄道中心線）を加工して作成。田端信号場 일대 3칸(5회차 2026-11-24)에만 쓴다.

지리원 최적화 벡터 타일 표시(`gsi.yaml`): 出典：国土地理院最適化ベクトルタイル（https://github.com/gsi-cyberjapan/optimal_bvmap）。「国土地理院最適化ベクトルタイル（鉄道中心線）」を加工して作成。타일 주소는 `https://cyberjapandata.gsi.go.jp/xyz/optimal_bvmap-v1/{z}/{x}/{y}.pbf`이고, 받은 타일 목록의 sha256은 `data/sources.lock`에 있다. 가공한 선형을 국토지리원이 만든 것처럼 공표하지 않는다(이 선형은 국토지리원이 만든 것이 아니다).

N05 표시: 「国土数値情報（鉄道時系列データ）」（国土交通省）（https://nlftp.mlit.go.jp/ksj/gml/datalist/KsjTmplt-N05-2024.html）を加工して作成。このデータは国土交通省が作成したものではありません。비상업 목적으로만 씁니다. 공간 오차는 수백 m, 시간 오차는 1~5년일 수 있습니다.

## OpenStreetMap

`osm.yaml`과 여기서 만든 `rail-osm.pmtiles`는 © OpenStreetMap contributors 자료에서 뽑은 데이터베이스이고 Open Database License 1.0으로 제공합니다. 조문은 <https://opendatacommons.org/licenses/odbl/1-0/>, 안내는 <https://www.openstreetmap.org/copyright>에 있습니다.

- 지도나 앱에 쓸 때는 `© OpenStreetMap contributors`를 표시합니다.
- 이 데이터베이스를 고쳐 공개하면 고친 내용도 ODbL로 공개합니다.
- `osm.yaml`의 선형은 `master.sqlite`, `names.sqlite`, `rail.pmtiles`에 넣지 않습니다. 역의 원래 좌표에도 쓰지 않습니다. 이 선에 맞춘 역 점은 `rail-osm.pmtiles`에만 있습니다 (설계 §2.11).

받은 원본은 `data/imports/osm/`에 있고 공개하지 않습니다. 판과 받은 날은 `data/sources.lock`에 있습니다.
'''
YEARS=[y for y in ['24','20','15','08','05'] if source_on('n02_20'+y)]   # 출처 스위치 (data/sources.json)
ED={'24':2024,'20':2020,'15':2015,'08':2008,'05':2005}
LEGACY=('N02-05','N02-08','N02-15')
DATA={};STN={}
for y in YEARS:
    DATA[y]=load_year(y);STN[y]=load_stations(y)
    print(y,len(DATA[y]),len(STN[y]),flush=True)
# OSM: data/imports/osm/의 가장 새 폴더. 받은 값은 신뢰하지 않으므로 좌표와 이름, 종류만 쓴다
ACTIVE={'rail','subway','light_rail','tram','narrow_gauge','monorail','funicular'}
# 철도 태그 없이 길로 그려진 노반. 이름에 노반임이 드러나면 폐선 조각으로, 자전거길·산책로 이름뿐이면 다른 길로 본다
RAILBED=re.compile(r'廃線|線跡|線路跡|鉄道跡|軌道跡|鉄道敷|線敷|旧線')
def load_osm():
    base=os.path.join(IMP,'osm')
    fd=sorted(x for x in os.listdir(base) if os.path.isdir(os.path.join(base,x)))
    # 선로 스냅숏(overpass-)과 노반 스냅숏(railbed-)을 각각 가장 새 것으로 읽는다
    track=[x for x in fd if not x.startswith('railbed-')];bed=[x for x in fd if x.startswith('railbed-')]
    if not track:return None
    out={}
    for d in [os.path.join(base,track[-1])]+([os.path.join(base,bed[-1])] if bed else []):
      for f in sorted(os.listdir(d)):
        if not f.endswith('.json.gz'):continue
        for w in json.loads(gzip.open(os.path.join(d,f),'rb').read().decode('utf-8')).get('elements',[]):
            if w.get('type')!='way' or not isinstance(w.get('id'),int) or w['id'] in out:continue
            t=w.get('tags') or {};g=w.get('geometry') or []
            try:c=[(round(float(p['lon']),6),round(float(p['lat']),6)) for p in g]
            except (TypeError,KeyError,ValueError):continue
            if len(c)<2:continue
            r=str(t.get('railway',''))
            if r in ACTIVE and t.get('service')!='yard':kind='a'
            elif r in ('abandoned','razed','disused','dismantled','preserved') or 'abandoned:railway' in t or 'razed:railway' in t or 'disused:railway' in t:kind='o'
            elif 'railway' in t:continue
            elif t.get('historic')=='railway' or 'railway:historic' in t or 'was:railway' in t or RAILBED.search(str(t.get('name',''))):kind='o'
            elif t.get('highway'):kind='g'
            else:continue
            nm=' '.join(str(t.get(k,'')) for k in ('name','name:ja','official_name','old_name','abandoned:name','razed:name','disused:name'))[:120]
            out[w['id']]=(nm,kind,c)
    return [out[k] for k in sorted(out)]
OSM=load_osm() if source_on('osm') else None
SRCS=list(YEARS)
if OSM is not None:
    DATA['osm']=OSM;SRCS.append('osm');print('osm',len(OSM),flush=True)
lines={l['id']:l for l in load('lines')}
ops={o['id']:o for o in load('operators')}
edges=load('edges')
ids={e['id']:e for e in edges}
pos={p['node']:p for p in load('positions')}
km={k['edge']:k['km'] for k in load('km')}
# 현행 여부와 폐지 연도는 앞서 돈 compile의 결과로 본다
_db=sqlite3.connect(os.path.join(BUILD,'master.sqlite'))
CUR={r[0] for r in _db.execute("select distinct edge_id from edge_attr where valid_to='ongoing'")}
# 현행 칸의 지금 노선 (아래 3d 마지막 끝 맞추기가 원본 노선이 다른 칸을 같은 노선으로 묶는 데 쓴다)
CURL=collections.defaultdict(set)
for e_,l_ in _db.execute("select distinct edge_id,line_id from edge_attr where valid_to='ongoing'"):CURL[e_].add(l_)
_CURN={x for e in edges if e['id'] in CUR for x in (e['a'],e['b'])}
# 사람이 고친 좌표(source_patch/positions의 replace, node_fix의 lat/lon)는 컴파일에서 얹힌다. 선을 찾고 자르는 데는 고친 좌표를 먼저 쓴다.
# 그러지 않으면 고치기 전 자리에서 선이 끊긴다(東川線: N05 역 이름이 한 역씩 밀려 좌표만 고쳤는데 선 끝은 옛 자리, 6회차 2026-11-28).
# 원천 좌표 파일(positions.yaml)에는 원래 값을 쓴다(보정 행이 계속 원본 위에 얹히게).
# 현행 구간에 닿는 노드는 빼다: 현행 선형은 N02 선로를 따르고 역 자리는 승강장 층(§7.5)이 맡는다. 거기서 자르면 되돌아가는 꺾임이 생긴다(豊橋 東田本線 札木)
POS_ORIG={}
def _fixpos(n_,lo_,la_):
    if n_ not in pos or n_ in _CURN or lo_ is None or la_ is None:return
    POS_ORIG.setdefault(n_,dict(pos[n_]));pos[n_]=dict(pos[n_],lon=lo_,lat=la_)
for _f in sorted(glob.glob(os.path.join(ROOT,'data','overrides','source_patch','positions','*.yaml'))):
    for _l in open(_f,encoding='utf-8'):
        if _l.startswith('- '):
            _x=json.loads(_l[2:])
            if _x.get('patch')=='replace':_fixpos(_x['node'],_x.get('lon'),_x.get('lat'))
_nf0=json.load(open(os.path.join(ROOT,'data','overrides','node_fix.json'),encoding='utf-8'))
for _n,_v in (_nf0.get('rows',_nf0)).items():
    if isinstance(_v,dict):_fixpos(_n,_v.get('lon'),_v.get('lat'))
CLOSEY={}
# 원문이 범위일 수 있어 상한 칸으로 본다
# 운휴로 끝난 칸(운휴 중 이설해 계승한 칸은 법적 폐지일까지 운휴 행이 남는다, 5회차 2026-11-24)은 마지막 영업 행이 끝난 해다. 선형은 열차가 다닌 때의 선로여야 한다
for e_,v_,o_ in _db.execute("select edge_id,max(case when valid_to='ongoing' then '9999-12-31' else valid_to_hi end),max(case when status='open' then (case when valid_to='ongoing' then '9999-12-31' else valid_to_hi end) end) from edge_life group by 1"):
    if v_ and v_!='9999-12-31':CLOSEY[e_]=int((o_ or v_)[:4])
# 운행이 먼저 끝나고 법적 폐지가 늦은 구간. N05는 법적 폐지까지 선로를 남겨 두기도 한다
LEGALY={e_:int(v_[:4]) for e_,v_ in _db.execute("select edge_id,max(legal_abolition) from edge_life group by 1") if v_ and v_[:4].isdigit()}
STOPS={r[0] for r in _db.execute("select distinct node_id from route_stop where is_stop=1 and valid_to='ongoing'")}
# 승객은 서지 않아도 지금 있는 정식 시설(관계자 전용역·신호장·승객 없는 역, node_identity의 끝 없는 행)은 좌표를 믿는 지금 역이다.
# 정차 행으로만 보면 계절 개방이 끝난 猫又·笹平가 옛 역(SOFT)이 되어 黒部峡谷 선로 자르는 점이 빌드마다 달라졌다 (5회차 2026-11-24)
_NI=json.load(open(os.path.join(ROOT,'data','overrides','node_identity.json'),encoding='utf-8'))
STOPS|={r['node'] for r in (_NI.get('rows') or []) if isinstance(r,dict) and r.get('to') is None and r.get('kind') in ('staff_only','signal','station_no_passenger')}
# km가 추정값인 노드 (route_stop.km_estimated). 좌표가 위치 근거로 더 낫다
KEST={r[0] for r in _db.execute("select distinct node_id from route_stop where km_estimated=1")}
LOPS=collections.defaultdict(set)
ELINE=collections.defaultdict(set)
for e_,l_,o_ in _db.execute("select distinct edge_id,line_id,operator_id from edge_attr"):
    ELINE[e_].add(l_)
    if o_ in ops:LOPS[l_].add(ops[o_]['name_ja'])
_db.close()
# 노드 나누기(data/overrides/node_split.json)는 compile이 선형 찾기 뒤에 적용한다. 선형을 나누기 전 노드로 찾으면 옮겨 갈 노선의 칸(노면 정류장)이
# 원 노드(지하철역) 자리로 잘려 지도에 끊김이나 곧은 덧선이 생긴다(6회차 2026-11-28: 나눈 노드에 닿는 칸 231개 가운데 115개가 50 m 넘게 어긋남, 覚王山·新橋·月島·新栄町).
# 그래서 선형을 찾기 전에 옮겨 갈 노선만 쓰는 칸의 끝을 새 노드로 바꾸고 새 노드 좌표로 찾는다. 새 노드 좌표는 원본에 쓰지 않는다(아래 positions 덤프에서 뺀다)
SPLIT_NEW=set()
# 새 노드 좌표: 보정 행(source_patch/positions의 add, 컴파일이 쓰는 값) → 나눔 행 position → 원 노드 좌표 순. 좌표가 없어도 칸 끝은 늘 바꾼다(6회차 리뷰)
_SPADD={}
for _f in sorted(glob.glob(os.path.join(ROOT,'data','overrides','source_patch','positions','*.yaml'))):
    for _l in open(_f,encoding='utf-8'):
        if _l.startswith('- '):
            _x=json.loads(_l[2:])
            if _x.get('patch')=='add' and _x.get('lat') is not None:_SPADD[_x['node']]=_x
for x_ in json.load(open(os.path.join(ROOT,'data','overrides','node_split.json'),encoding='utf-8')):
    n_,new_,mv_=x_['node'],x_['new_id'],set(x_['move_lines'])
    if new_ not in pos:
        pp_=_SPADD.get(new_) or x_.get('position')
        if pp_ and pp_.get('lat') is not None:pos[new_]=dict(node=new_,lat=pp_['lat'],lon=pp_['lon'],quality='approx',source=pp_.get('source','n05'))
        elif n_ in pos and pos[n_].get('lat') is not None:pos[new_]=dict(pos[n_],node=new_)
        if new_ in pos:SPLIT_NEW.add(new_)
    for e in edges:
        ls_=ELINE.get(e['id']) or {e.get('seed_line')}-{None}
        if not ls_ or not ls_<=mv_:continue
        for k_ in ('a','b'):
            if e[k_]==n_:e[k_]=new_
# 나뉜 새 노드에도 사람이 고친 좌표(node_fix)를 얹는다
for _n in SPLIT_NEW:
    _v=_nf0.get('rows',_nf0).get(_n)
    if isinstance(_v,dict) and _v.get('lat') is not None and _v.get('lon') is not None:pos[_n]=dict(pos[_n],lon=_v['lon'],lat=_v['lat'])
# 우회 선 판정(아래 DETOUR)은 사슬 탐색이 선로 위로 옮기기 전의 좌표로 잰다(사람이 고친 좌표 포함)
_NF=json.load(open(os.path.join(ROOT,'data','overrides','node_fix.json'),encoding='utf-8'))
_NF=_NF.get('rows',_NF)
POS0={n_:(p_['lon'],p_['lat']) for n_,p_ in pos.items() if p_.get('lat') is not None}
for n_,v_ in _NF.items():
    if isinstance(v_,dict) and v_.get('lat') is not None and v_.get('lon') is not None:POS0[n_]=(v_['lon'],v_['lat'])
MOVED=json.load(open(os.path.join(ROOT,'data','overrides','moved.json'),encoding='utf-8'))
def seglen(a,b):
    p=math.radians((a[1]+b[1])/2)
    return math.hypot((a[1]-b[1])*111.0,(a[0]-b[0])*111.0*math.cos(p))
def pathlen(c):return sum(seglen(a,b) for a,b in zip(c,c[1:]))
Q=lambda c:(round(c[0],5),round(c[1],5))
# 노선과 조각의 관계: 0 자기 노선, 1 같은 회사나 이름만 같음, 2 다른 노선, 3 쓰지 않을 종류, 4 끊긴 끝을 이은 곳
WN=(1.0,1.25,2.0,4.0,4.0)
WS=(1.0,3.0,5.0,8.0,8.0)     # 신칸센은 병행 재래선으로 새지 않게 더 강하게 막는다
WE=3.0                       # 역에서 선로까지의 거리 가중치
def key_names(l):
    n=l['name_ja'];o={znorm(n)}
    s=l.get('sd')
    if s:
        s2=re.sub(r'[（(].*?[)）]','',s);s2=re.sub(r'^JR','',s2);o.add(znorm(s2))
    return o|{k.replace('本線','線') for k in o}|{k.replace('線','本線') for k in o if not k.endswith('本線')}
def n02_names(nm):
    o={znorm(nm)}
    # 지하철은 N02에서 '1号線(御堂筋線)', '5号線東西線' 꼴이다
    m_=re.search(r'[（(](.+?)[)）]',nm) or re.match(r'^\d+号線(.+)$',nm)
    if m_:o.add(znorm(m_.group(1)))
    return o
# N02의 사업자 이름 중 옛 이름인 것
OPAL=HT['OPAL']
def same_op(l,co):
    co=OPAL.get(co,co);cs=LOPS.get(l['id'],())
    if '旅客鉄道' in co:return l.get('family')=='jr' or any(c.startswith('JR') or c=='日本国有鉄道' for c in cs)
    return any(co in c or c in co or co[:4]==c[:4] for c in cs)
CC={}
# 한 구간을 여러 노선이 쓰기도 한다. 3섹 전환 구간은 seed_line이 옛 JR 노선이라 지금 노선까지 함께 본다
NC={}
def names_of(t):
    if t not in NC:NC[t]=set().union(*[key_names(lines[x]) for x in t])
    return NC[t]
def op_ok(t,co):return any(same_op(lines[x],co) for x in t)
def piece_class(t,closed,src,i):
    nm,co,_=DATA[src][i]
    k=(t,closed,src=='osm',nm,co)
    r=CC.get(k)
    if r is None:
        ks=names_of(t)
        if src=='osm':
            own=any(x and len(x)>=3 and x in nm for x in ks)
            if closed:r=(0 if own else 1) if co=='o' else 2
            else:r=(0 if own else 1) if co=='a' else 3
        else:
            nn=n02_names(nm);name=bool(nn&ks);op=op_ok(t,co)
            # nn은 이름 둘짜리 집합일 수 있다(5号線東西線 → 5号線·東西線). 먼저 나온 원소가 아니라 가장 긴 이름으로 본다(집합 순서에 기대지 않게, 9회차 G3-08)
            r=0 if name and op else (1 if op or (name and max(len(x_) for x_ in nn)>=4) else 2)
        CC[k]=r
    return r
GRID={}
GC=50                        # 칸 크기 0.02도
for s_ in SRCS:
    G=collections.defaultdict(list)
    for i,(nm,co,l) in enumerate(DATA[s_]):
        seen=set()
        for u,v in zip(l,l[1:]):
            for a in range(int(min(u[0],v[0])*GC),int(max(u[0],v[0])*GC)+1):
                for b in range(int(min(u[1],v[1])*GC),int(max(u[1],v[1])*GC)+1):seen.add((a,b))
        for c in seen:G[c].append(i)
    GRID[s_]=G
def local(src,lid,closed,x0,y0,x1,y1):
    ids_=set()
    G=GRID[src]
    for a in range(int(x0*GC),int(x1*GC)+1):
        for b in range(int(y0*GC),int(y1*GC)+1):ids_.update(G.get((a,b),()))
    g=collections.defaultdict(list)
    for i in sorted(ids_):
        l=DATA[src][i][2];c=piece_class(lid,closed,src,i)
        # 나선 선로는 한 조각이 자기 자신과 같은 꼭짓점에서 교차한다. 그 점을 합치면 루프를 건너뛰므로 둘로 둔다
        seen=set();K=[]
        for j,x in enumerate(l):
            q=Q(x)
            K.append((round(q[0]+.00001,5),q[1]) if q in seen and 0<j<len(l)-1 else q);seen.add(q)
        for (u,v),U,V in zip(zip(l,l[1:]),K,K[1:]):
            if (u[0]<x0 and v[0]<x0) or (u[0]>x1 and v[0]>x1) or (u[1]<y0 and v[1]<y0) or (u[1]>y1 and v[1]>y1):continue
            if U==V:continue
            w=seglen(U,V);g[U].append((V,w,c));g[V].append((U,w,c))
    return g
def attach(g,pt,r):
    """pt에서 r km 안의 선로마다 가장 가까운 점을 찾아 그래프에 넣는다. {점:거리}"""
    cs=math.cos(math.radians(pt[1]));dy=r/111.0;dx=dy/cs
    out={};add=[]
    for u,nb in g.items():
        for v,w,c in nb:
            if u>v or min(u[0],v[0])>pt[0]+dx or max(u[0],v[0])<pt[0]-dx or min(u[1],v[1])>pt[1]+dy or max(u[1],v[1])<pt[1]-dy:continue
            ax,ay=(u[0]-pt[0])*cs,u[1]-pt[1];bx,by=(v[0]-pt[0])*cs,v[1]-pt[1]
            ex,ey=bx-ax,by-ay;t=-(ax*ex+ay*ey)/((ex*ex+ey*ey) or 1e-18)
            if 0<t<1:
                q=Q((u[0]+(v[0]-u[0])*t,u[1]+(v[1]-u[1])*t));d=seglen(q,pt)
                if d<r:add.append((q,u,v,c));out[q]=d
    for u,nb in g.items():
        if abs(u[0]-pt[0])>dx or abs(u[1]-pt[1])>dy:continue
        ax,ay=(pt[0]-u[0])*cs,pt[1]-u[1]
        if all((v[0]-u[0])*cs*ax+(v[1]-u[1])*ay<=0 for v,w,c in nb):
            d=seglen(u,pt)
            if d<r:out[u]=d
    for q,u,v,c in add:
        if q==u or q==v:continue
        a,b=seglen(q,u),seglen(q,v)
        g[q].append((u,a,c));g[q].append((v,b,c));g[u].append((q,a,c));g[v].append((q,b,c))
    return out
def stitch(g,rl,rt):
    """끊긴 끝을 앞쪽의 가까운 선로와 잇는다. N02 조각은 역 부근에서 끊겨 있기도 하고 회사가 다르면 이어져 있지 않다"""
    cell=collections.defaultdict(list);S=200
    for v in g:cell[(int(v[0]*S),int(v[1]*S))].append(v)
    R=max(1,int(max(rl,rt)/.45)+1);add=[]
    for u,nb in g.items():
        nn={x[0] for x in nb}
        if len(nn)!=1:continue
        p=next(iter(nn));fx,fy=u[0]-p[0],u[1]-p[1]
        cs=math.cos(math.radians(u[1]));c=[]
        for a in range(int(u[0]*S)-R,int(u[0]*S)+R+1):
            for b in range(int(u[1]*S)-R,int(u[1]*S)+R+1):
                for v in cell.get((a,b),()):
                    if v==u or v in nn:continue
                    d=seglen(u,v)
                    if d>rl:continue
                    if d>rt and len({x[0] for x in g[v]})!=1:continue
                    dot=(v[0]-u[0])*fx*cs*cs+(v[1]-u[1])*fy
                    if d>1e-4 and dot<0:continue    # 뒤로는 잇지 않는다
                    n_=math.hypot(fx*cs,fy)*math.hypot((v[0]-u[0])*cs,v[1]-u[1])
                    c.append((d,v,dot/n_ if n_ else 1))
        # 가까운 점과, 곧장 앞에 있는 점. 끊긴 선로는 대개 곧게 이어진다
        c.sort()
        for d,v,_ in c[:3]+[x for x in c[3:] if x[2]>.9][:2]:add.append((u,v,d))
    for u,v,d in add:g[u].append((v,d,4));g[v].append((u,d,4))
def dijkstra(g,S,T,W,avoid=None):
    pq=[(WE*d,v) for v,d in S.items()];heapq.heapify(pq)
    dist={v:c for c,v in pq};prev={};best=None;bc=1e18
    while pq:
        c,v=heapq.heappop(pq)
        if c>=bc:break
        if c>dist.get(v,1e18):continue
        if v in T:
            tc=c+WE*T[v]
            if tc<bc:bc=tc;best=v
        for m,w,k in g.get(v,()):
            nc=c+w*W[k]
            if avoid and (v,m) in avoid:nc+=w*6
            if nc<dist.get(m,1e18):dist[m]=nc;prev[m]=(v,k);heapq.heappush(pq,(nc,m))
    if best is None:return None
    p=[best];cls=collections.Counter();v=best
    while v in prev:
        u,k=prev[v];cls[k]+=seglen(u,v);p.append(u);v=u
    return p[::-1],cls
def despike(p):
    """되돌아가는 꺾임을 지운다. N02에서는 복선의 두 선로가 조각 끝 한 점에서만 이어져 있어 그 점까지 갔다가 돌아오는 경로가 나온다"""
    i=1
    while i<len(p)-1:
        a,b,c=p[i-1],p[i],p[i+1];cs=math.cos(math.radians(b[1]))
        ux,uy=(a[0]-b[0])*cs,a[1]-b[1];vx,vy=(c[0]-b[0])*cs,c[1]-b[1]
        nn=math.hypot(ux,uy)*math.hypot(vx,vy)
        if nn==0 or (ux*vx+uy*vy)/nn<.5:i+=1;continue
        # 양쪽 다리를 거슬러 가며 가장 가까운 두 점을 찾아 잇는다
        best=None;la=0.0
        for x in range(i-1,-1,-1):
            la+=seglen(p[x],p[x+1])
            if la>.5:break
            lb=0.0
            for y in range(i+1,len(p)):
                lb+=seglen(p[y-1],p[y])
                if lb>.5:break
                d=seglen(p[x],p[y])
                if best is None or d<best[0]:best=(d,x,y)
        if best and best[0]<.1:
            p=p[:best[1]+1]+p[best[2]:];i=max(1,best[1])
        else:i+=1
    return p
def fit(L,k,level):
    if level==0:return max(.8*k-.2,.4*k)<=L<=1.2*k+.2
    return max(.7*k-.3,.4*k)<=L<=1.35*k+.3
def is_shin(t):return any('新幹線' in lines[x]['name_ja'] for x in t)
def search(src,lid,A,B,k,closed,ra,rb,mode,avoid=None,pairs=False):
    """A에서 B까지 경로. mode 0은 있는 대로, 1은 끊긴 끝을 잇는다. pairs면 시작점과 끝점의 쌍마다 찾아 길이가 맞는 쪽을 고른다"""
    crow=seglen(A,B);m=max(1.5,k*.3,crow*.3)/111.0
    x0,x1=sorted((A[0],B[0]));y0,y1=sorted((A[1],B[1]));mx=m/math.cos(math.radians(y0))
    g=local(src,lid,closed,x0-mx,y0-m,x1+mx,y1+m)
    if not g:return None
    S=attach(g,A,ra);T=attach(g,B,rb)
    if not S or not T:return None
    if mode:stitch(g,1.5 if src=='osm' and closed else .6,.5 if src=='osm' else .3)
    W=WS if is_shin(lid) else WN
    def make(r_):
        if not r_:return None
        p,cls=r_;p=despike(p);L=pathlen(p)
        if L<=0:return None
        return dict(src=src,path=p,L=L,own=cls[0]/L,near=(cls[0]+cls[1])/L,bad=(cls[2]+cls[3])/L,gap=cls[4],far=max(seglen(p[0],A),seglen(p[-1],B)))
    if not pairs:return make(dijkstra(g,S,T,W,avoid))
    best=None
    # 역에서 먼 점은 빼고 본다. 역을 지나쳐 길이만 맞추는 경로가 나오면 안 된다
    near=lambda D:[x for x in sorted(D.items(),key=lambda x:x[1]) if x[1]<=max(.15,min(D.values())+.05)][:5]
    for s_,ds in near(S):
        for t_,dt in near(T):
            c=make(dijkstra(g,{s_:ds},{t_:dt},W))
            if c and (best is None or abs(c['L']-k)<abs(best['L']-k)):best=c
    return best
def order(closed,y):
    """찾을 원천 순서. 폐선은 폐지 직전 판부터 본다"""
    if not closed:return SRCS
    a=[s for s in YEARS if ED[s]<=(y or 9999)+1]
    b=[s for s in reversed(YEARS) if s not in a]
    # N02에 없는 2004년 이전 폐선은 같은 이름의 새 선로에 잘못 붙지 않게 N02를 보지 않는다
    if y and y<2004:a,b=[],[]
    return a+b+(['osm'] if OSM is not None else [])
def accept(c,closed,src,lid):
    if c['gap']>max(.8,.35*c['L']):return False
    if is_shin(lid) and c['own']<.5:return False
    if closed:
        if src=='osm':return c['near']>=.5
        return c['own']>=.6
    if src=='osm':return c['bad']<=.3
    return True
def pick(src,lid,A,B,k,closed,ra,rb):
    """한 원천에서 가장 맞는 경로. lvl 0 엄격히 맞음, 1 느슨히 맞음, 2 안 맞음"""
    shin=is_shin(lid);crow=seglen(A,B);best=None
    # 폐선 구간의 OSM 경로가 폐선 조각보다 다른 길(자전거길 등)을 더 많이 타면 끊긴 폐선 조각을 잇는 탐색까지 가 본다
    def weak(c):return closed and src=='osm' and c['near']<.5
    def rank(c):return (c['lvl'],weak(c),abs(c['L']-k))
    def lvl(c):
        # 현행 구간의 끝이 역에서 먼 경로는 길이가 맞아도 다른 선로에 붙은 것이다
        if not closed and c['far']>.3:return 2
        if shin:return 0 if c['L']<=1.4*crow+1.0 else 2
        return 0 if fit(c['L'],k,0) else (1 if fit(c['L'],k,1) else 2)
    for mode in (0,1):
        c=search(src,lid,A,B,k,closed,ra,rb,mode)
        if not c:continue
        # 짧은 길이 먼저 잡혀 길이가 안 맞으면 그 길을 피해 한 번 더 찾는다 (복복선, 루프)
        if not shin and lvl(c) and c['L']<k:
            av={(a,b) for a,b in zip(c['path'],c['path'][1:])}|{(b,a) for a,b in zip(c['path'],c['path'][1:])}
            c2=search(src,lid,A,B,k,closed,ra,rb,mode,av)
            if c2 and abs(c2['L']-k)<abs(c['L']-k):c=c2
        c['lvl']=lvl(c)
        if best is None or rank(c)<rank(best):best=c
        if best['lvl']==0 and not weak(best):break
    # 시작점이 나선 선로의 다른 바퀴에 잡히면 루프를 건너뛴다. 쌍마다 찾아 본다
    if best and best['lvl'] and not shin:
        c=search(src,lid,A,B,k,closed,ra,rb,0,None,True)
        if c:
            c['lvl']=lvl(c)
            if rank(c)<rank(best):best=c
    return best
def inside(p,q,tol):
    """p의 점들이 모두 q 가까이에 있는가. 100m마다 본다"""
    pts=[];acc=0.0
    for a,b in zip(p,p[1:]):
        acc+=seglen(a,b)
        if acc>=.1:pts.append(b);acc=0.0
    # 끝은 원천마다 잡는 자리가 달라 빼고 본다
    pts=pts[2:-2] if len(pts)>6 else (pts[1:-1] if len(pts)>2 else [p[len(p)//2]])
    cs=math.cos(math.radians(p[0][1]));lim=tol/111.0
    def ds(x,a,b):
        ax,ay=(a[0]-x[0])*cs,a[1]-x[1];bx,by=(b[0]-x[0])*cs,b[1]-x[1]
        ex,ey=bx-ax,by-ay;t=max(0,min(1,-(ax*ex+ay*ey)/((ex*ex+ey*ey) or 1e-18)))
        return math.hypot(ax+t*ex,ay+t*ey)
    return all(any(ds(x,a,b)<lim for a,b in zip(q,q[1:])) for x in pts)
def close(p,q,tol=.15):
    """두 경로가 같은 선로 띠인가. 끝점이 가깝고 서로의 안에 들어가야 한다. 복복선은 원천마다 다른 줄을 잡아 100m 넘게 벌어지기도 한다"""
    return seglen(p[0],q[0])<.35 and seglen(p[-1],q[-1])<.35 and inside(p,q,tol) and inside(q,p,tol)
def best_path(lid,na,nb,A,B,k,closed,y,r):
    """맞는 경로를 찾는다. 없으면 (None, 가장 가까운 후보)"""
    k=k or seglen(A,B)*1.15
    cs=[]
    for src in order(closed,y):
        A2=stop_on(na,lid,src,A);B2=stop_on(nb,lid,src,B)
        # 승강장 가운데는 그 판의 선로 위에 있다. 반경을 좁혀 말발굽 선로의 다른 쪽에 붙지 않게 한다
        c=pick(src,lid,A2 or A,B2 or B,k,closed,.08 if A2 else r,.08 if B2 else r)
        # 상하선이 떨어진 역은 승강장 표가 다른 쪽 선로에 있기도 하다. 잇지 않고 가는 길이 있으면 그쪽을 쓴다
        if (A2 or B2) and (not c or c['lvl'] or c['gap']>0):
            c3=pick(src,lid,A2 or A,B2 or B,k,closed,.35 if A2 else r,.35 if B2 else r)
            if c3 and (not c or (c3['lvl'],c3['gap']>0)<(c['lvl'],c['gap']>0)):c=c3
        if c:c['plat']=('a' if A2 else '')+('b' if B2 else '')
        # 승강장이 다른 선로에 있으면 (상하선이 떨어진 역) 노드 좌표로 다시 찾는다
        if (A2 or B2) and (not c or c['lvl']==2):
            c2=pick(src,lid,A,B,k,closed,r,r)
            if c2 and (not c or c2['lvl']<c['lvl']):c=c2;c['plat']=''
        if not c:continue
        c['ok']=accept(c,closed,src,lid)
        if c['ok'] and c['lvl']==0 and src!='osm' and c['own']>=.5:
            # 이름이 안 맞아 미뤄 둔 새 판 경로가 같은 선로면 새 판을 쓴다 (3섹 전환 구간, 연락선)
            for x in cs:
                if x['ok'] and x['lvl']==0 and close(x['path'],c['path']):
                    x['ver']=True;return x,None
            return c,None
        if c['ok'] and c['lvl']==0 and src=='osm':
            # OSM과 같은 선로인 N02 경로가 있으면 길이가 영업km와 달라도 N02를 쓴다. 틀린 것은 경로가 아니라 km다
            for x in cs:
                if x['ok'] and close(x['path'],c['path']):
                    x['ver']=True;return x,None
            return c,None
        cs.append(c)
    good=[c for c in cs if c['ok'] and c['lvl']<2]
    if good:
        # 순서: 맞는 N02, 이름이 맞는 느슨한 N02, 느슨한 OSM, 나머지
        good.sort(key=lambda c:(c['lvl'],0 if c['src']!='osm' and c['own']>=.5 else (1 if c['src']=='osm' else 2)))
        if good[0]['src']=='osm':
            for x in cs:
                if x['src']!='osm' and x['ok'] and close(x['path'],good[0]['path']):
                    x['ver']=True;return x,None
        return good[0],None
    if not cs:return None,None
    own=[c for c in cs if c['src']!='osm' and c['ok'] and c['own']>=.5]
    last=own[0] if own else min(cs,key=lambda c:abs(c['L']-k))
    # 어느 원천으로도 길이가 안 맞으면 km가 틀린 구간이다. N02와 OSM이 같은 선로면 N02를 남긴다
    if last['src']=='osm':
        for x in cs:
            if x['src']!='osm' and x['ok'] and close(x['path'],last['path']):return None,x
    return None,last
# 선형 줄이기(Douglas-Peucker)의 허용 오차 (m). 원 경로에서 이만큼 넘게 벗어나는 꼭짓점은 남긴다.
# 예전 값 0.00004도(위도 방향 4.4 m, 경도 방향 3.6 m)는 표준 지도에 도로·건물을 깔면 큰 역 부근 곡선이 꺾여 보였다.
# N02·OSM은 1.5 m로 줄인다: 경로의 점은 이미 소수 5자리(약 1.1 m)로 반올림한 그래프 위의 점이라 이보다 촘촘히 남겨도 정확도는 늘지 않는다.
# N05는 공간 오차가 수백 m인 자료라 촘촘히 남겨도 나아지지 않으므로 예전과 비슷한 4 m로 둔다
SIMPLIFY_M=1.5
SIMPLIFY_M_N05=4.0
def simplify(c,eps=SIMPLIFY_M):
    """미터로 재는 Douglas-Peucker. 거리는 무한 직선이 아니라 선분까지 잰다(선분 끝 밖의 점은 끝점까지).
    직선까지 재면 되돌아가는 꼭짓점(머리핀·루프)이 직선 연장 위에 있을 때 지워져 수십~수백 m 어긋났다(옛 방식 최대 269 m)"""
    if len(c)<3:return list(c)
    kx=111000.0*math.cos(math.radians((c[0][1]+c[-1][1])/2));ky=111000.0
    keep=[False]*len(c);keep[0]=keep[-1]=True;todo=[(0,len(c)-1)]
    while todo:
        i,j=todo.pop()
        if j-i<2:continue
        ax,ay=c[i][0]*kx,c[i][1]*ky;ex,ey=c[j][0]*kx-ax,c[j][1]*ky-ay;ll=ex*ex+ey*ey;mx=-1;mi=i
        for k in range(i+1,j):
            px,py=c[k][0]*kx-ax,c[k][1]*ky-ay;t=0 if ll==0 else max(0,min(1,(px*ex+py*ey)/ll))
            d=math.hypot(px-t*ex,py-t*ey)
            if d>mx:mx=d;mi=k
        if mx>=eps:keep[mi]=True;todo+=[(i,mi),(mi,j)]
    return [p for p,k in zip(c,keep) if k]
def tag(src):return 'osm' if src=='osm' else ('N05-24' if src=='n05' else 'N02-'+src)
def row(eid,c,p):
    r=dict(edge=eid,source=tag(c['src']),coords=[list(x) for x in simplify(p,SIMPLIFY_M_N05 if c['src']=='n05' else SIMPLIFY_M)])
    if c['gap']>0:r['match']='stitched'
    elif c['own']<.5:r['match']='near'
    return r
def plat_of(c,flip,first,last):
    """이 조각의 끝 중 N02 승강장에 맞춘 쪽. 공유 노드의 좌표와 떨어져 있어도 틀린 끝이 아니다"""
    o=''
    if first and 'a' in c['plat']:o+='b' if flip else 'a'
    if last and 'b' in c['plat']:o+='a' if flip else 'b'
    return ''.join(sorted(o))
def lonlat(n):
    p=pos.get(n)
    return (p['lon'],p['lat']) if p and p.get('lat') is not None else None
LABEL=collections.defaultdict(set)
for x in load('names'):
    if x['entity_type']=='node' and x['lang']=='ja':LABEL[x['id']].add(znorm(x['text']))
for x in load('aliases'):
    if x.get('entity_type')=='node' and x.get('lang')=='ja':LABEL[x['id']].add(znorm(x['text']))
def mid(c):return c[len(c)//2] if len(c)%2 else tuple((a+b)/2 for a,b in zip(c[len(c)//2-1],c[len(c)//2]))
PU={}
# 좌표를 믿을 수 없는 노드: 보간값, 없음, 역 이전으로 옛 노드와 새 노드의 좌표가 같은 경우
# 사람이 고친 좌표를 얹은 노드(POS_ORIG)는 보간 출처라도 믿는다(사슬 탐색이 _on으로 덮지 않게, 6회차 리뷰)
WEAK={n for n,p in pos.items() if p.get('lat') is None or (p.get('source')=='interpolated' and n not in POS_ORIG)}
# 지금 서지 않는 옛 역은 원천 좌표가 같은 이름의 다른 역을 가리키기도 한다. 선로 위 km 지점과 300m 넘게 다르면 옮긴다
_cn=set()
for e_ in edges:
    if e_['id'] in CUR:_cn|={e_['a'],e_['b']}
SOFT={n for n in _cn if n not in STOPS and n not in WEAK and pos[n].get('source')!='hand'}
# 역 이전: 원천 좌표는 새 역 하나뿐이다. 옛 역은 이전 전 판의 승강장을 쓰고, 그런 판이 없으면 km로 자른다
for mv in MOVED:
    a,b=lonlat(mv['old']),lonlat(mv['new'])
    if not a or not b or seglen(a,b)>=.01:continue
    ls=[lines[x] for e_ in edges if mv['old'] in (e_['a'],e_['b']) for x in ELINE.get(e_['id'],set())|{e_['seed_line']}]
    got=None
    for y in YEARS:
        if ED[y]>=int((lohi(mv['date'])[0] or mv['date'])[:4]):continue
        for t in sorted(LABEL[mv['old']]):
            for nm,co,c in STN[y].get(t,()):
                if any(n02_names(nm)&key_names(l) for l in ls) and seglen(mid(c),b)>.1:got=got or mid(c)
    if got:pos[mv['old']].update(lon=round(got[0],6),lat=round(got[1],6),source='n02',quality='precise');PU[mv['old']]=(got[0],got[1],'moved')
    else:WEAK.add(mv['old'])
byline=collections.defaultdict(lambda:collections.defaultdict(list))
# 옛 선형 계통(route old)의 칸은 예전 alt=old 칸처럼 본선 사슬에 넣지 않는다 (2번안 2026-11-23, 仙石線 東名–野蒜이 옛 선로로 잡힘)
_OLDR={r['id'] for r in load('routes') if r.get('old')}
for e in edges:
    if e.get('alt')=='old' or e.get('route_only') in _OLDR:continue
    byline[e['seed_line']][e['a']].append(e);byline[e['seed_line']][e['b']].append(e)
def other(e,n):return e['b'] if e['a']==n else e['a']
def stop_on(n,lid,src,pt):
    """그 노선의 승강장 가운데. 한 노드를 여러 노선이 쓰면 좌표가 하나뿐이라 노선마다 다른 자리를 찾는다"""
    if src=='osm' or n not in LABEL or not pt or NK.get(n)!='station':return None
    ks=names_of(lid);jr=all(lines[x].get('family')=='jr' for x in lid);best=None
    for t in LABEL[n]:
        for nm,co,c in STN[src].get(t,()):
            if not op_ok(lid,co):continue
            own=bool(n02_names(nm)&ks)
            # 이름이 다른 노선은 사철만 받는다. JR은 한 역에 노선이 많아 다른 노선의 승강장을 잡기 쉽다
            if not own and jr:continue
            q=mid(c);d=seglen(q,pt)
            if d<.7 and (best is None or (not own,d)<best[:2]):best=(not own,d,q)
    return best[2] if best else None
NK={n['id']:n.get('kind') for n in load('nodes')}
def LT(eid):return tuple(sorted(ELINE.get(eid,set())|{ids[eid]['seed_line']}))
ONT=.15     # 좌표가 선로 위에 있다고 볼 거리 (km)
SHIFT=1.0   # 좌표 투영점과 km 비율 지점이 이만큼 넘게 다르면 좌표로 자르지 않는다 (km)
# 다른 노드와 똑같은 좌표는 같은 이름의 다른 역이나 새 역에서 빌린 값일 수 있어 위치 근거로 쓰지 않는다
SHARED=collections.Counter(Q(lonlat(n)) for n in pos if lonlat(n))
def onpath(o,p,cum):
    """좌표 o에서 경로 p까지의 거리와, 가장 가까운 점의 경로 위 누적 거리"""
    best=(9e9,0.0);cs=math.cos(math.radians(o[1]))
    for i_,(a,b) in enumerate(zip(p,p[1:])):
        ax,ay=(a[0]-o[0])*cs,a[1]-o[1];bx,by=(b[0]-o[0])*cs,b[1]-o[1]
        ex,ey=bx-ax,by-ay;t=max(0,min(1,-(ax*ex+ay*ey)/((ex*ex+ey*ey) or 1e-18)))
        dd=111.0*math.hypot(ax+t*ex,ay+t*ey)
        if dd<best[0]:best=(dd,cum[i_]+t*(cum[i_+1]-cum[i_]))
    return best
# tools/dev/n05_closed.py와 geo_qa.py가 이 파일의 앞부분(찾기 함수)을 그대로 실행해 쓴다. 자르는 표식은 아래 「rows={};…」 줄과 「# 1. 믿을 수 없는」 줄이고,
# 두 도구는 data/source를 쓰지 않으므로 동결 확인은 그 뒤에 둔다
rows={};meta={};st=collections.Counter()
# 1. 믿을 수 없는 노드가 낀 구간은 양쪽의 믿을 수 있는 노드 사이를 한 번에 찾아 km 비율로 자른다
seed_guard('gen_geometry.py')   # 시드 동결 뒤에는 data/source를 다시 쓰지 않는다 (tools/lib.py SEED_FORCE)
done_chain=set();CHAINFAIL=[]
# 역 이전 옛 자리가 두 노선에 걸치면(調布·古市·小倉) 노선마다 따로 자른다(8회차 2026-12-02)
_MVO={mv['old'] for mv in MOVED}
def _dk(lid,n):return (lid,n) if n in _MVO else n
for lid in sorted(byline):
    adj=byline[lid]
    for n in sorted(adj):
        if (n not in WEAK and n not in SOFT) or len(adj[n])!=2 or _dk(lid,n) in done_chain:continue
        seq=[n];es=[]
        for side in (0,1):
            e=adj[n][side];cur=n;walk=[];wn=[]
            while True:
                walk.append(e);cur=other(e,cur);wn.append(cur)
                if (cur not in WEAK and cur not in SOFT) or len(adj[cur])!=2:break
                nx=[x for x in adj[cur] if x['id']!=e['id']]
                if not nx:break
                e=nx[0]
                if len(walk)>40:break
            if side==0:es=walk[::-1];seq=wn[::-1]+[n]
            else:es=es+walk;seq=seq+wn
        done_chain|={_dk(lid,x) for x in seq}
        if any(x in WEAK or x in SOFT for x in (seq[0],seq[-1])) or len(set(seq))!=len(seq):st['chain_open']+=1;continue
        A,B=lonlat(seq[0]),lonlat(seq[-1])
        if not A or not B:continue
        ks=[km.get(x['id']) or 0 for x in es];K=sum(ks)
        if K<=0:continue
        closed=all(x['id'] not in CUR for x in es)
        y=max((CLOSEY.get(x['id'],0) for x in es),default=None)
        c,_l=best_path(tuple(sorted(set().union(*[set(LT(x['id'])) for x in es]))),seq[0],seq[-1],A,B,K,closed,y,.6)
        if not c:st['chain_fail']+=1;CHAINFAIL.append([lines[lid]['name_ja'],seq,K,_l and round(_l['L'],2)]);continue
        # OSM 경로로는 좌표를 옮기지 못한다. 좌표가 있는 노드는 구간별로 그 좌표를 쓴다
        sure=c['src']!='osm' and (c['own']>=.5 or c.get('ver'))
        if not sure and all(lonlat(x) and x not in WEAK for x in seq[1:-1]):st['chain_skip']+=1;continue
        p=c['path'];L=c['L'];cum=[0.0]
        for a,b in zip(p,p[1:]):cum.append(cum[-1]+seglen(a,b))
        # 자를 자리. 기본은 km 비율 지점이다. km가 추정값(앞뒤 역 가운데 등)인 노드는 좌표가 선로 위(ONT 안)에 있으면
        # 그 좌표의 선상 투영점에서 자른다. 단 그렇게 자른 앞뒤 조각이 영업km 허용 범위(선형 검사의 ratio 기준) 안일 때만이다.
        # 범위를 벗어나면 km와 좌표 중 하나가 틀린 것이니 km 비율을 그대로 두어 선형 검사가 잡게 한다.
        # 다른 노드와 똑같은 좌표(빌린 좌표)는 쓰지 않는다. 순서가 뒤집히면 그 사슬은 km 비율로 둔다
        cut=[sum(ks[:j+1])/K*L for j in range(len(ks)-1)]
        def okk(l_,k_):return not k_ or .8*k_-.2<=l_<=1.2*k_+.2
        for j in range(len(cut)):
            nd=seq[j+1];o=lonlat(nd)
            if not o or nd in WEAK or nd not in KEST or SHARED[Q(o)]!=1:continue
            lat_,al_=onpath(o,p,cum)
            if lat_>ONT or abs(al_-cut[j])>SHIFT:continue
            lo_=cut[j-1] if j else 0.0;hi_=cut[j+1] if j+1<len(cut) else cum[-1]
            if lo_+.005<al_<hi_-.005 and okk(al_-lo_,ks[j]) and okk(hi_-al_,ks[j+1]):cut[j]=al_;st['chain_proj']+=1
        i=0;acc=0.0;pieces=[];pts=[];cur=[p[0]]
        for ki,acc in zip(ks[:-1],cut):
            while i+1<len(p) and cum[i+1]<acc:
                i+=1;cur.append(p[i])
            f=(acc-cum[i])/((cum[i+1]-cum[i]) or 1e-9) if i+1<len(p) else 0
            q=Q((p[i][0]+(p[min(i+1,len(p)-1)][0]-p[i][0])*f,p[i][1]+(p[min(i+1,len(p)-1)][1]-p[i][1])*f))
            cur.append(q);pieces.append(cur);pts.append(q);cur=[q]
        cur+=p[i+1:];pieces.append(cur)
        for j,(x,pc) in enumerate(zip(es,pieces)):
            a_,b_=seq[j],seq[j+1]
            fl=x['a']!=a_
            rows[x['id']]=row(x['id'],c,pc[::-1] if fl else pc)
            pl=plat_of(c,fl,j==0,j==len(es)-1)
            if pl:rows[x['id']]['plat']=pl
            meta[x['id']]=dict(L=pathlen(pc),own=round(c['own'],2),gap=round(c['gap'],2),src=c['src'],chain=len(es))
        # OSM 경로나 다른 노선 이름의 N02 경로에서 얻은 점은 그 구간 끝점으로만 쓴다. master.sqlite로 가는 좌표에는 믿을 수 있는 N02 값만 넣는다
        for nd,q in zip(seq[1:-1],pts):
            o=lonlat(nd)
            if nd in WEAK or (o and seglen(o,q)>.3):
                pos[nd]=dict(pos[nd],_on=(q[0],q[1]))
                # 좌표 근거가 없다고 적은 노드(끼우기 행 nopos, gen_source가 source 'nopos'로 냄)는 선 위 점으로도 채우지 않는다: 지도에 그리지 않는다 (10회차 W6)
                if sure and pos[nd].get('source')!='nopos':
                    PU[nd]=(q[0],q[1],c['src']);pos[nd].update(lon=round(q[0],6),lat=round(q[1],6),source='n02',quality='approx')
        st['chain']+=1;st['chain_edges']+=len(es)
def where(n):
    a=pos.get(n) or {}
    return a.get('_on') or lonlat(n)
# 폐선 구간 중 규칙(폐선 조각 비율, 끊긴 길이)으로는 떨어지지만 다른 자료와 대조해 맞다고 확인한 경로. 키는 노선|노드|노드
CLOSED_OK=json.load(open(os.path.join(ROOT,'data','overrides','closed_geometry.json'),encoding='utf-8'))
def closed_ok(e,A,B,k,r):
    fx=CLOSED_OK.get(f"{e['seed_line']}|{e['a']}|{e['b']}")
    if not fx or not fx.get('src') or fx['src'] not in DATA:return None   # 꺼진 출처의 경로는 쓰지 않는다
    if fx.get('by')=='n05' and not source_on('n05'):return None   # N05와 대조해 받아들인 경로는 N05를 끄면 근거가 없다
    c=pick(fx['src'],LT(e['id']),A,B,k,True,r,r)
    if not c or c['lvl']>=2 or c['gap']>max(1.8,.45*c['L']):st['closed_ok_lost']+=1;return None
    c['plat']='';st['closed_ok']+=1;return c
# 2. 나머지 구간
for e in edges:
    if e['id'] in rows:continue
    A,B=where(e['a']),where(e['b'])
    if not A or not B:st['nopos']+=1;continue
    k=km.get(e['id']) or 0
    closed=e['id'] not in CUR
    # 좌표가 어림값이면 선로에서 멀리 떨어져 있을 수 있다
    r=1.2 if closed or (pos[e['a']].get('quality')!='precise' or pos[e['b']].get('quality')!='precise') else .6
    c,last=best_path(LT(e['id']),e['a'],e['b'],A,B,k,closed,CLOSEY.get(e['id']),r)
    if not c and closed:c=closed_ok(e,A,B,k,r)
    if c:
        rows[e['id']]=row(e['id'],c,c['path']);st[tag(c['src'])]+=1
        if c['plat']:rows[e['id']]['plat']=c['plat']
        meta[e['id']]=dict(L=c['L'],own=round(c['own'],2),gap=round(c['gap'],2),src=c['src'],lvl=c['lvl'])
    elif last and not closed:
        rows[e['id']]=row(e['id'],last,last['path']);st['fallback']+=1
        if last['plat']:rows[e['id']]['plat']=last['plat']
        meta[e['id']]=dict(L=last['L'],own=round(last['own'],2),gap=round(last['gap'],2),src=last['src'],fallback=1)
    else:st['miss_closed' if closed else 'miss']+=1
# 2b. 国土数値情報 鉄道時系列(N05). N02와 OSM으로 못 찾았거나 끝이 역에서 먼 폐선 구간만.
# 같은 이름 노선의 조각 중 폐지 직전 기간의 것만 쓴다. N05는 노선이 사업자를 바꿀 때도 기간을 끊어, 지금 선로의 옛 기록이 폐선처럼 보인다
N05Z=os.path.join(IMP,'n05','N05-24_GML.zip')
def ncore(x):
    x=variants(re.sub(r'[（(].*?[)）]','',x or ''),no=True)
    for y in ('本線','電気鉄道','鉄道線','鉄道','電鉄','線','支線'):x=x.replace(y,'')
    return x
def _opcore(x):
    # N05 사업자 칸의 「X旅客鉄道（旧国鉄）」는 국철 시절 기록도 같은 이름으로 적혀 있어 日本国有鉄道로도 본다
    x=x or ''
    return [re.sub(r'(株式会社|\(株\)|（株）|（旧国鉄）)','',x)]+(['日本国有鉄道'] if '旧国鉄' in x else [])
def _nfull(x):return variants(re.sub(r'[（(].*?[)）]','',x or ''),no=True)
def n5_name_ok(f,names,lt):
    """N05 조각 f(이름, 사업자, …)가 그 칸의 노선 이름과 맞는가. 이름 줄기가 2자 미만이면(「本線」「鉄道線」 → 빈 줄기, 「境線」 → 「境」)
    짧은 줄기가 남의 이름 안에 들어가 아무 노선과도 맞아 버린다. 그때는 N05 이름 전체가 그 노선 이름(별칭 포함)과 같거나
    N05 사업자 이름이 그 노선들의 사업자 가운데 하나와 맞을 때만 받는다 (10회차 G3-18: 平沼線 칸이 相鉄·京急 「本線」, 今津線 옛 今津 칸이 阪神 「本線」을 탔다)"""
    c_=ncore(f[0])
    if not any(a and (a in c_ or c_ in a) for a in names):return False
    if len(c_)>=2:return True
    if _nfull(f[0]) in {_nfull(lines[x]['name_ja']) for x in lt}|{_nfull(a) for x in lt for a in N05ALIAS.get(lines[x]['name_ja'],())}:return True
    os_=_opcore(f[1])
    return any(o_ and q_ and (q_ in o_ or o_ in q_) for o_ in os_ for l_ in lt for n_ in LOPS.get(l_,()) for q_ in _opcore(n_))
# N05에서 다른 노선의 지선으로 기록된 노선
N05AL={k:tuple(v) for k,v in HT['N05AL'].items()}
def ends_far(eid):
    r=rows.get(eid)
    if not r:return 9
    # 원 좌표로 잰다. 선로 위로 옮긴 점(_on)은 잘못 잡은 선로(九蔵町: 420 m 옆 JR 선로) 위에 있어 거리가 0이 나와 N05로 바꾸지 못했다 (6회차 2026-11-28)
    e=ids[eid];A,B=lonlat(e['a']) or where(e['a']),lonlat(e['b']) or where(e['b']);c=r['coords']
    return max(seglen(c[0],A) if A else 0,seglen(c[-1],B) if B else 0)
if source_on('n05'):
    # gen_n05가 남긴 별칭: 손 대조 노선의 N05 노선 이름 (真田傍陽線 ↔ 菅原鹿沢線)
    N05ALIAS=json.load(open(os.path.join(CAND,'n05_alias.json'),encoding='utf-8'))
    zz=zipfile.ZipFile(N05Z);N5=[]
    for ft in json.loads(zz.read('UTF-8/N05-24_RailroadSection2.geojson').decode('utf-8'))['features']:
        p_=ft['properties'];g_=ft['geometry']
        try:ye=int(p_.get('N05_005e'))
        except (TypeError,ValueError):continue
        if ye>=9999:continue
        for l_ in (g_['coordinates'] if g_['type']=='MultiLineString' else [g_['coordinates']]):
            N5.append((p_.get('N05_002',''),p_.get('N05_003',''),ye,[(round(c[0],6),round(c[1],6)) for c in l_]))
    N5G=collections.defaultdict(set)
    for i,(*_,l_) in enumerate(N5):
        for x in l_:N5G[(int(x[0]*20),int(x[1]*20))].add(i)
    for e in edges:
        if e['id'] in CUR or ends_far(e['id'])<=.3:continue
        A,B=where(e['a']),where(e['b']);y=CLOSEY.get(e['id'])
        if not A or not B or not y:continue
        lt=LT(e['id']);names={ncore(lines[x]['name_ja']) for x in lt}|{a for x in lt for a in N05AL.get(x,())}|{ncore(a) for x in lt for a in N05ALIAS.get(lines[x]['name_ja'],())}
        y2=max(y,LEGALY.get(e['id'],y))
        cand=set()
        for X in range(int(min(A[0],B[0])*20)-1,int(max(A[0],B[0])*20)+2):
            for Y in range(int(min(A[1],B[1])*20)-1,int(max(A[1],B[1])*20)+2):cand|=N5G.get((X,Y),set())
        P_=[N5[i] for i in sorted(cand) if y-3<=N5[i][2]<=y2+2 and n5_name_ok(N5[i],names,lt)]
        if not P_:continue
        DATA['n05']=[(n_,co,l_) for n_,co,ye,l_ in P_];G_=collections.defaultdict(list)
        for i,(_,_,l_) in enumerate(DATA['n05']):
            sn=set()
            for u,v in zip(l_,l_[1:]):
                for a_ in range(int(min(u[0],v[0])*GC),int(max(u[0],v[0])*GC)+1):
                    for b_ in range(int(min(u[1],v[1])*GC),int(max(u[1],v[1])*GC)+1):sn.add((a_,b_))
            for c_ in sn:G_[c_].append(i)
        GRID['n05']=G_
        # 영업km가 두 역의 직선거리보다 짧으면 km 쪽이 틀린 것이다. 직선거리로 길이를 맞춘다
        k=max(km.get(e['id']) or 0,seglen(A,B)*1.1)
        c=pick('n05',lt,A,B,k,True,1.2,1.2)
        # 영업km의 두 배를 넘는 선은 다른 노선의 조각을 탄 것이다 (DB 감사 DBA-017: 前橋線 0.4km 구간에 15km 선)
        if not c or c['lvl']>=2 or c['far']>.5 or c['gap']>max(.3,.2*c['L']) or c['L']>2*k+.5:st['n05_miss']+=1;continue
        if e['id'] in rows:st['n05_replace']+=1
        c['plat']='';rows[e['id']]=row(e['id'],c,c['path']);st['N05-24']+=1
        meta[e['id']]=dict(L=c['L'],own=round(c['own'],2),gap=round(c['gap'],2),src='n05',lvl=c['lvl'])
    DATA.pop('n05',None);GRID.pop('n05',None)
# 2c. 국토지리원 최적화 벡터 타일의 철도 중심선(RailCL). 받아 둔 타일이 덮는 현행 칸을 RailCL 경로로 바꾼다(tools/gsi_match.py).
# 안내 선형은 그 칸이 지금 그려지는 선이다: N02(옛 판 포함)·OSM 행, 보정 행(source_patch/geometry의 add·replace, overrides/geometry 채움), osm_manual.
# 안내 선형은 RailCL을 고르는 데만 쓰고 좌표는 모두 RailCL 것이라 OSM 안내 칸도 PDL 1.0 선형이 된다(ODbL 좌표가 남지 않음).
# 한 칸 안에서 안내 선형과 섞지 않는다. 받지 못하면 그 칸 전체를 안내 선형으로 둔다. 패스(띠·허용 종류)는 앞 패스에서 실패한 칸에만 차례로 넓힌다:
#  1차: 노선 종류별 RailCL 종류(아래 gsi_codes), 띠·하우스도르프 60 m
#  2차: 모든 RailCL 종류(측선·삭도 제외)를 쓰되 다른 소속 종류는 무게 3배 (지리원이 소속을 다르게 적은 칸: 직통 구간·제3섹터·지하 구간)
#  3차: 안내 선형이 60 m 띠를 벗어나거나(하우스도르프·경로 없음·끝 투영 실패·빈 띠·덮음) 영업 km보다 15 % 넘게 짧은 칸만, 띠·하우스도르프 300 m.
#       찾은 경로가 받은 타일 밖으로 나가면 받지 않는다
#  이웃 끝 맞추기(아래 3) 뒤: 아직 못 받은 N02·OSM 칸을 맞춘 끝으로 한 번 더 찾고, 받으면 경로 끝을 맞춘 자리로 옮긴다(이웃과 틈 0)
# 영업 km 맞음은 선형 검사와 같은 범위(0.8K-0.2~1.2K+0.2)이고, 안내 선형도 하한 밑인 칸(영업 km가 실제보다 긴 칸)만 하한을 두 역 사이 직선거리의 1.05배까지 내린다.
# 안내 선형부터 범위 밖인 칸은 안내 길이 ±5 %+50 m도 받고, 신칸센은 선형 검사처럼 직선거리 기준만 본다(아래 gsi_fit).
# 노선 종류별 1차 RailCL 종류: JR은 JR, 사철은 JR以外·地下鉄, 지하철은 地下鉄·JR以外, 노면은 路面·JR以外,
# 모노레일·신교통은 JR以外·地下鉄·特殊鉄道, 강삭·가이드웨이 버스·자기부상은 JR以外·特殊鉄道. 타일 묶음은 tools/gsi_railcl.py가 data/imports에 푼다
GSI_TAG='GSI-RailCL-2026-12-14'
def gsi_codes(t):
    s=set()
    for x in t:
        l=lines[x];ty=l.get('type')
        if l.get('family')=='jr':s.add('JR')
        elif ty=='subway':s|={'地下鉄','JR以外'}
        elif ty=='tram':s|={'路面','JR以外'}
        elif ty=='rail':s|={'JR以外','地下鉄'}
        elif ty in ('monorail','agt'):s|={'JR以外','地下鉄','特殊鉄道'}
        elif ty in ('cable','guideway_bus','maglev'):s|={'JR以外','特殊鉄道'}
    return s
def gsi_spike(c):
    for a,b,q in zip(c,c[1:],c[2:]):
        if seglen(a,b)>.05 and seglen(b,q)>.05:
            cs=math.cos(math.radians(b[1]));u=((a[0]-b[0])*cs,a[1]-b[1]);v=((q[0]-b[0])*cs,q[1]-b[1])
            nn=math.hypot(*u)*math.hypot(*v)
            if nn and (u[0]*v[0]+u[1]*v[1])/nn>.5:return True
    return False
# 12회차 규칙 3 (지리원 경로 150°+ 되돌이 거부). 지리원 경로가 앞뒤 35 m 창에서 150° 넘게 되돌아오면(되돌이) 지리원 그래프에서 건넘선·측선을 타고 갔다 되돌아온 길이다
# (高岡 氷見線 169°: 본선에서 옆 선로로 건너 110 m 거슬러 갔다 다시 나옴, 富山 軌道線 荒町–中町·中町–西町, 志摩線 鳥羽 끝 12 m 바늘). 그 경로는 받지 않고 다음 패스(넓은 띠·다른 종류)로 다시 찾고,
# 끝내 못 받으면 안내 선형을 쓴다(안내 선형의 같은 꺾임은 아래 3f가 둥글린다). 120°~150°도 같은 「건너뜀」으로 본다: 갈라지는 두 선로의 V자 끝까지 갔다 옆 선로로 건너 되돌아오는 길
# (大崎–西大井 141°: 山手貨物線 쪽 선로 끝에서 品鶴線 쪽 선로로 건너뜀)은 꺾인 두 다리가 서로 다른 선로라 150°에 못 미친다. 본선 선로는 35 m 창에서 120°를 넘게 꺾이지 않는다.
# 실제 스위치백(data/overrides/geometry_exceptions.json에 tile_turn으로 적은 칸: 二本木·出雲坂根·立野·箱根登山 出山·大平台)은 받는다. 안내 선형(N02)도 같은 V자를 그리는 곳이 있어(大崎) 안내 선형으로는 가르지 않는다.
# gsi_spike(50 m 넘는 두 다리가 120° 넘게 꺾임)는 다리가 짧은 되돌이를 놓쳤다
GSI_REV_DEG,GSI_JUMP_DEG,GSI_REV_WIN=150.0,120.0,.035
def _wturns(c,W=GSI_REV_WIN):
    """꼭짓점마다 선을 따라 앞뒤 W km(끝에서는 있는 만큼) 떨어진 점으로 잰 꺾인 각. [(각, 꼭짓점)]"""
    if len(c)<3:return []
    cum=[0.0]
    for a,b in zip(c,c[1:]):cum.append(cum[-1]+seglen(a,b))
    T=cum[-1]
    def at(s):
        i=max(0,min(len(c)-2,bisect.bisect_right(cum,s)-1));sl=cum[i+1]-cum[i];t=0 if sl==0 else (s-cum[i])/sl
        return (c[i][0]+(c[i+1][0]-c[i][0])*t,c[i][1]+(c[i+1][1]-c[i][1])*t)
    out=[]
    for i in range(1,len(c)-1):
        B=at(max(0.0,cum[i]-W));F=at(min(T,cum[i]+W));V=c[i];cs=math.cos(math.radians(V[1]))
        u=((V[0]-B[0])*cs,V[1]-B[1]);v=((F[0]-V[0])*cs,F[1]-V[1]);nn=math.hypot(*u)*math.hypot(*v)
        if seglen(B,V)<.001 or seglen(V,F)<.001 or not nn:continue
        out.append((math.degrees(math.acos(max(-1,min(1,(u[0]*v[0]+u[1]*v[1])/nn)))),V))
    return out
def gsi_reverse(cc,eid):
    if eid in _REAL_TURN:return False
    return any(a>=min(GSI_REV_DEG,GSI_JUMP_DEG) for a,_ in _wturns([tuple(x) for x in cc]))
def _yrows(d):
    out=[]
    for f_ in sorted(glob.glob(os.path.join(d,'*.yaml'))):
        for l_ in open(f_,encoding='utf-8'):
            if l_.startswith('- '):out.append(json.loads(l_[2:]))
    return out
# 안내 선형: 칸 → (좌표, 종류). 보정 행은 컴파일에서 원본 위에 얹히므로 그 칸이 실제로 그려지는 선이다.
# 컴파일이 빼는 칸(source_patch/edges의 drop: 나눈 칸의 옛 칸)은 지도에 없으므로 찾지 않는다. 찾으면 이웃 끝 맞추기만 흔든다(山手貨物線 駒込–田端信号場)
_EDROP={x['id'] for x in _yrows(os.path.join(ROOT,'data','overrides','source_patch','edges')) if x.get('patch')=='drop'}
GUIDE={}
for eid in sorted(rows):
    r=rows[eid]
    if eid in CUR and eid not in _EDROP and r.get('match')!='straight' and (r['source'].startswith('N02-') or r['source']=='osm'):
        GUIDE[eid]=([tuple(x) for x in r['coords']],'osm' if r['source']=='osm' else ('n02_legacy' if r['source'] in LEGACY else 'n02'))
for _x in _yrows(os.path.join(ROOT,'data','overrides','geometry')):
    if _x['edge'] in CUR and _x['edge'] not in _EDROP and _x['edge'] not in rows and source_on({'N05-24':'n05'}.get(_x.get('source'),_x.get('source'))):GUIDE[_x['edge']]=([tuple(x) for x in _x['coords']],'patch')
for _x in _yrows(os.path.join(ROOT,'data','overrides','source_patch','geometry')):
    if _x['edge'] in CUR and _x['edge'] not in _EDROP and _x.get('patch') in ('add','replace') and len(_x.get('coords') or ())>=2:GUIDE[_x['edge']]=([tuple(x) for x in _x['coords']],'patch')
EKEY={f"{e['seed_line']}|{e['a']}|{e['b']}":e['id'] for e in ids.values()}
# 실제 스위치백·급곡선으로 적은 칸(선형 검사 tile_turn 허용). 규칙 3(지리원 되돌이 거부)과 3f(급꺾임 둥글리기)가 이 칸은 건드리지 않는다
_EXC=json.load(open(os.path.join(ROOT,'data','overrides','geometry_exceptions.json'),encoding='utf-8'))
_REAL_TURN={EKEY.get(x.get('edge_key')) for x in _EXC if 'tile_turn' in (x.get('checks') or [])}-{None}
OSM_MANUAL=json.load(open(os.path.join(ROOT,'data','overrides','osm_manual.json'),encoding='utf-8'))
if source_on('osm'):
    for _k,_fx in OSM_MANUAL.items():
        if _k in EKEY and EKEY[_k] in CUR and EKEY[_k] not in _EDROP:GUIDE[EKEY[_k]]=([tuple(x) for x in _fx['coords']],'osm')
# 종착역 끝: 그 칸의 노선(seed_line) 현행 칸이 그 노드에 하나뿐이다. 그 끝 150 m 안에서는 측선·숨김 표시 RailCL도 쓴다(끝 역 배선이 측선으로 적힌 곳)
_TERMC=collections.Counter()
for e in edges:
    if e['id'] in CUR and e['a']!=e['b']:_TERMC[(e['seed_line'],e['a'])]+=1;_TERMC[(e['seed_line'],e['b'])]+=1
def gsi_term(eid):
    e=ids[eid];return (_TERMC[(e['seed_line'],e['a'])]==1,_TERMC[(e['seed_line'],e['b'])]==1)
GSI_BAND3=.3
GSI_BAND_OFF=('haus','nopath','ends','empty','cover')
GSI_FAIL={}     # 칸 → 패스별 실패 까닭, 안내 종류
GSI_DONE={}     # 칸 → 받은 패스
# 보정 행을 안내로 받은 칸의 지리원 행. 보정 행은 원래 이웃 끝 맞추기가 끝난 뒤 컴파일에서 얹혔으므로, 끝 맞추기는 전처럼 원래 행으로 하고
# 그 뒤(아래 3c)에 이 행의 두 끝을 보정 행의 두 끝으로 옮겨 넣는다. 이웃 칸과의 관계(틈)는 보정 행을 쓰던 때와 같다
GSI_PATCH={}
GSI_GUIDE_TOL=(.05,.05)   # 안내 선형 길이 둘레 허용(비율, km)
def gsi_fit(eid,guide):
    """영업 km 맞음 범위. 안내 선형이 하한 밑이면(영업 km가 실제보다 긴 칸) 두 역 사이 직선거리 1.05배까지 내린다. 안내 선형이 범위 안인 칸은 그 범위를 지킨다.
    안내 선형부터 범위 밖인 칸(선형 검사 예외로 적은 칸: 영업 km 기준점이 승강장과 다른 곳·이설 뒤 km가 남은 곳)은 안내 선형 길이 ±5 %+50 m도 받는다.
    신칸센은 영업 km가 나란한 재래선 km라 선형 검사(check_geometry)와 같이 직선거리 기준(1.4배+1 km 아래)만 본다.
    전에는 두 경우 모두 하우스도르프 30 m 안으로 같은 선로를 찾고도 버렸다(東北·上越·九州新幹線, 東海道本線 大垣–新垂井, 선형 3단계 전국 적용)"""
    k_=km.get(eid);L0=pathlen(guide);lo_s,hi_s=gsi_match.fit_range(k_,L0)
    e=ids[eid];A,B=POS0.get(e['a']),POS0.get(e['b'])
    D=seglen(A,B) if A and B else seglen(guide[0],guide[-1])
    g_=(L0*(1-GSI_GUIDE_TOL[0])-GSI_GUIDE_TOL[1],L0*(1+GSI_GUIDE_TOL[0])+GSI_GUIDE_TOL[1])
    if is_shin(LT(eid)):return min(g_[0],D),max(g_[1],1.4*D+1.0)
    lo,hi=gsi_match.fit_range(k_,L0,D,relax=bool(k_) and L0<lo_s)
    if k_ and not (lo_s<=L0<=hi_s):lo,hi=min(lo,g_[0]),max(hi,g_[1])
    return lo,hi
def gsi_accept(eid,p_,fr):
    """찾은 경로를 줄이고 선형 검사 기준을 다시 본다. 받으면 좌표, 아니면 까닭.
    끝 부근에서 갈라지는 선로를 갔다 돌아오는 꺾임을 지우고, 줄인 뒤의 선으로 선형 검사(check_geometry)와 같은 기준을 다시 본다.
    영업 km 맞음은 이웃 끝 맞추기로 길이가 조금 바뀌어도 넘지 않게 20 m 여유를 두고, 50 m 넘는 두 다리가 60도 안으로 꺾이면(되돌아감) 받지 않는다"""
    cc_=simplify(despike(list(p_)),SIMPLIFY_M);L_=pathlen(cc_)
    if km.get(eid) and not (fr[0]+.02<=L_<=fr[1]-.02):return None,'fit_margin'
    if gsi_spike(cc_):return None,'spike'
    if gsi_reverse(cc_,eid):return None,'reverse'
    return [[round(x,6),round(y,6)] for x,y in cc_],None
def gsi_anchor(eid):
    """2·3차 패스의 고정점: 칸 두 끝 노드에서 1차로 받은 같은 노선 이웃 칸의 끝(여럿이면 평균). 없으면 None"""
    e=ids[eid];out=[]
    for n in (e['a'],e['b']):
        P=[rows[x['id']]['coords'][-1 if x['b']==n else 0] for x in byline[e['seed_line']].get(n,()) if x['id']!=eid and GSI_DONE.get(x['id'])==1 and x['id'] not in GSI_PATCH]
        out.append((sum(p[0] for p in P)/len(P),sum(p[1] for p in P)/len(P)) if P else None)
    return tuple(out)
def gsi_try(eid,guide,passes=(1,2,3),why=None,anchor=(None,None)):
    """패스(1~3차)로 찾는다. 받으면 (좌표, 정보, 패스), 아니면 (None, 패스별 까닭, None). why는 앞서 실패한 패스의 까닭"""
    lt=LT(eid);cs1=gsi_codes(lt);k_=km.get(eid);shin=is_shin(lt)
    if not cs1:return None,['nocodes'],None
    fr=gsi_fit(eid,guide);term=gsi_term(eid);fo=gsi_match.ALL_RT-cs1;why=list(why or [])
    L0=pathlen(guide)
    for pas in passes:
        if pas==3 and not (any(w in GSI_BAND_OFF for w in why) or (k_ and L0<.85*k_)):break
        kw=dict(term=term,fit=fr)
        if pas>=2:kw.update(foreign=fo,anchor=anchor)
        if pas==3:kw.update(band=GSI_BAND3,haus=GSI_BAND3)
        p_,i_=gsi_match.match(RCL,guide,cs1,k_,shin,**kw)
        if p_:
            cc_,bad=gsi_accept(eid,p_,fr)
            if cc_:return cc_,i_,pas
            i_=bad
        why.append(i_)
        if i_ in ('tiles','nodata'):break
    return None,why,None
if source_on('gsi_bvmap'):
    import gsi_match
    RCL=gsi_match.RailCL(os.path.join(IMP,'gsi','optimal_bvmap-v1'))
    if RCL.ok:
        # 1차를 모든 칸에 먼저 돌고, 2·3차는 1차로 받은 이웃 칸 끝을 고정점으로 삼아 실패한 칸에만 돈다
        for stage in (1,2):
          for eid in sorted(GUIDE):
            guide,kind=GUIDE[eid]
            if len(guide)<2 or eid in GSI_DONE:continue
            if stage==1:cc_,info_,pas=gsi_try(eid,guide,(1,))
            else:
                f_=GSI_FAIL.get(eid)
                if not f_ or f_['why'][0] in ('tiles','nodata','nocodes'):continue
                cc_,info_,pas=gsi_try(eid,guide,(2,3),f_['why'],gsi_anchor(eid))
            if not cc_:
                if info_==['nocodes']:st['gsi_nocodes']+=1
                GSI_FAIL[eid]=dict(why=info_,guide=kind);continue
            GSI_FAIL.pop(eid,None)
            nr_=dict(edge=eid,source=GSI_TAG,coords=cc_)
            if kind!='patch' and eid in rows and rows[eid].get('plat'):nr_['plat']=rows[eid]['plat']
            # 보정 행을 안내로 받은 칸은 컴파일이 그 보정 행을 얹지 않는다(lib._patch의 guide 'patch'). 지리원 타일이 없는 체크아웃에서는 이 행이 생기지 않아 보정 행이 그대로 쓰인다
            if kind=='patch':nr_['guide']='patch';GSI_PATCH[eid]=nr_
            else:rows[eid]=nr_
            GSI_DONE[eid]=pas;st['gsi']+=1;st[f'gsi_p{pas}']+=1;st['gsi_from_'+kind]+=1
            # 끝 맞추기 전 두 끝(1차로 받은 칸 끝이 뒤 패스 때문에 얼마나 옮겨졌는지 잰다)
            meta.setdefault(eid,{})['gsi']=dict(L=round(info_['L'],3),L0=round(info_['L0'],3),haus=round(info_['haus'],4),cover=round(info_['cover'],3),pas=pas,guide=kind,ends=[cc_[0],cc_[-1]])
    else:print('지리원 RailCL이 data/imports에 없어 건너뜁니다')
# 3. 같은 노선의 이웃 구간 끝을 맞춘다. 끊겨 보이는 곳은 대개 끝점이 어긋난 곳이다
# 지리원 RailCL은 N02와 한 계열로 본다(이웃 끝을 평균 자리로 모은다). OSM·N05와는 섞지 않는다
def famil(r):return 'osm' if r['source']=='osm' else ('n05' if r['source']=='N05-24' else 'n02')
def end_of(eid,n):return -1 if ids[eid]['b']==n else 0
def join(L_,n):
    """한 노드에서 만나는 같은 노선의 구간 끝을 한 점으로 모은다"""
    fam={famil(rows[e]) for e in L_}
    # 계열이 섞이면 현행 칸은 옮기지 않으므로, 같은 계열의 현행 칸끼리 먼저 모은다.
    # 지리원 칸과 N02 칸이 만나는 역에 같은 노선 폐선(N05) 칸이 함께 있으면 현행 두 칸 끝이 벌어진 채 남았다(北陸本線 敦賀 42 m, 선형 3단계 전국 적용)
    if len(fam)>1:
        for f_ in sorted(fam):
            sub=[e for e in L_ if e in CUR and famil(rows[e])==f_]
            if len(sub)>1:join(sub,n)
    P=[rows[e]['coords'][end_of(e,n)] for e in L_]
    far=max(seglen(p,q) for p in P for q in P)
    if far<1e-5:return
    if far>.6:st['join_far']+=1;return
    # 현행 칸과 폐선 칸이 섞인 묶음은 예전대로 평균 자리로 모은다(그 묶음의 끝 자리는 옛 직통 판정 각에 쓰인다: 横川 可部線 1930~1962)
    homo=all(e in CUR for e in L_) or all(e not in CUR for e in L_)
    if len(fam)==1 and far>JOIN_APART and homo:
        # 끝들이 30 m 넘게 흩어져 있으면(같은 법정 노선의 지선·별선이 다른 승강장 선로에서 끝남: 大宮 埼京線, 大阪 うめきた, 松島 접속선) 평균 자리로 모으지 않는다.
        # 30 m 안에 모인 끝 묶음 가운데 가장 큰 묶음의 자리를 모일 점으로 삼아(가장 큰 묶음이 둘 이상이면 평균 자리), 그 묶음 칸은 그대로 두고 30 m 넘게 떨어진 칸은 긴 테이퍼로 옮긴다(12회차 규칙 2).
        # 현행 칸끼리, 또는 폐선 칸끼리만 있는 묶음에만 쓴다
        m=_anchor(L_,P,n)
    elif len(fam)==1:m=[round(sum(p[0] for p in P)/len(P),5),round(sum(p[1] for p in P)/len(P),5)]
    else:
        # N02와 OSM 좌표를 서로 옮기지 않는다. 둘 다 역 좌표로 잇는다
        m=where(n)
        if not m:return
        m=[round(m[0],5),round(m[1],5)]
    # 폐선 구간 때문에 현행 구간의 끝을 옮기지 않는다. 역 좌표가 선로에서 떨어져 있으면 되돌아가는 꺾임이 생긴다
    mixed=len(fam)>1 and any(e in CUR for e in L_) and any(e not in CUR for e in L_)
    for e,p in zip(L_,P):
        r=rows[e];x=end_of(e,n)
        off=seglen(p,m)
        if off<1e-5 or (mixed and e in CUR):continue
        # 같은 계열이고 30 m 안이면 끝 하나만 옮기지 않고 끝에서 T(100 m와 칸 길이 40 % 가운데 짧은 쪽) 안의 꼭짓점을 거리에 따라 덜 옮긴다(끝 꺾임 없이 매끈하게).
        # 30 m 넘게 떨어지면 점을 끼우고, 30 m보다 짧은 칸은 끝만 옮긴다. 곧은 선(straight)은 그대로 둔다
        if len(fam)==1 and off<=.03 and len(r['coords'])>=3 and r.get('match')!='straight' and pathlen(r['coords'])>=.03:
            taper(r['coords'],x,m,p);st['join_taper']+=1
        elif len(fam)==1 and homo and off>JOIN_APART and long_taper(r,x,m,p):st['join_taper_long']+=1
        elif far<.03 and len(fam)==1 and len(r['coords'])>2:r['coords'][x]=m
        # 12회차 폐선 규칙(규칙 2의 폐선 판): 폐선 칸은 계열이 섞인 묶음(현행 N02·지리원 칸과 만나는 N05·OSM 폐선 칸)에서도 끝에 모일 점을 덧붙이지 않고 긴 테이퍼로 옮긴다.
        # 덧붙이면 끝 30 m 넘는 덧선이 칸 몸통과 직각으로 꺾였다(판 .30 z14 앞뒤 35 m 창 75°↑ 폐선 꺾임의 7할이 칸 끝 꼭짓점). 짧은 칸은 예전처럼 점을 덧붙인다
        elif e not in CUR and long_taper(r,x,m,p):st['join_taper_closed']+=1
        elif x==0:r['coords'].insert(0,m)
        else:r['coords'].append(m)
    st['joined']+=1
# 12회차 규칙 2 (선로 30 m 초과 이격 시 끝 모으기 제한). 끝을 30 m 넘게 옮겨야 하는 칸에 모일 점을 끝에 덧붙이면(직각 덧선) 다른 선로를 가로지르는 직각 꺾임·
# 이웃 칸과 겹쳐 되돌아오는 바늘이 생겼다(판 .30 z14 앞뒤 35 m 창 75°↑: 大宮 東北本線 90°, 大阪 東海道本線 93°, 松島 仙石東北ライン 113°·89°·겹침 바늘).
# 끝에서 T(옮길 거리의 JOIN_TAPER_K배, 100 m 이상, 칸 길이의 JOIN_TAPER_FRAC 이하) 안의 꼭짓점을 거리에 따라 덜 옮겨 꺾임을 tan⁻¹(1/K) 둘레로 누그러뜨린다.
# T가 옮길 거리의 JOIN_TAPER_MIN배보다 짧으면(짧은 칸) 테이퍼로도 꺾임이 커서 예전처럼 점을 덧붙인다. 끝은 모일 점 그대로라 같은 노선 끝 틈(tile_gap)은 그대로 0이다
JOIN_APART=.03
JOIN_TAPER_K,JOIN_TAPER_FRAC,JOIN_TAPER_MIN=2.5,.45,1.2
def long_taper(r,x,m,p):
    c=r['coords']
    if r.get('match')=='straight' or len(c)<2:return False
    off=seglen(p,m);T=min(max(.1,JOIN_TAPER_K*off),JOIN_TAPER_FRAC*pathlen(c))
    if T<JOIN_TAPER_MIN*off:return False
    taper(c,x,m,p,T);return True
def _anchor(L_,P,n):
    """끝 P(칸 L_의 n 쪽 끝)를 30 m 홑연결로 묶어 가장 큰 묶음의 평균 자리. 가장 큰 묶음이 둘 이상이거나 그 자리가 모든 끝의 평균 자리보다 역 자리에서 멀면 모든 끝의 평균 자리"""
    grp=[]
    for i,p in enumerate(P):
        hit=[g for g in grp if any(seglen(p,P[j])<=JOIN_APART for j in g)]
        grp=[g for g in grp if g not in hit]+[sorted([i]+[j for g in hit for j in g])]
    def mean(g):return (sum(P[j][0] for j in g)/len(g),sum(P[j][1] for j in g)/len(g))
    sz=sorted((len(g) for g in grp),reverse=True)
    # 가장 큰 묶음이 다른 묶음보다 커야(같은 선로의 칸이 모인 쪽이 뚜렷해야) 그 자리를 쓴다. 크기가 같으면(大宮 세 칸이 세 선로, 横川 두 끝 31 m) 예전처럼 모든 끝의 평균 자리다
    q=mean(list(range(len(P))))
    if not (len(sz)>1 and sz[0]==sz[1]):
        # 가장 큰 묶음 자리가 모든 끝의 평균 자리보다 역 자리에서 멀면 흩어짐이 다른 승강장 선로가 아니라 같은 선로 위 앞뒤 어긋남이라 평균 자리를 쓴다
        # (新小平 武蔵野線 23→34 m·越後湯沢 82→95 m·塩尻 37→52 m로 역에서 멀어졌다. 松島·大阪·武蔵白石은 가장 큰 묶음 자리가 역에 더 가깝다)
        g_=mean(max(grp,key=len));w_=where(n)
        if not w_ or seglen(g_,w_)<=seglen(q,w_):q=g_
    return [round(q[0],5),round(q[1],5)]
def taper(c,x,m,p,T=None):
    """끝(x=0 앞, -1 뒤)을 m으로 옮기고, 끝에서 칸을 따라 d만큼 들어간 꼭짓점은 (m-p)×(1-d/T)만큼 옮긴다"""
    if T is None:T=min(.1,.4*pathlen(c))
    dx,dy=m[0]-p[0],m[1]-p[1]
    idx=list(range(len(c))) if x==0 else list(range(len(c)-1,-1,-1))
    cum=[0.0]
    for a,b in zip(idx,idx[1:]):cum.append(cum[-1]+seglen(c[a],c[b]))
    for i,d in zip(idx,cum):
        if d>=T:break
        f=1-d/T;c[i]=[round(c[i][0]+dx*f,6),round(c[i][1]+dy*f,6)]
    c[idx[0]]=list(m)
for lid in sorted(byline):
    adj=byline[lid]
    for n in sorted(adj):
        L_=[e['id'] for e in adj[n] if e['id'] in rows]
        if len(L_)>1:join(L_,n)
# 끝이 역에서 멀면 역까지 잇는다. 현행 구간은 조금 더 멀어도 잇는다. 끊겨 보이는 것보다 낫다
for eid in sorted(rows):
    r=rows[eid];e=ids[eid];c=r['coords'];lim=1.2 if eid in CUR else .8
    A,B=where(e['a']),where(e['b']);pl=r.get('plat','')
    # 폐선 칸은 역 점을 덧붙이는 대신 긴 테이퍼로 끝을 역 점까지 옮긴다(위 끝 모으기와 같은 12회차 폐선 규칙). 테이퍼가 칸 길이에 비해 너무 길면 예전처럼 덧붙인다
    if A and 'a' not in pl and .3<seglen(c[0],A)<=lim:
        if not (eid not in CUR and long_taper(r,0,[round(A[0],5),round(A[1],5)],list(c[0]))):c.insert(0,[round(A[0],5),round(A[1],5)])
        st['tostation']+=1
    if B and 'b' not in pl and .3<seglen(c[-1],B)<=lim:
        if not (eid not in CUR and long_taper(r,-1,[round(B[0],5),round(B[1],5)],list(c[-1]))):c.append([round(B[0],5),round(B[1],5)])
        st['tostation']+=1
# 3b. 이웃 끝 맞추기 뒤 지리원 RailCL 다시 찾기. 끝이 승강장·이웃 선과 어긋나 1~3차에서 못 받은 N02·OSM 칸을 맞춘 끝으로 한 번 더 찾는다.
# 받은 경로의 두 끝은 맞춘 자리(이웃 칸 끝과 같은 점)로 옮겨(끝에서 100 m와 칸 40 % 가운데 짧은 쪽에 걸쳐 덜 옮김) 이웃과 틈을 남기지 않는다.
# 끝이 맞춘 자리에서 60 m 넘게 떨어지면 받지 않는다. 옮긴 뒤 영업 km 맞음·되돌아감을 다시 본다
if source_on('gsi_bvmap') and RCL.ok:
    for eid in sorted(GSI_FAIL):
        f_=GSI_FAIL[eid];r=rows.get(eid)
        if f_['guide']=='patch' or f_['why'][0] in ('tiles','nodata','nocodes') or not r or r['source']==GSI_TAG or r.get('match')=='straight':continue
        guide=[tuple(x) for x in r['coords']]
        if len(guide)<2:continue
        cc_,info_,pas=gsi_try(eid,guide)
        if not cc_:f_['rejoin']=info_;continue
        if seglen(cc_[0],guide[0])>.06 or seglen(cc_[-1],guide[-1])>.06:f_['rejoin']=['end_far'];continue
        taper(cc_,0,[round(guide[0][0],6),round(guide[0][1],6)],list(cc_[0]))
        taper(cc_,-1,[round(guide[-1][0],6),round(guide[-1][1],6)],list(cc_[-1]))
        L_=pathlen(cc_);fr=gsi_fit(eid,guide)
        if km.get(eid) and not (fr[0]<=L_<=fr[1]):f_['rejoin']=['fit_end'];continue
        if gsi_spike(cc_):f_['rejoin']=['spike_end'];continue
        if gsi_reverse(cc_,eid):f_['rejoin']=['reverse_end'];continue
        nr_=dict(edge=eid,source=GSI_TAG,coords=cc_)
        if r.get('plat'):nr_['plat']=r['plat']
        kind=f_['guide'];rows[eid]=nr_;GSI_DONE[eid]='rejoin';del GSI_FAIL[eid]
        st['gsi']+=1;st['gsi_rejoin']+=1;st['gsi_from_'+kind]+=1
        meta.setdefault(eid,{})['gsi']=dict(L=round(info_['L'],3),L0=round(info_['L0'],3),haus=round(info_['haus'],4),cover=round(info_['cover'],3),pas=f'rejoin{pas}',guide=kind)
# 3c. 보정 행을 안내로 받은 지리원 행을 넣는다. 두 끝을 보정 행의 두 끝으로 옮기고(60 m 안, 끝에서 100 m와 칸 40 % 가운데 짧은 쪽에 걸쳐 덜 옮김) 영업 km 맞음·되돌아감을 다시 본다.
# 어긋나면 그 칸은 보정 행 그대로 둔다(컴파일이 얹음)
for eid in sorted(GSI_PATCH):
    nr_=GSI_PATCH[eid];g_=GUIDE[eid][0];cc_=nr_['coords']
    if seglen(cc_[0],g_[0])>.06 or seglen(cc_[-1],g_[-1])>.06:bad='end_far'
    else:
        taper(cc_,0,[round(g_[0][0],6),round(g_[0][1],6)],list(cc_[0]));taper(cc_,-1,[round(g_[-1][0],6),round(g_[-1][1],6)],list(cc_[-1]))
        L_=pathlen(cc_);fr=gsi_fit(eid,g_)
        bad='fit_end' if km.get(eid) and not (fr[0]<=L_<=fr[1]) else ('spike_end' if gsi_spike(cc_) else ('reverse_end' if gsi_reverse(cc_,eid) else None))
    if bad:
        st['gsi']-=1;st[f'gsi_p{GSI_DONE.pop(eid)}']-=1;st['gsi_from_patch']-=1;meta.get(eid,{}).pop('gsi',None);GSI_FAIL[eid]=dict(why=[bad],guide='patch');continue
    rows[eid]=nr_
# 3d. 마지막 끝 맞추기 (11회차 1차 전수 점검 D7: z14 타일에서 같은 노선 끝이 1 m 넘게 벌어진 현행 12노드 16쌍).
# 위 3의 끝 맞추기는 (1) 원본 노선(seed_line)별로만 묶어 지금 같은 노선인 칸끼리 맞추지 않았고(普代: 久慈線 칸과 リアス線 칸, 新豊田: 岡多線 칸과 愛知環状線 칸),
# (2) 보정 행을 안내로 받은 지리원 칸(3c)은 끝 맞추기 뒤에 보정 행 끝 그대로 들어와 이웃과 1~17 m 벌어졌고(アプトいちしろ·土合·三井寺·西留辺蘂·奥泉·関ヶ原·大垣·富貴·福島町),
# (3) 컴파일이 얹는 보정 행 선형(source_patch, 田端 e_097201)과 이웃 칸 끝이 어긋났다(駒込 1.4 m).
# 현행 칸 가운데 지금 노선(edge_attr)이나 원본 노선을 하나라도 함께 하는 N02·지리원 계열 칸끼리, 끝이 30 m 안이면 한 점으로 모은다(평균 자리, 끝에서 덜 옮김은 3과 같음).
# 보정 행 선형은 컴파일이 그대로 얹으므로 옮기지 않고 그 끝을 모을 자리로 삼는다. OSM·N05 보정 행은 쓰지 않는다(ODbL·계열 분리).
# 土合(上越線 상하행선이 따로 놓인 구간)·アプトいちしろ(アプト式 구간 시작)도 노선 하나를 선 하나로 그리는 지도라 칸 끝(역)에서 잇는다. 두 칸이 서로 다른 선로를 따라가 끝이 벌어진 것이다
import lib as _lib
_PE={e_['id']:e_ for e_ in load('edges')}
_ANC={}
for x_ in _lib._rows(os.path.join(ROOT,'data','overrides','source_patch','geometry')):
    e_=x_.get('edge')
    if x_.get('patch') not in ('add','replace') or e_ not in _PE or str(x_.get('source','')).startswith(('osm','N05')):continue
    if (rows.get(e_) or {}).get('guide')=='patch':continue   # 지리원 칸이 그 보정 행을 대신함
    _ANC[e_]=x_['coords']
_LN=collections.defaultdict(set,{e_:set(v_) for e_,v_ in CURL.items()})
for e_,x_ in _PE.items():
    if x_.get('seed_line'):_LN[e_].add(x_['seed_line'])
_AT=collections.defaultdict(list)
for e_,x_ in _PE.items():
    # 칸 끝 노드를 바꾼 보정 행(source_patch/edges replace, 浜大津 e_008222)을 안내로 받은 지리원 칸은 좌표가 바뀐 끝을 따르므로 그 끝으로 본다
    own_=e_ in CUR and e_ in rows and e_ in ids and ((ids[e_]['a'],ids[e_]['b'])==(x_['a'],x_['b']) or rows[e_].get('guide')=='patch') and famil(rows[e_])=='n02' and rows[e_].get('match')!='straight'
    if own_ or e_ in _ANC:_AT[x_['a']].append(e_);_AT[x_['b']].append(e_)
for n_ in sorted(_AT):
    es_=sorted(set(_AT[n_]))
    if len(es_)<2:continue
    # 노선을 함께 하는 칸끼리 묶는다(한 칸이 두 노선이면 두 묶음을 잇는다)
    grp_=[]
    for e_ in es_:
        hit_=[g_ for g_ in grp_ if any(_LN[e_]&_LN[x_] for x_ in g_)]
        new_=[e_]+[x_ for g_ in hit_ for x_ in g_]
        grp_=[g_ for g_ in grp_ if g_ not in hit_]+[new_]
    for g_ in grp_:
        if len(g_)<2:continue
        def _c(e_):return _ANC[e_] if e_ in _ANC else rows[e_]['coords']
        def _x(e_):return -1 if _PE[e_]['b']==n_ else 0
        P_=[_c(e_)[_x(e_)] for e_ in g_]
        far_=max(seglen(p_,q_) for p_ in P_ for q_ in P_)
        if far_<1e-6:continue
        if far_>.03:st['join_final_far']+=1;continue
        A_=[_c(e_)[_x(e_)] for e_ in g_ if e_ in _ANC]
        if A_ and max(seglen(p_,q_) for p_ in A_ for q_ in A_)>1e-6:st['join_final_anchor_split']+=1;continue
        m_=[round(A_[0][0],6),round(A_[0][1],6)] if A_ else [round(sum(p_[0] for p_ in P_)/len(P_),6),round(sum(p_[1] for p_ in P_)/len(P_),6)]
        for e_ in g_:
            if e_ in _ANC:continue
            c_=rows[e_]['coords'];x_=_x(e_);p_=list(c_[x_])
            if seglen(p_,m_)<1e-6:continue
            if len(c_)>=3 and pathlen(c_)>=.03:taper(c_,x_,m_,p_)
            else:c_[x_]=list(m_)
        st['join_final']+=1
# 3e. 분기점·신호장 합류 (11회차 1차 동결 재계산 F2: 枇杷島分岐点 67 m, 相模大野分岐点 23 m, 分岐点（御花畑） 17 m, 分岐点（電鉄富山駅・エスタ前） 13 m,
# 宮古分岐 9 m, 駒井野信号場 7 m). 위 3·3d는 같은 노선 칸끼리만 끝을 맞춰, 다른 노선이 갈라지는 분기점·신호장에서는 갈라지는 노선의 끝이 본선에서 떨어져 있었다.
# 분기점·신호장 노드(kind junction·signal)에서 만나는 현행 N02·지리원 칸을, 「선로 연결 없음」 손 표(hand_tables JUNCTION_NOT)에 지금 이어지지 않는다고 적힌 노선 쌍만 빼고
# 한 점으로 모은다. 기준선은 그 노드를 지나는 본선이다: 컴파일이 칸에 끼우는 분기점(edge_insert)이면 그 원본 칸, 아니면 그 노드에서 이어지는 같은 노선 두 칸(가장 작은 칸 번호 쪽).
# 모일 점은 다른 노선 끝을 기준선 위로 내린 자리다. 본선 두 칸은 그 자리에서 다시 나누고(선 모양은 그대로), 갈라지는 노선의 끝은 그 점으로 옮긴다(30 m 안은 끝에서 덜 옮김, 넘으면 그 점을 끝에 더함).
# 끼우는 분기점은 컴파일이 그 점에서 원본 칸을 나눈다(rules.insert_point). 끝이 기준선에서 80 m 넘게 떨어지거나 보정 행 선형(옮기지 않는 끝)이 끼면 모으지 않고 센다.
# OSM·N05 칸은 다루지 않는다(ODbL·계열 분리)
from rules import proj_frac,split_coords,ovr,junction_not
JUNC_MAX=.08
# 생성 중 첫 컴파일 DB의 track_link는 분기점 끼우기·노드 나누기 전이라 이 노드들에 비어 있을 수 있어 쓰지 않는다. 분기점·신호장은 노선이 만나는 노드라 이어진 것으로 보고, 손 표가 끊긴다고 한 쌍만 뺀다
_JNOT={k_ for k_,v_ in junction_not(ovr('hand_tables.json')['tables']).items() if any((b_ or '9999')>AS_OF for _,b_ in v_)}
_EI_AT={x_['node']:x_['edge'] for x_ in ovr('edge_insert.json')['rows'] if not x_.get('merge')}
def _own(e_,n_=None):
    # 칸 끝 노드는 _PE(보정 행을 얹은 칸)로 본다. 노드 나누기 등으로 다른 쪽 끝만 바뀐 칸(電鉄富山 分岐点–富山駅 e_009232: 끝이 n_toyama → 정류장 노드)도
    # 그 노드 쪽 끝 자리가 원본과 같으면 다룬다
    if not (e_ in CUR and e_ in rows and e_ in ids and e_ in _PE and famil(rows[e_])=='n02' and rows[e_].get('match')!='straight'):return False
    if n_ is None:return (ids[e_]['a'],ids[e_]['b'])==(_PE[e_]['a'],_PE[e_]['b'])
    return (ids[e_]['a']==n_)==(_PE[e_]['a']==n_) and (ids[e_]['b']==n_)==(_PE[e_]['b']==n_)
_AT3E=collections.defaultdict(set)
for e_,x_ in _PE.items():
    for n2_ in (x_['a'],x_['b']):
        if _own(e_,n2_) or e_ in _ANC:_AT3E[n2_].add(e_)
def _toward(e_,n_):
    """칸 e_의 선형을 노드 n_ 쪽으로 끝나게 (뒤집었나, 좌표)"""
    c_=rows[e_]['coords'];return (False,c_) if _PE[e_]['b']==n_ else (True,c_[::-1])
def _put(e_,c_,rev_):
    rows[e_]['coords']=[list(p_) for p_ in (c_[::-1] if rev_ else c_)]
def _resplit(a_,b_,n_,m_):
    """노드 n_에서 이어지는 같은 노선 두 칸 a_(n_ 쪽으로 끝남)·b_(n_에서 시작)를 그 이은 선 위 m_에 가장 가까운 자리에서 다시 나눈다. 나눈 자리를 돌려준다"""
    ra_,ca_=_toward(a_,n_);rb_,cb_=_toward(b_,n_);cb_=cb_[::-1]
    L_=[list(p_) for p_ in ca_]+[list(p_) for p_ in cb_[1:]]
    _,_,i_,p_=proj_frac(L_,m_);p_=[round(p_[0],6),round(p_[1],6)]
    h_,t_=split_coords(L_,i_,p_)
    if len(h_)<2 or len(t_)<2 or pathlen(h_)<.005 or pathlen(t_)<.005:return None
    _put(a_,h_,ra_);_put(b_,t_[::-1],rb_);return p_
def _move_end(e_,n_,m_):
    c_=rows[e_]['coords'];x_=-1 if _PE[e_]['b']==n_ else 0;p_=list(c_[x_])
    g_=seglen(p_,m_)
    if g_<1e-6:return
    if g_>JOIN_APART:
        # 30 m 넘게 옮기는 끝은 직각 덧선 대신 긴 테이퍼로 옮긴다(12회차 규칙 2, join과 같음). 칸이 짧아 테이퍼로도 꺾임이 크면 점을 덧붙인다
        if long_taper(rows[e_],x_,m_,p_):st['join_junction_taper_long']+=1
        elif x_==0:c_.insert(0,list(m_))
        else:c_.append(list(m_))
    elif len(c_)>=3 and pathlen(c_)>=.03:taper(c_,x_,m_,p_)
    else:c_[x_]=list(m_)
for n_ in sorted(x_ for x_,k_ in NK.items() if k_ in ('junction','signal')):
    es_=sorted(e_ for e_ in _AT3E.get(n_,()) if e_ in CUR)
    main_=_EI_AT.get(n_)
    if main_ is not None and not _own(main_):main_=None
    if not es_ or (main_ is None and len(es_)<3):
        if es_:st['join_junction_few']+=1
        continue
    if any(e_ in _ANC for e_ in es_) or any(not _own(e_,n_) for e_ in es_):st['join_junction_skip_anchor']+=1;continue
    # 노선을 함께 하는 칸끼리 묶는다(3d와 같은 묶음, 지금 노선 기준)
    ch_=[]
    for e_ in es_:
        hit_=[g_ for g_ in ch_ if any(CURL[e_]&CURL[x_] for x_ in g_)]
        ch_=[g_ for g_ in ch_ if g_ not in hit_]+[sorted([e_]+[x_ for g_ in hit_ for x_ in g_])]
    ch_.sort()
    def _end(e_):return rows[e_]['coords'][-1 if _PE[e_]['b']==n_ else 0]
    def _pair(g_):
        """노드에서 이어지는 같은 노선 두 칸이면 (n_ 쪽으로 끝나는 칸, n_에서 시작하는 칸)"""
        if len(g_)!=2:return None
        a_,b_=g_
        if seglen(_end(a_),_end(b_))>1e-6:return None
        if _PE[a_]['a']==n_ and _PE[b_]['b']==n_:a_,b_=b_,a_
        if _PE[a_]['b']!=n_ or _PE[b_]['a']!=n_:return None
        return a_,b_
    if main_ is not None:
        R_=None;L_=rows[main_]['coords'];oth_=ch_
    else:
        prs_=[g_ for g_ in ch_ if _pair(g_)]
        if not prs_:st['join_junction_skip_shape']+=1;continue
        R_=prs_[0];a_,b_=_pair(R_)
        L_=list(_toward(a_,n_)[1])+list(_toward(b_,n_)[1][::-1][1:]);oth_=[g_ for g_ in ch_ if g_ is not R_]
    if any(len(g_)>2 or (len(g_)==2 and not _pair(g_)) for g_ in oth_):st['join_junction_skip_shape']+=1;continue
    # 손 표가 지금 선로가 이어지지 않는다고 한 노선 쌍은 모으지 않는다
    rl_=set().union(*(CURL[e_] for e_ in ([main_] if main_ else R_)))
    oth_=[g_ for g_ in oth_ if not any((n_,x_,y_) in _JNOT for e_ in g_ for x_ in CURL[e_] for y_ in rl_)]
    if not oth_:st['join_junction_skip_not_linked']+=1;continue
    pr_=[]
    for g_ in oth_:
        d_,_,_,p_=proj_frac(L_,_end(g_[0]));pr_.append((d_,p_))
    if max(d_ for d_,_ in pr_)>JUNC_MAX*1000:st['join_junction_far']+=1;continue
    m_=[sum(p_[0] for _,p_ in pr_)/len(pr_),sum(p_[1] for _,p_ in pr_)/len(pr_)]
    _,_,_,m_=proj_frac(L_,m_);m_=[round(m_[0],6),round(m_[1],6)]
    if R_ is not None:
        if seglen(_end(R_[0]),m_)>1e-6:
            m2_=_resplit(*_pair(R_),n_,m_)
            if m2_ is None:st['join_junction_skip_short']+=1;continue
            m_=m2_
    moved_=False
    for g_ in oth_:
        if all(seglen(_end(e_),m_)<1e-6 for e_ in g_):continue
        if len(g_)==2:
            # 다른 노선 두 칸도 그 선 위에서 m_에 가장 가까운 자리로 다시 나눈 뒤 그 끝을 m_으로 옮긴다
            _resplit(*_pair(g_),n_,m_)
        for e_ in g_:_move_end(e_,n_,m_)
        moved_=True
    if moved_:st['join_junction']+=1
# 3f. 지리원 경로를 받지 못해 안내 선형(N02·OSM)으로 남은 현행 칸의 급꺾임 둥글리기 (12회차 규칙 3의 뒤처리).
# 지리원 그래프에 그 선로가 없어(武蔵野線 武蔵浦和–与野 794: 別所信号場의 武蔵浦和 쪽 연결선이 RailCL에 없어 nopath) N02 선이 남으면, N02가 델타 연결선을 짧은 대각선으로 그린 모서리에서
# 앞뒤 35 m 창 118°처럼 실제 선로에 없는 꺾임이 난다. 앞뒤 35 m 창으로 75°를 넘는 꼭짓점을 그 앞뒤 t m 사이 2차 베지에 곡선으로 바꾼다(t는 40 m부터 20 m씩 늘려 70° 아래가 되는 가장 짧은 값,
# 칸 끝 10 m 안은 건드리지 않아 이웃 칸과의 끝은 그대로). 실제 스위치백·급곡선(data/overrides/geometry_exceptions.json에 tile_turn으로 적은 칸: 肥薩線 大畑, 松田連絡線)은 둥글리지 않는다.
# 선형 검사(check_geometry tile_turn)와 같은 창·각이다
ROUND_WIN,ROUND_DEG,ROUND_OK,ROUND_T0,ROUND_TMAX=.035,75.0,70.0,.04,.2
def _bez(B,V,F,n=16):return [(B[0]*(1-t)**2+2*V[0]*(1-t)*t+F[0]*t*t,B[1]*(1-t)**2+2*V[1]*(1-t)*t+F[1]*t*t) for t in (k/n for k in range(1,n))]
def round_corners(c):
    c=[tuple(x) for x in c];done=0
    for _ in range(4):
        ws=_wturns(c,ROUND_WIN)
        bad=[(a,V) for a,V in ws if a>ROUND_DEG]
        if not bad:break
        a,V=max(bad);i=c.index(V)
        cum=[0.0]
        for p,q in zip(c,c[1:]):cum.append(cum[-1]+seglen(p,q))
        lim=min(cum[i]-.01,cum[-1]-cum[i]-.01,ROUND_TMAX)
        def at(s):
            j=max(0,min(len(c)-2,bisect.bisect_right(cum,s)-1));sl=cum[j+1]-cum[j];t=0 if sl==0 else (s-cum[j])/sl
            return (c[j][0]+(c[j+1][0]-c[j][0])*t,c[j][1]+(c[j+1][1]-c[j][1])*t)
        best=None;t=ROUND_T0
        while t<=lim+1e-9:
            B,F=at(cum[i]-t),at(cum[i]+t)
            nc=[p for p,s in zip(c,cum) if s<cum[i]-t]+[B]+_bez(B,V,F)+[F]+[p for p,s in zip(c,cum) if s>cum[i]+t]
            best=nc
            if max((x for x,_ in _wturns(nc,ROUND_WIN)),default=0)<=ROUND_OK:break
            t+=.02
        if best is None:break
        c=best;done+=1
    return [[round(x,6),round(y,6)] for x,y in c],done
# 끝 바늘 빼기: 끝 맞추기(3·3d·3e)가 짧은 칸의 끝점을 바로 안쪽 꼭짓점 너머로 옮기면 선이 그 꼭짓점까지 갔다 150° 넘게 되돌아와 끝난다
# (富山 軌道線 荒町–中町·中町–西町 12 m, 志摩線 鳥羽–鳥羽（旧） 11 m). 끝점은 그대로 두고(이웃 칸과의 끝 틈 0 유지) 되돌아가는 안쪽 꼭짓점을 뺀다. 실제 스위치백 칸은 두지 않는다
END_BACK_DEG=150.0
def drop_end_back(c):
    c=[list(x) for x in c];k=0
    for _ in range(8):
        hit=False
        for j in ((1,0,2),(len(c)-2,len(c)-1,len(c)-3)):
            if len(c)<3:break
            v,e,w=j
            if not (0<=w<len(c)):continue
            cs=math.cos(math.radians(c[v][1]));u=((c[v][0]-c[w][0])*cs,c[v][1]-c[w][1]);t=((c[e][0]-c[v][0])*cs,c[e][1]-c[v][1])
            nn=math.hypot(*u)*math.hypot(*t)
            if nn and math.degrees(math.acos(max(-1,min(1,(u[0]*t[0]+u[1]*t[1])/nn))))>END_BACK_DEG:c.pop(v);k+=1;hit=True;break
        if not hit:break
    return c,k
for eid in sorted(rows):
    r=rows[eid]
    if eid not in CUR or eid in _REAL_TURN or r.get('match')=='straight':continue
    nc,k=drop_end_back(r['coords'])
    if k:r['coords']=nc;st['end_back_dropped']+=k;meta.setdefault(eid,{})['end_back']=k
for eid in sorted(rows):
    r=rows[eid]
    if eid not in CUR or eid in _REAL_TURN or r['source']==GSI_TAG or r.get('match')=='straight' or r['source']=='N05-24':continue
    nc,k=round_corners(r['coords'])
    if k:r['coords']=nc;st['round_corner']+=k;meta.setdefault(eid,{})['round']=k
# 3g. 폐선 칸의 끝 바늘 빼기·급꺾임 둥글리기 (12회차 폐선 선형 마감, 규칙 3·3f의 폐선 판). 판 .30 z14 앞뒤 35 m 창 75°↑ 폐선 꺾임은 대부분 N05·OSM 조각을 이은 자리의
# 직각 이음·뾰족한 되돌이였다. 현행 칸과 같은 창·각으로 끝 바늘(150°↑ 되돌아가는 안쪽 꼭짓점)을 빼고, 75°를 넘는 꼭짓점을 2차 베지에 곡선으로 둥글린다.
# N05도 둥글린다(현행에서 N05를 뺀 것은 지금 선로가 따로 있어서다). 실제 스위치백·급곡선으로 적은 칸(geometry_exceptions tile_turn)과 곧은 선은 두지 않는다
for eid in sorted(rows):
    r=rows[eid]
    if eid in CUR or eid in _REAL_TURN or r.get('match')=='straight':continue
    nc,k=drop_end_back(r['coords'])
    if k:r['coords']=nc;st['end_back_dropped_closed']+=k;meta.setdefault(eid,{})['end_back']=k
    nc,k=round_corners(r['coords'])
    if k:r['coords']=nc;st['round_corner_closed']+=k;meta.setdefault(eid,{})['round']=k
# 3h. 폐선 칸 끝 맞추기 (12회차 폐선 선형 마감, 옛 칸 끝 틈 tile_gap_old). 끝 모으기(join)는 본선 사슬 칸만 노선마다 묶고 가까운 끝만 옮겨,
# 한 노드에서 만나는 같은 노선(또는 분기점·신호장)의 폐선 칸 끝이 서로 수 m~수십 m 떨어진 채 남는 일이 있었다(北府中·東鹿越·嘉穂信号場 등):
# 한쪽은 현행 칸 끝에 붙고 다른 쪽은 역 점에 붙은 경우, 옛 선형 계통 칸이라 묶음에서 빠진 경우.
# 그 노드의 폐선 칸 끝을 묶음(같은 seed_line, 분기점·신호장이면 모두)마다 한 점으로 모은다. 모일 점은 다른 칸 끝과 가장 많이 겹친 끝(현행 칸과 이어진 자리),
# 같으면 역 점에 가장 가까운 끝이다. 0.3 km 안의 끝만 긴 테이퍼로 옮기고(테이퍼가 너무 길면 점을 덧붙임), 승강장 끝(plat)은 두지 않는다. 현행 칸은 건드리지 않는다
_ENDS=collections.defaultdict(list)
for eid in rows:
    e=ids[eid];c=rows[eid]['coords']
    if len(c)>=2 and e['a']!=e['b']:_ENDS[e['a']].append((eid,0,tuple(c[0])));_ENDS[e['b']].append((eid,-1,tuple(c[-1])))
for n_ in sorted(_ENDS):
    W=where(n_);jn=NK.get(n_) in ('junction','signal')
    grp=collections.defaultdict(list)
    for eid,x,p in _ENDS[n_]:
        if eid in CUR or ('a' if x==0 else 'b') in rows[eid].get('plat',''):continue
        grp['*' if jn else ids[eid]['seed_line']].append((eid,x,p))
    for g in grp.values():
        if len(g)<2 or max(seglen(p,q) for _,_,p in g for _,_,q in g)<=.001:continue
        def score(t):
            eid,x,p=t
            return (-sum(1 for o,_,q in _ENDS[n_] if o!=eid and seglen(p,q)<=.001),seglen(p,W) if W else 0)
        T=list(min(g,key=score)[2])
        for eid,x,p in g:
            d=seglen(p,T)
            if d<=.001 or d>.3:continue
            r=rows[eid];c=r['coords'];m=[round(T[0],6),round(T[1],6)]
            if not long_taper(r,x,m,list(p)):
                if x==0:c.insert(0,m)
                else:c.append(m)
            st['closed_end_merged']+=1
# 폐선 구간의 선이 영업km와 두 역 사이 직선거리를 모두 크게 넘으면(다른 선로로 돌아간 고리) 두 역 점을 곧게 잇는다.
# 선이 없는 구간은 지도에 그려지지 않아 끊겨 보이므로 지우지 않는다. 현행 구간은 선형 검사(check_geometry)가 따로 본다.
# 기준은 선형 검사의 km 허용(1.2K+0.2)과 직선 대비 1.4배+0.15 km를 함께 넘을 때다 (秋田市電 0.1 km 칸에 2 km 고리, 6회차 2026-11-28)
DETOUR=[]
def detour(c,k,A,B):
    D=seglen(A,B);L=pathlen(c)
    return L>1.4*D+.15 and k and L>1.2*k+.2,round(L,3),round(D,3)
for eid in sorted(rows):
    if eid in CUR:continue
    e=ids[eid];A,B=POS0.get(e['a']),POS0.get(e['b'])
    if not A or not B:continue
    bad,L,D=detour(rows[eid]['coords'],km.get(eid),A,B)
    if not bad:continue
    rows[eid]['coords']=[[round(A[0],5),round(A[1],5)],[round(B[0],5),round(B[1],5)]];rows[eid].pop('plat',None);rows[eid]['match']='straight'
    DETOUR.append([eid,km.get(eid),L,D]);st['detour_straight']+=1
# 자동 탐색이 다른 선로를 고른 구간. OSM 선로를 손으로 따라간 값이다
# 키는 노선|앞 노드|뒤 노드다. edge 번호는 노선이 늘면 밀린다
# 지리원 RailCL로 받은 칸(위 2c에서 이 값을 안내 선형으로 씀)은 바꾸지 않는다
for key,fx in OSM_MANUAL.items():
    if not source_on('osm'):break
    if key not in EKEY:raise SystemExit(f'osm_manual.json의 구간이 없습니다: {key}')
    eid=EKEY[key]
    if eid in GSI_DONE:continue
    rows[eid]=dict(edge=eid,source='osm',coords=fx['coords'])
# 3i. 보간 좌표 노드를 선로 위로 (12회차 2차 동결 독립 감사 1회차 F4). 위 1단계는 사슬 경로가 확실할 때(own≥.5)만 노드를 선 위 km 비율 지점으로 옮겨,
# 나머지 보간 노드는 두 이웃 역 직선 위에 남아 굽은 선로(伊香保線·水戸 本一丁目 등)에서 제 선형과 25~300 m 떨어졌다. 칸은 이미 km 비율로 잘렸으므로
# 닿는 칸이 모두 비-OSM 선형이고 그 노드 쪽 끝이 한 점(1 m 안)으로 모이면 노드를 그 절단점으로 옮긴다. OSM 선형이 닿는 노드는 옮기지 않는다(좌표에 OSM을 쓰지 않음).
# 감사 check_geometry interp(보간 노드–인접 선형 25 m)가 결과를 본다
_adj3i=collections.defaultdict(list)
for e_ in edges:_adj3i[e_['a']].append(e_);_adj3i[e_['b']].append(e_)
for nd,p_ in pos.items():
    if p_.get('source')!='interpolated' or p_.get('lat') is None or nd in POS_ORIG or nd in PU:continue
    es_=[e_ for e_ in _adj3i[nd] if e_['id'] in rows]
    if not es_ or any(rows[e_['id']]['source']=='osm' for e_ in es_):continue
    ends_=[tuple(rows[e_['id']]['coords'][0 if e_['a']==nd else -1]) for e_ in es_]
    if any(seglen(ends_[0],q_)>.001 for q_ in ends_):continue
    q_=(sum(a_ for a_,_ in ends_)/len(ends_),sum(b_ for _,b_ in ends_)/len(ends_))
    if seglen(q_,(p_['lon'],p_['lat']))<.0005:continue
    PU[nd]=(q_[0],q_[1],'interp_on_line');p_.update(lon=round(q_[0],6),lat=round(q_[1],6));st['interp_on_line']+=1
os.makedirs(os.path.join(SRC,'geometry'),exist_ok=True)
out=[rows[k] for k in sorted(rows)]
# 2019년 이전 판은 CC BY 4.0이 아니라 "商用可" 조건이라 다시 허락할 수 없다. 파일을 나눠 조건을 구분한다
dump('geometry/n02.yaml',[x for x in out if x['source'] not in LEGACY and x['source'] not in ('osm','N05-24',GSI_TAG)],'N02 선로에서 뽑은 edge별 선형. 2020·2024·2025판 (CC BY 4.0)')
dump('geometry/gsi.yaml',[x for x in out if x['source']==GSI_TAG],'国土地理院最適化ベクトルタイル 鉄道中心線(RailCL, 2026-12-14 수집)에서 뽑은 현행 구간 선형. 国土地理院コンテンツ利用規約(公共データ利用規約 第1.0版)')
dump('geometry/n02_legacy.yaml',[x for x in out if x['source'] in LEGACY],'N02 선로에서 뽑은 edge별 선형. 2005·2008·2015판 (商用可 조건, CC BY 4.0 아님)')
dump('geometry/n05.yaml',[x for x in out if x['source']=='N05-24'],'国土数値情報 鉄道時系列(N05) 2024판에서 뽑은 폐선 구간 선형. 非商用 조건, CC BY 4.0 아님')
dump('geometry/osm.yaml',[x for x in out if x['source']=='osm'],'OpenStreetMap 선로에서 뽑은 edge별 선형. ODbL 1.0. master.sqlite, rail.pmtiles에 넣지 않는다')
# 보간 좌표를 선로 위로 옮긴 값. 나머지 좌표는 그대로 둔다
if PU:
    for p in pos.values():
        p.pop('_on',None)
    dump('positions/positions.yaml',[POS_ORIG.get(p['node'],p) for p in pos.values() if p['node'] not in SPLIT_NEW],'노드 좌표')
# gen_source가 data/source를 지우고 다시 만들므로 여기서 쓴다
with open(os.path.join(SRC,'geometry','LICENSE.md'),'w',encoding='utf-8') as o:o.write(LICENSE)
# 지리원 대응 보고: 안내 선형이 받은 타일 범위 안인가(띠 60 m까지), 띠 안에 RailCL이 있는가, 받은 패스, 못 받은 칸의 패스별 까닭
GSI_REP={}
if source_on('gsi_bvmap') and RCL.ok:
    for eid in sorted(GUIDE):
        guide=GUIDE[eid][0]
        if len(guide)<2:continue
        tin=RCL.covered(guide);rcl=tin and RCL.near(guide)
        x=dict(guide=GUIDE[eid][1],tiles=tin,rcl=rcl,line=lines[ids[eid]['seed_line']]['name_ja'])
        if eid in GSI_DONE:x['pas']=GSI_DONE[eid]
        else:x.update({k_:v_ for k_,v_ in GSI_FAIL.get(eid,{}).items() if k_!='guide'})
        GSI_REP[eid]=x
        if not tin:st['gsi_out_tiles']+=1;continue
        st['gsi_in_tiles']+=1
        if rcl:st['gsi_in_tiles_rcl']+=1
        if eid in GSI_DONE:st['gsi_in_tiles_matched']+=1
        else:st['gsi_fallback_'+x['why'][-1]]+=1
os.makedirs(CAND,exist_ok=True)
json.dump(dict(stats=st,positions=PU,meta=meta,chain_fail=CHAINFAIL,detour_straight=DETOUR,gsi=GSI_REP),open(os.path.join(CAND,'geometry_report.json'),'w',encoding='utf-8'),ensure_ascii=False,indent=0,sort_keys=True)
print(dict(st),len(rows),len(edges))
