# noriori 아키텍처 v0.13

> 작성일: 2026-11-01 · 갱신: 2026-12-08 · 상태: 작업 중(10회차 머지 ff5c649f 반영, 10-2회차 진행 중). DESIGN과 함께 동결합니다 (DESIGN §17 동결). 기능과 규칙은 [DESIGN.md](DESIGN.md), 구조와 저장 스키마는 이 문서가 기준입니다. 같은 내용을 두 곳에 쓰지 않습니다. 이 문서에서 `DESIGN §x`가 아닌 `§x`는 이 문서의 절입니다(표의 「DESIGN 근거」 칸은 DESIGN의 절). 구현 판정은 감사·회귀 대조·시험이 합니다(2026-11-05까지의 추적표 spec-trace는 git 기록에 있음). 회차 색인과 결정 경위는 [research/README.md](research/README.md)에 있습니다. 변경 이력은 git 기록에 있습니다

## 0. 요약

- **앱이 곧 제품입니다.** 기록, 지도, 통계, 백업은 모두 기기 안에서 끝납니다.
- **저장은 2개뿐입니다.** 쓰기 가능한 `user.sqlite` 하나와, 통째로 교체하는 읽기 전용 **데이터 팩**(master, names, rail, rail-osm, base, 글리프)입니다.
- **사용자가 입력한 값이 원본이고, 나머지는 전부 입력과 데이터 팩에서 다시 계산합니다.**
- **프론트엔드는 Flutter**이고 지도는 MapLibre 네이티브입니다. 규칙은 순수 Dart 패키지 `noriori_core`에 둡니다.
- **서버는 v1.0 범위 밖입니다.** 나중에 붙일 수 있게 최소한만 준비합니다 (§5).

```
 ┌───────────── 데이터 백엔드 (빌드 타임) ─────────────┐
 │ data/source → compile.py → master, names            │
 │             → gen_tiles.py → rail, rail-osm.pmtiles │
 └───────────────────────┬─────────────────────────────┘
                         │ 앱에 포함. 내려받기는 P1
                         ▼
 ┌──────────────────── 앱 (Flutter) ───────────────────┐
 │ UI 격리    지도 · 기록(역 선택기) · 통계 · 설정     │
 │            선로망 그래프, 해석 (작업 격리는 §0.2)   │
 │ core       날짜, 경로, 상태표, 완주 계산 (순수)     │
 │ store      user.sqlite + 데이터 팩(읽기 전용)       │
 └─────────────────────────────────────────────────────┘
```

### 0.1 불변식

깨지면 제품이 실패하는 것들입니다. 모든 설계와 시험은 이것을 지키기 위해 있습니다.

| 번호 | 불변식 |
|---|---|
| 1 | 사용자가 지우지 않은 기록은 업데이트, 데이터 교체, 복원, 강제 종료 뒤에도 남습니다 |
| 2 | 해석할 수 없게 된 기록도 버리지 않고 `확인 필요`로 보여 줍니다 |
| 3 | 완주율은 유효 기록, 데이터 팩, 기준, 승계 설정만으로 정해집니다. 분자는 분모의 부분집합이고, 전 구간을 탔을 때만 100%입니다 |
| 4 | 한 세션은 데이터 팩 하나로 동작합니다 |
| 5 | 원본과 캐시는 어긋나지 않습니다 |
| 6 | 1인이 끝까지 유지할 수 있습니다 |

**복잡도 규칙**: 평범한 CRUD를 넘는 메커니즘은 어느 불변식 때문에 필요한지 대지 못하면 넣지 않습니다. "오래 걸릴 것 같다"는 측정한 뒤에만 근거가 됩니다.

### 0.2 측정으로 정한 것 (2026-11-01, 이 맥의 파이썬과 SQLite. 폰 측정이 아닙니다)

| 질문 | 실측 | 결정 |
|---|---|---|
| 전체 재해석이 오래 걸리나 | 그래프 적재 0.15초. 기록 5,000건 펼치기 0.29초 + 쓰기 0.08초, 2만 건 1.19초 + 0.31초 | 배경 빌드 불필요. 시작할 때 한 번에 |
| 통계 캐시가 필요한가 | 기록 2만 건에서 탄 단위 조회 23.6ms, 3기준 판정 19ms. 복합 인덱스 기준 | 캐시 없음. 판정은 순수 함수 |
| 지도용 탄 구간 집합 | 5,000건 3.0ms, 2만 건 9.5ms | 캐시 없이 SQL |
| 캐시가 파일을 키우나 | 5,000건(25구간) 11.9MB, 2만 건 47.6MB. 문자열 키 기준 | 한 파일로 충분. 정수 키로 더 줄임 |

**실기기 측정** (2026-11-02. 중급 Android 실기기(Android 12), 프로파일 빌드, 기록 없음. 3회)

| 항목 | 실측 | 판단 |
|---|---|---|
| 재시작 첫 화면 | 537~559ms | 예산 1.5초 안 |
| 재시작 지도 준비 (`StartReady`까지) | 846~876ms | 같음. 이 가운데 선로망 읽기 668~696ms, 색인 29~37ms |
| 첫 실행 (팩 복사 포함) | 2.49초 | 설치 뒤 한 번 |

선로망 읽기의 쿼리는 DB 격리에서 돌고 그동안 화면은 시작 화면이므로 시작 쪽에는 **작업 격리를 아직 만들지 않습니다.** 복잡도 규칙대로 기록이 많을 때 재서 예산을 넘으면 넣습니다. 13회차(2026-12-18) 실측에서 선로망 변환은 0.5초 미만, 가장 긴 단일 작업은 130ms 미만이라 변환을 격리로 옮기는 일은 하지 않기로 닫았습니다. 60fps는 아직 재지 않았습니다(실기기 확인은 출시 뒤, [TODO.md](TODO.md)). 저장 반영 시간은 §2.6에 있습니다.

9회차 점검(2026-12-03)에서 측정 없이도 분명한 것만 줄였습니다. 이 표의 수치는 그 전 값이고 실기기에서 다시 재지 않았습니다.

- 이름표는 시작할 때 지금 언어 1벌만 읽고, 다른 언어는 설정에서 고를 때 읽습니다. 읽은 뒤에 문구와 이름을 함께 바꿉니다.
- 원본과 캐시 쓰기는 100행씩 batch로 보냅니다(저장·가져오기·병합·전체 재해석 모두. 트랜잭션은 그대로 하나). 전체 재해석은 캐시 표를 한 번 비운 뒤 기록마다 다시 지우지 않습니다. 지금 시각(`updated_at`)은 행마다 묻지 않고 표마다 한 번에 읽습니다. 묶음 사이에서 화면이 한 번씩 돌아 진행 표시가 멈추지 않습니다.
- 노선 화면(`SessionScreenBuilder`)은 계통의 연결 표를 계통마다 한 번만 읽습니다(그날·오늘·날짜 모름 화면이 함께 씀). 팩에 그 표·열이 있는지 묻는 답은 세션에 한 번만 읽어 둡니다(`PackReader`). 화면 결과는 전 노선 1,232개 × 날짜 4개에서 고치기 전과 같습니다.
- CSV 가져오기 저장은 모든 행의 역 이름을 한 번에 읽습니다(`PackReader.nodeNamesFor`).
- 지도는 층마다 마지막으로 보낸 필터·보임 값을 기억해 달라진 것만 플랫폼에 보냅니다(`LayerMemo`). 갱신 도중 예외가 나도 다음 갱신이 이어집니다.
- 이어 그리기의 반복 한도(그 노선 계통들의 같은 노선 연결 수에 여유를 더한 값. 반복 1번이 연결 1개를 씀)와 단순 경로 한도(64개)에 닿으면 `LimitWatch`가 남기고 개발 중에는 멈춥니다. 실제 판의 전 노선이 닿지 않는 것을 시험이 봅니다. 선택기가 고른 역으로 목록을 옮기는 다가가기 한도(12번)도 같습니다.
- 선택기의 줄 다시 읽기(`_refresh`)는 서로 기대지 않는 이름 읽기를 한꺼번에 보내고, 끝난 연결의 상대 역 이름은 한 문장으로 읽습니다(`nodeNamesFor`). 화면 상태는 앱 팩의 전 노선 1,208개 × 4(한국어 오늘·날짜 모름·1975-06-15, 일본어 날짜 모름)에서 고치기 전과 같습니다.
- 기간 행 표(구간 소속·수명·단위)는 팩을 만든 차례(`ORDER BY rowid`)로 읽습니다. 기간의 처음·끝 행(마지막 회사, 폐지 소식의 노선, 날짜 모름 내보내기의 회사)은 표의 첫·마지막 행이 아니라 `Network.attrAtEnd`가 기간으로 고릅니다. 한 구간 안의 행이 기간 순인 것은 실제 판 시험이 봅니다.
- 통계의 이번 달 새 거리와 연도별 숫자는 provider(`stats_controller.dart`)가 입력이 바뀔 때만 다시 구합니다.
- CSV 가져오기의 풀기·해석·경로 맞추기는 `Isolate.run`으로 작업 격리에서 돕니다. 선로망과 이름표는 보낼 때 복사됩니다(이 맥에서 30~60ms, 3,040행 경로 맞추기 210~300ms. 폰 측정이 아닙니다).

## 1. 저장소 구조

단일 저장소이고 Dart는 pub workspace로 묶습니다.

```
noriori/
├─ apps/noriori/            Flutter 앱
├─ packages/
│  ├─ noriori_core/         순수 Dart. 규칙과 타입. I/O와 Flutter 금지
│  └─ noriori_store/        drift. DB, 쿼리, 변경 적용, 데이터 팩 선택
├─ tools/                   데이터 파이프라인과 검사. tools/dev는 로컬 점검용
├─ data/                    원본(source), 손 보정(overrides), 원천(imports, git 제외)
├─ build/                   데이터 산출물 (git 제외)
├─ docs/                    명세, 연구 기록(research/README.md가 회차 색인)
└─ .github/workflows/
```

**의존 방향**: `apps → store → core`. 역방향 import, core의 I/O, 기능끼리의 직접 import, 화면의 저장소 접근은 `tools/check_boundaries.py`가 CI에서 막습니다.

## 2. 프론트엔드

### 2.1 스택

| 영역 | 선택 | 이유 |
|---|---|---|
| UI | Flutter stable (로컬 3.47.1) | 한 코드로 Android, iOS. 웹뷰 없음 |
| 지도 | `maplibre_gl` + 로컬 PMTiles | 네이티브 렌더링 |
| DB | `drift` + SQLite | 타입 있는 쿼리, 백그라운드 연결, 마이그레이션 |
| 상태 | Riverpod | 의존을 화면과 분리, 테스트에서 교체 쉬움 |
| 라우팅 | `go_router` | 탭별 스택 유지 |
| 다국어 | `slang` | 키를 컴파일 시 검사 |
| 차트 | 자체 위젯 | 패키지를 쓰지 않음. `years_screen`, `activity_screen` |

버전은 `pubspec.lock`에 고정하고, 지도 패키지를 올릴 때마다 지도 벤치를 다시 돌립니다.

### 2.2 계층과 실행 위치

| 계층 | 위치 | 하는 일 | 하면 안 되는 일 |
|---|---|---|---|
| 화면 | `features/*/ui` (기능 폴더 바로 아래 파일 포함) | 그리기, 입력 전달 | SQL, 규칙 판단, 저장소 import |
| 컨트롤러 | `features/*/controller` | 화면 상태를 불변 객체로 관리, 여러 단계 묶기 | 위젯 참조 |
| 플랫폼 어댑터 | `features/*/platform` | 폴더 선택, 파일 고르기 같은 채널 호출 | 화면 상태 소유 |
| 앱 | `app/` | 라우터, 공용 provider(`session_providers.dart`), 테마, 시작 절차 | |
| 공용 위젯 | `app/widgets` | 여러 기능이 쓰는 위젯 | 기능, 저장소 import |
| core | `noriori_core` | 입력 값을 받아 결과를 돌려주는 순수 함수 | I/O, 비동기 |
| store | `noriori_store` | 쿼리와 트랜잭션 | 규칙 판단 |

| 실행 위치 | 맡는 일 |
|---|---|
| UI 격리 | 위젯, 행 높이 측정 (`TextPainter`는 여기서만 씀), 탑승일 변경 시 상태표 재적용. 선로망 `Network`를 메모리에 들고 경로 펼치기, 해석, 통계 계산 |
| 작업 격리 | CSV 가져오기의 풀기·해석·경로 맞추기와 격리 사본 읽기(§3.7)만 (`Isolate.run`, 끝나면 사라짐). 기록이 많을 때 재서 예산을 넘으면 `Network`, 재해석, 백업을 옮김 (§0.2) |
| drift 연결 | 쓰기 1개 + 읽기 풀. 시작 때 선로망 읽기 |

core는 저장소 인터페이스를 부르지 않습니다. store가 값을 읽어 넘기고 core는 계산만 합니다. 그래서 시나리오 시험이 DB 없이도 돕니다.

기능 폴더는 5개입니다.

| 폴더 | 맡는 화면 |
|---|---|
| `map` | 지도 홈 |
| `record` | 기록 탭, 역 선택기, 노선 상세, 검색, 운행 계통 입력, 여정, 여러 노선 한 번에 기록, 지도 위 시트 |
| `stats` | 통계, 수집, 남은 구간, 연도별, 활동, 방문 역 |
| `settings` | 설정, 데이터 출처 |
| `data` | 백업, 복원, CSV, 삭제한 기록, 변경 소식, 시작이 막혔을 때의 화면 |

기능끼리 직접 import하지 않고 라우트와 공용 provider로만 만납니다. 지도와 기록 시트는 앱(`app/router.dart`)이 잇습니다. 화면과 라우터는 저장소 객체를 그대로 내주는 provider(`packReaderProvider`, `recordQueriesProvider`, `sessionProvider`)도 쓰지 않고, controller가 감싼 값만 봅니다. 경계는 `tools/check_boundaries.py`가 import와 이 세 이름으로 검사합니다.

### 2.3 화면과 라우트

| 라우트 | 화면 | 비고 |
|---|---|---|
| `/map` | 지도 홈. 큰 점수, (+) 버튼 | 하단 탭 |
| (라우트 없음) | 노선·역·표식 정보 시트, 역 방문 기록 | 지도에서 누르면 앱(`app/router.dart`)이 시트로 띄움 |
| `/record` | 노선별 목록과 탑승 기록(휴지통 삭제, 실시간 검색·필터·정렬), 여정, 역 방문, 여러 개 선택 삭제 | 하단 탭. (+)는 검색 |
| `/record/browse/:era/:category`, `.../:operator` | 분류 → 회사 → 노선. 각 줄에 진행률 막대 | 탭 안 (DESIGN §8.0) |
| `/record/session` | 역 선택기. 시작점은 `recordSessionProvider`에 먼저 넣고 엶. `?back=1`이면 끝낸 뒤 부른 화면으로 돌아감. 운행 계통은 `/service/:id` | 전체 화면 |
| `/record/:rideId` | 기록 수정, 재해석 답변 | `needs_input`, `partial` |
| `/rides?line=…`, `/rides?station=…` (`&title=…`) | 한 노선·한 역(환승역 ID `sh_…`도 됨)을 지난 탑승 기록. 기록 탭의 목록을 그대로 쓰고 앱 바에 필터·정렬·검색 (DESIGN §8.0) | 노선 상세, 역 시트, 승하차 안내의 「기록 보기」에서 진입 |
| `/search` | 노선·운행 계통·역 통합 검색 | 지도·기록에서 진입 |
| `/journey` | 여러 노선 한 번에 기록 | 전체 화면 |
| `/trip/:id` | 여정 하나. 묶인 기록, 이름 바꾸기, 풀기 | 전체 화면 |
| `/stats` | 완주율, 사업자·노선·도도부현 | 하단 탭 |
| `/stats/collection`, `/stats/remaining`, `/stats/years`, `/stats/activity`, `/stats/visits` | 수집, 남은 구간, 연도별, 활동, 방문 역 | 탭 안 |
| `/line/:id` | 노선 상세. 구간 탭, 범위 지정 | 계통 칩 |
| `/settings`, `/settings/data` | 설정, 백업, CSV, 데이터셋 | 하단 탭 |
| `/settings/news` | 변경 내역 | 탭 밖 |
| `/settings/data/restore` | 백업에서 복원 | 탭 밖 |
| `/settings/data/import` | 노리츠부시 CSV 가져오기 | 탭 밖 |
| `/settings/sources` | 데이터 출처 | 탭 밖 |
| `/service/:id` | 운행 계통 입력. 한 줄 노선도와 공식 노선별 분해 | 검색에서 진입 |
| `/settings/deleted` | 삭제한 기록 복원 | 데이터 화면에서 진입 |

### 2.4 상태 관리

- 루트 provider는 `sessionProvider`(`AppSession`)이고 값은 시작 때 고른 데이터 팩과 연결입니다. 선로망은 `networkProvider`(`Network`)입니다. **한 세션 안에서는 바뀌지 않습니다** (§3.6). 그래서 화면에는 팩 교체를 처리하는 코드가 없습니다.
- 사용자 기록은 drift `watch`로 흐르되, 지도·통계 쪽은 묶어서 한 번만 다시 계산합니다.
- **입력 상태는 `recordSessionProvider`(`RecordSessionController`, `RecordSessionState`) 하나가 소유합니다.** 분기 줄을 탭해 다른 노선으로 넘어가도 살아 있어야 하고(DESIGN §8), 5초 되돌리기도 앞 노선 선택을 복원해야 합니다. 화면별 `autoDispose` 상태로는 담을 수 없습니다.
- 세션 안의 선택은 `from(route, seq, node)`, `to(route, seq, node)`입니다. 계통 칩을 바꿔도 출발역을 유지하고, 운행 계통 입력이면 `serviceId`를 듭니다.
- 선택기의 전환(계통·날짜 바꾸기, 분기로 넘어가기)은 한 번에 하나입니다. 줄을 다시 읽는 동안과 저장하는 동안(`busy`)에는 역 누르기·다음 전환·저장을 받지 않습니다. 노선 열기만 앞선 전환을 밀어내고, 밀려난 전환은 뒤처리(고른 역 옮기기)를 하지 않습니다 (9회차 2026-12-03).
- 설정은 `setting` 테이블이 원본이고 provider는 그 캐시입니다.

### 2.5 역 선택기

東海道本線은 세로 10,000dp가 넘고, 탑승일을 바꾸면 즉시 다시 그려야 합니다.

1. UI 격리의 `SelectorBuilder(network).build(계통, 탑승일, links)`가 메모리의 `Network`에서 `List<SelectorRow>`를 만듭니다. DB를 다시 읽지 않습니다. 탑승일을 바꾸면 이 단계만 돕니다.
2. 행 높이는 UI 격리에서 `TextPainter`로 잽니다. 계통별 스냅숏과 (문자열, 글자 크기, 폭)별 행 높이 캐시는 東海道本線 벤치로 재 보고 예산을 넘으면 넣습니다 (§8).
3. 화면은 지연 목록이고 행마다 `CustomPainter`입니다. 탭하면 범위 안의 행만 다시 그립니다.

행을 그리는 입력은 전부 불변 값이므로 골든 이미지로 표시 규칙을 고정합니다.

### 2.6 지도

| 레이어 | 출처 | 비고 |
|---|---|---|
| 기본 배경 (일본 윤곽, 도도부현 경계, 가림막, 주변국 땅) | 데이터 팩의 `base.pmtiles` | `tools/gen_base.sh`가 国土数値情報 N03에서 만듦. 주변국 땅(`foreign`)은 Natural Earth 10m와 N03에서 뺀 섬으로 `tools/gen_base_foreign.py`가 만듦 (DESIGN §7.2) |
| 온라인 배경 | OpenFreeMap | 내장 배경 위에 호수와 강만 더함. 없어도 지도가 보여야 함. 내장 배경이 없을 때의 대역이 아님: 육지와 경계는 내장 배경에서만 오고(영토 표시), 내장 배경이 없으면 빈 바탕에 선로만 그림 |
| 선로(`edge`), 역(`station`), 표식(`marker`) | `rail.pmtiles` | 판별 파일. `edge` 레이어는 N02 2020·2024판(CC BY 4.0), N02 2005·2008·2015판(商用可), N05 2024판(非商用)을 구간마다 하나씩 씀. 조건은 출처별 파일에 있음 (§4.0) |
| OSM 선로와 그 선에 맞춘 역 점 (ODbL) | `rail-osm.pmtiles` | N02에 없어 OSM으로 그린 edge. 현행 일부도 여기에만 있음. 형식상 선택 파일이지만 배포하는 모든 팩에 넣음. 라이선스 때문에 파일만 분리. 같은 edge 번호 `n`을 씀 |
| 탑승 표시 | 필터 식 (아래) | 저장할 때 `ride_edge`에서 갱신 |
| 위치 미확인 표식 | 빌드가 만든 `map_marker` 행 | 선이 없는 폐지 구간에만 (DESIGN §7.3). 수는 `docs/db-status.md` |

**탑승 칠하기는 A(필터 식)로 정했습니다** (2026-11-03 Android 실측). `maplibre_gl` 0.27의 feature state는 iOS에서 예외를 던지므로 쓰지 않습니다.

| 후보 | 방법 | 실측 | 장점 | 위험 |
|---|---|---|---|---|
| **A. 필터 식** | 타일 정수 ID `n`에 `match` 식으로 탄 구간만 고르는 레이어 | 전 구간 식 48KB | 선형 전송 없음. 미승만 보기, 노선 단독 보기, OSM 선로가 같은 방식 | 갱신 때 보이는 타일 재처리 |
| **B. 나눈 오버레이** | `edge_shape`로 만든 GeoJSON을 도도부현 단위 소스로 | 전체 3.41MB, PC 파이썬 137ms | 탄 선이 타일 재처리와 무관 | 소스와 레이어 수, 경계 구간 중복 |

실측 (중급 Android 실기기, 저장 뒤 필터 교체, 2026-11-03): 층마다 해당 구간만 보내면 절반 탄 상태 41~82ms, 거의 전부 탄 상태 58~109ms입니다. 같은 목록을 네 층에 다 보내면 79~131ms, 119~178ms였습니다. A를 채택합니다.

`in`이 아니라 `match`를 씁니다 (`in`은 선형 탐색). 칠하기는 `MapPaintPort`(`features/map/ui/map_home_screen.dart`) 뒤에 있어 다른 계층은 방식을 모릅니다. iOS의 갱신 시간은 아직 재지 않았습니다. B를 쓰지 않으므로 `edge_shape`는 배포 팩에서 뺍니다 (DESIGN §14.1).

**역 표시**
- 지도 점은 **역 묶음 단위**입니다 (DESIGN §2.8 B). 역 점은 현행이든 폐선이든 같은 규칙으로 선 위에 둡니다. OSM 선 위에 놓인 점은 `rail-osm.pmtiles`에만 넣습니다. 타일의 역 피처에 묶음 번호 `g`, 폐역 여부, 시작·끝 연도, `ko`·`ja`·`en` 이름을 넣습니다.
- 3상태(미방문, 통과, 발로 밟음)는 core의 `stationMarks`가 묶음별로 계산하고 지도는 선과 같은 방식으로 칠합니다.
- 글자는 `['get', lang]`로 고릅니다. 역 이름에 쓰는 글자의 글리프만 추려 앱에 넣습니다 (`tools/gen_glyphs.py`, 1,941자 1.5MB). 지도 엔진은 한글도 글리프 파일을 요청하고, 범위 파일 하나가 없으면 그 타일의 이름을 통째로 그리지 않습니다. 그래서 쓰는 범위는 전부 만듭니다.

**위치 미확인 표식**(DESIGN §7.3)의 기준 역과 방향은 빌드가 `(anchor_node, bearing)`로 만듭니다. 앱이 계산하지 않습니다.

### 2.7 디자인 시스템

`app/theme/tokens.dart` 하나에 DESIGN §7.1의 색 토큰을 둡니다. 지도 스타일(`features/map/map_style.dart`)도 이 토큰에서 만듭니다. 행 높이는 글자 크기의 함수이고 최소 48dp입니다. 화면 낭독 문구는 각 화면이 `Semantics`로 붙입니다. 문구 규칙을 core 한 곳(`A11yLabel`)에 모으는 일은 미구현입니다.

## 3. 로컬 코어

### 3.1 저장 구조

```
앱 지원 폴더/
├─ user.sqlite          원본과 캐시                 OS 백업 포함 (-wal 포함)
├─ quarantine/          손상된 user.sqlite 보존     OS 백업 제외
│  └─ closed/           닫은 격리 사본과 닫은 시각 표식 (<이름>.closed). 닫은 뒤 180일에 삭제
├─ premerge/            병합 전 스냅샷 (백업 폴더를 고르지 않은 기기). 만든 뒤 180일에 삭제   OS 백업 제외
└─ datasets/            데이터 팩                   OS 백업 제외
   └─ <판>/             팩 파일 (§4.5, 불변). 예: 2027-03-20.2/
앱 자산/                앱에 든 데이터 팩 (assets/pack, tools/sync_pack.sh가 복사)
```

| 규칙 | 내용 |
|---|---|
| 쓰는 곳 하나 | 모든 변경은 `RecordStore.apply(change)`를 지납니다. 원본 행과 그 기록의 캐시를 **한 트랜잭션**에 씁니다. 그래서 원본과 캐시를 맞추는 절차가 따로 없습니다 |
| 캐시 키 | `cache_state(edition, app_build)` 한 행입니다. 시작할 때 현재 값과 다르면 캐시를 전부 다시 만듭니다 (§3.6). 앱 빌드 번호를 쓰므로 규칙을 고치고 올리는 것을 잊을 상수가 없습니다 |
| 통계 캐시 없음 | SQL은 탄 단위별 최소 `effective_hi`만 주고, 판정은 `scoreTable`(`score/scorer.dart`) 하나가 합니다. 분모 단위는 메모리의 `Network`에 있습니다 (§0.2) |
| 행 하나의 실패 | 앱이 계산하지 못한 기록은 `ride_cache`에 `error`로 적고 나머지는 계속합니다 |
| 공간 부족 | 저장 트랜잭션이 통째로 실패합니다. 화면에 알리고 입력 내용을 유지해 다시 저장할 수 있게 합니다. 조용히 빠지는 기록이 없습니다 |
| 삭제 | 삭제 표시(`deleted_at`)입니다. 삭제된 기록의 캐시 행은 지웁니다. 삭제 뒤 30일은 행을 온전히 두고(되살릴 수 있음), 그 뒤에는 내용을 비워 `id`·시각 3개·`device_id`만 남기며, 365일 뒤에는 행을 지웁니다. 비울 때 `updated_at`은 올리지 않습니다. 정리는 시작 뒤 세션에 한 번, 한 트랜잭션으로, 자동 백업을 쓰기 전에 돕니다 (`RecordStore.tidy`, 기간 값은 `core records/retention.dart`, 설계는 docs/research/audit9-tombstone-retention-design.md) |
| 보관 180일 | 변경 내역(`change_report`), 병합 전 스냅샷, 닫은 격리 사본은 만든(닫은) 뒤 180일에 지웁니다. 세 기간은 한 값입니다(`keepDays`). 변경 내역은 위 정리가 같은 트랜잭션에서 지우고 삭제 표시를 두지 않습니다: 병합이 180일이 지난 변경 내역을 받지 않으므로(`incomingRowWins`) 옛 백업에서 되살아나지 않습니다. 스냅샷과 격리 사본은 시작 뒤 세션에 한 번 지웁니다 (§3.7, 설계는 docs/research/audit9-2-app-retention-design.md) |

그 밖의 규칙:
- **판 폴더는 불변입니다.** 파일을 덮어쓰지 않습니다.
- 경로는 앱 지원 폴더 기준 상대 경로로만 다룹니다. iOS는 업데이트 때 절대 경로가 바뀝니다.
- 해시는 내려받을 때와 첫 복사 때만 검사합니다. 시작할 때는 파일 크기와 SQLite 헤더만 봅니다.
- 연결마다 데이터 팩의 두 파일을 `mode=ro&immutable=1`로 ATTACH합니다. Dart VM, iOS 시뮬레이터, Android 에뮬레이터에서 URI ATTACH, 쓰기 차단, FTS5, 격리 간 변경 알림을 확인했습니다. drift 기본 열기는 `uri: true`가 없어 ATTACH가 실패하므로 `Sqlite3` 래퍼로 명시합니다.
- 앱 코드는 `node`가 아니라 `node_public`을 읽습니다. 호환판 CSV의 `export_name`만 예외이고, 그 쿼리는 내보내기 파일에 격리합니다.
- 앱이 백그라운드로 갈 때 `user.sqlite`를 체크포인트합니다.
- 쓰기는 사용자의 입력이므로 `synchronous=FULL`입니다.
- 시작할 때 `user.sqlite`를 들여다보는 연결은 읽기 전용입니다. 쓰기로 열면 손상된 파일을 닫으면서 SQLite가 `-wal`을 지웁니다.

### 3.2 주요 타입

```dart
class DateSpan { String raw, lo, hi; }            // EDTF 원문과 하한·상한. 모름은 null, 진행 중은 'ongoing'
class Ride, Visit, Trip, ChangeNote                // 원본 행 (records/record.dart). 공통 부모 UserRecord. Ride가 RideLeg 목록을 듦
class Expansion { ResolveStatus status; List<ExpandedLeg> legs; edges, nodes, meters, date, direction, options; }
                                                   // RouteResolver가 펼친 결과
class RideDerived { ResolveStatus status; date, km10, effectiveLo, effectiveHi; legs, edges, nodes; }
                                                   // 해석 결과 = 캐시 행. 실패하면 RideDerived.error()
enum ResolveStatus { ok, partial, needsInput, unknownRef, invalid, error }
class Network { /* 판 전체를 메모리에. 날짜별 (노선, edge) 경로를 찾아 줌 */ }
class Change { List<UserRecord> before, after; Change undo({now}); } // 되돌리기는 before로 새 Change를 만듦
```

`Network`는 판마다 시작 때 한 번 만들어 UI 격리에 둡니다 (`networkProvider`). 경로 탐색과 재해석이 DB 왕복 없이 끝납니다.

### 3.3 서비스

이름은 `packages/noriori_core/lib/src`의 실제 이름입니다.

| 서비스 | 입력 → 출력 | DESIGN 근거 |
|---|---|---|
| `date/date_rules.dart` (`normalizeRideDate`, `parseDateInput`, `jstDate`) | 날짜 입력 → 저장 날짜. 기록 하한은 팩이 적은 값(`Network.floorDate`)이고 `defaultFloorDate`는 시험용 기본값 | §4.6 |
| `date/period.dart` (`NetPeriod`, `stateOfPeriod`, `follows`, `precedes`, `overlap`, `ranInYear`, `nameEndDay`, `sortByPeriod`) | 기간 4칸(시작·끝의 가장 이른 날과 늦은 날)과 날짜 → 그날의 상태, 두 기간이 잇닿는가·겹치는가, 이름이 끝나는 날. 기간 판정은 이 파일 하나이고 다른 파일의 날짜 비교는 `tools/check_boundaries.py`의 허용 목록에 사유와 함께 둠 | §4.6, §5.4 |
| `SelectorBuilder` | `Network`, 계통, 탑승일 → `SelectorRow` 목록 | §8 |
| `RouteResolver` | 선택 두 개, 날짜 → `Expansion`. 숨은 노드에서 leg 분할, 순환·올가미의 방향과 한 바퀴 | §2.8 D, F, G |
| `RideInterpreter` | 기록, `Network` → `RideDerived`. 그날의 `line_id`·`route_id` 맞추기, 유효 날짜 범위, 상태. 저장과 재해석이 같은 함수 | §2.8 J, N |
| `ServiceSplitter` | 운행 계통, 탑승일 → 그날의 판, 정차역 행(`halts`), 공식 구간 legs. 분해는 서지 않는 역까지 넣은 판의 경로 전체(`stops`)로 함. 날짜 모름이면 마지막 판 | §2.7, §2.8 H |
| `ride_cut.dart` | 구간 끄기(`cutSection`), 범위 지정 → 고친 기록 | §8.2 |
| `line_diagram.dart` | 세로 노선도, 구간 묶기, 켜기(`restorableRide`, `sectionRide`) | §3.3, §8.2 |
| `stationMarks` (`station_state.dart`) | 방문, 승하차, 통과 → 묶음별 3상태 | §2.8 M, §5.3 |
| `scoreTable`, `computeScore` (`scorer.dart`) | 단위별 탑승 → 3기준 완주율 | §3.1, §2.8 O |
| `pickName`, `searchQuery` (`name_lookup.dart`) | 이름 행, 노선, 날짜 → 이름, 검색어 | §14.2 |
| `DisplayRules` | `route_link` → 캡슐, 곡선, 이어짐 묶음 | §8.1 |
| `browseTree` | 선로망, 탄 단위 → 현행/폐선, 분류, 회사, 노선별 진행률 | §8.0 |
| `lineStrip` | 노선 한 줄 → 실제 길이 위의 탄 자리 (위치 띠) | §8.0 |
| `previewRide` | 펼친 결과, 탄 단위 → 새로 타는 km, 오를 완주율 | §8.0 |
| `prefScores` | 탄 단위 → 도도부현별 완주율. 경계 구간은 `edge_pref`로 나눔 | §8.0 |
| `percentLabel`, `kmLabel`, `countLabel`, `dateLabel` | 값 → 화면 글자. 표기 규칙은 한 곳에만 | §8.0 |
| `findJourney` | 출발, 도착, 날짜 → 여러 노선 경로 | §6 |
| `yearlyStats`, `dailyActivity`, `closedRides`, `remainingSections` | 탄 기록 → 연도별, 활동, 폐선 컬렉션, 남은 구간 | §6 |
| `networkNews` | 판 → 노선·역 신설과 폐지 소식 | §6 |
| `parseNoritsubushiCsv`, `CsvMatcher`, `planImport`, `importedRide`, `CsvExporter` | 노리츠부시 CSV 읽기, 맞추기, 계획, 기록 만들기, 내보내기 | §10 |
| `backupNotice`, `rotationVictims`, `backupSteps` | 백업 상태 → 안내, 지울 파일, 옛 형식 올리기 | §3.7 (이 문서) |
| `previewMerge`, `previewRevert`, `revertRows` | 병합·되돌리기가 지금 기록에 하는 일(새로 들어옴·바뀜·삭제됨·되살아남)과 되돌릴 때 쓸 행 | §3.7 (이 문서) |

### 3.4 변경 처리

**모든 변경은 `Change` 하나입니다.** 저장, 수정, 삭제, 구간 탭, 일괄 삭제, CSV 가져오기, 복원 모두 같습니다.

해석 순서. 저장과 재해석이 **같은 순수 함수**입니다 (기준: `tools/appsim.py`의 `record`):

1. `date_input`이 원본입니다. `date`는 계산 값입니다.
2. 범위의 하한이 기준일(팩의 `pack_meta.floor_date`, 지금 1950-01-01. 앱에서는 `Network.floorDate`)보다 이르면 기록 범위 밖이므로 날짜 없음으로 칩니다. 화면에 설명하지 않습니다.
3. 그 날짜로 펼칩니다. 범위 날짜는 영업 기간과 겹치면 탈 수 있습니다. 그날 그 구간을 탈 수 없으면(폐지 뒤, 개업 전, 운휴, 정차하지 않는 역) 경우마다 다르게 처리합니다 (사용자 결정, 2026-11-04).
   - 저장, 기존 기록의 날짜 수정: 경고를 띄우고 저장하지 않습니다. 원래 값을 유지합니다. 조용히 날짜 모름으로 바꾸지 않습니다.
   - CSV 가져오기: 묻지 않고 날짜 없이 펼쳐 날짜 모름으로 넣습니다. `date_input`에는 파일의 날짜를 그대로 두고, 가져오기 결과에 기준일 이전 날짜의 행과 합쳐 `날짜 모름으로 넣은 행 n건`만 보여 줍니다. 기준일은 말하지 않습니다.
   - 재해석(판이 바뀐 뒤): 묻지 않고 날짜 없이 펼쳐 캐시만 날짜 모름이 됩니다. 원본은 그대로입니다.
   날짜 없이도 경로가 없으면 `invalid`입니다.
4. 경로가 둘 이상이면 저장할 때 묻습니다. 범위 날짜가 이설에 걸친 경우도 같습니다. 재해석에서는 묻지 않고 `needs_input`입니다.
5. `RideInterpreter`가 그날의 노선과 계통을 맞춥니다.
6. 같은 함수가 유효 범위를 구합니다. 비면(범위 날짜에서 leg들의 영업 기간이 서로 겹치지 않는 경우) 탈 수 있는 날이 없는 것이므로 3번과 같이 나눕니다. 저장과 날짜 수정은 경고하고 저장하지 않습니다. CSV 가져오기와 재해석은 날짜 없이 5번부터 다시 합니다.

저장은 그 결과를 원본과 함께 한 트랜잭션에 씁니다. 재해석은 캐시만 씁니다. 노선이나 계통이 바뀌어도 원본은 그대로이고, **집계와 표시는 캐시의 `line_id`, `route_id`를 씁니다.** 폐지일이 정정되면 `date_input`에서 날짜가 되살아납니다. 순환의 한 바퀴는 `from_node == to_node`에 `direction`이 있는 leg입니다.

사용자 수정은 `updated_at`을 바꿉니다. 삭제와 되살리기도 같습니다. 값은 `max(현재 시각, 그 행의 이전 값 + 1)`이라 기기 시계가 돌아가도 그 행에서는 앞으로만 갑니다. 날짜를 고치면 `resolve_as_of`, `resolve_unknown`을 지우고 다시 펼치며, 필요하면 다시 묻습니다. 하루로 정해진 날짜는 `resolve_as_of`보다 앞섭니다.

**구간 끄기는 기록을 고치는 것입니다.** 별도 개체가 없습니다.
- `cutSection(ride, network, offUnits)`은 기록의 경로에서 그 집계 단위를 뺀 조각을 돌려주는 순수 함수입니다. 조각마다 legs를 다시 나눕니다. 범위 지정도 같은 함수이고, 기록이 그 구간을 두 번 지나면 두 곳 모두 잘립니다. 조각을 다시 펼쳐 경로나 날짜가 달라지면 기록을 건드리지 않고 멈춥니다.
- 조각이 하나면 그 기록을 고칩니다. 둘이면 앞 조각이 원래 ID를 갖고 뒤 조각은 새 ID를 받습니다. 조각이 없으면 삭제 표시입니다.
- 조각끼리 다른 것은 `id`, `updated_at`, legs, 잘린 끝 표시뿐입니다. `created_at`, `import_source`를 포함한 나머지 열은 전부 복사합니다. `transfer_nodes`는 그 조각의 경로 안에 있는 것만 남깁니다.
- 잘려서 생긴 끝은 승하차가 아니라 통과입니다. 끈 구간에 닿은 쪽의 끝이 곧 잘린 끝입니다.
- 그 구간을 덮는 기록이 여럿이면 전부 고치고 영향 건수를 표시합니다. "덮는 기록"은 화면의 집계 단위 기준이고 `ride_edge`로 찾습니다.
- 끈 구간 자체도 같은 규칙으로 복사한 **삭제 표시된 조각**으로 남습니다. `삭제한 기록`에서 되살릴 수 있습니다.
- 켜기는 그 구간과 정확히 같은 삭제 조각이 있으면 가장 최근 하나만 되살리고, 없으면 그 구간만 있는 날짜 없는 새 기록을 만듭니다.
- 숨은 노드에서 끊어야 하면 안내만 합니다.

**되돌리기**는 메모리의 `Change.before`로 **새 변경**을 만들어 `apply`를 지납니다. 그 사이 자동 백업이 나갔어도 복원에서 되돌린 결과가 이깁니다. 되돌림으로 없어지는 새 행은 삭제 표시입니다. 5초가 지나면 `Change.before`는 버리고, 그 뒤의 복구는 `삭제한 기록` 화면입니다. 이 화면과 구간 켜기의 조각 되살리기는 삭제 뒤 30일 안의 기록만 다룹니다.

**병합의 되돌리기**도 같은 생각입니다. 병합 전 스냅샷의 상태를 통째로 바꿔 넣지 않고 `RecordStore.revertTo`가 **지금 시각으로 다시 씁니다**: 스냅샷에 있는 기록 가운데 지금 내용과 다른 것은 스냅샷의 내용으로, 스냅샷에 없고 살아 있는 기록은 삭제 표시로, 모두 `apply`와 같은 시각 규칙으로 한 트랜잭션에 씁니다(`revertRows`). 지금도 내용이 같은 기록은 쓰지 않습니다: 시각을 새로 찍으면 다른 기기에서 그 뒤에 고친 값을 이깁니다. 잘못 합친 값이 이미 자동 백업에 들어 있어도 되돌린 값이 가장 늦은 값이라 그 백업을 다시 합쳐도 유지됩니다. 변경 내역(`change_report`)은 되돌리기에 들지 않습니다. `updated_at`은 병합 판정과 백업 변경 판단에만 쓰고 화면 표시와 정렬에는 쓰지 않으므로 시각이 지금으로 바뀌어도 됩니다 (§3.7).

### 3.5 감사에서 넘어온 구현 규칙

| 항목 | 규칙 |
|---|---|
| 이관 전 날짜 | 시나노 철도선 화면의 1990년은 lineage로 앞 노선 계통을 찾아 판정하고, 저장은 그날 노선으로 |
| 펼치기 | `route_edge` 순번은 이설 계통에서 역 순번과 다름. 날짜별 그래프로 경로를 찾음 |
| 거리 | `km_cum`은 표시용. 탑승 거리는 `edge_km`(노선별 시대 값은 `edge_km_era`) 합. 날짜가 있으면 그날의 기간 km(`edge_km_period`, 판에 있을 때, `Network.metersOf`의 `date`, DESIGN §2.8 C) |
| 이설과 날짜 모름 | 선택지는 edge 조합이 아니라 시점별 경로 |
| 올가미 방향 | 고리 위 다음 역으로 판정 |
| 폐지일 없는 역 | 선로 상태까지 봄 |
| 구간 영업 | `edge_life.status='suspended'` 기간은 탑승 불가, 역 방문은 가능 |
| 숨은 끝 | 승하차 불가 끝 노드(회색)를 고르면 그 노드에서 끝나는 탑승으로 저장(fromAlighted·toAlighted=false). 끝 너머는 끝 이어짐으로 상대 노선을 이어 고름 |
| 분모 | 현행·연도·승계 끔은 `denominator_unit` 합산. 날짜가 불확실한 단위는 "판정 불가"로 뺌 |
| 분기 기간 | `route_link`의 기간을 씀 |
| 계통 칩 | 본선은 `본선`, 나머지는 `route` 이름(양 끝 역). `alias`는 CSV 변환 전용 |
| 오늘 | 기기 시간대가 아니라 JST (DESIGN §2.2) |
| ID 정정 | 1.0.0부터. 1.0.0 전 시험판 사이에는 두지 않음 (DESIGN §2.10, 사용자 결정 2026-12-01) |
| 역 방문 | `visit`은 노드와 `date_input`을 저장하고 묶음과 날짜는 파생. 묶음 ID는 판마다 바뀔 수 있음 |
| 역 이전 | 노드 기준(선로 위 km가 바뀌면 옛·새 노드 + `data/overrides/moved.json`, 높이만 바뀌면 노드 하나)은 DESIGN §2.2 「역 위치 이동」이 유일한 기준입니다 (사용자 결정, 2026-11-04). 새 판에서 역이 나뉘어 기록의 노드가 그날의 자리와 달라지면 그 기록은 날짜 모름이 됨. 1.0.0 전에는 맞추지 않음 (사용자 결정 2026-12-01) |
| 범위 날짜 | 문자열이 아니라 (하한, 상한)으로 비교. 영업 기간과 겹치면 탈 수 있음 |
| edge 번호 | `e_` 번호는 생성 순서라 앞쪽 노선의 edge 수가 바뀌면 뒤가 밀립니다 (2026-11-06: 会津線 옛 선로 3 edge가 国鉄 쪽으로 옮겨 5,142개가 3씩 밀림). 기록 원본은 역 노드라 영향이 없지만, 번호로 edge를 가리키던 `data/overrides/source_patch`(12회차에 `data/source`로 흡수)·`geometry/n05_fill.yaml`은 이전 판과 끝 역으로 대조해 옮겨야 합니다. 옮기지 않으면 km·선형 보정이 다른 edge에 붙습니다 |
| 이설 기간 | `moved.json`은 정차 기간을 이전일에서 자르기만 하고 넓히지 않습니다. 새 노드에 이전 뒤에 생긴 노선(新潟 1958 이전, 上越新幹線 1982)이 있습니다 |
| 유효 범위의 끝 | 계산된 날짜가 없는 기록(날짜 모름으로 내려간 기록 포함)만 `created_at`의 JST 날짜를 상한으로 씀. 동기화되는 일반 값 |

### 3.6 데이터 팩 선택과 재해석

**활성 판을 저장하지 않습니다.** 시작할 때마다 폴더를 보고 고릅니다.

```
[콜드 스타트]
 0. user.sqlite 열기 → user_version 확인 → 필요하면 VACUUM INTO 사본 뒤 마이그레이션
    사본이나 마이그레이션이 실패하면 파일을 그대로 두고 재시도 화면으로. 다음 시작에 다시 시도
    파일이 손상되어 열 수 없으면 quarantine/으로 옮기고 복원 전용 화면으로
    quarantine/에 파일이 있으면 사용자가 복원을 마치고 화면을 닫을 때까지 빈 DB로 넘어가지 않음
 1. .tmp-* 삭제
 2. 앱 자산 팩과 datasets/의 팩 중 앱이 지원하는 스키마이고 최소 앱 빌드가 이 앱 빌드 이하인 것에서 가장 높은 판을 고름
    판 순서는 §4.5 (compareEditions). 같은 판이면 이미 폴더에 있는 쪽. 다만 폴더의 팩이 자산 팩과 판 이름은 같은데
    내용(매니페스트의 파일 해시)이 다르면 자산 팩 쪽(개발 중에 같은 판 이름으로 다시 만든 팩)
    자산 팩이 뽑혔는데 폴더에 없으면 .tmp로 복사한 뒤 이름 변경
 3. 파일 크기와 헤더 확인. 깨졌으면 그 폴더를 지우고 2번으로
 3-1. 팩을 붙이고 계약 검사 한 번(checkPackContract): 계약 표(pack_contract)에 앱이 읽는 표·열이 모두 있는가,
    pack_meta의 스키마 판·최소 앱 빌드·기준 시점·기록 하한. 어긋나거나 팩을 여는 중에 예외가 나면
    그 팩 폴더를 한 번 버리고 2번으로(자산 팩으로 돌아감). 다시 실패하면 재시도 화면
 4. cache_state가 (판, 앱 빌드)와 다르면 전체 재해석. 한 트랜잭션, 진행 표시, 변경 내역 저장
 5. 화면
 6. 쓰지 않는 팩 폴더 삭제
```

- 모든 단계는 다시 돌아도 같은 결과입니다. 어느 단계에서 죽어도 다음 시작이 처음부터 합니다. 마이그레이션과 4번은 트랜잭션이라 끝나지 않으면 없던 일입니다. 그래서 마이그레이션 버그는 고침 릴리스가 같은 파일을 다시 올리면 풀립니다. `PRAGMA user_version`도 같은 트랜잭션에서 씁니다 (drift 기본 동작은 따로 씀). 사본은 임시 이름으로 만들고, 남은 임시 파일은 먼저 지웁니다.
- 복원 전용 화면은 JSON 복원, 격리 파일에서 기록 살리기, 격리 파일 내보내기를 함께 제공합니다 (§3.7).
- 재시도 화면과 공간 부족 화면은 번역된 안내만 본문에 둡니다. 예외 원문은 번역되지 않은 글이라 「자세히」를 눌러야 보이고, 그 앞에 멈춘 단계의 분류 코드를 적습니다: S1 `user.sqlite` 열기, S2 마이그레이션, S3 팩 고르기·복사, S4 세션 열기(선로망 읽기·재해석), S9 분류하지 못한 예외(`StartStage`, `startCode`). 손상도 공간 부족도 아닌 예외는 S9로 재시도 화면에 갑니다(`ColdStart.run`은 예외를 밖으로 내지 않음). 팩을 고르다 난 예외(공간 부족 제외)는 판 폴더를 한 번 모두 비우고(`PackFolder.discardAll`, 임시 폴더 제외) 다시 고르며, 또 실패하면 S3입니다. 재시도는 같은 길을 다시 가므로 안내에 「계속 실패하면 앱 업데이트 확인」을 함께 적습니다. 재시도·공간 부족·앱 업데이트 화면에는 「기록 파일 내보내기」가 있습니다: 세션 없이 `user.sqlite`(+`-wal`) 사본을 읽어 백업 JSON을 만들고(머리말의 판은 앱 자산의 판, 복원은 판을 보지 않음), 읽지 못하면 본체 사본을, 공간이 모자라면 원본 파일을 그대로 공유합니다(`rescueExport`).
- 세션 중에는 교체가 없습니다. 내려받기는 폴더에 넣는 것까지만 하고, 적용은 다음 시작입니다.
- 앱 업데이트로 규칙이나 팩이 바뀌어도 같은 길입니다. OS 복원으로 폴더가 없어도 같은 길입니다.
- **판은 앞으로만 갑니다.** 잘못 낸 판은 번호를 올린 고침 판으로 덮습니다. 철회와 이전 판 보관이 없습니다.
- 재해석 결과가 같으면 조용히 넘기고, 다르면 변경 내역을 보여 줍니다. 비교는 옛 `ride_cache`로 하므로 이 표의 비교 열(상태, 날짜, km)은 바꾸지 않습니다. 사용자 스키마 변경이 캐시를 건드릴 때는 판 변경을 같은 릴리스에 넣지 않습니다.

**데이터 내려받기 (P1)**: `manifest.json`과 `.sig`를 받아 서명 확인 → 스키마와 최소 앱 빌드(`min_app_build`) 확인 → `.tmp-<판>/`에 내려받기 → 해시 확인 → 이름 변경. 공간이 모자라면 시작하지 않습니다. 중단되면 다음에 처음부터 받습니다. 사용자가 누를 때만 받습니다.

### 3.7 백업과 복원

| 항목 | 방식 |
|---|---|
| **자동 백업 파일 (P0)** | 사용자가 고른 위치(Android 저장소 접근, iOS 파일 앱 폴더)에 변경이 있으면 앱이 백그라운드로 갈 때 JSON을 씀. 새 파일을 다시 읽어 확인한 뒤에만 회전. 읽을 수 있는 파일 3개를 두고, 옛 파일은 **읽어서 병합해도 아무것도 안 바뀔 때만** 지움. 재설치나 OS 복원 뒤에는 옛 파일이 더 새로운 값을 갖고 있으므로 지우지 않고 병합 복원을 물음. 읽지 못한 파일(구름 자리표시자, 더 새로운 스키마, 깨진 파일)은 지우지 않고 지도 홈에 표시. 설정에 `마지막 백업 시각`, 오래됐거나 실패하면 지도 홈에 표시 |
| 수동 백업 | 같은 JSON 파일을 사용자가 고른 곳으로 내보냄. 사진과 ZIP 묶음은 v1.0 밖 (DESIGN v0.45) |
| 병합 미리보기 | 병합(백업 복원, 전체판 CSV, 격리 사본에서 살린 기록) 전에 병합과 같은 판정(`incomingRowWins`)으로 들어올 행을 골라 새로 들어옴·바뀜·삭제됨·되살아남으로 나눕니다(`previewMerge`). 살아 있는 기록이 1건이라도 바뀌거나 지워지면 확인 창을 먼저 띄웁니다: 건수 넷과, 그 기록을 한 줄씩(날짜, 그날 노선 이름, 출발역 → 도착역, 달라지는 칸의 전 → 후). 새로 들어오거나 되살아나는 것뿐이면 묻지 않고 합치고 결과에 건수를 적습니다. 미리보기는 안내이고, 그 사이 기록이 바뀌어도 병합은 그때의 판정으로 다시 고릅니다 |
| 병합 직전 스냅샷 | 병합은 시작하기 전에 지금 기록을 `noriori-<시각>-premerge.json`으로 씁니다. 받은 파일이 시각을 속여 기록을 덮거나 삭제 표시로 바꿔도 되돌릴 사본이 남습니다. 자리는 고른 백업 폴더이고, 폴더를 고르지 않았거나 권한을 잃었으면 앱 안의 `premerge/`입니다. **쓰지 못하면 병합하지 않고 알립니다.** 빈 DB이거나 병합해도 바뀔 기록이 없으면 쓰지 않습니다. 회전은 이 파일을 지우지도 세지도 않고, 자동 백업도 백업으로 치지 않습니다(같은 내용이어도 보통 백업을 따로 씀, 병합을 묻지 않음). 만든 뒤 180일(`keepDays`)에 지우고 사용자가 목록에서 먼저 지울 수 있습니다 |
| 되돌리기 | 복원 화면의 「병합 전 기록」 묶음(백업 목록과 섞지 않음)에서 스냅샷을 골라 그때로 되돌립니다. 병합을 마친 결과 안내에도 「되돌리기」가 있습니다. 되돌리면 달라지는 기록을 같은 미리보기로 보여 주고 확인을 받습니다. 통째 교체가 아니라 스냅샷의 상태를 지금 시각으로 다시 쓰는 병합입니다(§3.4, `RecordStore.revertTo`). 되돌리기 직전의 기록도 스냅샷으로 남기므로 되돌리기를 다시 되돌릴 수 있고, 180일 안에서는 횟수 제한이 없습니다 |
| 복원 | **병합만 있습니다.** 같은 ID는 `updated_at`이 늦은 쪽, 같으면 로컬, 없는 ID는 추가. 보존 기간(365일)이 지난 삭제 표시는 로컬에 없으면 받지 않습니다(`incomingRowWins`. 회전도 같은 판정). 삭제 표시를 지운 뒤에는 그보다 오래된 백업의 그 기록이 돌아올 수 있습니다. 옛 파일을 잘못 골라도 새 기록이 사라지지 않습니다. 예외는 하나입니다: 로컬 행이 파일보다 옛것이고(OS 복원, 일부 복원) 시계가 그 사본보다 뒤처진 채 그 행을 고친 뒤 병합하면 그 행의 마지막 입력 1건이 집니다. 네 조건이 겹쳐야 하므로 받아들입니다. `user.sqlite`를 열 수 없을 때도 복원 전용 화면에서 같은 절차로 합니다 |
| 백업 형식 | 최상위에 `kind`(`noriori-backup`), `format`, `user_version`, `edition`, `app_build`, `exported_at`, `tables`. `format`은 2입니다(2026-12-03): 삭제 표시 행은 내용이 비어 있을 수 있고(기록은 구간 0개), 살아 있는 기록에 구간이 없으면 거부합니다. 형식 1 파일도 읽습니다. 파일은 이름이 아니라 이 머리말로 알아봅니다. 파일의 `user_version`이 앱보다 높으면 복원을 거부하고 앱 갱신을 안내. 더 낮으면 앱의 마이그레이션 순서대로 올려서 병합. 첫 공개 뒤에는 나간 파일을 고칠 수 없으므로 이 머리말은 고정 |
| 변경 판단 | 폴더에 같은 내용(행 순서 무시)의 파일이 있으면 쓰지 않고 실패로 치지 않음. 시각은 그 파일의 값을 씀. 빈 DB는 쓰지 않음: 재설치 직후일 수 있고 복원을 묻는 것이 먼저임 |
| 안내 | 지도 홈 안내의 우선순위는 병합 필요 > 실패 > 권한 소실 > 읽지 못한 파일 > 오래됨 > 폴더 없음. 바뀐 기록이 7일 넘게 백업되지 않으면 오래됨. 바뀐 것이 없으면 시간이 지나도 알리지 않음 (`backupNotice`) |
| 옛 파일 | 표 단위 `backupSteps`로 앱 버전까지 올린 뒤 병합. 단계가 없으면 읽지 못한 파일. 스키마를 올릴 때 마이그레이션(`schemaSteps`)과 한 쌍으로 추가함. 1 → 2(2026-12-04)는 쓰지 않던 `photo` 표를 뗌. 2 → 3(2026-12-19)은 표 꼴이 그대로이고 옛 방문의 `tone`은 없음(null, 역 전체 방문)으로 읽음. 격리 사본에서 살릴 때도 같은 단계를 거침 |
| 처음 보는 기기 | 들어올 기록을 만든 기기 가운데 이 기기가 처음 보는 기기(이 기기의 ID도, 지금 기록에 남은 ID도 아님)가 있으면 미리보기 창과 결과 안내에 한 줄로 알림(`unseenDeviceIds`). 남에게 받은 파일일 수 있음. 한 번 합친 기기는 그 뒤로 아는 기기. 재설치 뒤 자기 백업도 옛 설치의 ID라 처음 보는 기기임(기기 ID는 복원으로 옮기지 않음). 이 기기의 격리 사본에서 살린 기록과 되돌리기는 보지 않음. 묻는 조건(바뀜·삭제가 있을 때)은 그대로 |
| 내보낸 백업의 내용 | 설정 > 데이터의 내보내기 아래에 백업 파일에 든 것(메모, 삭제한 기록, 가져온 CSV 원문, 기기 식별자)을 적어 둠. 공유용으로 빼는 것은 정하지 않음 |
| 복원 전용 화면 | 격리를 둔 채 빈 `user.sqlite`와 팩으로 세션을 열어 병합함. 탭이 없음. 화면을 닫으면 격리 파일을 `quarantine/closed/`로 옮기고 닫은 시각을 표식 파일에 적음(파일 시각은 OS 복원에서 바뀌므로 믿지 않음). 닫은 뒤 180일에 지움. 닫기 전에 죽으면 복원한 행을 지키고 다시 이 화면. 같은 시각에 다시 격리해도 먼저 격리한 파일을 덮어쓰지 않음 |
| 격리 사본에서 살리기 | 격리 폴더의 파일을 임시 폴더로 복사해 읽기 전용으로 엽니다. 원본은 건드리지 않습니다. 표마다, 행마다 따로 읽고, 읽다가 SQLite가 오류를 답하면 그 표의 남은 행만 건너뛰고 다음 표로 갑니다. 구간 표가 끊기면 구간이 다 오지 않은 기록은 살리지 않습니다. 읽은 행은 백업을 읽을 때와 같은 검사를 거쳐(`BackupFile.decodeRows`) 여느 백업처럼 미리보기와 스냅샷을 거쳐 병합합니다. 결과에 살린 기록 수와 끝까지 읽지 못한 표를 적습니다. 복원 전용 화면과, 설정 > 데이터의 닫은 격리 사본 목록(살리기·내보내기·삭제)에서 합니다 (`QuarantineSalvage`) |
| 마이그레이션 사본 | 마지막 마이그레이션의 사본 하나만 둠. 그 앞의 사본은 지금 DB가 대신함 |
| 공간 부족 | 팩 복사, 사본, 마이그레이션, 재해석의 ENOSPC·EDQUOT·SQLITE_FULL은 파일을 그대로 두고 공간 안내와 다시 시도 |
| Android 쓰기 | 임시 이름으로 쓰고 이름을 바꿈. 쓰는 도중 죽어도 회전이 영영 지우지 못하는 조각이 남지 않음. 이름 변경을 못 하는 저장소는 바로 씀 |
| 앱 안 위치 | 앱을 지우면 사라지는 폴더는 저장하지 않고 다른 폴더를 고르게 함 |
| OS 백업 | `user.sqlite`와 `-wal`만. Android는 앱 백업이 25MB를 넘으면 클라우드 백업을 하지 않으므로 20MB를 넘으면 설정에 안내. iOS 사이드로드 복원은 미확인. **보장은 자동 백업 파일입니다** |
| 스키마가 더 새로움 | `user.sqlite`의 `user_version`이 앱보다 높으면 열지 않고 앱 갱신을 안내. 파일은 건드리지 않음 |
| 스키마 변경 전 | `VACUUM INTO`로 사본을 남기고 마이그레이션. 캐시 테이블은 마이그레이션하지 않고 다시 만듦 |
| 앱 삭제 | 앱 폴더가 함께 지워짐. 남는 것은 자동 백업 파일뿐 (이 표 첫 행). 재설치 뒤 백업 폴더를 고르면 그 안의 파일로 병합 복원을 먼저 물음 |

### 3.8 user.sqlite 스키마

이 표가 기준입니다. 사용자 기록의 ID는 UUIDv7, 가져온 행은 UUIDv5입니다. 공통 컬럼은 `id`, `created_at`, `updated_at`, `deleted_at`, `device_id`이고, `ride_leg`는 ride에 묶이며 `setting`은 자연키입니다. 시각은 UTC 밀리초입니다.

스키마 버전(`user_version`)은 3입니다(2026-12-19). 1 → 2(2026-12-04)에서 외래 키 2개를 선언하고 쓰지 않던 `photo` 표를 뺐고, 2 → 3에서 방문에 갈래 칸 `visit.tone`(`jr`·`other`, NULL은 역 전체 방문)을 더했습니다(`ALTER TABLE … ADD COLUMN`, 있는 행은 NULL). 이관 단계(`schemaSteps`)는 그 버전의 표 꼴을 SQL로 못 박아 적고, 백업 올림 단계(`backupSteps`)와 한 쌍으로 넣습니다.

외래 키는 2개입니다: `ride_leg.ride_id → ride.id`(ON DELETE CASCADE), `ride.trip_id → trip.id`(ON DELETE SET NULL). SQLite는 선언만으로는 지키지 않으므로 연결마다 `PRAGMA foreign_keys = ON`을 켭니다(`configureConnection`과 `beforeOpen`). 쓰는 차례는 여정 → 기록 → 구간이고(`RecordStore`가 한 변경 안에서 여정을 앞에 둠), 지우는 차례는 그 거꾸로입니다. 없는 여정을 가리키는 기록(보존 기간이 지나 지운 여정의 기록이 옛 백업에서 올 때)은 묶음을 풀어 씁니다. 여정을 지울 때 외래 키가 하는 일과 같고 `updated_at`은 건드리지 않습니다. 이관하는 동안에는 검사를 끄고(표를 다시 만들 때 딸린 행이 지워지지 않게), 끝에 `PRAGMA foreign_key_check`로 어긋난 행이 없는지 본 뒤 커밋합니다.

원본 표의 보조 인덱스는 3개입니다: `ride(trip_id)`, `visit(node_id)`, 삭제 표시된 행만 싣는 `ride(deleted_at)`. 스키마 버전과 따로 DB를 열 때마다 `CREATE INDEX IF NOT EXISTS`로 만듭니다(`recordIndexes`). 인덱스는 행을 바꾸지 않고 백업 형식에도 없습니다. 표를 다시 만드는 이관 단계 뒤에도 여기서 되살아납니다.

**원본**

| 테이블 | 주요 컬럼 |
|---|---|
| `trip` | title, note |
| `ride` | trip_id?(→ `trip.id`, 지우면 NULL), date_input(입력 원문, 모르면 NULL), times?, train_name?, car_no?, note, service_id?(표시용), transfer_nodes[], from_alighted, to_alighted, dataset_version, import_source?, import_raw? |
| `ride_leg` | ride_id(→ `ride.id`, 지우면 함께 지움), seq, line_id, route_id, from_node, to_node, direction?, resolve_as_of?, resolve_unknown, line_label, from_label, to_label |
| `visit` | node_id, node_label, node_explicit, date_input, note, tone? — tone은 환승역의 한 갈래만 가 본 방문(`jr`·`other`, DESIGN §5.3), NULL이면 역 전체 |
| `setting` | key, value |
| `change_report` | 판 사이 변경 내역. 다시 만들 수 없으므로 원본 쪽에 둠 |

**캐시** (언제든 버리고 다시 만듦)

| 테이블 | 주요 컬럼 |
|---|---|
| `cache_state` | edition, app_build |
| `ride_cache` | ride_id, resolve_status(ok/partial/needs_input/unknown_ref/invalid/error), date, km10, effective_lo·hi(유효 날짜 범위. 해 통계는 두 끝의 해가 같은 기록만 셈), pending_m(확인 필요 기록의 남은 거리. 통계가 SQL 합으로 읽음) |
| `ride_leg_cache` | ride_id, seq, line_id, route_id, km10 |
| `ride_edge` | edge, ride_id, leg_seq, unit_on, unit_off, effective_hi. 정수 키, `edge`, `(unit_on, effective_hi)`, `(unit_off, effective_hi)`에 인덱스 |
| `ride_node` | node, ride_id, role(승하차/통과) |
| `visit_cache` | visit_id, date, group_id |

## 4. 데이터 백엔드

### 4.0 출처 모듈

**출처는 하나씩 뺄 수 있어야 합니다** (사용자 결정, 2026-11-04). 어느 출처에서 문제 제기가 오거나 조건이 바뀌면 그 출처만 끄고 다시 빌드합니다. 모든 출처를 대조해 깨끗한 값만 씁니다 (교차 검증).

| 규칙 | 내용 |
|---|---|
| 원본 폴더 | 출처마다 `data/imports/<출처>/` (`noritsubushi`, `stationdb`, `wiki`, `wikidata`, `namuwiki`, `n02`, `n03`, `n05`, `osm`, `glyphs`). git에 넣지 않습니다. 판, 받은 날, 해시는 `data/sources.lock`. 공개 ID 표는 원천이 아니라 추적 파일 `data/ids/id_map.json` |
| 값의 출처 | `data/source`의 값마다 `source` 태그를 둡니다 (예: km `noritsubushi`, 좌표 `station_database`·`n02`·`n05`·`wikidata`·`hand`). 이름의 `source`는 근거이고, 나무위키 제목이 있으면 규칙과 같아도 `namuwiki` |
| 선형 | 출처별 파일 `data/source/geometry/n02.yaml`(N02 2020·2024판, CC BY 4.0), `n02_legacy.yaml`(2005·2008·2015판, 商用可), `n05.yaml`(N05 2024판, 非商用), `osm.yaml`(ODbL 1.0). 조건은 `geometry/LICENSE.md` |
| 선형 고르기 | edge마다 하나: N02 최신 판부터 → OSM → N05. 폐선의 OSM 경로는 N05와 대조해 받아들이고(`overrides/closed_geometry.json`), 그래도 선이 없거나 끝이 역에서 300m 넘게 떨어지면 N05 (`data/README.md`) |
| 배포 | N02와 N05는 `rail.pmtiles`의 `edge` 레이어에 함께 둡니다. OSM은 `rail-osm.pmtiles`에만 둡니다. `master.sqlite`, `names.sqlite`, 역의 원래 좌표에는 OSM 값을 넣지 않습니다 |
| 출처 표시 | 앱의 데이터 출처 화면(`/settings/sources`)과 `data/NOTICE.md`에 출처와 파일별 조건 |
| 끄기 | 출처 목록 하나에서 출처를 끄고 다시 빌드할 수 있어야 합니다. 빠진 값은 다음 출처로 채우고, 없으면 DESIGN §4.1 등급 하향 규칙을 따릅니다 (선형이 없으면 표식, 폐선의 역 목록·순서·km가 확정되지 않으면 열람 전용, 현행 노선은 열람 전용으로 내리지 않고 CI 실패). 출처 목록은 `data/sources.json`이고 `tools/lib.py`의 `source_on()`으로 읽습니다. 필수 출처를 끄면 빌드가 멈추고, 꺼진 출처의 값이 남으면 `verify.py`가 실패합니다 |

역 이름, 위치, 연도, km는 사실 정보로 다루고 권리를 주장하지 않습니다. 라이선스를 이유로 지도 규칙에 예외를 만들지 않습니다.

### 4.1 두 단계

| 단계 | 하는 일 | 어디서 |
|---|---|---|
| **시드** (12회차 동결 전) | 노리츠부시 표(시드 원천이자 대조 기준. 사이트 내부 ID는 쓰지 않음), station_database, 위키, 나무위키, N02·N05·OSM에서 `data/source`를 생성. 지금은 `NORIORI_SEED_FORCE=1 bash tools/all.sh`일 때만 | 로컬. `data/imports`가 필요 |
| **유지** (지금, 동결 뒤) | `data/source`와 `data/ids.lock`이 원본. 사람이 고치고 도구가 후보를 제안(`gen_source.py` → `data/candidates/seed_diff.json`, DESIGN §2.10). `tools/all.sh` 기본 | 로컬, CI |

`all.sh`는 네트워크를 쓰지 않습니다. 원천을 새로 받는 일은 수집 도구로 따로 합니다 (`data/README.md`). 시드는 12회차(판 `2026-12-04.32`)에 동결했습니다(§4.2). `all.sh`는 기본으로 생성을 건너뛰고 저장소의 `data/source`를 컴파일, 타일, 검증, ID 잠금 대조합니다. 로컬 CI(`tools/ci_local.sh`)와 `Data` 워크플로도 같은 길로 돕니다 (§4.4). 시드를 통째로 다시 만드는 일은 `NORIORI_SEED_FORCE=1`(생성기 모두가 이 값 없이는 `data/source`에 쓰지 않음)로만 합니다.

### 4.2 ID 동결

**ID 이름** (사용자 결정, 2026-11-03·11-04): 규칙은 DESIGN §2.10 「ID 형식」이 유일한 기준입니다. 요약하면 공개·기록 ID(노드 `n_`, 노선 `l_`, 계통 `r_`, 운행 계통 `s_`, 사업자 `o_`, 역 묶음 `g_`, 환승 묶음 `hub_`, 열람 전용 `a_`)는 접두사 뒤에 영어 이름이고 **숫자·해시·`_b` 금지**(`_b` 같은 이름 아닌 꼬리 금지), 내부 ID(edge `e_`, 승계 사슬 `lg`, carryover `c`)는 사용자 기록에 저장하지 않으므로 번호를 허용합니다. 이름이 겹칠 때 붙이는 순서(회사 → 노선 → `_old` → 지역 이름), 환승 묶음 이름, 지선 계통 이름, 이름 속 숫자도 DESIGN §2.10에 있습니다. ID는 불투명한 값이라 파싱하지 않고, 이름이 바뀌어도 바꾸지 않습니다.

**ID의 출처**

동결 전에는 `data/source`를 시드 생성기가 판마다 다시 썼습니다. 공개 ID는 추적 파일 `data/ids/id_map.json`(내부 키 → 공개 ID)에서 옵니다. 내부 키는 원천 개체의 변하지 않는 열쇠입니다 (10회차 결정 3-1).

| 종류 | 내부 키 |
|---|---|
| 노드 | 묶음 대표 열쇠: `s<station_database 번호>:<계열>`, station_database에 없는 역은 `x<계열>:<원천 표 이름>`, 옛 노선 표 역은 `o<계열>:<이름>` (같은 열쇠가 노선 안에 다시 나오면 `#n`, N05 점이 1.5 km 넘게 떨어지면 `@n`). 역 이전 옛 자리는 수집 행(`wiki_insert_moves.json`)의 `id`가 공개 ID라 표를 거치지 않음 |
| 노선 | `<계열>\|<노선 이름>` |
| 계통 | `<노선 열쇠>\|main`, 지선·옛 선로 계통은 `<노선 열쇠>\|<첫 부품 번호>` |
| 사업자 | `o_<회사 코드>`, 계열은 `family` |
| 열람 전용 | 생성기의 원천 열쇠(`a_` + 노선 이름·노선 ID와 역 이름의 해시) |

읽기는 내부 키에 들지 않습니다. 읽기를 고쳐도, 같은 이름 항목이 앞에 끼어도 공개 ID는 그대로입니다. 예전에는 내부 키가 읽기 로마자와 선착순 번호(`_2`)라 읽기 행을 고치거나 빼면 ID가 바뀌었고, 열람 전용 ID는 직전 커밋의 `data/source`(`git show HEAD:`)에 기댔습니다. 같은 내부 키가 두 번 나오거나 두 내부 키가 같은 공개 ID를 받으면 생성이 멈춥니다. 표에 있지만 이번 빌드에 나오지 않는 옛 공개 ID는 `retired`에 두어 새 항목에 다시 주지 않습니다. edge는 일련번호라 역 하나만 끼워도 번호가 밀립니다.

표에 없는 새 항목이 생기면 `gen_source.py`(노드·노선·계통·사업자)나 `gen_extra.py`(열람 전용)가 멈춥니다. 동결 전에는 새 노선을 넣을 때 `NORIORI_NEW_IDS=1 bash tools/all.sh`로 표에 없는 항목을 임시 ID(접두사 + `k` + 열쇠 해시, 열람 전용은 규칙 ID)로 낸 뒤 `tools/new_ids.py`가 영어 이름 ID를 표에 더합니다. 겹치면 회사 약칭, 노선 이름 순으로 붙이고, 그래도 겹치면 멈춥니다. 동결 뒤에는 새 ID도 `data/source`에 손으로(또는 후보를 옮겨) 넣고 `ids.lock`에 잠급니다. 동결 전 개명(`data/source/redirects/id_rename.json`, 옛 `data/overrides/id_rename.json`)은 표에 이미 들어 있고, 그 파일은 감사가 옛 ID를 옮겨 보는 데와 열람 전용 ID 재사용을 막는 데만 씁니다.

**1.0.0 전 시험판(v0.x) 사이에는 ID와 기록을 맞추지 않습니다** (실제 사용자가 없음, 사용자 결정 2026-12-01). 아래는 1.0.0 동결 때부터이고, 12회차 2차 동결(판 `2026-12-16`)부터 적용 중입니다.

자연키 원장은 만들지 않습니다. 이름과 좌표 격자가 키이면 정정할 때 원장이 다른 역을 같은 역으로 잇거나 같은 역을 끊는데, 그 오류는 조용히 지나갑니다. 재생성 자체를 없애는 쪽이 단순합니다.

**시드 동결** (공개 준비 첫 단계, 12회차 Track 2 Stage 2B-1에 끝냄)
1. ID 정리(열람 전용 해시 ID, 환승 묶음 해시 ID, `_b` 꼬리)는 2026-11-04에 끝났습니다.
2. `gen_source.py`의 마지막 결과를 `data/source`로 확정했습니다. 이후 ID는 이 파일에 고정되고 빌드가 새로 매기지 않습니다. 무엇을 동결했는지는 `data/source/.generated.json`(`gen_stamp.py --freeze`)에 있고, `gen_stamp.py --check`가 옛 보정 층이 되살아나지 않았는지 봅니다.
3. 생성 결과를 고치던 보정 층(`data/overrides/source_patch/`의 add·replace·drop, `data/overrides/events_fix.json`의 사건 고침)을 `data/source`에 흡수했습니다. 더한 행은 모듈마다 `zz_hand.yaml`, 선형은 출처·라이선스별 파일, 행마다의 원래 파일·작업·근거는 `data/source/provenance/hand_rows.json`입니다. 사건의 손 사업자는 `hand_op`, 노선 소속 범위는 `scope_line` 칸입니다. 흡수 전후 `master.sqlite`·`names.sqlite`가 표마다 같았습니다. 컴파일 단계 보정 표(`data/overrides`의 나머지)는 그대로 컴파일이 읽습니다.
4. `gen_source.py`는 이후 `data/candidates/seed_diff.json`에 차이만 제안합니다(덮어쓰기는 `NORIORI_SEED_FORCE=1`). `all.sh` 기본은 생성 없이 컴파일·검증입니다. `data/ids/id_map.json`은 `ids.lock`의 은퇴 목록 근거가 됩니다.
5. `data/ids.lock`을 만들었습니다(`tools/check_ids.py --lock`, 결정적 JSON). 노드, 노선, 계통, 운행 계통, 사업자, 열람 전용 ID의 추가 전용 목록과 은퇴 목록, 지문, edge 번호 범위·버린 번호, `edge_insert`의 고정 번호(`new_edge`)입니다. 역 묶음, 환승 묶음, 내부 ID는 사용자 기록에 저장하지 않으므로 ID 목록에 넣지 않습니다.

**검사**
| 검사 | 내용 |
|---|---|
| 삭제 금지 | 목록의 ID가 사라지면 실패. 은퇴 목록(redirect 또는 묘비 포함)에 있으면 통과 |
| 재사용 금지 | 은퇴한 ID가 다시 나오면 실패 |
| edge | 사용자 기록에 저장하지 않으므로 `split-edge` 은퇴는 자유. 재사용만 금지 |
| 지문 | 같은 ID의 좌표가 판 사이에 1km 이상 옮겨지거나 이름이 완전히 바뀌거나 계통이 다른 노선으로 옮겨지면 실패 (§7 ID 행과 같음). 사람이 확인한 변경은 `check_ids.py --accept <ID>`로 지문에 반영 (`tools/check_ids.py`) |
| redirect | 사슬에 순환이 있거나, 끝이 지금 판에 없거나, 지금 있는 ID를 옛 ID로 적거나, split 안에 split이 있으면 실패. 원본은 `data/source/redirects/post_freeze.json`, 팩 표 `id_redirect` (DESIGN §2.10) |
| 이름 규칙 | 공개·기록 ID에 해시, `_b`, 이름(세 언어)에 없는 숫자·글자 꼬리가 있으면 실패 (`check_ids.py`, `verify.py`) |
| edge_insert | `overrides/edge_insert.json` 행의 `new_edge`가 잠금과 다르면 실패 |

`check_ids.py`는 `all.sh`·로컬 CI의 `check_ids` 단계로 돌고, 규칙 시험은 `tools/test_check_ids.py`입니다. 새 ID·은퇴는 검토 뒤 `python3 -I tools/check_ids.py --lock`으로 잠금에 적습니다(사라진 ID에 redirect가 없으면 거부).

신역과 분할은 DESIGN §2.10의 도구로 만듭니다. 타일의 정수 `n`, `g`는 판 안에서만 유효하고 사용자 기록에 저장하지 않습니다.

### 4.3 데이터에 남은 일

남은 일의 목록은 [TODO.md](TODO.md)입니다. 여기는 구조에 걸린 것만 둡니다.

| 항목 | 내용 | 근거 |
|---|---|---|
| (없음) | 住吉 중복은 10회차 D37에서 한 노드(`n_sumiyoshi_nagasaki_tram_akasako_branch`)로 합쳤다. 옛 ID는 `data/source/redirects/id_rename.json` merge 행 | DESIGN §2.8 B |

**끝낸 것**
- 팩 스키마 2 (2026-11-02): 거리 정수화(`edge_km.m`, `denominator_unit.m`), 분모 기간(`date_lo`, `date_hi`), 정수 키(`edge.n`, `denominator_unit.n`, `station_group.n`), 인덱스(도도부현별 분모 2,164ms → 4.4ms), 검색 색인(`search`), 타일 필드(선로 `n`, `closed`, `fy`, `ty`, 역은 묶음 단위 `station` 레이어에 `g`, `hub`, `closed`, `fy`, `ty`, `node`, `ja`, `ko`, `en`).
- 지금 팩 스키마는 5입니다(12회차에 redirect 표 `id_redirect`를 더함. 4는 10회차, 2026-12-04). 선언은 `tools/schema.py` 한 곳(`PACK_SCHEMA`)이고 앱 쪽 값은 거기서 만든 `packages/noriori_store/lib/src/pack/pack_contract.g.dart`의 `packSchemaVersion`입니다(`python3 -I tools/schema.py --check`가 대조). 1.0.0 전에는 옛 스키마를 읽는 길을 두지 않고 앱과 팩을 함께 바꿉니다.
- 스키마 4의 기간: 기간이 있는 표는 모두 `valid_from`·`valid_to`(EDTF 원문)와 `valid_from_lo`·`valid_from_hi`·`valid_to_lo`·`valid_to_hi`(빈 값 없음. 시작 모름은 `0000-01-01`, 영업 중은 `9999-12-31`)를 가집니다. 앱은 4칸을 `NetPeriod.fromRow`로만 읽고 판정은 `date/period.dart`의 함수로 합니다. 기간 표를 읽는 차례는 `ORDER BY valid_from_lo, valid_to_hi, rowid`입니다. `edge_attr`·`edge_life`·`denominator_unit`만 팩에 든 차례(`rowid`)로 읽습니다: 전체 목록의 차례가 노선을 따라가는 차례로 쓰이기 때문이고, 한 칸의 행들은 `Network`가 기간 순으로 다시 세웁니다(`sortByPeriod`).
- 팩 계약: 팩은 자기가 가진 표·열을 `pack_contract`(표, 열, 타입, 필수)에, 판·기준 시점(`as_of`)·기록 하한(`floor_date`)·스키마 판·최소 앱 빌드를 `pack_meta`에 적습니다. 앱은 팩을 붙인 직후 한 번 검사하고(`checkPackContract`) 그 뒤로는 표나 열이 있는지 묻지 않고 읽습니다(탐침 0곳, `pack_contract_test.dart`가 지킴). 어긋난 팩은 「없는 자료」가 아니라 `PackUnavailable`입니다. 시험용 빈 팩은 같은 선언으로 만듭니다(`emptyPack()`, `packMasterDdl`·`packNamesDdl`).
- 기준 시점과 기록 하한은 팩에서 읽습니다(`PackMeta` → `NetworkData.asOf`·`floorDate`). Dart 상수 `defaultFloorDate`는 손으로 만든 시험용 선로망의 기본값입니다(`check_boundaries.py`가 쓰는 곳을 지킴). `master.node`를 직접 읽는 곳은 내보내기 이름(`pack_export_names.dart`) 한 곳이고 나머지는 보기 `node_public`입니다.
- 최소 앱 빌드: `manifest.json`과 `pack_meta`의 `min_app_build`(지금 8, `tools/schema.py` `MIN_APP_BUILD`). 앱 빌드가 이보다 낮으면 그 팩을 고르지 않고(`choosePack`), 붙인 뒤의 계약 검사도 같은 값을 다시 봅니다.
- 불변식의 Dart판: `packages/noriori_store/test/invariants_real_test.dart`가 실제 팩과 앱의 코드(`RouteResolver`·`SelectorBuilder`·`Network`·`PackReader`)로 도달성(저장 흐름, 그날 날짜), 그날 서는 역과 이름, 기간 km(팩의 `edge_km_period` 행과 대조), 계통을 넘는 펼치기와 이설 구간의 답을 봅니다. 빌드의 `tools/invariants.py`는 파이썬으로 다시 짠 길(appsim)이라 앱 코드의 회귀를 보지 못합니다.
- appsim과 앱의 규칙 짝(10회차 사용자 결정 6): 앱에만 있던 규칙 셋을 `tools/appsim.py`에 옮겼습니다. ① 계통을 넘는 펼치기(`expand_routes`·`expand_cross` ↔ `RouteResolver.acrossRoutes`·`_expandCross`): 날짜 모름은 지금 있는 칸(끝나지 않은 수명 행)으로 먼저 찾고 없을 때만 모든 시대의 칸, 그날 길이 없을 때(`no-path-on-date`)만 날짜 모름으로 내림 ② 그날 이름(`App.name` ↔ `pickNameRow`): 기간 행은 시작의 가장 이른 날부터 `name_end_day`(↔ `nameEndDay`) 전날까지, 같은 단계는 먼저 시작한 행, 날짜 모름에서는 끝나지 않은 노선 고유 기간 행만 ③ 계절 운행(`off_season_on` ↔ `Network.offSeasonOn`): 비시즌 행이 만들어진 범위(기준 시점 해의 다음 해 말) 뒤는 보통 운행 달. 대조표(`tools/core_fixture.py`)는 거리를 그날 km(`edge_km_period`, 앱 `Network._meters`와 같은 고르기)로 적고, `core_parity_test.dart`가 기간 km를 켠 선로망으로 견줍니다.
- 개업 사건의 사업자(10회차 결정 3-8a): 노선 단위 규칙(뒤에 오는 가장 이른 이관의 `from`)을 첫 어림으로 두고, 사건 재생 중 개업이 연 칸을 처음 넘기는 이관을 만나면 그 `from`으로 소급합니다(`tools/compile.py` `_retro_open`, 빌드 경고 `open_operator_retro`). 구간만 넘긴 이관(大阪メトロ中央線·南港ポートタウン線 2005, 北総線 1988)을 위해 두던 손 행 9개를 지웠습니다(`docs/research/removed-override-rows.md` 10회차 W5).
- 불통은 보정 쪽에서는 불통 기간 표(`data/overrides/suspended.json`, ID 열쇠) 하나입니다(10회차 결정 3-8b). `official_lines.json` `susp`·`n05_fix.json` `suspend`의 69행을 옮겼고(`docs/research/audit10-w5-suspension-rows.md`), 생성기는 원천 표(노리츠부시) 노선 행의 불통만 사건으로 냅니다. 감사 I075는 표의 모든 행이 선로 수명에 들어갔는지 봅니다.
- 현행 선형 공백: 현행 edge는 모두 선이 있습니다 (`check_geometry`가 검사, OSM 현행 구간 포함).
- 폐지 구간 선형과 표식 표 `map_marker`: 선이 없는 폐지 구간에만 표식을 만듭니다. 수는 `docs/db-status.md`에 있습니다.
- 빌드 날짜 고정: `data/overrides/as_of.json`의 `as_of`를 오늘 대신 씁니다.
- 배포 정리: 배포 팩(`pack-master.sqlite`)에는 **앱이 읽는 표만** 넣습니다(허용 목록 `tools/gen_tiles.py` `PACK_TABLES`, 9회차 A08). 목록의 원천은 앱 코드입니다: `packages/noriori_core`·`noriori_store`가 SQL에서 읽는 표와 `pack_contract_test.dart`의 계약 목록. 컴파일이 새 표를 만들어도 목록에 없으면 팩에 들어가지 않고, 앱이 새 표를 읽기 시작하면 목록에 더합니다. 지금 46개:
  `archive_branch`, `archive_line`, `archive_node_link`, `archive_stop`, `bus_section`, `closed_section`, `denominator_unit`, `edge`, `edge_attr`, `edge_km`, `edge_km_era`, `edge_km_period`, `edge_life`, `edge_one_way`, `edge_pref`, `id_redirect`, `line`, `line_dup`, `line_period`, `map_marker`, `node`, `node_move`, `node_position`, `operator`, `pack_contract`, `pack_meta`, `route`, `route_edge`, `route_link`, `route_link_carryover`, `route_link_reverse`, `route_parallel`, `route_stop`, `route_stop_carryover`, `route_stop_gap`, `route_stop_select`, `route_temp_window`, `season_off`, `season_rule`, `service`, `service_edition`, `service_part`, `service_stop`, `station_group`, `station_platform`, `stop_direction` (+ 보기 `node_public`).
  `pack_meta`와 `pack_contract`는 팩에 남기고 앱이 읽습니다(위 「팩 계약」). 팩에 넣지 않는 표(`master.sqlite`에만): `coverage`, `denominator`, `edge_link`, `edge_shape`, `hub`, `hub_member`, `hub_pair`, `junction`, `line_gauge`, `platform`, `platform_line`, `route_stop_period`, `station_hub`, `station_split`, `track_link`. 안 읽는 열을 빼는 일은 하지 않았습니다 (DESIGN §14.1).
- 운행 계통 판과 정차역 (2026-11-08, 스키마 판은 2 그대로): `service_edition`(판 기간, `all_stops`), `service_part.edition`, `service_stop`. 옛 팩을 읽는 길은 스키마 4에서 없앴습니다(표가 빠진 팩은 계약 검사에서 걸림). 별칭(`data/overrides/service_aliases.json`)은 `search`에 노선·운행 계통 항목으로만 넣습니다 (DESIGN §2.7, §14.1).
- 저장소 정리: `proto/build` 의존 제거, 시나리오 시험은 `tools/appsim.py`.
- 옛 선로 파일: OSM 폐선 선형을 별도 파일로 내는 일은 `rail-osm.pmtiles`로 끝났습니다.

**검색**: 색인(`search`)은 한 글자 토큰이고 운행 계통도 들어 있습니다. trigram은 두 글자 역명(`新宿`)을 찾지 못해 쓰지 않습니다. 가나는 히라가나로, `ヶ`류는 한 형태로 맞춘 뒤 색인합니다.

### 4.4 CI

워크플로는 6개입니다. `CI`가 PR과 main 푸시마다 돌며 `Data`를 한 번 부르고, 그 팩으로 `Flutter`·`Android`·`iOS`를 부릅니다. 넷 모두 PR 체크에 보입니다. `Release`는 태그마다 돕니다.
- 전에는 `Data`가 푸시·PR 양쪽에서 돌고 나머지가 `workflow_run`으로 따라 돌았습니다.
- 그 방식에는 두 문제가 있었습니다. PR 커밋마다 `Data`가 두 번 돌았고, `workflow_run` 실행은 기본 브랜치에 붙어 PR 화면에서 결과를 볼 수 없었습니다.
- 그래서 `CI`가 하위 워크플로를 `workflow_call`로 부르는 방식으로 바꿨습니다.

| 워크플로 | 언제 | 내용 |
|---|---|---|
| `CI` (`ci.yml`) | PR, main 푸시 | `Data` 다음에 `Flutter`·`Android`·`iOS`. 브랜치 푸시는 PR이 있을 때 PR로만 돌아 같은 커밋을 두 번 돌리지 않음. 같은 PR에 새로 올리면 앞 실행은 멈춤. `iOS`는 저장소가 공개라 PR에서도 돎. 공개 저장소라 Actions 시간이 들지 않으므로 모든 커밋에서 CI를 돌림(커밋 메시지에 `[skip ci]`를 쓰지 않음, 2026-11-27). 로컬 깨끗한 CI(`tools/ci_local.sh`, 아래)도 푸시 전에 계속 돌림. Actions 탭에서 손으로도 돌릴 수 있음(`workflow_dispatch`) |
| `Data` (`data.yml`) | `CI`·`Release`가 부름 | 커밋 신원·개인 정보 검사, tippecanoe 판이 `data/sources.lock`과 같은지, 의존 방향(`check_boundaries.py`), 변이 규칙의 원본 문자열 대조(`mutate_dart.py --check`), 데이터 파이프라인 재생성과 검증(`all.sh`: imports 없이 컴파일 → 글리프·타일 → `verify.py` → `check_geometry.py` → `check_ids.py` → `core_fixture.py`), 앱 시뮬과 불변식(`appsim.py`, `invariants.py`), 팩 생성(`sync_pack.sh`). `build/`와 앱 자산 팩을 3일 보관. 배지 없음 |
| `Flutter` (`flutter.yml`) | `Data` 잡 뒤 (`CI`·`Release`) | 같은 실행의 팩으로 생성 코드 diff(drift, slang), `flutter analyze`, core·store·앱 시험 |
| `Android` (`android.yml`) | `Data` 잡 뒤 (`CI`) | 같은 실행의 팩으로 릴리스 빌드. 디버그 서명 APK를 3일 보관 |
| `iOS` (`ios.yml`) | `Data` 잡 뒤 (`CI`) | 같은 실행의 팩으로 서명 없이 릴리스 빌드. 서명 안 된 IPA를 3일 보관 |
| `Release` (`release.yml`) | `v1.2.3` 태그 | 다음 순서로 돎:<br>1. 먼저 검사한다. 태그와 pubspec 버전이 같은지, 빌드 번호가 앞선 릴리스의 IPA보다 큰지, 직전 태그 뒤 `data/source`·`data/overrides`·`data/sources.json`이 바뀌었는데 `edition`이 그대로가 아닌지(팩에 들지 않는 근거 글 `data/overrides/provenance`는 뺌).<br>2. `Data`로 팩을 만들고 `Flutter` 시험을 통과한 뒤에만 서명 없는 IPA(`noriori-<버전>-b<빌드>.ipa`)와 데이터 팩(`noriori-pack-<판>.zip`, 따로 `manifest.json`)을 빌드 증명(attestation)과 함께 GitHub Releases에 올림. 매니페스트 서명(`manifest.json.sig`)은 올린 뒤 로컬에서 붙임(§4.5). 같은 태그로 다시 돌면 앞서 붙인 서명을 지우므로 다시 서명함.<br>3. 모든 릴리스의 IPA로 AltStore·SideStore 소스(`tools/altstore_source.py`, 정보는 `distribution/altstore/meta.json`)를 만들어 그 릴리스에 `altstore.json`으로 붙임. 시험판(pre-release)은 소스에 넣지 않고 이 단계를 건너뜀(`latest/download`도 시험판을 가리키지 않음).<br>소스 주소는 `releases/latest/download/altstore.json` 하나로 고정 |

README에는 Flutter, Android, iOS 배지가 있습니다(shields.io 아이콘 배지). `flutter.yml`·`android.yml`·`ios.yml`은 `CI`가 부르는 재사용 워크플로라 따로 실행 기록이 없으므로, 배지는 워크플로 상태가 아니라 main 마지막 커밋의 작업 결과(check-runs, 작업 이름 `flutter / flutter` 등)를 읽습니다. 모든 커밋에서 CI를 돌리므로(`[skip ci]` 쓰지 않음) main 마지막 커밋에는 늘 결과가 있습니다. `Data`는 배지 없이 돕니다. 정식 서명 키는 CI에 두지 않습니다 (§4.5).

`verify.py`는 CI에서도 돌지만 station_database 이름 대조는 `data/imports`가 있을 때만 합니다. `audit_ext.py`는 `data/imports`가 필요해 로컬 전용입니다. CI는 네트워크를 쓰지 않습니다.

**로컬 CI** (`bash tools/ci_local.sh [작업 폴더]`, 10회차). 지금 커밋을 깨끗한 폴더에 꺼내 `Data`·`Flutter` 워크플로와 같은 12단계를 돌립니다: 커밋 신원, 개인 정보, 의존 방향, 변이 규칙 대조, `all.sh`(엄격), 팩 복사, 산출물 확인, 생성 코드 diff, `flutter analyze`, core·store·앱 시험. 단계마다 `STEP <이름> ok`를 찍고 끝에 돈 단계를 세어 `CI PASS (12단계)`를 찍습니다. 단계 수가 스크립트의 `STEPS`와 다르면 통과가 아닙니다. 커밋 신원과 개인 정보 무늬는 `data.yml`에 적힌 것을 읽어 씁니다. 커밋하지 않은 변경과 `data/imports`는 들어가지 않으므로 생성 단계는 CI와 같이 건너뜁니다.

**생성 없이 도는 빌드가 보는 것** (10회차). CI와 로컬 CI는 원천 스냅샷이 없어 생성 단계를 돌리지 못하고 저장소의 `data/source`를 컴파일합니다. 그 틈은 지문 둘이 막습니다.
- `data/sources.lock`: 원천 스냅샷의 sha256. `all.sh`가 생성 앞에서 `lock_sources.py --check`로 대조해, 바뀌었거나 사라졌거나 새로 생긴 스냅샷이 있으면 멈춥니다. 일부러 새로 받았으면 `python3 -I tools/lock_sources.py`로 잠금을 먼저 고쳐 적습니다. 생성 도구가 만드는 파일(`made_by`)은 달라도 알리기만 합니다.
- `data/source/.generated.json`(`tools/gen_stamp.py`): 생성 단계 끝에 `data/source` 전 파일의 지문과 생성 입력(생성 도구와 그 도구가 불러오는 모듈, `sources.lock`, `sources.json`, `data/overrides`)의 지문을 적습니다. 생성을 건너뛰는 빌드는 `data/source`가 그 지문과 다르면 멈추고(생성 뒤 손으로 고침), 생성 입력이 달라졌으면 알립니다. 컴파일만 읽는 보정을 고친 빌드도 입력 지문은 달라지므로 실패로 세지 않고, 릴리스 앞에서 `gen_stamp.py --check --strict-inputs`로 생성부터 돌린 판인지 봅니다. 지문 파일은 생성을 돌린 빌드가 처음 만듭니다. 시드 동결(12회차) 뒤에는 `gen_stamp.py --freeze`가 적은 동결 표식이라, `--check`는 옛 보정 층(`source_patch/`·`events_fix.json`·`overrides/id_rename.json`)이 다시 생겼거나 `data/ids.lock`이 없을 때 멈춥니다.

**보정 행 적용 확인** (10회차 DB-13). 컴파일 단계에서 읽는 보정 가운데 행이 가리키는 역·노선·계통이 없으면 소리 없이 넘어가던 4종은 생성 중 컴파일이 아니면 오류다: `junction_side_dead`(junction_side.json의 역·노선 쌍), `moved_dead`(moved.json의 옛·새 노드), `node_identity_dead`(node_identity.json의 노드), `extend_dead`(extend.json의 계통). 손으로 고르는 개발 도구 둘은 점검 모드가 있다: `tools/dev/platforms.py --period`(승강장 점의 N05 기간이 그 노드의 정차 기간과 안 겹치는 행, `--write`면 그 행만 같은 N05 노선·사업자의 겹치는 기간 점으로. 전수 재생성은 손 행을 덮어 쓰지 않음, AF-A5), `tools/dev/kanji_readings.py --check`(한자 읽기 표가 지금 이름에서 다시 배운 표와 같은지, N13).

**건수 기준선** (`tools/baseline.py`, `tools/dev/audit_warn_baseline.json`). 「지금은 받아들인 건수」를 갈래 셋으로 적어 두고 어느 항목이든 늘면 엄격 빌드가 멈춥니다: `audit_db` 경고, `audit_ext` 경고·보고(로컬 원자료가 있을 때), `verify` 어긋남 수(현행 역 이름 차이, 위키 km 어긋난 쌍 등 10항목. 원천이 없는 체크아웃은 잴 수 있는 것만). 늘어난 것이 맞는 변화면 까닭을 확인하고 `NORIORI_AUDIT_REBASE=1`로 그 도구를 돌려 그 갈래만 다시 적습니다. 감사 항목의 열쇠는 제목 머리의 짧은 번호(`K01a`, `X43b`, `I036`, `E12`)이고 회귀 사례의 `checks`와 기준선이 이 번호를 씁니다. 번호는 `audit_db.py`와 `audit_ext.py`를 통틀어 하나입니다.

**변이 시험** (`python3 -I tools/mutate_dart.py`). 규칙 91개를 하나씩 깨뜨려 core·store 시험이 실패하는지 봅니다. 규칙마다 시험 전체를 돌려 약 20분이 걸리므로 CI에는 원본 문자열 대조(`--check`)만 넣고 본 실행은 로컬에서 합니다. 고치지 않은 코드에서 시험이 실패하면 돌지 않습니다.

**판 릴리스 절차** (로컬. 앱 릴리스는 태그를 올리면 `Release`가 IPA·데이터 팩·소스를 올리고, 정식 서명 APK는 로컬에서 만들어 같은 릴리스에 올립니다)
1. 내용이 바뀌면 `data/overrides/as_of.json`의 `edition`을 올립니다 (§4.5). 태그 때 `Release`가 직전 태그와 비교해 다시 확인합니다.
2. `bash tools/all.sh`를 `data/imports`가 있는 상태로 돌립니다. 원천 스냅샷이 `data/sources.lock`과 다르면 생성 앞에서 멈춥니다. 컴파일 검사 오류, `verify.py`, `check_geometry.py`, `check_ids.py`(ID 잠금, §4.2), `appsim.py` 시나리오 FAIL, `invariants.py` 위반 중 하나라도 있으면 멈춥니다. 마지막에 `tools/audit_db.py`(설계 규칙), `tools/audit_ext.py`(원자료 대조, `data/imports`가 있을 때), `tools/dev/regression/run.py`(전수 대조 지적 회귀 대조)가 돌고 지금은 단계별 건수만 보입니다. `NORIORI_AUDIT_STRICT=1`이면 오류(err) 항목, 건수 기준선보다 늘어난 항목, 남은 회귀 사례가 있을 때 멈춥니다.
3. 판 사이 재해석 시험(`packages/noriori_store/test/cross_edition_test.dart`, 로컬 CI의 store 시험, §7 재해석 행). 쿼리 계획 검사는 기록 DB 색인만 있고(`cold_start_test.dart`) 팩 쿼리는 미구현.
4. `bash tools/sync_pack.sh`. `check_edition.py`가 앱 자산의 이전 manifest와 비교해, 내용이 바뀌었는데 판이 같으면 멈춥니다. 이전 팩이 없는 깨끗한 체크아웃(CI)에서는 비교할 대상이 없어 검사하지 않습니다.
5. 병합 뒤 `gh release create v1.0.0 --target main --notes-file <파일>`로 릴리스와 태그를 함께 만들고(태그만 올려도 됨: `v0.*`은 시험판, 그 밖은 정식으로 만들어짐) 서명 전에 `git fetch --tags`를 합니다. 시험판은 `altstore.json`을 만들지 않으므로 나중에 정식으로 바꾸면 워크플로를 다시 돌리고 다시 서명합니다. 태그를 올리면 `Release`가 IPA와 데이터 팩(`noriori-pack-<판>.zip`, `manifest.json`)을 빌드 증명(attestation)과 함께 릴리스에 올립니다. 그 태그를 체크아웃해 `tools/all.sh`를 돌린 이 기기에서 `NORIORI_MANIFEST_KEY=<개인 키 경로> bash tools/release_pack.sh <태그> --upload`가 매니페스트에 서명해 `manifest.json.sig`를 같은 릴리스에 올립니다(§4.5). 정식 APK는 `--into-app`으로 릴리스 팩과 서명을 앱 자산에 넣은 뒤 만듭니다.

### 4.5 배포

데이터 팩은 앱에 포함됩니다. 내려받기(P1)를 위해 같은 파일을 묶은 `noriori-pack-<판>.zip`(안에 `manifest.json`도 듦)과 따로 `manifest.json`, `manifest.json.sig`를 GitHub Releases에도 올립니다. 서명은 사람이 오프라인 키로 합니다 (2026-11-28).

- **키**: ed25519 키 두 쌍. 하나를 잃어도 다른 하나로 서명할 수 있습니다. 개인 키는 저장소·CI 밖의 오프라인 보관 장소에만 두고, 공개 키는 `data/keys/manifest-ed25519-1.pub.pem`·`-2.pub.pem`과 앱 상수 `manifestPublicKeys`(`packages/noriori_store/lib/src/pack/pack_signature.dart`)에 같은 값으로 둡니다(`python3 -I tools/sign_manifest.py keys`로 대조).
- **서명**: 팩과 매니페스트는 `Release` 워크플로가 만들고 빌드 증명을 붙여 올립니다. 개인 키는 CI에 두지 않으므로 서명만 로컬에서 붙입니다(`tools/release_pack.sh <태그>` → `tools/release_sign.py`). 서명은 매니페스트에 하고 매니페스트가 파일마다 해시를 적으므로, CI가 만든 팩 전체를 보증합니다. 서명 전에 ① 팩 묶음과 매니페스트의 빌드 증명(`gh attestation verify`), ② 파일마다 해시·크기, ③ 같은 커밋으로 이 기기에서 만든 DB와 표마다 행 내용이 같은지를 확인하고, 하나라도 어긋나면 서명하지 않습니다. CI와 이 기기의 팩은 SQLite·타일 바이트가 달라 파일 해시로는 비교할 수 없지만 내용은 같습니다(2026-11-28 확인). 빌드가 매니페스트를 새로 쓰면 옛 서명은 지워지고(`gen_tiles.py`), `tools/sync_pack.sh`는 `build/`에 서명이 있으면 지금 매니페스트와 맞는지 확인해 맞을 때만 앱 자산에 넣고 맞지 않으면 멈춥니다.
- **앱**: 서명 파일이 있으면 공개 키 가운데 하나로 맞아야 그 판을 씁니다. 맞지 않으면 그 판을 쓰지 않습니다(`PackUnavailable`). 서명하지 않은 개발판은 그대로 씁니다. 폴더에 깔린 판도 고를 때마다 폴더 이름이 판 이름과 같은지, 서명 파일이 있으면 그 서명이 맞는지 다시 봅니다. 매니페스트의 판 이름·파일 이름은 경로를 벗어나지 않는 꼴만, 해시는 16진 64자, 크기는 2 GiB까지만 받습니다(9회차 보안 점검 2026-12-03). 내려받은 판(앱 자산과 판 이름이 다른 폴더 판)은 서명을 예외 없이 요구합니다: 서명 파일이 없거나 확인할 공개 키가 없으면 쓰지 않습니다. 앱 자산과 같은 판의 사본은 서명이 없어도 씁니다(CI가 만드는 IPA의 팩에는 서명이 없음). 내려받기(P1, 12회차)는 받은 가장 높은 판을 `support/pack_seen.json`에 적고 그보다 낮은 판은 디스크에 아무것도 쓰지 않고 거부합니다(`PackDownloader`). 받을 곳은 GitHub Releases의 `releases/latest/download/manifest.json`이고 빌드에서 `--dart-define=PACK_SOURCE`로 바꿉니다. HTTPS만, 리다이렉트 5번까지, 허용한 호스트만, 매니페스트 64 KiB·서명 1 KiB까지만 받습니다. 파일은 매니페스트 옆의 `noriori-pack-<판>.zip` 하나로 받습니다: `datasets/.tmp-<판>/`에 흘려 받되 풀린 크기 합의 110%+16 MiB를 넘으면 그 자리에서 멈추고, 받은 뒤 `PackUnzip`이 묶음을 메모리에 올리지 않고 흘려 풉니다(`dart:io`의 `RandomAccessFile`과 raw `ZLibDecoder`, STORED·DEFLATE, ZIP64 꼴도 읽음). 풀 때는 ① `/`·`\`·`:`·`..`·절대 경로 등 폴더를 벗어나는 엔트리 이름이 하나라도 있으면 묶음 전체를 거부하고(zip slip), ② 매니페스트 `files`의 이름과 정확히 같은 엔트리만 풀며(묶음 안 `manifest.json` 등은 건너뜀, 같은 이름 두 번은 거부), ③ 풀린 바이트가 매니페스트 크기를 1바이트라도 넘으면 즉시 멈추고(zip bomb), ④ 파일마다 크기·sha256을 대조하고, ⑤ 매니페스트의 파일이 하나라도 빠지면 실패입니다. 어느 하나라도 어긋나거나 취소하면 임시 폴더를 통째로 지웁니다. 모두 맞으면 묶음을 지우고 서명한 `manifest.json`·`manifest.json.sig`를 마지막에 써서(flush) `<판>/`으로 이름을 바꿉니다. 남은 공간은 묶음 상한과 풀린 파일이 함께 있을 만큼에 64 MiB를 더해 확인합니다. 진행 표시는 받는 동안은 응답 길이로 나눈 비율, 다 받은 뒤는 확인 중(풀기·해시)입니다.
- **서명 전 대조**(`tools/release_sign.py`): 빌드 증명, 파일 해시·크기, 같은 커밋 로컬 빌드와 DB 표 내용·스키마 객체(표·뷰·트리거·인덱스 정의), 글리프 해시, 타일 피처 내용(`tippecanoe-decode`로 풀어 견줌. 좌표·각도 끝자리만 기종 차이로 달라도 됨: v0.1.0 b3에서 802,306줄 가운데 6줄).

| 항목 | 내용 |
|---|---|
| `edition` | `YYYY-MM-DD` 또는 같은 날의 고침 판 `YYYY-MM-DD.N` (지금 값은 `data/overrides/as_of.json`, 예: `2026-11-05.2`). 날짜를 먼저 비교하고, 같으면 N을 수로 비교합니다. N이 없으면 0입니다 (`compareEditions`). 문자열 순서로 비교하지 않습니다 |
| `schema_version` | 정수. 앱은 자기가 지원하는 값과 같은 팩만 씁니다 |
| `min_app_build` | 정수. 이 팩을 읽을 수 있는 가장 낮은 앱 빌드 번호. 앱 빌드가 이보다 낮으면 그 팩을 쓰지 않습니다 (`pack_meta`에도 같은 값) |
| `files` | 파일마다 `sha256`, `size` |
| 필수 파일 | `master.sqlite`(배포판은 `pack-master.sqlite`를 이 이름으로), `names.sqlite`, `rail.pmtiles`, `manifest.json` |
| 선택 파일 | `rail-osm.pmtiles`, `base.pmtiles`, `glyph-*.pbf`. 형식상 선택이지만 배포하는 모든 팩(앱 자산, Releases)에 넣습니다. `rail-osm.pmtiles`가 빠지면 현행 5구간의 선이 사라집니다 |

**앱 서명은 2026-11-03에 정했습니다.** 서명이 다른 APK로 갈아타려면 앱을 지워야 하고, 앱을 지우면 기록이 사라집니다. 앱 ID는 `app.noriori`입니다 (확정).
- 정식 서명 키는 개발자 로컬 보관소에만 두고 CI에 두지 않습니다. CI는 디버그 서명만 합니다.
- GitHub APK와 Play는 같은 키를 씁니다. Play App Signing에 그 키를 등록합니다.
- F-Droid는 재현 빌드로 같은 서명을 유지할 수 있을 때만 올립니다. `maplibre_gl`이 `play-services-location`에 의존하므로 패치도 필요합니다. 안 되면 v1.0 뒤로 미룹니다.

## 5. 서버

**v1.0 범위 밖입니다.** 앱은 끝까지 서버 없이 완성합니다. 그때 쓸 생각은 [server-notes.md](server-notes.md)에 있고, 그 문서는 v1.0의 규범이 아닙니다.

요구사항은 하나입니다. **동기화와 순위 대결을 넣어도 홈 미니PC 한 대로 충분해야 합니다.** 서버는 기기가 암호화한 값을 저장하고 돌려줄 뿐 계산하지 않습니다. 이 맥에서 잰 슬롯 표는 기록 10만 건에 74.1MB, 새 변경 없는 폴링 0.002ms, 올리기 초당 734회입니다 (HTTP 제외).

| 지금 앱에 넣음 | 이유 |
|---|---|
| 사용자 기록 ID를 UUIDv7로 | 기기끼리 충돌 없음 |
| `updated_at`, `deleted_at`, `device_id` | 나중에 병합 기준의 시작값. 복원 병합에 지금도 필요 |
| 변경은 `RecordStore.apply` 한 곳 | 동기화가 끼어들 자리. UI와 다른 계층은 서버를 몰라도 됨 |
| 통계는 순수 함수 | 순위 요약을 그대로 올림 |

그 밖의 HLC, 슬롯, 전송 상태, 계정, 암호화는 만들지 않습니다. 서버 단계의 마이그레이션 한 번으로 추가합니다.

## 6. 공통

| 항목 | 정책 |
|---|---|
| 개인정보 | 분석 도구와 텔레메트리 없음. 서버를 켜지 않으면 사용자가 누를 때의 데이터셋 확인·내려받기와 지도 배경 외 통신 없음 |
| 오류 | core는 결과 타입으로 돌려줌. 기록은 어떤 경우에도 버리지 않음 |
| 로그 | 기기 안 파일만. 내보내기는 사용자가 고름 |
| 제보 | ID가 채워진 GitHub 이슈 링크 |
| 라이선스 화면 | 데이터 출처 화면(`/settings/sources`)에 출처와 파일별 조건(N02 각 판, N05, OSM 포함) 표시 (§4.0). 오픈소스 라이선스는 설정에서 |
| 외부 요청 | 수집 도구의 User-Agent 등 외부 요청에 사용자 연락처를 넣지 않음 (DESIGN §9.2와 같은 결정) |

**성능 예산** (DESIGN §12)

| 동작 | 목표 | 잡는 곳 |
|---|---|---|
| 콜드 스타트 → 지도 | 1.5초 | 통합 시험 |
| 저장 → 지도 | 100ms | 전 구간, 절반 구간 탄 상태 |
| 통계 | 200ms | 쿼리 계획 검사 + store 벤치 |
| 검색 | 50ms | 색인 벤치. 13회차 Android 프로파일 빌드 실측 36~45ms |
| 기록 화면 첫 프레임 | 300ms | 東海道本線 위젯 벤치 |
| 탑승일 변경 | 다음 프레임 | 상태표 재적용 벤치 |

## 7. 시험 전략

| 층 | 무엇 | 방법 |
|---|---|---|
| core | 날짜, 경로, 상태표, 점수, `cutSection` | 표 기반 테스트. 앱 시나리오 이식 |
| 데이터 계약 | 새 판이 앱 가정을 지키는가 | `tools/appsim.py` 시나리오를 판 릴리스 절차(§4.4)에서 재실행. FAIL은 0건을 유지 |
| 불변식 | 입력할 수 있는 기록만으로 모든 분모 단위를 채울 수 있는가, 그날 영업한 구간을 그날 날짜로 넣을 수 있는가, 크레딧이 분모 안에 있는가, 잘린 조각을 다시 펼치면 경로와 날짜가 같은가 | `tools/invariants.py`. 판 릴리스 절차에서 실행 |
| 재해석 | 판이 바뀌어도 기록의 뜻 유지 | `packages/noriori_store/test/cross_edition_test.dart`: 실제 팩(`build/pack-master.sqlite`)으로 전 계통 × 4시대(1955·1985·2005·현행) 합성 기록을 만들고, ID를 바꾼 둘째 실제 팩(변경 없음·1:1 redirect·split·tombstone)과 `min_app_build`를 올린 셋째 팩에서 `RecordStore`·`ColdStart`로 펼쳐 견줌. 로컬 CI의 store 시험에서 돎 (§7.3 동결 점검표 3번) |
| ID | 판 사이 ID 의미 유지 | `tools/check_ids.py`: `data/ids.lock`과 비교해 삭제·재사용·지문(노드 1km 이동, 이름 완전 변경, 계통의 노선 변경)·redirect(순환·끝 없음)·이름 규칙·`edge_insert` 번호를 봄(`all.sh`·로컬 CI). 규칙 시험 `tools/test_check_ids.py` (§4.2) |
| store | 마이그레이션, 쿼리 계획, `cutSection`이 경로 외 열을 전부 보존하는가, 더 새로운 `user_version` 백업을 거부하는가 | 옛 스키마 파일로 올리기 |
| UI | 표시 규칙 | 행 단위 골든 이미지 |
| 장애 | 저장·시작 중 강제 종료, 공간 부족 | 단계마다 끊고 재시작 |
| 규칙 시험 | 실제 Dart 코드의 규칙 | `tools/mutate_dart.py`. 규칙을 하나씩 깨뜨려 core·store 시험이 실패하는지 확인. 규칙을 더하면 여기에도 더함. 규칙마다 원본 문자열이 지금 코드에 꼭 한 번 있어야 하고, 하나라도 안 맞으면 시험 전에 실패(`--check`는 이 대조만 하고 코드를 고치지 않음) |
| 규칙 모델 | §3의 로컬 규칙 자체. 재설치, OS 복원, 마이그레이션 실패, 파일 손상, 깨진 백업, 시계 변경, 되돌리기, 읽지 못하는 백업 포함 | `tools/model_check.py`. `--mutate`로 규칙을 하나씩 꺼서 시험이 실패하는지도 확인. 앱을 만든 뒤 같은 시나리오를 실제 store로 다시 돌림 |
| 벤치마크 | §6 예산 | 중급 Android 실기기 |

**시험 결과** (2026-11-02의 기록. 파이썬 모델과 시뮬이고 앱 코드가 아닙니다. 지금 결과는 빌드 로그)

| 항목 | 결과 |
|---|---|
| 앱 시나리오 121건 | PASS 112, NOTE 9, FAIL 0 |
| 도달성: 입력할 수 있는 기록으로 분모 단위를 채우는가 (승계 켬·끔, 모든 등급) | 못 채운 단위 0 |
| 날짜별 도달성: 그날 영업한 구간을 그날 날짜로 넣을 수 있는가 | 못 넣는 구간 0. 예외는 `data/overrides/invariant_exceptions.json`에 사유와 함께 둔다(사용자 결정이 있을 때만). 화물선(extra)은 대상 밖 |
| 포함: 크레딧이 분모 밖으로 떨어지는가 | 0건 |
| 구간 끄기: 조각을 다시 펼치면 경로와 날짜가 같은가 (그날 고를 수 없는 표시 역에서 끊는 경우 포함) | 5,445조각 일치, 불일치 0 |
| 규칙 모델 임의 시나리오, 강제 종료 2회 조합 | 40,000건, 170건 통과 |
| 규칙 20개를 하나씩 끄기 (`--mutate`) | 20개 모두 실패로 잡힘 |

### 7.1 설계 검토를 멈추는 기준

종이 검토는 적대적 검토자에게 물으면 언제나 지적이 나오므로, 지적이 0건이 되는 것을 기준으로 삼지 않습니다. 아래를 만족하면 멈추고 구현합니다.

1. 구조 검토에서 새 테이블이나 새 상태를 요구하는 지적이 없습니다.
2. 불변식마다 실제로 돌아가는 시험이 있습니다.
3. 규칙을 끄면 시험이 실패합니다.
4. 데이터 표본의 오류를 유형별로 전수 집계했고, 체계적 유형이 남지 않았습니다.
5. 규칙으로 고친 결과는 규칙 밖에서 확인했습니다. 같은 규칙으로 다시 세면 놓친 것이 보이지 않고, 시험 통과는 모델에 넣은 시나리오만 보장합니다.

그 뒤의 세부 문제는 문서를 고치지 않고 시험을 더해서 잡습니다. 새 메커니즘을 제안하는 지적은 §0.1의 복잡도 규칙을 통과해야 합니다.

### 7.2 구현 점검표

독립 재검토에서 나온 비심각 항목입니다. §7.1대로 문서를 늘리지 않고, 해당 단계에서 시험으로 옮깁니다.

| 단계 | 항목 |
|---|---|
| 뼈대 끝 | CI 워크플로 첫 실행, iOS 실기기에서 폴더 책갈피와 백그라운드 쓰기 (사용자 기기 필요) |
| 데이터 선행 | §4.3의 남은 일, 판 사이 재해석 도구 (`tools/repro/mkpacks.py`가 시작점, §7.3) |
| 백업 | `setting`·`change_report`를 백업에 포함. `setting`의 `device_id`는 복원으로 옮기지 않음 |
| core | 완주율 표시는 내림 (99.5%가 100%로 보이지 않게), 조각 셋 이상, 이설일 경계의 대표 날짜, 재해석에서 방향 없는 닫힌 계통은 `needs_input`, 전체판 CSV의 `resolve_unknown`·`node_explicit`, UUIDv5 입력 열 명시 |

**프로브 결과** (2026-11-02. 임시 앱, 디버그 빌드, Android 에뮬레이터와 iOS 시뮬레이터. 실기기 아님): 프로브 소스는 지웠음(git 기록의 `tools/probe/`)

| 전제 | 결과 |
|---|---|
| drift + 팩 ATTACH + 읽기 풀 + 작업 격리 | 동작 (`uri: true` 조건) |
| Flutter 3.47.1 + `maplibre_gl` 0.27.1 + 로컬 `rail.pmtiles` | 양쪽 렌더링 |
| `match` 필터로 edge 11,183개 중 절반 칠하기 | 동작. 갱신 시간은 그 뒤 Android 실기기에서 잼 (§2.6) |
| Android 폴더에 백그라운드 쓰기 | 17MB 쓰기와 재읽기 172ms, 강제 종료 뒤 권한 유지 (에뮬레이터) |
| iOS 폴더 책갈피 | 선택, 저장, 재시작 뒤 복귀, 백그라운드 전환 때 쓰기 |
| 재설치 | 파일 잔존, 권한 소실, 재선택 뒤 이전 파일 읽기 |

### 7.3 1.0.0 동결 점검표

1.0.0부터는 사용자 기록에 저장된 ID와 백업 형식이 계약입니다(v0.x 사이에는 맞추지 않음, §4.2). 아래 4가지가 **모두** 구현되고 시험으로 확인된 뒤에만 DB·ID를 동결합니다. 9회차 점검 A23(2026-12-03)에 1~3이 미구현이었고, 12회차 Track 2 Stage 2B-1에 1~3을 구현했습니다.

| # | 선행 조건 | 지금 | 끝난 것으로 보는 기준 |
|---|---|---|---|
| 1 | `data/ids.lock` + 잠금 검사 | 있음(12회차): `data/ids.lock`, `tools/check_ids.py`(`--lock`·`--accept`), 시험 `tools/test_check_ids.py`, `all.sh`·로컬 CI 단계 | 노드·노선·계통·운행 계통·사업자·열람 전용 ID의 추가 전용 목록과 은퇴 목록을 만들고, `check_ids.py`가 삭제·재사용·지문(노드 1 km 이동, 이름 완전 변경, 계통의 노선 변경)·redirect 순환을 `all.sh`에서 실패로 잡음 (§4.2 검사 표) |
| 2 | redirect 읽기 | 있음(12회차): 원본 `data/source/redirects/post_freeze.json` → 팩 표 `id_redirect`(팩 스키마 5) → `NetworkReader` → `Network.resolveId`·`RouteResolver`(사슬, split은 다시 고르기, tombstone은 무효, 저장 원본 불변). 시험 `redirect_test.dart`·`pack_contract_test.dart` | 은퇴한 ID를 가리키는 기록을 앱이 읽을 때 새 ID로 옮겨 읽음(저장된 원본은 고치지 않음). 팩에 redirect 표, 계약 시험에 그 표 |
| 3 | 판 사이 재해석 시험 | 있음(12회차): `packages/noriori_store/test/cross_edition_test.dart` (§7 재해석 행) | 전 노선 × 여러 날짜의 합성 기록을 실제 팩 2개(옛 판·새 판)에서 펼쳐 뜻이 같은지 견주는 Dart 시험. 판 릴리스 절차(§4.4)에서 돎 |
| 4 | manifest 최소 앱 빌드 | 있음(10회차): `manifest.json`·`pack_meta`의 `min_app_build`, 앱은 자기 빌드보다 큰 값의 팩을 고르지 않고 자산 팩으로 돌아감(§3.6, §4.3). 매니페스트 안이라 서명 대상 | 내려받기(P1)에서 받지 않고 앱 갱신 안내(`StartNeedsAppUpdate` 경로) |

함께 볼 것: `user.sqlite` 이관 단계(`schemaSteps`)는 1 → 2(외래 키, 2026-12-04) 한 번 쓰였고, 스키마 1의 표 정의를 시험(`user_schema_test.dart`)에 못 박아 「옛 스키마 파일로 올리기」의 기준으로 씁니다. 동결 판의 스키마도 같은 꼴로 남깁니다. 동결 절차(시드 동결 5단계)는 §4.2입니다.

## 8. 구현 순서

| 단계 | 만드는 것 | 끝나는 조건 |
|---|---|---|
| **골격** | 저장소, CI, 데이터 팩, `user.sqlite`, 시작 절차, 자동 백업 파일 | 앱이 켜져서 판 번호를 표시, `model_check.py`의 강제 종료·복원 시나리오를 실제 store로 통과, 자동 백업을 Android와 iOS 실기기에서 확인 |
| **수직 슬라이스** | core 이식, 역 선택기 → 저장 → 지도 → 통계, 팩 스키마 2 | 파이썬 결과와 같음, 두 플랫폼에서 한 번 완주 |
| **데이터 선행** | ID 정리, 출처 끄기, 선형 출처 열, `node_move`, 서명, 분기 방향 (끝남. 남은 것은 §4.3) | 검색 시험, 쿼리 계획 검사, 앱 시나리오 통과 |
| **지도 벤치** | 기본 배경, 탑승 칠하기는 A로 확정 (§2.6). 남은 것은 iOS 갱신 시간 | 중급 Android 60fps, 저장 반영 100ms |
| **역 선택기** | DESIGN §8.1의 환승·분기 표시는 P0 첫 항목이다. §2.5의 스냅숏과 행 높이 캐시는 측정 뒤 | 東海道本線 벤치 통과 |
| **P0 완성** | 전국 입력, 방문, 운행 계통, 순환, 수정, 구간 끄기, 되돌리기, 백업과 자동 백업 파일, CSV 내보내기 | DESIGN §6 P0 전부 |
| **P1** | 열람 전용, 특정 연도, 승계 끔, 타임 슬라이더, 배지, 삭제한 기록, 데이터 내려받기. 사진은 v1.0 밖 | DESIGN §6 P1 전부 |
| **1950 기준일 데이터** | ① 1950~1969 폐선을 N05와 대조해 넣기 (`tools/gen_n05.py`, 판 2026-11-04.1에서 판정 끝) ② 1950~1969 국철·JR 폐선과 처음부터 사철이던 1950~1999 폐선을 `outside`에서 `normal`로 한 번에 옮겨 분모에 넣기 (판 2026-11-04.2에서 끝) (1969-12-08 이후 국철·JR, 이관 뒤 폐지 구간, 2000년 이후 사철은 이미 `normal`) ③ 열람 전용 범위 재결정 (2026-11-05에 정함, DESIGN §4.5) ④ 옛 노면전차망 (끝남, DESIGN §4.4) | ① 옛 노면전차망을 뺀 N05의 폐지 선로 전부에 등급(지도 표시 / 기록 가능 / 열람 전용 / 보류, DESIGN §4.1). ②는 ④를 기다리지 않음 ② 편입 뒤 도달성·불변식 통과, 연도별 분모가 1950부터 채워짐 ③④ 사용자 결정 |
| **공개 준비** | 시드 동결과 `ids.lock`, 채널별 서명, 나무위키 본수집, 내부 시험 | v1.0 |
| **이후** | 서버 | 홈 미니PC Docker로 두 기기 동기화 |

## 9. 결정 기록

| 결정 | 이유 | 다시 볼 조건 |
|---|---|---|
| CP932 표를 코드로 생성해 core에 넣음 | Dart 패키지는 확장 글자 2,642자를 못 읽음. 역명의 `﨑`, `髙`가 여기 있음 | 표준 라이브러리가 지원할 때 |
| 내용 ID(UUIDv5)는 store에 둠 | SHA-1이 필요하고 core는 의존이 없음. core는 ID의 재료만 만듦 | 없음 |
| 글꼴은 Pretendard 정적 세 벌을 앱에 넣음 | 쓰는 굵기만 드니 가변 글꼴보다 작음 (APK 3.3MB). 일본어는 기기 글꼴 | 굵기를 더 쓰게 될 때 |
| `MaterialApp`에 한국어 지역화 위임자를 넣음 | 없으면 `locale`이 ko여도 영어로 풀려 뒤로 가기 설명과 라이선스 화면이 영어가 됨 | 없음 |
| 규칙을 순수 Dart로, core는 I/O 없음 | 시나리오를 UI·DB 없이 돌림 | 없음 |
| ID는 시드 동결로 고정, 자연키 원장 없음 | 재생성이 없으면 재배정도 없음. 원장의 오판은 조용함 | 없음 |
| 공개·기록 ID는 영어 이름, 내부 ID만 번호. 구별되지 않으면 `_old`, 그래도 겹치면 지역 이름 | 사용자 결정 (2026-11-03·11-04). 내부 ID는 사용자 기록에 저장하지 않음 (§4.2) | 없음 |
| 출처는 모듈로 나누고 하나씩 끌 수 있게 | 사용자 결정 (2026-11-04). 문제 제기가 오면 그 출처만 빼고 다시 빌드 (§4.0) | 없음 |
| N05 선형은 `rail.pmtiles`에 함께 | 사용자 결정 (2026-11-04). 별도 타일 파일로 나누지 않고, 출처별 파일(`n05.yaml`)을 빼고 다시 빌드하면 빠지게 함 | 문제 제기가 올 때 |
| CI 워크플로는 6개(`CI`가 `Data`·`Flutter`·`Android`·`iOS`를 부르고 태그마다 `Release`), 판 릴리스 검사와 판 번호 검사는 로컬 | 사용자 결정 (2026-11-04) (§4.4) | 사용자가 정함 |
| 쓰기 DB 하나, 원본과 캐시를 한 트랜잭션에 | 두 파일을 맞추는 절차가 통째로 없어짐 | 캐시가 파일을 지나치게 키울 때 |
| 재계산은 시작할 때만, 한 트랜잭션 | 전체 재해석이 짧음 (§0.2). 배경 빌드와 경쟁이 없음 | 실기기에서 첫 화면이 몇 초 넘게 막힐 때 |
| 활성 판을 저장하지 않음 | 폴더에서 계산하므로 상태가 어긋날 수 없음 | 없음 |
| 판은 앞으로만 | 철회, 이전 판 보관, 내림 처리가 없음 | 없음 |
| 통계 캐시 없음 | SQL 결합으로 충분 (§0.2) | 실기기에서 예산을 넘을 때 |
| 구간 끄기는 기록 편집 | 별도 개체와 차감 규칙이 없음. 조각은 평범한 기록 | 없음 |
| 복원은 병합만 | 옛 파일을 잘못 골라도 새 기록이 사라지지 않음 | 없음 |
| 자동 백업 회전은 읽어서 병합이 무변경일 때만 | 복구 수단이 스스로 지워지지 않음. 병합과 같은 판정이라 새 규칙이 없음 | 없음 |
| `updated_at`은 행마다 단조 증가 | 시계가 돌아가도 같은 DB에서 고친 값은 병합에서 지지 않음 (예외는 §3.7). HLC 없이 한 줄로 해결 | 서버 단계의 HLC |
| 자동 백업은 폴더 방식만, 파일 하나 대체안 없음 | 파일 하나는 회전을 지키지 못함 | 없음 |
| 사진, 수동 백업 ZIP은 v1.0 밖 | 사용자 결정 (DESIGN v0.45) | 사용자가 정함 |
| `infer_path`, `via_nodes` 제거 | 모든 기록에 경로가 있다는 전제가 core 전체에 있음. 뜻이 정해진 적 없음 | 없음 |
| 동기화 준비는 UUID, `updated_at`, `deleted_at`, `apply` 한 곳까지 | 나머지는 서버 단계의 마이그레이션으로 가능. 쓰지 않을 규칙을 지금 검증하지 않음 | 서버 단계 |
| OS 백업은 보장으로 치지 않음 | Android 25MB 한계, iOS 사이드로드 미확인 | iOS 복원을 확인했을 때 |
| 날짜 원본은 입력값 | 데이터 정정으로 날짜가 되살아남 | 없음 |
| 판 폴더 불변 | 열린 파일 교체 문제 제거 | 저장 공간 문제 |
| feature state 안 씀 | iOS 미지원 | iOS 지원 추가 |
| 서버는 저장과 중계만, 홈 미니PC 기준 | 코드가 작고 운영자도 내용을 못 봄 | 서버 쪽 집계가 꼭 필요할 때 |
| 클라우드 연동 안 함 | 파일과 OS 백업으로 충분 | 사용자 요구 |
| 뼈대를 수직 슬라이스까지로 봄 | 사용자 지시: 앱에 기능이 보여야 뼈대다. 진짜 기록이 있어야 백업도 실기기에서 확인할 수 있음 | 없음 |
| 첫 커밋은 기능이 어느 정도 갖춰진 뒤 | 사용자 지시. 그렇게 함 | 없음 |
| 커밋 작성자는 사용자 한 명 | 사용자 결정. 도구 흔적을 남기지 않음 | 없음 |
| 앱 ID `app.noriori` | 사용자 결정. 공개 뒤에는 바꿀 수 없음 | 없음 |
| 지도 홈의 안내와 시트는 앱이 끼워 줌 | 지도 기능이 백업과 기록 기능을 몰라도 됨 (기능끼리 직접 import 금지) | 없음 |
| 저장 확인은 화면을 어둡게 하지 않음 | 시안에는 있었지만 연속 입력을 막음. 5초 뒤 사라지는 표면 충분 | 없음 |
| 지도의 현재 위치·근처 역 버튼은 v1.0 밖, 전국 보기로 대신 | 사용자 결정 (DESIGN v0.45). 위치 권한은 남은 구간의 `가까운 곳`을 처음 누를 때만 물음 | 사용자가 정함 |
| 지도 칩은 `승차만` | 사용자 지시 (2026-11-02). 미승만 보는 것보다 탄 선만 보는 일이 훨씬 많음 | 사용자가 정함 |
| 폐선은 전국 화면부터 점선 | 사용자 지시. 켜고 끄는 차이가 보여야 함 | 실기기 조정 |
| `이번 달 +km`는 날짜를 아는 기록만 | 가져온 날짜 모름 기록이 이번 달 값으로 잡히면 안 됨 | 없음 |
| 환승 번호 없는 캡슐의 점 하나는 시안의 빈 캡슐 대신 DESIGN §8.1을 따름 | DESIGN §8.1이 규범이고 시안은 단순판 | 없음 |
| 지도 필터 값은 문자열 | Android의 `Expression.Converter`가 배열 첫 값을 연산자로 읽어 숫자 배열을 조용히 망가뜨림. iOS와 같은 코드로 감 | 플러그인이 고칠 때 |

**남은 실험** (지도 벤치 단계)
- iOS의 `match` 필터 갱신 시간 (Android는 §2.6에서 잼)
- 기록이 많을 때 재해석과 통계 쿼리 시간 (실기기). 작업 격리를 넣을지 이것으로 정함 (§0.2)

**남은 실험** (골격 단계)
- Android 폴더 선택이 클라우드 드라이브를 지원하는지. 안 되면 로컬 폴더를 쓰고 클라우드는 수동 백업 JSON으로 보냄. 로컬 폴더는 실기기에서 확인함
- iOS 실기기에서 폴더 책갈피가 백그라운드 쓰기와 7일 재서명 뒤에도 유효한지. 기본 5초라 `beginBackgroundTask`가 필요함

**사용자가 할 일**
| 언제 | 할 일 |
|---|---|
| 지도 벤치 | 중급 Android 실기기 연결. 에뮬레이터는 있지만 성능 측정에는 실기기가 필요함 |
| 공개 준비 | 데이터 서명 키 2개는 2026-11-01에, Android APK 서명 키는 2026-11-03에 생성함. 키 파일과 비밀번호는 개발자 로컬 보관소에만 두고 저장소와 CI에 넣지 않음 |
| 언제든 | 국토교통성 등에서 N05 등 출처에 문제 제기가 오면 알려 줌. 그 출처를 끄고 다시 빌드함 (§4.0) |
