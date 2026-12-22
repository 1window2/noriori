# -*- coding: utf-8 -*-
# 식별 색·노선 기호·기호 꼴 칸의 규칙 하나 (팩 line_color·service_color, docs/research/v1.1.0-route-display-design.md §5.4·§7.1).
# 보정 행(data/overrides/line_color.json 행, services.json 계통 행과 그 marks 원소)의 칸 color·code·shape·wide와 근거 *_src를 본다.
# 컴파일(tools/compile/c5_period.py), 감사(tools/audit_db.py), 수집 결과 미리 보기(tools/dev/line_colors.py --check)가 같은 규칙을 쓴다
import json,re
FIELDS=('color','code','shape','wide')
# 꼴 어휘(설계 §5.4). 새 꼴(육각형 등)은 앱 그리기 코드가 먼저다(설계 §15-2). 여기에 없는 값은 받지 않는다
# fill은 기호 바탕(ring이면 테두리)의 색이 노선 색과 다를 때 그 색이다(南海 NK는 노선마다 색이 달라도 기호는 모두 짙은 회색). 적지 않으면 노선 색
SHAPE_KEYS=('frame','style','ring','ink','band','fill','aspect')
SHAPE_ENUM={'frame':('circle','square','rounded','none'),'style':('ring','fill','band')}
HEX6=re.compile(r'[0-9A-F]{6}')
_IN_HEX=re.compile(r'#?[0-9A-Fa-f]{6}')
CODE_MAX=4
def shape_clean(s):
    """값이 null인 꼴 열쇠는 적지 않은 것과 같다"""
    return {k:v for k,v in s.items() if v is not None} if isinstance(s,dict) else s
def shape_ok(s):
    """꼴 어휘 안의 값인가"""
    s=shape_clean(s)
    if not isinstance(s,dict) or not s or set(s)-set(SHAPE_KEYS):return False
    for k,v in SHAPE_ENUM.items():
        if k in s and s[k] not in v:return False
    num=lambda v:isinstance(v,(int,float)) and not isinstance(v,bool)
    if 'ring' in s and not (num(s['ring']) and 0<s['ring']<0.5):return False
    if 'aspect' in s and not (num(s['aspect']) and 0.2<=s['aspect']<=5):return False
    if 'ink' in s and not (s['ink']=='line' or HEX6.fullmatch(str(s['ink']).upper())):return False
    for k in ('band','fill'):
        if k in s and not HEX6.fullmatch(str(s[k]).upper()):return False
    return True
def shape_text(s):
    """DB의 shape 열 글(열쇠 차례·공백 고정 JSON)"""
    return json.dumps(shape_clean(s),ensure_ascii=False,sort_keys=True,separators=(',',':'))
def given(x,f):
    """칸에 값이 있는가. 빈 값과 wide=false·0(대부분의 계통)은 칸이 없는 것과 같다"""
    v=x.get(f)
    if f=='wide':return v is not None and v is not False and v!=0
    return not (v is None or v=='')
def check(x,kind):
    """행 x의 칸마다 (칸, 값, 근거, 문제). 문제가 None이면 받는 칸이다. kind는 'line' 또는 'service'"""
    out=[]
    for f in FIELDS:
        if not given(x,f):continue
        v=x[f];s=x.get(f+'_src');bad=None
        if not (isinstance(s,str) and s.strip()):bad='근거 없음'
        elif f=='color' and not (isinstance(v,str) and _IN_HEX.fullmatch(v)):bad='색 꼴(#RRGGBB)'
        elif f=='code' and not (isinstance(v,str) and 0<len(v)<=CODE_MAX and v==v.strip()):bad=f'기호 글자(1~{CODE_MAX}자)'
        elif f=='shape' and not shape_ok(v):bad='꼴 어휘 밖'
        elif f=='wide' and (kind!='service' or v not in (True,1)):bad='wide는 계통의 true(1)만'
        out.append((f,v,s.strip() if isinstance(s,str) else s,bad))
    return out
def badge_bad(x,kind):
    """badge 칸(역 찾기 줄에 다는 구간 행)의 문제. 없으면 None. 노선의 구간 행이고 색이나 기호가 있을 때만 받는다"""
    v=x.get('badge')
    if v is None or v is False:return None
    if v is not True:return 'badge는 true만'
    if kind!='line' or not (x.get('route') and x.get('from') and x.get('to')):return 'badge는 노선의 구간 행만'
    return None if given(x,'color') or given(x,'code') else 'badge 행에 색도 기호도 없음'
def hex_of(v):
    """보정 행의 색 → DB의 hex(대문자 RRGGBB)"""
    return v.lstrip('#').upper()
