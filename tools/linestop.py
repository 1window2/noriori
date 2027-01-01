# -*- coding: utf-8 -*-
# 환승역의 노선별 역 점(타일 층 linestop). 환승역 배치(station_platform)에 든 노드에 닿는 칸의 끝마다 점 하나를 그 칸의 그린 선 위에 둔다.
# 통합 노드(hubnode)는 여러 노선의 가운데라 노선 하나만 그리면 선에서 떨어져 보인다. 스포트라이트와 노선 단독 보기가 그 칸의 열쇠로 골라 쓴다.
# 타일을 만드는 쪽(gen_tiles.py)과 전국 검사(test_linestop.py)가 함께 쓴다
from lib import first_year,last_year
from map_points import nearest
MINZ,MAXZ=8,14      # 점이 모두 실리는 배율. 통합 노드(hubnode)와 같은 z8부터다
ON_LINE_M=1.0       # 점은 타일에 그린 제 칸의 선에서 이 안이다
# 승강장 묶음 점을 그대로 쓰는 거리. 타일이 선과 점을 따로 반올림하고 선을 간추리는 몫(z14에서 0.25 m 안)을 ON_LINE_M에서 뺀 값이다
KEEP_M=.75
def key(n,end):
    """칸 번호 n의 끝(0은 from_node, 1은 to_node)의 열쇠"""
    return 2*n+end
def pick(rows,lines):
    """그 노드의 행 [(노선 또는 None, …)] 가운데 칸의 노선들 것. 제 행이 없으면 노선이 빈 행, 그것도 없으면 모두"""
    return [r for r in rows if r[0] in lines] or [r for r in rows if r[0] is None] or list(rows)
def place(dots,raws,line):
    """(위도, 경도, 선 위로 옮겼나). dots는 승강장 묶음 점, raws는 묶기 전의 승강장 자리 [(위도, 경도)], line은 그린 선 [[경도, 위도]].
    묶음 점이 선 위면 그대로 쓰고, 아니면 승강장 자리를 선 위로 내린다. 선이 없는 칸(0 km)은 묶음 점 그대로다"""
    if not line:return (*dots[0],False)
    near=min(((nearest(*p,line)[0],i) for i,p in enumerate(dots)),default=None)
    if near and near[0]*1000<=KEEP_M:return (*dots[near[1]],False)
    _,la,lo=min(nearest(*p,line) for p in raws)
    return la,lo,True
def years(life,stops):
    """폐선 여부와 해(closed·fy·ty). 칸이 있고 그 노선이 그 역에 서던 동안만 보인다: 칸의 기간 life와 정차 기간 stops [(처음, 끝)]의 겹침이다.
    끝이 열려 있으면 칸은 ongoing, 정차는 9999다. 모르는 시작은 fy를 적지 않는다(station 층과 같음)"""
    f,t=life;open_=lambda v:v in ('ongoing','9999')
    stops=[s for s in stops if s[1]]
    fs=[first_year(f)];ts=[last_year(t) or 9999];shut=not open_(t)
    if stops:
        a=[first_year(x) for x,_ in stops if x]
        fs.append(min(a) if a else None);ts.append(max(last_year(x) or 9999 for _,x in stops));shut=shut or not any(open_(x) for _,x in stops)
    fs=[x for x in fs if x is not None];p=dict(closed=int(shut),ty=min(ts))
    if fs:p['fy']=max(fs)
    return p
