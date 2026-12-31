# -*- coding: utf-8 -*-
# tools/audit_named_trains.py 단위 시험. 완성된 DB와 원본의 사본(메모리)을 규칙마다 하나씩 망가뜨려 그 감사가 그 열차·띠를 거는지 본다.
#   python3 -I tools/test_audit_named_trains.py      (tools/all.sh가 test_audit_station_number 뒤에 부른다)
import copy,os,sqlite3,sys,unittest
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
import audit_named_trains as A
from common import open_ro
from lib import AS_OF
B=os.path.join(A.ROOT,'build')
def mem(name):
    out=sqlite3.connect(':memory:');src=open_ro(os.path.join(B,name));src.backup(out);src.close();return out
M0,N0=mem('master.sqlite'),mem('names.sqlite');D0,L0=A.load(),A.load('through_corridors.json')
def D(i):return next(x for x in D0['rows'] if x['id']==i)
class Audit(unittest.TestCase):
    def go(s,sql=(),nsql=(),edit=None,only=None):   # only: 그 열차만 펴 본다. 열차마다 견주는 항목(K289~K296·K304)은 이것으로 넉넉하다
        m,n=sqlite3.connect(':memory:'),sqlite3.connect(':memory:');M0.backup(m);N0.backup(n)
        for q,*a in sql:assert m.execute(q,a).rowcount>0,q
        for q,*a in nsql:assert n.execute(q,a).rowcount>0,q
        d=copy.deepcopy(D0) if edit else D0
        if edit:edit({x['id']:x for x in d['rows']})
        got={k:rows for k,_,rows,_ in A.run(m,n,d,L0,AS_OF,only)};m.close();n.close();return got
    def hit(s,key,who,*said,**kw):
        got=s.go(**{'only':(who,),**kw});rows=[r for r in got[key] if r[0]==who]
        s.assertTrue(rows,(key,who,{k:v[:2] for k,v in got.items() if v}))
        for t in said:s.assertTrue(any(t in str(r) for r in rows),(t,rows))
    def path(s,t,p=0,k=0):return lambda d:d[t]['editions'][k]['paths'][p]
    def test_clean(s):s.assertEqual({k:v[:3] for k,v in s.go().items() if v and k!='K304b'},{})
    # ---- K289 이음
    def test_gap(s):s.hit('K289','nt_kodama','이어지지 않음',sql=[("update named_train_part set to_node='n_nagoya' where train_id='nt_kodama' and seq=0",)])
    def test_no_track_link(s):s.hit('K289','nt_super_hakuto','이어지지 않음',sql=[("delete from track_link where at_node in('n_kamigori','n_kamigori_chizu_express')",)])
    def test_link_after_start(s):s.hit('K289','nt_super_hakuto','이어지지 않음',sql=[("update track_link set valid_from='2026-04-01',valid_from_lo='2026-04-01',valid_from_hi='2026-04-01' where at_node in('n_kamigori','n_kamigori_chizu_express')",)])
    # 苗穂는 2018-11-17에 옮겼고 두 자리가 같은 본선에 나란히 있다. 그 앞의 열차를 새 자리로 적어도 선로는 이어지지만 苗穂에서 내릴 수 없다
    def test_later_site(s):s.hit('K289','nt_ozora','다른 자리로 건너뜀','n_naebo_old',sql=[("update named_train_part set from_node='n_naebo' where train_id='nt_ozora' and edition=4 and from_node='n_naebo_old' and route_id='r_hakodate_main_line'",)])
    # ---- K290 칸: 梅田貨物線은 1988-04-24부터라 그 앞의 판은 걸려야 하고, 휴지 구간(吹田貨物ターミナル 쪽)을 넣어도 걸려야 한다
    def test_umeda_before_opening(s):s.hit('K290','nt_haruka',sql=[("update named_train_edition set valid_from='1985-03-14',valid_from_lo='1985-03-14',valid_from_hi='1985-03-14' where train_id='nt_haruka'",),
        ("update named_train set valid_from='1985-03-14',valid_from_lo='1985-03-14',valid_from_hi='1985-03-14' where id='nt_haruka'",)])
    def test_umeda_suspended(s):s.hit('K290','nt_haruka','suspended',sql=[("update edge_life set status='suspended' where edge_id='e_000701' and valid_to='ongoing'",)])
    def test_closed_cell(s):s.hit('K290','nt_nozomi',sql=[("delete from edge_life where edge_id=(select edge_id from route_edge where route_id='r_tokaido_shinkansen' order by seq limit 1)",)])
    def test_suspension_needs_reason(s):s.hit('K290','nt_sakura','suspended',edit=lambda d:next(e for e in d['nt_sakura']['editions'] if e.get('suspended')).pop('suspended'))
    def test_stale_suspension(s):s.hit('K290','nt_nozomi','맞는 운휴가 없음',edit=lambda d:d['nt_nozomi']['editions'][0].update(suspended=[{'from':'2026-07-29','to':'2026-09-18','edges':['e_004665'],'why':'시험'}]))
    # ---- K291 정차역
    def test_stop_off_path(s):s.hit('K291','nt_hikari','경로에 없거나',sql=[("update named_train_stop set node_id='n_sapporo' where train_id='nt_hikari' and path=0 and pos=1",)])
    def test_stop_order(s):s.hit('K291','nt_hikari','경로에 없거나',sql=[("update named_train_stop set pos=-1 where train_id='nt_hikari' and path=0 and pos=3",)])
    def test_not_a_stop(s):s.hit('K291','nt_hikari','서는 역이 아님',sql=[("update route_stop set is_stop=0 where route_id='r_tokaido_shinkansen' and node_id=(select node_id from named_train_stop where train_id='nt_hikari' and path=0 and pos=1)",)])
    # 정차 행이 하나로 이어져 있어도 그 사이 서지 않은 때(route_stop_gap)면 서는 역이 아니다: 高松은 1959~2001년에 옛 자리에만 섰다
    NEW='n_takamatsu_kotoku';OLD=NEW+'_old'
    def move(s,t,k,a,b):
        return [(f"update named_train_part set {c}=? where train_id=? and edition=? and {c}=?",b,t,k,a) for c in('from_node','to_node') if M0.execute(f'select 1 from named_train_part where train_id=? and edition=? and {c}=?',(t,k,a)).fetchone()]
    def test_stop_gap_known(s):s.hit('K291','nt_sunrise_seto','그때 서는 역이 아님',s.NEW,sql=s.move('nt_sunrise_seto',0,s.OLD,s.NEW)+[("update named_train_stop set node_id=? where train_id='nt_sunrise_seto' and edition=0 and node_id=?",s.NEW,s.OLD)])
    def test_stop_gap_unknown(s):s.hit('K291','nt_nanpu','정차역을 모르는 경로의 끝이 그때 서는 역이 아님',s.NEW,sql=s.move('nt_nanpu',5,s.OLD,s.NEW))
    def test_stop_gap_turn(s):s.hit('K291','nt_uzushio','부분의 경계가 그때 서지 않던 자리',s.NEW,sql=s.move('nt_uzushio',1,s.OLD,s.NEW))
    def test_stop_gap_inside_period(s):s.hit('K291','nt_marine_liner','그때 서는 역이 아님',s.OLD,sql=[("insert into route_stop_gap select route_id,seq,node_id,'1990-01-01','1990-01-01','1990-01-01','1991-01-01','1991-01-01','1991-01-01' from route_stop where node_id=? and route_id='r_yosan_line'",s.OLD)])
    def test_stop_gap_outside_period(s):s.assertEqual([r for r in s.go(sql=[("insert into route_stop_gap select route_id,seq,node_id,'2003-01-01','2003-01-01','2003-01-01','2004-01-01','2004-01-01','2004-01-01' from route_stop where node_id=? and route_id='r_yosan_line'",s.OLD)])['K291']],[])
    # 이관 앞의 국철 宮津線 계통을 적으면 칸은 같아 K290을 지나가지만 2016년에 서는 역이 없다. 정차역을 모르는 판으로 바꾸어 본다
    def test_unknown_stops_wrong_route(s):s.hit('K291','nt_tango_akamatsu','끝이 그때 서는 역이 아님',sql=[("update named_train_edition set stops_known=0 where train_id='nt_tango_akamatsu' and edition=0",),
        ("delete from named_train_stop where train_id='nt_tango_akamatsu' and edition=0",),("update named_train_part set route_id='r_miyazu_line' where train_id='nt_tango_akamatsu' and edition=0",)])
    # 원본과 DB를 똑같이 틀리게 적어도 걸린다(K302가 잡아 주는 것이 아니다)
    def use(s,at,use):
        k=len(D('nt_hikari')['editions'])-1;pos=len(D('nt_hikari')['editions'][k]['paths'][0]['stops'])-1 if at else 0
        def edit(d):d['nt_hikari']['editions'][k]['paths'][0]['stops'][pos][2]=use
        return dict(sql=[("update named_train_stop set use=? where train_id='nt_hikari' and edition=? and path=0 and pos=?",use,k,pos)],edit=edit)
    def test_first_stop_alight_only(s):s.hit('K291','nt_hikari','첫 역이 내리기 전용',**s.use(0,'alight_only'))
    def test_last_stop_board_only(s):s.hit('K291','nt_hikari','끝 역이 타기 전용',**s.use(1,'board_only'))
    def test_end_stop_use_ok(s):
        for at,use in((0,'board_only'),(1,'alight_only')):s.assertEqual([r for r in s.go(**s.use(at,use))['K291'] if r[0]=='nt_hikari'],[])
    # ---- K292 분모 밖 칸·지선
    def test_extra(s):s.hit('K292','nt_haruka','분모 밖',edit=lambda d:s.path('nt_haruka')(d).pop('extra'))
    def test_extra_stale(s):s.hit('K292','nt_nozomi','지나지 않는',edit=lambda d:s.path('nt_nozomi')(d).update(extra=[{'edges':['e_000701'],'why':'시험'}]))
    def test_extra_ends_early(s):s.hit('K292','nt_haruka','분모 밖',edit=lambda d:s.path('nt_haruka')(d).pop('extra'),
        sql=[("update edge_attr set valid_to_hi='2026-06-01',valid_to_lo='2026-06-01',valid_to='2026-06-01' where denominator_class='extra' and valid_to='ongoing' and edge_id='e_000701'",)])
    def test_branch(s):s.hit('K292','nt_kusatsu_shima','지선',edit=lambda d:s.path('nt_kusatsu_shima')(d).pop('branch'))
    # ---- K293 되돌이
    def test_reverse(s):s.hit('K293','nt_aoniyoshi','까닭 없는',edit=lambda d:s.path('nt_aoniyoshi')(d).pop('reverse'))
    def test_reverse_stale(s):s.hit('K293','nt_nozomi','되돌이가 없는데',edit=lambda d:s.path('nt_nozomi')(d).update(reverse='시험'))
    # ---- K294 고르기
    def test_two_defaults(s):s.hit('K294','nt_special_rapid_west','기본 경로가 둘',sql=[("update named_train_path set is_default=1 where train_id='nt_special_rapid_west'",)])
    def test_opposite_defaults_ok(s):s.assertEqual([r for r in s.go()['K294'] if r[0]=='nt_shirasagi'],[]);s.hit('K294','nt_shirasagi',sql=[("update named_train_path set direction='both' where train_id='nt_shirasagi'",)])
    def test_no_label(s):s.hit('K294','nt_shonan','이름이 세 언어로',sql=[("update named_train_path set label_en=null where train_id='nt_shonan' and path=1",)])
    # 札幌에서 방향을 바꿔 苗穂를 두 번 지나는 경로: 두 역 사이는 앱처럼 칸이 가장 적은 쪽 하나로 본다. 정차역을 몰라 그날의 역을 모두 늘어놓은 판도 지나간다
    def blank(s,t,k):return [("update named_train_edition set stops_known=0 where train_id=? and edition=?",t,k),("delete from named_train_stop where train_id=? and edition=?",t,k)]
    def test_return_path_ok(s):
        for sql in([],s.blank('nt_ozora',9)):s.assertEqual(s.go(sql=sql,only=('nt_ozora',))['K294'],[])
    # 되돌이가 있고 정차역을 몰라도 기본 경로가 정말 둘이면 걸린다
    def test_return_path_two_defaults(s):
        both=("update named_train_path set is_default=1,direction='both' where train_id='nt_ozora' and edition=9",)
        s.hit('K294','nt_ozora','기본 경로가 둘',sql=[both]);s.hit('K294','nt_ozora','기본 경로가 둘',sql=[both,*s.blank('nt_ozora',9)])
    # 小倉에서 되돌아 나오며 西小倉에 두 번 서면 두 선로(鹿児島本線·日豊本線)가 다 1칸이라 앱이 고른 쪽이 맞는지 알 수 없다
    def test_return_path_tie(s):
        at='nt_sonic',6;pos=M0.execute("select pos from named_train_stop where train_id=? and edition=? and path=0 and node_id='n_kokura'",at).fetchone()[0]
        s.hit('K294','nt_sonic','칸 수가 같은',sql=[("delete from named_train_stop where train_id=? and edition=? and path=0 and pos in(?,?)",*at,pos-1,pos+1),
            ("insert into named_train_stop values(?,?,0,?,0,'n_nishi_kokura','stop')",*at,pos-1),("insert into named_train_stop values(?,?,0,?,1,'n_nishi_kokura','stop')",*at,pos+1)])
    # ---- K295 상하행이 갈리는 본선
    def test_parallel(s):s.hit('K295','nt_shirasagi','大垣',edit=lambda d:s.path('nt_shirasagi')(d).pop('parallel'))
    def test_parallel_fujishiro(s):s.hit('K295','nt_hokutosei','七飯',edit=lambda d:s.path('nt_hokutosei')(d).pop('parallel'))
    # ---- K296 기간
    def test_edition_overlap(s):s.hit('K296','nt_meihan','겹침',sql=[("update named_train_edition set valid_from_lo='1969-01-01',valid_from_hi='1969-01-01' where train_id='nt_meihan' and edition=5",)])
    def test_edition_gap(s):s.hit('K296','nt_meihan','사이가 빔',sql=[("update named_train_edition set valid_from_lo='1971-01-01',valid_from_hi='1971-01-01' where train_id='nt_meihan' and edition=5",)])
    # 까닭(gap_why)이 있는 공백만 받는다. 까닭이 있어도 겹침과 거꾸로 된 차례는 그대로 걸린다
    GAP=[("update named_train_edition set valid_from='1971-01-01',valid_from_lo='1971-01-01',valid_from_hi='1971-01-01' where train_id='nt_meihan' and edition=5",)]
    def why(s,text,k=5):return lambda d:d['nt_meihan']['editions'][k].update(gap_why=text)
    def test_edition_gap_with_reason(s):s.assertEqual([r for r in s.go(sql=s.GAP,edit=s.why('시험: 재난 운휴'))['K296'] if r[0]=='nt_meihan'],[])
    def test_edition_gap_blank_reason(s):s.hit('K296','nt_meihan','사이가 빔',sql=s.GAP,edit=s.why(' '))
    def test_edition_gap_stale_reason(s):s.hit('K296','nt_meihan','공백이 없는데',edit=s.why('시험'))
    def test_first_edition_gap_reason(s):s.hit('K296','nt_meihan','첫 판에',edit=s.why('시험',0))
    def test_overlap_with_reason(s):s.hit('K296','nt_meihan','겹침',edit=s.why('시험'),sql=[("update named_train_edition set valid_from_lo='1969-01-01',valid_from_hi='1969-01-01' where train_id='nt_meihan' and edition=5",)])
    def test_reversed_order_with_reason(s):s.hit('K296','nt_meihan','겹침',edit=s.why('시험'),sql=[("update named_train_edition set valid_from_lo='1950-01-01',valid_from_hi='1950-01-01',valid_to_lo='1951-01-01',valid_to_hi='1951-01-01' where train_id='nt_meihan' and edition=5",)])
    # 운행 꼴: 다니는 열차는 historical이 아니고, 끝난 열차는 historical이다
    def test_running_historical(s):s.hit('K296','nt_nozomi','다니는 열차',sql=[("update named_train set cadence='historical' where id='nt_nozomi'",)],edit=lambda d:d['nt_nozomi'].update(cadence='historical'))
    def test_ended_regular(s):s.hit('K296','nt_ginga','끝난 열차',sql=[("update named_train set cadence='regular' where id='nt_ginga'",)],edit=lambda d:d['nt_ginga'].update(cadence='regular'))
    def test_zero_length(s):s.hit('K296','nt_ginga','길이가 0',sql=[("update named_train_edition set valid_to_lo=valid_from_lo,valid_to_hi=valid_from_hi where train_id='nt_ginga'",)])
    # ---- K297·K298 근거와 이름
    def test_name_source(s):s.hit('K297','nt_nozomi','이름의 근거',edit=lambda d:d['nt_nozomi']['name_src'].update(quote=''))
    def test_path_source(s):s.hit('K297','nt_nozomi','경로의 근거',edit=lambda d:s.path('nt_nozomi')(d)['src'].update(read_on=None))
    def test_no_korean(s):s.hit('K298','nt_nozomi',nsql=[("delete from name where entity_id='nt_nozomi' and lang='ko'",)])
    def test_name_without_source(s):s.hit('K298','nt_nozomi',nsql=[("update name set source='' where entity_id='nt_nozomi' and lang='en'",)])
    # ---- K299·K300 이름의 충돌
    def test_same_as_service(s):s.hit('K299','nt_nozomi','운행 계통과 같은',nsql=[("update name set text=(select text from name where entity_type='service' and lang='ja' limit 1) where entity_id='nt_nozomi' and lang='ja'",)])
    def test_same_time_same_name(s):s.hit('K299','nt_hikari','같은 때 다니는',nsql=[("update name set text='のぞみ' where entity_id='nt_hikari' and lang='ja'",)])
    def test_generic(s):s.hit('K300','nt_nozomi','차량의 이름',nsql=[("update name set text='ひのとり' where entity_id='nt_nozomi' and lang='ja'",)])
    # 다른 열차의 이름을 별칭으로 쓴 것. 허용 목록의 셋은 test_clean이 지나간다
    def test_alias_other_train(s):s.hit('K300','nt_nozomi','다른 열차의 이름',nsql=[("insert into alias(entity_type,entity_id,lang,text,kind) values('named_train','nt_nozomi','ja','ひかり','alias')",)],
        edit=lambda d:d['nt_nozomi']['aliases'].append({'lang':'ja','text':'ひかり','kind':'alias'}))
    def said(s,text):
        k=len(D('nt_nozomi')['editions'])-1
        return dict(sql=[("update named_train_path set condition=? where train_id='nt_nozomi' and edition=? and path=0",text,k)],edit=lambda d:s.path('nt_nozomi',0,k)(d).update(condition=text))
    def test_condition_unknown(s):s.hit('K300','nt_nozomi','운행일 글',**s.said('月〜金曜のみ運転'))
    def test_condition_season(s):s.hit('K300','nt_nozomi','운행일 글',**s.said('7月1日〜8月31日の休日のみ運転'))
    def test_condition_korean(s):s.hit('K300','nt_nozomi','운행일 글',**s.said('일부 날만'))
    def test_condition_known(s):s.assertEqual(s.go(**s.said('平日のみ運転'))['K300'],[])
    def test_condition_table(s):s.assertEqual({t:A.days_of(t) for t in A.CONDITIONS},A.CONDITIONS)
    # 다른 열차의 이름을 함께 써도 되는 짝은 원본의 shared_alias_with가 정한다. 적지 않았거나, 적고 쓰지 않으면 걸린다
    def test_shared_alias_missing(s):s.hit('K300','nt_revaty_kegon','다른 열차의 이름과 같은 별칭','nt_kegon',edit=lambda d:d['nt_revaty_kegon'].pop('shared_alias_with'))
    def test_shared_alias_unused(s):s.hit('K300','nt_revaty_aizu','별칭으로 쓰지 않음','nt_kegon',edit=lambda d:d['nt_revaty_aizu'].update(shared_alias_with=['nt_kegon']))
    def test_alias_target(s):s.hit('K300','nt_gone','대상이 없음',nsql=[("insert into alias(entity_type,entity_id,lang,text,kind) values('named_train','nt_gone','ja','ひのとり','brand')",)])
    # ---- K301 직통 띠
    def test_corridor_gap(s):s.hit('K301','tc_chuo_keihanna','이어지지 않음',sql=[("update through_corridor_part set to_node='n_morinomiya_osaka_metro' where corridor_id='tc_chuo_keihanna' and seq=0",)])
    def test_corridor_closed(s):s.hit('K301','tc_tozai_toyo',sql=[("update edge_life set status='suspended' where valid_to='ongoing' and edge_id in(select edge_id from route_edge where route_id=(select route_id from through_corridor_part where corridor_id='tc_tozai_toyo' and seq=1))",)])
    def test_corridor_before_opening(s):s.hit('K301','tc_chuo_keihanna','다니지 않음',sql=[("update through_corridor set valid_from='2020-01-01',valid_from_lo='2020-01-01',valid_from_hi='2020-01-01' where id='tc_chuo_keihanna'",)])
    def test_corridor_stops(s):s.hit('K301','tc_mie','표시와',sql=[("delete from through_corridor_stop where corridor_id='tc_mie'",)])
    # 역 묶음의 어느 노드에도 서지 않게 된 역은 걸린다(노드만 바뀐 阪神 西宮와 뒤에 연 西大宮는 test_clean이 지나간다)
    def test_corridor_stop_not_served(s):s.hit('K301','tc_hanshin_sanyo','그때 서는 역이 아님',sql=[("update route_stop set valid_to='2024-01-01',valid_to_lo='2024-01-01',valid_to_hi='2024-01-01' where node_id='n_nishinomiya_hanshin'",)])
    def test_corridor_stop_order(s):s.hit('K301','tc_mie','정차역이 띠에',sql=[("update through_corridor_stop set pos=-1 where corridor_id='tc_mie' and pos=2",)])
    def test_corridor_link_after_start(s):s.hit('K301','tc_chuo_keihanna','이어지지 않음',sql=[("update track_link set valid_from='2026-01-01',valid_from_lo='2026-01-01',valid_from_hi='2026-01-01' where at_node in('n_nagata_osaka_metro','n_nagata_kintetsu')",)])
    def test_corridor_unknown_start(s):s.hit('K301','tc_nippo_kokura','확인된 첫날이 없음',sql=[("update through_corridor set confirmed_from=null where id='tc_nippo_kokura'",)])
    # 志摩線 白木–五知는 1993-09-11에 새 선로로 옮겼다: 그 앞은 옛 선로가 이어 주므로 흠이 아니고, 옛 선로가 없으면 흠이다
    def test_corridor_moved_track(s):
        # 옛 선로가 없던 것처럼 되면 이설 전 띠가 걸리고, 이설 뒤 띠를 이설 앞으로 늘리면 옛 선로가 같은 두 역을 이었어도 걸린다(앱은 적힌 계통의 칸만 본다)
        s.hit('K301','tc_kintetsu_ise_kashikojima_1970','없음',sql=[("delete from edge_life where edge_id='e_008010'",)])
        s.hit('K301','tc_kintetsu_ise_kashikojima','다니지 않음',sql=[("update through_corridor set valid_from='1970-03-01',valid_from_lo='1970-03-01',valid_from_hi='1970-03-01' where id='tc_kintetsu_ise_kashikojima'",)])
    # 近鉄 丹波橋의 1945~1968년은 적어 둔 정차 틈이라 흠이 아니고, 틈 기록 없이 서지 않으면 흠이다
    def test_corridor_unwritten_pause(s):s.hit('K301','tc_kintetsu_kyoto_nara','그때 서는 역이 아님',sql=[("delete from route_stop_gap where node_id='n_kintetsu_tambabashi'",),("update route_stop set valid_to_lo='1945-12-21',valid_to_hi='1945-12-21' where node_id='n_kintetsu_tambabashi'",)])
    def test_corridor_confirmed_too_early(s):s.hit('K301','tc_naruto_tokushima','다니지 않음',sql=[("update through_corridor set confirmed_from='1965-06-01' where id='tc_naruto_tokushima'",)])
    def test_corridor_direction(s):s.hit('K301','tc_meitetsu_unuma_kowa','방향',sql=[("update through_corridor set direction='' where id='tc_meitetsu_unuma_kowa'",)])
    # ---- K302 원본과 DB
    # ---- K336 노드의 수명: 옮긴 역의 옛 자리는 묶음이 같아 K301을 지나간다
    def test_dead_node_corridor(s):
        sql=[("update through_corridor_stop set node_id='n_owari_yokosuka_old' where corridor_id='tc_meitetsu_centrair' and node_id='n_owari_yokosuka'",)]
        s.hit('K336','tc_meitetsu_centrair','n_owari_yokosuka_old',sql=sql);s.assertEqual([r for r in s.go(sql=sql)['K301'] if 'n_owari' in str(r) and '그때' in str(r)],[])
    def test_dead_node_service(s):
        i,k,n=M0.execute("select s.service_id,s.edition,s.node_id from service_stop s join service_edition e using(service_id,edition) where e.valid_to='ongoing' limit 1").fetchone()
        s.hit('K336',i,'n_owari_yokosuka_old',sql=[("update service_stop set node_id='n_owari_yokosuka_old' where service_id=? and edition=? and node_id=?",i,k,n)])
    def test_dead_node_train(s):s.hit('K336','nt_nozomi','n_owari_yokosuka_old',sql=[("update named_train_stop set node_id='n_owari_yokosuka_old' where train_id='nt_nozomi' and edition=(select max(edition) from named_train_edition where train_id='nt_nozomi') and pos=1",)])
    def test_source_train(s):s.hit('K302','nt_nozomi','열차',sql=[("update named_train set cadence='seasonal' where id='nt_nozomi'",)])
    def test_source_path(s):s.hit('K302','nt_shonan','경로',sql=[("update named_train_path set condition='시험' where train_id='nt_shonan' and path=1",)])
    def test_source_stop_use(s):s.hit('K302','nt_hikari','정차역',sql=[("update named_train_stop set use='alight_only' where train_id='nt_hikari' and path=0 and pos=2",)])
    def test_source_name(s):s.hit('K302','nt_nozomi','이름의 출처',nsql=[("update name set source='rule' where entity_id='nt_nozomi' and lang='ko'",)])
    def test_source_path_quote(s):s.hit('K302','nt_haruka','경로의 근거',sql=[("update named_train_path set src=substr(src,1,instr(src,' (')-1) where train_id='nt_haruka' and path=0",)])
    def test_source_path_reason(s):s.hit('K302','nt_haruka','경로의 근거',edit=lambda d:s.path('nt_haruka')(d)['extra'][0].update(why='다른 까닭'))
    def test_source_edition(s):s.hit('K302','nt_sakura','판의 근거',sql=[("update named_train_edition set src=substr(src,1,instr(src,' | 운휴')-1) where train_id='nt_sakura' and src like '% | 운휴%'",)])
    def test_source_period(s):s.hit('K302','nt_meihan','판의 기간',sql=[("update named_train_edition set valid_from_hi=date(valid_from_hi,'+1 day') where train_id='nt_meihan' and edition=1",)])
    def test_source_japanese(s):s.hit('K302','nt_nozomi','이름의 출처',nsql=[("update name set source='rule' where entity_id='nt_nozomi' and lang='ja'",)])
    def test_source_corridor_evidence(s):s.hit('K302','tc_mie','띠의 근거',sql=[("update through_corridor set src='https://example.com' where id='tc_mie'",)])
    def test_source_corridor(s):s.hit('K302','tc_meitetsu_unuma_kowa','띠',sql=[("update through_corridor set direction='both' where id='tc_meitetsu_unuma_kowa'",)])
    def test_source_corridor_stop(s):s.hit('K302','tc_mie','띠의 정차역',sql=[("delete from through_corridor_stop where corridor_id='tc_mie' and pos=1",)])
    # ---- K303 첫 판의 시작과 글의 모순
    def known(s,t,k=1,note=None):
        def edit(d):d[t]['editions'][0]['start_known']=k;d[t].update(note=note or d[t].get('note'))
        return dict(sql=[("update named_train_edition set start_known=? where train_id=? and edition=0",k,t)],edit=edit)
    def test_start_contradiction(s):
        # 첫 판의 시작을 모르던 열차는 거의 다 풀려 글이 바뀌었다. 옛 글을 다시 넣어 본다
        for t in('nt_tsugaru','nt_kitami','nt_shinano'):s.hit('K303',t,'앞선 운행을 말하는 글',**s.known(t,note='같은 이름의 열차가 그 앞에도 다녔다.'))
    def test_start_contradiction_texts(s):
        def said(text,k=1,quote=''):
            R=A.collections.defaultdict(list);A._starts({'nt_x':{'ja':'きたみ','note':text,'editions':[{'start_known':k,'paths':[{'src':{'quote':quote}}]}]}},R);return bool(R['K303'])
        for t in('같은 이름의 열차가 그 앞에도 다녔다.','1951~1992년의 급행 「きたみ」와는 다른 열차','이전의 「きたみ」들은 폐지된 다른 열차','급행 시절(1959~1989)은 넣지 않음.','급행 「きたみ」(1953~1968)를 특급으로 올린 날',
            '1988-03-19부터 임시, 이 날부터 정기.','이름은 2012년부터 임시 열차에 쓰였다.','이름을 2017년에 되살림','「きたみ」의 부활'):s.assertTrue(said(t),t);s.assertFalse(said(t,0),t)
        for q in('「きたみ」の名称が復活。','2024年に「きたみ」を再設定。','急行「きたみ」を特急に格上げ。','臨時列車時代から'):s.assertTrue(said('',quote=q),q)
        # 다른 열차와 가르는 글, 다른 이름의 부활, 구간을 뺀 말, 선로가 달랐던 앞 열차는 모순이 아니다
        for t in('신칸센 きたみ(nt_y)와 다른 열차라 ID를 가름.','豊岡 발착은 2016-03-26 없어짐, 2017-03-04 부활.','성수기 임시편은 넣지 않음.','같은 이름의 열차가 1950~1965년에도 다녔으나 선로가 달라 그대로 둠.','「おおぞら」의 부활'):s.assertFalse(said(t),t)
    # ---- K304 정차역 목록의 등급과 의심스러운 꼴. 전사 자료로 확인된 진짜 목록의 등급만 바꾸어 네 규칙과 등급마다의 동작을 본다
    def tier(s,t,ks,tier,why=None):
        def edit(d):
            for k in ks:
                e=d[t]['editions'][k];e.update(stops_evidence_tier=tier);e.pop('stops_why',None)
                if tier is None:e.pop('stops_evidence_tier')
                if why:e['stops_why']=why
        return edit
    SUSPECT=(('nt_hamakaze',(0,),'A 정차 간격'),('nt_hokuetsu',(1,),'B 정차역 급감'),('nt_kamome_conventional',(18,),'C 정차 구멍'),('nt_izumo_sleeper',(11,12,13),'D 베낀 목록'))
    def test_lists_wiki_only(s):
        for t,ks,rule in s.SUSPECT:s.hit('K304a',t,rule,edit=s.tier(t,ks,'wiki_only'))
    def test_lists_transcribed(s):
        for t,ks,rule in s.SUSPECT[:3]:
            for tier in('verified_transcription','personal_supported'):
                s.hit('K304b',t,rule,edit=s.tier(t,ks,tier));s.assertEqual(s.go(edit=s.tier(t,ks,tier),only=(t,))['K304a'],[])
    def test_lists_primary(s):
        for t,ks,_ in s.SUSPECT:
            got=s.go(edit=s.tier(t,ks,'verified_primary'),only=(t,));s.assertEqual([r for k in('K304a','K304b') for r in got[k] if r[1] in ks],[])
    def test_lists_with_reason(s):
        for t,ks,_ in s.SUSPECT:
            got=s.go(edit=s.tier(t,ks,'wiki_only','시험: 정말 이렇게 섰다'),only=(t,));s.assertEqual([r for k in('K304a','K304b') for r in got[k] if r[1] in ks],[])
    # 베낀 목록은 이어진 판이 모두 백과 단독일 때만이다. 하나라도 따로 확인했으면 그 목록은 받친 것이다
    def test_copied_list_checked_once(s):s.assertEqual([r for r in s.go(edit=s.tier('nt_izumo_sleeper',(11,13),'wiki_only'),only=('nt_izumo_sleeper',))['K304a'] if 'D 베낀' in str(r)],[])
    # 1차 자료로 확인한 판이 같은 두 역 사이를 똑같이 지나치면 정차 간격이 아니다
    def test_gap_seen_in_primary(s):
        def edit(d):s.tier('nt_hamakaze',(0,),'wiki_only')(d);s.tier('nt_hamakaze',(1,),'verified_primary')(d)
        s.assertEqual([r for r in s.go(edit=edit,only=('nt_hamakaze',))['K304a'] if 'A 정차' in str(r)],[])
    def test_stale_reason(s):s.hit('K304a','nt_nozomi','걸리는 것이 없는데',edit=lambda d:d['nt_nozomi']['editions'][-1].update(stops_why='시험'))
    def test_tier_missing(s):
        for tier in(None,'verified'):s.hit('K304a','nt_nozomi','근거 등급이 없거나',edit=s.tier('nt_nozomi',(0,),tier))
    def test_tier_without_stops(s):s.hit('K304a','nt_marine_liner','정차역을 모르는 판에',edit=s.tier('nt_marine_liner',(0,),'wiki_only'))
    def test_levels(s):s.assertEqual(A.LEVEL,{'K304b':'warn'})
    def test_every_rule_has_a_case(s):
        with open(os.path.abspath(__file__),encoding='utf-8') as f:src=f.read()
        s.assertEqual([k for k in A.TITLES if f"hit('{k}'" not in src],[])
if __name__=='__main__':unittest.main()
