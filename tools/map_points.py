# -*- coding: utf-8 -*-
# 역 점이 지도에 서는 자리와 지도 자리(node.site). 컴파일(compile/c5_site.py)이 자리를 정하고 타일(gen_tiles.py)이 같은 셈으로 점을 찍는다 (ARCHITECTURE §2.6, DESIGN §7.2)
import collections,math
from lib import *
from rules import edge_insert_geo,ovr
SNAP_KM=1.0
SITE_KM=0.03   # 묶음의 점에서 이보다 멀리 그려지는 폐역은 제 자리에 점을 둔다 (gen_tiles HOOK_OFF와 같은 30 m)
def nearest(lat,lon,coords):
    """꺾은선 위 가장 가까운 자리 (km, 위도, 경도)"""
    kx=math.cos(math.radians(lat))*111.32;ky=110.57;best=None
    for p,q in zip(coords,coords[1:]):
        ax,ay=(p[0]-lon)*kx,(p[1]-lat)*ky;dx,dy=(q[0]-p[0])*kx,(q[1]-p[1])*ky
        l=dx*dx+dy*dy;t=0 if l==0 else max(0,min(1,-(ax*dx+ay*dy)/l))
        x,y=ax+t*dx,ay+t*dy;d=math.hypot(x,y)
        if best is None or d<best[0]:best=(d,lat+y/ky,lon+x/kx)
    return best
def apart(p,q):return math.hypot((p[2]-q[2])*math.cos(math.radians(p[1]))*111.32,(p[1]-q[1])*110.57)
class MapPoints:
    """완성한 master DB 하나의 역 점 자리. audit·moved를 주면 지도 점검(build/map_audit.json)에 남길 것을 거기에 더한다"""
    def __init__(self,m,audit=None,moved=None):
        self.audit=audit;self.moved=moved
        self.geo={x['edge']:x for x in load_geo()}
        self.osm={x['edge']:x for x in load('geometry') if x.get('source')=='osm'}
        self.life={}
        # 원문이 범위일 수 있어 하한·상한 칸으로 비교한다. 끝이 열려 있으면 ongoing
        for e,f,t in m.execute("select edge_id,min(valid_from_lo),max(case when valid_to='ongoing' then '9999-12-31' else valid_to_hi end) from edge_life group by 1"):self.life[e]=(f,'ongoing' if t=='9999-12-31' else t)
        self.hub={r[0] for r in m.execute('select node_id from hub_member')}
        # 역의 기간: 정차 행 전체의 처음과 끝. 원문이 범위([A..B])일 수 있어 비교는 하한·상한 칸으로 한다
        self.span={nd:(f,t) for nd,f,t in m.execute("select node_id,min(valid_from_lo),max(case when valid_to='ongoing' then '9999' else valid_to_hi end) from route_stop where is_stop=1 group by 1")}
        self.pos={r[0]:r[1:] for r in m.execute('select node_id,lat,lon from node_position where lat is not null')}
        self.at=collections.defaultdict(set)
        self.ends={}   # 칸 -> (시작 노드, 끝 노드)
        for e,a,b in m.execute('select id,from_node,to_node from edge'):self.at[a].add(e);self.at[b].add(e);self.ends[e]=(a,b)
        # 컴파일이 분기점을 끼워 나눈 칸(edge_insert)은 원본 선형에 없다. 컴파일과 같은 함수로 끼운 노드 자리에서 잘라 원래 칸과 새 칸이 각자 제 길이로 그려지게 한다.
        # 원본이 N02·지리원 선형인 칸만 끼울 수 있으므로(OSM이면 컴파일이 멈춤) 나눈 선형도 rail.pmtiles 몫이다 (11회차 D2)
        self.geo.update(edge_insert_geo(self.geo,{n_:(lo_,la_) for n_,(la_,lo_) in self.pos.items()},self.ends))
        self.lines_of=collections.defaultdict(set)
        for l,e in m.execute('select distinct line_id,edge_id from edge_attr'):self.lines_of[e].add(l)
        # 노선별 승강장 자리(platform_line)가 있는 (노드, 노선). 그 노선은 제 승강장 자리에 그리므로 일반 역 점은 나머지 노선 위에서 고른다 (14회차 핫픽스: 厚狭)
        self.pl_own={(nd,l) for nd,l in m.execute('select node_id,line_id from platform_line')}
        # 선로 원천이 없어 제자리에 두기로 적은 역(geometry_exceptions의 track·stay). 선 위로 옮기면 다른 역에 겹친다(松井田（旧）가 西松井田 위로 431 m)
        self.fixed={x['node'] for x in ovr('geometry_exceptions.json') if 'node' in x and ('track' in x['checks'] or x.get('stay'))}
        self.in_sh={nd for (nd,) in m.execute('select node_id from station_platform')}   # 환승역 배치에 든 노드 (그 역 묶음은 일반 역 점을 숨긴다)
        # 묶음의 노드 차례. 대표는 지금 역(정차 기간이 끝나지 않은 노드)을 먼저, 그다음 환승역, 그다음 사업자 표의 순서다.
        # ID는 영어 이름이라 그 순서로 고르면 회사 이름의 알파벳 순이 된다.
        # 환승역을 먼저 두면 옮긴 역(node_move)의 옛 노드가 폐지된 노면전차 등과 옛 환승역(hub_member)으로 묶여 있을 때 지금 역 대신 옛 노드가 뽑혀
        # 오늘 지도에 지금 역이 옛 자리·옛 이름표로 그려졌다(宇多津 1,055 m, 三河知立 949 m 등 8곳, 11회차 I1). 대표 점 감사는 tools/check_geometry.py(station_rep)
        oprank={o:i for i,(o,) in enumerate(m.execute('select id from operator order by rowid'))}
        rank={}
        for e,o in m.execute('select distinct edge_id,operator_id from edge_attr'):
            for nd in self.ends[e]:rank[nd]=min(rank.get(nd,len(oprank)),oprank[o])
        groups=collections.defaultdict(list);self.grp={}
        for nid,grp in m.execute('select id,group_id from node_public'):groups[grp].append(nid);self.grp[nid]=grp
        # 역 묶음 -> 좌표 있는 노드, 대표 먼저
        self.groups={g_:[x for x in sorted(v_,key=lambda x:(not self.live(x),x not in self.hub,rank.get(x,len(oprank)),x)) if x in self.pos] for g_,v_ in groups.items()}
    def live(self,nd):
        """지금 서는 노드인가"""
        return self.span.get(nd,(None,''))[1]=='9999'
    def on_line(self,nodes,lat,lon):
        """역 하나의 선 위 위치 (위도, 경도, OSM 선 위인가). 환승역은 노선마다 역 좌표를 그 노선 위로 옮긴 뒤 가운데 있는 점을 고른다.
        평균을 내면 선 사이 빈 곳에 떠 보이고, 가까운 선 하나를 고르면 큰 역에서 한쪽으로 쏠린다"""
        geo,osm,life,pos=self.geo,self.osm,self.life,self.pos
        # 옮긴 역(野内와 野内（旧）)처럼 한 묶음에 지금 역과 옛 역이 함께 있으면 지금 역 자리에 그린다. 옛 역 선이 지금 선과 겹치면 옛 자리로 튄다
        hid_=any(n in self.in_sh for n in nodes)
        now=[n for n in nodes if self.live(n)]
        if now:nodes=now;lat,lon=pos[nodes[0]] if nodes[0] in pos else (lat,lon)
        if nodes[0] in self.fixed and nodes[0] in pos:return (*pos[nodes[0]],False)
        # 칸·노선 모음(set)은 문자열 해시 차례라 실행마다 돈다. 아래 합(sum)의 더하는 차례가 바뀌면 반올림 경계에서 고르는 점이 달라져 rail.pmtiles가 흔들렸다(忠節). 정렬해 돈다 (10-2회차)
        edges=[(n,e) for n in nodes if n in pos for e in sorted(self.at[n]) if e in geo or e in osm]
        cur=[x for x in edges if life.get(x[1],(None,None))[1]=='ongoing']
        # 지금 역이 없으면 옛 칸도 후보다. 폐역에 지금 칸이 하나라도 닿는다고 지금 칸만 보면 제 옛 선로를 두고 옆의 지금 선로에 섰다(仙台（旧） 178 m)
        use=(cur or edges) if now else edges
        per={};per_all={};kes=collections.defaultdict(list);kea=collections.defaultdict(list)
        for n,e in use:
            hit=nearest(*pos[n],(geo.get(e) or osm[e])['coords'])+(e in osm,)
            # 같은 노선에 묶음의 여러 노드가 있으면(土居下와 土居下（仮）) 대표 노드의 자리를 쓴다
            # 노선마다 N02·지리원 선 쪽과 OSM 선 쪽을 따로 둔다. 하나로 두면 더 가까운 OSM 칸이 그 노선의 N02 칸 후보를 지운다 (폐선 역: N05 칸과 OSM 칸 사이)
            for l in sorted(self.lines_of[e]):
                k_=(l,e in osm)
                kea[k_].append((n,e))
                if (n,l) not in self.pl_own:kes[k_].append((n,e))
                for d_ in ((per_all,) if (n,l) in self.pl_own else (per,per_all)):
                    if k_ not in d_ or (n==nodes[0])>(d_[k_][4]==nodes[0]) or ((n==nodes[0])==(d_[k_][4]==nodes[0]) and hit<d_[k_][:4]):d_[k_]=hit+(n,e)
        def pick_(pp_):
            near_=[p for p in pp_.values() if p[0]<=SNAP_KM]
            # N02·지리원 선이 가까이 있으면 그 선 위에서만 고른다. OSM 선 위 점은 ODbL 파일(rail-osm)로 가므로, OSM 선만 있는 역만 OSM 선에 그린다 (11회차 ODbL 분리)
            if any(not p[3] for p in near_):near_=[p for p in near_ if not p[3]]
            # 같은 칸을 이어받은 전신·후신 노선(伊田線과 平成筑豊鉄道伊田線)은 한 표다. 노선마다 세면 한 선로가 두 표를 가져 역 점을 제 쪽으로 끌어간다(直方 140 m).
            # 거리로 합치지는 않는다: 여러 노선이 만나는 옛 전차 교차점은 서로 다른 칸이라 표가 그대로 남는다(寺田町·川口町 등)
            return list({p[5]:p for p in near_}.values())
        near=pick_(per_all)
        # 노선별 승강장 자리(pl_own)가 있는 노선은 그 자리에 따로 선 끝을 잇는다. 모든 노선을 보고 고른 역 점에서 자리 없이 지나가는 지금 노선(그 노드에 지금 칸 둘 이상)의
        # 선로가 50 m 넘게 떨어지면 그 노선에는 제 점이 없어 보인다(厚狭 山陽新幹線 52 m). 그때만 자리 없는 노선만으로 다시 고른다 (14회차 핫픽스).
        # 그렇게 고른 점에서 이번에는 자리 있는 지나는 노선이 50 m 넘게 떨어지면(厚狭: 두 선로가 52 m 떨어져 어느 한 선 위 점도 둘을 다 50 m 안에 두지 못함)
        # 기본 점·다시 고른 점·노드 좌표 가운데 지나는 노선들에서 가장 먼 거리가 가장 작은 점을 쓴다. 환승역 배치가 대신 그리는 역 묶음(숨긴 역 점)과 그 역에서 끝나는 노선은 보지 않는다
        def thru(kk_):return [k_ for k_ in kk_ if not k_[1] and now and cur and max(collections.Counter(n for n,_ in kk_[k_]).values(),default=0)>=2]
        thru_=thru(kes);thru_all=thru(kea)
        def far_(y_,x_,ks_,src_):return max((min(nearest(y_,x_,(geo.get(e) or osm[e])['coords'])[0] for _,e in src_[k_]) for k_ in ks_),default=0)
        def mid_(nn_):return min(nn_,key=lambda p:(round(sum(apart(p,q) for q in nn_),3),apart(p,(0,lat,lon))))
        if near and thru_ and len(per)<len(per_all) and not hid_:
            y0_,x0_=mid_(near)[1:3]
            if far_(y0_,x0_,thru_,kes)>0.05:
                near2_=pick_(per)
                if near2_:
                    y1_,x1_=mid_(near2_)[1:3]
                    if far_(y1_,x1_,thru_all,kea)<=0.05:near=near2_
                    else:
                        c_=min(((far_(y0_,x0_,thru_all,kea),0),(far_(y1_,x1_,thru_all,kea),1),(far_(lat,lon,thru_all,kea),2)))
                        if c_[1]==1:near=near2_
                        elif c_[1]==2:near=[(0.0,lat,lon,False,nodes[0],None)]
        if not near:
            if self.audit is not None:self.audit['station_off_line'].append(dict(nodes=sorted(nodes),nearest_km=round(min((p[0] for p in per_all.values()),default=-1),3)))
            return lat,lon,False
        here=(0,lat,lon)
        d,y,x,on_osm,*_=min(near,key=lambda p:(round(sum(apart(p,q) for q in near),3),apart(p,here)))
        mv=apart((0,y,x),here)
        if len(nodes)==1 and not self.live(nodes[0]) and not on_osm:y,x=self.in_order(nodes[0],y,x)
        if self.moved is not None:self.moved.append(mv)
        if mv>0.3 and self.audit is not None:self.audit['station_moved_far'].append(dict(nodes=sorted(nodes),moved_km=round(mv,3)))
        return round(y,6),round(x,6),on_osm
    def in_order(self,nd,y,x):
        """옛 역 점의 순서. 새 역과 옛 역을 잇는 칸 위에서 옛 역 점이 새 역 점을 지나쳐 서면(옛 선형이 없어 지금 선에 옮긴 자리: 一の鳥居（旧） 34 m) 그 칸의 제 쪽 끝에 둔다"""
        for e in sorted(self.at[nd]):
            a,b=self.ends[e];o=b if a==nd else a
            if e not in self.geo or o==nd or o not in self.pos or not self.live(o) or o in self.in_sh or self.grp.get(o)!=self.grp.get(nd):continue
            c=self.geo[e]['coords'];c=c if a==nd else c[::-1]
            oy,ox,_=self.on_line([o],*self.pos[o])
            def along(la,lo):
                h=nearest(la,lo,c);s=0
                for p,q in zip(c,c[1:]):
                    k=nearest(h[1],h[2],(p,q))
                    if k[0]<1e-5:return s+apart((0,p[1],p[0]),(0,h[1],h[2]))
                    s+=apart((0,p[1],p[0]),(0,q[1],q[0]))
                return s
            if nearest(oy,ox,c)[0]<.002 and along(oy,ox)<along(y,x):y,x=c[0][1],c[0][0]
        return y,x
    def sites(self):
        """묶음의 점에 함께 그리면 안 되는 폐역 [자리의 노드들(대표 먼저)]. 묶음 점(지금 역, 없으면 대표 노드의 자리)에서 30 m 넘게 떨어져 그려지는 폐역이고,
        서로 30 m 안의 옛 자리는 한 자리다. 환승역 배치에 든 노드는 제 승강장 점이 있으므로 두지 않는다. 배치가 있는 묶음에서 배치에 없는 폐역은
        컴파일이 떨어진 옛 자리라 뺀 것(c4_write)이라 모두 제 자리다"""
        out=[]
        for g_,members in sorted(self.groups.items()):
            if len(members)<2:continue
            placed=any(x in self.in_sh for x in members)
            dot=None if placed else (0,*self.on_line(members,*self.pos[members[0]])[:2]);far=[]
            for nd in members if placed else members[1:]:
                if nd in self.in_sh or self.live(nd) or nd not in self.span:continue
                q=(0,*self.on_line([nd],*self.pos[nd])[:2])
                if dot and apart(q,dot)<=SITE_KM:continue
                same=next((ns_ for c_,ns_ in far if apart(q,c_)<=SITE_KM),None)
                if same is None:far.append((q,[nd]))
                else:same.append(nd)
            out+=[ns_ for _,ns_ in far]
        return sorted(out)
