# -*- coding: utf-8 -*-
# compile이 함께 쓰는 것: 운행 계통 정의의 역 이름 → 노드.
# 운행 계통의 판. 원본은 역을 일본어 이름으로 적는다(tools/gen_source.py). 여기서 그 판 경로의 노드로 바꾼다.
# 같은 경로에 같은 이름이 둘이면(옛 이름·옛 자리: 紀勢本線 和歌山, 関西本線 湊町, 予讃線 高松（旧）) 판 기간 [from, to)에
# 그 계통에 서고 그 이름이던 노드를 고른다. 그래도 하나로 못 가리거나 못 찾으면 오류다 (사용자 결정 2026-11-08)
import collections,types
import datetime as _dt
from lib import *
def service_nodes(names,aliases,nodes,routes,by_route,err,TODAY):
    """부르는 때의 이름·역 행으로 찾기 함수를 만든다"""
    _sv_name=collections.defaultdict(list);_sv_last=collections.defaultdict(list)
    for x in names:
        if x['entity_type']=='node' and x['lang']=='ja' and x.get('valid_to') and x['valid_to']!='ongoing':_sv_last[(x['id'],x.get('line'))].append(x['valid_to'])
    for x in names:
        if x['entity_type']=='node' and x['lang']=='ja':
            vf_=x.get('valid_from')
            # 날짜 없는 지금 이름은 옛 이름이 끝난 날부터다 (東和歌山 → 和歌山)
            if vf_ is None and not x.get('valid_to'):
                prev_=_sv_last.get((x['id'],x.get('line'))) or (_sv_last.get((x['id'],None)) if x.get('line') else None)
                if prev_:vf_=max(prev_,key=lambda v:lohi(v)[1])
            _sv_name[x['text']].append((x['id'],vf_,x.get('valid_to'),x.get('line'),False))
    # 별칭(옛 표제 등)으로도 찾지만 기간은 모르는 것으로 본다
    for x in aliases:
        if x['entity_type']=='node':_sv_name[x['text']].append((x['id'],None,None,None,True))
    def _sv_over(f_,t_,lo_,hi_,strict):
        """기간 [f_, t_)가 판 [lo_, hi_)와 겹치는가. strict면 범위 날짜를 좁게 본다"""
        a_=lohi(f_)[1 if strict else 0] or '0000-01-01';b_=lohi(t_)[0 if strict else 1] or '9999-12-31'
        return a_<hi_ and b_>lo_
    def _sv_named_on(r,day):
        """이름 행 r이 그날의 이름인가"""
        return (lohi(r[1])[1] or '0000-01-01')<=day<(lohi(r[2])[0] or '9999-12-31')
    def _sv_pick(sid,ed_,kind,name,cands,lo_,hi_):
        """이름 name인 후보 (노드, 역 행, 노선) 중 판 기간에 그 이름으로 그 계통에 선 노드. 점수가 가장 높은 후보들을 돌려준다"""
        rows=_sv_name.get(name,[])
        def score(c):
            n_,rs_,line=c
            nm=[r for r in rows if r[0]==n_ and not r[4] and (r[3] is None or r[3]==line)]
            return (any(_sv_over(r[1],r[2],lo_,hi_,True) for r in nm),any(_sv_over(x['valid_from'],x['valid_to'],lo_,hi_,True) for x in rs_),
                    any(_sv_over(r[1],r[2],lo_,hi_,False) for r in nm),any(_sv_over(x['valid_from'],x['valid_to'],lo_,hi_,False) for x in rs_))
        # 판 기간 전체가 넓어(시작 모름 등) 둘 다 그 이름이던 때가 있으면 판 마지막 날(지금 판이면 기준일)의 이름으로 가린다
        end_=TODAY if hi_>=TODAY else (_dt.date.fromisoformat(hi_)-_dt.timedelta(days=1)).isoformat()
        def score(c,_base=score):
            n_,_,line=c
            return _base(c)+(any(_sv_named_on(r,end_) for r in rows if r[0]==n_ and not r[4] and (r[3] is None or r[3]==line)),)
        have={r[0] for r in rows}
        cs=[c for c in cands if c[0] in have]
        if not cs:
            err('service_name_missing',(sid,ed_.get('valid'),kind,name));return []
        top=max(score(c) for c in cs)
        return [c for c in cs if score(c)==top]
    def _sv_rows(rid):
        """계통의 역 행을 노드별로 묶어 순번 순서로. 기간이 다른 같은 노드는 한 후보다"""
        out={}
        for x in by_route.get(rid,[]):
            out.setdefault(x['node_id'],[x['seq'],[]])[1].append(x)
        return sorted(((n_,v[1],v[0]) for n_,v in out.items()),key=lambda z:z[2])
    def _sv_grp(n_):
        """같은 역 묶음(group)의 노드는 한 역이다. 부분이 그 안의 다른 노드로 넘어가도 이어지고, 같은 이름 노드가 그 안에 여럿이어도 앞의 것을 쓴다 (長崎 住吉: 赤迫支線 끝과 本線 시작)"""
        return nodes[n_].get('group') or n_ if n_ in nodes else n_
    def ends(sid,ed_):
        """판의 부분마다 (계통, 시작 노드, 끝 노드). 못 찾은 부분은 None. 이름이 여럿에 걸리면 앞의 것이고, 못 가린 이름은 c4가 오류로 알린다"""
        lo_,hi_=lohi(ed_['valid'][0])[0] or '0000-01-01',lohi(ed_['valid'][1] or 'ongoing')[1];out=[]
        for p_ in ed_['parts']:
            rid=p_.get('route')
            if rid not in routes:out.append(None);continue
            if 'a' not in p_:out.append((rid,p_['from'],p_['to']));continue
            got=[_sv_pick(sid,ed_,'parts',p_[k_],[(n_,rs_,routes[rid]['line']) for n_,rs_,_ in _sv_rows(rid)],lo_,hi_) for k_ in ('a','b')]
            out.append((rid,got[0][0][0],got[1][0][0]) if all(got) else None)
        return out
    return types.SimpleNamespace(name=_sv_name,over=_sv_over,pick=_sv_pick,rows=_sv_rows,grp=_sv_grp,ends=ends)
