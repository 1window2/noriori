# 10회차 W5: 결정 3-8a로 지운 개업 사업자 손 행 (2026-12-05)

개업 사건의 사업자 규칙(`tools/compile.py` 「개업 사건의 사업자 규칙」)에 사건 재생 중의 소급을 더했다: 개업 사건이 연 칸을 처음 넘기는 이관의 from 사업자가 그 개업의 사업자다(결정 3-8a). 노선 단위 규칙은 노선의 한 구간만 넘긴 이관(大阪メトロ中央線·南港ポートタウン線 2005 大阪港トランスポートシステム → 大阪市交通局, 北総線 1988 住宅・都市整備公団 → 北総開発鉄道)을 그 노선의 모든 앞 개업에 걸어, 손 행으로 고쳐 왔다. 소급 규칙이 그 값을 그대로 내므로 아래 9행은 쓰이지 않는 행(`events_fix_operator_rule`)이 되어 지웠다. 결과 DB의 `edge_attr`는 그대로다.

| 노선 | 개업 사건 | 손 값 | 노선 단위 값(전) | 소급 값(이관) |
|---|---|---|---|---|
| `l_hokuso_line` | 1979-03-09 n_shin_kamagaya_hokuso..n_komuro | `o_hokuso_kaihatsu_railway` | 住宅・都市整備公団(1988) | 北総開発鉄道(2004 → 北総鉄道) |
| `l_osaka_metro_chuo_line` | 1961-12-11 | `o_osaka_municipal_transportation_bureau` | 大阪港トランスポートシステム(2005) | 大阪市交通局(2018 → 大阪メトロ) |
| `l_osaka_metro_chuo_line` | 1964-10-31 | `o_osaka_municipal_transportation_bureau` | 大阪港トランスポートシステム(2005) | 大阪市交通局(2018 → 大阪メトロ) |
| `l_osaka_metro_chuo_line` | 1969-12-06 | `o_osaka_municipal_transportation_bureau` | 大阪港トランスポートシステム(2005) | 大阪市交通局(2018 → 大阪メトロ) |
| `l_osaka_metro_chuo_line` | 1967-09-30 | `o_osaka_municipal_transportation_bureau` | 大阪港トランスポートシステム(2005) | 大阪市交通局(2018 → 大阪メトロ) |
| `l_osaka_metro_chuo_line` | 1968-07-29 | `o_osaka_municipal_transportation_bureau` | 大阪港トランスポートシステム(2005) | 大阪市交通局(2018 → 大阪メトロ) |
| `l_osaka_metro_chuo_line` | 1985-04-05 | `o_osaka_municipal_transportation_bureau` | 大阪港トランスポートシステム(2005) | 大阪市交通局(2018 → 大阪メトロ) |
| `l_nanko_port_town_line` | 1981-03-16 | `o_osaka_municipal_transportation_bureau` | 大阪港トランスポートシステム(2005) | 大阪市交通局(2018 → 大阪メトロ) |
| `l_osaka_metro_chuo_line` | 1969-07-01 | `o_osaka_municipal_transportation_bureau` | 大阪港トランスポートシステム(2005) | 大阪市交通局(2018 → 大阪メトロ) |

- 1969-07-01 中央線 행은 사업자 칸만 뺐다. 날짜(1964-10-31)·구간(阿波座–本町（仮）) 고침과 그 근거는 그대로 남는다.
- 남는 손 행: 北総線 1979-03-09 北初富–新鎌ヶ谷(계통 칸, 1992 폐지)은 어떤 이관도 넘기지 않고 닫혀 노선 단위 값(住宅・都市整備公団)이 틀리므로 손 행 그대로다.
- 소급이 손 행 없이 바꾼 개업 사건은 0(빌드 경고 `open_operator_retro`의 9행은 모두 위 행이 닿던 사건). 앞 작업자의 「구간 겹침」 시험(원천 칸 최단 경로로 견주기)은 계통 전용 칸·지선 칸으로 적힌 이관에서 北勢線 이관 사슬을 끊고 伊賀線·小名浜臨港鉄道 사업자 시대 이름을 지웠다. 재생 중 소급은 칸 범위가 컴파일과 같아 그런 차이가 없다.

## 지운 행 원문

```json
{
 "removed": [
  {
   "why": "北総線: 1979-03-09 개업 구간의 당시 사업자는 北総開発鉄道 (위키 北総鉄道 110993753). 지금은 北総鉄道",
   "match": {
    "date": "1979-03-09",
    "type": "open",
    "line": "l_hokuso_line",
    "edges": [
     "n_shin_kamagaya_hokuso..n_komuro"
    ]
   },
   "set": {
    "operator": "o_hokuso_kaihatsu_railway"
   }
  },
  {
   "why": "Osaka Metro: 1961-12-11 개업 구간의 당시 사업자는 大阪市交通局 (위키 Osaka Metro御堂筋線 111315085 외 각 선). 지금은 大阪市高速電気軌道",
   "match": {
    "date": "1961-12-11",
    "type": "open",
    "line": "l_osaka_metro_chuo_line"
   },
   "set": {
    "operator": "o_osaka_municipal_transportation_bureau"
   }
  },
  {
   "why": "Osaka Metro: 1964-10-31 개업 구간의 당시 사업자는 大阪市交通局 (위키 Osaka Metro御堂筋線 111315085 외 각 선). 지금은 大阪市高速電気軌道",
   "match": {
    "date": "1964-10-31",
    "type": "open",
    "line": "l_osaka_metro_chuo_line"
   },
   "set": {
    "operator": "o_osaka_municipal_transportation_bureau"
   }
  },
  {
   "why": "Osaka Metro: 1969-12-06 개업 구간의 당시 사업자는 大阪市交通局 (위키 Osaka Metro御堂筋線 111315085 외 각 선). 지금은 大阪市高速電気軌道",
   "match": {
    "date": "1969-12-06",
    "type": "open",
    "line": "l_osaka_metro_chuo_line"
   },
   "set": {
    "operator": "o_osaka_municipal_transportation_bureau"
   }
  },
  {
   "why": "Osaka Metro: 1967-09-30 개업 구간의 당시 사업자는 大阪市交通局 (위키 Osaka Metro御堂筋線 111315085 외 각 선). 지금은 大阪市高速電気軌道",
   "match": {
    "date": "1967-09-30",
    "type": "open",
    "line": "l_osaka_metro_chuo_line"
   },
   "set": {
    "operator": "o_osaka_municipal_transportation_bureau"
   }
  },
  {
   "why": "Osaka Metro: 1968-07-29 개업 구간의 당시 사업자는 大阪市交通局 (위키 Osaka Metro御堂筋線 111315085 외 각 선). 지금은 大阪市高速電気軌道",
   "match": {
    "date": "1968-07-29",
    "type": "open",
    "line": "l_osaka_metro_chuo_line"
   },
   "set": {
    "operator": "o_osaka_municipal_transportation_bureau"
   }
  },
  {
   "why": "Osaka Metro: 1985-04-05 개업 구간의 당시 사업자는 大阪市交通局 (위키 Osaka Metro御堂筋線 111315085 외 각 선). 지금은 大阪市高速電気軌道",
   "match": {
    "date": "1985-04-05",
    "type": "open",
    "line": "l_osaka_metro_chuo_line"
   },
   "set": {
    "operator": "o_osaka_municipal_transportation_bureau"
   }
  },
  {
   "why": "Osaka Metro: 1981-03-16 개업 구간의 당시 사업자는 大阪市交通局 (위키 Osaka Metro御堂筋線 111315085 외 각 선). 지금은 大阪市高速電気軌道",
   "match": {
    "date": "1981-03-16",
    "type": "open",
    "line": "l_nanko_port_town_line"
   },
   "set": {
    "operator": "o_osaka_municipal_transportation_bureau"
   }
  }
 ],
 "operator_dropped_from": [
  {
   "why": "Osaka Metro: 1969-07-01 개업 구간의 당시 사업자는 大阪市交通局 (위키 Osaka Metro御堂筋線 111315085 외 각 선). 지금은 大阪市高速電気軌道 / Osaka Metro中央線 阿波座–本町（仮） 개업 1964-10-31: 日本国有鉄道『停車場一覧』(1966-03, https://dl.ndl.go.jp/pid/1873236) 大阪市 4号線 「阿波座 5.9 / (本町) 6.8」(높음), 위키 Osaka Metro中央線 rev111464199 「1964年10月31日：弁天町駅 - 本町駅（仮）間（3.7 km）が開業」(중간). 생성 사건(표 값 阿波座～本町 1969-07-01)을 阿波座–本町（仮） 칸으로 좁히고 날짜를 고침 (근거 탐색 station_a b6a:hommachi_kari) (W4 F2 2026-11-12)",
   "match": {
    "date": "1969-07-01",
    "type": "open",
    "line": "l_osaka_metro_chuo_line"
   },
   "set": {
    "operator": "o_osaka_municipal_transportation_bureau",
    "date": "1964-10-31",
    "edges": [
     "n_awaza..n_hommachi_old"
    ]
   }
  }
 ]
}
```
