# -*- coding: utf-8 -*-
# master.sqlite·names.sqlite와 앱 팩의 표 선언 하나 (DESIGN §14).
# 여기서 나오는 것: create table 문과 기간 4열·날짜 2열(compile.py t()), 참조 검사(check_refs), 팩 허용 목록과 복사하는 열(gen_tiles.py),
# 팩 계약 표(pack_contract)·pack_meta의 스키마 판, Dart 생성 파일(pack_contract.g.dart), DESIGN §14.1·§14.2 표 목록 검사.
# 표·열을 더하거나 바꾸면 여기부터 고친다. 선언에 없는 표·열을 쓰면 컴파일이 멈춘다.
#   python3 -I tools/schema.py --check   생성 파일·문서가 선언과 같은지 본다(다르면 실패)
#   python3 -I tools/schema.py --write   생성 파일을 다시 쓴다
import os,re,sys,collections
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# 팩 스키마 판. 매니페스트·pack_meta·Dart 상수가 모두 이 값이다. 표·열이나 앱이 기대는 타일 층이 바뀌면 올린다(13: 환승역의 노선별 역 점 linestop)
PACK_SCHEMA=13
# 이 판의 팩을 읽을 수 있는 가장 낮은 앱 빌드 번호(pubspec의 + 뒤). 팩 스키마 판을 올리면 그 판을 읽는 첫 앱 빌드로 올린다
MIN_APP_BUILD=19
DART=os.path.join(ROOT,'packages','noriori_store','lib','src','pack','pack_contract.g.dart')
_TYPE={'T':'TEXT','I':'INTEGER','R':'REAL','D':'TEXT'}
Col=collections.namedtuple('Col','name type notnull pk ref read derived oneof',defaults=((),))
class Table:
    def __init__(self,name,db,cols,pack=False,period=False,base=None,pk=None,index=(),fts=None,unread=()):
        self.name=name;self.db=db;self.pack=pack;self.period=period;self.base=base;self.index=tuple(index);self.fts=fts
        self.cols=[];self.given=[];self.dates=[]
        for c in cols.split():
            m=re.fullmatch(r'(\w+):([TIRD])([*!-]*)(?:=(\w+(?:\|\w+)+))?(?:>(@?\w+))?',c)
            if not m:raise SystemExit(f'schema: 열 선언을 읽을 수 없습니다 {name} {c}')
            n,ty,fl,oneof,ref=m.groups();rd='-' not in fl
            self.given.append(n);self.cols.append(Col(n,_TYPE[ty],'!' in fl or '*' in fl,'*' in fl,ref,rd,None,tuple(oneof.split('|')) if oneof else ()))
            # 기간 표의 원문 2열 뒤에는 4열, 하루짜리 날짜 열(D) 뒤에는 2열이 선다. 값은 t()가 lib.per4·lohi로 채운다
            if period and n in ('valid_from','valid_to'):
                self.cols+=[Col(n+x,'TEXT',True,False,None,True,n) for x in ('_lo','_hi')]
            elif ty=='D':
                self.dates.append(n);self.cols+=[Col(n+x,'TEXT','!' in fl,False,None,True,n) for x in ('_lo','_hi')]
        # 따라 서는 열(4열·2열)만 읽지 않을 때는 unread에 그 이름을 적는다
        for u in unread:
            if u not in [c.name for c in self.cols]:raise SystemExit(f'schema: unread의 열이 선언에 없습니다 {name} {u}')
        self.cols=[c._replace(read=False) if c.name in unread else c for c in self.cols]
        if period and not {'valid_from','valid_to'}<=set(self.given):raise SystemExit(f'schema: 기간 표에 valid_from·valid_to가 없습니다 {name}')
        self.pk=tuple(pk) if pk else tuple(c.name for c in self.cols if c.pk)
        self.names=[c.name for c in self.cols]
        for k in self.pk+tuple(x for ix in self.index for x in ix.split(',')):
            if k not in self.names:raise SystemExit(f'schema: 키·색인의 열이 선언에 없습니다 {name} {k}')
    def pack_cols(self):
        """팩에 복사하는 열. master 팩은 앱이 읽는 열만 넣는다. 키·색인 열은 읽지 않아도 남긴다. names.sqlite는 통째로 가므로 모든 열이다"""
        keep=set(self.pk)|{x for ix in self.index for x in ix.split(',')}
        return [c for c in self.cols if c.read or c.name in keep or self.db=='names']
    def ddl(self,strict=True,pack=False):
        """create table 문. strict가 아니면 NOT NULL·기본 키를 걸지 않는다(생성 도중의 컴파일). pack이면 팩에 복사하는 열만"""
        if self.fts:return f'CREATE VIRTUAL TABLE {self.name} USING {self.fts}'
        cols=self.pack_cols() if pack else self.cols;one=len(self.pk)==1 and strict
        d=[f'{c.name} {c.type}'+(' NOT NULL' if strict and c.notnull and not (one and c.name==self.pk[0] and c.type=='INTEGER') else '')+(' PRIMARY KEY' if one and c.name==self.pk[0] else '')+(f" DEFAULT '{c.oneof[0]}' CHECK ({c.name} IN ("+', '.join(f"'{v}'" for v in c.oneof)+'))' if strict and c.oneof else '') for c in cols]
        if strict and len(self.pk)>1:d.append(f'PRIMARY KEY ({", ".join(self.pk)})')
        return f'CREATE TABLE {self.name} ({", ".join(d)})'
    def index_ddl(self):
        # sqlite는 기본 키의 NULL끼리를 서로 다르다고 보아 같은 행을 두 번 받는다. 비울 수 있는 열이 든 여러 열 키에는 NULL을 빈 글자로 본 유일 색인을 함께 만든다
        null={c.name for c in self.cols if not c.notnull}
        only=[f'CREATE UNIQUE INDEX ux_{self.name} ON {self.name}('+', '.join(f"COALESCE({k}, '')" if k in null else k for k in self.pk)+')'] if len(self.pk)>1 and null&set(self.pk) else []
        return only+['CREATE INDEX ix_'+re.sub(r'\W+','_',f'{self.name}({ix})')+f' ON {self.name}({ix})' for ix in self.index]
TABLES=collections.OrderedDict()
def T(name,db,cols,**kw):
    if (db,name) in TABLES:raise SystemExit(f'schema: 표를 두 번 선언했습니다 {db}.{name}')
    TABLES[(db,name)]=Table(name,db,cols,**kw)
def table(db,name):
    t=TABLES.get((db,name))
    if t is None:raise SystemExit(f'schema: 선언에 없는 표입니다 {db}.{name} (tools/schema.py에 먼저 선언합니다)')
    return t
def tables(db,pack=None):
    return [t for t in TABLES.values() if t.db==db and (pack is None or t.pack==pack)]

# ---- 열 선언: 이름:타입[표시][>가리키는 표]
#   타입 T 글자, I 정수, R 실수, D 하루짜리 날짜(EDTF 원문. 뒤에 _lo·_hi 2열이 따라 선다. 모르면 셋 다 NULL)
#   표시 * 기본 키, ! NOT NULL, - 앱이 읽지 않는 열(master 팩에서 뺀다)
#   =값|값 = 이 가운데 하나만 받는 글자 열(첫 값이 기본값). DEFAULT와 CHECK로 건다
#   >표 = 이 열의 값은 그 표의 기본 키다(sqlite 제약이 아니라 컴파일 끝의 check_refs가 본다). >@entity_type = 가리키는 표를 그 행의 entity_type 열이 정한다
# period=True: 기간 표. valid_from·valid_to(EDTF 원문) 뒤에 valid_from_lo·_hi, valid_to_lo·_hi가 선다(NOT NULL, lib.per4).
#   원문의 열린 끝은 ongoing, 모르는 시작은 NULL이다. 이름 DB의 name·name_route만 원문 NULL/NULL이 「지금 이름」이고, base에 적은 열이 같은 행들 안에서 4열을 정한다(§2.2)
# pack=True: 앱 팩에 넣는 표. index: 색인(열 목록)
# -- master.sqlite
T('operator','master','id:T* category:T!',pack=True)
T('line','master','id:T* type:T! rule_class:T',pack=True)
T('station_group','master','id:T* n:I!',pack=True,index=['n'])
# site: 지도 자리 번호. 역 묶음의 점에서 30 m 넘게 떨어져 그려지는 폐역만 있고, 비면 묶음 번호(station_group.n)가 그 역의 자리다. 두 번호는 겹치지 않는다
T('node','master','id:T* kind:T! group_id:T!>station_group pref:T! export_name:T site:I',pack=True,index=['group_id'])
T('hub','master','id:T* source:T! verified:I!')
T('hub_member','master','hub_id:T!>hub node_id:T!>node',pk=('hub_id','node_id'))
T('junction','master','line_id:T!>line other_line_id:T!>line other_route_id:T>route node_id:T!>node edge_id:T>edge side:T is_continue:I! valid_from:T! valid_to:T! source:T! verified:I!',period=True)
T('node_position','master','node_id:T*>node lat:R lon:R quality:T! checked:T! source:T!',pack=True)
T('platform','master','node_id:T*>node lat:R! lon:R! source:T!')
T('platform_line','master','node_id:T!>node line_id:T!>line lat:R! lon:R! source:T!',pk=('node_id','line_id'))
T('station_hub','master','id:T* lat:R! lon:R! kind:T! clusters:I!')
T('station_platform','master','hub_id:T!>station_hub cluster_id:T! node_id:T!>node line_id:T>line lat:R! lon:R!',pack=True)
T('route_temp_window','master','route_id:T!>route valid_from:T! valid_to:T!',pack=True,period=True,index=['route_id'])
T('route','master','id:T* line_id:T!>line role:T! from_node:T!>node to_node:T!>node via_nodes:T! closed:I! closed_from:D map_coverage:T!',pack=True,index=['line_id'])
T('route_edge','master','route_id:T!>route seq:I! edge_id:T!>edge',pack=True,pk=('route_id','seq'),index=['edge_id'])
T('route_stop','master','route_id:T!>route seq:I! node_id:T!>node km_cum:R! is_stop:I! is_end_point:I! valid_from:T! valid_to:T! km_estimated:I!',pack=True,period=True,index=['route_id,seq','node_id'])
T('route_stop_select','master','route_id:T!>route seq:I! node_id:T!>node valid_from:T! valid_to:T! style:T!',pack=True,period=True)
_LINK='route_id:T!>route seq:I! other_line_id:T!>line other_route_id:T>route kind:T! side:T at_edge:I! other_node:T>node next_stop_node:T>node terminal_node:T>node flow:T flow_source:T valid_from:T! valid_to:T!'
T('route_link','master',_LINK,pack=True,period=True,index=['route_id,seq','other_line_id'])
T('route_link_reverse','master','route_id:T!>route seq:I! other_line_id:T!>line next_stop_node:T>node valid_from:T! valid_to:T!',pack=True,period=True,index=['route_id'])
T('route_parallel','master','route_id:T!>route other_line_id:T!>line other_route_id:T!>route from_seq:I! to_seq:I! stop_seqs:T! in_next_stop:T>node in_terminal:T>node out_next_stop:T>node out_terminal:T>node valid_from:T valid_to:T! same_licence:I!',pack=True,period=True,index=['route_id'])
T('line_dup','master','line_id:T!>line node_id:T!>node valid_from:T! valid_to:T!',pack=True,period=True)
T('edge_link','master','edge_id:T!>edge successor_edge_id:T!>edge kind:T!',pk=('edge_id','successor_edge_id'))
T('edge','master','id:T* n:I! from_node:T!>node to_node:T!>node seed_line:T!>line route_only:T>route geometry_quality:T! geometry_source:T',pack=True,index=['n'])
T('edge_life','master','edge_id:T!>edge valid_from:T! valid_to:T! status:T! last_service:D legal_abolition:D close_reason:T',pack=True,period=True,index=['edge_id'])
T('season_off','master','line_id:T!>line route_id:T>route edge_id:T!>edge valid_from:T! valid_to:T!',pack=True,period=True)
T('season_rule','master','line_id:T!>line route_id:T>route from_month:I! to_month:I! source:T!',pack=True)
T('edge_km','master','edge_id:T*>edge km:R! m:I!',pack=True)
T('edge_km_era','master','edge_id:T!>edge line_id:T!>line km:R! m:I!',pack=True,pk=('edge_id','line_id'))
T('edge_attr','master','edge_id:T!>edge line_id:T!>line operator_id:T!>operator lineage_id:T! carryover_group:T! denominator_class:T! valid_from:T! valid_to:T!',pack=True,period=True,index=['edge_id','line_id'])
T('bus_section','master','line_id:T!>line pattern:T! seq:I! stop_ja:T! valid_from:T! valid_to:T!',pack=True,period=True,pk=('line_id','pattern','seq'))
T('route_link_carryover','master',_LINK,pack=True,period=True,index=['route_id'])
T('route_stop_gap','master','route_id:T!>route seq:I! node_id:T!>node valid_from:T! valid_to:T!',pack=True,period=True)
T('route_stop_carryover','master','route_id:T!>route seq:I! node_id:T!>node valid_from:T! valid_to:T!',pack=True,period=True)
T('edge_one_way','master','route_id:T!>route edge_id:T!>edge from_node:T!>node to_node:T!>node valid_from:T! valid_to:T!',pack=True,period=True)
T('stop_direction','master','route_id:T!>route node_id:T!>node direction:T! label:T! use:T valid_from:T! valid_to:T!',pack=True,period=True)
T('service','master','id:T* closed:I! valid_from:T valid_to:T!',pack=True,period=True)
T('service_edition','master','service_id:T!>service edition:I! valid_from:T valid_to:T! all_stops:I! direction:T!=both|forward',pack=True,period=True,pk=('service_id','edition'))
T('service_part','master','service_id:T!>service edition:I! seq:I! route_id:T!>route from_node:T!>node to_node:T!>node',pack=True,pk=('service_id','edition','seq'))
T('service_stop','master','service_id:T!>service edition:I! seq:I! node_id:T!>node',pack=True,pk=('service_id','edition','seq'))
T('archive_stop','master','id:T* line_id:T>line route_id:T>route after_id:T before_id:T valid_from:T valid_to:T! km:R source:T! legal_abolition:D archive_line_id:T>archive_line seq:I! node_id:T>node',pack=True,period=True,index=['line_id','route_id','node_id'])
T('archive_node_link','master','archive_id:T!>archive_stop node_id:T!>node route_id:T!>route valid_from:T! valid_to:T!',pack=True,period=True,index=['node_id','route_id'])
T('archive_line','master','id:T* line_id:T>line at_node:T>node valid_from:T valid_to:T! source:T! legal_abolition:D',pack=True,period=True,index=['at_node'])
T('archive_branch','master','archive_line_id:T!>archive_line route_id:T!>route',pack=True,pk=('archive_line_id','route_id'))
T('denominator','master','scope:T! basis:T! carryover:T! km:R! unit_count:I',pk=('scope','basis','carryover'))
T('denominator_unit','master','n:I* unit_key:T! carryover:T! edge_id:T!>edge km:R! m:I! class:T! valid_from:T! valid_to:T! certainty:T!',pack=True,period=True,index=['carryover,unit_key'])
T('closed_section','master','line_id:T!>line from_node:T!>node to_node:T!>node km:R! abolished:D! last_service:D map_visible:I!',pack=True)
T('map_marker','master','id:I* anchor_node:T!>node bearing:R! line_id:T!>line to_node:T!>node km:R! abolished:D! edges:T!',pack=True)
# 노선 종류(line.type)와 다른 속도로 달리는 칸(노면전차 노선의 鉄道 구간). 길찾기의 어림 시간만 읽는다
T('edge_type','master','edge_id:T*>edge type:T!',pack=True)
T('edge_pref','master','edge_id:T!>edge pref:T! km:R! approx:I!',pack=True,pk=('edge_id','pref'))
T('edge_shape','master','edge_id:T*>edge polyline:T!')
T('coverage','master','line_id:T*>line grade:T! routes:T!')
T('node_move','master','old_node:T!>node new_node:T!>node moved_on:D!',pack=True,pk=('old_node','new_node'))
# 정기권·특별한 표만 인정하는 걷는 쌍 (DESIGN §6.1 「환승의 세 갈래」의 도보환승). 한 번에 기록만 읽는다. route_link·hub_pair에는 넣지 않는다
T('walk_pair','master','node_a:T!>node node_b:T!>node minutes:I! m:I! valid_from:T! valid_to:T! source:T!',pack=True,period=True)
T('station_split','master','node_a:T!>node node_b:T!>node valid_from:T valid_to:T! edge_id:T>edge source:T!',period=True,pk=('node_a','node_b'))
# 나눈 역의 계통별 대응 (DEEP-A-03): 나누기 전 판의 기록이 그 계통에서 old_node를 갖고 있으면 [valid_from, valid_to)에는 new_node로 읽는다. 두 노드의 역 묶음이 달라도 된다
T('route_node_alias','master','route_id:T!>route old_node:T!>node new_node:T!>node valid_from:T! valid_to:T!',pack=True,period=True,index=['route_id,old_node'])
T('pack_meta','master','key:T* value:T!',pack=True)
# 동결 뒤 은퇴한 공개·기록 ID의 redirect (DESIGN §2.10, ARCHITECTURE §7.3 #2, tools/redirects.py). split은 옛 ID마다 대상 행이 여럿, tombstone은 new_id NULL.
# 사슬(대상이 다시 은퇴)도 그대로 싣는다: 앱이 끝까지 따라간다. 그래서 new_id는 참조 검사(>표)를 걸지 않고 컴파일 끝에서 redirects.problems로 본다
T('id_redirect','master','old_id:T! kind:T! mode:T! new_id:T',pack=True,index=['old_id'])
T('edge_km_period','master','edge_id:T!>edge line_id:T>line valid_from:T! valid_to:T! m:I! source:T!',pack=True,period=True)
T('route_stop_period','master','route_id:T!>route seq:I! node_id:T!>node kind:T! valid_from:T! valid_to:T!',period=True)
T('hub_pair','master','hub_id:T!>hub node_a:T!>node node_b:T!>node valid_from:T! valid_to:T! overlap:I! basis:T!',period=True)
T('track_link','master','at_node:T!>node line_a:T!>line line_b:T!>line kind:T! valid_from:T! valid_to:T! source:T',period=True)
T('line_period','master','line_id:T!>line from_node:T>node to_node:T>node kind:T! name_ja:T! kana:T operator_id:T>operator member_line_id:T>line valid_from:T valid_to:T! source:T!',pack=True,period=True)
# 노선 기호·기호 꼴 (DESIGN §2.7 「노선 기호」). 구간 열(route_id·from_node·to_node)이 NULL이면 노선(계통) 전체,
# 아니면 그 계통 위 두 노드 사이다(line_gauge·line_period와 같은 꼴. 참조 검사가 계통·노드를 보고, 키의 같은 값 검사는 컴파일 t()가 NULL끼리도 본다). code와 emblem이 모두 NULL인 노선 구간 행은 그 구간에
# 노선 전체의 기호를 쓰지 않는다는 뜻이다(기호 없는 안내 구간 badge는 노선 색 칩만 닮). 색은 여기 없고 아래 line_hue다.
# shape는 꼴 어휘 JSON(없으면 공통 배지), wide는 노선 총칭인 넓은 계통(1). src는 근거 글이라 팩에 넣지 않는다.
# line_mark.badge는 역 찾기 줄에 운행 계통 배지와 나란히 다는 구간 행(1, 스키마 7): 구간 애칭처럼 계통이 아닌 안내 구간의 기호다
T('line_mark','master','line_id:T!>line route_id:T>route from_node:T>node to_node:T>node valid_from:T valid_to:T! code:T shape:T emblem:T>emblem badge:I! src:T!-',pack=True,period=True,pk=('line_id','route_id','from_node','to_node','valid_from_lo'))
T('service_mark','master','service_id:T!>service route_id:T>route from_node:T>node to_node:T>node valid_from:T valid_to:T! code:T shape:T emblem:T>emblem wide:I! src:T!-',pack=True,period=True,pk=('service_id','route_id','from_node','to_node','valid_from_lo'))
# 노선 색의 결과 (docs/rules/line-colour.md, 셈 tools/color_table.py). line_hue는 노선에 속한 모든 칸과 날짜를 빈틈과 겹침 없이 덮는다: 회색도 hex가 NULL인 한 줄이고,
# 줄이 없는 자리는 빌드 오류다. kind는 line(제 색)·article(문서의 색 칸)·single_service(모든 역에 서는 하나뿐인 계통)·company·none·pinned, start_known 0은 「시작 모름」.
# service_hue는 계통의 제 색이나 제 이름에서 받은 색이다. 없는 계통은 달리는 구간의 line_hue를 쓴다. line_own_hue는 색이 여럿인 노선에서 노선 전체에 준 제 색(작은 칩)이다
T('line_hue','master','line_id:T!>line route_id:T!>route from_node:T!>node to_node:T!>node valid_from:T valid_to:T! hex:T kind:T!- start_known:I!- src:T!-',pack=True,period=True,pk=('route_id','from_node','to_node','valid_from_lo'))
T('service_hue','master','service_id:T!>service valid_from:T valid_to:T! hex:T! start_known:I!- src:T!-',pack=True,period=True,pk=('service_id','valid_from_lo'))
T('line_own_hue','master','line_id:T!>line valid_from:T valid_to:T! hex:T!',pack=True,period=True,pk=('line_id','valid_from_lo'))
# 노선 기호 그림 (docs/research/v1.1.0-line-emblems.md, 규칙 tools/emblems.py). show는 official·vector·common_badge 가운데 방침까지 셈한 값, official·vector는 앱 자산의 이름,
# circle은 운영사 파일에서 기호의 바깥 원(가운데 x,y,반지름. 파일의 화소), rim은 둥근 기호의 둘레에 두르는 흰 원의 폭(반지름의 배수, 0이면 없음), clear는 비워 둘 둘레(기호 높이의 배수), min_dp는 가장 작은 기호 높이. combine_vector는 견본 번호(00)가 든 그림에서 번호 칸을 뺀, 역 번호를 옆이나 아래에 이어 그릴 때 쓰는 그림(스키마 10, 없으면 vector 그대로). 두 표의 emblem은 그 기호가 확실히 쓰이던 기간의 행에만 있다.
# code가 NULL인 emblem은 글자 없는 그림 기호(신칸센, 스키마 11)이고, 그것을 단 line_mark 줄도 code가 NULL이다
T('emblem','master','id:T* code:T show:T! official:T vector:T combine_vector:T aspect:R! circle:T rim:R! clear:R! min_dp:R! src:T!-',pack=True)
# 역 번호 (스키마 10, DESIGN §2.7 「역 번호」). 역과 주인(노선이나 운행 계통 하나)과 기간마다 한 줄. text는 회사가 적는 글자 그대로이고 lead(JR)·symbol(기호)·body(숫자와 접미)는 그것을 나눈 값,
# ord는 숫자(차례용), suffix는 접미(-1·A), platform은 승강장마다 번호가 다를 때의 승강장이다. 빈 값은 NULL. 원본은 data/overrides/station_number.json, 감사 K281~K288
T('station_number','master','node_id:T!>node line_id:T>line service_id:T>service text:T! lead:T symbol:T body:T! ord:I! suffix:T platform:T valid_from:T valid_to:T! src:T!-',pack=True,period=True,pk=('node_id','line_id','service_id','text','platform','valid_from_lo'),index=['node_id'])
T('line_gauge','master','line_id:T!>line from_node:T>node to_node:T>node gauge:I system:T! valid_from:T valid_to:T! source:T!',period=True)
# 구간 찾는 말(스키마 7, DESIGN §2.7 「운행 계통」): 노선의 한 구간에 붙은 애칭이 가리키는 법적 노선과 그 구간. 애칭이 노선 여럿에 걸치면 seq마다 한 행이다.
# 글은 이름 DB의 alias·search(entity_type alias_section)에만 있고 화면에 보이지 않는다. 원본은 data/overrides/service_aliases.json의 sections
T('alias_section','master','id:T! seq:I! line_id:T!>line route_id:T!>route from_node:T!>node to_node:T!>node',pack=True,pk=('id','seq'))
# 이름 있는 열차 (스키마 11, DESIGN §2.13). 노선·계통·분모·색 어디와도 이어지지 않는 따로 선 다섯 표다. 원본은 data/overrides/named_trains.json, 감사 K289~K300·K303·K304(tools/audit_named_trains.py).
# named_train은 열차 하나, edition은 경로가 바뀐 기간(0부터), path는 그 기간의 운행 경로(1부터), part는 경로를 이루는 계통 위 두 노드 사이(차례대로), stop은 그 경로에서 서는 역이다.
# start_known 0은 valid_from이 「다닌 것이 확인된 첫날」(NULL이면 확인한 날짜도 없음)이고 그 앞의 시작을 모른다는 뜻, stops_known 0은 정차역 줄이 없는 경로가 있다는 뜻이다.
# label이 NULL이면 이름을 따로 붙이지 않은 기본 경로, direction은 both·forward(적은 차례로만), condition은 회사가 적은 운행일 말(일본어), use는 stop·partial(일부 편만)·board_only·alight_only
T('named_train','master','id:T* kind:T! cadence:T! valid_from:T valid_to:T!',pack=True,period=True)
T('named_train_edition','master','train_id:T!>named_train edition:I! valid_from:T valid_to:T! start_known:I! stops_known:I! src:T!-',pack=True,period=True,pk=('train_id','edition'))
T('named_train_path','master','train_id:T!>named_train edition:I! path:I! label_ja:T label_ko:T label_en:T direction:T! condition:T is_default:I! src:T!-',pack=True,pk=('train_id','edition','path'))
T('named_train_part','master','train_id:T!>named_train edition:I! path:I! seq:I! route_id:T!>route from_node:T!>node to_node:T!>node',pack=True,pk=('train_id','edition','path','seq'))
T('named_train_stop','master','train_id:T!>named_train edition:I! path:I! pos:I! part_seq:I! node_id:T!>node use:T!',pack=True,pk=('train_id','edition','path','pos'))
# 직통 띠 (스키마 11, DESIGN §2.13): 노선 여러 개를 한 번에 타는 구간을 종일 다니는 직통 열차로 확인한 것. 운행 계통이 아니라서 service 표들과 섞지 않는다. 원본은 data/overrides/through_corridors.json, 감사 K301·K302.
# valid_from NULL은 띠 전체의 직통이 시작된 날을 모른다는 뜻이고, 그때만 confirmed_from(직통이 확인된 첫날)이 있다. 그 앞의 날은 다녔는지 모른다. direction은 both·forward(적은 차례로만). stops_restricted 1인 띠는 타고 내리는 역이 모두 through_corridor_stop에 있어야 한다
T('through_corridor','master','id:T* tier:T! direction:T! valid_from:T valid_to:T! confirmed_from:T stops_restricted:I! src:T!-',pack=True,period=True)
T('through_corridor_part','master','corridor_id:T!>through_corridor seq:I! route_id:T!>route from_node:T!>node to_node:T!>node',pack=True,pk=('corridor_id','seq'))
T('through_corridor_stop','master','corridor_id:T!>through_corridor pos:I! part_seq:I! node_id:T!>node',pack=True,pk=('corridor_id','pos'))
# -- names.sqlite (앱 팩에 통째로 들어간다)
T('name','names','entity_type:T! entity_id:T!>@entity_type lang:T! text:T! kana:T source:T! reading_source:T source_title:T checked:T line_id:T>line valid_from:T valid_to:T',pack=True,period=True,base=('entity_type','entity_id','lang','line_id'),index=['entity_type,entity_id'])
T('stop_mark','names','node_id:T!>node line_id:T!>line kind:T! valid_from:T! valid_to:T!',pack=True,period=True,index=['line_id,node_id'])
T('stop_mark_route','names','node_id:T!>node line_id:T!>line route_id:T!>route kind:T! valid_from:T! valid_to:T!',pack=True,period=True,index=['route_id,node_id'])
T('name_route','names','entity_type:T! entity_id:T!>@entity_type lang:T! text:T! kana:T source:T! line_id:T!>line route_id:T!>route valid_from:T! valid_to:T',pack=True,period=True,base=('entity_type','entity_id','lang','line_id','route_id'),index=['entity_id','route_id,entity_id'])
T('alias','names','entity_type:T! entity_id:T!>@entity_type lang:T! text:T! kind:T!',pack=True,index=['entity_id','entity_type,entity_id'])
T('import_station','names','route_id:T!>route text:T! node_id:T!>node',pack=True,pk=('route_id','text'))
T('search','names','text:T entity_type:T entity_id:T',pack=True,fts='fts5(text,entity_type unindexed,entity_id unindexed,tokenize="unicode61 remove_diacritics 0")')
# 팩에 넣지 않는 대상(여객 이력이 없는 화물선과 그 계통)의 이름. names.sqlite는 통째로 팩에 들어가므로 여기에 따로 둔다. 감사만 읽는다
T('hidden_name','master','entity_type:T! entity_id:T!>@entity_type lang:T! text:T! kana:T source:T!',pk=('entity_type','entity_id','lang'))
# -- 팩 계약: 그 파일에 든 표·열. 앱이 팩을 고를 때 한 번 읽어 필요한 표·열이 모두 있는지 본다. required=1은 앱이 읽는 열이다
for _db in ('master','names'):T('pack_contract',_db,'table_name:T! column_name:T! type:T! required:I!',pack=True,pk=('table_name','column_name'))
# 뷰. 앱은 node 대신 node_public만 읽는다(한 번이라도 정차역이었던 노드)
VIEWS={'master':{'node_public':('node','select * from node where id in (select node_id from route_stop where is_stop=1)')}}
# entity_type 값 → 가리키는 표(이름 DB의 entity_id). named_train은 이름 있는 열차고, archive는 열람 전용 역과 노선 둘 다고, alias_section은 구간 찾는 말이다(alias·search에만 있음)
ENTITY={'node':('node',),'line':('line',),'route':('route',),'operator':('operator',),'service':('service',),'archive':('archive_stop','archive_line'),'alias_section':('alias_section',),'named_train':('named_train',)}

def contract_rows(db):
    """pack_contract 행: 그 팩 파일에 든 (표, 열, 타입, 앱이 읽는가). 뷰는 바탕 표의 열 그대로다"""
    rows=[]
    for t in tables(db,pack=True):rows+=[(t.name,c.name,c.type,int(c.read)) for c in t.pack_cols()]
    for v,(src,_) in VIEWS.get(db,{}).items():rows+=[(v,c.name,c.type,int(c.read)) for c in table(db,src).pack_cols()]
    return sorted(rows)
def pack_meta(edition,as_of,floor):
    """pack_meta 행. 스키마 판과 최소 앱 빌드는 이 파일이 정한다"""
    return [('edition',edition),('as_of',as_of),('floor_date',floor),('schema_version',str(PACK_SCHEMA)),('min_app_build',str(MIN_APP_BUILD))]

def hidden_ids(con):
    """팩에 넣지 않는 대상: 여객 영업 이력이 없는 화물선(rule_class hidden)과 그 계통, 그 노선에만 든 칸, 그 칸에만 닿는 노드. con은 master.sqlite"""
    q=lambda s:{r[0] for r in con.execute(s)}
    line=q("select id from line where rule_class='hidden'");route={r for r,l in con.execute('select id,line_id from route') if l in line}
    hid=set();shown=set()
    for e,l in con.execute('select edge_id,line_id from edge_attr'):(hid if l in line else shown).add(e)
    edge=hid-shown;ends={e:{a,b} for e,a,b in con.execute('select id,from_node,to_node from edge')}
    node=set().union(*(ends[e] for e in edge))-set().union(*(v for e,v in ends.items() if e not in edge))-{n for r,n in con.execute('select route_id,node_id from route_stop') if r not in route}
    return dict(line=line,route=route,edge=edge,node=node)
def check_refs(master,names,pack=False):
    """선언한 참조 열(>표)의 값이 그 표의 기본 키에 있는지 두 DB에서 한 번에 본다. 찾기 색인(search)의 대상도 본다. pack이면 팩에 든 표와 열만 본다.
    돌려주는 것: [(DB, 표, 열, 없는 값)]"""
    con={'master':master,'names':names};ids={}
    def key(tn):
        if tn not in ids:
            t=table('master',tn);ids[tn]={r[0] for r in master.execute(f'select {t.pk[0]} from {tn}')}
        return ids[tn]
    bad=[]
    for t in TABLES.values():
        if pack and not t.pack:continue
        if t.fts:
            bad+=[(t.db,t.name,'entity_id',f'{et}:{v}') for et,v in con[t.db].execute(f'select distinct entity_type,entity_id from {t.name}') if et not in ENTITY or not any(v in key(x) for x in ENTITY[et])];continue
        for c in t.pack_cols() if pack else t.cols:
            # 팩에 없는 표를 가리키는 열(station_platform.hub_id)은 배포판에서 값으로만 쓴다
            if not c.ref or pack and not c.ref.startswith('@') and not table('master',c.ref).pack:continue
            if c.ref.startswith('@'):
                for et,v in con[t.db].execute(f'select distinct {c.ref[1:]},{c.name} from {t.name} where {c.name} is not null'):
                    if et not in ENTITY or not any(v in key(x) for x in ENTITY[et]):bad.append((t.db,t.name,c.name,f'{et}:{v}'))
            else:
                bad+=[(t.db,t.name,c.name,v) for (v,) in con[t.db].execute(f'select distinct {c.name} from {t.name} where {c.name} is not null') if v not in key(c.ref)]
    return bad
def check_db(con,db,pack=False):
    """DB 파일의 표·열·타입·뷰·색인이 선언과 같은지 본다(팩이면 팩 선언과). 돌려주는 것: 어긋난 것의 목록"""
    bad=[];have={r[0]:r[1] for r in con.execute("select name,type from sqlite_master where name not like 'sqlite_%'")}
    want={t.name:t for t in tables(db,pack=True if pack else None)}
    shadow={n for n in have for t in want.values() if t.fts and n.startswith(t.name+'_')}
    for n in sorted(set(have)-set(want)-shadow-set(VIEWS.get(db,{}))):
        if have[n]!='index':bad.append(('선언에 없는 표',n))
    for n,t in want.items():
        if n not in have:bad.append(('없는 표',n));continue
        got=[(r[1],r[2]) for r in con.execute(f'pragma table_info({n})')]
        exp=[(c.name,'' if t.fts else c.type) for c in (t.pack_cols() if pack else t.cols)]
        if got!=exp:bad.append(('열이 다름',n,[x for x in got if x not in exp],[x for x in exp if x not in got]))
        for d in t.index_ddl():
            n_=d.split(' INDEX ')[1].split()[0]
            if n_ not in have:bad.append(('없는 색인',n_))
    for v in VIEWS.get(db,{}):
        if have.get(v)!='view':bad.append(('없는 뷰',v))
    return bad

# ---- Dart 생성 파일
def dart():
    def q(s):return "'"+s.replace('\\','\\\\').replace("'","\\'")+"'"
    o=['// 팩 계약: 앱 팩의 스키마 판과 표·열 목록. tools/schema.py의 표 선언에서 만든다.','// 손으로 고치지 않는다. 선언을 고친 뒤 python3 -I tools/schema.py --write 로 다시 쓴다.','',
       '/// 이 앱이 읽는 팩 스키마 판.',f'const packSchemaVersion = {PACK_SCHEMA};','']
    for db,var,doc in (('master','packMasterTables','master.sqlite의 표(뷰 포함) → 앱이 읽는 열. 팩의 pack_contract에서 required = 1인 행과 같다.'),('names','packNamesTables','names.sqlite의 표 → 앱이 읽는 열.')):
        by=collections.OrderedDict()
        for tn,cn,_,rq in contract_rows(db):
            if rq:by.setdefault(tn,[]).append(cn)
        o+=[f'/// {doc}',f'const {var} = <String, List<String>>{{']
        # 열은 선언 순서로 적는다
        for tn in by:
            src=VIEWS.get(db,{}).get(tn,(tn,))[0];order=[c.name for c in table(db,src).cols]
            o.append(f"  {q(tn)}: [{', '.join(q(c) for c in sorted(by[tn],key=order.index))}],")
        o+=['};','']
    for db,var,doc in (('master','packMasterDdl','master.sqlite를 빈 채로 만드는 문(표, 색인, 뷰 차례). 시험용 빈 팩을 만들 때 쓴다.'),('names','packNamesDdl','names.sqlite를 빈 채로 만드는 문.')):
        st=[]
        for t in tables(db,pack=True):st+=[t.ddl(pack=True)]+t.index_ddl()
        st+=[f'CREATE VIEW {v} AS {sql}' for v,(_,sql) in VIEWS.get(db,{}).items()]
        o+=[f'/// {doc}',f'const {var} = <String>[']+[f'  {q(s)},' for s in st]+['];','']
    return '\n'.join(o[:-1])+'\n'
def design_tables():
    """docs/DESIGN.md §14.1·§14.2의 표 목록에 적힌 표 이름(첫 칸의 `이름`)"""
    out=set();on=False
    for l in open(os.path.join(ROOT,'docs','DESIGN.md'),encoding='utf-8'):
        if l.startswith('#'):on=l.startswith(('### 14.1','### 14.2'))
        if on and l.startswith('| `'):out|=set(re.findall(r'`(\w+)`',l.split('|')[1]))
    return out
if __name__=='__main__':
    if '--write' in sys.argv:
        open(DART,'w',encoding='utf-8').write(dart());print('pack_contract.g.dart를 다시 씀')
    bad=[]
    if not os.path.exists(DART) or open(DART,encoding='utf-8').read()!=dart():bad.append('pack_contract.g.dart가 선언과 다릅니다. python3 -I tools/schema.py --write')
    decl={t.name for t in TABLES.values()}|{v for d in VIEWS.values() for v in d};doc=design_tables()
    if decl-doc:bad.append(f'DESIGN §14.1·§14.2 표 목록에 없는 표: {sorted(decl-doc)}')
    if doc-decl:bad.append(f'DESIGN §14.1·§14.2 표 목록에만 있는 표: {sorted(doc-decl)}')
    for b in bad:print('[실패]',b)
    print(f'schema: 팩 스키마 판 {PACK_SCHEMA}, 표 master {len(tables("master"))}(팩 {len(tables("master",True))}) names {len(tables("names"))}, 어긋남 {len(bad)}')
    sys.exit(1 if bad else 0)
