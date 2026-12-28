# -*- coding: utf-8 -*-
# data/source를 컴파일해 build/master.sqlite, build/names.sqlite, build/report.json을 만든다
# 일은 tools/compile/ 아래 8구획 모듈이 한다. import 차례가 실행 차례다: 모듈 본문이 import될 때 한 번 돈다.
# 구획이 앞 구획에서 받는 이름은 모듈 머리의 from … import 목록이다 (DESIGN §2.12)
# 컴파일은 나무위키 표(data/imports, 로컬에만 있음)를 읽지 않는다: ko.use_namuwiki()를 부르지 않는다 (imports가 있는 로컬과 없는 CI의 결과가 같아야 한다. A13)
import sys,os
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
import compile.c1_overrides  # 보정 읽기·사건 재생·영업 행·정차·노드 나누기·분모 단위
import compile.c2_hubs       # 같은 역 묶음·환승 쌍·hub
import compile.c3_links      # 선로 연결·시기별 끝 역·연결 행
import compile.c4_write      # 검사와 master.sqlite 표
import compile.c5_period     # 재설계 표·line_period
import compile.c5_number     # 역 번호
import compile.c5_train      # 이름 있는 열차·직통 띠
import compile.c5_color      # 노선 색 결과 표, master 커밋
import compile.c5_site       # 지도 자리(node.site)
import compile.c6_names      # 이름 정리와 names.sqlite
import compile.c7_report     # 참조 검사·보고서·멈춤·바꿔치기
