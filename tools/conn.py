# -*- coding: utf-8 -*-
# 위키 노선도 글과 노선 이름을 맞추는 정리 함수
import re
from lib import HT
NM=(('山陽電気鉄道','山陽電鉄'),('阪神電気鉄道','阪神'),('阪急電鉄','阪急'),('東京地下鉄','東京メトロ'),('Osaka Metro','OsakaMetro'),('大阪市高速電気軌道','OsakaMetro'),('横浜高速鉄道',''),('JR東海：',''),('JR西日本：',''),('JR東日本：',''),('JR貨物：',''),('：',''),(' ',''),('　',''),('ケ','ヶ'))
JRLINE=re.compile(r'^JR')
def clean(n):
    n=re.sub(r'[（(].*?[)）]','',n).strip()
    return JRLINE.sub('',n)
def norm(t):
    for a,b in NM:t=t.replace(a,b)
    return t
# 원자료가 회사 이름만 적은 현행 노선. 위키 문서 제목을 근거로 공식 노선명을 붙인다
LABEL=HT['CONN_LABEL']
# 본선 칸의 수직 분기 그림만 본다. '+x'는 없어진 옛 가지다
JUNC=re.compile(r'^[a-z]*ABZg(\+?)[lr]')
def rowtext(r):
    return norm(r['t']+' '+' '.join(r.get('l',[])))
def junc_side(r):
    ms=[JUNC.search(re.sub(r'\+x[lrf]+','',i)) for c in r['c'] for i in c]
    ms=[m for m in ms if m]
    if not ms:return None
    return 'u' if any(m.group(1) for m in ms) else 'd'
