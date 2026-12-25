# -*- coding: utf-8 -*-
# 이름에 양 끝을 붙이는 운행 계통의 괄호 「（A–B）」를 판의 양 끝 역에서 만든다. 규칙은 여기 한 곳에만 적는다.
#
# 규칙(이름에 양 끝을 붙이는 경우는 docs/rules/service-name.md): 괄호 안은 손으로 적지 않는다.
#   - A는 그 판 첫 부분의 시작 역, B는 마지막 부분의 끝 역이다. 판마다 끝 역이 다르면 이름도 판마다 다르다
#   - 역 이름은 세 언어 모두 우리 역 이름을 그대로 쓴다(대소문자·붙임표까지). 이름이 아닌 표시(옛 역 「（旧）」, 임시역 「（臨）」)만 뗀다. 끝 역이 그 판 도중에 이름을 바꿨으면 그날로 나눈다
#   - 괄호 앞은 지금 이름을 그대로 두되, 정식 노선의 이름을 쓰는 계통(naming의 step이 2나·3)은 그 노선이 다른 이름이던 때(京福電気鉄道 三国芦原線)에는 그때의 이름을 쓴다
#   - ja·ko·en에는 마지막 판의 이름을, name_history에는 그와 다른 앞 판의 이름을 그 판의 기간과 함께 적는다. 읽기(kana)에는 괄호를 넣지 않는다
#   - 시작의 뒤 끝이 끝난 날과 같은 판([A..X]부터 X까지)은 확실히 다닌 날이 없어도 다녔을 수 있는 날([A, X))의 이름을 센다. 이름 없는 판을 말없이 지나치지 않는다
#   - 지금 이름에 양 끝이 없어도(고리가 된 名城線) name_history의 양 끝은 그 기간의 판에서 같은 셈으로 맞춘다. 기간은 손으로 적은 것을 따른다: 양 끝을 붙인 까닭(같은 이름의 노선이나 계통)은 끝 역에서 셈할 수 없다
# 손으로 적은 것이 셈과 다르면 감사 K265b가 건다.
#   python3 -I tools/service_ends.py [--write]    컴파일한 build/의 두 DB에서 역 이름을 읽는다. 인자가 없으면 견주기만 한다(다르면 끝 코드 1)
import json,os,re,sys
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from lib import lohi
END='9999'
MARK={'ja':re.compile(r'（[^（）]*[–～][^（）]*）$'),'ko':re.compile(r' \([^()]*[–~～][^()]*\)$'),'en':re.compile(r' \([^()]*[–~～][^()]*\)$')}
TAG=re.compile(r'^[（(](臨|임)[）)]|（旧[^）]*）$| ?\((구|old|Old)[^)]*\)$| ?\(seasonal\)$')
FORM={'ja':'{}（{}–{}）','ko':'{} ({}–{})','en':'{} ({}–{})'}
def has_ends(ja):return bool(MARK['ja'].search(ja or ''))
def bare(l,t):return MARK[l].sub('',t or '')
def station(S,x,l,lo,hi):
    """[lo, hi) 동안 그 역의 이름들: (글, 시작, 끝) 차례. 기간 없는 행은 기간 있는 행이 덮지 않는 날의 이름이다"""
    rows=S.names.get(('node',x,l),());plain=[r for r in rows if (r[2] or '0001')<'0002' and (r[3] or END)>=END];dated=[r for r in rows if r not in plain]
    cut=sorted({lo,hi}|{d for r in dated for d in(r[2],r[3]) if d and lo<d<hi});out=[]
    for a,b in zip(cut,cut[1:]):
        t=next((r[0] for r in dated if (r[2] or '0001')<=a<(r[3] or END)),plain[0][0] if plain else None)
        if t is None:continue
        t=TAG.sub('',t)
        if out and out[-1][0]==t:out[-1]=(t,out[-1][1],b)
        else:out.append((t,a,b))
    return out
def heads(S,i,x,l,lo,hi):
    """괄호 앞의 글: (글, 시작, 끝) 차례"""
    now=bare(l,x[l]);step=(x.get('naming') or {}).get('step')
    ls=[y for y in dict.fromkeys(S.line_of[p[0]] for e in S.ed[i] for p in e['parts']) if any((r[3] or END)>=END and r[0].replace('本線','線').endswith(bare('ja',x['ja']).replace('本線','線')) for r in S.names.get(('line',y,'ja'),()))] if step in('2나','3') else []
    if not ls:return [(now,lo,hi)]
    rows=S.names.get(('line',ls[0],l),());full=next((r[0] for r in rows if (r[3] or END)>=END),now);old=[r for r in rows if (r[3] or END)<END]
    cut=sorted({lo,hi}|{d for r in old for d in(r[2],r[3]) if d and lo<d<hi})
    def at(d):
        t=next((r[0] for r in old if (r[2] or '0001')<=d<r[3]),full)
        return now if t==full or t.endswith(now) else t
    return [(at(a),a,b) for a,b in zip(cut,cut[1:])]
def spans(S,i,x):
    """판마다의 이름을 이은 것: ({언어: 글}, 시작 글, 끝 글, 시작 날, 끝 날) 차례. 이웃한 같은 이름은 하나로 합친다"""
    eds=sorted(x['editions'],key=lambda e:lohi(e.get('from'))[0] or '');got=[]
    for k,e in enumerate(eds):
        p=S.ed[i][k]['parts'];a,b=p[0][1],p[-1][2]
        lo,hi=max(lohi(e.get('from'))[1] or '0001','1950-01-01'),(lohi(e.get('to'))[0] or END) if e.get('to') not in(None,'ongoing') else END
        if lo>=hi:hi=(lohi(e.get('to'))[1] or END)
        if lo>=hi:lo=max(lohi(e.get('from'))[0] or '0001','1950-01-01')
        both={l:(heads(S,i,x,l,lo,hi),station(S,a,l,lo,hi),station(S,b,l,lo,hi)) for l in FORM}
        cut=sorted({lo,hi}|{d for v in both.values() for w in v for r in w for d in r[1:] if lo<d<hi})
        for c,d in zip(cut,cut[1:]):
            at=lambda w:next((t for t,f,z in w if f<=c<z),None);v={l:FORM[l].format(*map(at,both[l])) for l in FORM}
            f_=e.get('from') if c==lo else c;t_=e.get('to') if d==hi else d
            if got and got[-1][0]==v:got[-1]=(v,got[-1][1],t_,got[-1][3],d)
            else:got.append((v,f_,t_,c,d))
    return got
def names(S,i,x):
    """(지금 이름 {언어: 글}, [옛 이름 행]) — 정의의 판과 우리 역 이름에서 만든 것"""
    got=spans(S,i,x);return got[-1][0],[dict(v,**{'from':f,'to':t}) for v,f,t,_,_ in got[:-1]]
def old_ends(S,i,x):
    """지금 이름에 양 끝이 없는 계통의 옛 이름에 적은 양 끝: (행 번호, 언어, 적힌 글, 셈한 글). 그 이름을 쓰던 날에 걸치는 판마다 본다"""
    old=[(k,h) for k,h in enumerate(x.get('name_history') or []) if any(MARK[l].search(h.get(l) or '') for l in FORM)];out=[]
    for k,h in old:
        lo,hi=lohi(h.get('from'))[1] or '0001',(lohi(h.get('to'))[0] or END) if h.get('to') not in(None,'ongoing') else END
        if lo>=hi:lo=lohi(h.get('from'))[0] or '0001'
        out+=[(k,l,h.get(l),v[l]) for v,_,_,a,b in spans(S,i,x) if a<hi and lo<b for l in FORM if h.get(l)!=v[l]]
    return list(dict.fromkeys(out))
def differs(S,i,x):
    """정의와 셈이 다른 칸들"""
    if not has_ends(x['ja']):return [(f'name_history/{k}/{l}',a,b) for k,l,a,b in old_ends(S,i,x)]
    now,old=names(S,i,x);out=[(l,x[l],now[l]) for l in FORM if x[l]!=now[l]]
    have=[{k:h.get(k) for k in('ja','ko','en','from','to')} for h in x.get('name_history') or []]
    if have!=old:out.append(('name_history',have,old))
    return out
def main():
    from audit_services import Services
    from common import open_ro
    from lib import AS_OF
    R=os.path.dirname(os.path.dirname(os.path.abspath(__file__)));P=os.path.join(R,'data','overrides')
    J=lambda f:json.load(open(os.path.join(P,f),encoding='utf-8'));D=J('services.json')
    S=Services(open_ro(os.path.join(R,'build','master.sqlite')),open_ro(os.path.join(R,'build','names.sqlite')),D,J('line_mark.json')['rows'],J('moved.json'),AS_OF);n=0
    for x in D:
        for f,a,b in differs(S,x['id'],x):
            n+=1;print(x['id'],f,a,'→',b)
            if '--write' in sys.argv:
                if f.startswith('name_history/'):_,k,l=f.split('/');x['name_history'][int(k)][l]=b
                elif f!='name_history':x[f]=b
                elif b:x[f]=[dict(h,kana=x['kana']) for h in b]
                else:x.pop(f,None)
    if '--write' in sys.argv:open(os.path.join(P,'services.json'),'w',encoding='utf-8').write(json.dumps(D,ensure_ascii=False,indent=1)+'\n')
    print('다른 칸',n);return int(bool(n) and '--write' not in sys.argv)
if __name__=='__main__':sys.exit(main())
