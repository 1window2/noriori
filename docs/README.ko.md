<div align="center">

<img src="../distribution/readme/icon.png" width="112" height="112" alt="noriori 앱 아이콘: 파란 전동차의 앞모습">

# noriori

**일본 철도 탑승 기록 앱**<br>
탄 구간을 고르면 지도에 색이 칠해집니다.

[English](../README.md) · 한국어 · [日本語](README.ja.md)

**[iOS 설치](#설치)** · **[Android 내려받기](https://github.com/1window2/noriori/releases/latest)**

[![최신 릴리스](https://img.shields.io/github/v/release/1window2/noriori?label=release)](https://github.com/1window2/noriori/releases/latest) [![CI](https://github.com/1window2/noriori/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/1window2/noriori/actions/workflows/ci.yml?query=branch%3Amain)

<br>

<img src="../distribution/readme/ko/01-map.webp" width="144" alt="간사이 지역에서 탄 노선은 색으로, 나머지는 회색으로 그린 지도와 완주율 10.5%"> <img src="../distribution/readme/ko/02-spotlight.webp" width="144" alt="야스에서 간사이 공항까지 하루카의 경로를 노선 색으로 보여 주는 지도 스포트라이트와 지나는 5개 노선"> <img src="../distribution/readme/ko/03-station.webp" width="144" alt="지도 아래에 열린 오사카역 패널과 도카이도 본선 아래에 묶인 운행 계통"> <img src="../distribution/readme/ko/04-stats.webp" width="144" alt="전체 비율과 곧 완주할 노선을 보여 주는 통계">

</div>

## 기능

### 탄 그대로 기록

- 노선과 역 2개를 골라 기록. 여러 노선을 갈아탔다면 출발역과 도착역만 정하고 경로 후보(최대 5개)에서 선택. 첫 후보는 타는 시간·환승·걷는 시간으로 결정
- 경로 그림에서 갈라지고 합쳐지는 곳을 확인하고, 원하는 경로가 없으면 경유역 추가
- 내려서 환승한 역과 직통으로 지나간 역을 구분하고, 우에노도쿄라인처럼 실제로 탄 운행 계통 선택. 지금과 옛 운행 계통 417개를 수록하고, 확인된 고유 색과 노선 기호로 표시
- 하루카나 쿠로시오 같은 열차로도 기록. 지금과 옛 애칭 열차 274개를 수록하고, 확인된 시각표가 있으면 탄 날의 정차역을 기준으로 표시. 열차가 지나는 여러 노선은 한꺼번에 기록
- 한 번에 기록한 구간은 목록에서 한 묶음으로 표시하고 한꺼번에 수정
- 앞으로 탈 구간도 1년 뒤까지 기록. 지도에 흐리게 표시하고, 타는 날부터 집계

### 얼마나 탔는지 한눈에

- 노선·회사·도도부현·연도별 통계
- 완주한 노선·회사·도도부현과 지나간 역 수에 따른 배지
- 곧 완주할 노선과 가까운 곳의 남은 구간
- 지도 스포트라이트로 노선·운행 계통·열차 하나만 고유 색으로 강조하고 나머지는 흐리게 표시. 노선 단독 보기에서는 그 노선만 남기고 내 기록까지 표시. 두 화면 모두 환승역을 그 노선의 선 위에 표시
- 역 패널은 짧은 요약부터 전체 화면까지 3단계로 열림. 노선마다의 공식 기호와 역 번호, 노선별로 묶은 운행 계통, 그 역에 서는 열차 확인
- 플레인·일반·지형 지도, 각각 라이트·다크 지원. 철도 노선망과 노선도는 오프라인에서도 사용 가능하고, 호수·강·도로·건물·지형은 온라인일 때 표시

### 사라진 노선까지

- 1950년 1월 1일 이후에 영업한 모든 여객 노선 수록. JR과 국철, 사철, 지하철, 노면전차, 모노레일, 케이블카는 물론 그 뒤 폐지된 노선도 포함. 데이터 판 2027-01-01.2 기준 노선 1,211개, 역 15,304곳
- 폐선은 실제로 달리던 자리에 그리고, 옮긴 역은 옛 자리에도 점으로 표시
- 탄 날짜를 넣으면 역·거리·환승·직통을 그날의 노선망 기준으로 기록
- 환승역은 역 이름이 아니라 철도 회사의 공식 환승 안내 기준. 교토의 카라스마역과 시조역처럼 걸어서 갈아타는 경로도 포함

### 기록은 내 기기에

- 계정·광고·추적 없음. 기록은 기기에 저장하고, 직접 고른 폴더에 자동 백업
- 노리츠부시(乗りつぶしオンライン)에서 내보낸 CSV를 가져오고, 같은 형식으로 내보내기
- 탑승 기록은 CSV로, 전체 데이터는 JSON 백업 파일 하나로 내보내기
- 한국어·일본어·영어 지원

## 설치

### iOS

AltStore Classic이나 SideStore에 아래 주소를 추가합니다.

```
https://github.com/1window2/noriori/releases/latest/download/altstore.json
```

1. `Sources`를 엽니다.
2. `+`를 누르고 주소를 붙여 넣습니다.
3. 소스를 추가하고 noriori를 설치합니다.

새 버전이 나오면 같은 곳에 업데이트로 표시됩니다.

두 앱이 모두 없다면 먼저 설치해야 합니다. noriori와는 별개의 프로젝트이며, 설치 방법은 공식 안내에 있습니다(영어): [AltStore Classic](https://faq.altstore.io/altstore-classic/how-to-install-altstore-macos) ([Windows](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows)) · [SideStore](https://docs.sidestore.io/docs/installation/prerequisites)

<details>
<summary>iOS 설치 참고 사항</summary>
<br>

- iOS 15 이상이 필요합니다.
- 무료 Apple ID로 설치한 앱은 7일마다 다시 서명해야 합니다.
- AltStore PAL은 Apple의 공증을 받은 앱만 설치하므로 noriori를 설치할 수 없습니다.
- `.ipa` 파일은 [릴리스 페이지](https://github.com/1window2/noriori/releases/latest)에 있습니다. 시험판(0.x)은 소스에 나오지 않습니다.

</details>

### Android

[최신 릴리스](https://github.com/1window2/noriori/releases/latest)에서 `.apk` 파일을 내려받아 엽니다. Android 7.0 이상이 필요합니다. 새 버전은 기존 앱 위에 그대로 설치하면 되고, 기록은 남습니다.

### 데이터 업데이트

새 철도 데이터는 앱을 업데이트하지 않아도 설정에서 내려받을 수 있고, 이 프로젝트의 Ed25519 키로 서명된 데이터만 적용됩니다. 확인 방법은 [SECURITY.md](../SECURITY.md#verifying-a-release-yourself)(영어)에 있습니다.

## 철도 데이터

노선과 사업자는 일본 국토교통성의 『鉄道要覧』 같은 공식 자료를 따릅니다. 선로 모양은 국토지리원, 국토수치정보, OpenStreetMap 자료로 만들었습니다. 날짜·거리·역 이름의 읽는 법은 회사 연혁과 공식 통계 등 공개 자료와 대조했고, 고친 값에는 출처를 남겼습니다. [데이터 자세히 보기](../data/README.md) · [현재 수치](db-status.md)

### 자료를 찾습니다

공개 자료만으로 확인하지 못한 사실이 있습니다. 옛 시각표에 실린 애칭 열차의 정차역, 직통 운행의 시작일, 위치를 모르는 폐역, 1940~60년대 노면전차 정류장과 전쟁 중의 휴지 등입니다. 이런 값은 범위나 추정, 빈칸으로 두고 있습니다. 무엇이 필요하고 어떻게 알리는지는 [자료를 찾습니다](help-wanted.ko.md)에 정리했습니다.

회사 연혁, 시각표, 공문서, 옛 노선도, 역명판 사진처럼 확인할 수 있는 자료가 있다면 [이슈](https://github.com/1window2/noriori/issues)로 알려 주세요. 자료 이름과 연도, 쪽수만으로도 큰 도움이 됩니다.

## 개발

Flutter 앱과 Python 데이터 도구로 이루어져 있습니다. 빌드에는 Flutter stable, Python 3, tippecanoe가 필요합니다.

```bash
bash tools/all.sh        # 데이터 팩 만들기
bash tools/sync_pack.sh  # 앱에 복사
cd apps/noriori && flutter run
```

`bash tools/ci_local.sh`는 현재 커밋에 전체 검사를 돌립니다. 설계는 [DESIGN.md](DESIGN.md)와 [ARCHITECTURE.md](ARCHITECTURE.md)에 있습니다. 보안 문제는 [SECURITY.md](../SECURITY.md)(영어)에 적힌 방법으로 알려 주세요.

## 라이선스

- 코드는 [Apache License 2.0](../LICENSE), 데이터는 아래를 빼고 [CC BY-SA 4.0](../data/LICENSE)
- 선로 모양은 원 자료의 조건을 따름. OpenStreetMap 선형(ODbL 1.0)은 별도 파일에 두고 기본 데이터베이스와 섞지 않음
- 국토수치정보 철도 시계열 데이터(N05)에서 온 값(주로 폐선과 폐역)은 비상업적 용도로만 사용 가능

자세한 조건과 출처 표시는 [NOTICE](../NOTICE)(영어)와 [data/NOTICE.md](../data/NOTICE.md)에 있습니다. 스크린샷의 배경 지도: OpenFreeMap © OpenMapTiles, data from OpenStreetMap. 지형: [Terrain Tiles](https://github.com/tilezen/joerd/blob/master/docs/attribution.md) (Mapzen; SRTM, GMTED2010: U.S. Geological Survey; ETOPO1: NOAA).

noriori는 무료 비상업 프로젝트이며 어떤 철도 회사와도 관련이 없습니다. 노선 이름과 노선 기호의 권리는 각 권리자에게 있고, 노선을 구별하는 데만 씁니다.
