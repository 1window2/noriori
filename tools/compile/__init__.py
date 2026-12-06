# -*- coding: utf-8 -*-
# tools/compile.py의 7구획 모듈. 차례대로 import해야 하므로 혼자 import하지 않는다 (tools/compile.py)
def take_bound(mod,ns,names):
    """앞 구획 모듈 mod가 실제로 묶은 이름만 ns(받는 구획의 globals())로 옮긴다.
    고리·조건 안에서만 묶이는 이름(고리 변수 등)은 한 이름 공간이던 때처럼 묶였을 때만 이어받는다"""
    for k in names:
        if hasattr(mod,k):ns[k]=getattr(mod,k)
