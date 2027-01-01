# -*- coding: utf-8 -*-
# PMTiles v3 읽기와 머리의 경계 고치기. 외부 모듈 없이 머리·디렉터리(gzip)·타일 자리를 푼다. 빌드한 rail.pmtiles·rail-osm.pmtiles를 감사(check_geometry)와 회귀 대조가 직접 디코드한다
# 형식: https://github.com/protomaps/PMTiles/blob/main/spec/v3/spec.md (머리 127바이트, 디렉터리는 varint 열 네 개, 타일 ID는 줌별 힐베르트 순서)
import gzip,json,os,struct,unittest
from mvt import varint
# 배포하는 지도 파일 셋은 머리의 경계(102~117바이트, 서·남·동·북 순서의 int32 LE, 1e-7도)를 온 세계로 통일한다. 경계가 화면보다 좁은 원천이 있으면 MapLibre(iOS Metal)가
# 그 원천의 타일 몇 장으로만 스텐실을 그려, 이웃 타일의 육지까지 통째로 잘린다(maplibre-native #4804: 沖縄~奄美 z6 타일 6/54/26). 타일이 없는 자리는 디렉터리가 그대로 알려 준다
FILES=('base.pmtiles','rail.pmtiles','rail-osm.pmtiles')
WORLD=(-180,-85,180,85);BOUNDS_AT,BOUNDS=102,struct.Struct('<4i')
def head(path):
    with open(path,'rb') as f:h=f.read(127)
    if len(h)<127 or h[:7]!=b'PMTiles' or h[7]!=3:raise ValueError(f'PMTiles v3가 아닙니다: {path}')
    return h
def bounds(path):
    """머리의 경계 (서, 남, 동, 북) 도"""
    return tuple(v/1e7 for v in BOUNDS.unpack_from(head(path),BOUNDS_AT))
def set_bounds(path,box=WORLD):
    """머리의 경계 16바이트만 바꿔 쓴다. 매니페스트의 해시를 세기 전에 부른다"""
    head(path)
    with open(path,'r+b') as f:f.seek(BOUNDS_AT);f.write(BOUNDS.pack(*(round(v*1e7) for v in box)))
def bad_bounds(folder):
    """지도 파일 셋 가운데 없거나 경계가 온 세계가 아닌 것 [(파일, 까닭)]"""
    out=[]
    for x in FILES:
        p=os.path.join(folder,x)
        if not os.path.exists(p):out.append((x,'파일이 없음'))
        elif bounds(p)!=WORLD:out.append((x,f'머리의 경계 {bounds(p)}가 온 세계 {WORLD}가 아님'))
    return out
def need(folder,files=FILES):
    """시험이 읽을 빌드 파일을 챙긴다. 없으면 건너뛰되, NORIORI_REQUIRE_TILES=1(tools/all.sh가 타일을 만든 뒤)이면 실패다: 읽을 것이 없어 통과한 시험은 아무것도 지키지 않는다"""
    gone=[x for x in files if not os.path.exists(os.path.join(folder,x))]
    if not gone:return
    if os.environ.get('NORIORI_REQUIRE_TILES')=='1':raise AssertionError(f'NORIORI_REQUIRE_TILES=1인데 빌드 파일이 없음: {", ".join(gone)}')
    raise unittest.SkipTest(f'빌드 파일이 없음: {", ".join(gone)}')

def _unz(b,comp):
    if comp in (0,1):return b
    if comp==2:return gzip.decompress(b)
    raise ValueError(f'PMTiles: 모르는 압축 {comp}')

def zxy(tid):
    """타일 ID → (z, x, y). 줌 z의 ID는 그 앞 줌 타일 수의 합 + 힐베르트 순번이다"""
    acc=0;z=0
    while True:
        n=1<<(2*z)
        if tid<acc+n:break
        acc+=n;z+=1
    d=tid-acc;x=y=0;s=1;side=1<<z
    while s<side:
        rx=1&(d//2);ry=1&(d^rx)
        if ry==0:
            if rx==1:x=s-1-x;y=s-1-y
            x,y=y,x
        x+=s*rx;y+=s*ry;d//=4;s*=2
    return z,x,y

class Reader:
    def __init__(self,path):
        self.f=open(path,'rb')
        h=self.f.read(127)
        if h[:7]!=b'PMTiles' or h[7]!=3:raise ValueError(f'PMTiles v3가 아닙니다: {path}')
        (self.root_off,self.root_len,self.meta_off,self.meta_len,self.leaf_off,self.leaf_len,
         self.data_off,self.data_len,_,_,_)=struct.unpack('<11Q',h[8:96])
        self.internal,self.tile_comp=h[97],h[98]
        self.minz,self.maxz=h[100],h[101]
    def _dir(self,off,ln):
        self.f.seek(off);b=_unz(self.f.read(ln),self.internal)
        n,i=varint(b,0);ids=[];rl=[];ls=[];os_=[];t=0
        for _ in range(n):
            v,i=varint(b,i);t+=v;ids.append(t)
        for _ in range(n):
            v,i=varint(b,i);rl.append(v)
        for _ in range(n):
            v,i=varint(b,i);ls.append(v)
        for k in range(n):
            v,i=varint(b,i)
            os_.append(os_[k-1]+ls[k-1] if v==0 and k>0 else v-1)
        return list(zip(ids,rl,ls,os_))
    def metadata(self):
        """머리에 딸린 JSON. vector_layers의 fields가 층마다 실린 속성 이름이다"""
        self.f.seek(self.meta_off);return json.loads(_unz(self.f.read(self.meta_len),self.internal))
    def entries(self):
        """(타일 ID, 데이터 자리, 길이). 같은 내용이 이어지는 타일(run length > 1)은 ID마다 하나씩 낸다"""
        st=[(self.root_off,self.root_len)]
        while st:
            off,ln=st.pop()
            for tid,rl,l,o in self._dir(off,ln):
                if rl==0:st.append((self.leaf_off+o,l));continue
                for k in range(rl):yield tid+k,self.data_off+o,l
    def tiles(self,z=None):
        """(z, x, y, 압축 푼 타일 바이트). z를 주면 그 줌만"""
        for tid,o,l in self.entries():
            zz,x,y=zxy(tid)
            if z is not None and zz!=z:continue
            self.f.seek(o);yield zz,x,y,_unz(self.f.read(l),self.tile_comp)
    def close(self):self.f.close()
