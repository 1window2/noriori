# -*- coding: utf-8 -*-
# 건수 기준선 (tools/dev/audit_warn_baseline.json). 감사·대조 도구가 「지금은 받아들인 건수」를 갈래마다 적어 두고, 어느 항목이든 그보다 늘면
# 엄격 빌드(NORIORI_AUDIT_STRICT=1)가 멈춘다. 줄어도 멈춘다: 헐거운 기준선은 줄어든 만큼의 새 오류를 말없이 받아들인다. 고쳐서 줄었으면
#   같은 커밋에서 기준선도 조인다(엄격이 아닌 빌드는 알리기만 한다).
#   갈래: audit_db(경고 항목), audit_ext(경고·보고 항목: 로컬 원자료가 있을 때만 돈다), geometry(선형 감사의 한도 바로 밑 틈, 행마다), verify(독립 대조의 어긋남 수)
#   늘거나 준 것이 맞는 변화면 까닭을 확인한 뒤 NORIORI_AUDIT_REBASE=1로 그 도구를 돌려 그 갈래만 다시 적는다. 다른 갈래는 그대로 둔다.
#   파일은 항목마다 한 줄(열쇠 → [건수, 제목])이라 바뀐 항목이 diff로 보인다. 제목은 읽는 사람용이고 대조는 열쇠와 건수로만 한다
# (9회차 B2-19·결정 3-10: audit_db 경고 / 10회차 R4A-02: audit_ext 보고 단계 / RA3N-A04: verify)
import json,os
PATH=os.path.join(os.path.dirname(os.path.abspath(__file__)),'dev','audit_warn_baseline.json')
HEAD='건수 기준선. 항목이 이 수보다 늘면 엄격 빌드가 멈춘다(tools/baseline.py). 다시 적기: NORIORI_AUDIT_REBASE=1로 그 도구(audit_db.py·audit_ext.py·check_geometry.py·verify.py)를 돌린다'
SECTIONS=('audit_db','audit_db_rows','audit_ext','geometry','geometry_rows','verify')
# 건수뿐 아니라 행까지 견주는 항목. 하나를 풀고 다른 하나가 새로 생기면 건수로는 보이지 않는다. 행 열쇠는 「ID 종류」이고 K265d는 글의 지문을 붙인다. 갈래 「…_rows」에 한 줄씩 적는다
ROWS=('K265d','K278')
def load():
    return json.load(open(PATH,encoding='utf-8')) if os.path.exists(PATH) else {}
def _write(d):
    out=['{',json.dumps('설명',ensure_ascii=False)+': '+json.dumps(HEAD,ensure_ascii=False)+',']
    secs=[s for s in SECTIONS if s in d]
    for i,s in enumerate(secs):
        out.append(json.dumps(s)+': {')
        rows=sorted(d[s].items())
        out+=[json.dumps(k,ensure_ascii=False)+': '+json.dumps(v,ensure_ascii=False)+(',' if j<len(rows)-1 else '') for j,(k,v) in enumerate(rows)]
        out.append('}'+(',' if i<len(secs)-1 else ''))
    out.append('}')
    with open(PATH+'.tmp','w',encoding='utf-8') as o:o.write('\n'.join(out)+'\n')
    os.replace(PATH+'.tmp',PATH)
def check(section,now,strict,label=None,skipped=(),rows=None):
    """now: {열쇠: (건수, 제목)}. 기준선과 어긋난 항목을 돌려준다(없으면 빈 사전). 늘어난 항목은 언제나, 줄어든 항목은 strict일 때만 든다. NORIORI_AUDIT_REBASE=1이면 이 갈래를 지금 값으로 다시 적는다.
    건수 0인 항목은 적지 않는다(없는 항목 = 0). skipped는 로컬 자료가 없어 이번에 재지 못한 열쇠다: 견주지 않고, 다시 적을 때 앞 값을 그대로 둔다.
    rows는 {열쇠: {행 열쇠: 글}}: 기준선에 없던 행이 있으면 건수가 늘지 않아도 늘어난 항목이다. 엄격 빌드에서 멈추는 일은 부른 쪽이 한다"""
    assert section in SECTIONS,section
    label=label or section
    now={k:(int(n),t) for k,(n,t) in now.items() if n and k not in skipped}
    d=load()
    if os.environ.get('NORIORI_AUDIT_REBASE')=='1':
        d[section]=dict({k:v for k,v in d.get(section,{}).items() if k in skipped},**{k:[n,t] for k,(n,t) in now.items()})
        if rows is not None:d[section+'_rows']={f'{k} {r}':x for k,v in rows.items() for r,x in v.items()}
        _write(d)
        print(f'{label} 기준선을 다시 적음',len(now),'항목',sum(n for n,_ in now.values()),'건')
        return {}
    if section not in d:raise SystemExit(f'기준선 파일에 {section} 갈래가 없습니다({os.path.relpath(PATH)}). NORIORI_AUDIT_REBASE=1로 한 번 적으세요')
    b0={k:v[0] for k,v in d[section].items() if k not in skipped}
    up={k+' '+t:(b0.get(k,0),n) for k,(n,t) in now.items() if n>b0.get(k,0)}
    dn={k+' '+d[section][k][1]:(n0,now.get(k,(0,))[0]) for k,n0 in b0.items() if now.get(k,(0,))[0]<n0}
    b1=d.get(section+'_rows',{})
    for k,v in (rows or {}).items():
        new=sorted(r for r in v if f'{k} {r}' not in b1);gone=sorted(r for r in b1 if r.startswith(k+' ') and r[len(k)+1:] not in v)
        if new:up[f'{k} 기준선에 없던 행']=(len(new),new[:20])
        if gone:dn[f'{k} 풀린 행']=(len(gone),gone[:20])
    if dn:print(('[실패] ' if strict else '')+f'{label} 기준선보다 줄어든 항목',len(dn),json.dumps(dn,ensure_ascii=False)[:600],'NORIORI_AUDIT_REBASE=1로 기준선을 지금 값으로 조일 것')
    if up:print(('[실패] ' if strict else '')+f'{label} 건수가 기준선보다 늘어난 항목',len(up),json.dumps(up,ensure_ascii=False)[:1200])
    return {**up,**(dn if strict else {})}
