# noriori 아키텍처 v0.13

> 작성일: 2026-11-01 · 갱신: 2026-11-04 · 상태: **동결** (2026-11-04). 동결 뒤에는 사용자 결정이 있을 때만 DESIGN과 함께 고칩니다. 기능과 규칙은 [DESIGN.md](DESIGN.md), 구조와 저장 스키마는 이 문서가 기준입니다. 같은 내용을 두 곳에 쓰지 않습니다. 이 문서에서 `DESIGN §x`가 아닌 `§x`는 이 문서의 절입니다.
>
> 문서 정리 (2026-11-27, 구조·규칙 변화 없음): DESIGN과 두 번 적혀 있던 ID 이름(§4.2), 역 이전 노드 기준(§3.5), 등급 하향(§4.0), 폐선 분모 편입(§4.3)은 DESIGN의 해당 절을 가리키게 하고, 판별 측정값은 DESIGN §7 한 곳에 두었습니다. 끝난 단계(옛 노면전차망, 열람 전용 범위)와 워크플로 수(여섯)를 지금 상태로 맞췄습니다. 절 번호는 그대로입니다.
>
> 반영 (2026-11-28, 사용자 승인): 데이터 팩 매니페스트의 ed25519 서명과 `Release` 워크플로의 팩 업로드·빌드 증명(§4.4·§4.5). 최소 앱 버전은 아직 없습니다.
>
> v0.13 변경: 태그마다 도는 `Release` 워크플로로 서명 없는 IPA와 AltStore·SideStore 소스를 올립니다 (§4.4, 사용자 결정 2026-11-04). 다시 동결했습니다 (2026-11-04).
>
> v0.12 변경: 명세 동결 전 검토와 사용자 결정(2026-11-03·11-04)을 반영했습니다. 출처 모듈(§4.0), ID 규칙의 범위와 내부 ID 예외(§4.2), CI 워크플로 넷과 로컬 판 릴리스 절차(§4.4), 판 번호 형식(§4.5), 1950 기준일 뒤의 데이터 단계(§4.3, §8), 탈 수 없는 날짜의 경고(§3.4)를 적었습니다. 사진, 수동 백업 ZIP, 현재 위치 버튼은 v1.0에서 뺐습니다. 폴더, 라우트, 타입 이름은 코드에 맞췄습니다. 독립 재검토 뒤 사용자 결정(2026-11-04)으로 `_old`·지역 이름 ID, 환승 묶음 해시 ID 재부여, 역 이전 노드 기준(§3.5), 이관 뒤 폐선의 분모(§4.3), 저장 때 빈 유효 범위의 경고(§3.4)를 고쳤습니다.
>
> v0.11 변경: 구현 상태의 기준을 [spec-trace](spec-trace/README.md)로 옮겼습니다. 판 번호는 `data/overrides/as_of.json`의 `edition`이고, 내용이 바뀌면 반드시 올립니다. `tools/sync_pack.sh`가 검사합니다.
>
> v0.10 변경: 노리츠부시 CSV 가져오기를 넣었습니다 (DESIGN §10.2).
>
> v0.9 변경: 글꼴을 앱에 넣고 Material 문구를 한국어로 맞췄습니다 (§9, DESIGN §8.0).
>
> v0.8 변경: UI 개선안 반영 (DESIGN §8.0, §7). 기록 탭에 노선별 목록을 넣었습니다 (`browseTree`). 뼈대 구현. 빈 탭 대신 지도, 입력, 통계가 도는 수직 슬라이스를 먼저 세우도록 §8 순서를 바꿨습니다 (사용자 지시). 실기기 측정(§0.2), 구현하며 정한 규칙(§3.7), 팩 스키마 2(§4.3), 남은 일(§7.2)을 반영했습니다.
>
> v0.7 변경: 구현 전 마지막 독립 재검토. `updated_at`을 행마다 단조 증가로, 되돌리기를 새 변경으로, 회전을 읽은 파일로 한정하고 파일 하나 대체안을 없앴습니다. 구조와 스키마는 그대로입니다. 프로브 결과와 구현 점검표(§7.2)를 넣었습니다.
>
> v0.6 변경: 구현 전 마지막 skim. 독립 검토 두 건을 대조해 백업 회전, 마이그레이션 실패, 구간 끄기의 복사 범위, 백업 형식을 고치고 쓰지 않는 열을 지웠습니다. 새 테이블은 없습니다.
>
> v0.5 변경: 숲에서 나무로 내려간 재검토. v0.2~v0.4에서 쌓은 메커니즘을 측정값으로 다시 판단해 덜어 냈습니다. 쓰기 DB 하나와 교체형 데이터 팩, 저장은 한 트랜잭션, 재계산은 시작할 때만, 상태값 없는 팩 선택, 구간 끄기는 기록 편집, 서버 상세는 [server-notes.md](server-notes.md)로 분리.

## 0. 요약

- **앱이 곧 제품입니다.** 기록, 지도, 통계, 백업은 모두 기기 안에서 끝납니다.
- **저장은 둘뿐입니다.** 쓰기 가능한 `user.sqlite` 하나와, 통째로 교체하는 읽기 전용 **데이터 팩**(master, names, rail, rail-osm, base, 글리프)입니다.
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

선로망 읽기는 DB 격리에서 돌고 그동안 화면은 시작 화면이므로 **작업 격리를 아직 만들지 않습니다.** 복잡도 규칙대로 기록이 많을 때 재서 예산을 넘으면 넣습니다. 60fps는 아직 재지 않았습니다. 저장 반영 시간은 §2.6에 있습니다.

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
├─ docs/                    명세와 spec-trace(구현 상태)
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
| 작업 격리 | 아직 없음. 기록이 많을 때 재서 예산을 넘으면 `Network`, 재해석, CSV, 백업을 옮김 (§0.2) |
| drift 연결 | 쓰기 1개 + 읽기 풀. 시작 때 선로망 읽기 |

core는 저장소 인터페이스를 부르지 않습니다. store가 값을 읽어 넘기고 core는 계산만 합니다. 그래서 시나리오 시험이 DB 없이도 돕니다.

기능 폴더는 다섯입니다.

| 폴더 | 맡는 화면 |
|---|---|
| `map` | 지도 홈 |
| `record` | 기록 탭, 역 선택기, 노선 상세, 검색, 운행 계통 입력, 여정, 여러 노선 한 번에 기록, 지도 위 시트 |
| `stats` | 통계, 수집, 남은 구간, 연도별, 활동, 방문 역 |
| `settings` | 설정, 데이터 출처 |
| `data` | 백업, 복원, CSV, 삭제한 기록, 변경 소식, 시작이 막혔을 때의 화면 |

기능끼리 직접 import하지 않고 라우트와 공용 provider로만 만납니다. 지도와 기록 시트는 앱(`app/router.dart`)이 잇습니다. 경계는 `tools/check_boundaries.py`가 검사합니다.

### 2.3 화면과 라우트

| 라우트 | 화면 | 비고 |
|---|---|---|
| `/map` | 지도 홈. 큰 점수, (+) 버튼 | 하단 탭 |
| (라우트 없음) | 노선·역·표식 정보 시트, 역 방문 기록 | 지도에서 누르면 앱(`app/router.dart`)이 시트로 띄움 |
| `/record` | 노선별 목록과 탑승 기록, 여정, 여러 개 선택 삭제 | 하단 탭. (+)는 검색 |
| `/record/browse/:era/:category`, `.../:operator` | 분류 → 회사 → 노선. 각 줄에 진행률 막대 | 탭 안 (DESIGN §8.0) |
| `/record/session` | 역 선택기. 시작점은 `recordSessionProvider`에 먼저 넣고 엶. `?back=1`이면 끝낸 뒤 부른 화면으로 돌아감. 운행 계통은 `/service/:id` | 전체 화면 |
| `/record/:rideId` | 기록 수정, 재해석 답변 | `needs_input`, `partial` |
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
| `/settings/deleted` | 삭제한 기록 복원 | 설정에서 진입 |

### 2.4 상태 관리

- 루트 provider는 `sessionProvider`(`AppSession`)이고 값은 시작 때 고른 데이터 팩과 연결입니다. 선로망은 `networkProvider`(`Network`)입니다. **한 세션 안에서는 바뀌지 않습니다** (§3.6). 그래서 화면에는 팩 교체를 처리하는 코드가 없습니다.
- 사용자 기록은 drift `watch`로 흐르되, 지도·통계 쪽은 묶어서 한 번만 다시 계산합니다.
- **입력 상태는 `recordSessionProvider`(`RecordSessionController`, `RecordSessionState`) 하나가 소유합니다.** 분기 줄을 탭해 다른 노선으로 넘어가도 살아 있어야 하고(DESIGN §8), 5초 되돌리기도 앞 노선 선택을 복원해야 합니다. 화면별 `autoDispose` 상태로는 담을 수 없습니다.
- 세션 안의 선택은 `from(route, seq, node)`, `to(route, seq, node)`입니다. 계통 칩을 바꿔도 출발역을 유지하고, 운행 계통 입력이면 `serviceId`를 듭니다.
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
| 기본 배경 (일본 윤곽, 도도부현 경계) | 데이터 팩의 `base.pmtiles` | `tools/gen_base.sh`가 国土数値情報 N03에서 만듦 |
| 온라인 배경 | OpenFreeMap | 없어도 지도가 보여야 함 |
| 선로(`edge`), 역(`station`), 표식(`marker`) | `rail.pmtiles` | 판별 파일. `edge` 레이어는 N02 2020·2024판(CC BY 4.0), N02 2005·2008·2015판(商用可), N05 2024판(非商用)을 구간마다 하나씩 씀. 조건은 출처별 파일에 있음 (§4.0) |
| OSM 선로와 그 선에 맞춘 역 점 (ODbL) | `rail-osm.pmtiles` | N02에 없어 OSM으로 그린 1,299 edge(2026-11-28 빌드). 현행 5구간 46.6km도 여기에만 있음. 형식상 선택 파일이지만 배포하는 모든 팩에 넣음. 라이선스 때문에 파일만 분리. 같은 edge 번호 `n`을 씀 |
| 탑승 표시 | 필터 식 (아래) | 저장할 때 `ride_edge`에서 갱신 |
| 위치 미확인 표식 | 빌드가 만든 `map_marker` 행 | 선이 없는 폐지 구간에만 (DESIGN §7.3). 수치는 DESIGN §7의 판별 측정값 |

**탑승 칠하기는 A(필터 식)로 정했습니다** (2026-11-03 Android 실측). `maplibre_gl` 0.27의 feature state는 iOS에서 예외를 던지므로 쓰지 않습니다.

| 후보 | 방법 | 실측 | 장점 | 위험 |
|---|---|---|---|---|
| **A. 필터 식** | 타일 정수 ID `n`에 `match` 식으로 탄 구간만 고르는 레이어 | 전 구간 식 48KB | 선형 전송 없음. 미승만 보기, 노선 단독 보기, OSM 선로가 같은 방식 | 갱신 때 보이는 타일 재처리 |
| **B. 나눈 오버레이** | `edge_shape`로 만든 GeoJSON을 도도부현 단위 소스로 | 전체 3.41MB, PC 파이썬 137ms | 탄 선이 타일 재처리와 무관 | 소스와 레이어 수, 경계 구간 중복 |

실측 (중급 Android 실기기, 저장 뒤 필터 교체, 2026-11-03): 층마다 해당 구간만 보내면 절반 탄 상태 41~82ms, 거의 전부 탄 상태 58~109ms입니다. 같은 목록을 네 층에 다 보내면 79~131ms, 119~178ms였습니다. A를 채택합니다.

`in`이 아니라 `match`를 씁니다 (`in`은 선형 탐색). 칠하기는 `MapPaintPort`(`features/map/ui/map_home_screen.dart`) 뒤에 있어 다른 계층은 방식을 모릅니다. iOS의 갱신 시간은 아직 재지 않았습니다. B를 쓰지 않으므로 `edge_shape`는 배포 팩(`pack-master.sqlite`)에서 뺍니다.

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
| 삭제 | 삭제 표시(`deleted_at`)입니다. 삭제된 기록의 캐시 행은 지웁니다 |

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
| `date/date_rules.dart` (`normalizeRideDate`, `parseDateInput`, `stateOn`, `jstDate`, `floorDate`) | 날짜, 구간 → 저장 날짜, 그날의 영업 상태 | §4.6 |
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

### 3.4 변경 처리

**모든 변경은 `Change` 하나입니다.** 저장, 수정, 삭제, 구간 탭, 일괄 삭제, CSV 가져오기, 복원 모두 같습니다.

해석 순서. 저장과 재해석이 **같은 순수 함수**입니다 (기준: `tools/appsim.py`의 `record`):

1. `date_input`이 원본입니다. `date`는 계산 값입니다.
2. 범위의 하한이 기준일(1950-01-01, `floorDate`)보다 이르면 기록 범위 밖이므로 날짜 없음으로 칩니다. 화면에 설명하지 않습니다.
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

**되돌리기**는 메모리의 `Change.before`로 **새 변경**을 만들어 `apply`를 지납니다. 그 사이 자동 백업이 나갔어도 복원에서 되돌린 결과가 이깁니다. 되돌림으로 없어지는 새 행은 삭제 표시입니다. 5초가 지나면 `Change.before`는 버리고, 그 뒤의 복구는 `삭제한 기록` 화면입니다.

### 3.5 감사에서 넘어온 구현 규칙

| 항목 | 규칙 |
|---|---|
| 이관 전 날짜 | 시나노 철도선 화면의 1990년은 lineage로 앞 노선 계통을 찾아 판정하고, 저장은 그날 노선으로 |
| 펼치기 | `route_edge` 순번은 이설 계통에서 역 순번과 다름. 날짜별 그래프로 경로를 찾음 |
| 거리 | `km_cum`은 표시용. 탑승 거리는 `edge_km` 합 |
| 이설과 날짜 모름 | 선택지는 edge 조합이 아니라 시점별 경로 |
| 올가미 방향 | 고리 위 다음 역으로 판정 |
| 폐지일 없는 역 | 선로 상태까지 봄 |
| 구간 영업 | `edge_life.status='suspended'` 기간은 탑승 불가, 역 방문은 가능 |
| 숨은 끝 | 승하차 불가 끝 노드(회색)를 고르면 그 노드에서 끝나는 탑승으로 저장(fromAlighted·toAlighted=false). 끝 너머는 끝 이어짐으로 상대 노선을 이어 고름 |
| 분모 | 현행·연도·승계 끔은 `denominator_unit` 합산. 날짜가 불확실한 단위는 "판정 불가"로 뺌 |
| 분기 기간 | `route_link`의 기간을 씀 |
| 계통 칩 | 본선은 `본선`, 나머지는 `route` 이름(양 끝 역). `alias`는 CSV 변환 전용 |
| 오늘 | 기기 시간대가 아니라 JST (DESIGN §2.2) |
| ID 정정 | `id_redirect`는 읽을 때만 적용, 사용자 원본 ID를 다시 쓰지 않음 (DESIGN §2.10) |
| 역 방문 | `visit`은 노드와 `date_input`을 저장하고 묶음과 날짜는 파생. 묶음 ID는 판마다 바뀔 수 있음 |
| 역 이전 | 노드 기준(선로 위 km가 바뀌면 옛·새 노드 + `data/overrides/moved.json`, 높이만 바뀌면 노드 하나)은 DESIGN §2.2 「역 위치 이동」이 유일한 기준입니다 (사용자 결정, 2026-11-04). 이전일과 새 판 사이에 옛 노드로 저장된 기록은 `RideInterpreter`가 lineage와 `node_move`로 순서를 맞춤. 캐시에서만 바꾸고 원본은 그대로 |
| 범위 날짜 | 문자열이 아니라 (하한, 상한)으로 비교. 영업 기간과 겹치면 탈 수 있음 |
| edge 번호 | `e_` 번호는 생성 순서라 앞쪽 노선의 edge 수가 바뀌면 뒤가 밀립니다 (2026-11-06: 会津線 옛 선로 3 edge가 国鉄 쪽으로 옮겨 5,142개가 3씩 밀림). 기록 원본은 역 노드라 영향이 없지만, 번호로 edge를 가리키는 `data/overrides/source_patch`·`geometry/n05_fill.yaml`은 이전 판과 끝 역으로 대조해 옮겨야 합니다. 옮기지 않으면 km·선형 보정이 다른 edge에 붙습니다 |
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
 2. 앱 자산 팩과 datasets/의 팩 중 앱이 지원하는 스키마에서 가장 높은 판을 고름
    판 순서는 §4.5 (compareEditions). 같은 판이면 이미 폴더에 있는 쪽
    자산 팩이 뽑혔는데 폴더에 없으면 .tmp로 복사한 뒤 이름 변경
 3. 파일 크기와 헤더 확인. 깨졌으면 그 폴더를 지우고 2번으로
 4. cache_state가 (판, 앱 빌드)와 다르면 전체 재해석. 한 트랜잭션, 진행 표시, 변경 내역 저장
 5. 화면
 6. 쓰지 않는 팩 폴더 삭제
```

- 모든 단계는 다시 돌아도 같은 결과입니다. 어느 단계에서 죽어도 다음 시작이 처음부터 합니다. 마이그레이션과 4번은 트랜잭션이라 끝나지 않으면 없던 일입니다. 그래서 마이그레이션 버그는 고침 릴리스가 같은 파일을 다시 올리면 풀립니다. `PRAGMA user_version`도 같은 트랜잭션에서 씁니다 (drift 기본 동작은 따로 씀). 사본은 임시 이름으로 만들고, 남은 임시 파일은 먼저 지웁니다.
- 복원 전용 화면은 JSON 복원과 격리 파일 내보내기를 함께 제공합니다.
- 세션 중에는 교체가 없습니다. 내려받기는 폴더에 넣는 것까지만 하고, 적용은 다음 시작입니다.
- 앱 업데이트로 규칙이나 팩이 바뀌어도 같은 길입니다. OS 복원으로 폴더가 없어도 같은 길입니다.
- **판은 앞으로만 갑니다.** 잘못 낸 판은 번호를 올린 고침 판으로 덮습니다. 철회와 이전 판 보관이 없습니다.
- 재해석 결과가 같으면 조용히 넘기고, 다르면 변경 내역을 보여 줍니다. 비교는 옛 `ride_cache`로 하므로 이 표의 비교 열(상태, 날짜, km)은 바꾸지 않습니다. 사용자 스키마 변경이 캐시를 건드릴 때는 판 변경을 같은 릴리스에 넣지 않습니다.

**데이터 내려받기 (P1)**: `manifest.json`과 `.sig`를 받아 서명 확인 → 스키마와 최소 앱 버전 확인 → `.tmp-<판>/`에 내려받기 → 해시 확인 → 이름 변경. 공간이 모자라면 시작하지 않습니다. 중단되면 다음에 처음부터 받습니다. 사용자가 누를 때만 받습니다.

### 3.7 백업과 복원

| 항목 | 방식 |
|---|---|
| **자동 백업 파일 (P0)** | 사용자가 고른 위치(Android 저장소 접근, iOS 파일 앱 폴더)에 변경이 있으면 앱이 백그라운드로 갈 때 JSON을 씀. 새 파일을 다시 읽어 확인한 뒤에만 회전. 읽을 수 있는 파일 3개를 두고, 옛 파일은 **읽어서 병합해도 아무것도 안 바뀔 때만** 지움. 재설치나 OS 복원 뒤에는 옛 파일이 더 새로운 값을 갖고 있으므로 지우지 않고 병합 복원을 물음. 읽지 못한 파일(구름 자리표시자, 더 새로운 스키마, 깨진 파일)은 지우지 않고 지도 홈에 표시. 설정에 `마지막 백업 시각`, 오래됐거나 실패하면 지도 홈에 표시 |
| 수동 백업 | 같은 JSON 파일을 사용자가 고른 곳으로 내보냄. 사진과 ZIP 묶음은 v1.0 밖 (DESIGN v0.45) |
| 복원 | **병합만 있습니다.** 같은 ID는 `updated_at`이 늦은 쪽, 같으면 로컬, 없는 ID는 추가. 옛 파일을 잘못 골라도 새 기록이 사라지지 않습니다. 예외는 하나입니다: 로컬 행이 파일보다 옛것이고(OS 복원, 일부 복원) 시계가 그 사본보다 뒤처진 채 그 행을 고친 뒤 병합하면 그 행의 마지막 입력 1건이 집니다. 네 조건이 겹쳐야 하므로 받아들입니다. `user.sqlite`를 열 수 없을 때도 복원 전용 화면에서 같은 절차로 합니다 |
| 백업 형식 | 최상위에 `kind`(`noriori-backup`), `format`, `user_version`, `edition`, `app_build`, `exported_at`, `tables`. 파일은 이름이 아니라 이 머리말로 알아봅니다. 파일의 `user_version`이 앱보다 높으면 복원을 거부하고 앱 갱신을 안내. 더 낮으면 앱의 마이그레이션 순서대로 올려서 병합. 첫 공개 뒤에는 나간 파일을 고칠 수 없으므로 이 머리말은 고정 |
| 변경 판단 | 폴더에 같은 내용(행 순서 무시)의 파일이 있으면 쓰지 않고 실패로 치지 않음. 시각은 그 파일의 값을 씀. 빈 DB는 쓰지 않음: 재설치 직후일 수 있고 복원을 묻는 것이 먼저임 |
| 안내 | 지도 홈 안내의 우선순위는 병합 필요 > 실패 > 권한 소실 > 읽지 못한 파일 > 오래됨 > 폴더 없음. 바뀐 기록이 7일 넘게 백업되지 않으면 오래됨. 바뀐 것이 없으면 시간이 지나도 알리지 않음 (`backupNotice`) |
| 옛 파일 | 표 단위 `backupSteps`로 앱 버전까지 올린 뒤 병합. 단계가 없으면 읽지 못한 파일. 스키마를 올릴 때 마이그레이션과 함께 추가함 |
| 복원 전용 화면 | 격리를 둔 채 빈 `user.sqlite`와 팩으로 세션을 열어 병합함. 탭이 없음. 화면을 닫으면 격리 파일을 `quarantine/closed/`로 옮기고 지우지 않음. 닫기 전에 죽으면 복원한 행을 지키고 다시 이 화면. 같은 시각에 다시 격리해도 먼저 격리한 파일을 덮어쓰지 않음 |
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

**원본**

| 테이블 | 주요 컬럼 |
|---|---|
| `trip` | title, note |
| `ride` | trip_id?, date_input(입력 원문, 모르면 NULL), times?, train_name?, car_no?, note, service_id?(표시용), transfer_nodes[], from_alighted, to_alighted, dataset_version, import_source?, import_raw? |
| `ride_leg` | ride_id, seq, line_id, route_id, from_node, to_node, direction?, resolve_as_of?, resolve_unknown, line_label, from_label, to_label |
| `visit` | node_id, node_label, node_explicit, date_input, note |
| `photo` | owner_type, owner_id, sha256, thumb_path. 사진은 v1.0 밖이라 쓰지 않음. 표는 스키마에 남아 있음 |
| `setting` | key, value |
| `change_report` | 판 사이 변경 내역. 다시 만들 수 없으므로 원본 쪽에 둠 |

**캐시** (언제든 버리고 다시 만듦)

| 테이블 | 주요 컬럼 |
|---|---|
| `cache_state` | edition, app_build |
| `ride_cache` | ride_id, resolve_status(ok/partial/needs_input/unknown_ref/invalid/error), date, km10, effective_lo·hi |
| `ride_leg_cache` | ride_id, seq, line_id, route_id, km10 |
| `ride_edge` | edge, ride_id, leg_seq, unit_on, unit_off, effective_hi. 정수 키, `edge`, `(unit_on, effective_hi)`, `(unit_off, effective_hi)`에 인덱스 |
| `ride_node` | node, ride_id, role(승하차/통과) |
| `visit_cache` | visit_id, date, group_id |

## 4. 데이터 백엔드

### 4.0 출처 모듈

**출처는 하나씩 뺄 수 있어야 합니다** (사용자 결정, 2026-11-04). 어느 출처에서 문제 제기가 오거나 조건이 바뀌면 그 출처만 끄고 다시 빌드합니다. 모든 출처를 대조해 깨끗한 값만 씁니다 (교차 검증).

| 규칙 | 내용 |
|---|---|
| 원본 폴더 | 출처마다 `data/imports/<출처>/` (`noritsubushi`, `stationdb`, `wiki`, `wikidata`, `namuwiki`, `n02`, `n03`, `n05`, `osm`, `glyphs`). 공개하지 않는 내부 번호표 `id_map.json`만 바로 아래. git에 넣지 않습니다. 판, 받은 날, 해시는 `data/sources.lock` |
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
| **시드** (지금) | 노리츠부시 표(시드 원천이자 대조 기준. 사이트 내부 ID는 쓰지 않음), station_database, 위키, 나무위키, N02·N05·OSM에서 `data/source`를 생성. `tools/all.sh` | 로컬. `data/imports`가 필요 |
| **유지** (동결 뒤) | `data/source`와 `ids.lock`이 원본. 사람이 고치고 도구가 후보를 제안 (DESIGN §2.10) | 로컬, CI |

`all.sh`는 네트워크를 쓰지 않습니다. 원천을 새로 받는 일은 수집 도구로 따로 합니다 (`data/README.md`). `data/imports`가 있으면 시드부터 다시 만들고, 없으면(깨끗한 체크아웃, CI) 생성을 건너뛰고 저장소의 `data/source`를 컴파일, 타일, 검증합니다. `Data` 워크플로가 이 두 번째 길로 돕니다 (§4.4). **공개 준비 첫 단계에서 시드를 동결**합니다 (§4.2).

### 4.2 ID 동결

**ID 이름** (사용자 결정, 2026-11-03·11-04): 규칙은 DESIGN §2.10 「ID 형식」이 유일한 기준입니다. 요약하면 공개·기록 ID(노드 `n_`, 노선 `l_`, 계통 `r_`, 운행 계통 `s_`, 사업자 `o_`, 역 묶음 `g_`, 환승 묶음 `hub_`, 열람 전용 `a_`)는 접두사 뒤에 영어 이름이고 **숫자·해시·`_b` 금지**(`_b` 같은 이름 아닌 꼬리 금지, 남은 것은 §4.3), 내부 ID(edge `e_`, 승계 사슬 `lg`, carryover `c`)는 사용자 기록에 저장하지 않으므로 번호를 허용합니다. 이름이 겹칠 때 붙이는 순서(회사 → 노선 → `_old` → 지역 이름), 환승 묶음 이름, 지선 계통 이름, 이름 속 숫자도 DESIGN §2.10에 있습니다. ID는 불투명한 값이라 파싱하지 않고, 이름이 바뀌어도 바꾸지 않습니다.

**지금의 ID** (동결 전)

`data/source`는 시드 생성기가 판마다 다시 씁니다. `gen_source.py`는 내부 키를 공개하지 않는 표 `data/imports/id_map.json`(내부 키 → 공개 이름)으로 바꿉니다. 그런데 그 표의 키는 `uid()`가 **선착순**으로 매기는 내부 키입니다 (같은 이름이면 `g_aino_2`, `g_asahi_3`처럼 뒤에 번호). 같은 이름 항목이 앞에 끼면 내부 키가 밀려 공개 ID가 다른 실체에 붙습니다. 생성이 멈추는 것은 표에 없는 키일 때뿐입니다. edge도 일련번호라 역 하나만 끼워도 번호가 밀립니다.

표에 없는 새 항목이 생기면 `gen_source.py`가 멈춥니다. 새 노선을 넣을 때는 `NORIORI_NEW_IDS=1 bash tools/all.sh`로 내부 키를 그대로 낸 뒤 `tools/new_ids.py`가 영어 이름 ID를 표에 더합니다. 겹치면 회사 약칭, 노선 이름 순으로 붙이고, 그래도 겹치면 멈춥니다.

**앱 v1.0 공개 전에는 사용자가 없으므로** 판마다 지문 비교(아래 검사)로 밀림을 잡습니다 (저장소는 2026-11-26에 공개됐지만, 여기서 「공개」는 앱 공개입니다). 앱 공개 뒤에는 기록이 ID를 저장하므로 재생성을 멈춥니다. `id_map.json`은 공개하지 않고, 시드를 동결하면 쓰지 않습니다.

자연키 원장은 만들지 않습니다. 이름과 좌표 격자가 키이면 정정할 때 원장이 다른 역을 같은 역으로 잇거나 같은 역을 끊는데, 그 오류는 조용히 지나갑니다. 재생성 자체를 없애는 쪽이 단순합니다.

**시드 동결** (공개 준비 첫 단계)
1. §4.3의 ID 정리(열람 전용 해시 ID, 환승 묶음 해시 ID, `_b` 꼬리)를 끝냅니다. (2026-11-04 끝남)
2. `gen_source.py`의 마지막 결과를 `data/source`로 확정합니다. 이후 ID는 이 파일에 고정되고 빌드가 새로 매기지 않습니다.
3. `data/overrides`를 `data/source`에 흡수합니다.
4. `gen_source.py`는 이후 `candidates/`에 차이만 제안합니다. `all.sh`는 시드 전용으로 남깁니다. `id_map.json`은 더 쓰지 않습니다.
5. `ids.lock`을 만듭니다. 노드, 노선, 계통, 운행 계통, 사업자, 열람 전용 ID의 추가 전용 목록과 은퇴 목록입니다. 역 묶음, 환승 묶음, 내부 ID는 사용자 기록에 저장하지 않으므로 넣지 않습니다.

**검사**
| 검사 | 내용 |
|---|---|
| 삭제 금지 | 목록의 ID가 사라지면 실패. 은퇴 목록(redirect 또는 묘비 포함)에 있으면 통과 |
| 재사용 금지 | 은퇴한 ID가 다시 나오면 실패 |
| edge | 사용자 기록에 저장하지 않으므로 `split-edge` 은퇴는 자유. 재사용만 금지 |
| 지문 | 같은 ID의 좌표가 판 사이에 1km 이상 옮겨지거나 이름이 완전히 바뀌거나 계통이 다른 노선으로 옮겨지면 실패 (§7 ID 행과 같음). 사람이 확인한 변경은 `check_ids.py --accept <ID>`로 지문에 반영 (`tools/check_ids.py`) |
| redirect 순환 | redirect 사슬에 순환이 있으면 실패 |
| 이름 규칙 | 공개·기록 ID에 해시나 이름 아닌 번호가 있으면 실패 (`verify.py`) |

신역과 분할은 DESIGN §2.10의 도구로 만듭니다. 타일의 정수 `n`, `g`는 판 안에서만 유효하고 사용자 기록에 저장하지 않습니다.

### 4.3 앱을 만들기 전에 고칠 데이터

남은 일입니다 (2026-11-04 `build/master.sqlite` 기준).

| 항목 | 내용 | 근거 |
|---|---|---|
| 열람 전용 ID | 끝남 (2026-11-04). 579개를 `a_`+읽기의 로마자(노선은 영어 이름)로 다시 매김. `gen_extra.py`가 만들고, 겹치면 노선 이름, 그다음 앞 역 이름을 붙임 | §4.2 |
| 환승 묶음 ID | 끝남 (2026-11-04). 205개를 묶음 이름 규칙으로 다시 매김(`gen_wiki.py`). 겹치면 다른 역 이름을 붙임 | §4.2 |
| `_b` 꼬리 | 끝남 (2026-11-04). 옛 노드 8개는 `_old`, 새 노드는 꼬리 없는 이름, 사업자는 `o_keifuku_electric_railroad_fukui` | §4.2 |
| 지문 비교 도구 | 판 사이 같은 ID의 좌표 1km 이상 이동, 이름 완전 변경을 찾아 `id_map.json` 밀림을 잡음 | §4.2 |
| 출처 끄기 | 끝남 (2026-11-04). `data/sources.json`에서 끄고 다시 빌드. 빠진 값은 다음 출처나 등급 하향 | §4.0 |
| 선형 출처 열 | `edge.geometry_quality`는 선 유무(`precise`/`none`)만, 출처는 열 `geometry_source`(`n02`/`n05`/`osm`). `route.map_coverage`는 출처와 무관하게 선 유무로. 끝남 (2026-11-04) | 지도에 그려지는 선이 `none`으로 보임 |
| 1950~1969 폐선 | 판 2026-11-04.1에서 N05 노선 묶음 전부를 판정해 74노선을 넣음 (`tools/gen_n05.py`, 1950~1969 국철 3노선 포함). 열람 전용 102, 보류 54. 옛 노면전차망 131묶음은 따로 판정해 넣음 (DESIGN §4.4). 새 항목의 공개 ID는 `NORIORI_NEW_IDS=1`로 한 번 빌드한 뒤 `tools/new_ids.py`가 영어 이름으로 매김 (§4.2) | DESIGN §4.6 |
| 폐선 분모 편입 | 끝남 (판 2026-11-04.2). N05 판정이 끝나 한 번에 `normal`로 옮겼고 `outside`는 0입니다. 규칙(앞으로 새 범위에도 적용)은 DESIGN §2.8 O `outside` 편입 규칙, 범위별 등급은 DESIGN §4.6 표 | 사용자 결정 (2026-11-04) |
| 열람 전용 범위 | 정함 (사용자 결정 2026-11-05): 역 목록조차 불분명한 노선만. 역 목록이 전해지면 `? km`로라도 노선을 엶 (DESIGN §4.5) | 사용자 결정 |
| 옛 노면전차망 | 끝남. 일반 철도와 같은 기준으로 v1.0에 넣음 (사용자 결정 2026-11-04, 판 2026-11-05.1에 기록 가능 138노선, DESIGN §4.4) | 사용자 결정 |
| 住吉 중복 | `n_sumiyoshi_nagasaki_tram_akasako_branch`, `n_sumiyoshi_nagasaki_tram_nagasaki_tram_main` 병합 | 같은 역이 두 노드 |
| 역 이전 배포 | 끝남 (2026-11-04). `moved.json`을 master의 `node_move`(old_node, new_node, moved_on)로 배포 | §3.5 역 이전 |
| 서명, 최소 앱 버전 | 서명은 끝남 (2026-11-28): `manifest.json`과 분리한 `manifest.json.sig`(ed25519, §4.5). manifest의 최소 앱 버전은 미구현 | 정규화 없이 파일 그대로 서명 |
| 직통 표시 점검 | 양쪽 노선이 그 역에서 끝나는 JR `continue` 415행을 위키 노선도와 대조 (행 수는 2026-11-02 값, 다시 세지 않음) | 표본 5행 중 1행 오표시. 통계와 입력에는 영향 없음 |
| 분기 방향 | `route_link.side`가 빈 분기 17행(416행 중)을 채움. 손 보정은 `data/overrides/junction_side.json`(사유 포함) | 비면 아래로 그려져 반대쪽에 놓임 |
| 소소한 값 | モンキーパークモノレール線 `line.type`, 東山 역명, 東山本線 구간 km 0.1 차이 확인 | 독립 표본에서 나옴 |
| 순서 의존 키 | `_2` 같은 순서 의존 override 키 18개 확인 | §4.2 선착순 내부 키 |

**끝낸 것**
- 팩 스키마 2 (2026-11-02): 거리 정수화(`edge_km.m`, `denominator_unit.m`), 분모 기간(`date_lo`, `date_hi`), 정수 키(`edge.n`, `denominator_unit.n`, `station_group.n`), 인덱스(도도부현별 분모 2,164ms → 4.4ms), 검색 색인(`search`), 타일 필드(선로 `n`, `closed`, `fy`, `ty`, 역은 묶음 단위 `station` 레이어에 `g`, `hub`, `closed`, `fy`, `ty`, `node`, `ja`, `ko`, `en`).
- 현행 선형 공백: 현행 9,731 edge 모두 선이 있습니다 (판 2026-11-05.2, OSM 현행 구간 포함, `check_geometry` 실패 0, 예외 9).
- 폐지 구간 선형과 표식 표 `map_marker`: 선이 없는 폐지 구간에만 표식을 만듭니다. 판별 수치는 DESIGN §7 한 곳에 둡니다.
- 빌드 날짜 고정: `data/overrides/as_of.json`의 `as_of`를 오늘 대신 씁니다.
- 배포 정리: `edge_shape`, `junction`, `denominator`는 빌드 검사에만 쓰고 배포 팩(`pack-master.sqlite`)에서 뺍니다.
- 운행 계통 판과 정차역 (2026-11-08, 스키마 판은 2 그대로): `service_edition`(판 기간, `all_stops`), `service_part.edition`, `service_stop`. `NetworkReader`는 `service_edition`이 없는 옛 팩을 정차역 없는 판 하나로 읽습니다(`route_stop_gap`과 같은 방식). 별칭(`data/overrides/service_aliases.json`)은 `search`에 노선·운행 계통 항목으로만 넣습니다 (DESIGN §2.7, §14.1).
- 저장소 정리: `proto/build` 의존 제거, 시나리오 시험은 `tools/appsim.py`.
- 옛 선로 파일: OSM 폐선 선형을 별도 파일로 내는 일은 `rail-osm.pmtiles`로 끝났습니다.

**검색**: 예전 색인은 부분 일치를 못 했고 읽기가 없었습니다. 아래는 그때의 비교이고, 지금 `search`는 한 글자 토큰입니다. 운행 계통은 색인에 들어 있고 입력은 P0입니다.

| 검색어 | 지금 | 한 글자 토큰 시험 |
|---|---|---|
| `空港` | 0건 | 33건 |
| `しんじゅく` | 0건 | 17건 |
| `주쿠` | 0건 | 37건 |
| `中央快速` | 0건 | 운행 계통을 넣으면 찾음 |
| 색인 크기, 응답 | | 3.6MB, 0.1ms 안팎 |

trigram은 두 글자 역명(`新宿`)을 찾지 못해 쓰지 않습니다. 가나는 히라가나로, `ヶ`류는 한 형태로 맞춘 뒤 색인합니다.

### 4.4 CI

워크플로는 여섯입니다 (사용자 결정, 2026-11-04). `CI`가 PR과 main 푸시마다 돌며 `Data`를 한 번 부르고, 그 팩으로 `Flutter`·`Android`·`iOS`를 부릅니다. 넷 모두 PR 체크에 보입니다. `Release`는 태그마다 돕니다.
- 전에는 `Data`가 푸시·PR 양쪽에서 돌고 나머지가 `workflow_run`으로 따라 돌았습니다.
- 그 방식에는 두 문제가 있었습니다. PR 커밋마다 `Data`가 두 번 돌았고, `workflow_run` 실행은 기본 브랜치에 붙어 PR 화면에서 결과를 볼 수 없었습니다.
- 그래서 `CI`가 하위 워크플로를 `workflow_call`로 부르는 방식으로 바꿨습니다.

| 워크플로 | 언제 | 내용 |
|---|---|---|
| `CI` (`ci.yml`) | PR, main 푸시 | `Data` 다음에 `Flutter`·`Android`·`iOS`. 브랜치 푸시는 PR이 있을 때 PR로만 돌아 같은 커밋을 두 번 돌리지 않음. 같은 PR에 새로 올리면 앞 실행은 멈춤. `iOS`는 저장소가 공개라 PR에서도 돎(비공개 저장소였다면 macOS 실행 시간이 10배로 차감되어 main 푸시에서만 돌게 되어 있음). 공개 저장소라 Actions 시간이 들지 않으므로 모든 커밋에서 CI를 돌림(커밋 메시지에 `[skip ci]`를 쓰지 않음, 2026-11-27). 로컬 깨끗한 CI도 푸시 전에 계속 돌림. Actions 탭에서 손으로도 돌릴 수 있음(`workflow_dispatch`) |
| `Data` (`data.yml`) | `CI`·`Release`가 부름 | 개인 정보 검사, 의존 방향(`check_boundaries.py`), 데이터 파이프라인 재생성과 검증(`all.sh`: imports 없이 컴파일 → 글리프·타일 → `verify.py` → `check_geometry.py` → `check_ids.py` → `core_fixture.py`), 앱 시뮬과 불변식(`appsim.py`, `invariants.py`), 팩 생성(`sync_pack.sh`). `build/`와 앱 자산 팩을 3일 보관. 배지 없음 |
| `Flutter` (`flutter.yml`) | `Data` 잡 뒤 (`CI`·`Release`) | 같은 실행의 팩으로 생성 코드 diff(drift, slang), `flutter analyze`, core·store·앱 시험 |
| `Android` (`android.yml`) | `Data` 잡 뒤 (`CI`) | 같은 실행의 팩으로 릴리스 빌드. 디버그 서명 APK를 3일 보관 |
| `iOS` (`ios.yml`) | `Data` 잡 뒤 (`CI`) | 같은 실행의 팩으로 서명 없이 릴리스 빌드. 서명 안 된 IPA를 3일 보관 |
| `Release` (`release.yml`) | `v1.2.3` 태그 | 다음 순서로 돎:<br>1. 먼저 검사한다. 태그와 pubspec 버전이 같은지, 빌드 번호가 앞선 릴리스의 IPA보다 큰지, 직전 태그 뒤 `data/source`·`data/overrides`·`data/sources.json`이 바뀌었는데 `edition`이 그대로가 아닌지.<br>2. `Data`로 팩을 만들고 `Flutter` 시험을 통과한 뒤에만 서명 없는 IPA(`noriori-<버전>-b<빌드>.ipa`)와 데이터 팩(`noriori-pack-<판>.zip`, 따로 `manifest.json`)을 빌드 증명(attestation)과 함께 GitHub Releases에 올림. 매니페스트 서명(`manifest.json.sig`)은 올린 뒤 로컬에서 붙임(§4.5). 같은 태그로 다시 돌면 앞서 붙인 서명을 지우므로 다시 서명함.<br>3. 모든 릴리스의 IPA로 AltStore·SideStore 소스(`tools/altstore_source.py`, 정보는 `distribution/altstore/meta.json`)를 만들어 그 릴리스에 `altstore.json`으로 붙임. 시험판(pre-release)은 소스에 넣지 않고 이 단계를 건너뜀(`latest/download`도 시험판을 가리키지 않음).<br>소스 주소는 `releases/latest/download/altstore.json` 하나로 고정 |

README에는 Flutter, Android, iOS 배지가 있습니다(shields.io 아이콘 배지). `flutter.yml`·`android.yml`·`ios.yml`은 `CI`가 부르는 재사용 워크플로라 따로 실행 기록이 없으므로, 배지는 워크플로 상태가 아니라 main 마지막 커밋의 작업 결과(check-runs, 작업 이름 `flutter / flutter` 등)를 읽습니다. 모든 커밋에서 CI를 돌리므로(`[skip ci]` 쓰지 않음) main 마지막 커밋에는 늘 결과가 있습니다. `Data`는 배지 없이 돕니다. 정식 서명 키는 CI에 두지 않습니다 (§4.5).

`verify.py`는 CI에서도 돌지만 station_database 이름 대조는 `data/imports`가 있을 때만 합니다. `audit_ext.py`는 `data/imports`가 필요해 로컬 전용입니다. CI는 네트워크를 쓰지 않습니다.

**판 릴리스 절차** (로컬. 앱 릴리스는 태그를 올리면 `Release`가 IPA·데이터 팩·소스를 올리고, 정식 서명 APK는 로컬에서 만들어 같은 릴리스에 올립니다)
1. 내용이 바뀌면 `data/overrides/as_of.json`의 `edition`을 올립니다 (§4.5). 태그 때 `Release`가 직전 태그와 비교해 다시 확인합니다.
2. `bash tools/all.sh`를 `data/imports`가 있는 상태로 돌립니다. 컴파일 검사 오류, `verify.py`, `check_geometry.py`, `check_ids.py`(ID 잠금, §4.2), `appsim.py` 시나리오 FAIL, `invariants.py` 위반 중 하나라도 있으면 멈춥니다. 마지막에 `tools/audit_db.py`(설계 규칙), `tools/audit_ext.py`(원자료 대조, `data/imports`가 있을 때), `tools/dev/regression/run.py`(전수 대조 1·2회차 지적 회귀 대조)가 돌고 지금은 단계별 건수만 보입니다. `NORIORI_AUDIT_STRICT=1`이면 오류(err) 항목이나 남은 회귀 사례가 있을 때 멈춥니다.
3. 판 사이 재해석 비교(`tools/repro/`가 시작점, 미완), 쿼리 계획 검사(미구현).
4. `bash tools/sync_pack.sh`. `check_edition.py`가 앱 자산의 이전 manifest와 비교해, 내용이 바뀌었는데 판이 같으면 멈춥니다. 이전 팩이 없는 깨끗한 체크아웃(CI)에서는 비교할 대상이 없어 검사하지 않습니다.
5. 시험판은 병합 뒤 `gh release create v0.1.0 --prerelease --target main --notes-file <파일>`로 릴리스와 태그를 함께 만들고(태그만 올리면 `v0.*`은 시험판, 그 밖은 정식으로 만들어짐) 서명 전에 `git fetch --tags`를 합니다. 시험판을 나중에 정식으로 바꾸면 `altstore.json`이 없으므로 워크플로를 다시 돌리고 다시 서명합니다. 태그를 올리면 `Release`가 IPA와 데이터 팩(`noriori-pack-<판>.zip`, `manifest.json`)을 빌드 증명(attestation)과 함께 릴리스에 올립니다. 그 태그를 체크아웃해 `tools/all.sh`를 돌린 이 기기에서 `NORIORI_MANIFEST_KEY=<개인 키 경로> bash tools/release_pack.sh <태그> --upload`가 매니페스트에 서명해 `manifest.json.sig`를 같은 릴리스에 올립니다(§4.5). 정식 APK는 `--into-app`으로 릴리스 팩과 서명을 앱 자산에 넣은 뒤 만듭니다.

### 4.5 배포

데이터 팩은 앱에 포함됩니다. 내려받기(P1)를 위해 같은 파일과 `manifest.json`, `manifest.json.sig`를 GitHub Releases에도 올립니다. 서명은 사람이 오프라인 키로 합니다 (2026-11-28).

- **키**: ed25519 키 두 쌍. 하나를 잃어도 다른 하나로 서명할 수 있습니다. 개인 키는 저장소·CI 밖의 오프라인 보관 장소에만 두고, 공개 키는 `data/keys/manifest-ed25519-1.pub.pem`·`-2.pub.pem`과 앱 상수 `manifestPublicKeys`(`packages/noriori_store/lib/src/pack/pack_signature.dart`)에 같은 값으로 둡니다(`python3 -I tools/sign_manifest.py keys`로 대조).
- **서명**: 팩과 매니페스트는 `Release` 워크플로가 만들고 빌드 증명을 붙여 올립니다. 개인 키는 CI에 두지 않으므로 서명만 로컬에서 붙입니다(`tools/release_pack.sh <태그>` → `tools/release_sign.py`). 서명은 매니페스트에 하고 매니페스트가 파일마다 해시를 적으므로, CI가 만든 팩 전체를 보증합니다. 서명 전에 ① 팩 묶음과 매니페스트의 빌드 증명(`gh attestation verify`), ② 파일마다 해시·크기, ③ 같은 커밋으로 이 기기에서 만든 DB와 표마다 행 내용이 같은지를 확인하고, 하나라도 어긋나면 서명하지 않습니다. CI와 이 기기의 팩은 SQLite·타일 바이트가 달라 파일 해시로는 비교할 수 없지만 내용은 같습니다(2026-11-28 확인). 빌드가 매니페스트를 새로 쓰면 옛 서명은 지워지고(`gen_tiles.py`), `tools/sync_pack.sh`는 `build/`에 서명이 있으면 지금 매니페스트와 맞는지 확인해 맞을 때만 앱 자산에 넣고 맞지 않으면 멈춥니다.
- **앱**: 서명 파일이 있으면 공개 키 가운데 하나로 맞아야 그 판을 씁니다. 맞지 않으면 그 판을 쓰지 않습니다(`PackUnavailable`). 서명하지 않은 개발판은 그대로 씁니다.

| 항목 | 내용 |
|---|---|
| `edition` | `YYYY-MM-DD` 또는 같은 날의 고침 판 `YYYY-MM-DD.N` (지금 값은 `data/overrides/as_of.json`, 예: `2026-11-05.2`). 날짜를 먼저 비교하고, 같으면 N을 수로 비교합니다. N이 없으면 0입니다 (`compareEditions`). 문자열 순서로 비교하지 않습니다 |
| `schema_version` | 정수. 앱은 자기가 지원하는 값과 같은 팩만 씁니다 |
| 최소 앱 버전 | manifest에 둡니다. 미구현 |
| `files` | 파일마다 `sha256`, `size` |
| 필수 파일 | `master.sqlite`(배포판은 `pack-master.sqlite`를 이 이름으로), `names.sqlite`, `rail.pmtiles`, `manifest.json` |
| 선택 파일 | `rail-osm.pmtiles`, `base.pmtiles`, `glyph-*.pbf`. 형식상 선택이지만 배포하는 모든 팩(앱 자산, Releases)에 넣습니다. `rail-osm.pmtiles`가 빠지면 현행 5구간의 선이 사라집니다 |

**앱 서명은 첫 공개 전에 정합니다.** 서명이 다른 APK로 갈아타려면 앱을 지워야 하고, 앱을 지우면 기록이 사라집니다. 앱 ID는 `app.noriori`입니다 (확정).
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
| 검색 | 50ms | 색인 벤치 |
| 기록 화면 첫 프레임 | 300ms | 東海道本線 위젯 벤치 |
| 탑승일 변경 | 다음 프레임 | 상태표 재적용 벤치 |

## 7. 시험 전략

| 층 | 무엇 | 방법 |
|---|---|---|
| core | 날짜, 경로, 상태표, 점수, `cutSection` | 표 기반 테스트. 앱 시나리오 이식 |
| 데이터 계약 | 새 판이 앱 가정을 지키는가 | `tools/appsim.py` 시나리오를 판 릴리스 절차(§4.4)에서 재실행. FAIL은 0건을 유지 |
| 불변식 | 입력할 수 있는 기록만으로 모든 분모 단위를 채울 수 있는가, 그날 영업한 구간을 그날 날짜로 넣을 수 있는가, 크레딧이 분모 안에 있는가, 잘린 조각을 다시 펼치면 경로와 날짜가 같은가 | `tools/invariants.py`. 판 릴리스 절차에서 실행 |
| 재해석 | 판이 바뀌어도 기록의 뜻 유지 | 전 노선 × 여러 날짜의 합성 기록을 옛 판과 새 판에서 비교. 판 릴리스 절차에서 실행 (도구 미완, `tools/repro/`) |
| ID | 판 사이 ID 의미 유지 | `tools/check_ids.py`: `data/ids.lock`과 비교해 삭제·재사용·지문(노드 1km 이동, 이름 완전 변경, 계통의 노선 변경)·redirect 순환을 검사. `all.sh`에서 돎 (§4.2) |
| store | 마이그레이션, 쿼리 계획, `cutSection`이 경로 외 열을 전부 보존하는가, 더 새로운 `user_version` 백업을 거부하는가 | 옛 스키마 파일로 올리기 |
| UI | 표시 규칙 | 행 단위 골든 이미지 |
| 장애 | 저장·시작 중 강제 종료, 공간 부족 | 단계마다 끊고 재시작 |
| 규칙 시험 | 실제 Dart 코드의 규칙 | `tools/mutate_dart.py`. 규칙을 하나씩 깨뜨려 core·store 시험이 실패하는지 확인. 지금 규칙 91개(파일 기준). 결과는 spec-trace. 규칙을 더하면 여기에도 더함 |
| 규칙 모델 | §3의 로컬 규칙 자체. 재설치, OS 복원, 마이그레이션 실패, 파일 손상, 깨진 백업, 시계 변경, 되돌리기, 읽지 못하는 백업 포함 | `tools/model_check.py`. `--mutate`로 규칙을 하나씩 꺼서 시험이 실패하는지도 확인. 앱을 만든 뒤 같은 시나리오를 실제 store로 다시 돌림 |
| 벤치마크 | §6 예산 | 중급 Android 실기기 |

**시험 결과** (2026-11-02. 파이썬 모델과 시뮬이고 앱 코드가 아닙니다)

| 항목 | 결과 |
|---|---|
| 앱 시나리오 121건 | PASS 112, NOTE 9, FAIL 0 |
| 도달성: 입력할 수 있는 기록으로 분모 단위를 채우는가 (승계 켬·끔, 모든 등급) | 못 채운 단위 0 |
| 날짜별 도달성: 그날 영업한 구간을 그날 날짜로 넣을 수 있는가 | 못 넣는 구간 0. 예외는 `data/overrides/invariant_exceptions.json`에 사유와 함께 둔다(사용자 결정 2026-11-04. 北陸本線 浦本 1950-01-01~01-27: 옛 선로가 정차역이 아닌 곳에서 갈라짐. 室蘭本線 陣屋町–本輪西 옛 선로 1970-08-01~1978-10-02: 陣屋町이 화물역이 되어 그 선로에 여객이 타고 내릴 역이 없음). 화물선(extra)은 대상 밖 |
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
| 데이터 선행 | §4.3의 남은 일, 판 사이 재해석 도구 (`tools/repro/`가 시작점), 동시 멤버십이 없다는 사실에 맞춰 DESIGN §2.7·§14 문구 정리 |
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

## 8. 구현 순서

| 단계 | 만드는 것 | 끝나는 조건 |
|---|---|---|
| **골격** | 저장소, CI, 데이터 팩, `user.sqlite`, 시작 절차, 자동 백업 파일 | 앱이 켜져서 판 번호를 표시, `model_check.py`의 강제 종료·복원 시나리오를 실제 store로 통과, 자동 백업을 Android와 iOS 실기기에서 확인 |
| **수직 슬라이스** | core 이식, 역 선택기 → 저장 → 지도 → 통계, 팩 스키마 2 | 파이썬 결과와 같음, 두 플랫폼에서 한 번 완주 |
| **데이터 선행** | §4.3의 남은 일 중 1950 기준일 단계를 뺀 것 (ID 정리, 출처 끄기, 선형 출처 열, 住吉, `node_move`, 서명, 분기 방향 등) | 검색 시험, 쿼리 계획 검사, 앱 시나리오 통과 |
| **지도 벤치** | 기본 배경, 탑승 칠하기는 A로 확정 (§2.6). 남은 것은 iOS 갱신 시간 | 중급 Android 60fps, 저장 반영 100ms |
| **역 선택기** | DESIGN §8.1의 환승·분기 표시는 P0 첫 항목이다. §2.5의 스냅숏과 행 높이 캐시는 측정 뒤 | 東海道本線 벤치 통과 |
| **P0 완성** | 전국 입력, 방문, 운행 계통, 순환, 수정, 구간 끄기, 되돌리기, 백업과 자동 백업 파일, CSV 내보내기 | DESIGN §6 P0 전부 |
| **P1** | 열람 전용, 특정 연도, 승계 끔, 타임 슬라이더, 배지, 삭제한 기록, 데이터 내려받기. 사진은 v1.0 밖 | DESIGN §6 P1 전부 |
| **1950 기준일 데이터** | ① 1950~1969 폐선을 N05와 대조해 넣기 (`tools/gen_n05.py`, 판 2026-11-04.1에서 판정 끝) ② 1950~1969 국철·JR 폐선과 처음부터 사철이던 1950~1999 폐선을 `outside`에서 `normal`로 한 번에 옮겨 분모에 넣기 (판 2026-11-04.2에서 끝) (1969-12-08 이후 국철·JR, 이관 뒤 폐지 구간, 2000년 이후 사철은 이미 `normal`) ③ 열람 전용 범위 재결정 (2026-11-05에 정함, DESIGN §4.5) ④ 옛 노면전차망 (끝남, DESIGN §4.4) | ① 옛 노면전차망을 뺀 N05의 폐지 선로 전부에 등급(지도 표시 / 기록 가능 / 열람 전용 / 보류, DESIGN §4.1). ②는 ④를 기다리지 않음 ② 편입 뒤 도달성·불변식 통과, 연도별 분모가 1950부터 채워짐 ③④ 사용자 결정 |
| **공개 준비** | §4.3의 ID 정리를 끝낸 뒤 시드 동결과 `ids.lock`, 채널별 서명, 나무위키 본수집, 내부 시험 | v1.0 |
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
| CI 워크플로는 여섯(`CI`가 `Data`·`Flutter`·`Android`·`iOS`를 부르고 태그마다 `Release`), 판 릴리스 검사와 판 번호 검사는 로컬 | 사용자 결정 (2026-11-04) (§4.4). 처음 결정(v0.12)은 넷이었고 뒤에 `Release`(v0.13)와 `CI`가 더해짐 | 사용자가 정함 |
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
