# -*- coding: utf-8 -*-
# 노선·운행 계통 식별 색의 Wikidata 사본과 그 사본에서 만든 보정 행 (docs/research/v1.1.0-route-display-design.md §6.2·§8.1).
#   python3 -I tools/dev/line_colors.py --fetch   Wikidata(CC0) SPARQL에서 일본어 위키 문서가 있는 항목의 P465(sRGB 색)·P31·P17을 받아
#                                                data/source/colors/wikidata_p465.json에 둔다(네트워크. 빌드는 이 사본만 읽는다)
#   python3 -I tools/dev/line_colors.py --check 파일…  운행 계통 행 꼴(services.json과 같은 꼴)의 수집 결과가 색·기호·꼴 칸 규칙(tools/colors.py)에 맞는지 미리 본다
#   python3 -I tools/dev/line_colors.py [--write] 사본으로 노선 색 행(data/overrides/line_color.json의 by=wikidata 행)을 다시 만들고,
#                                                운행 계통 정의(data/overrides/services.json)에서 색이 빈 계통에만 색과 근거를 채운다
# 노선 → 문서: 노선 행의 궤간 근거(data/source/lines gauge[].source 「ja.wikipedia 문서 (노선 문서)」). 표시 이름으로는 맞추지 않는다
# (根岸線·赤羽線처럼 같은 이름의 다른 노선 문서에 붙음). 운행 계통 → 문서: 정의 행 kana_source의 jawiki 「문서」.
# 받는 항목: P31이 철도 노선·운행 계통 계열(LINE_TYPES)인 것만. 사업자 항목(函館市企業局交通部)은 버린다. 색이 둘 이상인 항목도 버린다.
# 손 행(by가 wikidata가 아닌 행: 회사 공식 자료 등)은 그대로 두고, 같은 노선·구간 열쇠의 Wikidata 행을 만들지 않는다(손 행이 이김, 기간과 관계없이).
# 외부 요청의 User-Agent에는 연락처를 넣지 않는다
import json,os,re,sys,glob,collections,datetime,urllib.parse,urllib.request
ROOT=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','..')
SNAP=os.path.join(ROOT,'data','source','colors','wikidata_p465.json')
OUT=os.path.join(ROOT,'data','overrides','line_color.json')
SVC=os.path.join(ROOT,'data','overrides','services.json')
# 철도 노선·운행 계통 계열의 P31. 노선 종류(railway line·rapid transit line·tram line …), 운행 계통(train service …), 노선을 그 방식으로
# 적은 항목(AGT·모노레일·노면전차 체계 …)이다. 사업자(railway company Q249556)·교통망(Q18325841)은 넣지 않는다
LINE_TYPES={
 'Q728937':'railway line','Q10928149':'zairaisen','Q11424340':'Local Transport Line of JR','Q123741489':'JR main line','Q11484103':'main line',
 'Q15079663':'rapid transit line','Q843418':'mini-shinkansen','Q105967897':'branched subway line','Q107343049':'automated rapid transit railway line','Q858485':'high-speed railway line',
 'Q27997185':'tram line','Q15145593':'tram route','Q15145537':'light rail system line','Q12162186':'tram system','Q11480750':'city tram',
 'Q15141321':'train service','Q91908084':'passenger train service','Q124130104':'commuter rail service','Q1067164':'transport service itinerary',
 'Q125209036':'public transport route','Q1192191':'airport rail link','Q1731711':'tangential route','Q520381':'cross-city route','Q145179':'circle route',
 'Q2125658':'radial route','Q357685':'abandoned railway','Q420962':'heritage railway','Q2637759':'freight railway line','Q1326900':'single-track railway',
 'Q106542031':'funicular line','Q4826456':'automated guideway transit','Q187934':'monorail','Q639030':'people mover','Q207842':'medium-capacity rail transport system',
 'Q449727':'Alweg','Q11252807':'VONA','Q1199344':'rubber-tyred metro','Q5503':'rapid transit',
}
QUERY='''SELECT ?item ?title (GROUP_CONCAT(DISTINCT ?c;separator=",") AS ?cs) (GROUP_CONCAT(DISTINCT ?t;separator=",") AS ?ts) (GROUP_CONCAT(DISTINCT ?cty;separator=",") AS ?ctys) WHERE {
 ?item wdt:P465 ?c.
 ?art schema:about ?item; schema:isPartOf <https://ja.wikipedia.org/>; schema:name ?title.
 OPTIONAL{?item wdt:P31 ?t}
 OPTIONAL{?item wdt:P17 ?cty}
} GROUP BY ?item ?title'''
def _rows(d):
    for f in sorted(glob.glob(os.path.join(ROOT,'data','source',d,'*.yaml'))):
        for l in open(f,encoding='utf-8'):
            if l.startswith('- {'):yield json.loads(l[2:])
def line_titles():
    """노선 → 일본어 위키 문서 이름(궤간 근거의 노선 문서)"""
    out={}
    for l in _rows('lines'):
        for g in l.get('gauge') or []:
            m=re.search(r'ja\.wikipedia (.+?) \(노선 문서\)',g.get('source') or '')
            if m:out.setdefault(l['id'],m.group(1))
    return out
def service_titles(sv):
    """운행 계통 → 일본어 위키 문서 이름(읽기 근거 kana_source의 jawiki 「문서」)"""
    out={}
    for s in sv:
        m=re.search(r'jawiki「(.+?)」',s.get('kana_source') or '')
        if m:out[s['id']]=m.group(1)
    return out
def fetch():
    sv=json.load(open(SVC,encoding='utf-8'))
    want=set(line_titles().values())|set(service_titles(sv).values())
    d=urllib.parse.urlencode({'query':QUERY,'format':'json'}).encode()
    r=urllib.request.Request('https://query.wikidata.org/sparql',data=d,headers={'User-Agent':'Mozilla/5.0 (research)','Accept':'application/sparql-results+json','Content-Type':'application/x-www-form-urlencoded'})
    b=json.loads(urllib.request.urlopen(r,timeout=200).read())['results']['bindings']
    q=lambda v:[x.rsplit('/',1)[-1] for x in v.split(',') if x]
    rows=[]
    for x in b:
        t=x['title']['value'];c17=q(x.get('ctys',{}).get('value',''))
        # 일본 항목과 이 저장소 노선·계통이 가리키는 문서만 남긴다(다른 나라 노선·운동부 색은 받지 않음)
        if 'Q17' not in c17 and t not in want:continue
        rows.append(dict(q=q(x['item']['value'])[0],title=t,hex=sorted({h.upper() for h in x['cs']['value'].split(',') if h}),p31=sorted(q(x.get('ts',{}).get('value',''))),p17=sorted(c17)))
    rows.sort(key=lambda r:(r['title'],int(r['q'][1:])))
    os.makedirs(os.path.dirname(SNAP),exist_ok=True)
    doc={'설명':'Wikidata(CC0) 사본: 일본어 위키 문서가 있는 항목 가운데 P465(sRGB 색 hex)가 있는 것. 일본(P17 Q17) 항목과 이 저장소 노선·운행 계통이 가리키는 문서만. '
         'q 항목, title 일본어 위키 문서 이름(sitelink), hex P465 값(대문자, 여럿이면 모두), p31 인스턴스, p17 나라. tools/dev/line_colors.py --fetch가 쓰고 같은 도구가 읽는다',
         'fetched':datetime.date.today().isoformat(),'endpoint':'https://query.wikidata.org/sparql','query':QUERY,'rows':rows}
    with open(SNAP,'w',encoding='utf-8') as o:
        o.write(json.dumps({k:v for k,v in doc.items() if k!='rows'},ensure_ascii=False,indent=1)[:-2]+',\n "rows": [\n'+',\n'.join(json.dumps(r,ensure_ascii=False) for r in rows)+'\n ]\n}\n')
    print('사본',len(rows),'행 →',os.path.relpath(SNAP,ROOT))
def pick(snap,title):
    """문서 이름 → (항목, hex) 또는 (None, 버린 까닭)"""
    xs=[r for r in snap if r['title']==title]
    xs=[r for r in xs if set(r['p31'])&set(LINE_TYPES)] or (xs and [None])
    if not xs:return None,'없음'
    if xs==[None]:return None,'노선 아닌 항목'
    hs={h for r in xs for h in r['hex']}
    if len(xs)>1 or len(hs)!=1:return None,'색 둘 이상'
    return xs[0],None
def src_of(r,fetched,title):
    return f"wikidata {r['q']} P465 (jawiki 「{title}」, 사본 {fetched}) (low)"
def dump_rows(head,rows):
    s=json.dumps(head,ensure_ascii=False,indent=1)
    return s[:-2]+',\n "rows": [\n'+',\n'.join('  '+json.dumps(r,ensure_ascii=False) for r in rows)+'\n ]\n}\n'
HEAD={'설명':'노선 식별 색·노선 기호·기호 꼴 (팩 line_color 표, docs/research/v1.1.0-route-display-design.md §5.4·§6·§7.1, 구간 열은 같은 폴더 공통 설계 §3.2). '
      '행: line 노선 ID, route·from·to(구간 행이면 그 노선의 계통 ID와 두 끝 노드 ID, 노선 전체면 셋 다 없음), valid_from·valid_to(EDTF, 없으면 처음부터·ongoing), '
      'color 「#RRGGBB」(기호만 알고 색을 모르면 없음), code 노선 기호 글자, shape 기호 꼴(frame·style·ring·ink·band·fill·aspect 어휘, 없으면 공통 배지. fill은 기호 바탕이 노선 색과 다를 때 그 색), wide(계통에만), '
      '근거 color_src·code_src·shape_src(값이 있으면 반드시. URL·쪽·인용과 근거 수준 high/medium/low). '
      'by=wikidata 행은 tools/dev/line_colors.py가 Wikidata 사본(data/source/colors/wikidata_p465.json)으로 다시 만든다. 손으로 고칠 때는 by를 지우고 근거를 바꿔 적는다(손 행이 이김). '
      '운영사의 노선 기호 꼴 허용은 badge_policy.json, 운행 계통의 색·기호는 services.json 행의 같은 이름 칸이다'}
def gen(write):
    snapdoc=json.load(open(SNAP,encoding='utf-8'));snap=snapdoc['rows'];fetched=snapdoc['fetched']
    old=json.load(open(OUT,encoding='utf-8'))['rows'] if os.path.exists(OUT) else []
    hand=[r for r in old if r.get('by')!='wikidata']
    # 손 행은 같은 노선·구간의 Wikidata 행을 기간과 관계없이 막는다(기간을 나눈 손 행과 열린 Wikidata 행이 겹치지 않게)
    key=lambda r:(r['line'],r.get('route'),r.get('from'),r.get('to'))
    taken={key(r) for r in hand}
    lt=line_titles();why=collections.Counter();rows=[]
    for lid,t in sorted(lt.items()):
        r,bad=pick(snap,t)
        if bad:why[bad]+=1;continue
        row=dict(line=lid,color='#'+r['hex'][0],color_src=src_of(r,fetched,t),by='wikidata')
        if key(row) in taken:why['손 행']+=1;continue
        rows.append(row)
    out=sorted(hand+rows,key=lambda r:(r['line'],r.get('route') or '',r.get('from') or '',r.get('valid_from') or ''))
    print('노선 문서',len(lt),'Wikidata 색',len(rows),'손 행',len(hand),'빠짐',dict(why))
    sv=json.load(open(SVC,encoding='utf-8'));st=service_titles(sv);fill=0;sw=collections.Counter()
    for s in sv:
        # 색 근거 칸만 있고 색이 빈 계통은 일부러 비운 것(넓은 계통 中央東線 등)이라 채우지 않는다
        if s.get('color') or s.get('color_src') or s['id'] not in st:continue
        r,bad=pick(snap,st[s['id']])
        if bad:sw[bad]+=1;continue
        s['color']='#'+r['hex'][0];s['color_src']=src_of(r,fetched,st[s['id']]);fill+=1
    print('운행 계통',len(sv),'문서',len(st),'색 채움',fill,'빠짐',dict(sw))
    if write:
        open(OUT,'w',encoding='utf-8').write(dump_rows(HEAD,out))
        open(SVC,'w',encoding='utf-8').write(json.dumps(sv,ensure_ascii=False,indent=1)+'\n')
        print('씀',os.path.relpath(OUT,ROOT),os.path.relpath(SVC,ROOT))
def check(paths):
    sys.path.insert(0,os.path.join(ROOT,'tools'))
    import colors
    for p in paths:
        rows=json.load(open(p,encoding='utf-8'));n=collections.Counter();bad=collections.Counter();ex=collections.defaultdict(list)
        for s in rows:
            for x in [s]+list(s.get('marks') or []):
                for f,v,src,b in colors.check(x,'service'):
                    n[f]+=1
                    if b:bad[(f,b)]+=1;ex[(f,b)].append((s.get('id'),v))
        print(os.path.basename(p),'행',len(rows),'칸',dict(n),'문제',dict(bad))
        for k,v in ex.items():print(' ',k,v[:4])
if __name__=='__main__':
    if '--check' in sys.argv:check(sys.argv[sys.argv.index('--check')+1:])
    elif '--fetch' in sys.argv:fetch()
    else:gen('--write' in sys.argv)
