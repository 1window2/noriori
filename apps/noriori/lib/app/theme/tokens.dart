import 'package:flutter/material.dart';

/// 괄호 하나와 그 안내 상자의 색.
@immutable
final class NoticeTone {
  const NoticeTone({required this.bracket, required this.box, required this.title, required this.body});

  final Color bracket;
  final Color box;
  final Color title;
  final Color body;
}

/// 색 토큰 (DESIGN §7.1). 지도 스타일 JSON도 이 값에서 만든다.
///
/// 파랑과 빨강은 탄 구간과 기록 동작에만 쓴다. 녹색은 JR 구분(지도의 탄 구간·점, 기록 목록의 끝 점)에만 쓴다. 나머지는 종이와 먹이다.
/// 경로 표시의 노선 색은 토큰이 아니라 팩의 자료다(DESIGN §2.7 「노선 색을 읽는 길」).
@immutable
final class AppTokens extends ThemeExtension<AppTokens> {
  const AppTokens({
    required this.land,
    required this.water,
    required this.surface,
    required this.paper,
    required this.text,
    required this.textMuted,
    required this.textClosed,
    required this.textPassing,
    required this.routeNeutral,
    required this.hairline,
    required this.mapEdge,
    required this.track,
    required this.lineUnridden,
    required this.lineClosedUnridden,
    required this.selectorGone,
    required this.walkTransfer,
    required this.walkTransferText,
    required this.lineRidden,
    required this.lineRiddenJr,
    required this.lineRiddenSoft,
    required this.lineClosedRidden,
    required this.linePlannedJr,
    required this.linePlanned,
    required this.linePlannedText,
    required this.mapLinePlannedJr,
    required this.mapLinePlanned,
    required this.mapRailDim,
    required this.mapRailDimClosed,
    required this.onAccent,
    required this.noticeHand,
    required this.noticeClosed,
    required this.noticeSuspended,
    required this.noticeBefore,
    required this.noticeSeason,
    required this.mapBuilding,
    required this.mapBuildingOutline,
    required this.mapRoadMinor,
    required this.mapRoadMajor,
    required this.mapRoadExpress,
    required this.mapRoadCasing,
    required this.mapForeignLand,
    required this.mapForeignLine,
    required this.mapForeignName,
    required this.mapWood,
    required this.mapWaterway,
    required this.mapTerrainWater,
    required this.mapHeightLow,
    required this.mapHeightMid,
    required this.mapHeightHigh,
    required this.mapHeightPeak,
    required this.mapReliefShadow,
    required this.mapReliefHighlight,
    required this.mapReliefAccent,
  });

  static const light = AppTokens(
    land: Color(0xFFF5F0E6),
    water: Color(0xFFCFE0E6),
    surface: Color(0xFFFBF8F1),
    paper: Color(0xFFFFFDF8),
    text: Color(0xFF1F2328),
    textMuted: Color(0xFF5C6066),
    textClosed: Color(0xFF8A8478),
    textPassing: Color(0xFF8C8F93),
    routeNeutral: Color(0xFF4F5A66),
    hairline: Color(0xFFE6DFD1),
    mapEdge: Color(0xFFE6DFD1),
    track: Color(0xFFDDD6C7),
    lineUnridden: Color(0xFF7A7F86),
    lineClosedUnridden: Color(0xFFA2988A),
    selectorGone: Color(0xFFE3E6E0),
    walkTransfer: Color(0xFFD2691E),
    walkTransferText: Color(0xFFA84F10),
    lineRidden: Color(0xFF1F6FEB),
    lineRiddenJr: Color(0xFF00873C),
    lineRiddenSoft: Color(0xFFBFD6F8),
    lineClosedRidden: Color(0xFFC8352B),
    linePlannedJr: Color(0xFF4C9C6C),
    linePlanned: Color(0xFF6A88E0),
    linePlannedText: Color(0xFF3F5FC4),
    mapLinePlannedJr: Color(0xFF62B180),
    mapLinePlanned: Color(0xFF75A3E9),
    mapRailDim: Color(0xFFC1C1BE),
    mapRailDimClosed: Color(0xFFDED7CC),
    onAccent: Color(0xFFFFFFFF),
    noticeHand: NoticeTone(bracket: Color(0xFF5C6066), box: Color(0xFFEDE6D8), title: Color(0xFF1F2328), body: Color(0xFF5C6066)),
    noticeClosed: NoticeTone(bracket: Color(0xFFB9675B), box: Color(0xFFF6E2DD), title: Color(0xFF8E3324), body: Color(0xFF7E4A41)),
    noticeSuspended: NoticeTone(bracket: Color(0xFFA9802F), box: Color(0xFFF4EBD5), title: Color(0xFF7A5512), body: Color(0xFF6E5A35)),
    noticeBefore: NoticeTone(bracket: Color(0xFF8A8478), box: Color(0xFFECEAE4), title: Color(0xFF1F2328), body: Color(0xFF5C6066)),
    noticeSeason: NoticeTone(bracket: Color(0xFF3F8A55), box: Color(0xFFE1F0E4), title: Color(0xFF235C33), body: Color(0xFF3E6A4A)),
    mapBuilding: Color(0xFFEAE3D5),
    mapBuildingOutline: Color(0xFFDFD7C7),
    mapRoadMinor: Color(0xFFFDFBF7),
    mapRoadMajor: Color(0xFFF2E7CF),
    mapRoadExpress: Color(0xFFE5D2AA),
    mapRoadCasing: Color(0xFFDDD4C3),
    mapForeignLand: Color(0xFFD3D3D0),
    mapForeignLine: Color(0xFFB2B4B3),
    mapForeignName: Color(0xFF858886),
    mapWood: Color(0xFFCDE1BC),
    mapWaterway: Color(0xFF8CC6E8),
    mapTerrainWater: Color(0xFFB4DDF2),
    mapHeightLow: Color(0xFFC3DBB0),
    mapHeightMid: Color(0xFFBDD0A3),
    mapHeightHigh: Color(0xFFD6C6A4),
    mapHeightPeak: Color(0xFFCDB591),
    mapReliefShadow: Color(0xFF7A5A3C),
    mapReliefHighlight: Color(0xFFFBFBEA),
    mapReliefAccent: Color(0xFFA58A68),
  );

  static const dark = AppTokens(
    land: Color(0xFF14171C),
    water: Color(0xFF0F1F2B),
    surface: Color(0xFF1C2027),
    paper: Color(0xFF232830),
    text: Color(0xFFE8EAED),
    textMuted: Color(0xFFA7ADB5),
    textClosed: Color(0xFF8E949D),
    textPassing: Color(0xFF666C75),
    routeNeutral: Color(0xFFC3C9D1),
    hairline: Color(0xFF333A44),
    mapEdge: Color(0xFF434C58),
    track: Color(0xFF3A414C),
    lineUnridden: Color(0xFF8A919B),
    lineClosedUnridden: Color(0xFF666E7A),
    selectorGone: Color(0xFF2F3530),
    walkTransfer: Color(0xFFFF9A4D),
    walkTransferText: Color(0xFFFF9A4D),
    lineRidden: Color(0xFF5AA2FF),
    lineRiddenJr: Color(0xFF34B868),
    lineRiddenSoft: Color(0xFF27476F),
    lineClosedRidden: Color(0xFFFF6B60),
    linePlannedJr: Color(0xFF308E55),
    linePlanned: Color(0xFF3A7AF0),
    linePlannedText: Color(0xFF7DA7FF),
    mapLinePlannedJr: Color(0xFF2C9155),
    mapLinePlanned: Color(0xFF4981C8),
    mapRailDim: Color(0xFF373C42),
    mapRailDimClosed: Color(0xFF262A31),
    onAccent: Color(0xFF0B1320),
    noticeHand: NoticeTone(bracket: Color(0xFFA7ADB5), box: Color(0xFF2B2F36), title: Color(0xFFE8EAED), body: Color(0xFFA7ADB5)),
    noticeClosed: NoticeTone(bracket: Color(0xFFD98A80), box: Color(0xFF3A2624), title: Color(0xFFFFB3A8), body: Color(0xFFD9A59D)),
    noticeSuspended: NoticeTone(bracket: Color(0xFFD1A85A), box: Color(0xFF3A3220), title: Color(0xFFF0CF8A), body: Color(0xFFCDB487)),
    noticeBefore: NoticeTone(bracket: Color(0xFF8E949D), box: Color(0xFF2A2E33), title: Color(0xFFE8EAED), body: Color(0xFFA7ADB5)),
    noticeSeason: NoticeTone(bracket: Color(0xFF7FBF8E), box: Color(0xFF1F3326), title: Color(0xFFA8DDB4), body: Color(0xFF9CC4A6)),
    mapBuilding: Color(0xFF1E232B),
    mapBuildingOutline: Color(0xFF272D37),
    mapRoadMinor: Color(0xFF222831),
    mapRoadMajor: Color(0xFF2C333F),
    mapRoadExpress: Color(0xFF384150),
    mapRoadCasing: Color(0xFF1A1E25),
    mapForeignLand: Color(0xFF222B33),
    mapForeignLine: Color(0xFF3B4650),
    mapForeignName: Color(0xFF6F7B86),
    mapWood: Color(0xFF1B2E22),
    mapWaterway: Color(0xFF24597C),
    mapTerrainWater: Color(0xFF12344D),
    mapHeightLow: Color(0xFF1D3325),
    mapHeightMid: Color(0xFF263826),
    mapHeightHigh: Color(0xFF3A3226),
    mapHeightPeak: Color(0xFF4A3D2D),
    mapReliefShadow: Color(0xFF0D0906),
    mapReliefHighlight: Color(0xFF7A6A52),
    mapReliefAccent: Color(0xFF241C14),
  );

  final Color land;
  final Color water;

  /// 화면 바탕.
  final Color surface;

  /// 바탕 위에 놓인 카드와 탭 바.
  final Color paper;
  final Color text;
  final Color textMuted;
  final Color textClosed;

  /// 열차가 서지 않고 지나는 역의 이름과 점. 서는 역([text])과 한눈에 갈리게 [textMuted]보다도 흐리다. 바탕([surface])과 3:1을 넘는 불투명 색이라
  /// 투명도를 겹쳐 쓰지 않는다.
  final Color textPassing;

  /// 노선 색이 없는 구간의 색. 경로 띠와 지도 스포트라이트의 선이 같은 값을 쓴다.
  final Color routeNeutral;

  /// 구분선.
  final Color hairline;

  /// 지도 위에 뜬 판·칩과 지도 아래 패널의 테. 라이트는 구분선과 같고, 다크는 그림자가 묻히는 만큼 구분선보다 밝다.
  final Color mapEdge;

  /// 진행률 막대의 바탕.
  final Color track;
  final Color lineUnridden;
  final Color lineClosedUnridden;

  /// 역 선택기의 폐선 줄기. 사용자가 승인한 목업 색이라 지도보다 옅다.
  final Color selectorGone;

  /// 지도에서 다른 역 사이의 간접 환승(徒歩連絡)을 잇는 점선 (DESIGN §7.1·§7.5)
  final Color walkTransfer;

  /// 걸어서 갈아타는 자리의 글. 점선보다 짙어 작은 글도 읽힌다(4.5:1 이상).
  final Color walkTransferText;
  final Color lineRidden;

  /// JR·国鉄의 탄 구간과 점 (DESIGN §7.1·§7.2). 땅과의 대비는 파랑([lineRidden])과 같다(라이트 4.08, 다크 7.02).
  /// 지도와 갈래를 가리는 자리(환승역 방문 토글·방문 꼬리표·기록 줄 끝 역 점, DESIGN §8.0)에서만 쓴다.
  /// 진행률 막대·통계·히트맵과 화면의 강조는 회사와 상관없이 늘 파랑이다
  final Color lineRiddenJr;

  /// JR 외 회사의 탄 구간과 점([lineRiddenJr]과 같은 자리). 파랑([lineRidden])과 같다.
  Color get lineRiddenOther => lineRidden;

  /// 이미 탄 구간. 지금 고르는 구간([lineRidden])과 구분한다.
  final Color lineRiddenSoft;
  final Color lineClosedRidden;

  /// 「곧 탈 구간」(예정 기록)의 지도 밖 표시 (DESIGN §5.5·§7.1). 탄 선의 녹색·파랑과 같은 갈래이고 한 단계 물러선 색이다.
  /// 기록 목록·승차권·배너·날짜 대화상자의 예정 표시(속 빈 끝 점, 「예정」 칩, 테두리)에만 쓴다. 지도는 [mapLinePlanned]를 쓴다
  final Color linePlannedJr;
  final Color linePlanned;

  /// 예정 기록의 글(「예정 · D-3」).
  final Color linePlannedText;

  /// 지도·범례의 「곧 탈 구간」 흐린 실선 (DESIGN §5.5·§7.1). 탄 선 색([lineRiddenJr]·[lineRidden])을 땅([land]) 쪽으로 섞은 불투명 색이다
  /// (라이트 40%, 다크 24%: 다크는 미승 회색이 밝아 40%면 전국 배율에서 회색 사이로 가라앉았다, 2026-12-22).
  /// 탄 선보다 덜 진하고 미승 선(먹)보다는 분명하다. 시험이 ΔE·대비로 지킨다
  final Color mapLinePlannedJr;
  final Color mapLinePlanned;

  /// 지도 스포트라이트의 배경 철도망(현행·폐선, DESIGN §7.2). 미승 선 색을 땅([land])에 섞은 불투명 색이다.
  final Color mapRailDim;
  final Color mapRailDimClosed;

  /// 파랑 위의 글자.
  final Color onAccent;

  /// 괄호와 안내 상자: 이관은 베이지, 폐지는 붉은, 운휴는 누런, 개업 전은 회색, 계절 운행은 녹색 계열이다.
  final NoticeTone noticeHand;
  final NoticeTone noticeClosed;
  final NoticeTone noticeSuspended;
  final NoticeTone noticeBefore;
  final NoticeTone noticeSeason;

  /// 일반 지도의 건물과 도로 (DESIGN §7.1·§7.2). 땅과 거의 같은 종이색이라 미승 선(먹)보다 늘 조용하다.
  /// 파랑·빨강은 쓰지 않는다. 라이트의 작은 길은 크림 바탕 위 흰 길이고, 다크는 땅보다 조금 밝은 회색이다
  final Color mapBuilding;
  final Color mapBuildingOutline;
  final Color mapRoadMinor;
  final Color mapRoadMajor;

  /// 고속도로·자동차 전용도로.
  final Color mapRoadExpress;

  /// 고속도로·간선 도로의 테두리.
  final Color mapRoadCasing;

  /// 일본 밖 땅(주변국, 실효 지배 밖 섬 포함) (DESIGN §7.2). 바다 쪽으로 기운 흐린 땅 색이다.
  /// 일본 땅([land])보다 바다([water])에 가까워 일본이 늘 먼저 보이고, 바다와는 해안선을 알아볼 만큼만 다르다
  final Color mapForeignLand;

  /// 주변국의 해안선·섬·육상 국경선과 국명 (DESIGN §7.2). 둘 다 주변국 땅과 한 계열이라 일본의 경계·역 이름보다 먼저 보이지 않는다
  final Color mapForeignLine;
  final Color mapForeignName;

  /// 지형 지도의 숲과 강줄기 (DESIGN §7.1·§7.2). 숲은 연한 자연 초록이라 평야와 갈리면서 녹색 노선은 묻히지 않고, 강줄기는 가는 선이라 [mapTerrainWater]보다 조금 진하다
  final Color mapWood;
  final Color mapWaterway;

  /// 지형 지도의 바다·호수·강. 맑은 하늘색이라 초록·갈색 산지와 갈린다. 플레인·일반 지도의 물([water])은 주변국 땅과의 색 차이에 묶여 있어 따로 둔다
  final Color mapTerrainWater;

  /// 지형 지도의 고도 색: 낮은 산(초록) → 중간 산(올리브) → 높은 산(황갈색) → 고봉(갈색). 평야에는 칠하지 않는다
  final Color mapHeightLow;
  final Color mapHeightMid;
  final Color mapHeightHigh;
  final Color mapHeightPeak;

  /// 지형 지도의 산 음영: 그늘(흙 갈색), 볕, 가파른 곳. 다크는 갈색 능선의 볕으로 입체감을 낸다
  final Color mapReliefShadow;
  final Color mapReliefHighlight;
  final Color mapReliefAccent;

  @override
  AppTokens copyWith() => this;

  @override
  AppTokens lerp(AppTokens? other, double t) => t < .5 || other == null ? this : other;
}
