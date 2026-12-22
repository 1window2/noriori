# -*- coding: utf-8 -*-
# 한 시점만 아는 운행 계통의 기간을 그 선로에서 셈한다. 규칙은 여기 한 곳에만 적는다.
#
# 규칙: 어느 날(또는 어느 달·해)의 표·노선도에만 나오고 시작한 날과 끝난 날을 적은 자료가 없는 계통도 넣는다. 정의(data/overrides/services.json)의 판에는
#   그 시점을 `seen`(날짜 표기 그대로: 1962-08-XX, 196X-XX-XX, [1960-01-01..1969-12-31])으로만 적고, from·to는 이 도구가 채운다.
#   - 바깥 한계: 그 시점을 품고, 경로의 모든 칸과 두 끝 역·정차역이 끊이지 않고 있던(운휴도 끊음) 가장 긴 기간 [처음, 끝). 같은 계통에 다른 판이 있으면
#     앞 판이 끝날 수 있는 가장 이른 날부터, 뒤 판이 시작할 수 있는 가장 늦은 날까지다
#   - from = [처음..시점의 마지막 날], to = [시점의 첫날의 다음 날..끝). 시점이 하루가 아니면 확실한 날이 없어 앱에 「운행 시기 불확실」로 나온다
#   - 시점이 그 기간 밖에 걸친 만큼은 잘라 쓴다. 기간이 끝난 뒤(역 이전·휴지 뒤)의 판은 따로 근거가 있어야 하고, 시점 하나로 잇지 않는다
#   - 그보다 좁은 한계는 근거가 있을 때만 `limit`: {"from": 날, "to": 날, "why": 까닭, "src": 자료}로 적는다
# 손으로 적은 from·to는 셈과 다르면 감사 K261g가 건다.
#   python3 -I tools/service_limits.py [--write]    컴파일한 build/master.sqlite의 선로를 읽는다. 인자가 없으면 견주기만 한다(다르면 끝 코드 1)
import json,os,sys
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from lib import lohi
END='9999'
def seen_days(x):
    """시점의 (첫날, 마지막 날)"""
    return lohi(x)
def window(S,parts,stops,lo,hi):
    """[lo, hi] 안의 하루를 품고 경로와 역이 끊이지 않는 기간 [처음, 끝). 없으면 None"""
    from audit_services import day
    rs=list(dict.fromkeys(p[0] for p in parts));need=list(dict.fromkeys(list(stops)+[parts[0][1],parts[-1][2]]))
    # 옮겨진 역은 옛 자리와 새 자리를 한 역으로 본다
    by=getattr(S,'_halt_by_station',None)
    if by is None:
        by=S._halt_by_station={}
        for (r,y),vs in S.halt.items():by.setdefault((r,S.st(y)),[]).extend(vs)
    halts={x:[v for r in rs for v in by.get((r,S.st(x)),())] for x in need}
    cut={'0001-01-01'}
    for r in rs:
        for e in S.redge[r]:
            for p in S.life[e]:cut|={p[0],p[3]}
    for v in halts.values():
        for p in v:cut|={p[0],p[3]}
    cut=sorted(x for x in cut if x<END)
    def ok(d):
        if not all(any(a<=d<t for a,b,c,t in v) for v in halts.values()):return False
        ws=[S.walk(tuple(p),d,False) for p in parts]
        return None not in ws and not any(S.life_on(e,d)=='suspended' for w in ws for e in w[0])
    runs=[]
    for i,d in enumerate(cut):
        t=cut[i+1] if i+1<len(cut) else '9999-12-31'
        if not ok(d):continue
        if runs and runs[-1][1]==d:runs[-1][1]=t
        else:runs.append([d,t])
    hit=[r for r in runs if r[0]<=hi and lo<r[1]]
    # 시점이 여러 토막에 걸치면(옮긴 역이 되돌아온 꼴) 판을 나눠 적어야 한다
    return tuple(hit[0]) if len(hit)==1 else None
def rng(a,b):return a if a==b else f'[{"" if a<"0002" else a}..{b}]'
def limits(S,sid,eds):
    """계통 하나의 모든 판에서 `seen` 판의 {판 번호: (from, to)}. eds는 시작 차례의 정의 행이다"""
    from audit_services import day
    out={}
    def first_end(k):x=eds[k].get('seen');return day(seen_days(x)[0],1) if x else S.ed[sid][k]['tl']
    def last_start(k):x=eds[k].get('seen');return seen_days(x)[1] if x else S.ed[sid][k]['fh']
    for k,(ed,e) in enumerate(zip(eds,S.ed[sid])):
        if not ed.get('seen'):continue
        lo,hi=seen_days(ed['seen']);w=window(S,e['parts'],e['stops'],lo,hi)
        if w is None:raise SystemExit(f'service_limits: {sid} 판 {k}: 시점 {ed["seen"]}에 이어진 경로가 하나로 정해지지 않음')
        L=ed.get('limit') or {};a,b=w
        if L and not (L.get('why') and L.get('src')):raise SystemExit(f'service_limits: {sid} 판 {k}: limit에 why·src가 없음')
        before=first_end(k-1) if k else None;after=last_start(k+1) if k+1<len(eds) else None
        a=max([a]+[x for x in(L.get('from'),before) if x]);b=min([b]+[x for x in(L.get('to'),after) if x])
        if b>=END:raise SystemExit(f'service_limits: {sid} 판 {k}: 선로가 지금도 있어 끝의 한계가 없음. 다니지 않은 것이 확실한 날을 limit.to에 근거와 함께 적을 것')
        out[k]=(rng(a,min(hi,day(b,-1))),rng(day(max(lo,a),1),b))
    return out
def order(eds):return sorted(eds,key=lambda e:lohi(e.get('from'))[0] or lohi(e.get('seen'))[0] or '')
def main():
    import sqlite3
    from audit_services import Services,ROOT
    from common import open_ro
    P=os.path.join(ROOT,'data','overrides','services.json');o=lambda f:json.load(open(os.path.join(ROOT,'data','overrides',f),encoding='utf-8'))
    src=o('services.json');b=os.path.join(ROOT,'build');S=Services(open_ro(os.path.join(b,'master.sqlite')),open_ro(os.path.join(b,'names.sqlite')),src,o('line_color.json'),o('moved.json'),o('as_of.json')['as_of'])
    n=bad=0
    for r in src:
        eds=order(r['editions'])
        for k,(f,t) in limits(S,r['id'],eds).items():
            n+=1
            if (eds[k].get('from'),eds[k].get('to'))!=(f,t):
                bad+=1;print(r['id'],k,(eds[k].get('from'),eds[k].get('to')),'→',(f,t));eds[k]['from'],eds[k]['to']=f,t
    print(f'시점만 아는 판 {n}, 셈과 다른 판 {bad}')
    if bad and '--write' in sys.argv:
        with open(P,'w',encoding='utf-8') as h:json.dump(src,h,ensure_ascii=False,indent=1);h.write('\n')
    return 1 if bad and '--write' not in sys.argv else 0
if __name__=='__main__':sys.exit(main())
