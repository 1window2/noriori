# -*- coding: utf-8 -*-
# 노선 기호 그림(엠블럼) 규칙 하나 (팩 emblem 표, docs/research/v1.1.0-line-emblems.md).
# 원본은 data/overrides/emblems.json(기호마다 한 행)과 앱 자산 폴더 apps/noriori/assets/emblems/다.
#   official/<운영사>/<기호>.jpg   운영사가 내주는 파일. 바이트를 바꾸지 않는다(sha256이 행의 값과 같아야 한다). JPG에는 투명이 없으므로 행의 circle
#                                  [가운데 x, 가운데 y, 반지름](파일의 화소)대로 앱이 그릴 때 기호의 바깥 원으로 오린다
#   vector/<운영사>/<기호>.svg     원본의 윤곽을 옮긴 벡터(만든 방법은 emblem 문서 2.2. 기호의 윤곽 밖에는 아무것도 그리지 않는다. 흰색이 바깥과 맞닿으면 그 출처를 행의 edge에 적는다). 앱에는 아래 한 파일로 묶어 넣는다. 쓰지 않는 것도 남긴다
#   vectors.bin                    vector/의 모든 그림을 묶은 이진 파일(이 도구가 쓴다. 앱이 읽는 것은 이것뿐이다)
#   credits.txt                    벡터를 만든 방법과 수, 사진·공개 그림의 만든이·라이선스·출처·바꾼 점(앱 「오픈소스 라이선스」와 NOTICE. 이 도구가 쓴다)
# 보이는 갈래(show): official 운영사 파일 → vector 벡터 → common_badge 공통 글자 배지. 기호마다 행의 show 한 칸으로 바꾸고,
# 운영사 통째로는 data/overrides/badge_policy.json의 emblem(그 운영사에서 허용하는 가장 높은 갈래)으로 낮춘다. 코드는 고치지 않는다.
#   python3 -I tools/emblems.py --check   생성 파일 3개가 원본과 같은지, 행·파일이 규칙에 맞는지 본다(다르면 실패)
#   python3 -I tools/emblems.py --write   생성 파일을 다시 쓴다
#   python3 -I tools/emblems.py --all <파일>   저장소의 모든 벡터를 묶어 쓴다(시험이 윤곽 밖을 볼 때)
import math,collections,hashlib,json,os,re,struct,sys,xml.etree.ElementTree as ET
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from colors import CONFIDENCE,neutral
from lib import lohi
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ROWS=os.path.join(ROOT,'data','overrides','emblems.json')
POLICY=os.path.join(ROOT,'data','overrides','badge_policy.json')
ART=os.path.join(ROOT,'apps','noriori','assets','emblems')
BIN=os.path.join(ART,'vectors.bin')
CREDITS=os.path.join(ART,'credits.txt')
NOTICE=os.path.join(ROOT,'NOTICE')
SHOW=('common_badge','vector','official')     # 낮은 것부터
LAYOUT=('printed','derived','number_removed','numbered','commons','numberless','sample_00')
KEYS={'id','operator','code','show','official','vector','numbered','aspect','layout','clear','rim','min_dp','edge','shape','confidence','src','credit','evidence_only','note','uses','variants','variant','combine','textless'}
NUMBERED=('sample_00','numbered')   # 그림 안에 번호 칸이 있는 꼴. 역 번호와 이어 그릴 때는 번호 칸이 없는 꼴(행의 combine)을 쓴다
VARIANT_KEYS={'name','vector','aspect','layout','src','min_dp','credit','rim'}
# 표시 기본값. 운영사 값은 badge_policy.json, 기호 값은 emblems.json이 이긴다. 치수는 기호 높이에 대한 배수, min_dp는 기호 높이(dp)
DEFAULT={'clear':0.0,'min_dp':16}
def load():return json.load(open(ROWS,encoding='utf-8'))['rows']
def policy():return {r['operator']:r for r in json.load(open(POLICY,encoding='utf-8'))['rows']}
def section(s):
    """except·only의 구간 → line_mark.json 구간 행의 열쇠"""
    return s.get('route'),s.get('from'),s.get('to')
def rank(show):return SHOW.index(show)
def art_path(kind,name):return os.path.join(ART,kind,*name.split('/'))

# ---- 벡터
_TOK=re.compile(r'([MLHVCAZ])|(-?(?:\d+\.?\d*|\.\d+)(?:[eE]-?\d+)?)|[\s,]+|(.)')
UNIT=10000    # 그림 높이를 이만큼의 정수 칸으로 나눈다(높이 60px에서 1칸이 0.006px)
def _arc(x0,y0,rx,ry,turn,large,sweep,x,y):
    """SVG의 호 하나 → 3차 곡선들(한 조각이 90도 이하, SVG 1.1 부록 F.6)"""
    if turn or rx<=0 or ry<=0 or large not in (0,1) or sweep not in (0,1):raise ValueError('호의 값')
    a,b=(x0-x)/2/rx,(y0-y)/2/ry;q=a*a+b*b
    if q>1:rx*=math.sqrt(q);ry*=math.sqrt(q);a/=math.sqrt(q);b/=math.sqrt(q);q=1
    if q==0:return []
    f=math.sqrt(max(0,1-q)/q)*(-1 if large==sweep else 1);u,v=f*b,-f*a     # 가운데(반지름으로 나눈 좌표)
    s=math.atan2(b-v,a-u);e=math.atan2(-b-v,-a-u)-s
    if sweep and e<0:e+=2*math.pi
    if not sweep and e>0:e-=2*math.pi
    cx,cy=(x0+x)/2+u*rx,(y0+y)/2+v*ry;n=max(1,math.ceil(abs(e)/(math.pi/2)-1e-9));d=e/n;k=4/3*math.tan(d/4);out=[]
    for i in range(n):
        g,h=s+i*d,s+(i+1)*d
        end=(x,y) if i==n-1 else (cx+rx*math.cos(h),cy+ry*math.sin(h))
        out.append((cx+rx*(math.cos(g)-k*math.sin(g)),cy+ry*(math.sin(g)+k*math.cos(g)),
                    cx+rx*(math.cos(h)+k*math.sin(h)),cy+ry*(math.sin(h)-k*math.cos(h)),*end))
    return out
def _rect(a):
    """rect의 속성 → 경로 글. 둥근 모서리는 호"""
    x,y,w,h=(float(a.pop(k)) for k in ('x','y','width','height'));r=min(float(a.pop('rx','0')),w/2,h/2)
    if not r:return f'M{x} {y}H{x+w}V{y+h}H{x}Z'
    c=f'A{r} {r} 0 0 1 '
    return f'M{x+r} {y}H{x+w-r}{c}{x+w} {y+r}V{y+h-r}{c}{x+w-r} {y+h}H{x+r}{c}{x} {y+h-r}V{y+r}{c}{x+r} {y}Z'
def _path(d):
    """경로 글 → [(명령, 좌표들)]. 절대 좌표만 받고, H·V는 L로, A(원의 호)는 C로 바꿔 M·L·C·Z만 돌려준다"""
    out=[];cmd=None;nums=[]
    need={'M':2,'L':2,'H':1,'V':1,'C':6,'A':7,'Z':0}
    def flush():
        n=need[cmd]
        if n==0:
            if nums:raise ValueError('Z 뒤의 좌표')
            out.append(('Z',()));return
        if not nums or len(nums)%n:raise ValueError(f'{cmd} 좌표 수 {len(nums)}')
        for i in range(0,len(nums),n):
            v=tuple(nums[i:i+n]);x,y=next((p[-2:] for c,p in reversed(out) if p),(0.0,0.0))
            if cmd=='H':out.append(('L',(v[0],y)))
            elif cmd=='V':out.append(('L',(x,v[0])))
            elif cmd=='A' and not v[0]*v[1]:out.append(('L',v[5:]))     # 반지름이 0인 호는 직선(SVG 부록 F.6)
            elif cmd=='A':out.extend(('C',c) for c in _arc(x,y,*v))
            else:out.append(('L' if cmd=='M' and i else cmd,v))
    for m in _TOK.finditer(d):
        if m.group(3):raise ValueError(f'경로의 모르는 글자 {m.group(3)!r}')
        if m.group(1):
            if cmd:flush()
            cmd=m.group(1);nums=[]
        elif m.group(2):
            if cmd is None:raise ValueError('명령 없이 시작하는 경로')
            nums.append(float(m.group(2)))
    if cmd:flush()
    if not out or out[0][0]!='M':raise ValueError('M으로 시작하지 않는 경로')
    return out
def parse_svg(text):
    """SVG → (너비, 높이, [붓질]). 붓질: group·frame·fill·stroke·width·evenodd·round·path. 그림에 쓰는 꼴만 받고 나머지는 오류다"""
    root=ET.fromstring(text);ns='{http://www.w3.org/2000/svg}'
    if root.tag!=ns+'svg' or set(root.attrib)-{'viewBox'}:raise ValueError('svg 머리')
    x0,y0,w,h=[float(v) for v in root.get('viewBox').replace(',',' ').split()]
    if w<=0 or h<=0:raise ValueError('viewBox 크기')
    ops=[]
    def color(v):
        if v is None or v=='none':return None
        if not re.fullmatch(r'#[0-9A-Fa-f]{6}',v):raise ValueError(f'색 {v}')
        return int(v[1:],16)
    def walk(el,group):
        for c in el:
            if c.tag==ns+'g':
                if set(c.attrib)-{'id'}:raise ValueError(f'g의 속성 {sorted(c.attrib)}')
                walk(c,c.get('id'))
            elif c.tag in (ns+'path',ns+'rect'):
                a=dict(c.attrib);d=a.pop('d') if c.tag==ns+'path' else _rect(a);fill=color(a.pop('fill','#000000'));stroke=color(a.pop('stroke',None))
                sw=float(a.pop('stroke-width','1'));rule=a.pop('fill-rule','nonzero');join=a.pop('stroke-linejoin','miter')
                if a:raise ValueError(f'path의 속성 {sorted(a)}')
                if rule not in ('nonzero','evenodd') or join not in ('miter','round'):raise ValueError(f'{rule} {join}')
                if fill is None and stroke is None:continue
                ops.append(dict(group=group,fill=fill,stroke=stroke,width=sw,evenodd=rule=='evenodd',round=join=='round',
                                path=[(k,tuple(v-(y0 if i%2 else x0) for i,v in enumerate(p))) for k,p in _path(d)]))
            else:raise ValueError(f'쓰지 않는 요소 {c.tag}')
    walk(root,None)
    if not ops:raise ValueError('빈 그림')
    return w,h,ops
def main_color(text):
    """그림에서 가장 넓은 색(RRGGBB). 검정·하양·회색뿐이면 None. 감사 K280f가 노선 색과 맞대는 데 쓴다"""
    area={}
    for o in parse_svg(text)[2]:
        p=[v for _,v in o['path']];x=[a for v in p for a in v[::2]];y=[a for v in p for a in v[1::2]];w,h=max(x)-min(x),max(y)-min(y)
        for c,a in ((o['fill'],w*h),(o['stroke'],2*(w+h)*o['width'])):
            if c is not None and not neutral('%06X'%c):area[c]=area.get(c,0)+a
    return '%06X'%max(area,key=lambda c:(area[c],c)) if area else None
def _uv(n):
    out=bytearray()
    while True:
        b=n&127;n>>=7
        if n:out.append(b|128)
        else:out.append(b);return bytes(out)
def _zz(n):return _uv(n*2 if n>=0 else -n*2-1)
_CMD={'M':0,'L':1,'C':2,'Z':3}
def encode(svg):
    """그림 하나의 이진 꼴. 너비(높이=UNIT), 붓질 수, 붓질마다 [표식, 채움 색, 선 색, 선 굵기, 명령 수, 명령 2비트씩, 좌표 차(zigzag varint)]"""
    w,h,ops=parse_svg(svg);k=UNIT/h
    out=bytearray(_uv(round(w*k))+_uv(len(ops)))
    for o in ops:
        out.append((o['fill'] is not None)|(o['stroke'] is not None)<<1|o['evenodd']<<2|o['round']<<3)
        for c in ('fill','stroke'):
            if o[c] is not None:out+=o[c].to_bytes(3,'big')
        if o['stroke'] is not None:out+=_uv(round(o['width']*k))
        out+=_uv(len(o['path']))
        bits=0;n=0
        for c,_ in o['path']:
            bits|=_CMD[c]<<(n*2);n+=1
            if n==4:out.append(bits);bits=n=0
        if n:out.append(bits)
        px=py=0
        for _,p in o['path']:
            for i in range(0,len(p),2):
                x,y=round(p[i]*k),round(p[i+1]*k);out+=_zz(x-px)+_zz(y-py);px,py=x,y
    return bytes(out)
def vectors():
    """vector/ 아래 모든 그림의 이름(「운영사/기호」, 확장자 뺌) → SVG 글"""
    base=os.path.join(ART,'vector');out={}
    for d,_,fs in os.walk(base):
        for f in fs:
            p=os.path.join(d,f);n=os.path.relpath(p,base).replace(os.sep,'/')
            if not f.endswith('.svg'):raise SystemExit(f'emblems: 벡터 폴더에 SVG가 아닌 파일 {n}')
            out[n[:-4]]=open(p,encoding='utf-8').read()
    return dict(sorted(out.items()))
def pack_vectors(svgs):
    """묶음: 'NEMB' 판 1, 그림 수, [이름 길이·이름·바이트 수]…, 그림…"""
    blobs=[]
    for n,s in svgs.items():
        try:blobs.append((n,encode(s)))
        except (ValueError,ET.ParseError) as e:raise SystemExit(f'emblems: {n}.svg를 읽을 수 없습니다: {e}')
    head=bytearray(b'NEMB\x01'+_uv(len(blobs)))
    for n,b in blobs:
        k=n.encode();head+=_uv(len(k))+k+_uv(len(b))
    return bytes(head)+b''.join(b for _,b in blobs)
def svg_aspect(text):
    v=[float(x) for x in ET.fromstring(text).get('viewBox').replace(',',' ').split()];return v[2]/v[3]
PICTURE=6.0    # 글자 없는 기호의 그림이 가장 작은 높이에서 이보다 낮으면 알아보기 어렵다(dp)
LEGIBLE=4.0    # 가장 작은 높이(min_dp)에서 글자 한 줄이 이보다 낮으면 읽히지 않는다(dp). 두 줄 배지는 글자 줄과 번호 줄 가운데 낮은 쪽
def letter_height(text):
    """가장 낮은 글자 줄(기호 letter, 번호 number)의 높이 ÷ 그림 높이. 글자 묶음이 없으면 None"""
    _,h,ops=parse_svg(text);out=[]
    for g in ('letter','number'):
        ys=[y for o in ops if o['group']==g for _,p in o['path'] for y in p[1::2]]
        if ys:out.append((max(ys)-min(ys))/h)
    return min(out,default=None)
def picture_height(text):
    """글자 없는 기호의 그림 묶음(picture)의 높이 ÷ 그림 높이. 묶음이 없으면 None"""
    _,h,ops=parse_svg(text);ys=[y for o in ops if o['group']=='picture' for _,p in o['path'] for y in p[1::2]]
    return (max(ys)-min(ys))/h if ys else None
def key(row):
    """기호를 가리키는 값. 글자 없는 기호는 글자 대신 행의 ID를 쓴다(이 값은 도구 안에서만 쓰고 팩의 code에는 넣지 않는다)"""
    return row['id'] if row.get('textless') else row['code']
def jpeg_size(data):
    """JPEG 머리의 (너비, 높이)"""
    i=2
    while i<len(data):
        if data[i]!=0xFF:raise ValueError('JPEG 표식')
        m=data[i+1]
        if m==0xFF:i+=1;continue
        n=struct.unpack('>H',data[i+2:i+4])[0]
        if 0xC0<=m<=0xCF and m not in (0xC4,0xC8,0xCC):
            h,w=struct.unpack('>HH',data[i+5:i+9]);return w,h
        i+=2+n
    raise ValueError('JPEG 크기 없음')

# ---- 행
def chosen(row,pol):
    """꼴이 여럿인 행이면 고른 꼴의 칸을 덮은 행. 고르기: 운영사 방침의 variant > 행의 variant"""
    vs={x['name']:x for x in row.get('variants') or []}
    if not vs:return row
    k=(pol.get(row['operator']) or {}).get('variant')
    k=k if k in vs else row.get('variant')
    if k not in vs:raise ValueError(f'{row["id"]}: 꼴 {k}이 variants에 없음')
    return {**row,**{a:b for a,b in vs[k].items() if a not in ('src','name')}}
def source(row,pol):
    """행의 근거에 고른 꼴의 근거를 이어 적은 글"""
    vs=row.get('variants')
    if not vs:return row['src']
    v=chosen(row,pol)['vector'];return row['src']+' / 꼴: '+next(x['src'] for x in vs if x['vector']==v)
def shipped(rows,pol,svgs):
    """앱에 싣는 벡터: 화면에 쓰는 기호가 고른 꼴(운영사 파일의 대신 그림 포함). 나머지는 저장소에만 둔다"""
    names=set()
    for r in rows:
        v=effective(r,pol)
        if r.get('uses') and v['show']!='common_badge':names|={x for x in (v['vector'],v['combine_vector']) if x}
    return {n:s for n,s in svgs.items() if n in names}
def effective_show(row,pol):
    """행의 show를 운영사 방침의 상한으로 낮춘 갈래"""
    p=pol.get(row['operator']) or {};cap='common_badge' if p.get('allow_shape') is False else p.get('emblem')
    return cap if cap and rank(cap)<rank(row['show']) else row['show']
def effective(row,pol):
    """행과 운영사 방침을 합친 표시 값: show, 고른 꼴의 vector·aspect·layout, 역 번호와 이어 그릴 때의 combine_vector, circle·rim·clear·min_dp"""
    p=pol.get(row['operator']) or {};row=chosen(row,pol)
    k=row.get('combine');comb=next((x['vector'] for x in row.get('variants') or [] if x['name']==k),None) if k else None
    out={'show':effective_show(row,pol),**{k:row.get(k) for k in ('vector','aspect','layout')},'combine_vector':comb}
    c=(row.get('official') or {}).get('circle');out['circle']=','.join('%g'%v for v in c) if c else None;out['rim']=float(row.get('rim',p.get('rim',0)))
    for k,v in DEFAULT.items():out[k]=row[k] if k in row else p.get(k,v)
    return out
# 글자 모양: 성기게 본뜬 윤곽이 다시 들어오지 않게 한다. 한 윤곽의 마디 수, 글자 묶음에 있는 자잘한 조각(윤곽 크기의 1.2% 미만), 매끈한 구간에서
# 휘는 방향이 바뀐 횟수(물결. 1.5도 넘게 휜 것만)
SHAPE={'마디':60,'자잘한 조각':8,'물결':6}
def _segments(path):
    """경로 → 윤곽마다 [점 4개(직선은 2개)]"""
    out=[];p=s=None
    for c,v in path:
        if c=='M':p=s=v;out.append([])
        elif c=='Z':
            if math.dist(p,s)>1e-3:out[-1].append((p,s))
            p=s
        elif c=='L':
            if math.dist(p,v)>1e-4:out[-1].append((p,v))
            p=v
        else:out[-1].append((p,v[:2],v[2:4],v[4:]));p=v[4:]
    return [c for c in out if len(c)>1]
def _points(seg,n):
    if len(seg)==2:return [seg[0]]
    a,b,c,d=seg
    return [tuple((1-t)**3*a[k]+3*(1-t)**2*t*b[k]+3*(1-t)*t*t*c[k]+t**3*d[k] for k in (0,1)) for t in (i/n for i in range(n))]
def round_outline(text,slack=0.01):
    """그림의 바깥 윤곽이 원인가. 가운데에서 72방향으로 가장 먼 윤곽이 모두 높이의 절반(±slack)이어야 한다. 모서리 둥근 네모는 비율이 1이어도 원이 아니다"""
    w,h,ops=parse_svg(text);far=[0.0]*72
    for o in ops:
        pad=o['width']/2 if o['stroke'] is not None else 0
        for c in _segments(o['path']):
            for s in c:
                for x,y in _points(s,48):
                    k=int((math.atan2(y-h/2,x-w/2)/math.tau%1)*72)%72;far[k]=max(far[k],math.hypot(x-w/2,y-h/2)+pad)
    return all(abs(v/(h/2)-1)<=slack for v in far)
def shape_faults(text):
    """글자·번호의 윤곽에서 본뜨기가 성긴 자리 [(묶음, 무엇, 수)]"""
    _,_,ops=parse_svg(text);bad=[]
    for g in ('letter','number'):
        cs=[c for o in ops if o['group']==g for c in _segments(o['path'])];tiny=wave=0
        for c in cs:
            pts=[p for s in c for p in _points(s,10)]
            size=max(max(p[k] for p in pts)-min(p[k] for p in pts) for k in (0,1))
            for s in c:
                q=_points(s,10)+[s[-1]];tiny+=sum(math.dist(a,b) for a,b in zip(q,q[1:]))<size*0.012
            if len(c)>SHAPE['마디']:bad.append((g,'마디',len(c)))
            last=acc=0;n=len(pts)
            for i in range(n):
                a,b,z=pts[i],pts[(i+1)%n],pts[(i+2)%n]
                if min(math.dist(a,b),math.dist(b,z))<1e-4:continue
                d=math.degrees(math.remainder(math.atan2(z[1]-b[1],z[0]-b[0])-math.atan2(b[1]-a[1],b[0]-a[0]),2*math.pi))
                if abs(d)>22:last=acc=0;continue
                if d*acc<0:acc=0
                acc+=d
                if abs(acc)>1.5:
                    k=1 if acc>0 else -1;wave+=bool(last) and k!=last;last=k
        if tiny>SHAPE['자잘한 조각']:bad.append((g,'자잘한 조각',tiny))
        if wave>SHAPE['물결']*max(1,len(cs)):bad.append((g,'물결',wave))
    return bad
def _day(v):
    try:return isinstance(v,str) and bool(lohi(v))
    except (ValueError,TypeError,AttributeError):return False
CREDIT=('title','page','author','licence','licence_url','changes')
LICENCES=('CC BY-SA 4.0','CC BY-SA 3.0','CC BY-SA 2.0','CC BY 4.0','CC BY 3.0','CC0','Public domain')
def credit_faults(c):
    """만든이 표기에서 빠진 것. 공개 저작물(Public domain)은 라이선스 주소가 없어도 되고, 나머지는 여섯 칸이 다 있어야 한다"""
    if not isinstance(c,dict):return ['credit은 칸이 있는 값이어야 함']
    bad=[f'credit의 {k} 없음' for k in CREDIT if not (isinstance(c.get(k),str) and c[k].strip()) and not (k=='licence_url' and c.get('licence')=='Public domain')]
    if set(c)-set(CREDIT):bad.append(f'credit의 모르는 칸 {sorted(set(c)-set(CREDIT))}')
    if c.get('licence') not in LICENCES:bad.append(f'credit의 licence {c.get("licence")}')
    return bad
# 근거 글이 이렇게 시작하면 운영사 자료(또는 이미 근거를 본 우리 배지)에서 그린 것이다. 그 밖의 시작은 모두 남의 그림으로 보아 credit을 요구한다
OWN=re.compile(r'공식|운영사 자료 |다른 운영사의 노선도 |번호 든 배지|번호 01')
# 근거 글이 드는 남의 사진·그림: 공개 그림 모음, 사진, 역명판(사진으로 본 것), 주소 없이 적은 그림 파일 이름
THIRD=re.compile(r'wikimedia|commons|flickr|사진|역명판|역명표|/wiki/File:|\.(?:jpe?g|png|svg|gif)\b',re.I)
def third(x):
    s=f"{x.get('src') or ''} {x.get('edge') or ''}"
    return bool(THIRD.search(re.sub(r'https?://(?!\S*(?:wikimedia|flickr))\S+','',s)))
def uncredited(r):
    """만든이 표기가 빠진 곳 [까닭]. 행과 꼴마다 본다(꼴에 credit이 없으면 행의 것). evidence_only는 남의 그림을 색이나 꼴을 확인하는 데만 보고 본뜨지 않았다는 까닭 글"""
    bad=[];only=r.get('evidence_only');bare=[]
    for x in [r]+(r.get('variants') or []):
        if x.get('credit',r.get('credit')):continue
        n=x['name']+': ' if x is not r and x.get('name') else ''
        if not OWN.match(str(x.get('src') or '')):bad.append(n+'운영사 자료가 아닌 그림을 본떴는데 만든이 표기(credit)가 없음')
        elif third(x):bare.append(n)
    if 'evidence_only' in r:
        if not (isinstance(only,str) and only.strip()):bad.append('evidence_only는 본뜨지 않고 확인에만 썼다는 까닭 글(credit이 아님)')
        elif not bare:bad.append('credit이 필요한 남의 그림을 들지 않는데 evidence_only가 있음')
    return bad if only else bad+[n+'근거가 남의 사진·그림을 드는데 만든이 표기(credit)도 확인에만 썼다는 표시(evidence_only)도 없음' for n in bare]
# 윤곽을 어디서 옮겼는가: 행의 근거 글이 시작하는 말. 갈래마다의 수를 NOTICE와 앱의 글에 적는다
MADE=(('vector',('공식 벡터',)),('raster',('공식 그림(래스터)','공식 보도자료 그림')),('photo',('역명표 사진','꼴은 ')),('commons',('Wikimedia Commons 그림',)))
def made(r):
    """vector 공식 벡터의 윤곽 좌표, raster 공식 래스터 그림, photo 역명판 사진, commons 공개 그림. 모르면 None"""
    return next((k for k,v in MADE if str(r.get('src') or '').startswith(v)),None)
def problems(rows,pol,svgs=None):
    """행·파일의 문제 [(기호 ID, 까닭)]. 컴파일·감사·--check가 모두 이것을 본다. 하나라도 있으면 빌드가 멈춘다"""
    bad=[];seen=set();used=collections.defaultdict(list)
    as_of=json.load(open(os.path.join(ROOT,'data','overrides','as_of.json'),encoding='utf-8'))['as_of']
    svgs=vectors() if svgs is None else svgs
    num=lambda v:isinstance(v,(int,float)) and not isinstance(v,bool)
    def style(i,x):
        if 'clear' in x and not (num(x['clear']) and 0<=x['clear']<=1):bad.append((i,'clear는 0~1'))
        if 'rim' in x and x is not pol.get(i) and x['rim']!=0:bad.append((i,'행의 rim은 0만(끄기). 폭은 운영사 방침에'))
        if 'min_dp' in x and not (num(x['min_dp']) and 8<=x['min_dp']<=40):bad.append((i,'min_dp는 8~40'))
    for x,w in ((rows,'기호 행이 하나도 없음'),(pol,'운영사 방침이 하나도 없음')):
        if not x:bad.append(('emblems',w))
    for o,p in pol.items():
        style(o,p)
        if 'rim' in p and not (num(p['rim']) and 0<=p['rim']<=0.1):bad.append((o,'rim은 0~0.1'))
        if p.get('emblem') not in (None,)+SHOW:bad.append((o,f'방침의 emblem {p["emblem"]}'))
    files=set();drawn=set()
    for n,s in svgs.items():
        try:
            if len({c for o in parse_svg(s)[2] for c in (o['fill'],o['stroke']) if c is not None})<2:raise ValueError('색이 하나뿐이라 글자나 표식이 보이지 않음')
            drawn.add(n)
        except (ValueError,KeyError,TypeError,ET.ParseError) as e:bad.append((n,f'그림을 읽을 수 없음: {e}'))
    svgs={n:s for n,s in svgs.items() if n in drawn}
    for r in rows:
        i=r.get('id')
        if not i or i in seen:bad.append((i,'ID 없음 또는 겹침'));continue
        seen.add(i)
        if set(r)-KEYS:bad.append((i,f'모르는 칸 {sorted(set(r)-KEYS)}'))
        if r.get('show') not in SHOW:bad.append((i,f'show {r.get("show")}'));continue
        if not (isinstance(r.get('src'),str) and r['src'].strip()):bad.append((i,'근거(src) 없음'))
        elif not made(r):bad.append((i,'근거(src)가 윤곽의 출처(MADE의 말)로 시작하지 않음'))
        if 'textless' in r and r['textless'] is not True:bad.append((i,'textless는 true만'));continue
        if bool(r.get('code'))==bool(r.get('textless')) or not r.get('operator'):bad.append((i,'operator와, code나 textless 가운데 하나만'));continue
        if r.get('confidence') not in CONFIDENCE:bad.append((i,f'confidence {r.get("confidence")}'))
        if 'edge' in r and not (isinstance(r['edge'],str) and r['edge'].strip()):bad.append((i,'edge는 흰 바깥의 출처 글'))
        if 'shape' in r and not (isinstance(r['shape'],str) and r['shape'].strip()):bad.append((i,'shape는 윤곽 점검의 예외로 두는 까닭'))
        for x in r.get('variants') or []:
            k=x.get('name')
            style(f'{i}.{k}',x)
            if set(x)-VARIANT_KEYS:bad.append((i,f'{k}의 모르는 칸 {sorted(set(x)-VARIANT_KEYS)}'))
            if not (isinstance(x.get('src'),str) and x['src'].strip()):bad.append((i,f'{k}의 근거(src) 없음'))
            if x.get('vector') not in svgs:bad.append((i,f'벡터 없음 {x.get("vector")}'))
            elif not num(x.get('aspect')) or abs(svg_aspect(svgs[x['vector']])-x['aspect'])>0.002*x['aspect']:bad.append((i,f'{k}의 aspect가 그림과 다름'))
        if r.get('variants') and r.get('variant') not in [x.get('name') for x in r['variants']]:bad.append((i,f'variant {r.get("variant")}'));continue
        full=r;r=chosen(r,pol)
        if r.get('layout') not in LAYOUT:bad.append((i,f'layout {r.get("layout")}'))
        style(i,r)
        art=None
        if r.get('official'):
            f=r['official'].get('file','');p=art_path('official',f);files.add(f)
            if not os.path.isfile(p):bad.append((i,f'운영사 파일 없음 {f}'))
            else:
                b=open(p,'rb').read()
                if hashlib.sha256(b).hexdigest()!=r['official'].get('sha256'):bad.append((i,f'운영사 파일의 해시가 다름 {f}'))
                # 원 밖의 바탕까지 네모로 보이면 안 된다: 오릴 원이 있고 파일 안에 들어야 한다
                w,h=jpeg_size(b);c=r['official'].get('circle');art=1.0
                if not (isinstance(c,list) and len(c)==3 and all(num(v) for v in c) and c[2]>0 and c[2]<=c[0]<=w-c[2] and c[2]<=c[1]<=h-c[2]):bad.append((i,f'circle {c}이 파일 {w}×{h} 안의 원이 아님'))
        elif r['show']=='official':bad.append((i,'show=official인데 운영사 파일이 없음'))
        for k in ('vector','numbered'):
            if r.get(k) and r[k] not in svgs:bad.append((i,f'벡터 없음 {r[k]}'))
        if not r.get('vector') and r['show']=='vector':bad.append((i,'show=vector인데 벡터가 없음'))
        if r['show']!='official' and r.get('vector') in svgs:art=svg_aspect(svgs[r['vector']])
        if not num(r.get('aspect')) or not 0.3<=r['aspect']<=4:bad.append((i,'aspect는 0.3~4'))
        elif art and abs(art-r['aspect'])>0.002*art:bad.append((i,f'aspect {r["aspect"]}가 그림({art:.4f})과 다름'))
        # 번호 칸이 든 그림은 역 번호와 이어 그릴 수 없다(00과 번호가 겹쳐 보임). 번호 칸이 없는 꼴을 combine으로 고르고, 바꿔 끼워도 자리가 같게 비율이 같아야 한다
        cv=next((x for x in full.get('variants') or [] if x.get('name')==full.get('combine')),None)
        # 글자 기호(code)를 글자 없는 그림(picture)으로 보이는 행도 같다: 그림과 번호만으로는 NK01의 NK가 사라진다
        bare=bool(r.get('code')) and r.get('vector') in drawn and letter_height(svgs[r['vector']]) is None and picture_height(svgs[r['vector']]) is not None
        if r['show']=='vector' and (r.get('layout') in NUMBERED or bare):
            if not cv:bad.append((i,'번호 칸이 든 꼴이나 글자 없는 그림을 쓰는데 역 번호와 이어 그릴 꼴(combine)이 없음'))
            elif cv.get('layout') in NUMBERED:bad.append((i,f'combine {full["combine"]}에도 번호 칸이 있음'))
            elif cv.get('vector') in svgs:
                if abs(cv['aspect']-r['aspect'])>0.01*r['aspect']:bad.append((i,'combine의 비율이 고른 꼴과 다름'))
                l=letter_height(svgs[cv['vector']]);d=effective(full,pol)['min_dp']
                if not l or l*d<LEGIBLE:bad.append((i,f'combine의 글자가 min_dp {d}에서 읽히지 않음'))
        elif 'combine' in full:bad.append((i,'번호 칸이 없는 꼴인데 combine이 있음'))
        # 그림을 바꿔 끼워도(번호 없는 꼴 ↔ 번호 든 꼴) 가장 작은 높이가 그 그림에 맞는지 본다
        v=effective(full,pol)
        # 둘레 원은 바깥 윤곽이 원인 기호에만 그린다. 고르지 않은 꼴도 모두 보아, 꼴을 바꿔도 네모 둘레에 원이 생기지 않게 한다
        for x in full.get('variants') or [full]:
            if float(x.get('rim',full.get('rim',(pol.get(r['operator']) or {}).get('rim',0)))) and x.get('vector') in drawn and not round_outline(svgs[x['vector']]):bad.append((i,f'rim은 바깥 윤곽이 원인 기호에만: {x["vector"]}. 원이 아니면 rim을 0으로'))
        if v['show']=='vector' and r.get('vector') in drawn:
            f=shape_faults(svgs[r['vector']])
            if f and not r.get('shape'):bad+=[(i,f'{r["vector"]}의 {g} 윤곽이 성김: {k} {n}') for g,k,n in f]
            if r.get('shape') and not f:bad.append((i,'윤곽 점검에 걸리지 않는데 예외(shape)가 있음'))
        if v['show']!='common_badge' and r.get('vector') in drawn:
            l=letter_height(svgs[r['vector']])
            if r.get('textless') or bare:
                if l is not None:bad.append((i,f'글자 없는 기호에 글자 묶음이 있음 {r["vector"]}'))
                p_=picture_height(svgs[r['vector']])
                if p_ is None:bad.append((i,f'그림 묶음(picture)이 없음 {r["vector"]}'))
                elif p_*v['min_dp']<PICTURE:bad.append((i,f'그림 높이가 min_dp {v["min_dp"]}에서 {p_*v["min_dp"]:.1f}dp: {math.ceil(PICTURE/p_)} 이상으로'))
                l=None
            elif l is None:bad.append((i,f'글자 묶음(letter·number)이 없음 {r["vector"]}'))
            if l and l*v['min_dp']<LEGIBLE:bad.append((i,f'글자 높이가 min_dp {v["min_dp"]}에서 {l*v["min_dp"]:.1f}dp: {math.ceil(LEGIBLE/l)} 이상으로'))
        for x in [full]+(full.get('variants') or []):
            if x.get('credit') is not None:bad+=[(i,w) for w in credit_faults(x['credit'])]
        bad+=[(i,w) for w in uncredited(full)]
        for u in r.get('uses') or []:
            if not u.get('of') or not u.get('from'):bad.append((i,'uses에는 of·from'));continue
            if not all(u.get(k) is None or _day(u[k]) for k in ('from','to')):bad.append((i,f'uses의 날짜 꼴 {u.get("from")}~{u.get("to")}'))
            if any(x>as_of for k in ('from','to') for x in re.findall(r'\d{4}-\d\d-\d\d',str(u.get(k) or ''))):bad.append((i,f'uses에 기준일({as_of}) 뒤의 날: 그 뒤에 본 것은 기준일로 적고 본 날은 src에'))
            for s in u.get('except') or []:
                if not all(str(s.get(k) or '').strip() for k in ('route','from','to','why')):bad.append((i,'except(그림이 붙지 않는 구간)에는 route·from·to·why'))
            for s in u.get('only') or []:
                if not all(str(s.get(k) or '').strip() for k in ('route','from','to','why')):bad.append((i,'only(그림이 붙는 한 구간)에는 route·from·to·why'))
            if 'only' in u and (not u['only'] or u.get('except')):bad.append((i,'only는 비울 수 없고 except와 함께 쓰지 않음'))
            # 한 대상의 같은 기호 글자에는 그날 그림 하나(확실히 쓰던 기간이 겹치지 않으면 여럿). 한 구간에만 붙는 그림(only)은 그 구간끼리만 겹침을 본다
            for o in u['of']:
                for at in [section(s) for s in u['only']] if u.get('only') else [None]:
                    if not all(u.get(k) is None or _day(u[k]) for k in ('from','to')):continue
                    a_,b_=lohi(u['from'])[1],lohi(u['to'])[0] if u.get('to') else '9999-12-31'
                    for j,c_,d_ in used[(o,key(r),at)]:
                        if a_<d_ and c_<b_:bad.append((i,f'{o} {key(r)}를 {j}도 씀'))
                    used[(o,key(r),at)].append((i,a_,b_))
    for d,_,fs in os.walk(os.path.join(ART,'official')):
        for f in fs:
            n=os.path.relpath(os.path.join(d,f),os.path.join(ART,'official')).replace(os.sep,'/')
            if n not in files and f!='README.txt':bad.append((n,'행이 없는 운영사 파일'))
    # 행이 지워지면 그 그림만 남는다
    if len(rows)>1:bad+=[(n,'행이 없는 벡터') for n in sorted(set(svgs)-{v for r in rows for v in [r.get('vector'),r.get('numbered')]+[x.get('vector') for x in r.get('variants') or []]})]
    return bad

# ---- 만든이 표기
def _credited(rows):
    """[(만든이 표기, [그 자료를 본뜬 벡터 이름])]. 고르지 않은 꼴과 번호 칸이 있는 꼴도 저장소에 있으므로 다 적는다. 꼴이 제 credit을 가지면(null이면 다른 자료) 그것을 따른다"""
    by=collections.OrderedDict()
    for r in sorted(rows,key=lambda r:r['id']):
        c=r.get('credit');own=[(r.get('vector'),c),(r.get('numbered'),c)]+[(v['vector'],v['credit'] if 'credit' in v else c) for v in r.get('variants') or []]
        for n,c in own:
            if n and c:
                g=by.setdefault(tuple(c.get(k,'') for k in CREDIT),[])
                if n not in g:g.append(n)
    return [(dict(zip(CREDIT,k)),sorted(v)) for k,v in by.items()]
def credit_lines(rows):
    """자료 하나에 한 줄. NOTICE와 앱 라이선스 화면이 같은 글을 쓴다. CC BY·BY-SA 자료를 본뜬 그림은 그 라이선스 그대로다"""
    out=[]
    for c,names in _credited(rows):
        own=f' This drawing: {c["licence"]}.' if c['licence'].startswith('CC BY') else ''
        url=f' ({c["licence_url"]})' if c['licence_url'] else ''
        out.append(f'{", ".join(n+".svg" for n in names)}: based on "{c["title"]}" by {c["author"]}, {c["licence"]}{url}, {c["page"]}. Changes: {c["changes"]}.{own}')
    return out
TRADEMARK=('Line symbols, their shapes and line codes belong to their respective railway operators. They are used only to identify the lines.\n'
           'This app is not affiliated with, sponsored by, or endorsed by any operator.')
LICENCE=('No licence for the symbols or their shapes is given here. The Apache License 2.0 covers only what this project added: the file structure, the layout and the code. '
         'Drawings based on CC BY or CC BY-SA pictures stay under the licence listed for each of them.')
def origin(rows):
    """벡터를 만든 방법(영어). 수는 행에서 센다. 자세한 설명은 docs/research/v1.1.0-line-emblems.md 2.2 한 곳에 있다"""
    n=collections.Counter(made(r) for r in rows)
    return (f'The vector drawings of the {len(rows)} symbols are not original designs. Their outlines come from: '
            f'vector files published by railway operators, {n["vector"]} symbols (the outline coordinates were measured in the file and written into SVG files of this project); '
            f'raster pictures published by the operators, {n["raster"]} symbols (redrawn); photographs of station signs, {n["photo"]} symbols (redrawn, credited below); '
            f'pictures on Wikimedia Commons, {n["commons"]} symbols (redrawn, credited below). '
            'Versions without a station number, or with the number 01, were laid out by this project from those outlines.'
            +('' if supplied(rows) else ' No file supplied by an operator is included as it is.'))
SUPPLIED='Tokyo Metro line symbols are the files supplied by Tokyo Metro, unchanged. The app draws the circle of the symbol only, without the square ground of the picture.'
def supplied(rows):return any(r.get('official') for r in rows)
def credits(rows):
    """앱의 라이선스 화면에 싣는 글(영어). 원 자료 이름과 만든이는 원문 그대로"""
    out=[TRADEMARK,'']+([SUPPLIED,''] if supplied(rows) else [])+[origin(rows),'',LICENCE,'','File names are those in apps/noriori/assets/emblems/vector/ of the source repository.','']
    for l in credit_lines(rows):out+=[l,'']
    return '\n'.join(out).rstrip()+'\n'
MARK=('<!-- line symbol credits: generated by tools/emblems.py -->','<!-- end of line symbol credits -->')
PATH_ROW='| apps/noriori/assets/emblems/ '
OFFICIAL_ROW='| apps/noriori/assets/emblems/official/ | Line symbol files supplied by the railway operator, unchanged. Copyright and trademark of the operator (Tokyo Metro Co., Ltd.), used under its terms. Not licensed for reuse from this repository |\n'
def notice(text,rows):
    """NOTICE의 표식 사이와 운영사 파일의 경로 줄(운영사 파일을 실을 때만)을 갈아 끼운다"""
    a,b=MARK;text=text.replace(OFFICIAL_ROW,'')
    if text.count(a)!=1 or text.count(b)!=1 or text.count(PATH_ROW)!=1:raise SystemExit('emblems: NOTICE에 표식이나 경로 줄이 없습니다')
    if supplied(rows):text=text.replace(PATH_ROW,OFFICIAL_ROW+PATH_ROW)
    body='\n'.join([TRADEMARK,origin(rows),LICENCE,'Pictures by other people used for the drawings:']+['- '+l for l in credit_lines(rows)])
    return text[:text.index(a)+len(a)]+'\n'+body+'\n'+text[text.index(b):]
def outputs(rows):
    return {BIN:pack_vectors(shipped(rows,policy(),vectors())),CREDITS:credits(rows).encode(),NOTICE:notice(open(NOTICE,encoding='utf-8').read(),rows).encode()}
if __name__=='__main__':
    rows=load();bad=problems(rows,policy())
    for i,w in bad:print(f'{i}: {w}')
    if bad:sys.exit(f'emblems: 문제 {len(bad)}건')
    if '--all' in sys.argv:      # 시험용: 저장소의 모든 벡터를 묶은 파일(앱에는 넣지 않음)
        open(sys.argv[sys.argv.index('--all')+1],'wb').write(pack_vectors(vectors()));sys.exit()
    out=outputs(rows)
    if '--write' in sys.argv:
        for p,b in out.items():open(p,'wb').write(b)
    stale=[os.path.relpath(p,ROOT) for p,b in out.items() if not os.path.isfile(p) or open(p,'rb').read()!=b]
    if stale:sys.exit('emblems: 생성 파일이 원본과 다릅니다(python3 -I tools/emblems.py --write): '+', '.join(stale))
    n=collections.Counter(effective(r,policy())['show'] for r in rows)
    print(f'emblems: 기호 {len(rows)} (운영사 파일 {n["official"]}, 벡터 {n["vector"]}, 공통 배지 {n["common_badge"]}), 앱에 싣는 벡터 {len(shipped(rows,policy(),vectors()))} {len(out[BIN])}바이트')
