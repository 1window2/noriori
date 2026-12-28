# -*- coding: utf-8 -*-
# compile 구획 5-3: 지도 자리(node.site). 옮긴 역의 옛 노드는 새 역과 한 묶음(group_id)이라 묶음마다 점을 하나만 찍으면 옛 자리에 점이 없고 옛 선로 끝이 빈 채 남는다.
# 묶음의 점에서 30 m 넘게 떨어져 그려지는 폐역에 자리 번호를 따로 준다. 타일은 그 노드의 점을 제 자리에 찍고 g에 이 번호를 넣으며, 앱은 지도 표시만 이 번호로 센다.
# 묶음은 그대로다: 길찾기·열차 정차·방문 역 수·기록 묶기는 group_id를 본다 (ARCHITECTURE §2.6, DESIGN §7.2)
import sqlite3
from map_points import MapPoints
from compile.c1_overrides import _nopatch
from compile.c4_write import mp
if not _nopatch:   # 생성 중 컴파일은 선형이 아직 없고 타일도 만들지 않는다
    _db=sqlite3.connect(mp)
    _sites=MapPoints(_db).sites()
    # 번호는 묶음 번호 뒤에서 시작해 자리의 대표 노드 ID 차례다. 묶음 번호와 겹치지 않는다
    _first=_db.execute('select max(n) from station_group').fetchone()[0]+1
    _db.executemany('update node set site=? where id=?',[(_first+i_,n_) for i_,ns_ in enumerate(_sites) for n_ in ns_])
    _db.commit();_db.close()
    print('지도 자리: 떨어진 옛 자리',len(_sites),'노드',sum(map(len,_sites)))
