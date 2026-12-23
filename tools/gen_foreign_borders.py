# -*- coding: utf-8 -*-
# 주변국의 육상 국경선과 국명 자리를 만든다. 파이썬 표준 라이브러리만 쓴다 (DESIGN §7.2 「주변국 땅」).
# foreign 층(tools/gen_base_foreign.py)은 땅을 하나로 합친 면이라 그 가장자리는 해안선과 섬뿐이다. 나라 사이의 선은 여기서 따로 싣는다.
#   python3 -I tools/gen_foreign_borders.py <zip>     국경선 원본에서 data/base/foreign_border.geojson과 앱의 Dart 파일을 다시 쓴다
#   python3 -I tools/gen_foreign_borders.py           foreign_border.geojson에서 Dart 파일만 다시 쓴다
#   python3 -I tools/gen_foreign_borders.py --check   파일이 다르거나, 국경선이 일본 둘레(가림막 구멍)에 들거나, 국명 자리가 주변국 땅 밖이면 멈춘다
# 원본: https://naciscdn.org/naturalearth/10m/cultural/ne_10m_admin_0_boundary_lines_land.zip (Natural Earth 5.1.0, Public Domain).
#   지금 지배하는 경계를 그은 자료다. 받은 판의 sha256은 foreign_border.geojson의 속성에 적는다
import json,math,os,struct,sys,zipfile
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from base_exclude import BASE,in_rings,load_polys,outside_holes
from common import file_sha256 as sha
ROOT=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..')
GEO=os.path.join(BASE,'foreign_border.geojson')
OUT=os.path.join(ROOT,'apps','noriori','lib','features','map','foreign_borders.g.dart')
WEST=97.0       # 이 경도 동쪽에 조금이라도 든 선만 싣는다. 지도가 가장 멀리 밀려도 그 서쪽은 거의 보이지 않는다
EPS=.005        # 줄이는 간격(도). z8에서 4px 안팎이고 국경선과 견줄 다른 선이 없다
# 나라 사이의 선만 쓴다. 비무장지대 테두리(Overlay limit)와 바다의 분쟁 표시(Disputed)는 뺀다. 군사분계선은 Line of control이다
KINDS=('International boundary (verify)','Line of control (please verify)')
CITY=('Macau','Hong Kong S.A.R.')
# 국명 자리(위도, 경도). 차례는 앱 번역 countryNames와 같다: 러시아·대한민국·북한·중국·대만·필리핀.
# 전국이 보이는 배율의 화면(동경 121~150도 안팎)에 드는 땅이다. 러시아는 연해주 가운데(전국 보기에서 위쪽 칩에 가리지 않는 곳), 중국은 둥베이, 필리핀은 루손섬 북부.
# 대한민국·북한은 섬을 뺀 육지의 한가운데다(글자가 해안에 걸리지 않는 자리)
COUNTRIES=[('RU',45.9,135.7),('KR',36.45,127.95),('KP',40.0,126.8),('CN',45.6,126.6),('TW',23.75,120.95),('PH',17.1,121.3)]

def simplify(a):
    # Douglas–Peucker
    if len(a)<3:return a
    (x0,y0),(x1,y1)=a[0],a[-1];dx,dy=x1-x0,y1-y0;l=math.hypot(dx,dy);best=(0,0)
    for i,(x,y) in enumerate(a[1:-1],1):
        d=abs((x-x0)*dy-(y-y0)*dx)/l if l else math.hypot(x-x0,y-y0)
        if d>best[0]:best=(d,i)
    return simplify(a[:best[1]+1])[:-1]+simplify(a[best[1]:]) if best[0]>EPS else [a[0],a[-1]]

def join(parts):
    # 끝이 맞닿은 조각을 한 줄로 잇는다. 원본은 한 국경을 수십 조각으로 나눠 둔다
    parts=[list(p) for p in parts];i=0
    while i<len(parts):
        for j in range(len(parts)):
            if i==j:continue
            a,b=parts[i],parts[j]
            m=a+b[1:] if a[-1]==b[0] else a+b[::-1][1:] if a[-1]==b[-1] else b+a[1:] if a[0]==b[-1] else b[::-1]+a[1:] if a[0]==b[0] else None
            if m:parts[i]=m;del parts[j];i=-1;break
        i+=1
    return parts

def rows(path):
    z=zipfile.ZipFile(path);read=lambda ext:z.read(next(n for n in z.namelist() if n.endswith(ext)))
    b=read('.dbf');n,head,size=struct.unpack('<IHH',b[4:12]);cols=[];p=32
    while b[p]!=13:cols.append((b[p:p+11].split(b'\0')[0].decode(),b[p+16]));p+=32
    s=read('.shp');pos=100
    for i in range(n):
        q=head+i*size+1;r={}
        for k,w in cols:r[k]=b[q:q+w].decode('utf-8','replace').strip();q+=w
        words=struct.unpack('>2i',s[pos:pos+8])[1];body=s[pos+8:pos+8+words*2];pos+=8+words*2
        if struct.unpack('<i',body[:4])[0]!=3:continue
        np_,nv=struct.unpack('<2i',body[36:44]);at=list(struct.unpack(f'<{np_}i',body[44:44+4*np_]))+[nv]
        xy=struct.unpack(f'<{nv*2}d',body[44+4*np_:44+4*np_+16*nv])
        yield r,[[(xy[2*k],xy[2*k+1]) for k in range(at[i],at[i+1])] for i in range(np_)]

def build(path):
    out=[]
    for r,parts in rows(path):
        if r['FEATURECLA'] not in KINDS or r['ADM0_LEFT'] in CITY or r['ADM0_RIGHT'] in CITY or max(x for p in parts for x,_ in p)<=WEST:continue
        lines=[]
        for p in join(parts):
            q=[]
            for x,y in simplify(p):
                v=[round(x,3),round(y,3)]
                if not q or q[-1]!=v:q.append(v)
            if len(q)>1:lines.append(q)
        if lines:out.append((sorted([r['ADM0_A3_L'],r['ADM0_A3_R']]),lines))
    head={'source':'Natural Earth 10m admin_0_boundary_lines_land 5.1.0 (Public Domain)','sha256':sha(path)}
    text='{"type":"FeatureCollection","source":'+json.dumps(head,separators=(',',':'))+',"features":[\n'+',\n'.join(
        json.dumps({'type':'Feature','properties':{'between':a},'geometry':{'type':'MultiLineString','coordinates':ls}},separators=(',',':')) for a,ls in sorted(out))+'\n]}\n'
    with open(GEO,'w',encoding='utf-8') as f:f.write(text)

def lines():
    return [(f['properties']['between'],l) for f in json.load(open(GEO,encoding='utf-8'))['features'] for l in f['geometry']['coordinates']]

def render():
    return '\n'.join(['// 만든 도구: tools/gen_foreign_borders.py (손으로 고치지 않는다). 원본: data/base/foreign_border.geojson (Natural Earth, Public Domain)','',
        '/// 국명 자리. 차례는 앱 번역 `countryNames`와 같다','const countryLabelSpots = <(double lat, double lon)>[',*[f'  ({la}, {lo}), // {c}' for c,la,lo in COUNTRIES],'];','',
        '/// 주변국 사이의 육상 국경선. 한 줄마다 경도·위도를 번갈아 적는다','const foreignBorders = <List<double>>[',
        *[f"  [{', '.join(f'{x}, {y}' for x,y in l)}], // {'-'.join(a)}" for a,l in lines()],'];',''])

def check():
    bad=[]
    if not os.path.exists(OUT) or open(OUT,encoding='utf-8').read()!=render():bad.append('foreign_borders.g.dart가 지금 원본과 다릅니다. 인자 없이 다시 돌리세요')
    holes=outside_holes()
    for a,l in lines():
        if any(in_rings(holes,x,y) for x,y in l):bad.append(f'일본 둘레에 든 국경선: {a}')
    foreign=load_polys('foreign.geojson')
    for c,y,x in COUNTRIES:
        if not any(min(p[0] for p in q[0])<=x<=max(p[0] for p in q[0]) and in_rings(q,x,y) for q in foreign):bad.append(f'주변국 땅 밖의 국명 자리: {c}')
    if bad:raise SystemExit('주변국 국경선·국명이 어긋납니다: '+'; '.join(bad[:20]))
    q=lines();print('주변국 국경선·국명 확인: 선',len(q),'꼭짓점',sum(len(l) for _,l in q),'국명',len(COUNTRIES))

if __name__=='__main__':
    if '--check' not in sys.argv:
        if len(sys.argv)>1:build(sys.argv[1])
        with open(OUT,'w',encoding='utf-8') as f:f.write(render())
    check()
