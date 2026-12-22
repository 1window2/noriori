# tools/dev: 손으로 돌리는 도구

`tools/all.sh`가 부르는 것은 `entity_diff.py`와 `regression/run.py`뿐입니다. 나머지는 조사·대조·화면 시험 때 사람이 직접 돌립니다. 쓰는 법은 파일 첫머리에 있습니다.

| 도구 | 쓰임 |
|---|---|
| `regression/run.py`, `regression/cases.json` | 전수 대조 지적의 회귀 사례를 빌드 DB에서 다시 확인(all.sh 마지막 단계, 엄격 빌드에서 남음 0이어야 함). 사례표에는 지금 지켜야 하는 판정만 둔다: 같은 판정은 `same_as`로 합치고 규칙상 정상으로 닫은 사례는 `docs/research/regression-cases-archive.json`으로 옮긴다 |
| `entity_diff.py` | 판 사이에 사유 없이 빠진 역·노선·계통·사업자·이름 찾기(all.sh가 기준 판과 비교). 두 빌드를 손으로 견줄 때도 씀 |
| `build_diff.py` | 직전 빌드와 새 빌드의 ID·기간·이름·화면 글 전수 대조. 커밋 전에 의도한 변화만 남았는지 봄 |
| `symbol_diff.py` | 앞 판에서 보이던 노선 기호가 새 판에서 사라졌는지 칸·날마다 두 DB를 맞대 봄. 계통을 빼거나 나누거나 기호를 옮긴 판에서 돌림 |
| `check_reverts.py` | 갈래를 합친 뒤 최근 커밋의 변경이 되돌려지지 않았는지 봄 |
| `tour.sh` | 시뮬레이터·에뮬레이터에서 순회 시험(integration_test)을 돌리며 화면 갈무리 |
| `sim_clipboard.sh` | 맥 클립보드를 iOS 시뮬레이터로 넘김(한글·가나 입력 시험) |
| `screen_check.py` | 선택기 화면 렌더 결과(audit_render_test JSON) 전수 검사 |
| `stitch_mock.py` | 같은 노선 이어 그리기 A안(DESIGN §8.3)의 기준 구현. 목업 만들 때 씀 |
| `apply_km_research.py` | 조사로 확정한 역 km를 칸 km 보정 행으로 바꿈 |
| `km_era.py` | 국철·JR 시대 km 표(`data/overrides/km_era.json`) 다시 만듦 |
| `freight_hidden.py` | 화물 전용 구간 표를 컴파일 단계 보정 행으로 펼침 |
| `line_colors.py` | 노선·운행 계통 식별 색의 Wikidata 사본 받기(`--fetch`), 사본으로 `data/overrides/line_color.json`의 `by: wikidata` 행 다시 만들기와 `services.json`의 빈 색 채우기(`--write`), 수집 결과 파일의 색·기호·꼴 칸 미리 검사(`--check`) |
| `kanji_readings.py` | 한자별 읽기 표(`data/overrides/kanji_readings.json`) 다시 만듦 |
| `platforms.py` | 환승역 승강장 자리(`data/overrides/platforms/n05.yaml`)를 N05에서 고름 |
| `n05_closed.py`, `n05_fill.py` | 선 없는 폐선 구간의 경로를 N05와 대조·보충 |
| `n05_sample.py` | N05 손 대조 표(`n05_fix.json`)와 빌드 DB를 무작위 표본으로 대조 |
| `tram_systems_parse.py` | 위키 東京都電車 계통표에서 `data/overrides/tram_systems.json` 후보를 뽑음 |
| `geo_qa.py` | 현행 N02 선형을 OSM 경로와 겹쳐 보는 로컬 QA |

`tools/` 바로 아래의 손 도구: `n05_reloc_find.py`(N05 폐지 선로 가운데 DB 선형과 떨어진 토막을 `data/candidates/reloc_cand.json`으로), `n05_reloc_cand.py`(그 후보 보기).
