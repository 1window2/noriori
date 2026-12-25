# -*- coding: utf-8 -*-
# Mapbox Vector Tile(2.1) 읽기. 외부 모듈 없이 protobuf를 직접 푼다. 국토지리원 최적화 벡터 타일(optimal_bvmap)의 선 레이어와, 선형 검사(check_geometry)가 우리 타일의 선·점 레이어를 읽는 데 쓴다
# 좌표는 타일 안 정수 좌표(0..extent)다. 타일 버퍼(extent 밖으로 나간 부분)는 clip_line으로 타일 경계에서 정확히 자른다
import gzip,struct,math

def varint(b,i):
    """protobuf의 varint 하나. (값, 다음 자리)"""
    r=s=0
    while True:
        c=b[i];i+=1;r|=(c&0x7f)<<s;s+=7
        if c<0x80:return r,i

def _fields(b):
    """(필드 번호, 와이어 형식, 값). 길이 구분(2)은 bytes, varint(0)는 정수"""
    i=0;n=len(b)
    while i<n:
        k,i=varint(b,i);f,w=k>>3,k&7
        if w==0:v,i=varint(b,i)
        elif w==2:
            L,i=varint(b,i);v=b[i:i+L];i+=L
        elif w==1:v=b[i:i+8];i+=8
        elif w==5:v=b[i:i+4];i+=4
        else:raise ValueError(f'MVT: 모르는 와이어 형식 {w}')
        yield f,w,v

def _packed(b):
    out=[];i=0
    while i<len(b):
        v,i=varint(b,i);out.append(v)
    return out

def _value(b):
    for f,w,v in _fields(b):
        if f==1:return v.decode('utf-8')
        if f==2:return struct.unpack('<f',v)[0]
        if f==3:return struct.unpack('<d',v)[0]
        if f==4:return v-(1<<64) if v>=1<<63 else v
        if f==5:return v
        if f==6:return (v>>1)^-(v&1)
        if f==7:return bool(v)
    return None

def _zz(v):return (v>>1)^-(v&1)

def _lines(cmds):
    """선 도형 명령을 선 목록으로. 각 선은 [(x, y), ...] 타일 정수 좌표"""
    out=[];cur=None;x=y=0;i=0;n=len(cmds)
    while i<n:
        c=cmds[i];i+=1;op,cnt=c&7,c>>3
        if op==1:      # MoveTo
            for _ in range(cnt):
                x+=_zz(cmds[i]);y+=_zz(cmds[i+1]);i+=2
                if cur and len(cur)>1:out.append(cur)
                cur=[(x,y)]
        elif op==2:    # LineTo
            for _ in range(cnt):
                x+=_zz(cmds[i]);y+=_zz(cmds[i+1]);i+=2
                cur.append((x,y))
        elif op==7:pass   # ClosePath (선에는 없음)
        else:raise ValueError(f'MVT: 모르는 도형 명령 {op}')
    if cur and len(cur)>1:out.append(cur)
    return out

def _points(cmds):
    """점 도형 명령을 점 목록으로. [(x, y), ...] 타일 정수 좌표"""
    out=[];x=y=0;i=0;n=len(cmds)
    while i<n:
        c=cmds[i];i+=1;op,cnt=c&7,c>>3
        if op!=1:raise ValueError(f'MVT: 점 도형에 MoveTo가 아닌 명령 {op}')
        for _ in range(cnt):
            x+=_zz(cmds[i]);y+=_zz(cmds[i+1]);i+=2;out.append((x,y))
    return out

def decode(body,want=None):
    """타일 하나. {레이어 이름: (extent, [(도형 형식, 속성, 좌표)])}. want를 주면 그 레이어만 푼다.
    선(도형 형식 2)은 선 목록, 점(도형 형식 1)은 점 목록으로 풀고 나머지 도형은 None으로 둔다"""
    if body[:2]==b'\x1f\x8b':body=gzip.decompress(body)
    layers={}
    for f,w,v in _fields(body):
        if f!=3:continue
        name=None;keys=[];vals=[];feats=[];ext=4096
        for lf,lw,lv in _fields(v):
            if lf==1:name=lv.decode('utf-8')
            elif lf==2:feats.append(lv)
            elif lf==3:keys.append(lv.decode('utf-8'))
            elif lf==4:vals.append(_value(lv))
            elif lf==5:ext=lv
        if want is not None and name not in want:continue
        out=[]
        for fb in feats:
            tags=[];gt=None;geom=[]
            for ff,fw,fv in _fields(fb):
                if ff==2:tags=_packed(fv) if fw==2 else [fv]
                elif ff==3:gt=fv
                elif ff==4:geom=_packed(fv) if fw==2 else [fv]
            props={keys[tags[j]]:vals[tags[j+1]] for j in range(0,len(tags)-1,2)}
            out.append((gt,props,_lines(geom) if gt==2 else _points(geom) if gt==1 else None))
        layers[name]=(ext,out)
    return layers

def clip_line(pts,ext):
    """선을 타일 정사각형 [0, ext]로 자른다(Liang–Barsky). 버퍼에 걸친 부분은 이웃 타일이 그리므로 경계에서 끊고, 나뉜 조각을 모두 돌려준다"""
    out=[];cur=[]
    for (x0,y0),(x1,y1) in zip(pts,pts[1:]):
        dx,dy=x1-x0,y1-y0;t0,t1=0.0,1.0;ok=True
        for p,q in ((-dx,x0),(dx,ext-x0),(-dy,y0),(dy,ext-y0)):
            if p==0:
                if q<0:ok=False;break
                continue
            r=q/p
            if p<0:
                if r>t1:ok=False;break
                if r>t0:t0=r
            else:
                if r<t0:ok=False;break
                if r<t1:t1=r
        if not ok or t0>t1:
            if len(cur)>1:out.append(cur)
            cur=[];continue
        a=(x0+t0*dx,y0+t0*dy);b=(x0+t1*dx,y0+t1*dy)
        if cur and cur[-1]==a:cur.append(b)
        else:
            if len(cur)>1:out.append(cur)
            cur=[a,b]
        # 선분이 경계에서 잘려 끝났으면 그 조각을 닫는다
        if t1<1.0:
            if len(cur)>1:out.append(cur)
            cur=[]
    if len(cur)>1:out.append(cur)
    return out

def to_lonlat(z,tx,ty,ext,x,y):
    """타일 좌표를 경위도로 (Web 메르카토르)"""
    n=2**z
    lon=(tx+x/ext)/n*360.0-180.0
    lat=math.degrees(math.atan(math.sinh(math.pi*(1-2*(ty+y/ext)/n))))
    return lon,lat
