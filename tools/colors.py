# -*- coding: utf-8 -*-
# 노선 기호·기호 꼴 칸의 규칙(팩 line_mark·service_mark)과, 색 사실·회사 색 파일의 낱말 규칙(docs/rules/line-colour.md) 하나.
# 기호는 보정 행(data/overrides/line_mark.json 행, services.json 계통 행과 그 marks 원소)의 칸 code·no_code·pictogram(글자 없는 기호의 emblem ID)·shape·wide와 근거 *_src를 본다. 이 행들에는 색을 적지 않는다(STRAY).
# 컴파일(tools/compile/c5_period.py)과 감사(tools/audit_db.py)가 같은 규칙을 쓴다
import json,re
FIELDS=('code','no_code','pictogram','shape','wide')
# 기호 행에 있으면 안 되는 칸. 색은 색 사실(color_facts.json)에서만 셈한다
STRAY=('color','color_src','color_unused','own_color','hex')
def stray(x):
    """기호 행에 다시 생긴 색 칸"""
    return [k for k in STRAY if k in x]
# 꼴 어휘(DESIGN §6.1 「노선 기호의 꼴」). 새 꼴(육각형 등)은 앱 그리기 코드가 먼저다. 여기에 없는 값은 받지 않는다
# fill은 기호 바탕(ring이면 테두리)의 색이 노선 색과 다를 때 그 색이다(南海 NK는 노선마다 색이 달라도 기호는 모두 짙은 회색). 적지 않으면 노선 색
SHAPE_KEYS=('frame','style','ring','ink','band','fill','aspect')
SHAPE_ENUM={'frame':('circle','square','rounded','none'),'style':('ring','fill','band')}
HEX6=re.compile(r'[0-9A-F]{6}')
CODE_MAX=4
# CSS 색 이름의 hex. 값이 여기 들면 말로만 적힌 색(「赤」「green」)을 옮긴 값일 수 있다(감사 K272)
NAMED=frozenset('''000000 000080 00008B 0000CD 0000FF 006400 008000 008080 008B8B 00BFFF 00CED1 00FA9A 00FF00 00FF7F 00FFFF 191970
1E90FF 20B2AA 228B22 2E8B57 2F4F4F 32CD32 3CB371 40E0D0 4169E1 4682B4 483D8B 48D1CC 4B0082 556B2F 5F9EA0 6495ED
663399 66CDAA 696969 6A5ACD 6B8E23 708090 778899 7B68EE 7CFC00 7FFF00 7FFFD4 800000 800080 808000 808080 87CEEB
87CEFA 8A2BE2 8B0000 8B008B 8B4513 8FBC8F 90EE90 9370DB 9400D3 98FB98 9932CC 9ACD32 A0522D A52A2A A9A9A9 ADD8E6
ADFF2F AFEEEE B0C4DE B0E0E6 B22222 B8860B BA55D3 BC8F8F BDB76B C0C0C0 C71585 CD5C5C CD853F D2691E D2B48C D3D3D3
D8BFD8 DA70D6 DAA520 DB7093 DC143C DCDCDC DDA0DD DEB887 E0FFFF E6E6FA E9967A EE82EE EEE8AA F08080 F0E68C F0F8FF
F0FFF0 F0FFFF F4A460 F5DEB3 F5F5DC F5F5F5 F5FFFA F8F8FF FA8072 FAEBD7 FAF0E6 FAFAD2 FDF5E6 FF0000 FF00FF FF1493 FF4500
FF6347 FF69B4 FF7F50 FF8C00 FFA07A FFA500 FFB6C1 FFC0CB FFD700 FFDAB9 FFDEAD FFE4B5 FFE4C4 FFE4E1 FFEBCD FFEFD5
FFF0F5 FFF5EE FFF8DC FFFACD FFFAF0 FFFAFA FFFF00 FFFFE0 FFFFF0 FFFFFF'''.split())
# 값마다 근거가 따로 달린 표. 여기서 온 값은 색 이름과 같아도 그 값이다
CITED_TABLES=('日本の鉄道ラインカラー一覧',)
# 색을 셈하는 코드(감사 K280e): 노선·역·계통·회사를 하나하나 가리키는 ID나 색 값이 있으면 안 된다. 예외는 사실 줄로 적는다
CODE=('color_rule.py','color_table.py','compile/c5_color.py')
_LITERAL=re.compile(r"""\b[lrnso]_[a-z0-9]\w*|\#[0-9a-f]{6}\b|(?<=['"])(?:[0-9a-f]{6}|\#[0-9a-f]{3})(?=['"])|\b0x(?:[0-9a-f]{2})?[0-9a-f]{6}\b""",re.I)
def literals(code):
    """코드 글에 적힌 ID와 색 값. 대소문자를 가리지 않는다"""
    return _LITERAL.findall(code)
def neutral(h):
    """검정·하양·회색인가: 세 성분의 차이가 24 이하"""
    v=[int(h[i:i+2],16) for i in (0,2,4)];return max(v)-min(v)<=24
def unpublished(src):
    """회사가 낸 자료도, 값마다 근거가 달린 표도 아닌가(위키백과·위키데이터의 값). 이런 값만 감사 K272가 근거의 힘을 본다"""
    return bool(re.search(r'wikidata|wikipedia|jawiki|위키백과|oldid',src)) and not any(t in src for t in CITED_TABLES)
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
    if f in ('wide','no_code'):return v is not None and v is not False and v!=0
    return not (v is None or v=='')
def check(x,kind):
    """행 x의 칸마다 (칸, 값, 근거, 문제). 문제가 None이면 받는 칸이다. kind는 'line' 또는 'service'"""
    out=[]
    for f in FIELDS:
        if not given(x,f):continue
        v=x[f];s=x.get(f+'_src');bad=None
        if not (isinstance(s,str) and s.strip()):bad='근거 없음'
        elif f=='code' and not (isinstance(v,str) and 0<len(v)<=CODE_MAX and v==v.strip()):bad=f'기호 글자(1~{CODE_MAX}자)'
        elif f=='no_code' and (v is not True or given(x,'code') or not (x.get('route') and x.get('from') and x.get('to'))):bad='no_code는 기호가 없는 구간 행의 true만'
        elif f=='pictogram' and not ((kind=='line' or all(given(x,k) for k in ('route','from','to'))) and isinstance(v,str) and v==v.strip() and not given(x,'code') and not given(x,'no_code') and not given(x,'shape')):bad='pictogram은 code·no_code·shape가 없는 노선 행이나 계통의 구간 행의 emblems.json textless ID'
        elif f=='shape' and not shape_ok(v):bad='꼴 어휘 밖'
        elif f=='wide' and (kind!='service' or v not in (True,1)):bad='wide는 계통의 true(1)만'
        out.append((f,v,s.strip() if isinstance(s,str) else s,bad))
    return out
def badge_bad(x,kind):
    """badge 칸(역 찾기 줄에 다는 구간 행)의 문제. 없으면 None. 노선의 구간 행만 받고, 기호가 없으면(노선 색 칩을 닮) 안내 구간이라는 근거 badge_src가 있어야 한다"""
    v=x.get('badge')
    if v is None or v is False:return None
    if v is not True:return 'badge는 true만'
    if kind!='line' or not (x.get('route') and x.get('from') and x.get('to')):return 'badge는 노선의 구간 행만'
    return None if given(x,'code') or str(x.get('badge_src') or '').strip() else '기호 없는 안내 구간에 badge_src 없음'
# ---- 색 사실(data/overrides/color_facts.json)과 회사 색(company_colors.json)의 칸. 뜻과 규칙은 docs/rules/line-colour.md, 셈은 tools/color_rule.py(규칙)와 tools/color_table.py(결과 표)
from lib import lohi as _lohi
WHO=('operator','list','article','picture')        # 말한 이: 회사 자료, 노선 색 목록, 문서의 색 칸, 사진(계통판)
ABOUT=('stretch','stretch_name','line_name','line','service','shared','uncoloured','not_found','pinned')
CONFIDENCE=('high','medium','low')
_FACT=('line','route','from','to','service','name','about','who','color','valid_from','from_basis','valid_to','doc_date','doc_basis','map_colors_others','inside_map','past_map_edge','confidence','note','src','read_on','why','decided_on')
_NAME=('name','line','route','from','to','valid_from','valid_to','name_from','basis','use','states_name','why','src')
_COMPANY=('operator','color','valid_from','valid_to','basis','mark_colors','own_file','in_use','note','confidence','src','read_on')
_DAY=re.compile(r'\d{4}(-\d\d(-\d\d)?)?')
_HASH=re.compile(r'#[0-9A-F]{6}')
def _edtf(v):
    try:return v is None or bool(_lohi(v))
    except (ValueError,TypeError,AttributeError):return False
def _filled(x,k):return isinstance(x.get(k),str) and bool(x[k].strip())
# 노선 색 목록 판에서 열차 종별 안내색 표가 차지한 줄(글머리에 「種別」이 있는 표). 종별의 색은 노선의 색이 아니다
#   (1.3.0: 西鉄 天神大牟田線에 「列車種別案内色」 표 Nライナー의 색이 들어가 있었다). 새 판을 읽으면 그 판의 범위를 더한다
TYPE_TABLES={'111206322':((1248,1279),(1450,1454),(1527,1560),(1639,1721),(1764,1804),(1825,1850),(1916,1940),(2004,2023),(2096,2131),(2147,2171),(2371,2395),(2469,2484),(2513,2535),(2552,2573),(2575,2608),(2643,2673),(2675,2696),(2769,2780),(2793,2812),(2898,2920),(3076,3092),(3573,3588),(3740,3752))}
_LISTED=re.compile(r'日本の鉄道ラインカラー一覧 oldid (\d+)\D.*?\bline (\d+)')
def from_type_table(src):
    """근거로 적은 목록의 줄이 열차 종별 안내색 표 안인지"""
    return any(a<=int(n)<=b for v,n in _LISTED.findall(str(src or '')) for a,b in TYPE_TABLES.get(v,()))
def fact_bad(x):
    """색 사실 한 줄의 문제들"""
    a=x.get('about');o=[]
    if a not in ABOUT:return [f'about {a}']
    if set(x)-set(_FACT):o.append(f'모르는 칸 {sorted(set(x)-set(_FACT))}')
    if a not in('not_found','pinned') and x.get('who') not in WHO:o.append(f"who {x.get('who')}")
    if a not in('not_found','pinned') and x.get('confidence') not in CONFIDENCE:o.append(f"confidence {x.get('confidence')}")
    if not _filled(x,'src'):o.append('src 없음')
    if from_type_table(x.get('src')):o.append('열차 종별 안내색 표의 줄을 노선 색의 근거로 씀')
    if not _DAY.fullmatch(str(x.get('read_on') or '')):o.append('read_on 없음')
    if a in('not_found','uncoloured'):
        if a=='not_found' and x.get('color'):o.append('색을 못 찾았다는 줄에 색이 있음')
    elif not _HASH.fullmatch(str(x.get('color') or '')):o.append(f"색 꼴(#RRGGBB 대문자) {x.get('color')}")
    if a!='service' and not x.get('line') or a in('service','stretch_name') and not (x.get('service') or x.get('name')):o.append('무엇의 색인지(line·service·name) 없음')
    if a=='stretch' and not (x.get('route') and x.get('from') and x.get('to')) or bool(x.get('from'))!=bool(x.get('to')) or x.get('from') and not x.get('route'):o.append('구간 칸(route·from·to)이 모자람')
    if a=='line' and x.get('route'):o.append('노선 전체의 색에 구간이 있음(about은 stretch)')
    if a=='stretch_name' and not _filled(x,'name'):o.append('구간 이름의 색에 name이 없음')
    if a=='uncoloured' and not isinstance(x.get('map_colors_others'),bool):o.append('색을 주지 않은 지도가 다른 노선에는 주는지(map_colors_others) 없음')
    if a=='pinned' and not (_filled(x,'why') and _DAY.fullmatch(str(x.get('decided_on') or ''))):o.append('지정한 색에 까닭(why)이나 정한 날(decided_on)이 없음')
    if not _edtf(x.get('valid_from')) or not _edtf(x.get('valid_to')):o.append('날짜 꼴(EDTF)')
    if x.get('valid_from') and not _filled(x,'from_basis'):o.append('색의 시작일로 본 까닭(from_basis) 없음(기호나 계통이 생긴 날은 색의 시작이 아님)')
    if x.get('doc_date') and (not _DAY.fullmatch(str(x['doc_date'])) or x.get('doc_basis') not in('dated','archive','live')):o.append('문서 날짜(doc_date·doc_basis)')
    return o
def name_bad(x):
    """구간의 공식 이름 한 줄의 문제들"""
    o=[f'{k} 없음' for k in('name','line','route','from','to','basis','src') if not _filled(x,k)]
    if set(x)-set(_NAME):o.append(f'모르는 칸 {sorted(set(x)-set(_NAME))}')
    if not all(_edtf(x.get(k)) for k in('valid_from','valid_to','name_from')):o.append('날짜 꼴(EDTF)')
    if x.get('use') not in(None,False) or x.get('states_name') not in(None,False):o.append('use·states_name은 false만')
    return o
def company_bad(x):
    """회사 색 한 줄의 문제들. 회사 색은 회사가 글로 밝힌 1개의 색(text)이거나, 회사가 낸 제 표식에 검정·하양·회색을 뺀 색이 정확히 1개(mark)일 때뿐이다"""
    o=[f'{k} 없음' for k in('operator','color','basis','confidence','src','read_on') if not _filled(x,k)]
    if set(x)-set(_COMPANY):o.append(f'모르는 칸 {sorted(set(x)-set(_COMPANY))}')
    if not _HASH.fullmatch(str(x.get('color') or '')):o.append('색 꼴(#RRGGBB 대문자)')
    if x.get('basis') not in('text','mark'):o.append(f"basis {x.get('basis')}")
    if x.get('basis')=='mark' and (x.get('mark_colors')!=1 or x.get('own_file') is not True):o.append('표식의 색이 1개가 아니거나 회사가 낸 파일이 아님')
    if x.get('in_use') not in(None,'unknown','not_shown'):o.append(f"in_use {x.get('in_use')}")
    if not _edtf(x.get('valid_from')) or not _edtf(x.get('valid_to')):o.append('날짜 꼴(EDTF)')
    return o
def color_problems(facts,company):
    """두 파일 전체의 문제: (어느 줄, 문제)"""
    key=lambda x:tuple(str(x.get(k)) for k in('line','service','name','route','from','to','about','color','valid_from') if x.get(k))
    o=[(key(x),b) for x in facts['rows'] for b in fact_bad(x)]+[(key(x),b) for x in facts['names'] for b in name_bad(x)]+[((x.get('operator'),x.get('color')),b) for x in company['rows'] for b in company_bad(x)]
    # 빈 표는 오류다: 모든 노선이 회색이나 회사 색이 되어도 결과끼리는 맞는다
    o+=[(('color_facts.json' if d is facts else 'company_colors.json',),k+'가 비어 있음') for d,k in ((facts,'rows'),(facts,'names'),(company,'rows'),(company,'not_found')) if not d.get(k)]
    o+=[((x.get('operator'),),'찾지 못한 회사 줄에는 operator·why·read_on') for x in company['not_found'] if not (_filled(x,'operator') and _filled(x,'why') and _DAY.fullmatch(str(x.get('read_on') or '')))]
    known={(x.get('line'),x.get('name')) for x in facts['names']}
    o+=[(key(x),'names에 없는 구간 이름') for x in facts['rows'] if x.get('about')=='stretch_name' and (x.get('line'),x.get('name')) not in known]
    seen=set()
    for x in facts['rows']:
        k=json.dumps(x,ensure_ascii=False,sort_keys=True)
        if k in seen:o.append((key(x),'같은 줄이 두 번'))
        seen.add(k)
    have={x.get('operator') for x in company['rows']}
    o+=[((x.get('operator'),),'회사 색이 있는데 찾지 못했다는 줄도 있음') for x in company['not_found'] if x.get('operator') in have]
    return o
