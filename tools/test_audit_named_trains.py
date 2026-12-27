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
class Audit(unittest.TestCase):
    def go(s,sql=(),nsql=(),edit=None):
        m,n=sqlite3.connect(':memory:'),sqlite3.connect(':memory:');M0.backup(m);N0.backup(n)
        for q,*a in sql:assert m.execute(q,a).rowcount>0,q
        for q,*a in nsql:assert n.execute(q,a).rowcount>0,q
        d=copy.deepcopy(D0) if edit else D0
        if edit:edit({x['id']:x for x in d['rows']})
        got={k:rows for k,_,rows in A.run(m,n,d,L0,AS_OF)};m.close();n.close();return got
    def hit(s,key,who,*said,**kw):
        got=s.go(**kw);rows=[r for r in got[key] if r[0]==who]
        s.assertTrue(rows,(key,who,{k:v[:2] for k,v in got.items() if v}))
        for t in said:s.assertTrue(any(t in str(r) for r in rows),(t,rows))
    def path(s,t,p=0,k=0):return lambda d:d[t]['editions'][k]['paths'][p]
    def test_clean(s):s.assertEqual({k:v[:3] for k,v in s.go().items() if v},{})
    # ---- K289 이음
    def test_gap(s):s.hit('K289','nt_kodama','이어지지 않음',sql=[("update named_train_part set to_node='n_nagoya' where train_id='nt_kodama' and seq=0",)])
    def test_no_track_link(s):s.hit('K289','nt_super_hakuto','이어지지 않음',sql=[("delete from track_link where at_node in('n_kamigori','n_kamigori_chizu_express')",)])
    def test_link_after_start(s):s.hit('K289','nt_super_hakuto','이어지지 않음',sql=[("update track_link set valid_from='2026-04-01',valid_from_lo='2026-04-01',valid_from_hi='2026-04-01' where at_node in('n_kamigori','n_kamigori_chizu_express')",)])
    # ---- K290 칸: 梅田貨物線은 1988-04-24부터라 그 앞의 판은 걸려야 하고, 휴지 구간(吹田貨物ターミナル 쪽)을 넣어도 걸려야 한다
    def test_umeda_before_opening(s):s.hit('K290','nt_haruka',sql=[("update named_train_edition set valid_from='1985-03-14',valid_from_lo='1985-03-14',valid_from_hi='1985-03-14' where train_id='nt_haruka'",),
        ("update named_train set valid_from='1985-03-14',valid_from_lo='1985-03-14',valid_from_hi='1985-03-14' where id='nt_haruka'",)])
    def test_umeda_suspended(s):s.hit('K290','nt_haruka','suspended',sql=[("update edge_life set status='suspended' where edge_id='e_000701' and valid_to='ongoing'",)])
    def test_closed_cell(s):s.hit('K290','nt_nozomi',sql=[("delete from edge_life where edge_id=(select edge_id from route_edge where route_id='r_tokaido_shinkansen' order by seq limit 1)",)])
    def test_suspension_needs_reason(s):s.hit('K290','nt_sakura','suspended',edit=lambda d:d['nt_sakura']['editions'][0].pop('suspended'))
    def test_stale_suspension(s):s.hit('K290','nt_nozomi','맞는 운휴가 없음',edit=lambda d:d['nt_nozomi']['editions'][0].update(suspended=[{'from':'2026-07-29','to':'2026-09-18','edges':['e_004665'],'why':'시험'}]))
    # ---- K291 정차역
    def test_stop_off_path(s):s.hit('K291','nt_hikari','경로에 없거나',sql=[("update named_train_stop set node_id='n_sapporo' where train_id='nt_hikari' and path=0 and pos=1",)])
    def test_stop_order(s):s.hit('K291','nt_hikari','경로에 없거나',sql=[("update named_train_stop set pos=-1 where train_id='nt_hikari' and path=0 and pos=3",)])
    def test_not_a_stop(s):s.hit('K291','nt_hikari','서는 역이 아님',sql=[("update route_stop set is_stop=0 where route_id='r_tokaido_shinkansen' and node_id=(select node_id from named_train_stop where train_id='nt_hikari' and path=0 and pos=1)",)])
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
    # ---- K295 상하행이 갈리는 본선
    def test_parallel(s):s.hit('K295','nt_shirasagi','大垣',edit=lambda d:s.path('nt_shirasagi')(d).pop('parallel'))
    def test_parallel_fujishiro(s):s.hit('K295','nt_hokutosei','七飯',edit=lambda d:s.path('nt_hokutosei')(d).pop('parallel'))
    # ---- K296 기간
    def test_edition_overlap(s):s.hit('K296','nt_meihan','겹침',sql=[("update named_train_edition set valid_from_lo='1969-01-01',valid_from_hi='1969-01-01' where train_id='nt_meihan' and edition=2",)])
    def test_edition_gap(s):s.hit('K296','nt_meihan','사이가 빔',sql=[("update named_train_edition set valid_from_lo='1971-01-01',valid_from_hi='1971-01-01' where train_id='nt_meihan' and edition=2",)])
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
    def test_corridor_unknown_start(s):s.hit('K301','tc_hachiko_kawagoe','확인된 첫날이 없음',sql=[("update through_corridor set confirmed_from=null where id='tc_hachiko_kawagoe'",)])
    def test_corridor_confirmed_too_early(s):s.hit('K301','tc_naruto_tokushima','다니지 않음',sql=[("update through_corridor set confirmed_from='1965-06-01' where id='tc_naruto_tokushima'",)])
    def test_corridor_direction(s):s.hit('K301','tc_meitetsu_unuma_kowa','방향',sql=[("update through_corridor set direction='' where id='tc_meitetsu_unuma_kowa'",)])
    # ---- K302 원본과 DB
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
    def test_every_rule_has_a_case(s):
        with open(os.path.abspath(__file__),encoding='utf-8') as f:src=f.read()
        s.assertEqual([k for k in A.TITLES if f"hit('{k}'" not in src],[])
if __name__=='__main__':unittest.main()
