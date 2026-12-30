# -*- coding: utf-8 -*-
# tools/audit_services.py 단위 시험. 완성된 DB와 정의의 사본(메모리)을 규칙마다 하나씩 망가뜨려 그 감사가 그 계통을 거는지 본다.
#   python3 -I tools/test_audit_services.py      (tools/all.sh가 test_check_ids 뒤에 부른다)
import copy,datetime,json,os,re,sqlite3,sys,unittest
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
import audit_services as A
from common import open_ro
from lib import AS_OF
B=os.path.join(A.ROOT,'build')
def ovr(f):
    with open(os.path.join(A.ROOT,'data','overrides',f),encoding='utf-8') as h:return json.load(h)
def mem(name):
    out=sqlite3.connect(':memory:');src=open_ro(os.path.join(B,name));src.backup(out);src.close();return out
FILES=('services.json','line_mark.json','moved.json','source_revisions.json','service_audit_ok.json','badge_policy.json','service_aliases.json','operator_lists.json')
class Audit(unittest.TestCase):
    @classmethod
    def setUpClass(c):
        c.m0,c.n0=mem('master.sqlite'),mem('names.sqlite');c.o0={f:ovr(f) for f in FILES}
        with open(os.path.join(A.ROOT,'data','ids.lock'),encoding='utf-8') as h:c.lock=json.load(h)['ids']['service']
        # 사례로 쓸 계통. ID를 못 박지 않고 꼴로 고른다: 정차역 목록이 있고 판 하나로 지금 다니는 계통, 판이 여럿인 계통
        q=lambda s:[r[0] for r in c.m0.execute(s)]
        c.now=q("select service_id from service_edition where valid_to_lo>='9999' and all_stops=0 and valid_from_lo=valid_from_hi and valid_from_lo>'1990' group by service_id having count(*)=1 order by 1")
        c.now=[i for i in c.now if c.m0.execute('select count(*) from service_edition where service_id=?',(i,)).fetchone()[0]==1 and c.m0.execute('select closed from service where id=?',(i,)).fetchone()[0]==0][0]
        c.many=q("select service_id from service_edition group by service_id having count(*)>2 and max(all_stops)=0 order by 1")[0]
        c.coded=q("select service_id from service_mark where code is not null and route_id is null and valid_to_hi>='9999' and valid_from_lo=valid_from_hi and valid_from_lo>'1990' order by 1")[0]
    def run_(s,sql=(),nsql=(),edit=None):
        m,n=sqlite3.connect(':memory:'),sqlite3.connect(':memory:');s.m0.backup(m);s.n0.backup(n)
        for q,*a in sql:assert m.execute(q,a).rowcount>0,q
        for q,*a in nsql:assert n.execute(q,a).rowcount>0,q
        o=s.o0 if edit is None else copy.deepcopy(s.o0);lock=list(s.lock)
        if edit:edit(o,lock)
        got={k:rows for k,_,l,rows in A.run(m,n,o.__getitem__,AS_OF,lock)};m.close();n.close();return got
    def hit(s,key,who,**kw):
        got=s.run_(**kw);s.assertIn(who,[r[0] for r in got[key]],(key,{k:len(v) for k,v in got.items() if v}))
    def row(s,o,i):return next(x for x in o['services.json'] if x['id']==i)
    def test_clean(s):
        got=s.run_();s.assertEqual({k:v[:3] for k,v in got.items() if v and k not in A.WARN|A.INFO},{})
    def test_one_way(s):
        # 서로 거꾸로 도는 두 고리(伊予鉄 1·2号線)가 두 방향으로 적히면 건다. 한쪽만 고쳐도, 정의와 DB가 어긋나도 건다
        both=lambda i:("update service_edition set direction='both' where service_id=?",i)
        def edit(o,_):
            for i in ('s_iyotetsu_1','s_iyotetsu_2'):
                for e in s.row(o,i)['editions']:e.pop('direction',None)
        got=[r for r in s.run_(sql=[both('s_iyotetsu_1'),both('s_iyotetsu_2')],edit=edit)['K260n']];s.assertEqual([(r[0],r[3]) for r in got],[('s_iyotetsu_1','s_iyotetsu_2')])
        s.assertEqual([r[0] for r in s.run_(sql=[both('s_iyotetsu_2')],edit=lambda o,_:s.row(o,'s_iyotetsu_2')['editions'][0].pop('direction'))['K260n']],['s_iyotetsu_1'])
        s.hit('K260n','s_iyotetsu_2',sql=[both('s_iyotetsu_2')]);s.hit('K260n','s_toyama_tram_5',edit=lambda o,_:s.row(o,'s_toyama_tram_5')['editions'][0].pop('direction'))
        # 방향 열은 두 값만 받고, 적지 않으면 두 방향이다
        m=sqlite3.connect(':memory:');s.m0.backup(m)
        with s.assertRaises(sqlite3.IntegrityError):m.execute("update service_edition set direction='back' where service_id='s_iyotetsu_1'")
        m.execute("insert into service_edition(service_id,edition,valid_from_lo,valid_from_hi,valid_to,valid_to_lo,valid_to_hi,all_stops) values('s_iyotetsu_1',9,'','','ongoing','','',1)")
        s.assertEqual(m.execute("select direction from service_edition where edition=9 and service_id='s_iyotetsu_1'").fetchone()[0],'both')
    def test_stop_order(s):
        a,b=[r[0] for r in s.m0.execute('select seq from service_stop where service_id=? order by seq limit 2 offset 2',(s.now,))]
        s.hit('K260a',s.now,sql=[('update service_stop set seq=-1 where service_id=? and seq=?',s.now,a),('update service_stop set seq=? where service_id=? and seq=?',a,s.now,b),('update service_stop set seq=? where service_id=? and seq=-1',b,s.now)])
    def test_stop_not_served(s):
        n_,r=s.m0.execute('select s.node_id,p.route_id from service_stop s join service_part p on p.service_id=s.service_id and p.edition=s.edition where s.service_id=? order by s.seq limit 1 offset 2',(s.now,)).fetchone()
        s.hit('K260b',s.now,sql=[('update route_stop set is_stop=0 where node_id=?',n_)])
    def test_stop_off_the_way(s):
        # 지나가지 않는 부분의 노선에만 서던 역(今宮 1997-03-08 앞: 関西本線에만)을 정차역으로 적은 꼴
        q="insert into service_stop(service_id,edition,seq,node_id) select service_id,edition,99,'n_imamiya' from service_edition where service_id='s_osaka_loop' and edition=0"
        s.hit('K260b','s_osaka_loop',sql=[(q,)])
    def test_same_cell_twice(s):
        # 고리인 판이 하나 있어도 고리가 아닌 판은 본다
        def edit(o,lock):o['service_audit_ok.json']['rows']=[x for x in o['service_audit_ok.json']['rows'] if (x['check'],x['id'])!=('K260d','s_kyoto_city_tram_22')]
        got=s.run_(edit=edit);s.assertEqual([r[1] for r in got['K260d'] if r[0]=='s_kyoto_city_tram_22'],['2','3'])
    def test_public_address(s):
        for bad in('maps/line.pdf','?page_id=1','https://example.co.jp/ (노선도)'):s.hit('K273a','s_shiomibashi',edit=lambda o,_:s.row(o,'s_shiomibashi')['naming'].update(src=[bad]))
    def test_operator(s):
        s.hit('K265a','s_shiomibashi',edit=lambda o,_:s.row(o,'s_shiomibashi').pop('operator'))
    def test_reason_address(s):
        # 예외의 까닭이 다른 계통의 쪽을 든 꼴
        def edit(o,_):
            r=next(x for x in o['service_audit_ok.json']['rows'] if x['id']=='s_kyoto_city_tram_13');r['why']=r['why'].replace('a37043402','a37062415')
        s.hit('K269','s_kyoto_city_tram_13',edit=edit)
    def test_name_without_day(s):
        # 이름을 바꾼 날에 계통이 끝나 버린 꼴: 지금 이름으로 다닌 날이 없다(熊本市電A系統 2011-03-01)
        q="select max(edition) from service_edition where service_id='s_kumamoto_a'"
        s.hit('K265e','s_kumamoto_a',sql=[(f"delete from {t} where service_id='s_kumamoto_a' and edition=({q})",) for t in ('service_part','service_edition')])
    def test_edition_missing(s):
        # 정의에는 있는 판이 DB에 없는 꼴(원본을 다시 만들지 않음)
        i=s.many;s.hit('K267',i,edit=lambda o,lock:s.row(o,i)['editions'].pop())
    def test_track_closed(s):
        s.hit('K260c',s.now,sql=[("update edge_life set valid_from_lo='2026-11-01',valid_from_hi='2026-11-01' where edge_id in (select e.edge_id from route_edge e join service_part p on p.route_id=e.route_id where p.service_id=?)",s.now)])
    def test_part_gap(s):
        i,k,q=s.m0.execute('select service_id,edition,seq from service_part where seq=1 order by 1 limit 1').fetchone()
        s.hit('K260d',i,sql=[('update service_part set from_node=to_node where service_id=? and edition=? and seq=?',i,k,q)])
    def test_end_not_stop(s):
        s.hit('K260e',s.now,sql=[('delete from service_stop where service_id=? and seq=(select min(seq) from service_stop where service_id=?)',s.now,s.now)])
    def test_lost_stop(s):
        # 옮긴 역의 옛 자리가 판의 목록에서 빠지면 건다(中百舌鳥 1970-11-23 이전 앞)
        s.hit('K260j','s_nankai_koya',sql=[("delete from service_stop where service_id='s_nankai_koya' and node_id='n_nakamozu_nankai_old'",)])
    def test_loop_flag(s):s.hit('K260h',s.now,sql=[('update service set closed=1 where id=?',s.now)])
    def test_loop_last_edition(s):
        # 고리라고 적은 판의 마지막 부분을 지워 두 끝이 달라지게 한다
        ring={}
        for i,k in s.m0.execute('select a.service_id,a.edition from service_part a join service_part z on z.service_id=a.service_id and z.edition=a.edition where a.seq=0 and z.seq>0 and z.to_node=a.from_node and z.seq=(select max(seq) from service_part where service_id=a.service_id and edition=a.edition)'):ring.setdefault(i,set()).add(k)
        i=min(i for i,v in ring.items() if len(v)>1 and max(v)==s.m0.execute('select max(edition) from service_edition where service_id=?',(i,)).fetchone()[0] and s.m0.execute('select closed from service where id=?',(i,)).fetchone()[0])
        k=max(ring[i]);s.hit('K260h',i,sql=[('delete from service_part where service_id=? and edition=? and seq=(select max(seq) from service_part where service_id=? and edition=?)',i,k,i,k)])
    def test_other_line_site(s):
        # 같은 역이지만 이 판의 계통에는 없는 노드(댐 수몰 전 옛 선로의 比羽)를 정차역으로 적은 꼴
        i='s_hakubi_okayama_yonago';s.hit('K260l',i,sql=[("insert into service_stop(service_id,edition,seq,node_id) values(?,0,999,'n_hiwa_hakubi')",i)])
    def test_never_through(s):
        # 판 기간 내내 운휴인 칸을 지나면 오류, 하루라도 전 구간이 열려 있으면 건수만
        q="update edge_life set status='suspended' where edge_id in (select e.edge_id from route_edge e join service_part p on p.route_id=e.route_id where p.service_id=? and e.seq=1)"
        got=s.run_(sql=[(q,s.now)]);s.assertIn(s.now,[r[0] for r in got['K260m']]);s.assertNotIn(s.now,[r[0] for r in got['K260i']])
        s.hit('K269','s_joban',edit=lambda o,_:o['service_audit_ok.json']['rows'].append(dict(check='K260m',id='s_joban',key='15',why='지금 판')))
    def test_moved_site(s):
        # 옮긴 역의 새 자리를 옮기기 전 판에 적으면 건다(綾瀬 1968-02-01)
        s.hit('K260l','s_joban',sql=[("update service_stop set node_id='n_ayase' where service_id='s_joban' and node_id='n_ayase_old' and edition=0",)])
    def test_limits(s):
        # 시점만 아는 판: 손으로 바꾼 기간, seen을 지운 꼴, 선로보다 앞선 바깥 한계를 건다 (규칙은 tools/service_limits.py)
        i='s_kanazawa_tram_4'
        def ed(o,f):f(next(x for x in o['services.json'] if x['id']==i)['editions'][0])
        s.hit('K261g',i,edit=lambda o,_:ed(o,lambda e:e.update(to='[1962-01-02..1967-02-11]')))
        s.hit('K261g',i,edit=lambda o,_:ed(o,lambda e:e.pop('seen')))
        s.hit('K261g','s_toden_2',sql=[("update service_edition set valid_from_lo='1945-12-01' where service_id='s_toden_2' and edition=0",)])
    def test_one_way(s):
        # 두 끝을 오가는 판의 한 칸만 한 방향으로 만든다. 끝에서 작은 고리를 돌아 나오는 판(金沢 1系統)은 test_clean이 깨끗함을 본다
        i='s_kanazawa_tram_4';r='r_kanazawashinai_line_hashibacho_higashi_kanazawa'
        e,a,b=s.m0.execute('select e.id,e.from_node,e.to_node from route_edge r join edge e on e.id=r.edge_id where r.route_id=? order by r.seq limit 1',(r,)).fetchone();d='1945-12-01'
        s.hit('K260f',i,sql=[('insert into edge_one_way values(?,?,?,?,?,?,?,?,?,?)',r,e,a,b,d,d,d,'ongoing','9999-12-31','9999-12-31')])
        # 판의 한가운데서 한 방향이 되어도 건다. 그날 선로에 다른 변화가 없어도 토막을 나눠 본다
        f,t=s.m0.execute('select valid_from_hi,valid_to_lo from service_edition where service_id=? and edition=0',(i,)).fetchone();n=lambda x:datetime.date.fromisoformat(max(x,A.FLOOR)).toordinal()
        d=datetime.date.fromordinal((n(f)+n(t))//2).isoformat()
        s.hit('K260f',i,sql=[('insert into edge_one_way values(?,?,?,?,?,?,?,?,?,?)',r,e,a,b,d,d,d,'ongoing','9999-12-31','9999-12-31')])
    def test_overlap_and_gap(s):
        d=s.m0.execute('select valid_from_lo from service_edition where service_id=? and edition=1',(s.many,)).fetchone()[0]
        up,down=A.day(d,40),A.day(d,-40);q='update service_edition set valid_to_lo=?,valid_to_hi=? where service_id=? and edition=0'
        s.hit('K261a',s.many,sql=[(q,up,up,s.many)]);s.hit('K261b',s.many,sql=[(q,down,down,s.many)])
    def test_life(s):s.hit('K261c',s.now,sql=[("update service set valid_from_lo='1999-01-01',valid_from_hi='1999-01-01' where id=?",s.now)])
    def test_start_after_as_of(s):
        d=A.day(AS_OF,20);s.hit('K262a',s.now,sql=[('update service_edition set valid_from_hi=? where service_id=?',d,s.now)])
    def test_empty_start(s):
        s.hit('K262c',s.now,sql=[("update service_edition set valid_from_lo='0000-01-01',valid_from_hi='0000-01-01' where service_id=?",s.now)])
    def test_twin(s):
        i=s.now;new=i+'_twin'
        cp=lambda t,c:(f"insert into {t} select {','.join(f'?' if x=='service_id' else x for x in c)} from {t} where service_id=?",new,i)
        cols=lambda t:[r[1] for r in s.m0.execute(f'pragma table_info({t})')]
        c=cols('service');sv=(f"insert into service select {','.join('?' if x=='id' else x for x in c)} from service where id=?",new,i)
        got=s.run_(sql=[sv]+[cp(t,cols(t)) for t in('service_edition','service_part','service_stop')])
        s.assertIn((i,new),[(r[0],r[1]) for r in got['K263a']]);s.assertIn(new,[r[0] for r in got['K267']]);s.assertIn(new,[r[0] for r in got['K265a']])
    def test_code(s):
        d=A.day(AS_OF,20)
        s.hit('K264b',s.coded,sql=[('update service_mark set valid_from_lo=?,valid_from_hi=? where service_id=? and code is not null',d,d,s.coded)])
        c=[r[1] for r in s.m0.execute('pragma table_info(service_mark)')]
        # 시작까지 같은 행은 스키마의 열쇠가 막는다. 하루 늦게 시작해 겹치는 행을 넣는다
        sel=','.join({'code':'?','valid_from_lo':"date(valid_from_lo,'+1 day')"}.get(x,x) for x in c)
        s.hit('K264a',s.coded,sql=[(f"insert into service_mark select {sel} from service_mark where service_id=? and code is not null",'ZZ',s.coded)])
    def test_code_start(s):
        s.hit('K264e',s.coded,sql=[('update service_mark set valid_from=null where service_id=? and code is not null',s.coded)])
    def test_code_contrast(s):
        s.hit('K264d',s.coded,sql=[('update service_mark set shape=? where service_id=? and code is not null',json.dumps({'frame':'circle','style':'fill','ink':'FFFFFF','fill':'FFEE00'}),s.coded)])
        # 바탕을 적지 않은 꼴은 셈한 노선 색을 바탕으로 본다
        s.hit('K264d',s.coded,sql=[('update service_mark set shape=? where service_id=? and code is not null',json.dumps({'frame':'circle','style':'fill','ink':'FFFFFF'}),s.coded),('delete from service_hue where service_id=?',s.coded),("insert into service_hue(service_id,valid_from_lo,valid_from_hi,valid_to,valid_to_lo,valid_to_hi,hex,start_known,src) values(?,'0001-01-01','0001-01-01','ongoing','9999-12-31','9999-12-31','FFEE00',0,'x')",s.coded)])
    def test_names(s):
        s.hit('K265a',s.now,nsql=[("delete from name where entity_type='service' and entity_id=? and lang='ko'",s.now)])
        i=next(x['id'] for x in s.o0['services.json'] if '–' in x['ja']);s.hit('K265b',i,nsql=[("update name set text='없는 선 (어디–저기)' where entity_type='service' and entity_id=? and lang='ko'",i)])
    def test_ends(s):
        # 괄호 안을 손으로 적은 꼴(대소문자·붙임표), 앞 판의 이름이 빠진 꼴
        s.hit('K265b','s_kosei_kyoto',edit=lambda o,_:s.row(o,'s_kosei_kyoto').update(en='Kosei Line (Kyoto–Omi-shiotsu)'))
        s.hit('K265b','s_kure_hiroshima_mihara',edit=lambda o,_:s.row(o,'s_kure_hiroshima_mihara').pop('name_history'))
    def test_old_ends(s):
        # 지금 이름에 양 끝이 없는 계통(고리가 된 名城線)도 옛 이름의 양 끝은 역 이름 그대로여야 한다. 세 언어를 하나씩 망가뜨린다
        import service_ends as E
        x=next(x for x in s.o0['services.json'] if not E.has_ends(x['ja']) and any(E.has_ends(h['ja']) for h in x.get('name_history') or []));i=x['id'];k=next(k for k,h in enumerate(x['name_history']) if E.has_ends(h['ja']))
        for l in E.FORM:
            def bad(o,_,l=l):h=s.row(o,i)['name_history'][k];h[l]=E.FORM[l].format(E.bare(l,h[l]),'어디','저기')
            with s.subTest(l=l):s.assertIn((i,f'name_history/{k}/{l}'),[r[:2] for r in s.run_(edit=bad)['K265b']])
        # 역의 이름이 바뀌면 옛 이름도 따라 걸린다
        end=max(s.m0.execute('select edition,seq,to_node from service_part where service_id=? and edition<(select max(edition) from service_edition where service_id=?)',(i,i)))[2]
        s.hit('K265b',i,nsql=[("update name set text='없는역' where entity_type='node' and entity_id=? and lang='ko'",end)])
    def test_ends_without_sure_day(s):
        # 시작의 뒤 끝이 끝난 날과 같아 확실히 다닌 날이 없는 판([A..X]~X)도 이름을 센다. 옛 이름 행이 없으면 걸고, 있으면 걸지 않는다
        import service_ends as E
        x=next(x for x in s.o0['services.json'] if E.has_ends(x['ja']) and len(x['editions'])>1 and len(x.get('name_history') or [])==1 and x['editions'][0]['from'] and re.fullmatch(r'\d{4}-\d\d-\d\d',str(x['editions'][0]['to'])) and all(x['editions'][0][f]==x['name_history'][0][f] for f in('from','to')));i=x['id']
        e=x['editions'][0];open_=f"[{e['from'].strip('[]').split('..')[0]}..{e['to']}]"
        def named(o,_):r=s.row(o,i);r['editions'][0]['from']=r['name_history'][0]['from']=open_
        def unnamed(o,_):named(o,_);s.row(o,i).pop('name_history')
        s.assertNotIn(i,[r[0] for r in s.run_(edit=named)['K265b']]);s.assertIn((i,'name_history'),[r[:2] for r in s.run_(edit=unnamed)['K265b']])
    def test_tram_form(s):
        from audit_services import tram_form
        for ja,ko,en in(('京都市電22号系統（甲）','교토 시영 전차 22호 계통 (갑)','Kyoto City Tram Route 22 (A)'),('京都市電補七系統','교토 시영 전차 보7계통','Kyoto City Tram Auxiliary Route 7'),('広島電鉄9号線','히로시마 전철 9호선','Hiroden Line 9'),('都電12系統','도덴 12계통','Toden Route 12')):
            s.assertEqual(tram_form(dict(ja=ja,ko=ko,en=en)),[],ja)
        s.hit('K265g','s_kagoshima_1',edit=lambda o,_:s.row(o,'s_kagoshima_1').update(ko='가고시마 시영 전차 제1계통'))
        s.hit('K265g','s_kumamoto_a',edit=lambda o,_:s.row(o,'s_kumamoto_a').update(en='Kumamoto City Tram A Route'))
        # 끝 괄호가 2자 이상이어도 끝말을 본다(伊予鉄道1号線（環状線）). 한 언어에만 괄호가 있어도 건다
        s.hit('K265g','s_iyotetsu_1',edit=lambda o,_:s.row(o,'s_iyotetsu_1').update(en='Iyotetsu Route 1 (Loop Line)'))
        s.assertEqual([l for l,_ in tram_form(dict(ja='伊予鉄道1号線（環状線）',ko='이요 철도 1호선',en='Iyotetsu Line 1 (Loop Line)'))],['ko'])
    def test_earlier_path(s):
        def cut(o,_):
            for e in s.row(o,i)['editions']:e['why']=e['why'].replace(A.EARLIER,'')
        i=next(x['id'] for x in s.o0['services.json'] if A.EARLIER in (x['editions'][0].get('why') or ''));s.hit('K261h',i,edit=cut)
        # 뒤에 정류장이 옮겨졌거나 시점 하나만 아는 판이어도 앞 끝이 선로가 열린 날이면 건다
        for i in('s_nagasaki_7_old','s_toden_2'):
            # 앞 경로를 알아 예외에 적은 계통도 예외 행이 없으면 걸려야 한다
            def cut(o,_,i=i):
                e=s.row(o,i)['editions'][0];e['why']=e['why'].replace(A.EARLIER,'')
                k=o['service_audit_ok.json'];k['rows']=[x for x in k['rows'] if (x['check'],x['id'])!=('K261h',i)]
            s.hit('K261h',i,edit=cut)
    def test_same_edition_twice(s):
        i=s.many;q=[]
        for t,c in (('service_part','seq,route_id,from_node,to_node'),('service_stop','seq,node_id')):
            q+=[(f'delete from {t} where service_id=? and edition=1',i),(f'insert into {t}(service_id,edition,{c}) select service_id,1,{c} from {t} where service_id=? and edition=0',i)]
        s.hit('K261i',i,sql=q)
    def test_reason_text(s):
        x=next(x for x in s.o0['services.json'] for e in x['editions'] if re.search(r'시작 \d{4}-\d\d-\d\d:',e.get('why') or ''));i=x['id']
        def day(o,_):
            for e in s.row(o,i)['editions']:e['why']=re.sub(r'시작 \d{4}-\d\d-\d\d:','시작 1901-01-01:',e['why'])
        s.hit('K266g',i,edit=day)
        s.hit('K266h',i,edit=lambda o,_:s.row(o,i).setdefault('_unverified',[]).append('시작일 [1901-01-01..1902-01-01]'))
    def test_operator_lists(s):
        # 회사의 노선 목록: 행이 빠진 회사, 풀리지 않는 항목, 목록에 없는 노선, 계통보다 멀리 가는 항목, 쓰이지 않는 까닭
        def at(o,i):return next(x for x in o['operator_lists.json']['rows'] if x['operator']==i)
        s.hit('K277a','o_jr_east',edit=lambda o,_:o['operator_lists.json']['rows'].remove(at(o,'o_jr_east')))
        s.hit('K277a','o_jr_east',edit=lambda o,_:at(o,'o_jr_east')['why'].update({'없는線':'시험'}))
        s.hit('K277a','o_tokyo_metro',edit=lambda o,_:at(o,'o_tokyo_metro')['lists'][0].update(copied='2026-01-01'))
        s.hit('K277b','o_jr_east',edit=lambda o,_:at(o,'o_jr_east')['lists'][0]['items'].append('없는線'))
        s.hit('K277b','o_jr_east',edit=lambda o,_:at(o,'o_jr_east')['why'].pop('総武線'))
        s.hit('K277c','o_jr_east',edit=lambda o,_:at(o,'o_jr_east')['off'].pop('l_akabane_line'))
        def item(w):
            def f(o,_):l=at(o,'o_jr_west')['lists'][0];l['items'].append(w);l['pages'][w]='https://example.jp/1'
            return f
        # 끝이 여럿인 제목(／, ・)도 끝마다 보고, 역 이름으로 읽지 못하는 끝도 건다
        for w in('可部線(あき亀山～尾道)','可部線(広島／尾道～あき亀山)','可部線(広島・尾道～あき亀山)','可部線(広島～없는역)'):s.hit('K277d','o_jr_west',edit=item(w))
        s.assertNotIn('o_jr_west',[r[0] for r in s.run_(edit=item('可部線(横川／広島～あき亀山)'))['K277d']])
        s.hit('K277a','o_jr_west',edit=lambda o,_:at(o,'o_jr_west')['lists'][0]['pages'].popitem())
    def test_uncovered(s):
        # 번호 계통 하나를 지우면 그 계통만 지나던 선로가 빈 기간으로 나온다
        n=len(s.run_()['K278'])
        def gone(o,lock):o['services.json'][:]=[x for x in o['services.json'] if x['id']!='s_toden_6'];lock.remove('s_toden_6')
        s.assertGreater(len(s.run_(edit=gone)['K278']),n)
    def test_ask_again(s):
        # 정식 이름의 계통을 지우고 애칭만 검색어로 남기면 2나를 다시 묻는다. 물어본 결과를 적은 노선은 묻지 않는다
        def gone(o,lock):o['services.json'][:]=[x for x in o['services.json'] if x['id']!='s_aterazawa_yamagata_aterazawa'];lock.remove('s_aterazawa_yamagata_aterazawa')
        s.hit('K273i','l_aterazawa_line',edit=gone)
        s.hit('K273i','l_koumi_line',edit=lambda o,_:o['service_aliases.json']['八ヶ岳高原線'].pop('through'))
    def test_files_opened(s):
        # 이름이 바뀌거나 지워진 손 파일을 여는 도구가 남지 않는다. 빌드에서 돌지 않는 도구는 멈춰도 드러나지 않는다
        T=os.path.join(A.ROOT,'tools');seen=[]
        for d,_,fs in os.walk(T):
            for f in fs:
                if not f.endswith('.py'):continue
                with open(os.path.join(d,f),encoding='utf-8') as h:src=h.read()
                seen+=[(f,x) for x in re.findall(r"\b(?:ovr|OVR|J)\('([\w/]+\.json)'\)",src)]
        s.assertGreater(len(seen),100);s.assertEqual([x for x in seen if not os.path.exists(os.path.join(A.ROOT,'data','overrides',x[1]))],[])
    def test_open_rows(s):
        # 하나를 풀고 다른 하나가 새로 생기면 건수가 같아도 기준선이 알아챈다
        import baseline,contextlib,io,tempfile
        from audit_services import unverified
        s.assertEqual(sorted(unverified(['시작일','en: 회사가 쓰는 영어 꼴을 찾지 못함','라인 컬러 hex'])),['날','색·기호','이름'])
        # 같은 계통에 같은 종류의 모름을 하나 더 적거나 다른 모름으로 바꿔도 행 열쇠가 달라진다
        key=lambda *u:{k for k,_ in A.open_notes(u)}
        s.assertEqual(len(key('시작일')|key('끝난 날')),2);s.assertGreater(key('시작일','끝난 날'),key('시작일'))
        old=baseline.PATH
        with tempfile.TemporaryDirectory() as d,contextlib.redirect_stdout(io.StringIO()):
            try:
                baseline.PATH=os.path.join(d,'b.json')
                baseline._write({'audit_db':{'K265d':[1,'t']},'audit_db_rows':{'K265d s_a 날':'x'}})
                f=lambda r:baseline.check('audit_db',{'K265d':(1,'t')},True,rows={'K265d':r})
                s.assertFalse(f({'s_a 날':'x'}));s.assertTrue(f({'s_b 날':'x'}))
                # 줄어도 엄격 빌드가 멈춘다. 헐거운 기준선은 줄어든 만큼의 새 오류를 받아들인다. 엄격이 아니면 알리기만 한다
                n=lambda k,strict,**kw:baseline.check('audit_db',{'K265d':(k,'t')} if k else {},strict,**kw)
                s.assertTrue(n(0,True));s.assertFalse(n(0,False));s.assertTrue(n(2,False));s.assertFalse(n(1,True))
                s.assertFalse(n(0,True,skipped=('K265d',)))
                s.assertTrue(f({}))
            finally:baseline.PATH=old
    def test_sources(s):
        def no_why(o,_):s.row(o,s.now)['editions'][0]['why']=''
        def no_url(o,_):s.row(o,s.now)['editions'][0]['src']=['어느 회사 연표']
        def null(o,_):s.row(o,s.now)['editions'][0]['why']+=' from=null'
        def date(o,_):e=s.row(o,s.now)['editions'][0];e['from']='1999-02-03'
        def level(o,_):s.row(o,s.now).pop('_level')
        s.hit('K266a',s.now,edit=no_why);s.hit('K266a',s.now,edit=level);s.hit('K266b',s.now,edit=no_url);s.hit('K266c',s.now,edit=null);s.hit('K266d',s.now,edit=date)
    def test_line_sources(s):
        x=next(r for r in s.o0['line_mark.json']['rows'] if r.get('code'));k=s.o0['line_mark.json']['rows'].index(x)
        def bare(o,_):o['line_mark.json']['rows'][k]['code_src']='들은 말 (Yellow, follow)'   # 낱말 안의 low는 수준이 아니다
        s.hit('K266e',x['line'],edit=bare);s.hit('K266f',x['line'],edit=bare)
    def test_lock(s):
        def gone(o,lock):lock.remove(s.now)
        s.hit('K267',s.now,edit=gone)
    def test_revision_day(s):
        k,v=next(iter(s.o0['source_revisions.json']['rows'].items()))
        def cite(o,_):e=s.row(o,s.now)['editions'][0];e['src']=[f'https://ja.wikipedia.org/w/index.php?title=x&oldid={k}'];e['from']=f'[..{v["at"]}]'
        def unknown(o,_):s.row(o,s.now)['editions'][0]['src']=['https://ja.wikipedia.org/w/index.php?title=x&oldid=999999999']
        def late(o,_):s.row(o,s.now)['editions'][0]['from']=f'[..{A.day(AS_OF,5)}]'
        def by(o,_):cite(o,_);s.row(o,s.now)['editions'][0]['why']+=f' {v["at"]}판의 표에 있음'
        s.assertNotIn(s.now,[r[0] for r in s.run_(edit=by)['K268b']])
        s.hit('K268b',s.now,edit=cite);s.hit('K268a',s.now,edit=unknown);s.hit('K268c',s.now,edit=late)
        # 구간·시기별 기호 행(marks)의 날도 본다
        i=next(x['id'] for x in s.o0['services.json'] if x.get('marks'))
        def mark(o,_):s.row(o,i)['marks'][0].update(valid_from=v['at'],code_src=f'https://ja.wikipedia.org/w/index.php?title=x&oldid={k} (medium)')
        s.hit('K268b',i,edit=mark)
    def test_section_words(s):
        # 구간 애칭이 이름 표·별칭 표·master의 글 열에 남으면 건다. 띄어쓰기만 다르거나 다른 글에 섞여 있어도 건다
        word,v=next((k,x) for k,x in s.o0['service_aliases.json'].items() if isinstance(x,dict) and x.get('sections'));i=v['id'];line=v['sections'][0]['line_id']
        s.hit('K270a',i,nsql=[("update name set text=? where entity_type='line' and entity_id=? and lang='ja'",word,line)])
        s.hit('K270a',i,nsql=[("update name set text=? where entity_type='line' and entity_id=? and lang='ko'",f"노선 ({v['ko'].replace(' ','')})",line)])
        s.hit('K270a',i,nsql=[("update alias set entity_type='line' where entity_id=?",i)])
        s.hit('K270a',i,sql=[('update line_period set name_ja=? where rowid=(select min(rowid) from line_period)',word)])
        # 그 애칭이 이름이던 끝난 계통은 걸지 않지만, 그 계통이 지금도 다니는 꼴이거나 노선이 같은 글을 쓰면 건다
        past,v2=next((k,x) for k,x in s.o0['service_aliases.json'].items() if isinstance(x,dict) and x.get('sections') and s.n0.execute("select 1 from name where entity_type='service' and text=?",(k,)).fetchone())
        s.hit('K270a',v2['id'],sql=[("update service set valid_to_lo='9999-12-31' where id=?",s.n0.execute("select entity_id from name where entity_type='service' and text=?",(past,)).fetchone()[0])])
        s.hit('K270a',v2['id'],nsql=[("update name set text=? where entity_type='line' and entity_id=? and lang='ja'",past,v2['sections'][0]['line_id'])])
        def bare(o,_):o['service_aliases.json'][word].pop('kana')
        def other(o,_):o['service_aliases.json'][word]['sections'][0]['line_id']='l_yamanote_line'
        s.hit('K270b',i,edit=bare);s.hit('K270c',i,edit=other);s.hit('K270c',i,nsql=[("delete from search where entity_id=?",i)])
        # 옛 표기(alias_of)도 같은 규칙이다
        old=next(k for k,x in s.o0['service_aliases.json'].items() if isinstance(x,dict) and x.get('alias_of'))
        got=s.run_(nsql=[("update name set text=? where entity_type='line' and entity_id=? and lang='ja'",old,line)]);s.assertTrue(got['K270a'])
    def test_colour_evidence(s):
        # 문서가 색을 말로만 적어 색 이름의 값(008000)으로 옮긴 것은 쓰지 않는다. 회사가 낸 값이거나 값마다 근거가 달린 표의 값이면 그대로 둔다
        i=s.m0.execute('select service_id from service_hue order by 1').fetchone()[0]
        put=lambda src:[('update service_hue set hex=?,src=? where service_id=?','008000',src,i)]
        s.hit('K272',i,sql=put('위키백과 oldid 1 (medium)'))
        s.hit('K272',i,sql=[('update service_hue set hex=?,src=? where service_id=?','FF00FF','위키백과 oldid 1 (medium)',i)])
        for src in('https://example.co.jp/map.pdf (high)','https://ja.wikipedia.org/w/index.php?title=日本の鉄道ラインカラー一覧&oldid=1 (medium)'):s.assertEqual(s.run_(sql=put(src))['K272'],[])
    def test_naming(s):
        # 이름 규칙 K273(docs/rules/service-name.md). 단계마다 지금 다니는 계통 하나를 골라 기록이나 이름을 하나씩 망가뜨린다
        now=[x for x in s.o0['services.json'] if x.get('naming')];by=lambda f:next(x['id'] for x in now if f(x))
        n3=by(lambda x:x['naming']['step']=='3' and not x['naming'].get('prefix'));n2=by(lambda x:x['naming']['step']=='2나' and '・' not in x['ja'] and '（' in x['ja'])
        def put(i,f,v):return lambda o,_:s.row(o,i)['naming'].__setitem__(f,v)
        def cut(i,f):return lambda o,_:s.row(o,i)['naming'].pop(f)
        def ja(i,f):
            def g(o,_):x=s.row(o,i);x['ja']=f(x['ja'])
            return g
        rows=[('K273a',n3,cut(n3,'read')),('K273a',n3,put(n3,'kind',[4])),('K273a',n3,put(n3,'printed','어느 線')),('K273b',n3,put(n3,'printed','다른 노선')),('K273c',n3,cut(n3,'through')),('K273c',n3,cut(n3,'other')),('K273c',n3,ja(n3,lambda v:v.split('（')[0])),
              ('K273e',n3,ja(n3,lambda v:v.split('（')[0])),('K273d',n2,ja(n2,lambda v:'없는線（A–B）')),('K273e','s_takasaki',cut('s_takasaki','plain')),('K273g','s_shimanto_kuroshio',cut('s_shimanto_kuroshio','one_entry'))]
        def word(o,_):o['service_aliases.json'][s.row(o,n3)['ja']]={'service':n3}
        def lone(o,_):x=s.row(o,'s_wadamisaki');x['ja']='和田岬線';x['naming']['step']='2가'
        rows+=[('K273f',n3,word)]
        for k,i,e in rows:
            with s.subTest(k=k,i=i):s.hit(k,i,edit=e)
        # 구간 하나만 덮는 이름 있는 계통은 K273h가 아니다. 정식 노선의 전 구간이면 건다
        s.assertNotIn('s_wadamisaki',[r[0] for r in s.run_(edit=lone)['K273h']])
        r=s.m0.execute("select r.id,min(t.seq),max(t.seq) from route r join route_stop t on t.route_id=r.id where r.line_id='l_sakurajima_line'").fetchone();end=lambda q:s.m0.execute('select node_id from route_stop where route_id=? and seq=?',(r[0],q)).fetchone()[0]
        s.hit('K273h','s_wadamisaki',edit=lone,sql=[('update service_part set route_id=?,from_node=?,to_node=? where service_id=?',r[0],end(r[1]),end(r[2]),'s_wadamisaki')])
    def test_direction(s):
        # 삼각 분기의 한쪽 이어짐이 빠진 꼴: 4系統이 橋場町에서 尾張町 쪽으로 간 이어짐을 지운다. 반대쪽만 남아도 걸려야 한다
        s.hit('K274','s_kanazawa_tram_4',sql=[("delete from route_link where route_id='r_kanazawashinai_line_hashibacho_higashi_kanazawa' and kind='continue' and next_stop_node='n_owaricho'",)])
    def test_tram_colour(s):
        s.hit('K279','s_iyotetsu_1',sql=[("delete from service_hue where service_id='s_iyotetsu_1'",)])
    def test_branch_symbol(s):
        # 가지의 구간 행을 지우면 노선 전체의 기호가 가지까지 덮는다(阪和線 R와 東羽衣). 근거를 적은 예외를 지워도 건다
        s.hit('K276','l_hanwa_line',sql=[("delete from line_mark where line_id='l_hanwa_line' and route_id is not null",)])
        def bare(o,_):o['service_audit_ok.json']['rows']=[x for x in o['service_audit_ok.json']['rows'] if x['check']!='K276']
        s.hit('K276','l_koizumi_line',edit=bare)
    def test_unused_exception(s):
        def extra(o,_):o['service_audit_ok.json']['rows'].append({'check':'K260a','id':s.now,'key':'0','why':'시험'})
        def bare(o,_):o['service_audit_ok.json']['rows'][0]['why']=''
        s.hit('K269',s.now,edit=extra);s.assertTrue(s.run_(edit=bare)['K269'])
if __name__=='__main__':unittest.main(verbosity=0)
