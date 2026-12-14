# -*- coding: utf-8 -*-
# PMTiles v3 읽기. 외부 모듈 없이 머리·디렉터리(gzip)·타일 자리를 푼다. 빌드한 rail.pmtiles·rail-osm.pmtiles를 감사(check_geometry)와 회귀 대조가 직접 디코드한다
# 형식: https://github.com/protomaps/PMTiles/blob/main/spec/v3/spec.md (머리 127바이트, 디렉터리는 varint 열 네 개, 타일 ID는 줌별 힐베르트 순서)
import gzip,struct

def _varint(b,i):
    r=s=0
    while True:
        c=b[i];i+=1;r|=(c&0x7f)<<s;s+=7
        if c<0x80:return r,i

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
        n,i=_varint(b,0);ids=[];rl=[];ls=[];os_=[];t=0
        for _ in range(n):
            v,i=_varint(b,i);t+=v;ids.append(t)
        for _ in range(n):
            v,i=_varint(b,i);rl.append(v)
        for _ in range(n):
            v,i=_varint(b,i);ls.append(v)
        for k in range(n):
            v,i=_varint(b,i)
            os_.append(os_[k-1]+ls[k-1] if v==0 and k>0 else v-1)
        return list(zip(ids,rl,ls,os_))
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
