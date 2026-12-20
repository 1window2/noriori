# -*- coding: utf-8 -*-
# 여러 도구가 같이 쓰는 작은 함수. 불러오기만으로는 아무 일도 하지 않는다(데이터 파일을 읽지 않고 lib.py도 부르지 않는다)
import hashlib,sqlite3
from pathlib import Path

def decode_polyline(encoded,*,order='latlon'):
    """구글 polyline(소수 5자리)을 좌표 목록으로. order='latlon'이면 (위도, 경도), 'lonlat'이면 (경도, 위도) 튜플이다"""
    if order not in ('latlon','lonlat'):raise ValueError(f'order는 latlon 또는 lonlat: {order}')
    out=[];i=0;lat=lon=0
    while i<len(encoded):
        v=[]
        for _ in range(2):
            r=sh=0
            while True:
                b=ord(encoded[i])-63;i+=1;r|=(b&0x1f)<<sh;sh+=5
                if b<0x20:break
            v.append(~(r>>1) if r&1 else r>>1)
        lat+=v[0];lon+=v[1]
        out.append((lat/1e5,lon/1e5) if order=='latlon' else (lon/1e5,lat/1e5))
    return out

def file_sha256(path):
    """파일 내용의 sha256(16진 문자열). 1 MiB씩 읽는다"""
    h=hashlib.sha256()
    with open(path,'rb') as f:
        for b in iter(lambda:f.read(1<<20),b''):h.update(b)
    return h.hexdigest()

def open_ro(path):
    """SQLite 파일을 읽기 전용으로 연다. 파일이 없으면 새로 만들지 않고 실패한다"""
    return sqlite3.connect(f'file:{Path(path).resolve()}?mode=ro',uri=True)
