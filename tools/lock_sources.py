# -*- coding: utf-8 -*-
# data/imports의 스냅샷 판을 data/sources.lock에 적는다: 경로, 크기, sha256, 받은 날, 원천 URL, 도구 버전
# 받은 날은 파일 mtime이다. 체크아웃이나 복사로 mtime이 바뀌어도 sha256이 같으면 처음 적은 날을 유지한다
import sys,os,json,gzip,hashlib,datetime,platform,subprocess,urllib.parse
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from lib import *
OUT=os.path.join(ROOT,'data','sources.lock')
WIKI='https://ja.wikipedia.org/w/api.php'
SD='https://github.com/Seo-4d696b75/station_database'
NAMU='https://huggingface.co/datasets/heegyu/namuwiki'
# 스냅샷이 아니라 도구가 만든 파일. 받은 날이 없다
MADE={'n02/stations_2024.json':'tools/n02_stations.py','stationdb/old_lines.json':'tools/gen_old.py','n05/lines.json':'tools/gen_n05.py',
      'gsi/optimal_bvmap-v1/railcl.geojsonl':'tools/gsi_railcl.py'}
FIXED={'noritsubushi/lines.json':'https://www.noritsubushi.org/','wikidata/stations.json':'https://query.wikidata.org/sparql',
       'wiki/kana.json':WIKI,'wiki/station.json':WIKI,'wiki/titles.txt':WIKI,'wiki/titles2.txt':WIKI,'wiki/titles3.txt':WIKI,'wiki/old_titles.json':WIKI}
def url_of(rel):
    if rel in FIXED:return FIXED[rel]
    if rel.startswith('stationdb/'):return SD
    if rel.startswith('osm/'):return 'https://overpass-api.de/api/interpreter'
    if rel.startswith('n03/'):return 'https://nlftp.mlit.go.jp/ksj/gml/data/N03/N03-2025/'+os.path.basename(rel)
    if rel.startswith('naturalearth/'):return 'https://naciscdn.org/naturalearth/10m/physical/'+os.path.basename(rel)
    if rel.startswith('glyphs/'):return 'https://tiles.openfreemap.org/fonts/Noto%20Sans%20Regular/'+os.path.basename(rel)
    if rel.startswith('n02/') or rel.startswith('n05/'):
        y=os.path.basename(rel).split('_')[0]
        return f'https://nlftp.mlit.go.jp/ksj/gml/data/{y[:3]}/{y}/{os.path.basename(rel)}'
    if rel.startswith('namuwiki/'):return NAMU
    # 지리원 최적화 벡터 타일: 받은 z16 타일 목록(타일마다 sha256). 타일 묶음 자체는 저장소 밖에 둔다 (tools/gsi_railcl.py)
    if rel.startswith('gsi/optimal_bvmap-v1/'):return 'https://cyberjapandata.gsi.go.jp/xyz/optimal_bvmap-v1/{z}/{x}/{y}.pbf'
    if rel.startswith('wiki/'):
        r=json.load(gzip.open(os.path.join(IMP,rel),'rt',encoding='utf-8'))
        if r.get('title') and r.get('revid'):return f"https://ja.wikipedia.org/w/index.php?title={urllib.parse.quote(r['title'])}&oldid={r['revid']}"
        return WIKI
    return None
def sha(p):
    h=hashlib.sha256()
    with open(p,'rb') as f:
        for b in iter(lambda:f.read(1<<20),b''):h.update(b)
    return h.hexdigest()
def tippecanoe():
    try:
        r=subprocess.run(['tippecanoe','--version'],capture_output=True,text=True)
        return (r.stderr or r.stdout).strip().split()[-1]
    except OSError:return None
old={}
if os.path.exists(OUT):old={x['path']:x for x in json.load(open(OUT,encoding='utf-8'))['files']}
files=[]
for d,dn,fn in sorted(os.walk(IMP)):
    dn.sort()
    for f in sorted(fn):
        if f.startswith('.'):continue
        p=os.path.join(d,f);rel=os.path.relpath(p,IMP).replace(os.sep,'/');path='data/imports/'+rel
        x=dict(path=path,size=os.path.getsize(p),sha256=sha(p))
        if rel in MADE:x['made_by']=MADE[rel]
        else:
            o=old.get(path)
            x['received']=o['received'] if o and o['sha256']==x['sha256'] else datetime.date.fromtimestamp(os.path.getmtime(p)).isoformat()
            x['url']=url_of(rel)
        files.append(x)
# 원자료가 조용히 바뀌지 않게 앞 잠금과 견준 결과를 늘 알린다(9회차 보안 점검). 내용이 바뀌었거나 사라진 파일은 이름을 적는다.
# --check: 잠금을 고쳐 쓰지 않고, 바뀌었거나 사라졌거나 새로 생긴 스냅샷이 있으면 실패한다. all.sh가 생성 앞에서 돌린다(10회차 S11). 도구가 만든 파일(MADE)은
# 생성 단계가 다시 만드는 것이라 달라도 알리기만 한다. 일부러 새로 받았으면 인자 없이 한 번 돌려 잠금을 고쳐 적은 뒤 빌드한다
now={x['path']:x for x in files}
changed=sorted(p for p in now if p in old and old[p]['sha256']!=now[p]['sha256'])
gone=sorted(p for p in old if p not in now)
added=sorted(p for p in now if p not in old)
if old and (changed or gone or added):
    print(f'sources.lock 앞 잠금과 다름: 바뀜 {len(changed)}, 사라짐 {len(gone)}, 새로 {len(added)}')
    for p in (changed+gone)[:20]:print('  '+('바뀜 ' if p in now else '사라짐 ')+p)
if '--check' in sys.argv:
    if not old:raise SystemExit('data/sources.lock이 없습니다')
    made={'data/imports/'+k for k in MADE}
    bad=[p for p in changed+gone+added if p not in made]
    for p in [p for p in added if p not in made][:20]:print('  새로 '+p)
    if bad:raise SystemExit(f'원자료가 잠금과 다릅니다: {len(bad)}개. 일부러 새로 받은 것이면 python3 -I tools/lock_sources.py로 잠금을 고쳐 적은 뒤 다시 돌립니다')
    print('sources.lock 대조 통과',len(files));sys.exit(0)
# 항목마다 한 줄이라 판이 바뀌면 diff가 파일 단위로 보인다
head=dict(as_of=AS_OF,tools=dict(python=platform.python_version(),tippecanoe=tippecanoe()))
with open(OUT,'w',encoding='utf-8') as o:
    o.write(json.dumps(head,ensure_ascii=False)[:-1]+', "files": [\n')
    o.write(',\n'.join(json.dumps(x,ensure_ascii=False) for x in files))
    o.write('\n]}\n')
print('sources.lock',len(files))
