# -*- coding: utf-8 -*-
# compile 구획 5-4: 이름 있는 열차(팩 named_train*)와 직통 띠(through_corridor*) (DESIGN §2.13). 원본은 data/overrides/named_trains.json·through_corridors.json.
# 두 표 묶음은 노선·계통·분모·색과 이어지지 않는다. 여기서 만든 행을 다른 구획이 읽지 않고, 이름만 이름 DB로 간다.
# 행 하나하나의 꼴(아는 값인지, 계통과 역이 있는지)은 여기서 멈춘다. 그날 달릴 수 있는 선로인지, 정차역 차례가 맞는지는 감사 K289~K304(tools/audit_named_trains.py)이 본다
import re,urllib.parse
from lib import per4
from rules import ovr
from compile.c1_overrides import aliases,err
from compile.c4_write import db,names,t
KINDS=('shinkansen','ltd_exp','express','rapid','local','liner','airport','sightseeing','night','route_group')
CADENCES=('regular','weekend','seasonal','historical')
# 정차역 목록의 근거 등급: 공식 자료·당시 시각표 지면, 전 편을 옮겨 적은 표(사라진 시각표 전사 자료실), 그 밖의 개인 정리물, 백과 단독. 감사 K304가 등급마다 다르게 본다
TIERS=('verified_primary','verified_transcription','personal_supported','wiki_only')
USES=('stop','partial','board_only','alight_only')
_nodes={r_[0] for r_ in db.execute('select id from node order by id')}
_routes={r_[0] for r_ in db.execute('select id from route order by id')}
_on=set(db.execute('select r.route_id,e.from_node from route_edge r join edge e on e.id=r.edge_id order by r.route_id,r.seq'))|set(db.execute('select r.route_id,e.to_node from route_edge r join edge e on e.id=r.edge_id order by r.route_id,r.seq'))
def _keys(who_,x_,must_,may_=()):
    bad_=sorted((set(x_)-set(must_)-set(may_))|(set(must_)-set(x_)))
    if bad_:err('train_keys',(who_,bad_))
    return not bad_
def _nt_term(who_,x_):
    """판·띠의 기간. 끝은 하루나 ongoing"""
    if not x_['to'] or x_['from'] and per4(x_['from'],x_['to'])[0]>=per4(x_['from'],x_['to'])[3]:err('train_period',(who_,x_['from'],x_['to']));return False
    return True
def _parts(who_,ps_):
    ok_=bool(ps_)
    for p_ in ps_:
        if len(p_)!=3 or p_[0] not in _routes or p_[1]==p_[2] or any((p_[0],n_) not in _on for n_ in p_[1:]):err('train_part',(who_,p_));ok_=False
    return ok_
def _is_wikipedia(url_):
    host_=(urllib.parse.urlparse(url_).hostname or '').lower()
    return host_=='wikipedia.org' or host_.endswith('.wikipedia.org')
def _src(s_):
    """근거 {url, read_on, quote}를 글 하나로"""
    if not s_.get('url') or not s_.get('read_on'):return None
    return s_['url']+' ('+s_['read_on']+' 열람)'+(' '+s_['quote'] if s_.get('quote') else '')
_tr=[];_ed=[];_pa=[];_pt=[];_st=[];_seen=set()
for x_ in ovr('named_trains.json')['rows']:
    i_=x_.get('id')
    if not _keys(i_,x_,('id','kind','cadence','ja','kana','ko','ko_source','en','en_source','aliases','name_src','note','editions'),('shared_alias_with',)):continue
    if i_ in _seen or not re.fullmatch('nt_[a-z0-9_]+',i_):err('train_id',i_);continue
    _seen.add(i_)
    if x_['kind'] not in KINDS or x_['cadence'] not in CADENCES or not x_['editions']:err('train_kind',(i_,x_['kind'],x_['cadence']));continue
    if not re.search('https?://',_src(x_['name_src']) or ''):err('train_no_source',i_);continue
    for k_,e_ in enumerate(x_['editions']):
        w_=(i_,k_)
        if not _keys(w_,e_,('from','to','start_known','paths'),('suspended','gap_why','stops_evidence_tier','stops_why')) or not _nt_term(w_,e_):continue
        if e_['start_known'] not in(0,1) or e_['start_known'] and not e_['from']:err('train_start',w_);continue
        known_=int(all(p_['stops'] for p_ in e_['paths']))
        # 등급과 까닭은 정차역을 아는 판의 것이다. 정차역을 비운 판에 남아 있으면 없는 목록을 받친다고 적은 것이 된다
        if e_.get('stops_evidence_tier') not in (*TIERS,None) or not known_ and (e_.get('stops_evidence_tier') or e_.get('stops_why')) or 'stops_why' in e_ and not str(e_['stops_why'] or '').strip():err('train_tier',(w_,e_.get('stops_evidence_tier')));continue
        for j_,p_ in enumerate(e_['paths']):
            v_=(i_,k_,j_)
            if not _keys(v_,p_,('label_ja','label_ko','label_en','direction','condition','default','src','parts','stops'),('extra','branch','reverse','parallel')) or not _parts(v_,p_['parts']):continue
            if p_['direction'] not in('both','forward') or not re.search('https?://',_src(p_['src']) or ''):err('train_path',v_);continue
            why_=[z_['why'] for z_ in p_.get('extra',[])+p_.get('branch',[])+p_.get('parallel',[])]+[z_ for z_ in (p_.get('reverse'),) if z_]
            _pa.append((*v_,p_['label_ja'],p_['label_ko'],p_['label_en'],p_['direction'],p_['condition'],int(p_['default']),' | '.join([_src(p_['src'])]+why_)))
            _pt+=[(*v_,s_,*q_) for s_,q_ in enumerate(p_['parts'])]
            for s_,q_ in enumerate(p_['stops']):
                if len(q_)!=3 or not 0<=q_[0]<len(p_['parts']) or q_[1] not in _nodes or q_[2] not in USES:err('train_stop',(v_,q_));continue
                _st.append((*v_,s_,*q_))
        _ed.append((i_,k_,e_['from'],e_['to'],e_['start_known'],known_,' | '.join(dict.fromkeys(p_['src']['url'] for p_ in e_['paths']))+''.join(f' | 운휴 {z_["from"]}~{z_["to"]}: {z_["why"]}' for z_ in e_.get('suspended',()))+(' | 앞 판과의 공백: '+e_['gap_why'] if e_.get('gap_why') else '')
            +(' | 정차역 근거 등급: '+e_['stops_evidence_tier'] if e_.get('stops_evidence_tier') else '')+(' | 정차역 목록의 까닭: '+e_['stops_why'] if e_.get('stops_why') else '')))
    _tr.append((i_,x_['kind'],x_['cadence'],x_['editions'][0]['from'],x_['editions'][-1]['to']))
    # 이름과 찾는 말. 한국어·영어 이름의 source는 어디서 온 표기인가(official·namuwiki·rule)다. 일본어는 회사가 적는 이름이다
    names+=[dict(entity_type='named_train',id=i_,lang='ja',text=x_['ja'],kana=x_['kana'],source='wikipedia' if _is_wikipedia(x_['name_src']['url']) else 'official'),
            dict(entity_type='named_train',id=i_,lang='ko',text=x_['ko'],source=x_['ko_source']),dict(entity_type='named_train',id=i_,lang='en',text=x_['en'],source=x_['en_source'])]
    for a_ in x_['aliases']:
        if a_['lang'] not in('ja','ko','en') or a_['kind'] not in('alias','brand') or not a_['text']:err('train_alias',(i_,a_));continue
        aliases.append(dict(entity_type='named_train',id=i_,lang=a_['lang'],text=a_['text'],kind=a_['kind']))
t('named_train',['id','kind','cadence','valid_from','valid_to'],_tr)
t('named_train_edition',['train_id','edition','valid_from','valid_to','start_known','stops_known','src'],_ed)
t('named_train_path',['train_id','edition','path','label_ja','label_ko','label_en','direction','condition','is_default','src'],_pa)
t('named_train_part',['train_id','edition','path','seq','route_id','from_node','to_node'],_pt)
t('named_train_stop',['train_id','edition','path','pos','part_seq','node_id','use'],_st)
_co=[];_cp=[];_cs=[];_cseen=set()
for x_ in ovr('through_corridors.json')['rows']:
    i_=x_.get('id')
    if not _keys(i_,x_,('id','ja','tier','from','from_basis','to','trains','direct','skips_stations','parts','stops','src'),('confirmed_from','direction')) or not _nt_term(i_,x_) or not _parts(i_,x_['parts']):continue
    if i_ in _cseen or not re.fullmatch('tc_[a-z0-9_]+',i_) or x_['tier'] not in('A','B') or not x_['src'] or not any(s_.get('url') for s_ in x_['src']) or not all((s_.get('url') or s_.get('doc')) and (s_.get('finding') or s_.get('quote')) for s_ in x_['src']):err('corridor',i_);continue
    # 시작을 모르는 띠는 직통이 확인된 첫날을 적는다. 그 앞의 날에 「갈아타지 않았다」고 단정하지 않으려는 칸이다
    if bool(x_['from'])==bool(x_.get('confirmed_from')) or x_.get('direction','both') not in('both','forward'):err('corridor_start',i_);continue
    _cseen.add(i_)
    _co.append((i_,x_['tier'],x_.get('direction','both'),x_['from'],x_['to'],x_.get('confirmed_from'),int(bool(x_['stops'])),' | '.join((s_.get('url') or s_['doc'])+' ('+str(s_.get('as_of') or '')+')'+(' '+s_['finding'] if s_.get('finding') else '')+(' 「'+s_['quote']+'」' if s_.get('quote') else '') for s_ in x_['src'])))
    _cp+=[(i_,s_,*q_) for s_,q_ in enumerate(x_['parts'])]
    for s_,q_ in enumerate(x_['stops'] or ()):
        if len(q_)!=2 or not 0<=q_[0]<len(x_['parts']) or q_[1] not in _nodes:err('corridor_stop',(i_,q_));continue
        _cs.append((i_,s_,*q_))
t('through_corridor',['id','tier','direction','valid_from','valid_to','confirmed_from','stops_restricted','src'],_co)
t('through_corridor_part',['corridor_id','seq','route_id','from_node','to_node'],_cp)
t('through_corridor_stop',['corridor_id','pos','part_seq','node_id'],_cs)
print('이름 있는 열차',len(_tr),'판',len(_ed),'경로',len(_pa),'부분',len(_pt),'정차역',len(_st),'| 직통 띠',len(_co),'부분',len(_cp),'정차역',len(_cs))
