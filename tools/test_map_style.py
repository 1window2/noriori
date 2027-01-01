# -*- coding: utf-8 -*-
# 지도 스타일이 타일에 없는 속성을 읽지 않는가. 앱의 스타일 층(apps/noriori/lib/features/map/*.dart)이 'source-layer'마다 읽는 속성을 그 층의 타일 속성과 맞춰 본다
#   python3 -I tools/test_map_style.py
# 없는 속성을 ['get', …]로 읽으면 오류 없이 null이 되어 늘 거짓 갈래로 간다. 통합 노드 층(hubnode)이 역 층에만 있는 hub을 읽어 환승역 원이 z11에야 나타났던 흠(2026-12-31)을 막는다.
# coalesce로 감쌌거나 has로 묻는 자리는 없어도 되는 속성이라 보지 않는다. 배경 지도(OpenMapTiles)의 층과 앱이 그때그때 만드는 GeoJSON은 이 저장소의 타일이 아니라 빠진다
import collections,glob,json,os,re,sys,tempfile,unittest
from unittest import mock
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
import pmtiles
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FILES=dict(rail='rail.pmtiles',japan='base.pmtiles');FILES['rail-osm']='rail-osm.pmtiles'
OPEN,SHUT='([{',')]}'
def blank(src):
    """주석을 같은 길이의 빈칸으로 지운다(문자열 안의 //는 둔다)"""
    return re.sub(r"'(?:\\.|[^'\\\n])*'|\"(?:\\.|[^\"\\\n])*\"|//[^\n]*",lambda m:' '*len(m[0]) if m[0].startswith('//') else m[0],src)
def pairs(src):
    """괄호 짝 {여는 자리: 닫는 자리}와 자리마다 그 자리를 감싼 여는 괄호들"""
    end={};stack=[];around={}
    for m in re.finditer(r"'(?:\\.|[^'\\\n])*'|\"(?:\\.|[^\"\\\n])*\"|[()\[\]{}]",src):
        around[m.start()]=tuple(stack)
        if m[0] in OPEN:stack.append(m.start())
        elif m[0] in SHUT and stack:end[stack.pop()]=m.start()
    return end,around
def declarations(src):
    """파일의 맨 바깥 선언 {이름: 본문}. 상수와 함수만 본다"""
    out={};at=[m for m in re.finditer(r'^(?!import|export|part|///)(?:const|final|[A-Z][\w<>, ?()]*)\b[^\n=({]*?\b(\w+)(?=\s*(?:=|\())',src,re.M)]
    for m,n in zip(at,at[1:]+[None]):out[m[1]]=src[m.start():n.start() if n else len(src)]
    return out
def reads(text):
    """본문이 방어 없이 읽는 속성들"""
    end,around=pairs(text);out=set()
    for m in re.finditer(r"\[\s*'get',\s*'(\w+)'\s*\]",text):
        if not any(re.match(r"\[\s*'coalesce'",text[i:]) for i in around[m.start()+m[0].index("'")]):out.add(m[1])
    return out
def expand(text,decl):
    """본문과 그 안에서 이름으로 부른 상수·함수의 본문을 모두"""
    seen=set();todo=[text];out=[]
    while todo:
        t=todo.pop();out.append(t)
        for w in set(re.findall(r'\b[A-Za-z_]\w*\b',re.sub(r"'(?:\\.|[^'\\\n])*'",'',t)))&set(decl)-seen:seen.add(w);todo.append(decl[w])
    return out
def layers(srcs,known):
    """스타일 층마다 (자리, 원천, 타일 층, 읽는 속성). srcs는 {파일: 글}, known은 이 저장소 타일의 층 이름들"""
    srcs={f:blank(s) for f,s in srcs.items()};decl={}
    for s in srcs.values():decl.update(declarations(s))
    out=[]
    for f,s in srcs.items():
        end,around=pairs(s)
        for m in re.finditer(r"(?:'source-layer'|\bsourceLayer):\s*([^,\n]+)",s):
            # 문자열 열쇠는 그 지도 글자({…}), 이름 붙인 인자는 그 부름((…))이 층의 본문이다
            at=m.start() if s[m.start()]=="'" else next((k for k in around if k>=m.start()),None)
            if at is None or not around.get(at):continue
            i=around[at][-1]
            # withProperties({층}, 속성들)의 속성은 층의 지도 글자 밖에 있다. 부름 전체를 본문으로 본다
            if s[m.start()]=="'" and re.search(r'\bwithProperties\(\s*$',s[:i]):i=around[i][-1]
            body=s[i:end[i]+1];names=re.findall(r"'([\w-]+)'",m[1])
            if s[m.start()]!="'":
                fn=re.search(r'(\w+)$',s[:i]);body=(fn[1] if fn else '')+body
            if not names:
                # 도는 변수면 도는 대상(_stationTwins, 그것을 펼쳐 담는 _anchorTwins)이 내는 층 모두, 함수의 매개변수면 부르는 쪽에서 본다
                loop=[l for l in re.finditer(r'for \(final \([^)]*\bsourceLayer\b[^)]*\) in (\w+)\(',s[:i])]
                if not loop or re.search(r'\brequired String sourceLayer\b',s[loop[-1].end():i]):continue
                names=list(dict.fromkeys(n for t in expand(decl.get(loop[-1][1],''),decl) for n in re.findall(r"'([\w-]+)'",t) if n in known))
            src=re.search(r"\bsource'?:\s*'([\w-]+)'",body);pick=re.match(r"(\w+) \? '[\w-]+' : '[\w-]+'",m[1])
            for k,n in enumerate(names):
                # 같은 조건으로 층과 속성을 함께 고르면(hub ? 'hubnode' : 'station', hub ? _hubFade : _selectedFade) 그 층의 갈래만 읽는다
                one=re.sub(rf'\b{pick[1]} \? ([^:,\n]+) : ([^,\n]+)',lambda q:q[k+1],body) if pick else body
                out.append((f'{f}:{s.count(chr(10),0,m.start())+1}',src and src[1],n,set().union(*map(reads,expand(one,decl)))))
    return out
def schema(build,gen):
    """타일 층 {(파일, 층): 속성들}. 지금 판에 그릴 것이 없어 비어 있는 층(marker)은 gen_tiles.py가 넣는 속성으로 본다"""
    out={}
    for src,f in FILES.items():
        r=pmtiles.Reader(os.path.join(build,f));meta=r.metadata();r.close()
        for l in meta['vector_layers']:out[src,l['id']]=set(l['fields'])
    made=[(m[1],set(re.findall(r'(\w+)=',m[2]))) for m in re.finditer(r"layer='(\w+)'[^\n]*?properties=dict\(([^)]*)",gen)]
    for n,p in made:
        if not any(l==n for _,l in out):out['rail',n]=out.get(('rail',n),set())|p
    return out
def missing(rows,tiles):
    """타일에 없는 속성을 읽는 층 [(자리와 원천, 타일 층, 속성들)]. 원천마다 따로 본다: rail에만 있는 속성을 rail-osm도 그리는 층이 읽으면 rail-osm 쪽이 어긋난 것이다.
    원천을 변수로 받는 층(두 선형 파일을 도는 층)은 그 타일 층이 있는 원천을 모두 본다"""
    out=[]
    for at,src,l,used in rows:
        if src and src not in FILES:continue
        own=[(s,p) for (s,n),p in sorted(tiles.items()) if n==l and src in (None,s)]
        if not own and src:out.append((f'{at} {src}',l,['층이 없음']))
        for s,p in own:
            if used-p:out.append((f'{at} {s}',l,sorted(used-p)))
    return out
FADE="const _fade = [\n  'case', ['==', ['get', 'hub'], 1], 1, 0,\n];\n"
def dart(layer,extra):return FADE+"List<Object> _l(String s) => [\n  {\n    'id': 'x',\n    'source': 'rail',\n    'source-layer': '"+layer+"', // ['get', 'comment']\n    'paint': {"+extra+"},\n  },\n];\n"
class Style(unittest.TestCase):
    T={('rail','hubnode'):{'closed','node'},('rail','station'):{'closed','hub'}}
    def bad(self,src):return [(l,p) for _,l,p in missing(layers({'a.dart':src},{'hubnode','station'}),self.T)]
    def test_shared_constant_reading_station_only_property(self):
        """2026-12-31의 흠 그대로: 역 층의 페이드 상수를 통합 노드 층이 함께 썼다"""
        self.assertEqual(self.bad(dart('hubnode',"'circle-opacity': _fade")),[('hubnode',['hub'])]);self.assertEqual(self.bad(dart('station',"'circle-opacity': _fade")),[])
    def test_guarded_reads_pass(self):
        self.assertEqual(self.bad(dart('hubnode',"'a': ['coalesce', ['get', 'hub'], 0], 'b': ['!', ['has', 'sh']]")),[]);self.assertEqual(self.bad(dart('hubnode',"'a': ['+', ['coalesce', ['get', 'z'], 0], ['get', 'hub']]")),[('hubnode',['hub'])])
    def test_layer_given_as_argument(self):
        s=FADE+"List<Object> _m({required String sourceLayer, required Object o}) => [\n  {'source-layer': sourceLayer, 'paint': {'a': o}},\n];\nList<Object> _t() => [\n  ..._m(sourceLayer: 'hubnode', o: _fade),\n];\n"
        self.assertEqual(self.bad(s),[('hubnode',['hub'])])
    def test_layer_from_loop(self):
        s="List<Object> _twins() => [('a', 'station'), ('b', 'hubnode')];\nList<Object> _t() => [\n  for (final (id, sourceLayer) in _twins())\n    {'id': id, 'source-layer': sourceLayer, 'paint': {'a': ['get', 'hub']}},\n];\n"
        self.assertEqual(self.bad(s),[('hubnode',['hub'])])
    def test_layer_from_loop_over_spread_helper(self):
        """도는 대상이 다른 도우미를 펼쳐 담아도(_anchorTwins) 그 안의 층까지 본다"""
        s="List<Object> _twins() => [('a', 'station'), ('b', 'hubnode')];\nList<Object> _more() => [..._twins(), ('c', 'linestop')];\nList<Object> _t() => [\n  for (final (id, sourceLayer) in _more())\n    {'id': id, 'source-layer': sourceLayer, 'paint': {'a': ['get', 'hub']}},\n];\n"
        rows=layers({'a.dart':s},{'station','hubnode','linestop'});self.assertEqual(sorted(l for _,_,l,_ in rows),['hubnode','linestop','station'])
        self.assertEqual(sorted((l,p) for _,l,p in missing(rows,{**self.T,('rail','linestop'):{'k'}})),[('hubnode',['hub']),('linestop',['hub'])])
    def test_properties_given_beside_the_layer(self):
        s=FADE+"List<Object> _t() => [\n  withProperties({\n    'id': 'x',\n    'source-layer': 'hubnode',\n  }, _look(_fade)),\n];\n"
        self.assertEqual(self.bad(s),[('hubnode',['hub'])])
    def test_required_tiles(self):
        """타일이 없으면 건너뛰고, NORIORI_REQUIRE_TILES=1이면 실패한다"""
        with tempfile.TemporaryDirectory() as d:
            with mock.patch.dict(os.environ,{'NORIORI_REQUIRE_TILES':''}):self.assertRaises(unittest.SkipTest,pmtiles.need,d)
            with mock.patch.dict(os.environ,{'NORIORI_REQUIRE_TILES':'1'}):
                self.assertRaises(AssertionError,pmtiles.need,d)
                for f in pmtiles.FILES:open(os.path.join(d,f),'w').close()
                pmtiles.need(d)
    def test_layer_and_property_picked_together(self):
        s=FADE+"const _own = ['get', 'node'];\nMap<String, Object> _r({bool hub = false}) => {\n  'source-layer': hub ? 'hubnode' : 'station',\n  'paint': {'a': hub ? %s : _fade},\n};\n"
        self.assertEqual(self.bad(s%'_own'),[]);self.assertEqual(self.bad(s%'_fade'),[('hubnode',['hub'])])
    def test_each_source_on_its_own(self):
        """한 원천에만 있는 속성은 다른 원천의 층을 가려 주지 않는다. 원천을 적은 층은 그 원천만 본다"""
        tiles={('rail','station'):{'closed','hub'},('rail-osm','station'):{'closed'}};plain=dart('station',"'a': _fade")
        def bad(src):return [(at.split()[-1],l,p) for at,l,p in missing(layers({'a.dart':src},{'station'}),tiles)]
        self.assertEqual(bad(plain),[]);self.assertEqual(bad(plain.replace("'rail'","'rail-osm'")),[('rail-osm','station',['hub'])]);self.assertEqual(bad(plain.replace("'rail'",'source')),[('rail-osm','station',['hub'])])
    def test_unknown_layer_of_our_tiles(self):self.assertEqual(self.bad(dart('gone','')),[('gone',['층이 없음'])])
    def test_app_style(self):
        """진짜 스타일과 이 빌드의 타일"""
        build=os.path.join(ROOT,'build')
        pmtiles.need(build,FILES.values())
        with open(os.path.join(ROOT,'tools','gen_tiles.py'),encoding='utf-8') as f:tiles=schema(build,f.read())
        srcs={}
        for p in sorted(glob.glob(os.path.join(ROOT,'apps','noriori','lib','features','map','*.dart'))):
            with open(p,encoding='utf-8') as f:srcs[os.path.basename(p)]=f.read()
        rows=layers(srcs,{l for _,l in tiles})
        # 읽는 도구가 스타일의 글꼴 변화로 말없이 아무것도 못 보게 되는 일을 막는다: 그리는 타일 층이 모두 한 번은 보여야 한다
        self.assertEqual({'edge','station','hubnode','linestop','platform','platformmark','spoke','walk','marker'}-{l for _,_,l,_ in rows},set());self.assertGreater(sum(len(u) for *_,u in rows),40)
        self.assertEqual(missing(rows,tiles),[])
        # 환승역의 노선별 역 점(linestop)의 층은 모두 두 선형 파일에 짝으로 있다: 소스에 적힌 자리가 하나도 빠짐없이 보이고, 자리마다 두 파일의 속성을 다 견준다
        twins=('rail','rail-osm');stops=[r for r in rows if r[2]=='linestop'];drawn=[r for r in stops if r[0].split(':')[0] in ('map_style.dart','spotlight_layers.dart')]
        written=sum(len(re.findall(r"\bsourceLayer: 'linestop'",blank(s))) for s in srcs.values())
        LOOP=r'for \(final \([^)]*\bsourceLayer\b[^)]*\) in (_stationTwins|_anchorTwins)\(';loops=collections.Counter(n for s in srcs.values() for n in re.findall(LOOP,blank(s)))
        self.assertEqual(len(drawn),written+sum(loops.values()));self.assertGreater(written,5);self.assertGreater(loops['_stationTwins'],1);self.assertEqual(loops['_anchorTwins'],2)
        self.assertEqual({r[1] for r in stops},{None},'한 파일만 그리는 linestop 층')
        for s in twins:
            own=tiles[s,'linestop']
            for at,_,_,used in stops:self.assertLessEqual(used,own,f'{at} {s}')
            # 앱이 그때그때 보내는 필터(k·closed)와 누른 점에서 읽는 것, 이름
            self.assertLessEqual({'k','closed','sh','node','nodes','ja','ko','en'},own,s)
            # 일반 역에만 있는 속성을 읽으면 걸린다
            self.assertEqual(missing([('x',s,'linestop',{'hub','sc','closed'})],tiles),[(f'x {s}','linestop',['hub','sc'])])
        # 기준역의 고리와 캡슐이 linestop에 없는 속성을 읽으면 정말 걸린다: 진짜 소스의 속성 함수에 하나씩 심어 본다
        for fn in ('spotRingProperties','spotPillProperties'):
            at="Map<String, Object> "+fn+"(";f='spotlight_layers.dart';i=srcs[f].index("'icon-padding'",srcs[f].index(at))
            bad=missing(layers({**srcs,f:srcs[f][:i]+"'icon-rotate': ['get', 'sc'], "+srcs[f][i:]},{l for _,l in tiles}),tiles)
            self.assertEqual({(a.split()[-1],l,*p) for a,l,p in bad if l=='linestop'},{(s,'linestop','sc') for s in twins},fn)
if __name__=='__main__':unittest.main()
