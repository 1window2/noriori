# -*- coding: utf-8 -*-
"""N05(国土数値情報 鉄道時系列データ) 역 기록의 해를 읽는 규칙.

999는 「모름」, 9999는 「지금까지」다. 999를 숫자로 견주면 999 >= 1950이 거짓이라 끝 해를 모르는 역이
「1950년 전에 끝난 역」으로 버려진다(北中 1950–999, 生の松原 1961–999가 그렇게 감사에서 샜다, 2026-12-28).
범위를 가르는 감사는 모두 scope를 쓰고, 'unknown'은 버리지 않는다: 노드·열람 전용·수록 규칙·판정표(missing_reviewed.json)
가운데 하나로 갈라야 하고 아니면 오류다(audit_ext K100a)."""
UNKNOWN=999;OPEN=9999
def last_year(ye):
    """끝 해. 모르면 None"""
    return None if ye in (None,'',UNKNOWN,str(UNKNOWN)) else int(ye)
def scope(yb,ye,floor=1950):
    """기록이 floor 해 뒤에 걸치는가: in(걸침)·before(그 전에 끝남)·unknown(시작도 끝도 모름)"""
    y0=None if yb in (None,'',UNKNOWN,str(UNKNOWN)) else int(yb);y1=last_year(ye)
    if y1 is not None:return 'in' if y1>=floor else 'before'
    if y0 is not None and y0>=floor:return 'in'
    return 'unknown'
