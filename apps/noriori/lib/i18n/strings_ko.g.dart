///
/// Generated file. Do not edit.
///
// coverage:ignore-file
// ignore_for_file: type=lint, unused_import
// dart format off

part of 'strings.g.dart';

// Path: <root>
typedef TranslationsKo = Translations; // ignore: unused_element
class Translations with BaseTranslations<AppLocale, Translations> {
	/// Returns the current translations of the given [context].
	///
	/// Usage:
	/// final t = Translations.of(context);
	static Translations of(BuildContext context) => InheritedLocaleData.of<AppLocale, Translations>(context).translations;

	/// You can call this constructor and build your own translation instance of this locale.
	/// Constructing via the enum [AppLocale.build] is preferred.
	Translations({Map<String, Node>? overrides, PluralResolver? cardinalResolver, PluralResolver? ordinalResolver, TranslationMetadata<AppLocale, Translations>? meta})
		: assert(overrides == null, 'Set "translation_overrides: true" in order to enable this feature.'),
		  _meta = meta ?? TranslationMetadata(
		    locale: AppLocale.ko,
		    overrides: overrides ?? {},
		    cardinalResolver: cardinalResolver,
		    ordinalResolver: ordinalResolver,
		  ) {
		_meta.setFlatMapFunction(_flatMapFunction);
	}

	/// Metadata for the translations of <ko>.
	final TranslationMetadata<AppLocale, Translations> _meta;
	@override TranslationMetadata<AppLocale, Translations> get $meta => _meta;

	/// Access flat map
	dynamic operator[](String key) => _meta.getTranslation(key);

	late final Translations _root = this; // ignore: unused_field

	Translations $copyWith({TranslationMetadata<AppLocale, Translations>? meta}) => Translations(meta: meta ?? this.$meta);

	// Translations
	late final Translations$app$ko app = Translations$app$ko._(_root);
	late final Translations$common$ko common = Translations$common$ko._(_root);
	late final Translations$tabs$ko tabs = Translations$tabs$ko._(_root);
	late final Translations$start$ko start = Translations$start$ko._(_root);
	late final Translations$map$ko map = Translations$map$ko._(_root);
	late final Translations$spotlight$ko spotlight = Translations$spotlight$ko._(_root);
	late final Translations$record$ko record = Translations$record$ko._(_root);
	late final Translations$stats$ko stats = Translations$stats$ko._(_root);
	late final Translations$settings$ko settings = Translations$settings$ko._(_root);
	late final Translations$search$ko search = Translations$search$ko._(_root);
	late final Translations$session$ko session = Translations$session$ko._(_root);
	late final Translations$data$ko data = Translations$data$ko._(_root);
	late final Translations$importing$ko importing = Translations$importing$ko._(_root);
	late final Translations$ticket$ko ticket = Translations$ticket$ko._(_root);
	late final Translations$sources$ko sources = Translations$sources$ko._(_root);
	late final Translations$editRide$ko editRide = Translations$editRide$ko._(_root);
	late final Translations$split$ko split = Translations$split$ko._(_root);
	late final Translations$lineDetail$ko lineDetail = Translations$lineDetail$ko._(_root);
	late final Translations$service$ko service = Translations$service$ko._(_root);
	late final Translations$train$ko train = Translations$train$ko._(_root);
	late final Translations$confirmDelete$ko confirmDelete = Translations$confirmDelete$ko._(_root);
	late final Translations$deleted$ko deleted = Translations$deleted$ko._(_root);
	late final Translations$complete$ko complete = Translations$complete$ko._(_root);
	late final Translations$collection$ko collection = Translations$collection$ko._(_root);
	late final Translations$visits$ko visits = Translations$visits$ko._(_root);
	late final Translations$remaining$ko remaining = Translations$remaining$ko._(_root);
	late final Translations$news$ko news = Translations$news$ko._(_root);
	late final Translations$transferKind$ko transferKind = Translations$transferKind$ko._(_root);
	late final Translations$journey$ko journey = Translations$journey$ko._(_root);
	late final Translations$years$ko years = Translations$years$ko._(_root);
	late final Translations$trip$ko trip = Translations$trip$ko._(_root);
	late final Translations$mapSheet$ko mapSheet = Translations$mapSheet$ko._(_root);
	List<String> get countryNames => [
		'러시아',
		'대한민국',
		'북한',
		'중국',
		'대만',
		'필리핀',
	];
	List<String> get prefNames => [
		'홋카이도',
		'아오모리',
		'이와테',
		'미야기',
		'아키타',
		'야마가타',
		'후쿠시마',
		'이바라키',
		'도치기',
		'군마',
		'사이타마',
		'치바',
		'도쿄',
		'가나가와',
		'니가타',
		'도야마',
		'이시카와',
		'후쿠이',
		'야마나시',
		'나가노',
		'기후',
		'시즈오카',
		'아이치',
		'미에',
		'시가',
		'교토',
		'오사카',
		'효고',
		'나라',
		'와카야마',
		'돗토리',
		'시마네',
		'오카야마',
		'히로시마',
		'야마구치',
		'도쿠시마',
		'카가와',
		'에히메',
		'고치',
		'후쿠오카',
		'사가',
		'나가사키',
		'구마모토',
		'오이타',
		'미야자키',
		'가고시마',
		'오키나와',
	];
	late final Translations$date$ko date = Translations$date$ko._(_root);
	late final Translations$pack$ko pack = Translations$pack$ko._(_root);
	late final Translations$planned$ko planned = Translations$planned$ko._(_root);
	late final Translations$station$ko station = Translations$station$ko._(_root);
}

// Path: app
class Translations$app$ko {
	Translations$app$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: 'noriori'
	String get name => 'noriori';

	/// ko: '불러오기 실패'
	String get loadFailed => '불러오기 실패';

	/// ko: '불러오기 실패 · 앱 다시 열기 필요'
	String get reopen => '불러오기 실패 · 앱 다시 열기 필요';
}

// Path: common
class Translations$common$ko {
	Translations$common$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: 'JR'
	String get jr => 'JR';

	/// ko: 'JR 외'
	String get nonJr => 'JR 외';

	/// ko: '이름 없음'
	String get unnamed => '이름 없음';
}

// Path: tabs
class Translations$tabs$ko {
	Translations$tabs$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '지도'
	String get map => '지도';

	/// ko: '기록'
	String get record => '기록';

	/// ko: '통계'
	String get stats => '통계';

	/// ko: '설정'
	String get settings => '설정';
}

// Path: start
class Translations$start$ko {
	Translations$start$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '준비하는 중'
	String get loading => '준비하는 중';

	/// ko: '앱 업데이트 필요'
	String get updateTitle => '앱 업데이트 필요';

	/// ko: '더 새로운 앱에서 저장된 기록. 기록은 안전하게 보관 중'
	String get updateBody => '더 새로운 앱에서 저장된 기록. 기록은 안전하게 보관 중';

	/// ko: '기록 열기 실패'
	String get retryTitle => '기록 열기 실패';

	/// ko: '기록은 안전. 잠시 뒤 재시도'
	String get retryBody => '기록은 안전. 잠시 뒤 재시도';

	/// ko: '계속 실패하면 앱 업데이트 확인'
	String get retryHint => '계속 실패하면 앱 업데이트 확인';

	/// ko: '기록 파일 손상'
	String get restoreTitle => '기록 파일 손상';

	/// ko: '손상된 파일은 보관됨. 백업에서 복원 가능'
	String get restoreBody => '손상된 파일은 보관됨. 백업에서 복원 가능';

	/// ko: '다시 시도'
	String get retry => '다시 시도';

	/// ko: '저장 공간 부족'
	String get noSpaceTitle => '저장 공간 부족';

	/// ko: '기록은 안전. 공간 확보 뒤 재시도'
	String get noSpaceBody => '기록은 안전. 공간 확보 뒤 재시도';

	/// ko: '복원하기'
	String get restoreAction => '복원하기';

	/// ko: '자세히'
	String get details => '자세히';

	/// ko: '코드 $code'
	String errorCode({required Object code}) => '코드 ${code}';

	/// ko: '기록 파일 내보내기'
	String get rescue => '기록 파일 내보내기';

	/// ko: '지금 기록을 파일 하나로 공유 · 다른 기기나 재설치 뒤 복원 가능'
	String get rescueHint => '지금 기록을 파일 하나로 공유 · 다른 기기나 재설치 뒤 복원 가능';

	/// ko: '지금 기록 파일의 원본을 그대로 공유'
	String get rescueOriginalHint => '지금 기록 파일의 원본을 그대로 공유';

	/// ko: '기록 파일 내보냄'
	String get rescued => '기록 파일 내보냄';

	/// ko: '기록 파일 원본 내보냄'
	String get rescuedOriginal => '기록 파일 원본 내보냄';

	/// ko: '백업 형식으로 읽지 못해 원본 파일로 내보냄'
	String get rescuedRaw => '백업 형식으로 읽지 못해 원본 파일로 내보냄';

	/// ko: '내보낼 기록 파일 없음'
	String get rescueNone => '내보낼 기록 파일 없음';

	/// ko: '기록 파일 내보내기 실패'
	String get rescueFailed => '기록 파일 내보내기 실패';
}

// Path: map
class Translations$map$ko {
	Translations$map$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '모든 노선 보기'
	String get soloOff => '모든 노선 보기';

	/// ko: '기록'
	String get add => '기록';

	/// ko: '노선이나 역 찾기'
	String get search => '노선이나 역 찾기';

	/// ko: '폐선'
	String get closed => '폐선';

	/// ko: '역 이름'
	String get names => '역 이름';

	/// ko: '전국 보기'
	String get wholeJapan => '전국 보기';

	/// ko: '지도 스타일'
	String get mapStyle => '지도 스타일';

	/// ko: '플레인 지도'
	String get mapStylePlain => '플레인 지도';

	/// ko: '도도부현 경계만'
	String get mapStylePlainDesc => '도도부현 경계만';

	/// ko: '일반 지도'
	String get mapStyleStandard => '일반 지도';

	/// ko: '도로·건물·지명'
	String get mapStyleStandardDesc => '도로·건물·지명';

	/// ko: '지형 지도'
	String get mapStyleTerrain => '지형 지도';

	/// ko: '일반 지도 + 산지·숲·강'
	String get mapStyleTerrainDesc => '일반 지도 + 산지·숲·강';

	/// ko: '첫 탑승 기록'
	String get firstRide => '첫 탑승 기록';

	/// ko: '노선 선택 후 역 2개 누르기'
	String get firstRideHint => '노선 선택 후 역 2개 누르기';

	/// ko: '$km km 남음'
	String left({required Object km}) => '${km} km 남음';

	/// ko: '이어서 타기'
	String get continueTitle => '이어서 타기';

	/// ko: '이어서 타기 목록 펼치기'
	String get sheetHandle => '이어서 타기 목록 펼치기';

	/// ko: '연도'
	String get year => '연도';

	/// ko: '그해까지 탄 구간만 색 표시'
	String get yearHint => '그해까지 탄 구간만 색 표시';

	/// ko: '도도부현'
	String get heat => '도도부현';

	/// ko: '범례'
	String get legend => '범례';

	/// ko: '나침반'
	String get compass => '나침반';

	/// ko: '지도 출처 정보'
	String get about => '지도 출처 정보';

	/// ko: '노선'
	String get legendLines => '노선';

	/// ko: '역'
	String get legendStations => '역';

	/// ko: '그 밖'
	String get legendOther => '그 밖';

	/// ko: '표시 꺼짐'
	String get legendOff => '표시 꺼짐';

	/// ko: '탄 구간 · JR·국철'
	String get legendRiddenJr => '탄 구간 · JR·국철';

	/// ko: '탄 구간 · JR 외'
	String get legendRiddenOther => '탄 구간 · JR 외';

	/// ko: '안 탄 구간'
	String get legendUnridden => '안 탄 구간';

	/// ko: '지나간 역'
	String get legendPassed => '지나간 역';

	/// ko: '승하차·방문한 역'
	String get legendStepped => '승하차·방문한 역';

	/// ko: '환승역'
	String get legendTransfer => '환승역';

	/// ko: 'JR·JR 외 함께 탄 역'
	String get legendMixed => 'JR·JR 외 함께 탄 역';

	/// ko: '탄 폐선'
	String get legendClosedRidden => '탄 폐선';

	/// ko: '안 탄 폐선'
	String get legendClosedUnridden => '안 탄 폐선';

	/// ko: '위치 미확인 폐선'
	String get legendClosedUnknown => '위치 미확인 폐선';

	/// ko: '도도부현 탄 비율'
	String get legendHeat => '도도부현 탄 비율';

	late final Translations$map$chip$ko chip = Translations$map$chip$ko._(_root);

	/// ko: '완주율 $percent'
	String completion({required Object percent}) => '완주율 ${percent}';
}

// Path: spotlight
class Translations$spotlight$ko {
	Translations$spotlight$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '노선 색 지도 · 내 기록 숨김'
	String get mode => '노선 색 지도 · 내 기록 숨김';

	/// ko: '노선 색 지도 닫기'
	String get close => '노선 색 지도 닫기';

	/// ko: '대상 맞춤'
	String get fit => '대상 맞춤';

	/// ko: '지도에서 보기, $station 기준'
	String mapFrom({required Object station}) => '지도에서 보기, ${station} 기준';

	/// ko: '$name 지도에서 보기'
	String mapOf({required Object name}) => '${name} 지도에서 보기';

	/// ko: '정차'
	String get stop => '정차';

	/// ko: '통과'
	String get pass => '통과';

	/// ko: '기준역'
	String get anchor => '기준역';

	/// ko: '경로 밖'
	String get outside => '경로 밖';

	/// ko: '정차역 미확인'
	String get unknown => '정차역 미확인';

	/// ko: '위치 미상'
	String get noPosition => '위치 미상';

	/// ko: '$year년 기준'
	String asOf({required Object year}) => '${year}년 기준';

	/// ko: '$name에 지도 맞춤'
	String refocus({required Object name}) => '${name}에 지도 맞춤';

	/// ko: '노선 목록 펼치기'
	String get linesOpen => '노선 목록 펼치기';

	/// ko: '노선 목록 접기'
	String get linesClose => '노선 목록 접기';

	/// ko: '일부 열차·방향 정차'
	String get legendPartial => '일부 열차·방향 정차';

	/// ko: '폐선 구간'
	String get legendClosed => '폐선 구간';

	/// ko: '다른 갈래'
	String get legendAlt => '다른 갈래';

	/// ko: '(other) {정차 $n}'
	String stops({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '정차 ${n}',
	);

	/// ko: '(other) {통과 $n}'
	String passes({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '통과 ${n}',
	);

	/// ko: '(other) {역 $n곳}'
	String stations({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '역 ${n}곳',
	);

	/// ko: '(other) {노선 $n개}'
	String lines({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '노선 ${n}개',
	);
}

// Path: record
class Translations$record$ko {
	Translations$record$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '$name 탑승'
	String viaService({required Object name}) => '${name} 탑승';

	/// ko: '기록 없음'
	String get empty => '기록 없음';

	/// ko: '노선별 목록이나 검색에서 첫 탑승 기록'
	String get emptyHint => '노선별 목록이나 검색에서 첫 탑승 기록';

	/// ko: '기록 추가'
	String get add => '기록 추가';

	/// ko: '날짜 모름'
	String get dateUnknown => '날짜 모름';

	late final Translations$record$status$ko status = Translations$record$status$ko._(_root);

	/// ko: '기록 삭제됨'
	String get deleted => '기록 삭제됨';

	/// ko: '(other) {기록 $n건 삭제됨}'
	String deletedCount({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '기록 ${n}건 삭제됨',
	);

	/// ko: '되돌리기'
	String get undo => '되돌리기';

	/// ko: '삭제'
	String get delete => '삭제';

	/// ko: '$km km'
	String km({required Object km}) => '${km} km';

	late final Translations$record$view$ko view = Translations$record$view$ko._(_root);
	late final Translations$record$era$ko era = Translations$record$era$ko._(_root);
	late final Translations$record$category$ko category = Translations$record$category$ko._(_root);

	/// ko: '기록'
	String get title => '기록';

	/// ko: '현재 노선 전체'
	String get currentLabel => '현재 노선 전체';

	/// ko: '폐지된 구간'
	String get closedLabel => '폐지된 구간';

	/// ko: '$km km 중'
	String of({required Object km}) => '${km} km 중';

	/// ko: '노선 $num / $den개'
	String lineCount({required Object num, required Object den}) => '노선 ${num} / ${den}개';

	/// ko: '완주 $num'
	String completeCount({required Object num}) => '완주 ${num}';

	late final Translations$record$filter$ko filter = Translations$record$filter$ko._(_root);

	/// ko: '$era · $num / $den km · $percent'
	String lineSub({required Object era, required Object num, required Object den, required Object percent}) => '${era} · ${num} / ${den} km · ${percent}';

	/// ko: '해당 노선 없음'
	String get filterEmpty => '해당 노선 없음';

	/// ko: '$count건 선택'
	String picked({required Object count}) => '${count}건 선택';

	/// ko: '모두 선택'
	String get pickAll => '모두 선택';

	/// ko: '삭제: $from→$to'
	String deleteRide({required Object from, required Object to}) => '삭제: ${from}→${to}';

	/// ko: '$name 승차'
	String boarded({required Object name}) => '${name} 승차';

	/// ko: '$name 하차'
	String gotOff({required Object name}) => '${name} 하차';

	/// ko: '$name 통과'
	String passedAt({required Object name}) => '${name} 통과';

	/// ko: '노리츠부시'
	String get sourceNoritsubushi => '노리츠부시';

	/// ko: '가져옴'
	String get sourceImported => '가져옴';

	/// ko: '(other) {환승 $n회}'
	String transfers({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '환승 ${n}회',
	);

	/// ko: '승하차'
	String get roleAlighted => '승하차';

	/// ko: '통과'
	String get rolePassed => '통과';

	/// ko: '(other) {이어 탄 기록 $n건}'
	String connectedRides({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '이어 탄 기록 ${n}건',
	);

	/// ko: '탑승 기록 검색'
	String get search => '탑승 기록 검색';

	/// ko: '노선·역 이름'
	String get searchHint => '노선·역 이름';

	/// ko: '검색 닫기'
	String get searchClose => '검색 닫기';

	/// ko: '필터'
	String get filterButton => '필터';

	/// ko: '필터 적용 중'
	String get filterActive => '필터 적용 중';

	/// ko: '정렬'
	String get sortButton => '정렬';

	/// ko: '정렬 변경됨'
	String get sortActive => '정렬 변경됨';

	/// ko: '필터'
	String get filterTitle => '필터';

	/// ko: '검색어 매칭 범위'
	String get matchScope => '검색어 매칭 범위';

	/// ko: '승차역'
	String get matchFrom => '승차역';

	/// ko: '하차역'
	String get matchTo => '하차역';

	/// ko: '구간 포함 역'
	String get matchVia => '구간 포함 역';

	/// ko: '노선'
	String get lines => '노선';

	/// ko: '출처'
	String get source => '출처';

	/// ko: '직접 기록'
	String get sourceManual => '직접 기록';

	/// ko: '정렬'
	String get sortTitle => '정렬';

	/// ko: '정렬 방향'
	String get sortOrder => '정렬 방향';

	/// ko: '내림차순'
	String get descending => '내림차순';

	/// ko: '오름차순'
	String get ascending => '오름차순';

	/// ko: '정렬 기준'
	String get sortBy => '정렬 기준';

	/// ko: '탑승일자'
	String get byRideDate => '탑승일자';

	/// ko: '거리(km)'
	String get byDistance => '거리(km)';

	/// ko: '추가일자'
	String get byAdded => '추가일자';

	/// ko: '수정일자'
	String get byUpdated => '수정일자';

	/// ko: '초기화'
	String get reset => '초기화';

	/// ko: '취소'
	String get cancel => '취소';

	/// ko: '확인'
	String get apply => '확인';

	/// ko: '조건에 맞는 기록 없음'
	String get noMatch => '조건에 맞는 기록 없음';

	/// ko: '필터 초기화'
	String get resetFilter => '필터 초기화';

	/// ko: '이 노선의 기록 · $n건'
	String lineRides({required Object n}) => '이 노선의 기록 · ${n}건';

	/// ko: '기록 보기'
	String get showRides => '기록 보기';

	/// ko: '방문일 수정: $name'
	String visitEdit({required Object name}) => '방문일 수정: ${name}';

	/// ko: '삭제: $name'
	String visitDelete({required Object name}) => '삭제: ${name}';

	/// ko: '(other) {$n개 노선 경유}'
	String journeyVia({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '${n}개 노선 경유',
	);

	/// ko: '$k/$n 구간'
	String journeyMatched({required Object k, required Object n}) => '${k}/${n} 구간';

	/// ko: '확인 필요'
	String get journeyCheck => '확인 필요';

	/// ko: '이어 탄 기록 수정: $from→$to'
	String journeyEdit({required Object from, required Object to}) => '이어 탄 기록 수정: ${from}→${to}';

	/// ko: '이어 탄 기록 삭제: $from→$to'
	String journeyDelete({required Object from, required Object to}) => '이어 탄 기록 삭제: ${from}→${to}';

	/// ko: '이어 탄 기록 $n건 삭제'
	String journeyDeleted({required Object n}) => '이어 탄 기록 ${n}건 삭제';

	/// ko: '가운데 기록 삭제 · 이어 탄 기록이 끊김'
	String get journeyGapDeleted => '가운데 기록 삭제 · 이어 탄 기록이 끊김';

	/// ko: '$n건 중 $i번째'
	String journeyPart({required Object n, required Object i}) => '${n}건 중 ${i}번째';

	/// ko: '일부 모름'
	String get journeyDateSome => '일부 모름';

	/// ko: '검색 결과'
	String get searchHit => '검색 결과';

	/// ko: '펼치기'
	String get expand => '펼치기';

	/// ko: '접기'
	String get collapse => '접기';
}

// Path: stats
class Translations$stats$ko {
	Translations$stats$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '누적 탑승 거리 $km km'
	String totalRidden({required Object km}) => '누적 탑승 거리 ${km} km';

	/// ko: '기록을 추가하면 완주율 표시'
	String get empty => '기록을 추가하면 완주율 표시';

	/// ko: '현재 노선'
	String get current => '현재 노선';

	/// ko: '폐선 포함'
	String get allTime => '폐선 포함';

	/// ko: '$num / $den km'
	String ridden({required Object num, required Object den}) => '${num} / ${den} km';

	/// ko: '회사'
	String get operators => '회사';

	/// ko: '노선'
	String get lines => '노선';

	/// ko: '통계'
	String get title => '통계';

	/// ko: '연도'
	String get year => '연도';

	/// ko: '연도 고르기'
	String get yearPick => '연도 고르기';

	/// ko: '$year년'
	String yearLabel({required Object year}) => '${year}년';

	/// ko: '$num / $den km'
	String rodeOf({required Object num, required Object den}) => '${num} / ${den} km';

	/// ko: '이번 달 +$km km'
	String month({required Object km}) => '이번 달 +${km} km';

	late final Translations$stats$kpi$ko kpi = Translations$stats$kpi$ko._(_root);

	/// ko: '곧 완주'
	String get nearly => '곧 완주';

	/// ko: '$km km 남음'
	String left({required Object km}) => '${km} km 남음';

	/// ko: '도도부현'
	String get prefs => '도도부현';

	/// ko: '탄 비율'
	String get prefHint => '탄 비율';

	/// ko: '$name $percent'
	String prefLabel({required Object name, required Object percent}) => '${name} ${percent}';

	/// ko: '(other) {타고 내렸거나 들른 역 $n곳}'
	String visited({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '타고 내렸거나 들른 역 ${n}곳',
	);

	/// ko: '$year년대'
	String decade({required Object year}) => '${year}년대';

	/// ko: '(other) {판정 불가 $n구간}'
	String undecided({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '판정 불가 ${n}구간',
	);

	/// ko: '(other) {확인 필요 $n건 · $km km}'
	String review({required num n, required Object km}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '확인 필요 ${n}건 · ${km} km',
	);

	/// ko: '(other) {배지 $n개}'
	String badges({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '배지 ${n}개',
	);

	/// ko: '폐역 $n곳'
	String visitedClosed({required Object n}) => '폐역 ${n}곳';

	/// ko: '전체 $den km 중 $num km'
	String spokenRidden({required Object den, required Object num}) => '전체 ${den} km 중 ${num} km';

	/// ko: '전체 $den km'
	String spokenTotal({required Object den}) => '전체 ${den} km';
}

// Path: settings
class Translations$settings$ko {
	Translations$settings$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '앱 버전'
	String get version => '앱 버전';

	/// ko: '데이터 버전'
	String get dataEdition => '데이터 버전';

	/// ko: '역 $stations곳 · 노선 $lines개'
	String packSummary({required Object stations, required Object lines}) => '역 ${stations}곳 · 노선 ${lines}개';

	/// ko: '백업과 복원'
	String get data => '백업과 복원';

	/// ko: '오픈소스 라이선스'
	String get licenses => '오픈소스 라이선스';

	/// ko: '데이터 출처'
	String get sources => '데이터 출처';

	/// ko: '폐역·폐선 표시'
	String get showClosed => '폐역·폐선 표시';

	/// ko: '기록할 수 없는 옛 역·노선도 표시'
	String get showArchive => '기록할 수 없는 옛 역·노선도 표시';

	/// ko: '분기선 표시'
	String get showBranches => '분기선 표시';

	/// ko: '테마'
	String get theme => '테마';

	/// ko: '라이트'
	String get themeLight => '라이트';

	/// ko: '다크'
	String get themeDark => '다크';

	/// ko: '시스템 설정'
	String get themeSystem => '시스템 설정';

	/// ko: '언어'
	String get language => '언어';

	/// ko: '사업자 전환 시 기록 승계'
	String get carryover => '사업자 전환 시 기록 승계';

	/// ko: '끄면 JR에서 이관된 구간은 새 노선으로 집계'
	String get carryoverHint => '끄면 JR에서 이관된 구간은 새 노선으로 집계';

	/// ko: '지도·기록 공통'
	String get showClosedHint => '지도·기록 공통';
}

// Path: search
class Translations$search$ko {
	Translations$search$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '지도에서 보기'
	String get showOnMap => '지도에서 보기';

	/// ko: '노선·역·열차 이름'
	String get hint => '노선·역·열차 이름';

	/// ko: '노선·역·열차 검색'
	String get prompt => '노선·역·열차 검색';

	/// ko: '검색 결과 없음'
	String get none => '검색 결과 없음';

	/// ko: '열람 전용'
	String get archive => '열람 전용';

	/// ko: '옛 이름 $name'
	String formerly({required Object name}) => '옛 이름 ${name}';

	/// ko: '최근 검색'
	String get recent => '최근 검색';

	/// ko: '검색 기록 지우기'
	String get clearRecent => '검색 기록 지우기';

	/// ko: '전체 삭제'
	String get clearRecentConfirm => '전체 삭제';

	/// ko: '검색 기록 지움'
	String get recentCleared => '검색 기록 지움';

	/// ko: '검색 기록에서 삭제'
	String get removeRecent => '검색 기록에서 삭제';

	/// ko: '검색 기록에서 삭제함'
	String get recentRemoved => '검색 기록에서 삭제함';

	/// ko: '지금 정차 없음'
	String get stationIdleNow => '지금 정차 없음';

	/// ko: '기록 불가'
	String get notRecordable => '기록 불가';
}

// Path: session
class Translations$session$ko {
	Translations$session$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '(other) {$n바퀴}'
	String laps({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '${n}바퀴',
	);

	/// ko: '한 바퀴 줄이기'
	String get lapLess => '한 바퀴 줄이기';

	/// ko: '한 바퀴 늘리기'
	String get lapMore => '한 바퀴 늘리기';

	/// ko: '(other) {$n역}'
	String foldStops({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '${n}역',
	);

	/// ko: '(other) {+$n역}'
	String away({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '+${n}역',
	);

	/// ko: '탑승일'
	String get dateTitle => '탑승일';

	/// ko: '방문일'
	String get visitDateTitle => '방문일';

	/// ko: '2015, 2015-03, 2015-03-14, 198X'
	String get dateHint => '2015, 2015-03, 2015-03-14, 198X';

	/// ko: '날짜 모름'
	String get dateUnknown => '날짜 모름';

	/// ko: '날짜 모름 · 역은 모든 시기, 직통·환승은 마지막 상태'
	String get dateUnknownHint => '날짜 모름 · 역은 모든 시기, 직통·환승은 마지막 상태';

	/// ko: '달력에서 고르기'
	String get datePick => '달력에서 고르기';

	/// ko: '오늘'
	String get dateToday => '오늘';

	/// ko: '날짜 형식 오류 · 예: 2015, 2015-03, 2015-03-14'
	String get dateBad => '날짜 형식 오류 · 예: 2015, 2015-03, 2015-03-14';

	/// ko: '${year}년 이후 날짜만 가능'
	String dateTooEarly({required Object year}) => '${year}년 이후 날짜만 가능';

	/// ko: '적용'
	String get apply => '적용';

	/// ko: '취소'
	String get cancel => '취소';

	/// ko: '본선'
	String get main => '본선';

	/// ko: '출발역 선택'
	String get pickFrom => '출발역 선택';

	/// ko: '임시'
	String get tempTag => '임시';

	/// ko: '정기 여객 열차 미운행 구간(임시 열차 운행일만 기록 가능)'
	String get tempNotice => '정기 여객 열차 미운행 구간(임시 열차 운행일만 기록 가능)';

	/// ko: '임시 열차 운행일 선택'
	String get tempPickDay => '임시 열차 운행일 선택';

	/// ko: '해당일 임시 열차 없음 · 위의 운행일 선택'
	String get tempNoRun => '해당일 임시 열차 없음 · 위의 운행일 선택';

	/// ko: '도착역 선택'
	String get pickTo => '도착역 선택';

	/// ko: '기록하기'
	String get save => '기록하기';

	/// ko: '$from → $to · $km km'
	String summary({required Object from, required Object to, required Object km}) => '${from} → ${to} · ${km} km';

	/// ko: '경로 없음'
	String get noPath => '경로 없음';

	late final Translations$session$state$ko state = Translations$session$state$ko._(_root);

	/// ko: '탑승일 기준 $line 구간'
	String savedAs({required Object line}) => '탑승일 기준 ${line} 구간';

	/// ko: '${year}년 ${name} 이전'
	String movedTo({required Object year, required Object name}) => '${year}년 ${name} 이전';

	/// ko: '$date부터 $line'
	String handSince({required Object date, required Object line}) => '${date}부터 ${line}';

	/// ko: '노선 보기 ›'
	String get handOpen => '노선 보기 ›';

	/// ko: '이관된 노선으로 기록'
	String get handNote => '이관된 노선으로 기록';

	/// ko: '보통 $from월~$to월 운행 · 해당일 운휴'
	String noticeSeasonSub({required Object from, required Object to}) => '보통 ${from}월~${to}월 운행 · 해당일 운휴';

	/// ko: '보통 $from월~$to월 운행'
	String noticeSeasonAnySub({required Object from, required Object to}) => '보통 ${from}월~${to}월 운행';

	/// ko: '방향 선택'
	String get chooseDirection => '방향 선택';

	/// ko: '$km km'
	String directionKm({required Object km}) => '${km} km';

	/// ko: '선로 시기 선택'
	String get chooseRelocation => '선로 시기 선택';

	/// ko: '$date 기준 · $km km'
	String relocationOption({required Object date, required Object km}) => '${date} 기준 · ${km} km';

	/// ko: '모르겠음'
	String get dontKnow => '모르겠음';

	/// ko: '오늘'
	String get today => '오늘';

	/// ko: '역 찾기'
	String get findStop => '역 찾기';

	/// ko: '$operator · $km'
	String meta({required Object operator, required Object km}) => '${operator} · ${km}';

	/// ko: '새로 타는 구간 $km km'
	String fresh({required Object km}) => '새로 타는 구간 ${km} km';

	/// ko: '이미 탄 구간'
	String get noFresh => '이미 탄 구간';

	/// ko: '$before → $after'
	String change({required Object before, required Object after}) => '${before} → ${after}';

	/// ko: '해당일 선택 가능한 역 없음 · 탑승일 변경 필요'
	String get nonePickable => '해당일 선택 가능한 역 없음 · 탑승일 변경 필요';

	/// ko: '해당일 운행 여부 미확인'
	String get maybeHint => '해당일 운행 여부 미확인';

	/// ko: '저장 실패 · 기록 변경 없음'
	String get saveFailed => '저장 실패 · 기록 변경 없음';

	/// ko: '$km킬로미터'
	String spokenKm({required Object km}) => '${km}킬로미터';

	/// ko: '(other) {환승 $n개}'
	String spokenTransfer({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '환승 ${n}개',
	);

	/// ko: '출발역으로 선택됨'
	String get spokenFrom => '출발역으로 선택됨';

	/// ko: '도착역으로 선택됨'
	String get spokenTo => '도착역으로 선택됨';

	/// ko: '폐역·폐선 표시'
	String get showClosed => '폐역·폐선 표시';

	/// ko: '기록할 수 없는 옛 역·노선도 표시'
	String get showArchive => '기록할 수 없는 옛 역·노선도 표시';

	/// ko: '선택 해제'
	String get clear => '선택 해제';

	/// ko: '한 바퀴'
	String get lap => '한 바퀴';

	/// ko: '(other) {$n개 역}'
	String stops({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '${n}개 역',
	);

	/// ko: '~$year 폐지'
	String closedSection({required Object year}) => '~${year} 폐지';

	/// ko: '$note · 지도에 없음'
	String closedOffMap({required Object note}) => '${note} · 지도에 없음';

	/// ko: '$note · $parts 지도에 없음'
	String closedPartOffMap({required Object note, required Object parts}) => '${note} · ${parts} 지도에 없음';

	/// ko: '$from~$to'
	String stretch({required Object from, required Object to}) => '${from}~${to}';

	/// ko: '$year년 개업'
	String openedSection({required Object year}) => '${year}년 개업';

	/// ko: '$name: 폐역($year) · 기록 불가'
	String archiveStop({required Object name, required Object year}) => '${name}: 폐역(${year}) · 기록 불가';

	/// ko: '$name: 폐역($year) · 기록 불가 · 현 $now역 자리'
	String archiveStopNow({required Object name, required Object year, required Object now}) => '${name}: 폐역(${year}) · 기록 불가 · 현 ${now}역 자리';

	/// ko: '$name: 폐역 · 기록 불가'
	String archiveStopNoYear({required Object name}) => '${name}: 폐역 · 기록 불가';

	/// ko: '$name: 폐역 · 기록 불가 · 현 $now역 자리'
	String archiveStopNowNoYear({required Object name, required Object now}) => '${name}: 폐역 · 기록 불가 · 현 ${now}역 자리';

	/// ko: '$name: 옛 노선 · 기록 불가'
	String archiveLine({required Object name}) => '${name}: 옛 노선 · 기록 불가';

	/// ko: '출발'
	String get from => '출발';

	/// ko: '도착'
	String get to => '도착';

	/// ko: '해당일 영업하지 않은 역'
	String get whyClosed => '해당일 영업하지 않은 역';

	/// ko: '신호장·분기점: 승하차 불가'
	String get whyViewSignal => '신호장·분기점: 승하차 불가';

	/// ko: '이 노선 열차 미정차: 승하차 불가'
	String get whyViewNoBoarding => '이 노선 열차 미정차: 승하차 불가';

	/// ko: '여객 미취급 역: 승하차 불가'
	String get whyViewStaff => '여객 미취급 역: 승하차 불가';

	/// ko: '하행만'
	String get onlyDown => '하행만';

	/// ko: '상행만'
	String get onlyUp => '상행만';

	/// ko: '한 방향만'
	String get onlyOneWay => '한 방향만';

	/// ko: '하행 열차만 정차'
	String get spokenOnlyDown => '하행 열차만 정차';

	/// ko: '상행 열차만 정차'
	String get spokenOnlyUp => '상행 열차만 정차';

	/// ko: '한 방향 열차만 정차'
	String get spokenOnlyOneWay => '한 방향 열차만 정차';

	/// ko: '$name: 하행만 정차'
	String stopDownTitle({required Object name}) => '${name}: 하행만 정차';

	/// ko: '$name: 상행만 정차'
	String stopUpTitle({required Object name}) => '${name}: 상행만 정차';

	/// ko: '$name: 한 방향만 정차'
	String stopOneWayTitle({required Object name}) => '${name}: 한 방향만 정차';

	/// ko: '$name 방면만 승차 가능'
	String towardOnly({required Object name}) => '${name} 방면만 승차 가능';

	/// ko: '단방향 구간'
	String get sectionTitle => '단방향 구간';

	/// ko: '이 방향 열차 없음'
	String get sectionDetail => '이 방향 열차 없음';

	/// ko: '단방향 순환 구간'
	String get aroundTitle => '단방향 순환 구간';

	/// ko: '순환 거리 $km km로 집계'
	String aroundDetail({required Object km}) => '순환 거리 ${km} km로 집계';

	/// ko: '방향 바꾸기'
	String get reverse => '방향 바꾸기';

	/// ko: '하차전용'
	String get onlyAlight => '하차전용';

	/// ko: '하차 전용역'
	String get alightTitle => '하차 전용역';

	/// ko: '도착역으로만 선택 가능'
	String get alightDetail => '도착역으로만 선택 가능';

	/// ko: '해당일 운휴 구간'
	String get whySuspended => '해당일 운휴 구간';

	/// ko: '$names 방⁠면'
	String bound({required Object names}) => '${names} 방⁠면';

	/// ko: '$year년 폐지'
	String spokenClosed({required Object year}) => '${year}년 폐지';

	/// ko: '$year년부터 운휴'
	String spokenSuspendedSince({required Object year}) => '${year}년부터 운휴';

	/// ko: '가'
	String get pastKari => '가';

	/// ko: '임'
	String get pastRinji => '임';

	/// ko: '예전 가승강장'
	String get spokenPastKari => '예전 가승강장';

	/// ko: '예전 임시역'
	String get spokenPastRinji => '예전 임시역';

	/// ko: '$line, $next 분기'
	String spokenBranch({required Object line, required Object next}) => '${line}, ${next} 분기';

	/// ko: '진행 방향을 바꿔 $line 직통'
	String reverseNow({required Object line}) => '진행 방향을 바꿔 ${line} 직통';

	/// ko: '진행 방향을 바꿔 $line 직통(과거)'
	String reverseUsed({required Object line}) => '진행 방향을 바꿔 ${line} 직통(과거)';

	/// ko: '방향 바꿈'
	String get spokenReverse => '방향 바꿈';

	/// ko: '$name에서 출발'
	String leaving({required Object name}) => '${name}에서 출발';

	/// ko: '$num / $den km ($percent)'
	String progress({required Object num, required Object den, required Object percent}) => '${num} / ${den} km (${percent})';

	/// ko: '선택한 역 초기화'
	String get leaveTitle => '선택한 역 초기화';

	/// ko: '다른 노선으로 이동하면 선택한 역이 해제됨'
	String get leaveBody => '다른 노선으로 이동하면 선택한 역이 해제됨';

	/// ko: '넘어가기'
	String get leave => '넘어가기';

	/// ko: '해당일 탑승 불가 구간'
	String get unridableTitle => '해당일 탑승 불가 구간';

	/// ko: '폐지·개업 전·운휴 또는 미정차 · 기록되지 않음'
	String get unridableSave => '폐지·개업 전·운휴 또는 미정차 · 기록되지 않음';

	/// ko: '폐지·개업 전·운휴 또는 미정차 · 탑승일 변경 없음'
	String get unridableDate => '폐지·개업 전·운휴 또는 미정차 · 탑승일 변경 없음';

	/// ko: '확인'
	String get unridableOk => '확인';

	/// ko: '다른 역을 누르면 처음부터 다시 선택'
	String get repick => '다른 역을 누르면 처음부터 다시 선택';

	/// ko: '폐지 구간'
	String get closedUnknown => '폐지 구간';

	/// ko: '운휴 중'
	String get suspendedSection => '운휴 중';

	/// ko: '계절 운행'
	String get seasonSection => '계절 운행';

	/// ko: '옛 선로 · $km km'
	String relocationOld({required Object km}) => '옛 선로 · ${km} km';

	/// ko: '새 선로 · $km km'
	String relocationNew({required Object km}) => '새 선로 · ${km} km';

	/// ko: '영업 중'
	String get spokenOpen => '영업 중';

	/// ko: '승하차 불가'
	String get spokenPassing => '승하차 불가';

	/// ko: '탄 역'
	String get spokenRidden => '탄 역';

	/// ko: '종점'
	String get laneTerminus => '종점';

	/// ko: '$line, $next 이어짐'
	String spokenLaneNext({required Object line, required Object next}) => '${line}, ${next} 이어짐';

	/// ko: '$year년부터 영업'
	String spokenSince({required Object year}) => '${year}년부터 영업';

	/// ko: '아직 개업 전'
	String get spokenNotOpen => '아직 개업 전';

	/// ko: '$line, 분기'
	String spokenBranchNoEnd({required Object line}) => '${line}, 분기';

	/// ko: '출발·도착 바꾸기'
	String get swapEndpoints => '출발·도착 바꾸기';

	/// ko: '막차 기준 전날'
	String get lastTrainDay => '막차 기준 전날';
}

// Path: data
class Translations$data$ko {
	Translations$data$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '기록 파일 20MB 초과 · Android 클라우드 백업에서 제외될 수 있음 · 백업 폴더 선택 필요'
	String get osBackupLarge => '기록 파일 20MB 초과 · Android 클라우드 백업에서 제외될 수 있음 · 백업 폴더 선택 필요';

	/// ko: '백업과 복원'
	String get title => '백업과 복원';

	/// ko: '백업 폴더'
	String get folder => '백업 폴더';

	/// ko: '앱을 지워도 남는 위치 선택'
	String get folderHint => '앱을 지워도 남는 위치 선택';

	/// ko: '고르지 않음'
	String get folderNone => '고르지 않음';

	/// ko: '앱 삭제 시 함께 사라지는 위치 · 다른 폴더 선택 필요'
	String get insideApp => '앱 삭제 시 함께 사라지는 위치 · 다른 폴더 선택 필요';

	/// ko: '마지막 백업'
	String get lastBackup => '마지막 백업';

	/// ko: '없음'
	String get never => '없음';

	/// ko: '마지막 백업 실패'
	String get lastFailed => '마지막 백업 실패';

	/// ko: '지금 백업'
	String get backupNow => '지금 백업';

	/// ko: '백업 완료'
	String get backupDone => '백업 완료';

	/// ko: '새로 백업할 내용 없음'
	String get backupCurrent => '새로 백업할 내용 없음';

	/// ko: '복원'
	String get restore => '복원';

	/// ko: '백업 파일을 현재 기록에 병합. 같은 기록은 나중에 수정한 쪽 유지'
	String get restoreHint => '백업 파일을 현재 기록에 병합. 같은 기록은 나중에 수정한 쪽 유지';

	/// ko: '백업 파일 없음'
	String get noFiles => '백업 파일 없음';

	/// ko: '(other) {기록 $n건}'
	String fileRows({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '기록 ${n}건',
	);

	/// ko: '앱 업데이트 필요'
	String get fileTooNew => '앱 업데이트 필요';

	/// ko: '읽을 수 없는 파일'
	String get fileUnreadable => '읽을 수 없는 파일';

	/// ko: '복원 불가 파일'
	String get refused => '복원 불가 파일';

	/// ko: '손상된 파일 내보내기'
	String get exportQuarantined => '손상된 파일 내보내기';

	/// ko: '백업 폴더에 사본 저장'
	String get exportHint => '백업 폴더에 사본 저장';

	/// ko: '(other) {파일 $n개 내보냄}'
	String exported({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '파일 ${n}개 내보냄',
	);

	/// ko: '복원을 마치고 시작'
	String get finish => '복원을 마치고 시작';

	late final Translations$data$notice$ko notice = Translations$data$notice$ko._(_root);

	/// ko: 'CSV 내보내기 (노리츠부시 호환)'
	String get exportCompat => 'CSV 내보내기 (노리츠부시 호환)';

	/// ko: '노리츠부시와 같은 형식'
	String get exportCompatHint => '노리츠부시와 같은 형식';

	/// ko: 'CSV 내보내기 (전체)'
	String get exportFull => 'CSV 내보내기 (전체)';

	/// ko: '경로·날짜 포함'
	String get exportFullHint => '경로·날짜 포함';

	/// ko: 'UTF-8로 저장(일본어 CSV에 없는 글자 포함): $name'
	String exportedUtf8({required Object name}) => 'UTF-8로 저장(일본어 CSV에 없는 글자 포함): ${name}';

	/// ko: '내보내기 실패'
	String get exportFailed => '내보내기 실패';

	/// ko: '백업 파일 내보내기'
	String get exportBackup => '백업 파일 내보내기';

	/// ko: '모든 기록을 파일 하나로 내보내기'
	String get exportBackupHint => '모든 기록을 파일 하나로 내보내기';

	/// ko: '공유 전 확인 · 백업 포함: 메모 · 삭제한 기록 · 가져온 CSV 원문과 파일 이름 · 기기 식별자'
	String get exportBackupContains => '공유 전 확인 · 백업 포함: 메모 · 삭제한 기록 · 가져온 CSV 원문과 파일 이름 · 기기 식별자';

	/// ko: '파일에서 복원'
	String get restoreFile => '파일에서 복원';

	/// ko: '내보낸 백업 파일 선택'
	String get restoreFileHint => '내보낸 백업 파일 선택';

	late final Translations$data$preview$ko preview = Translations$data$preview$ko._(_root);

	/// ko: '병합 전 기록 저장 실패 · 기록 변경 없음'
	String get unsaved => '병합 전 기록 저장 실패 · 기록 변경 없음';

	/// ko: '되돌림 완료'
	String get reverted => '되돌림 완료';

	/// ko: '병합 전 기록'
	String get snapshots => '병합 전 기록';

	/// ko: '$days일간 보관'
	String snapshotsHint({required Object days}) => '${days}일간 보관';

	/// ko: '이때로 되돌리기'
	String get snapshotRevert => '이때로 되돌리기';

	/// ko: '삭제'
	String get delete => '삭제';

	/// ko: '완전히 삭제'
	String get deleteTitle => '완전히 삭제';

	/// ko: '$name · 복구 불가'
	String deleteBody({required Object name}) => '${name} · 복구 불가';

	/// ko: '이 파일에서 기록 살리기'
	String get salvage => '이 파일에서 기록 살리기';

	/// ko: '읽을 수 있는 기록만 현재 기록에 병합'
	String get salvageHint => '읽을 수 있는 기록만 현재 기록에 병합';

	/// ko: '(other) {살린 기록 $n건}'
	String salvaged({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '살린 기록 ${n}건',
	);

	/// ko: '일부 기록 읽지 못함'
	String get salvageUnreadable => '일부 기록 읽지 못함';

	/// ko: '살릴 기록 없음'
	String get salvageNone => '살릴 기록 없음';

	/// ko: '보관 중인 손상 파일'
	String get closedCopies => '보관 중인 손상 파일';

	/// ko: '닫은 뒤 $days일간 보관'
	String closedCopiesHint({required Object days}) => '닫은 뒤 ${days}일간 보관';

	/// ko: '살리기'
	String get salvageShort => '살리기';

	/// ko: '내보내기'
	String get exportShort => '내보내기';

	/// ko: '다른 사람에게 보낼 때는 「CSV 내보내기 (전체)」 권장'
	String get exportShareHint => '다른 사람에게 보낼 때는 「CSV 내보내기 (전체)」 권장';

	/// ko: '복원 실패 · 기록 변경 없음'
	String get restoreFailed => '복원 실패 · 기록 변경 없음';

	/// ko: '삭제 실패'
	String get deleteFailed => '삭제 실패';
}

// Path: importing
class Translations$importing$ko {
	Translations$importing$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '노리츠부시 기록 가져오기'
	String get title => '노리츠부시 기록 가져오기';

	/// ko: '내려받은 CSV를 현재 기록에 추가'
	String get entryHint => '내려받은 CSV를 현재 기록에 추가';

	/// ko: '노리츠부시 기록 편집 화면 하단에서 내려받은 CSV 선택. 일반판·코멘트판 모두 가능'
	String get hint => '노리츠부시 기록 편집 화면 하단에서 내려받은 CSV 선택. 일반판·코멘트판 모두 가능';

	/// ko: '파일 고르기'
	String get choose => '파일 고르기';

	/// ko: '노리츠부시 CSV 아님: $name · 다른 파일 선택 필요'
	String refused({required Object name}) => '노리츠부시 CSV 아님: ${name} · 다른 파일 선택 필요';

	/// ko: '가져오기 실패 · 기록 변경 없음'
	String get failed => '가져오기 실패 · 기록 변경 없음';

	/// ko: '되돌림 완료 · 삭제한 기록은 다시 가져올 때 선택 가능'
	String get undone => '되돌림 완료 · 삭제한 기록은 다시 가져올 때 선택 가능';

	/// ko: '파일'
	String get file => '파일';

	/// ko: '새 기록'
	String get fresh => '새 기록';

	/// ko: '$count건'
	String rows({required Object count}) => '${count}건';

	/// ko: '기록 거리 합계'
	String get distance => '기록 거리 합계';

	/// ko: '(other) {읽지 못한 행 $count건}'
	String broken({required num n, required Object count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '읽지 못한 행 ${count}건',
	);

	/// ko: '형식 오류로 제외'
	String get brokenHint => '형식 오류로 제외';

	/// ko: '(other) {거리가 다른 행 $count건}'
	String kmDiffers({required num n, required Object count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '거리가 다른 행 ${count}건',
	);

	/// ko: '파일과 앱의 거리 차이'
	String get kmDiffersHint => '파일과 앱의 거리 차이';

	/// ko: '$raw → 앱 $km km'
	String kmDiffersRow({required Object raw, required Object km}) => '${raw} → 앱 ${km} km';

	/// ko: '새로 가져올 기록 없음'
	String get nothing => '새로 가져올 기록 없음';

	/// ko: '(other) {$count건 가져오기}'
	String confirm({required num n, required Object count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '${count}건 가져오기',
	);

	/// ko: '(other) {$count건 가져옴}'
	String done({required num n, required Object count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '${count}건 가져옴',
	);

	/// ko: '(other) {날짜 모름으로 넣은 행 $count건}'
	String undated({required num n, required Object count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '날짜 모름으로 넣은 행 ${count}건',
	);

	/// ko: '닫기'
	String get close => '닫기';

	/// ko: '되돌리기'
	String get undo => '되돌리기';

	/// ko: 'noriori 전체 내보내기 파일 · 기록 $count건 중 없는 것만 추가'
	String fullHint({required Object count}) => 'noriori 전체 내보내기 파일 · 기록 ${count}건 중 없는 것만 추가';

	/// ko: '양 끝 역을 승하차로'
	String get alighted => '양 끝 역을 승하차로';

	/// ko: '끄면 양 끝은 통과로 기록'
	String get alightedHint => '끄면 양 끝은 통과로 기록';

	/// ko: '새 기록'
	String get groupFresh => '새 기록';

	/// ko: '그대로 추가'
	String get groupFreshHint => '그대로 추가';

	/// ko: '중복 후보'
	String get groupDuplicate => '중복 후보';

	/// ko: '같은 노선·구간·날짜의 기록 있음 · 기본 제외'
	String get groupDuplicateHint => '같은 노선·구간·날짜의 기록 있음 · 기본 제외';

	/// ko: '노선을 찾지 못한 행'
	String get groupMissed => '노선을 찾지 못한 행';

	/// ko: '눌러서 노선·역 직접 선택 · 그대로 넣으면 완주율에서 제외'
	String get groupMissedHint => '눌러서 노선·역 직접 선택 · 그대로 넣으면 완주율에서 제외';

	/// ko: '삭제했던 기록'
	String get groupDeleted => '삭제했던 기록';

	/// ko: '고르면 삭제 표시 해제 · 기본 제외'
	String get groupDeletedHint => '고르면 삭제 표시 해제 · 기본 제외';

	/// ko: '이미 있는 기록'
	String get groupExisting => '이미 있는 기록';

	/// ko: '가져온 적 있는 행 · 건너뜀'
	String get groupExistingHint => '가져온 적 있는 행 · 건너뜀';

	/// ko: '기존: $what'
	String duplicateOf({required Object what}) => '기존: ${what}';

	/// ko: '직접 선택'
	String get manualBadge => '직접 선택';

	/// ko: '선택 해제'
	String get manualClear => '선택 해제';

	/// ko: '직접 선택하기'
	String get manualPick => '직접 선택하기';

	/// ko: '노선·역 직접 선택'
	String get manualTitle => '노선·역 직접 선택';

	/// ko: '파일 원문'
	String get manualOriginal => '파일 원문';

	/// ko: '노선 없음'
	String get missLine => '노선 없음';

	/// ko: '역 없음'
	String get missStation => '역 없음';

	/// ko: '경로 없음'
	String get missPath => '경로 없음';

	/// ko: '노선'
	String get stepLine => '노선';

	/// ko: '출발역'
	String get stepFrom => '출발역';

	/// ko: '도착역'
	String get stepTo => '도착역';

	/// ko: '후보'
	String get candidates => '후보';

	/// ko: '노선 이름 검색'
	String get searchHint => '노선 이름 검색';

	/// ko: '찾는 노선 없음'
	String get noLines => '찾는 노선 없음';

	/// ko: '모든 시기 역 보기'
	String get allEras => '모든 시기 역 보기';

	/// ko: '날짜가 틀렸거나 지금 없는 역일 때'
	String get allErasHint => '날짜가 틀렸거나 지금 없는 역일 때';

	/// ko: '이 구간으로'
	String get manualConfirm => '이 구간으로';

	/// ko: '이 노선으로 갈 수 없는 구간'
	String get manualNoPath => '이 노선으로 갈 수 없는 구간';

	/// ko: '선택한 구간 없음'
	String get manualNone => '선택한 구간 없음';

	/// ko: '(other) {기록 $n건을 승하차로 변경}'
	String alightDone({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '기록 ${n}건을 승하차로 변경',
	);

	/// ko: '양 끝 승하차로'
	String get filesAlight => '양 끝 승하차로';

	/// ko: '바꿀 기록 없음'
	String get filesAlightNone => '바꿀 기록 없음';

	/// ko: '가져올 행 없음'
	String get manualMissing => '가져올 행 없음';
}

// Path: ticket
class Translations$ticket$ko {
	Translations$ticket$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '完乗'
	String get completeStamp => '完乗';

	/// ko: '乗車'
	String get rideStamp => '乗車';

	/// ko: '予定'
	String get plannedStamp => '予定';

	/// ko: '되돌리기'
	String get undo => '되돌리기';

	/// ko: '날짜 모름'
	String get noDate => '날짜 모름';

	/// ko: '역대'
	String get allTime => '역대';

	/// ko: '닫기'
	String get close => '닫기';
}

// Path: sources
class Translations$sources$ko {
	Translations$sources$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '데이터 출처'
	String get title => '데이터 출처';

	/// ko: '이름·거리·날짜 등 사실 정보를 여러 출처에서 수집. noriori 데이터는 CC BY-SA 4.0. 선로 모양은 아래 원 자료의 조건을 따르며, OSM 선로 파일만 ODbL 1.0'
	String get intro => '이름·거리·날짜 등 사실 정보를 여러 출처에서 수집. noriori 데이터는 CC BY-SA 4.0. 선로 모양은 아래 원 자료의 조건을 따르며, OSM 선로 파일만 ODbL 1.0';

	late final Translations$sources$n02$ko n02 = Translations$sources$n02$ko._(_root);
	late final Translations$sources$n05$ko n05 = Translations$sources$n05$ko._(_root);
	late final Translations$sources$n03$ko n03 = Translations$sources$n03$ko._(_root);
	late final Translations$sources$naturalEarth$ko naturalEarth = Translations$sources$naturalEarth$ko._(_root);
	late final Translations$sources$gsi$ko gsi = Translations$sources$gsi$ko._(_root);
	late final Translations$sources$stationDatabase$ko stationDatabase = Translations$sources$stationDatabase$ko._(_root);
	late final Translations$sources$wikipedia$ko wikipedia = Translations$sources$wikipedia$ko._(_root);
	late final Translations$sources$wikidata$ko wikidata = Translations$sources$wikidata$ko._(_root);
	late final Translations$sources$namuwiki$ko namuwiki = Translations$sources$namuwiki$ko._(_root);
	late final Translations$sources$noritsubushi$ko noritsubushi = Translations$sources$noritsubushi$ko._(_root);
	late final Translations$sources$others$ko others = Translations$sources$others$ko._(_root);
	late final Translations$sources$terrainTiles$ko terrainTiles = Translations$sources$terrainTiles$ko._(_root);
	late final Translations$sources$openFreeMap$ko openFreeMap = Translations$sources$openFreeMap$ko._(_root);
	late final Translations$sources$openStreetMap$ko openStreetMap = Translations$sources$openStreetMap$ko._(_root);
	late final Translations$sources$noto$ko noto = Translations$sources$noto$ko._(_root);
}

// Path: editRide
class Translations$editRide$ko {
	Translations$editRide$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '수정됨'
	String get saved => '수정됨';

	/// ko: '환승한 역'
	String get transfers => '환승한 역';

	/// ko: '지나간 역 중 환승한 역 선택'
	String get transfersHint => '지나간 역 중 환승한 역 선택';

	/// ko: '기록 수정'
	String get title => '기록 수정';

	/// ko: '기록 없음'
	String get missing => '기록 없음';

	/// ko: '탑승일'
	String get date => '탑승일';

	/// ko: '시각'
	String get times => '시각';

	/// ko: '열차명'
	String get train => '열차명';

	/// ko: '차량 편성'
	String get car => '차량 편성';

	/// ko: '메모'
	String get note => '메모';

	/// ko: '출발역에서 실제로 탔음'
	String get fromAlighted => '출발역에서 실제로 탔음';

	/// ko: '도착역에서 실제로 내렸음'
	String get toAlighted => '도착역에서 실제로 내렸음';

	/// ko: '해당일 승하차 불가'
	String get endClosed => '해당일 승하차 불가';

	/// ko: '저장'
	String get save => '저장';

	/// ko: '삭제'
	String get delete => '삭제';

	/// ko: '폐지·개업 전·운휴 또는 미정차 · 기록 변경 없음'
	String get unridable => '폐지·개업 전·운휴 또는 미정차 · 기록 변경 없음';

	/// ko: '저장 실패 · 기록 변경 없음'
	String get failed => '저장 실패 · 기록 변경 없음';

	/// ko: '구간'
	String get route => '구간';

	/// ko: '구간 변경'
	String get routeEdit => '구간 변경';

	/// ko: '변경됨'
	String get changed => '변경됨';

	/// ko: '원래대로'
	String get reset => '원래대로';

	/// ko: '적용'
	String get apply => '적용';

	/// ko: '노선 변경'
	String get changeLine => '노선 변경';

	/// ko: '도착역 다시 선택'
	String get reselectTo => '도착역 다시 선택';

	/// ko: '확인 필요'
	String get needsCheck => '확인 필요';

	/// ko: '여러 노선 기록 · 구간 변경 불가'
	String get multiLineLocked => '여러 노선 기록 · 구간 변경 불가';

	/// ko: '운행 계통 기록 · 구간 변경 불가'
	String get serviceLocked => '운행 계통 기록 · 구간 변경 불가';

	/// ko: '이 날짜에 탈 수 없는 구간'
	String get unridableHere => '이 날짜에 탈 수 없는 구간';

	/// ko: '저장 안 한 변경'
	String get discardTitle => '저장 안 한 변경';

	/// ko: '나가면 변경 내용 삭제'
	String get discardBody => '나가면 변경 내용 삭제';

	/// ko: '나가기'
	String get discard => '나가기';

	/// ko: '계속 수정'
	String get keepEditing => '계속 수정';

	/// ko: '기록 나누기'
	String get split => '기록 나누기';

	/// ko: '저장 뒤 가능'
	String get saveBeforeSplit => '저장 뒤 가능';

	/// ko: '계통으로 다시 고르기'
	String get serviceRepick => '계통으로 다시 고르기';

	/// ko: '이어 탄 기록 $i/$n'
	String journeyHeader({required Object i, required Object n}) => '이어 탄 기록 ${i}/${n}';

	/// ko: '전체 수정'
	String get journeyOpen => '전체 수정';

	/// ko: '이어 탄 기록의 구간 · 전체 수정에서 변경'
	String get journeyLocked => '이어 탄 기록의 구간 · 전체 수정에서 변경';

	/// ko: '안쪽 끝은 전체 수정에서 변경'
	String get journeyInnerEnd => '안쪽 끝은 전체 수정에서 변경';

	/// ko: '이어 탄 기록 전체의 날짜'
	String get journeyDate => '이어 탄 기록 전체의 날짜';
}

// Path: split
class Translations$split$ko {
	Translations$split$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '기록 나누기'
	String get title => '기록 나누기';

	/// ko: '(other) {기록 $n개}'
	String pieces({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '기록 ${n}개',
	);

	/// ko: '내린 역 +$n'
	String alightedAdded({required Object n}) => '내린 역 +${n}';

	/// ko: '메모·열차 등 나머지 항목은 모든 조각에 복사됨'
	String get copied => '메모·열차 등 나머지 항목은 모든 조각에 복사됨';

	/// ko: '노선 경계'
	String get lineBoundaries => '노선 경계';

	/// ko: '환승한 역'
	String get transfers => '환승한 역';

	/// ko: '(other) {분기점 $n곳 제외}'
	String hiddenSkipped({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '분기점 ${n}곳 제외',
	);

	/// ko: '나눈 역에서 내림'
	String get alightAtCuts => '나눈 역에서 내림';

	/// ko: '(other) {$n개로 나누기}'
	String apply({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '${n}개로 나누기',
	);

	/// ko: '나누기'
	String get applyNone => '나누기';

	/// ko: '(other) {기록 $n개로 나눔}'
	String done({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '기록 ${n}개로 나눔',
	);

	/// ko: '$n번째'
	String occurrence({required Object n}) => '${n}번째';

	/// ko: '여기서 나누기'
	String get cutHere => '여기서 나누기';

	/// ko: '나눔'
	String get cutOn => '나눔';

	/// ko: '나눌 역 선택'
	String get pickHint => '나눌 역 선택';

	/// ko: '이 방향 열차가 서지 않는 역'
	String get whyNoStop => '이 방향 열차가 서지 않는 역';

	/// ko: '나누면 경로가 달라짐'
	String get whyChangesPath => '나누면 경로가 달라짐';

	/// ko: '나누지 못함'
	String get failed => '나누지 못함';
}

// Path: lineDetail
class Translations$lineDetail$ko {
	Translations$lineDetail$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '지도에서 이 노선만 보기'
	String get soloMap => '지도에서 이 노선만 보기';

	/// ko: '현재 구간'
	String get current => '현재 구간';

	/// ko: '폐지 구간 포함'
	String get allTime => '폐지 구간 포함';

	/// ko: '$num / $den km'
	String km({required Object num, required Object den}) => '${num} / ${den} km';

	/// ko: '현재 구간 완주'
	String get completeCurrent => '현재 구간 완주';

	/// ko: '전체 통계 제외 노선 · 이 노선 거리만으로 집계'
	String get selfScore => '전체 통계 제외 노선 · 이 노선 거리만으로 집계';

	/// ko: '전체 통계 제외 구간 · 이 구간 거리만으로 집계'
	String get selfScoreRoute => '전체 통계 제외 구간 · 이 구간 거리만으로 집계';

	/// ko: '노선 상세'
	String get open => '노선 상세';

	/// ko: '이 노선 기록하기'
	String get record => '이 노선 기록하기';

	/// ko: '이 노선 탑승 기록 모두 지우기'
	String get clear => '이 노선 탑승 기록 모두 지우기';

	/// ko: '구간 누르기: 탑승 표시 전환 · 길게 눌러 끌기: 여러 구간 전환 · 역의 점 누르기: 방문 표시 전환 · 역 이름 누르기: 역 상세'
	String get hint => '구간 누르기: 탑승 표시 전환 · 길게 눌러 끌기: 여러 구간 전환 · 역의 점 누르기: 방문 표시 전환 · 역 이름 누르기: 역 상세';

	/// ko: '$from~$to, 탄 구간. 누르면 탑승 표시 해제'
	String sectionRidden({required Object from, required Object to}) => '${from}~${to}, 탄 구간. 누르면 탑승 표시 해제';

	/// ko: '$from~$to, 안 탄 구간. 누르면 탑승 표시'
	String sectionOpen({required Object from, required Object to}) => '${from}~${to}, 안 탄 구간. 누르면 탑승 표시';

	/// ko: '$name 방문 표시 바꾸기'
	String stopNode({required Object name}) => '${name} 방문 표시 바꾸기';

	/// ko: '(other) {기록 $n건 수정}'
	String turnedOff({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '기록 ${n}건 수정',
	);

	/// ko: '탑승으로 표시됨'
	String get turnedOn => '탑승으로 표시됨';

	/// ko: '기록 복원됨'
	String get restored => '기록 복원됨';

	/// ko: '역이 아닌 지점에서 나뉘어 해제 불가 · 기록에서 직접 수정'
	String get blockedHidden => '역이 아닌 지점에서 나뉘어 해제 불가 · 기록에서 직접 수정';

	/// ko: '남은 기록의 경로·날짜가 달라져 해제 불가 · 기록에서 직접 수정'
	String get blockedPath => '남은 기록의 경로·날짜가 달라져 해제 불가 · 기록에서 직접 수정';

	/// ko: '이 방향 미정차역에서 나뉘어 해제 불가 · 기록에서 직접 수정'
	String get blockedNoStop => '이 방향 미정차역에서 나뉘어 해제 불가 · 기록에서 직접 수정';

	/// ko: '여기서는 표시 불가 · 역 선택 화면에서 기록'
	String get blockedOn => '여기서는 표시 불가 · 역 선택 화면에서 기록';

	/// ko: '방문으로 표시됨'
	String get visitAdded => '방문으로 표시됨';

	/// ko: '방문 삭제됨'
	String get visitRemoved => '방문 삭제됨';

	/// ko: '승하차 기록으로 표시된 역 · 기록에서 직접 수정'
	String get visitByRide => '승하차 기록으로 표시된 역 · 기록에서 직접 수정';

	/// ko: '되돌리기'
	String get undo => '되돌리기';

	/// ko: '$name →'
	String joinsTo({required Object name}) => '${name} →';

	/// ko: '방문일 변경됨'
	String get visitDated => '방문일 변경됨';

	/// ko: '노선 없음'
	String get missing => '노선 없음';
}

// Path: service
class Translations$service$ko {
	Translations$service$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '운행 계통'
	String get kind => '운행 계통';

	/// ko: '해당일 운행하지 않은 운행 계통'
	String get none => '해당일 운행하지 않은 운행 계통';

	/// ko: '기록할 수 없는 구간 · 날짜 확인 필요'
	String get failed => '기록할 수 없는 구간 · 날짜 확인 필요';
}

// Path: train
class Translations$train$ko {
	Translations$train$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '열차'
	String get kind => '열차';

	late final Translations$train$kinds$ko kinds = Translations$train$kinds$ko._(_root);

	/// ko: '정차역 미확인 · 경로의 모든 역 표시'
	String get stopsUnknown => '정차역 미확인 · 경로의 모든 역 표시';

	/// ko: '일부 정차'
	String get partial => '일부 정차';

	/// ko: '승차 전용'
	String get boardOnly => '승차 전용';

	/// ko: '하차 전용'
	String get alightOnly => '하차 전용';

	/// ko: '승차 전용 · 도착역으로 선택 불가'
	String get cannotAlight => '승차 전용 · 도착역으로 선택 불가';

	/// ko: '하차 전용 · 출발역으로 선택 불가'
	String get cannotBoard => '하차 전용 · 출발역으로 선택 불가';

	/// ko: '이 방향 정차 없음'
	String get noWay => '이 방향 정차 없음';

	/// ko: '전 구간'
	String get fullRoute => '전 구간';

	/// ko: '경로 선택'
	String get chooseRoute => '경로 선택';

	/// ko: '$name 경유'
	String via({required Object name}) => '${name} 경유';

	/// ko: '다른 역에서 승하차 · 여러 노선 한 번에 기록'
	String get elsewhere => '다른 역에서 승하차 · 여러 노선 한 번에 기록';

	/// ko: '$line $km km'
	String missedLine({required Object line, required Object km}) => '${line} ${km} km';

	/// ko: '$lines 미승차'
	String missed({required Object lines}) => '${lines} 미승차';

	/// ko: '노선 1개'
	String get oneLine => '노선 1개';

	/// ko: '(other) {노선 $n개 · 같은 열차로 직통}'
	String through({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '노선 ${n}개 · 같은 열차로 직통',
	);

	/// ko: '해당일 운행 여부 미확인'
	String get maybeRunning => '해당일 운행 여부 미확인';

	/// ko: '확인된 기간보다 앞'
	String get beforeConfirmed => '확인된 기간보다 앞';

	/// ko: '그날 탈 수 없는 구간'
	String get none => '그날 탈 수 없는 구간';

	/// ko: '이 역에 서는 열차'
	String get atStation => '이 역에 서는 열차';

	/// ko: '전체 $n'
	String all({required Object n}) => '전체 ${n}';

	/// ko: '이 노선을 달리는 열차 · $n'
	String onLine({required Object n}) => '이 노선을 달리는 열차 · ${n}';

	/// ko: '이 노선을 달리는 열차'
	String get onLineTitle => '이 노선을 달리는 열차';

	/// ko: '이 구간의 열차'
	String get pickTitle => '이 구간의 열차';

	/// ko: '정하지 않음'
	String get unset => '정하지 않음';

	/// ko: '지금 경로와 같음 · $km km'
	String samePath({required Object km}) => '지금 경로와 같음 · ${km} km';

	/// ko: '다른 경로 · $km km ($diff)'
	String otherPath({required Object km, required Object diff}) => '다른 경로 · ${km} km (${diff})';

	/// ko: '열차 지정 해제'
	String get release => '열차 지정 해제';

	/// ko: '열차 경로 추가 실패'
	String get addFailed => '열차 경로 추가 실패';

	/// ko: '$name 경로와 다름 · 열차 표시 해제'
	String released({required Object name}) => '${name} 경로와 다름 · 열차 표시 해제';

	/// ko: '운행 시작 전 · 저장 불가'
	String get beforeStart => '운행 시작 전 · 저장 불가';

	/// ko: '운행하지 않은 기간 · 저장 불가'
	String get betweenEditions => '운행하지 않은 기간 · 저장 불가';

	/// ko: '운행 종료 · 저장 불가'
	String get afterEnd => '운행 종료 · 저장 불가';

	/// ko: '$name 정차 없음 · 구간 다시 선택'
	String stopGone({required Object name}) => '${name} 정차 없음 · 구간 다시 선택';

	/// ko: '그날 갈 수 없는 구간 · 다시 선택'
	String get pickAgain => '그날 갈 수 없는 구간 · 다시 선택';

	/// ko: '경로 바뀜 · $via'
	String wayChanged({required Object via}) => '경로 바뀜 · ${via}';

	/// ko: '고른 경유 없음 · 다시 선택'
	String get wayGone => '고른 경유 없음 · 다시 선택';

	/// ko: '저장된 경로 없음 · 구간 다시 선택'
	String get routeLost => '저장된 경로 없음 · 구간 다시 선택';

	/// ko: '주말·휴일 운행'
	String get holidays => '주말·휴일 운행';

	/// ko: '평일 운행'
	String get weekdays => '평일 운행';

	/// ko: '특정일 운행'
	String get someDays => '특정일 운행';

	/// ko: '주말·휴일'
	String get holidaysTag => '주말·휴일';

	/// ko: '평일'
	String get weekdaysTag => '평일';

	/// ko: '특정일'
	String get someDaysTag => '특정일';

	/// ko: '$name 표시 해제'
	String labelOff({required Object name}) => '${name} 표시 해제';
}

// Path: confirmDelete
class Translations$confirmDelete$ko {
	Translations$confirmDelete$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '기록 삭제'
	String get ride => '기록 삭제';

	/// ko: '(other) {기록 $n건 삭제}'
	String rides({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '기록 ${n}건 삭제',
	);

	/// ko: '이어 탄 기록 삭제'
	String get journey => '이어 탄 기록 삭제';

	/// ko: '여정과 기록 삭제'
	String get trip => '여정과 기록 삭제';

	/// ko: '역 방문 삭제'
	String get visit => '역 방문 삭제';

	/// ko: '(other) {기록 $n건도 삭제}'
	String tripRides({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '기록 ${n}건도 삭제',
	);

	/// ko: '노선 기록 삭제'
	String get line => '노선 기록 삭제';

	/// ko: '(other) {그중 $n건은 이 노선 구간만 삭제, 나머지 유지}'
	String lineTrimmed({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '그중 ${n}건은 이 노선 구간만 삭제, 나머지 유지',
	);

	/// ko: '삭제 실패 · 기록 변경 없음'
	String get failed => '삭제 실패 · 기록 변경 없음';
}

// Path: deleted
class Translations$deleted$ko {
	Translations$deleted$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '예전에 가져온 기록'
	String get fileOldest => '예전에 가져온 기록';

	/// ko: '삭제한 기록'
	String get title => '삭제한 기록';

	/// ko: '삭제한 기록 없음'
	String get empty => '삭제한 기록 없음';

	/// ko: '삭제 후 $days일간 복원 가능'
	String keep({required Object days}) => '삭제 후 ${days}일간 복원 가능';

	/// ko: '되살리기'
	String get restore => '되살리기';

	/// ko: '기록 복원됨'
	String get restored => '기록 복원됨';

	/// ko: '(other) {기록 $n건}'
	String fileRides({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '기록 ${n}건',
	);

	/// ko: '이 파일 기록 모두 지우기'
	String get fileDelete => '이 파일 기록 모두 지우기';

	/// ko: '(other) {기록 $n건 삭제}'
	String fileDeleteTitle({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '기록 ${n}건 삭제',
	);

	/// ko: '$file에서 가져온 기록 모두 삭제. 설정의 삭제한 기록에서 $days일간 복원 가능'
	String fileDeleteBody({required Object file, required Object days}) => '${file}에서 가져온 기록 모두 삭제. 설정의 삭제한 기록에서 ${days}일간 복원 가능';

	/// ko: '삭제'
	String get fileDeleteConfirm => '삭제';

	/// ko: '취소'
	String get fileDeleteCancel => '취소';

	/// ko: '(other) {기록 $n건 삭제됨}'
	String fileDeleted({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '기록 ${n}건 삭제됨',
	);

	/// ko: '묶음 밖 기록으로 되살림'
	String get restoredOutside => '묶음 밖 기록으로 되살림';
}

// Path: complete
class Translations$complete$ko {
	Translations$complete$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: 'noriori로 기록'
	String get credit => 'noriori로 기록';

	/// ko: '공유하기'
	String get share => '공유하기';

	/// ko: '닫기'
	String get close => '닫기';
}

// Path: collection
class Translations$collection$ko {
	Translations$collection$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '수집'
	String get title => '수집';

	/// ko: '노선'
	String get lines => '노선';

	/// ko: '회사'
	String get operators => '회사';

	/// ko: '도도부현'
	String get prefs => '도도부현';

	/// ko: '역'
	String get stations => '역';

	/// ko: '역 $n곳'
	String stationGoal({required Object n}) => '역 ${n}곳';

	/// ko: '없음'
	String get empty => '없음';

	/// ko: '폐선'
	String get closed => '폐선';

	/// ko: '탄 구간 중 폐지 구간 없음'
	String get closedEmpty => '탄 구간 중 폐지 구간 없음';

	/// ko: '$year년 폐지'
	String closedYear({required Object year}) => '${year}년 폐지';

	/// ko: '폐지 연도 미상'
	String get closedUnknown => '폐지 연도 미상';

	/// ko: '(other) {탄 지 $n년 뒤}'
	String closedAfter({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '탄 지 ${n}년 뒤',
	);

	/// ko: '(other) {이제는 탈 수 없는 구간 $n곳 · $km km}'
	String closedTotal({required num n, required Object km}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '이제는 탈 수 없는 구간 ${n}곳 · ${km} km',
	);
}

// Path: visits
class Translations$visits$ko {
	Translations$visits$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '가 본 역'
	String get title => '가 본 역';

	/// ko: '(other) {$n곳}'
	String count({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '${n}곳',
	);

	/// ko: '현행 $open곳 · 폐역 $closed곳'
	String split({required Object open, required Object closed}) => '현행 ${open}곳 · 폐역 ${closed}곳';

	/// ko: '도도부현 $n / 47'
	String prefs({required Object n}) => '도도부현 ${n} / 47';

	/// ko: '(other) {도도부현을 모르는 역 $n곳}'
	String unknown({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '도도부현을 모르는 역 ${n}곳',
	);

	/// ko: '가 본 역 없음'
	String get empty => '가 본 역 없음';

	/// ko: '승하차 $a · 방문 $b'
	String breakdown({required Object a, required Object b}) => '승하차 ${a} · 방문 ${b}';
}

// Path: remaining
class Translations$remaining$ko {
	Translations$remaining$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '남은 구간'
	String get title => '남은 구간';

	/// ko: '추천 보기'
	String get entry => '추천 보기';

	/// ko: '곧 완주'
	String get shortest => '곧 완주';

	/// ko: '가까운 곳'
	String get near => '가까운 곳';

	/// ko: '회사별'
	String get operators => '회사별';

	/// ko: '남은 구간 없음'
	String get empty => '남은 구간 없음';

	/// ko: '탄 노선 없음'
	String get noneRidden => '탄 노선 없음';

	/// ko: '타는 중인 노선 없음'
	String get noneStarted => '타는 중인 노선 없음';

	/// ko: '위치 사용 불가 · 설정에서 권한 허용 필요'
	String get nearDenied => '위치 사용 불가 · 설정에서 권한 허용 필요';

	/// ko: '$km km 안에 남은 구간 없음'
	String nearNone({required Object km}) => '${km} km 안에 남은 구간 없음';

	/// ko: '$km km'
	String nearAway({required Object km}) => '${km} km';

	/// ko: '설정 열기'
	String get openSettings => '설정 열기';

	/// ko: '위치 설정 열기'
	String get openLocation => '위치 설정 열기';

	/// ko: '위치 서비스 꺼짐 · 기기 설정에서 켜기 필요'
	String get nearOff => '위치 서비스 꺼짐 · 기기 설정에서 켜기 필요';

	/// ko: '위치 찾기 실패 · 신호 약함'
	String get nearFailed => '위치 찾기 실패 · 신호 약함';
}

// Path: news
class Translations$news$ko {
	Translations$news$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '철도망 변경'
	String get title => '철도망 변경';

	/// ko: '철도망 변경 내역'
	String get history => '철도망 변경 내역';

	/// ko: '최근 $days일 보관'
	String keep({required Object days}) => '최근 ${days}일 보관';

	/// ko: '확인'
	String get ok => '확인';

	/// ko: '$line $km km 개업'
	String lineOpened({required Object line, required Object km}) => '${line} ${km} km 개업';

	/// ko: '$line $km km 폐지'
	String lineClosed({required Object line, required Object km}) => '${line} ${km} km 폐지';

	/// ko: '$station역 개업 ($line)'
	String stationOpened({required Object station, required Object line}) => '${station}역 개업 (${line})';

	/// ko: '$station역 폐역 ($line)'
	String stationClosed({required Object station, required Object line}) => '${station}역 폐역 (${line})';

	/// ko: '(other) {그 밖에 $n건}'
	String more({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '그 밖에 ${n}건',
	);

	/// ko: '$line $km km 개업 · 완주 해제'
	String lineReopened({required Object line, required Object km}) => '${line} ${km} km 개업 · 완주 해제';

	/// ko: '$line 기록 거리: $before km → $after km'
	String rideDistance({required Object line, required Object before, required Object after}) => '${line} 기록 거리: ${before} km → ${after} km';

	/// ko: '$line 기록 확인 필요'
	String rideReview({required Object line}) => '${line} 기록 확인 필요';

	/// ko: '기록 변경'
	String get recordChanges => '기록 변경';

	/// ko: '철도망 변경'
	String get networkChanges => '철도망 변경';

	/// ko: '최근 $n건'
	String latest({required Object n}) => '최근 ${n}건';
}

// Path: transferKind
class Translations$transferKind$ko {
	Translations$transferKind$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '환승'
	String get direct => '환승';

	/// ko: '간접환승'
	String get indirect => '간접환승';

	/// ko: '도보환승'
	String get walk => '도보환승';
}

// Path: journey
class Translations$journey$ko {
	Translations$journey$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '여러 노선 한 번에 기록'
	String get title => '여러 노선 한 번에 기록';

	/// ko: '출발역과 도착역을 고르면 경로를 찾아 여정으로 기록'
	String get hint => '출발역과 도착역을 고르면 경로를 찾아 여정으로 기록';

	/// ko: '출발'
	String get from => '출발';

	/// ko: '도착'
	String get to => '도착';

	/// ko: '출발·도착 맞바꾸기'
	String get swapEnds => '출발·도착 맞바꾸기';

	/// ko: '고르기'
	String get choose => '고르기';

	/// ko: '이어지는 경로 없음'
	String get none => '이어지는 경로 없음';

	/// ko: '역 이름'
	String get stationHint => '역 이름';

	/// ko: '(other) {기록 $n건 저장}'
	String saved({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '기록 ${n}건 저장',
	);

	/// ko: '왕복'
	String get roundTrip => '왕복';

	/// ko: '왕복 $km km'
	String roundTripKm({required Object km}) => '왕복 ${km} km';

	/// ko: '같은 길로 돌아올 수 없음 · 한 방향 구간'
	String get wayBackOneWay => '같은 길로 돌아올 수 없음 · 한 방향 구간';

	/// ko: '같은 길로 돌아올 수 없음 · $name 한 방향 정차'
	String wayBackStop({required Object name}) => '같은 길로 돌아올 수 없음 · ${name} 한 방향 정차';

	/// ko: '같은 길로 돌아올 수 없음'
	String get wayBackOther => '같은 길로 돌아올 수 없음';

	/// ko: '(other) {왕복 기록 $n건 저장}'
	String savedRoundTrip({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '왕복 기록 ${n}건 저장',
	);

	/// ko: '내려서 환승함'
	String get boundaryAlight => '내려서 환승함';

	/// ko: '직통 가능'
	String get boundaryThrough => '직통 가능';

	/// ko: '통과'
	String get boundaryPassed => '통과';

	/// ko: '확인 중'
	String get boundaryLoading => '확인 중';

	/// ko: '$date 이관 · 이후 직통'
	String seamThrough({required Object date}) => '${date} 이관 · 이후 직통';

	/// ko: '이관 · 이후 직통'
	String get seamThroughUndated => '이관 · 이후 직통';

	/// ko: '$date 이관'
	String seam({required Object date}) => '${date} 이관';

	/// ko: '이관'
	String get seamUndated => '이관';

	/// ko: '출발역에 그날 서는 노선 없음'
	String get noStopFrom => '출발역에 그날 서는 노선 없음';

	/// ko: '도착역에 그날 서는 노선 없음'
	String get noStopTo => '도착역에 그날 서는 노선 없음';

	/// ko: '$lines 그날 운휴'
	String suspendedMiss({required Object lines}) => '${lines} 그날 운휴';

	/// ko: '$lines 그날 운휴 · 우회 경로'
	String detour({required Object lines}) => '${lines} 그날 운휴 · 우회 경로';

	/// ko: '그날 정차 없음'
	String get stationIdleDay => '그날 정차 없음';

	/// ko: '그 시기 정차 없음'
	String get stationIdlePeriod => '그 시기 정차 없음';

	/// ko: '지금 정차 없음'
	String get stationIdleNow => '지금 정차 없음';

	/// ko: '외 $n'
	String linesMore({required Object n}) => '외 ${n}';

	/// ko: '경로'
	String get route => '경로';

	/// ko: '경로 후보'
	String get routesTitle => '경로 후보';

	/// ko: '다른 경로 찾는 중'
	String get routesLoading => '다른 경로 찾는 중';

	/// ko: '$i/$n'
	String routeOf({required Object i, required Object n}) => '${i}/${n}';

	/// ko: '(other) {환승 $n회}'
	String changes({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '환승 ${n}회',
	);

	/// ko: '환승 없음'
	String get changesNone => '환승 없음';

	/// ko: '직통 가능 $n'
	String throughCount({required Object n}) => '직통 가능 ${n}';

	/// ko: '경유'
	String get via => '경유';

	/// ko: '경유 $n'
	String viaN({required Object n}) => '경유 ${n}';

	/// ko: '경유역 추가'
	String get viaAdd => '경유역 추가';

	/// ko: '경유역 빼기'
	String get viaRemove => '경유역 빼기';

	/// ko: '여기서 환승'
	String get viaChange => '여기서 환승';

	/// ko: '출발·도착·경유와 같은 역'
	String get viaSame => '출발·도착·경유와 같은 역';

	/// ko: '경유역을 지나는 경로 없음'
	String get viaNone => '경유역을 지나는 경로 없음';

	/// ko: '내림'
	String get boundaryStop => '내림';

	/// ko: '경유'
	String get boundaryVia => '경유';

	/// ko: '같은 열차로 직통'
	String get boundaryStayed => '같은 열차로 직통';

	/// ko: '경로 그림'
	String get figure => '경로 그림';

	/// ko: '펼치기'
	String get figureExpand => '펼치기';

	/// ko: '접기'
	String get figureCollapse => '접기';

	/// ko: '완료'
	String get done => '완료';

	/// ko: '조합 경로 확인 중'
	String get comboChecking => '조합 경로 확인 중';

	/// ko: '조합 경로'
	String get comboTitle => '조합 경로';

	/// ko: '조합 경로 추가 · ${n}번 후보'
	String comboAdded({required Object n}) => '조합 경로 추가 · ${n}번 후보';

	/// ko: '조합 경로 없음 · ${n}번 후보로 변경'
	String comboFallback({required Object n}) => '조합 경로 없음 · ${n}번 후보로 변경';

	/// ko: '$ranges 구간도 함께 변경'
	String alsoChanged({required Object ranges}) => '${ranges} 구간도 함께 변경';

	/// ko: '$a～$b'
	String span({required Object a, required Object b}) => '${a}～${b}';

	/// ko: ', '
	String get listSep => ', ';

	/// ko: '기록 노선 $line'
	String recordedAs({required Object line}) => '기록 노선 ${line}';

	/// ko: '직통 계통'
	String get autoService => '직통 계통';

	/// ko: '운행 계통 고르기'
	String get pickService => '운행 계통 고르기';

	/// ko: '바꾸기'
	String get changeService => '바꾸기';

	/// ko: '(other) {계통 $n개}'
	String servicesCount({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '계통 ${n}개',
	);

	/// ko: '이 구간의 운행 계통'
	String get serviceTitle => '이 구간의 운행 계통';

	/// ko: '표시용 · 기록 노선은 그대로'
	String get serviceNote => '표시용 · 기록 노선은 그대로';

	/// ko: '정하지 않음 · $line'
	String serviceNone({required Object line}) => '정하지 않음 · ${line}';

	/// ko: '(other) {이 구간 ${n}역 통과}'
	String servicePasses({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '이 구간 ${n}역 통과',
	);

	/// ko: '${range}도 함께'
	String serviceAlso({required Object range}) => '${range}도 함께';

	/// ko: '운행 시기 불확실'
	String get serviceMaybe => '운행 시기 불확실';

	/// ko: '$range 구간도 함께 $name'
	String serviceBundled({required Object range, required Object name}) => '${range} 구간도 함께 ${name}';

	/// ko: '경로 미선택 · 경로를 누르면 선택'
	String get noneHint => '경로 미선택 · 경로를 누르면 선택';

	/// ko: '경로 미선택'
	String get noRoute => '경로 미선택';

	/// ko: '(other) {다른 경로 $n개}'
	String otherRoutes({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '다른 경로 ${n}개',
	);

	/// ko: '(other) {1번과 같음 · 노선 $n개}'
	String sameAsFirst({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '1번과 같음 · 노선 ${n}개',
	);

	/// ko: '노선 이름 보기'
	String get linesShow => '노선 이름 보기';

	/// ko: '노선 이름 접기'
	String get linesHide => '노선 이름 접기';

	/// ko: '$name 경유'
	String viaStation({required Object name}) => '${name} 경유';

	/// ko: '원하는 경로가 없으면 경유역 추가'
	String get viaHint => '원하는 경로가 없으면 경유역 추가';

	/// ko: '경유역 바꾸기'
	String get viaFull => '경유역 바꾸기';

	/// ko: '(other) {$n개 역}'
	String stops({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '${n}개 역',
	);

	/// ko: '(other) {노선 $n개}'
	String linesCount({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '노선 ${n}개',
	);

	/// ko: '${n}번 후보'
	String candidate({required Object n}) => '${n}번 후보';

	/// ko: '승차'
	String get stopBoard => '승차';

	/// ko: '하차'
	String get stopExit => '하차';

	/// ko: '출발 $kind'
	String walkStart({required Object kind}) => '출발 ${kind}';

	/// ko: '도착 $kind'
	String walkEnd({required Object kind}) => '도착 ${kind}';

	/// ko: '기록 제외'
	String get notRecorded => '기록 제외';

	/// ko: '이어 탄 기록 수정'
	String get editTitle => '이어 탄 기록 수정';

	/// ko: '저장'
	String get editSave => '저장';

	/// ko: '저장된 경로'
	String get storedRoute => '저장된 경로';

	/// ko: '저장된 경로로'
	String get storedRestore => '저장된 경로로';

	/// ko: '기록마다 날짜 다름 · 날짜를 고치면 하나로 맞춤'
	String get datesDiffer => '기록마다 날짜 다름 · 날짜를 고치면 하나로 맞춤';

	/// ko: '그날 없는 운행 계통 · 정하지 않음으로 변경'
	String get serviceCleared => '그날 없는 운행 계통 · 정하지 않음으로 변경';

	/// ko: '(other) {메모가 있는 기록 $n건 삭제 · 「삭제한 기록」에 30일 보관}'
	String memoLoss({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '메모가 있는 기록 ${n}건 삭제 · 「삭제한 기록」에 30일 보관',
	);

	/// ko: '메모가 옮겨지는 기록'
	String get memoMoved => '메모가 옮겨지는 기록';

	/// ko: '저장 전 확인'
	String get editConfirm => '저장 전 확인';

	/// ko: '이어 탄 기록 삭제'
	String get editDelete => '이어 탄 기록 삭제';

	/// ko: '이어 탄 기록 수정됨'
	String get editSaved => '이어 탄 기록 수정됨';

	/// ko: '그사이 바뀐 기록 · 다시 열어 수정'
	String get editStale => '그사이 바뀐 기록 · 다시 열어 수정';

	/// ko: '확인 필요 · 경로를 고르면 정리'
	String get overlapHint => '확인 필요 · 경로를 고르면 정리';

	/// ko: '노선 변경: $from → $to'
	String dateLines({required Object from, required Object to}) => '노선 변경: ${from} → ${to}';

	/// ko: '노선 변경: $lines'
	String dateLinesNow({required Object lines}) => '노선 변경: ${lines}';

	/// ko: '환승 표시 해제: $stations'
	String dateTransferLost({required Object stations}) => '환승 표시 해제: ${stations}';

	/// ko: '환승 필요: $stations'
	String dateTransferForced({required Object stations}) => '환승 필요: ${stations}';

	/// ko: '나눈 기록은 노선마다 한 건으로 합쳐짐'
	String get splitMerged => '나눈 기록은 노선마다 한 건으로 합쳐짐';

	/// ko: '끊긴 구간 · 다른 경로를 고르면 이어짐'
	String get gapNote => '끊긴 구간 · 다른 경로를 고르면 이어짐';

	/// ko: '승하차가 기록마다 다름 · 저장하면 하나로 맞춤'
	String get pairNote => '승하차가 기록마다 다름 · 저장하면 하나로 맞춤';
}

// Path: years
class Translations$years$ko {
	Translations$years$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '연도별'
	String get title => '연도별';

	/// ko: '활동'
	String get activity => '활동';

	/// ko: '거리'
	String get distance => '거리';

	/// ko: '기록 수'
	String get count => '기록 수';

	/// ko: '새 구간'
	String get fresh => '새 구간';

	/// ko: '가장 많이 탄 해'
	String get busiest => '가장 많이 탄 해';

	/// ko: '날짜 모름'
	String get undated => '날짜 모름';

	/// ko: '그래프·캘린더에서 제외'
	String get undatedHint => '그래프·캘린더에서 제외';

	/// ko: '날짜가 있는 기록 없음'
	String get empty => '날짜가 있는 기록 없음';

	/// ko: '색이 진할수록 많이 탄 날'
	String get activityHint => '색이 진할수록 많이 탄 날';

	/// ko: '기록 없음'
	String get noRides => '기록 없음';

	/// ko: '(other) {$n건}'
	String rides({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '${n}건',
	);

	List<String> get monthHead => [
		'1월',
		'2월',
		'3월',
		'4월',
		'5월',
		'6월',
		'7월',
		'8월',
		'9월',
		'10월',
		'11월',
		'12월',
	];
	List<String> get weekHead => [
		'월',
		'수',
		'금',
	];
}

// Path: trip
class Translations$trip$ko {
	Translations$trip$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '여정으로 묶기'
	String get make => '여정으로 묶기';

	/// ko: '여정 이름'
	String get nameTitle => '여정 이름';

	/// ko: '간사이 여행'
	String get nameHint => '간사이 여행';

	/// ko: '저장'
	String get save => '저장';

	/// ko: '이름 바꾸기'
	String get rename => '이름 바꾸기';

	/// ko: '여정 풀기'
	String get dissolve => '여정 풀기';

	/// ko: '묶음만 해제 · 기록은 유지'
	String get dissolveHint => '묶음만 해제 · 기록은 유지';

	/// ko: '여정 해제됨'
	String get dissolved => '여정 해제됨';

	/// ko: '여정으로 묶음'
	String get made => '여정으로 묶음';

	/// ko: '여정 없음'
	String get empty => '여정 없음';

	/// ko: '탑승 기록을 길게 눌러 여정으로 묶기'
	String get emptyHint => '탑승 기록을 길게 눌러 여정으로 묶기';

	/// ko: '(other) {기록 $n건}'
	String rides({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '기록 ${n}건',
	);

	/// ko: '여정과 기록 삭제'
	String get delete => '여정과 기록 삭제';

	/// ko: '여정과 기록 삭제됨'
	String get deleted => '여정과 기록 삭제됨';

	/// ko: '여정 없음'
	String get missing => '여정 없음';
}

// Path: mapSheet
class Translations$mapSheet$ko {
	Translations$mapSheet$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '이 역 너머 폐지 구간'
	String get beyond => '이 역 너머 폐지 구간';

	/// ko: '정확한 위치 모름'
	String get unlocated => '정확한 위치 모름';

	/// ko: '내 탑승 기록 $count건'
	String rideCount({required Object count}) => '내 탑승 기록 ${count}건';

	/// ko: '구간 보기'
	String get viewSection => '구간 보기';

	/// ko: '지도에 없음'
	String get unmapped => '지도에 없음';

	/// ko: '이 역에 가 봤음'
	String get visited => '이 역에 가 봤음';

	/// ko: '완주율 제외 · 지도의 점만 표시'
	String get visitedHint => '완주율 제외 · 지도의 점만 표시';

	/// ko: '이 역에 가 봤음 · $tone'
	String visitedTone({required Object tone}) => '이 역에 가 봤음 · ${tone}';

	/// ko: '따로 들른 역 없음 · 지도의 역이나 노선 상세의 역을 눌러 추가'
	String get noVisits => '따로 들른 역 없음 · 지도의 역이나 노선 상세의 역을 눌러 추가';

	/// ko: '이 자리를 지나는 노선'
	String get pickerLabel => '이 자리를 지나는 노선';

	/// ko: '이 구간 폐지'
	String get partlyClosed => '이 구간 폐지';

	/// ko: '폐선'
	String get closed => '폐선';

	/// ko: '$line 노선 상세'
	String lineInfo({required Object line}) => '${line} 노선 상세';
}

// Path: date
class Translations$date$ko {
	Translations$date$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations
	List<String> get months => [
		'1',
		'2',
		'3',
		'4',
		'5',
		'6',
		'7',
		'8',
		'9',
		'10',
		'11',
		'12',
	];

	/// ko: '$year.$month.$day'
	String day({required Object year, required Object month, required Object day}) => '${year}.${month}.${day}';

	/// ko: '$year.$month'
	String month({required Object year, required Object month}) => '${year}.${month}';
}

// Path: pack
class Translations$pack$ko {
	Translations$pack$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '사용 중'
	String get inUse => '사용 중';

	/// ko: '새 데이터 확인'
	String get check => '새 데이터 확인';

	/// ko: '확인하는 중'
	String get checking => '확인하는 중';

	/// ko: '최신 데이터 사용 중'
	String get upToDate => '최신 데이터 사용 중';

	/// ko: '새 데이터 $edition'
	String available({required Object edition}) => '새 데이터 ${edition}';

	/// ko: '내려받기 크기 $size MB'
	String size({required Object size}) => '내려받기 크기 ${size} MB';

	/// ko: '내려받기'
	String get download => '내려받기';

	/// ko: '내려받는 중 $percent%'
	String downloading({required Object percent}) => '내려받는 중 ${percent}%';

	/// ko: '취소'
	String get cancel => '취소';

	/// ko: '검증하는 중'
	String get verifying => '검증하는 중';

	/// ko: '새 데이터 준비 완료 · $edition'
	String installed({required Object edition}) => '새 데이터 준비 완료 · ${edition}';

	/// ko: '다음 시작 때 자동 적용'
	String get installedHint => '다음 시작 때 자동 적용';

	/// ko: '지금 적용'
	String get apply => '지금 적용';

	/// ko: '서명 확인 실패 · 받지 않음'
	String get refusedSignature => '서명 확인 실패 · 받지 않음';

	/// ko: '데이터 형식 오류 · 받지 않음'
	String get refusedFormat => '데이터 형식 오류 · 받지 않음';

	/// ko: '이전에 본 것보다 오래된 데이터 · 받지 않음'
	String get refusedDowngrade => '이전에 본 것보다 오래된 데이터 · 받지 않음';

	/// ko: '새 데이터는 앱 업데이트 필요'
	String get needsApp => '새 데이터는 앱 업데이트 필요';

	/// ko: '저장 공간 부족 · $size MB 필요'
	String noSpace({required Object size}) => '저장 공간 부족 · ${size} MB 필요';

	/// ko: '내려받기 실패 · 사용 중인 데이터는 그대로'
	String get failed => '내려받기 실패 · 사용 중인 데이터는 그대로';

	/// ko: '연결 실패 · 네트워크 확인'
	String get checkFailed => '연결 실패 · 네트워크 확인';

	/// ko: '공개된 새 데이터 없음 · 현재 버전 유지'
	String get noRelease => '공개된 새 데이터 없음 · 현재 버전 유지';

	/// ko: '내려받기 취소함'
	String get cancelled => '내려받기 취소함';

	/// ko: '누를 때만 내려받음 · 서명 확인 뒤 적용'
	String get hint => '누를 때만 내려받음 · 서명 확인 뒤 적용';

	/// ko: '다시 시도'
	String get retry => '다시 시도';

	/// ko: '다시 확인'
	String get recheck => '다시 확인';

	/// ko: '자세히'
	String get details => '자세히';
}

// Path: planned
class Translations$planned$ko {
	Translations$planned$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '예정'
	String get badge => '예정';

	/// ko: 'D-$n'
	String daysLeft({required Object n}) => 'D-${n}';

	/// ko: '곧 탈 구간'
	String get legend => '곧 탈 구간';

	/// ko: '그날 0시(JST)부터 탄 기록'
	String get dateNote => '그날 0시(JST)부터 탄 기록';

	/// ko: '예정은 연월일까지 입력'
	String get exactDay => '예정은 연월일까지 입력';

	/// ko: '1년 뒤까지 입력'
	String get tooFar => '1년 뒤까지 입력';

	/// ko: '예정 저장'
	String get save => '예정 저장';

	/// ko: '예정 추가'
	String get added => '예정 추가';

	/// ko: '곧 탈 승차권'
	String get ticket => '곧 탈 승차권';

	/// ko: '타면 새 구간 $km km'
	String newKm({required Object km}) => '타면 새 구간 ${km} km';

	/// ko: '새 구간 없음'
	String get noNew => '새 구간 없음';

	/// ko: '예정으로 바뀌면 통계에서 빠짐'
	String get becomes => '예정으로 바뀌면 통계에서 빠짐';

	/// ko: '지난 예정 $n건'
	String bannerTitle({required Object n}) => '지난 예정 ${n}건';

	/// ko: '탔으면 그대로 두기, 못 탔으면 수정·삭제'
	String get bannerBody => '탔으면 그대로 두기, 못 탔으면 수정·삭제';

	/// ko: '그대로 두기'
	String get keep => '그대로 두기';

	/// ko: '$ridden km (+예정 $planned km)'
	String tripKm({required Object ridden, required Object planned}) => '${ridden} km (+예정 ${planned} km)';

	/// ko: '(other) {곧 탈 구간 $n건 · $km km}'
	String summary({required num n, required Object km}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '곧 탈 구간 ${n}건 · ${km} km',
	);

	/// ko: '예정 $n건 제외'
	String exportSkipped({required Object n}) => '예정 ${n}건 제외';

	/// ko: '탑승'
	String get section => '탑승';

	/// ko: '탄 기록'
	String get ridden => '탄 기록';

	/// ko: '+예정 $n'
	String plus({required Object n}) => '+예정 ${n}';
}

// Path: station
class Translations$station$ko {
	Translations$station$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '역 상세'
	String get open => '역 상세';

	/// ko: '역 상세 펼치기'
	String get expand => '역 상세 펼치기';

	/// ko: '역 상세 접기'
	String get collapse => '역 상세 접기';

	/// ko: '요약만 보기'
	String get summary => '요약만 보기';

	/// ko: '닫기'
	String get close => '닫기';

	/// ko: '역 없음'
	String get missing => '역 없음';

	/// ko: '$line, 역 번호 $number'
	String number({required Object line, required Object number}) => '${line}, 역 번호 ${number}';

	/// ko: '역 번호 $number'
	String numberOnly({required Object number}) => '역 번호 ${number}';

	/// ko: '$line, 옛 역 번호 $number'
	String formerNumber({required Object line, required Object number}) => '${line}, 옛 역 번호 ${number}';

	/// ko: '~$year'
	String until({required Object year}) => '~${year}';

	/// ko: '가 봤음'
	String get visited => '가 봤음';

	/// ko: '(other) {지난 기록 $n건}'
	String rides({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '지난 기록 ${n}건',
	);

	/// ko: '폐역'
	String get closed => '폐역';

	/// ko: '개업 전'
	String get before => '개업 전';

	/// ko: '이 역의 다른 노선'
	String get otherLines => '이 역의 다른 노선';

	/// ko: '$name 외 $n'
	String more({required Object name, required Object n}) => '${name} 외 ${n}';

	/// ko: '이웃 역 $names'
	String nextTo({required Object names}) => '이웃 역 ${names}';

	/// ko: '방문 기록'
	String get visits => '방문 기록';

	/// ko: '방문일 수정'
	String get editDate => '방문일 수정';

	/// ko: '연혁'
	String get history => '연혁';

	/// ko: '전체 $n건'
	String allEvents({required Object n}) => '전체 ${n}건';

	/// ko: '개업'
	String get opened => '개업';

	/// ko: '폐역'
	String get closing => '폐역';

	/// ko: '$lines 정차 시작'
	String lineOpened({required Object lines}) => '${lines} 정차 시작';

	/// ko: '$lines 정차 종료'
	String lineClosed({required Object lines}) => '${lines} 정차 종료';

	/// ko: '마지막 영업일 $date'
	String lastDay({required Object date}) => '마지막 영업일 ${date}';

	/// ko: '여객 취급 종료 · 신호장·분기점'
	String get downgraded => '여객 취급 종료 · 신호장·분기점';

	/// ko: '이설'
	String get moved => '이설';

	/// ko: '운휴'
	String get suspended => '운휴';

	/// ko: '운행 재개'
	String get resumed => '운행 재개';

	/// ko: '$lines $what'
	String onLines({required Object lines, required Object what}) => '${lines} ${what}';

	/// ko: '역 이름 $from → $to'
	String renamed({required Object from, required Object to}) => '역 이름 ${from} → ${to}';

	/// ko: '역 번호 $from → $to'
	String renumbered({required Object from, required Object to}) => '역 번호 ${from} → ${to}';

	/// ko: '이설 전 역'
	String get beforeMove => '이설 전 역';

	/// ko: '이설 뒤 역'
	String get afterMove => '이설 뒤 역';

	/// ko: '역 정보'
	String get info => '역 정보';

	/// ko: '도도부현'
	String get pref => '도도부현';

	/// ko: '위치'
	String get location => '위치';

	/// ko: '운영사'
	String get operators => '운영사';

	/// ko: '노선 종류'
	String get lineTypes => '노선 종류';

	/// ko: '노선별 이름'
	String get lineNames => '노선별 이름';

	/// ko: '다른 이름'
	String get aliases => '다른 이름';

	/// ko: '옛 이름'
	String get formerNames => '옛 이름';

	/// ko: '$line: $name'
	String listed({required Object line, required Object name}) => '${line}: ${name}';

	/// ko: '(other) {운행 계통}'
	String services({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n,
		other: '운행 계통',
	);

	/// ko: '운행 계통 $name'
	String runsAs({required Object name}) => '운행 계통 ${name}';

	/// ko: '운행 계통 $span'
	String runsSpan({required Object span}) => '운행 계통 ${span}';
}

// Path: map.chip
class Translations$map$chip$ko {
	Translations$map$chip$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '승차만'
	String get ridden => '승차만';

	/// ko: '폐선'
	String get closed => '폐선';

	/// ko: '역 이름'
	String get names => '역 이름';

	/// ko: '도도부현'
	String get heat => '도도부현';

	/// ko: '연도'
	String get year => '연도';
}

// Path: record.status
class Translations$record$status$ko {
	Translations$record$status$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '일부 구간만 반영'
	String get partial => '일부 구간만 반영';

	/// ko: '확인 필요'
	String get needsInput => '확인 필요';

	/// ko: '확인 필요'
	String get unknownRef => '확인 필요';

	/// ko: '확인 필요'
	String get invalid => '확인 필요';

	/// ko: '계산 실패'
	String get error => '계산 실패';
}

// Path: record.view
class Translations$record$view$ko {
	Translations$record$view$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '노선'
	String get lines => '노선';

	/// ko: '탑승 기록'
	String get rides => '탑승 기록';

	/// ko: '역 방문'
	String get visits => '역 방문';

	/// ko: '여정'
	String get trips => '여정';
}

// Path: record.era
class Translations$record$era$ko {
	Translations$record$era$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '현재'
	String get current => '현재';

	/// ko: '폐선'
	String get closed => '폐선';
}

// Path: record.category
class Translations$record$category$ko {
	Translations$record$category$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: 'JR'
	String get jr => 'JR';

	/// ko: '대형 사철'
	String get majorPrivate => '대형 사철';

	/// ko: '준대형 사철'
	String get semiMajorPrivate => '준대형 사철';

	/// ko: '공영'
	String get public => '공영';

	/// ko: '일반 사철'
	String get generalPrivate => '일반 사철';

	/// ko: '모노레일'
	String get monorail => '모노레일';

	/// ko: '경전철(AGT)'
	String get agt => '경전철(AGT)';

	/// ko: '케이블카'
	String get cable => '케이블카';
}

// Path: record.filter
class Translations$record$filter$ko {
	Translations$record$filter$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '전체'
	String get all => '전체';

	/// ko: '일부 탄 노선'
	String get riding => '일부 탄 노선';

	/// ko: '안 탄 노선'
	String get unridden => '안 탄 노선';

	/// ko: '완주'
	String get complete => '완주';
}

// Path: stats.kpi
class Translations$stats$kpi$ko {
	Translations$stats$kpi$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '탄 노선'
	String get lines => '탄 노선';

	/// ko: '완주'
	String get complete => '완주';

	/// ko: '지나간 역'
	String get stations => '지나간 역';

	/// ko: '탄 회사'
	String get operators => '탄 회사';
}

// Path: session.state
class Translations$session$state$ko {
	Translations$session$state$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '?'
	String get maybe => '?';

	/// ko: '운휴'
	String get suspended => '운휴';

	/// ko: '휴무'
	String get offSeason => '휴무';

	/// ko: '운휴 $year~'
	String suspendedSince({required Object year}) => '운휴 ${year}~';

	/// ko: '~$year'
	String until({required Object year}) => '~${year}';

	/// ko: '$year~'
	String since({required Object year}) => '${year}~';

	/// ko: '$from~$to'
	String span({required Object from, required Object to}) => '${from}~${to}';
}

// Path: data.notice
class Translations$data$notice$ko {
	Translations$data$notice$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '백업 폴더에 더 새로운 기록 있음 · 복원 필요'
	String get needsMerge => '백업 폴더에 더 새로운 기록 있음 · 복원 필요';

	/// ko: '자동 백업 실패'
	String get failed => '자동 백업 실패';

	/// ko: '백업 폴더 다시 선택 필요'
	String get folderLost => '백업 폴더 다시 선택 필요';

	/// ko: '백업 폴더에 읽지 못한 파일 있음'
	String get unreadable => '백업 폴더에 읽지 못한 파일 있음';

	/// ko: '최근 변경이 1주일 넘게 백업되지 않음'
	String get stale => '최근 변경이 1주일 넘게 백업되지 않음';

	/// ko: '백업 폴더 선택 필요'
	String get noFolder => '백업 폴더 선택 필요';
}

// Path: data.preview
class Translations$data$preview$ko {
	Translations$data$preview$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '병합 전 확인'
	String get title => '병합 전 확인';

	/// ko: '되돌리기 전 확인'
	String get revertTitle => '되돌리기 전 확인';

	/// ko: '추가'
	String get added => '추가';

	/// ko: '변경'
	String get changed => '변경';

	/// ko: '삭제'
	String get deleted => '삭제';

	/// ko: '되살림'
	String get revived => '되살림';

	/// ko: '병합'
	String get merge => '병합';

	/// ko: '되돌리기'
	String get revert => '되돌리기';

	/// ko: '취소'
	String get cancel => '취소';

	/// ko: '날짜'
	String get date => '날짜';

	/// ko: '노선'
	String get line => '노선';

	/// ko: '출발역'
	String get from => '출발역';

	/// ko: '도착역'
	String get to => '도착역';

	/// ko: '역'
	String get station => '역';

	/// ko: '거리'
	String get distance => '거리';

	/// ko: '이름'
	String get name => '이름';

	/// ko: '그 밖의 내용'
	String get other => '그 밖의 내용';

	/// ko: '$field: $before → $after'
	String change({required Object field, required Object before, required Object after}) => '${field}: ${before} → ${after}';

	/// ko: '날짜 모름'
	String get noDate => '날짜 모름';

	/// ko: '바뀌는 기록 없음'
	String get none => '바뀌는 기록 없음';

	/// ko: '설정 포함'
	String get settings => '설정 포함';

	/// ko: '처음 보는 기기의 기록 포함'
	String get unseenDevice => '처음 보는 기기의 기록 포함';
}

// Path: sources.n02
class Translations$sources$n02$ko {
	Translations$sources$n02$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '国土数値情報 鉄道データ (N02)'
	String get name => '国土数値情報 鉄道データ (N02)';

	/// ko: '선로 모양, 역 좌표 교정'
	String get use => '선로 모양, 역 좌표 교정';

	/// ko: '국토교통성. 2020년 이후 판 CC BY 4.0, 그 전 판은 国土数値情報 이용 조건. 「国土数値情報（鉄道データ）」（国土交通省）を加工して作成。このデータは国土交通省が作成したものではありません。'
	String get terms => '국토교통성. 2020년 이후 판 CC BY 4.0, 그 전 판은 国土数値情報 이용 조건. 「国土数値情報（鉄道データ）」（国土交通省）を加工して作成。このデータは国土交通省が作成したものではありません。';
}

// Path: sources.n05
class Translations$sources$n05$ko {
	Translations$sources$n05$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '国土数値情報 鉄道時系列データ (N05)'
	String get name => '国土数値情報 鉄道時系列データ (N05)';

	/// ko: 'N02와 OpenStreetMap에 없는 폐선 구간의 선로 모양, 폐역 등 일부 역의 좌표, 환승역의 노선별 승강장 위치'
	String get use => 'N02와 OpenStreetMap에 없는 폐선 구간의 선로 모양, 폐역 등 일부 역의 좌표, 환승역의 노선별 승강장 위치';

	/// ko: '국토교통성. 国土数値情報 이용 조건 (비상업). 「国土数値情報（鉄道時系列データ）」（国土交通省）を加工して作成。このデータは国土交通省が作成したものではありません。'
	String get terms => '국토교통성. 国土数値情報 이용 조건 (비상업). 「国土数値情報（鉄道時系列データ）」（国土交通省）を加工して作成。このデータは国土交通省が作成したものではありません。';
}

// Path: sources.n03
class Translations$sources$n03$ko {
	Translations$sources$n03$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '국토수치정보 행정구역 (N03)'
	String get name => '국토수치정보 행정구역 (N03)';

	/// ko: '일본 윤곽과 도도부현 경계, 경계를 넘는 구간의 도도부현별 거리, 배경 일부 섬의 모양'
	String get use => '일본 윤곽과 도도부현 경계, 경계를 넘는 구간의 도도부현별 거리, 배경 일부 섬의 모양';

	/// ko: '「国土数値情報（行政区域データ）」（国土交通省）を加工して作成。このデータは国土交通省が作成したものではありません。'
	String get terms => '「国土数値情報（行政区域データ）」（国土交通省）を加工して作成。このデータは国土交通省が作成したものではありません。';
}

// Path: sources.naturalEarth
class Translations$sources$naturalEarth$ko {
	Translations$sources$naturalEarth$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: 'Natural Earth'
	String get name => 'Natural Earth';

	/// ko: '일본 밖 주변 땅의 모양과 국경선 (배경)'
	String get use => '일본 밖 주변 땅의 모양과 국경선 (배경)';

	/// ko: 'Public Domain. Made with Natural Earth'
	String get terms => 'Public Domain. Made with Natural Earth';
}

// Path: sources.gsi
class Translations$sources$gsi$ko {
	Translations$sources$gsi$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '国土地理院 ベクトルタイル・最適化ベクトルタイル'
	String get name => '国土地理院 ベクトルタイル・最適化ベクトルタイル';

	/// ko: '현행 구간과 선로가 남은 폐선 구간의 선로 모양, 田端信号場 일대 선로 모양 일부, 옛 선로·정류장 위치를 읽은 공중사진'
	String get use => '현행 구간과 선로가 남은 폐선 구간의 선로 모양, 田端信号場 일대 선로 모양 일부, 옛 선로·정류장 위치를 읽은 공중사진';

	/// ko: '国土地理院コンテンツ利用規約 (公共データ利用規約 第1.0版, PDL1.0). 出典：国土地理院最適化ベクトルタイル（https://github.com/gsi-cyberjapan/optimal_bvmap）。「国土地理院最適化ベクトルタイル（鉄道中心線）」を加工して作成。出典：国土地理院ベクトルタイル（鉄道中心線）を加工して作成'
	String get terms => '国土地理院コンテンツ利用規約 (公共データ利用規約 第1.0版, PDL1.0). 出典：国土地理院最適化ベクトルタイル（https://github.com/gsi-cyberjapan/optimal_bvmap）。「国土地理院最適化ベクトルタイル（鉄道中心線）」を加工して作成。出典：国土地理院ベクトルタイル（鉄道中心線）を加工して作成';
}

// Path: sources.stationDatabase
class Translations$sources$stationDatabase$ko {
	Translations$sources$stationDatabase$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: 'station_database'
	String get name => 'station_database';

	/// ko: '역 목록과 좌표'
	String get use => '역 목록과 좌표';

	/// ko: 'Seo-4d696b75. CC BY-SA 4.0'
	String get terms => 'Seo-4d696b75. CC BY-SA 4.0';
}

// Path: sources.wikipedia
class Translations$sources$wikipedia$ko {
	Translations$sources$wikipedia$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '일본어 위키백과'
	String get name => '일본어 위키백과';

	/// ko: '노선도, 연결, 폐선 이력, 일본어 읽는 법'
	String get use => '노선도, 연결, 폐선 이력, 일본어 읽는 법';

	/// ko: 'CC BY-SA 4.0'
	String get terms => 'CC BY-SA 4.0';
}

// Path: sources.wikidata
class Translations$sources$wikidata$ko {
	Translations$sources$wikidata$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: 'Wikidata'
	String get name => 'Wikidata';

	/// ko: '영어 이름, 일부 역·시 좌표, 노선 색(근사)'
	String get use => '영어 이름, 일부 역·시 좌표, 노선 색(근사)';

	/// ko: 'CC0 1.0'
	String get terms => 'CC0 1.0';
}

// Path: sources.namuwiki
class Translations$sources$namuwiki$ko {
	Translations$sources$namuwiki$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '나무위키'
	String get name => '나무위키';

	/// ko: '한국어 표제어 표기. 본문은 쓰지 않음'
	String get use => '한국어 표제어 표기. 본문은 쓰지 않음';

	/// ko: '사이트 라이선스 CC BY-NC-SA 2.0 KR'
	String get terms => '사이트 라이선스 CC BY-NC-SA 2.0 KR';
}

// Path: sources.noritsubushi
class Translations$sources$noritsubushi$ko {
	Translations$sources$noritsubushi$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '노리츠부시'
	String get name => '노리츠부시';

	/// ko: '영업거리, 역 순서, 기본 날짜, 일본어 표기'
	String get use => '영업거리, 역 순서, 기본 날짜, 일본어 표기';

	/// ko: '사실 정보로 사용'
	String get terms => '사실 정보로 사용';
}

// Path: sources.others
class Translations$sources$others$ko {
	Translations$sources$others$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '그 밖의 사실 근거'
	String get name => '그 밖의 사실 근거';

	/// ko: '사업자 공식 자료(영어 역 이름 등), 公共交通オープンデータセンター, 국립국회도서관·국립공문서관 공개 자료, 日本郵便 우편번호 자료, 역명판 사진'
	String get use => '사업자 공식 자료(영어 역 이름 등), 公共交通オープンデータセンター, 국립국회도서관·국립공문서관 공개 자료, 日本郵便 우편번호 자료, 역명판 사진';

	/// ko: '사실 정보로 사용. 출처는 데이터 행마다 기록, 전체 목록은 저장소의 data/NOTICE.md'
	String get terms => '사실 정보로 사용. 출처는 데이터 행마다 기록, 전체 목록은 저장소의 data/NOTICE.md';
}

// Path: sources.terrainTiles
class Translations$sources$terrainTiles$ko {
	Translations$sources$terrainTiles$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: 'Terrain Tiles (Mapzen, AWS Open Data)'
	String get name => 'Terrain Tiles (Mapzen, AWS Open Data)';

	/// ko: '지형 지도의 산 음영 (온라인)'
	String get use => '지형 지도의 산 음영 (온라인)';

	/// ko: 'SRTM, GMTED2010: U.S. Geological Survey. ETOPO1: NOAA'
	String get terms => 'SRTM, GMTED2010: U.S. Geological Survey. ETOPO1: NOAA';
}

// Path: sources.openFreeMap
class Translations$sources$openFreeMap$ko {
	Translations$sources$openFreeMap$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: 'OpenFreeMap'
	String get name => 'OpenFreeMap';

	/// ko: '지도의 호수·강·숲·도로·건물 (온라인)'
	String get use => '지도의 호수·강·숲·도로·건물 (온라인)';

	/// ko: 'OpenFreeMap © OpenMapTiles. Data from OpenStreetMap'
	String get terms => 'OpenFreeMap © OpenMapTiles. Data from OpenStreetMap';
}

// Path: sources.openStreetMap
class Translations$sources$openStreetMap$ko {
	Translations$sources$openStreetMap$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: 'OpenStreetMap'
	String get name => 'OpenStreetMap';

	/// ko: 'N02에 없는 선로 모양'
	String get use => 'N02에 없는 선로 모양';

	/// ko: '© OpenStreetMap contributors. ODbL 1.0. rail-osm.pmtiles 파일에만 적용'
	String get terms => '© OpenStreetMap contributors. ODbL 1.0. rail-osm.pmtiles 파일에만 적용';
}

// Path: sources.noto
class Translations$sources$noto$ko {
	Translations$sources$noto$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: 'Noto Sans, Noto Sans CJK'
	String get name => 'Noto Sans, Noto Sans CJK';

	/// ko: '지도의 역 이름 글자'
	String get use => '지도의 역 이름 글자';

	/// ko: 'SIL OFL 1.1. 전문은 오픈소스 라이선스 화면'
	String get terms => 'SIL OFL 1.1. 전문은 오픈소스 라이선스 화면';
}

// Path: train.kinds
class Translations$train$kinds$ko {
	Translations$train$kinds$ko._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// ko: '신칸센'
	String get shinkansen => '신칸센';

	/// ko: '특급'
	String get ltdExp => '특급';

	/// ko: '급행'
	String get express => '급행';

	/// ko: '쾌속'
	String get rapid => '쾌속';

	/// ko: '보통'
	String get local => '보통';

	/// ko: '라이너'
	String get liner => '라이너';

	/// ko: '관광'
	String get sightseeing => '관광';

	/// ko: '야간'
	String get night => '야간';
}

/// The flat map containing all translations for locale <ko>.
/// Only for edge cases! For simple maps, use the map function of this library.
///
/// The Dart AOT compiler has issues with very large switch statements,
/// so the map is split into smaller functions (512 entries each).
extension on Translations {
	dynamic _flatMapFunction(String path) {
		return switch (path) {
			'app.name' => 'noriori',
			'app.loadFailed' => '불러오기 실패',
			'app.reopen' => '불러오기 실패 · 앱 다시 열기 필요',
			'common.jr' => 'JR',
			'common.nonJr' => 'JR 외',
			'common.unnamed' => '이름 없음',
			'tabs.map' => '지도',
			'tabs.record' => '기록',
			'tabs.stats' => '통계',
			'tabs.settings' => '설정',
			'start.loading' => '준비하는 중',
			'start.updateTitle' => '앱 업데이트 필요',
			'start.updateBody' => '더 새로운 앱에서 저장된 기록. 기록은 안전하게 보관 중',
			'start.retryTitle' => '기록 열기 실패',
			'start.retryBody' => '기록은 안전. 잠시 뒤 재시도',
			'start.retryHint' => '계속 실패하면 앱 업데이트 확인',
			'start.restoreTitle' => '기록 파일 손상',
			'start.restoreBody' => '손상된 파일은 보관됨. 백업에서 복원 가능',
			'start.retry' => '다시 시도',
			'start.noSpaceTitle' => '저장 공간 부족',
			'start.noSpaceBody' => '기록은 안전. 공간 확보 뒤 재시도',
			'start.restoreAction' => '복원하기',
			'start.details' => '자세히',
			'start.errorCode' => ({required Object code}) => '코드 ${code}',
			'start.rescue' => '기록 파일 내보내기',
			'start.rescueHint' => '지금 기록을 파일 하나로 공유 · 다른 기기나 재설치 뒤 복원 가능',
			'start.rescueOriginalHint' => '지금 기록 파일의 원본을 그대로 공유',
			'start.rescued' => '기록 파일 내보냄',
			'start.rescuedOriginal' => '기록 파일 원본 내보냄',
			'start.rescuedRaw' => '백업 형식으로 읽지 못해 원본 파일로 내보냄',
			'start.rescueNone' => '내보낼 기록 파일 없음',
			'start.rescueFailed' => '기록 파일 내보내기 실패',
			'map.soloOff' => '모든 노선 보기',
			'map.add' => '기록',
			'map.search' => '노선이나 역 찾기',
			'map.closed' => '폐선',
			'map.names' => '역 이름',
			'map.wholeJapan' => '전국 보기',
			'map.mapStyle' => '지도 스타일',
			'map.mapStylePlain' => '플레인 지도',
			'map.mapStylePlainDesc' => '도도부현 경계만',
			'map.mapStyleStandard' => '일반 지도',
			'map.mapStyleStandardDesc' => '도로·건물·지명',
			'map.mapStyleTerrain' => '지형 지도',
			'map.mapStyleTerrainDesc' => '일반 지도 + 산지·숲·강',
			'map.firstRide' => '첫 탑승 기록',
			'map.firstRideHint' => '노선 선택 후 역 2개 누르기',
			'map.left' => ({required Object km}) => '${km} km 남음',
			'map.continueTitle' => '이어서 타기',
			'map.sheetHandle' => '이어서 타기 목록 펼치기',
			'map.year' => '연도',
			'map.yearHint' => '그해까지 탄 구간만 색 표시',
			'map.heat' => '도도부현',
			'map.legend' => '범례',
			'map.compass' => '나침반',
			'map.about' => '지도 출처 정보',
			'map.legendLines' => '노선',
			'map.legendStations' => '역',
			'map.legendOther' => '그 밖',
			'map.legendOff' => '표시 꺼짐',
			'map.legendRiddenJr' => '탄 구간 · JR·국철',
			'map.legendRiddenOther' => '탄 구간 · JR 외',
			'map.legendUnridden' => '안 탄 구간',
			'map.legendPassed' => '지나간 역',
			'map.legendStepped' => '승하차·방문한 역',
			'map.legendTransfer' => '환승역',
			'map.legendMixed' => 'JR·JR 외 함께 탄 역',
			'map.legendClosedRidden' => '탄 폐선',
			'map.legendClosedUnridden' => '안 탄 폐선',
			'map.legendClosedUnknown' => '위치 미확인 폐선',
			'map.legendHeat' => '도도부현 탄 비율',
			'map.chip.ridden' => '승차만',
			'map.chip.closed' => '폐선',
			'map.chip.names' => '역 이름',
			'map.chip.heat' => '도도부현',
			'map.chip.year' => '연도',
			'map.completion' => ({required Object percent}) => '완주율 ${percent}',
			'spotlight.mode' => '노선 색 지도 · 내 기록 숨김',
			'spotlight.close' => '노선 색 지도 닫기',
			'spotlight.fit' => '대상 맞춤',
			'spotlight.mapFrom' => ({required Object station}) => '지도에서 보기, ${station} 기준',
			'spotlight.mapOf' => ({required Object name}) => '${name} 지도에서 보기',
			'spotlight.stop' => '정차',
			'spotlight.pass' => '통과',
			'spotlight.anchor' => '기준역',
			'spotlight.outside' => '경로 밖',
			'spotlight.unknown' => '정차역 미확인',
			'spotlight.noPosition' => '위치 미상',
			'spotlight.asOf' => ({required Object year}) => '${year}년 기준',
			'spotlight.refocus' => ({required Object name}) => '${name}에 지도 맞춤',
			'spotlight.linesOpen' => '노선 목록 펼치기',
			'spotlight.linesClose' => '노선 목록 접기',
			'spotlight.legendPartial' => '일부 열차·방향 정차',
			'spotlight.legendClosed' => '폐선 구간',
			'spotlight.legendAlt' => '다른 갈래',
			'spotlight.stops' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '정차 ${n}', ), 
			'spotlight.passes' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '통과 ${n}', ), 
			'spotlight.stations' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '역 ${n}곳', ), 
			'spotlight.lines' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '노선 ${n}개', ), 
			'record.viaService' => ({required Object name}) => '${name} 탑승',
			'record.empty' => '기록 없음',
			'record.emptyHint' => '노선별 목록이나 검색에서 첫 탑승 기록',
			'record.add' => '기록 추가',
			'record.dateUnknown' => '날짜 모름',
			'record.status.partial' => '일부 구간만 반영',
			'record.status.needsInput' => '확인 필요',
			'record.status.unknownRef' => '확인 필요',
			'record.status.invalid' => '확인 필요',
			'record.status.error' => '계산 실패',
			'record.deleted' => '기록 삭제됨',
			'record.deletedCount' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '기록 ${n}건 삭제됨', ), 
			'record.undo' => '되돌리기',
			'record.delete' => '삭제',
			'record.km' => ({required Object km}) => '${km} km',
			'record.view.lines' => '노선',
			'record.view.rides' => '탑승 기록',
			'record.view.visits' => '역 방문',
			'record.view.trips' => '여정',
			'record.era.current' => '현재',
			'record.era.closed' => '폐선',
			'record.category.jr' => 'JR',
			'record.category.majorPrivate' => '대형 사철',
			'record.category.semiMajorPrivate' => '준대형 사철',
			'record.category.public' => '공영',
			'record.category.generalPrivate' => '일반 사철',
			'record.category.monorail' => '모노레일',
			'record.category.agt' => '경전철(AGT)',
			'record.category.cable' => '케이블카',
			'record.title' => '기록',
			'record.currentLabel' => '현재 노선 전체',
			'record.closedLabel' => '폐지된 구간',
			'record.of' => ({required Object km}) => '${km} km 중',
			'record.lineCount' => ({required Object num, required Object den}) => '노선 ${num} / ${den}개',
			'record.completeCount' => ({required Object num}) => '완주 ${num}',
			'record.filter.all' => '전체',
			'record.filter.riding' => '일부 탄 노선',
			'record.filter.unridden' => '안 탄 노선',
			'record.filter.complete' => '완주',
			'record.lineSub' => ({required Object era, required Object num, required Object den, required Object percent}) => '${era} · ${num} / ${den} km · ${percent}',
			'record.filterEmpty' => '해당 노선 없음',
			'record.picked' => ({required Object count}) => '${count}건 선택',
			'record.pickAll' => '모두 선택',
			'record.deleteRide' => ({required Object from, required Object to}) => '삭제: ${from}→${to}',
			'record.boarded' => ({required Object name}) => '${name} 승차',
			'record.gotOff' => ({required Object name}) => '${name} 하차',
			'record.passedAt' => ({required Object name}) => '${name} 통과',
			'record.sourceNoritsubushi' => '노리츠부시',
			'record.sourceImported' => '가져옴',
			'record.transfers' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '환승 ${n}회', ), 
			'record.roleAlighted' => '승하차',
			'record.rolePassed' => '통과',
			'record.connectedRides' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '이어 탄 기록 ${n}건', ), 
			'record.search' => '탑승 기록 검색',
			'record.searchHint' => '노선·역 이름',
			'record.searchClose' => '검색 닫기',
			'record.filterButton' => '필터',
			'record.filterActive' => '필터 적용 중',
			'record.sortButton' => '정렬',
			'record.sortActive' => '정렬 변경됨',
			'record.filterTitle' => '필터',
			'record.matchScope' => '검색어 매칭 범위',
			'record.matchFrom' => '승차역',
			'record.matchTo' => '하차역',
			'record.matchVia' => '구간 포함 역',
			'record.lines' => '노선',
			'record.source' => '출처',
			'record.sourceManual' => '직접 기록',
			'record.sortTitle' => '정렬',
			'record.sortOrder' => '정렬 방향',
			'record.descending' => '내림차순',
			'record.ascending' => '오름차순',
			'record.sortBy' => '정렬 기준',
			'record.byRideDate' => '탑승일자',
			'record.byDistance' => '거리(km)',
			'record.byAdded' => '추가일자',
			'record.byUpdated' => '수정일자',
			'record.reset' => '초기화',
			'record.cancel' => '취소',
			'record.apply' => '확인',
			'record.noMatch' => '조건에 맞는 기록 없음',
			'record.resetFilter' => '필터 초기화',
			'record.lineRides' => ({required Object n}) => '이 노선의 기록 · ${n}건',
			'record.showRides' => '기록 보기',
			'record.visitEdit' => ({required Object name}) => '방문일 수정: ${name}',
			'record.visitDelete' => ({required Object name}) => '삭제: ${name}',
			'record.journeyVia' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '${n}개 노선 경유', ), 
			'record.journeyMatched' => ({required Object k, required Object n}) => '${k}/${n} 구간',
			'record.journeyCheck' => '확인 필요',
			'record.journeyEdit' => ({required Object from, required Object to}) => '이어 탄 기록 수정: ${from}→${to}',
			'record.journeyDelete' => ({required Object from, required Object to}) => '이어 탄 기록 삭제: ${from}→${to}',
			'record.journeyDeleted' => ({required Object n}) => '이어 탄 기록 ${n}건 삭제',
			'record.journeyGapDeleted' => '가운데 기록 삭제 · 이어 탄 기록이 끊김',
			'record.journeyPart' => ({required Object n, required Object i}) => '${n}건 중 ${i}번째',
			'record.journeyDateSome' => '일부 모름',
			'record.searchHit' => '검색 결과',
			'record.expand' => '펼치기',
			'record.collapse' => '접기',
			'stats.totalRidden' => ({required Object km}) => '누적 탑승 거리 ${km} km',
			'stats.empty' => '기록을 추가하면 완주율 표시',
			'stats.current' => '현재 노선',
			'stats.allTime' => '폐선 포함',
			'stats.ridden' => ({required Object num, required Object den}) => '${num} / ${den} km',
			'stats.operators' => '회사',
			'stats.lines' => '노선',
			'stats.title' => '통계',
			'stats.year' => '연도',
			'stats.yearPick' => '연도 고르기',
			'stats.yearLabel' => ({required Object year}) => '${year}년',
			'stats.rodeOf' => ({required Object num, required Object den}) => '${num} / ${den} km',
			'stats.month' => ({required Object km}) => '이번 달 +${km} km',
			'stats.kpi.lines' => '탄 노선',
			'stats.kpi.complete' => '완주',
			'stats.kpi.stations' => '지나간 역',
			'stats.kpi.operators' => '탄 회사',
			'stats.nearly' => '곧 완주',
			'stats.left' => ({required Object km}) => '${km} km 남음',
			'stats.prefs' => '도도부현',
			'stats.prefHint' => '탄 비율',
			'stats.prefLabel' => ({required Object name, required Object percent}) => '${name} ${percent}',
			'stats.visited' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '타고 내렸거나 들른 역 ${n}곳', ), 
			'stats.decade' => ({required Object year}) => '${year}년대',
			'stats.undecided' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '판정 불가 ${n}구간', ), 
			'stats.review' => ({required num n, required Object km}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '확인 필요 ${n}건 · ${km} km', ), 
			'stats.badges' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '배지 ${n}개', ), 
			'stats.visitedClosed' => ({required Object n}) => '폐역 ${n}곳',
			'stats.spokenRidden' => ({required Object den, required Object num}) => '전체 ${den} km 중 ${num} km',
			'stats.spokenTotal' => ({required Object den}) => '전체 ${den} km',
			'settings.version' => '앱 버전',
			'settings.dataEdition' => '데이터 버전',
			'settings.packSummary' => ({required Object stations, required Object lines}) => '역 ${stations}곳 · 노선 ${lines}개',
			'settings.data' => '백업과 복원',
			'settings.licenses' => '오픈소스 라이선스',
			'settings.sources' => '데이터 출처',
			'settings.showClosed' => '폐역·폐선 표시',
			'settings.showArchive' => '기록할 수 없는 옛 역·노선도 표시',
			'settings.showBranches' => '분기선 표시',
			'settings.theme' => '테마',
			'settings.themeLight' => '라이트',
			'settings.themeDark' => '다크',
			'settings.themeSystem' => '시스템 설정',
			'settings.language' => '언어',
			'settings.carryover' => '사업자 전환 시 기록 승계',
			'settings.carryoverHint' => '끄면 JR에서 이관된 구간은 새 노선으로 집계',
			'settings.showClosedHint' => '지도·기록 공통',
			'search.showOnMap' => '지도에서 보기',
			'search.hint' => '노선·역·열차 이름',
			'search.prompt' => '노선·역·열차 검색',
			'search.none' => '검색 결과 없음',
			'search.archive' => '열람 전용',
			'search.formerly' => ({required Object name}) => '옛 이름 ${name}',
			'search.recent' => '최근 검색',
			'search.clearRecent' => '검색 기록 지우기',
			'search.clearRecentConfirm' => '전체 삭제',
			'search.recentCleared' => '검색 기록 지움',
			'search.removeRecent' => '검색 기록에서 삭제',
			'search.recentRemoved' => '검색 기록에서 삭제함',
			'search.stationIdleNow' => '지금 정차 없음',
			'search.notRecordable' => '기록 불가',
			'session.laps' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '${n}바퀴', ), 
			'session.lapLess' => '한 바퀴 줄이기',
			'session.lapMore' => '한 바퀴 늘리기',
			'session.foldStops' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '${n}역', ), 
			'session.away' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '+${n}역', ), 
			'session.dateTitle' => '탑승일',
			'session.visitDateTitle' => '방문일',
			'session.dateHint' => '2015, 2015-03, 2015-03-14, 198X',
			'session.dateUnknown' => '날짜 모름',
			'session.dateUnknownHint' => '날짜 모름 · 역은 모든 시기, 직통·환승은 마지막 상태',
			'session.datePick' => '달력에서 고르기',
			'session.dateToday' => '오늘',
			'session.dateBad' => '날짜 형식 오류 · 예: 2015, 2015-03, 2015-03-14',
			'session.dateTooEarly' => ({required Object year}) => '${year}년 이후 날짜만 가능',
			'session.apply' => '적용',
			'session.cancel' => '취소',
			'session.main' => '본선',
			'session.pickFrom' => '출발역 선택',
			'session.tempTag' => '임시',
			'session.tempNotice' => '정기 여객 열차 미운행 구간(임시 열차 운행일만 기록 가능)',
			'session.tempPickDay' => '임시 열차 운행일 선택',
			'session.tempNoRun' => '해당일 임시 열차 없음 · 위의 운행일 선택',
			'session.pickTo' => '도착역 선택',
			'session.save' => '기록하기',
			'session.summary' => ({required Object from, required Object to, required Object km}) => '${from} → ${to} · ${km} km',
			'session.noPath' => '경로 없음',
			'session.state.maybe' => '?',
			'session.state.suspended' => '운휴',
			'session.state.offSeason' => '휴무',
			'session.state.suspendedSince' => ({required Object year}) => '운휴 ${year}~',
			'session.state.until' => ({required Object year}) => '~${year}',
			'session.state.since' => ({required Object year}) => '${year}~',
			'session.state.span' => ({required Object from, required Object to}) => '${from}~${to}',
			'session.savedAs' => ({required Object line}) => '탑승일 기준 ${line} 구간',
			'session.movedTo' => ({required Object year, required Object name}) => '${year}년 ${name} 이전',
			'session.handSince' => ({required Object date, required Object line}) => '${date}부터 ${line}',
			'session.handOpen' => '노선 보기 ›',
			'session.handNote' => '이관된 노선으로 기록',
			'session.noticeSeasonSub' => ({required Object from, required Object to}) => '보통 ${from}월~${to}월 운행 · 해당일 운휴',
			'session.noticeSeasonAnySub' => ({required Object from, required Object to}) => '보통 ${from}월~${to}월 운행',
			'session.chooseDirection' => '방향 선택',
			'session.directionKm' => ({required Object km}) => '${km} km',
			'session.chooseRelocation' => '선로 시기 선택',
			'session.relocationOption' => ({required Object date, required Object km}) => '${date} 기준 · ${km} km',
			'session.dontKnow' => '모르겠음',
			'session.today' => '오늘',
			'session.findStop' => '역 찾기',
			'session.meta' => ({required Object operator, required Object km}) => '${operator} · ${km}',
			'session.fresh' => ({required Object km}) => '새로 타는 구간 ${km} km',
			'session.noFresh' => '이미 탄 구간',
			'session.change' => ({required Object before, required Object after}) => '${before} → ${after}',
			'session.nonePickable' => '해당일 선택 가능한 역 없음 · 탑승일 변경 필요',
			'session.maybeHint' => '해당일 운행 여부 미확인',
			'session.saveFailed' => '저장 실패 · 기록 변경 없음',
			'session.spokenKm' => ({required Object km}) => '${km}킬로미터',
			'session.spokenTransfer' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '환승 ${n}개', ), 
			'session.spokenFrom' => '출발역으로 선택됨',
			'session.spokenTo' => '도착역으로 선택됨',
			'session.showClosed' => '폐역·폐선 표시',
			'session.showArchive' => '기록할 수 없는 옛 역·노선도 표시',
			'session.clear' => '선택 해제',
			'session.lap' => '한 바퀴',
			'session.stops' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '${n}개 역', ), 
			'session.closedSection' => ({required Object year}) => '~${year} 폐지',
			'session.closedOffMap' => ({required Object note}) => '${note} · 지도에 없음',
			'session.closedPartOffMap' => ({required Object note, required Object parts}) => '${note} · ${parts} 지도에 없음',
			'session.stretch' => ({required Object from, required Object to}) => '${from}~${to}',
			'session.openedSection' => ({required Object year}) => '${year}년 개업',
			'session.archiveStop' => ({required Object name, required Object year}) => '${name}: 폐역(${year}) · 기록 불가',
			'session.archiveStopNow' => ({required Object name, required Object year, required Object now}) => '${name}: 폐역(${year}) · 기록 불가 · 현 ${now}역 자리',
			'session.archiveStopNoYear' => ({required Object name}) => '${name}: 폐역 · 기록 불가',
			'session.archiveStopNowNoYear' => ({required Object name, required Object now}) => '${name}: 폐역 · 기록 불가 · 현 ${now}역 자리',
			'session.archiveLine' => ({required Object name}) => '${name}: 옛 노선 · 기록 불가',
			'session.from' => '출발',
			'session.to' => '도착',
			'session.whyClosed' => '해당일 영업하지 않은 역',
			'session.whyViewSignal' => '신호장·분기점: 승하차 불가',
			'session.whyViewNoBoarding' => '이 노선 열차 미정차: 승하차 불가',
			'session.whyViewStaff' => '여객 미취급 역: 승하차 불가',
			'session.onlyDown' => '하행만',
			'session.onlyUp' => '상행만',
			'session.onlyOneWay' => '한 방향만',
			'session.spokenOnlyDown' => '하행 열차만 정차',
			'session.spokenOnlyUp' => '상행 열차만 정차',
			'session.spokenOnlyOneWay' => '한 방향 열차만 정차',
			'session.stopDownTitle' => ({required Object name}) => '${name}: 하행만 정차',
			'session.stopUpTitle' => ({required Object name}) => '${name}: 상행만 정차',
			'session.stopOneWayTitle' => ({required Object name}) => '${name}: 한 방향만 정차',
			'session.towardOnly' => ({required Object name}) => '${name} 방면만 승차 가능',
			'session.sectionTitle' => '단방향 구간',
			'session.sectionDetail' => '이 방향 열차 없음',
			'session.aroundTitle' => '단방향 순환 구간',
			'session.aroundDetail' => ({required Object km}) => '순환 거리 ${km} km로 집계',
			'session.reverse' => '방향 바꾸기',
			'session.onlyAlight' => '하차전용',
			'session.alightTitle' => '하차 전용역',
			'session.alightDetail' => '도착역으로만 선택 가능',
			'session.whySuspended' => '해당일 운휴 구간',
			'session.bound' => ({required Object names}) => '${names} 방⁠면',
			'session.spokenClosed' => ({required Object year}) => '${year}년 폐지',
			'session.spokenSuspendedSince' => ({required Object year}) => '${year}년부터 운휴',
			'session.pastKari' => '가',
			'session.pastRinji' => '임',
			'session.spokenPastKari' => '예전 가승강장',
			'session.spokenPastRinji' => '예전 임시역',
			'session.spokenBranch' => ({required Object line, required Object next}) => '${line}, ${next} 분기',
			'session.reverseNow' => ({required Object line}) => '진행 방향을 바꿔 ${line} 직통',
			'session.reverseUsed' => ({required Object line}) => '진행 방향을 바꿔 ${line} 직통(과거)',
			'session.spokenReverse' => '방향 바꿈',
			'session.leaving' => ({required Object name}) => '${name}에서 출발',
			'session.progress' => ({required Object num, required Object den, required Object percent}) => '${num} / ${den} km (${percent})',
			'session.leaveTitle' => '선택한 역 초기화',
			'session.leaveBody' => '다른 노선으로 이동하면 선택한 역이 해제됨',
			'session.leave' => '넘어가기',
			'session.unridableTitle' => '해당일 탑승 불가 구간',
			'session.unridableSave' => '폐지·개업 전·운휴 또는 미정차 · 기록되지 않음',
			'session.unridableDate' => '폐지·개업 전·운휴 또는 미정차 · 탑승일 변경 없음',
			'session.unridableOk' => '확인',
			'session.repick' => '다른 역을 누르면 처음부터 다시 선택',
			'session.closedUnknown' => '폐지 구간',
			'session.suspendedSection' => '운휴 중',
			'session.seasonSection' => '계절 운행',
			'session.relocationOld' => ({required Object km}) => '옛 선로 · ${km} km',
			'session.relocationNew' => ({required Object km}) => '새 선로 · ${km} km',
			'session.spokenOpen' => '영업 중',
			'session.spokenPassing' => '승하차 불가',
			'session.spokenRidden' => '탄 역',
			'session.laneTerminus' => '종점',
			'session.spokenLaneNext' => ({required Object line, required Object next}) => '${line}, ${next} 이어짐',
			'session.spokenSince' => ({required Object year}) => '${year}년부터 영업',
			'session.spokenNotOpen' => '아직 개업 전',
			'session.spokenBranchNoEnd' => ({required Object line}) => '${line}, 분기',
			'session.swapEndpoints' => '출발·도착 바꾸기',
			'session.lastTrainDay' => '막차 기준 전날',
			'data.osBackupLarge' => '기록 파일 20MB 초과 · Android 클라우드 백업에서 제외될 수 있음 · 백업 폴더 선택 필요',
			'data.title' => '백업과 복원',
			'data.folder' => '백업 폴더',
			'data.folderHint' => '앱을 지워도 남는 위치 선택',
			'data.folderNone' => '고르지 않음',
			'data.insideApp' => '앱 삭제 시 함께 사라지는 위치 · 다른 폴더 선택 필요',
			'data.lastBackup' => '마지막 백업',
			'data.never' => '없음',
			'data.lastFailed' => '마지막 백업 실패',
			'data.backupNow' => '지금 백업',
			'data.backupDone' => '백업 완료',
			'data.backupCurrent' => '새로 백업할 내용 없음',
			'data.restore' => '복원',
			'data.restoreHint' => '백업 파일을 현재 기록에 병합. 같은 기록은 나중에 수정한 쪽 유지',
			'data.noFiles' => '백업 파일 없음',
			'data.fileRows' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '기록 ${n}건', ), 
			'data.fileTooNew' => '앱 업데이트 필요',
			'data.fileUnreadable' => '읽을 수 없는 파일',
			'data.refused' => '복원 불가 파일',
			'data.exportQuarantined' => '손상된 파일 내보내기',
			'data.exportHint' => '백업 폴더에 사본 저장',
			'data.exported' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '파일 ${n}개 내보냄', ), 
			'data.finish' => '복원을 마치고 시작',
			'data.notice.needsMerge' => '백업 폴더에 더 새로운 기록 있음 · 복원 필요',
			'data.notice.failed' => '자동 백업 실패',
			'data.notice.folderLost' => '백업 폴더 다시 선택 필요',
			'data.notice.unreadable' => '백업 폴더에 읽지 못한 파일 있음',
			'data.notice.stale' => '최근 변경이 1주일 넘게 백업되지 않음',
			'data.notice.noFolder' => '백업 폴더 선택 필요',
			'data.exportCompat' => 'CSV 내보내기 (노리츠부시 호환)',
			'data.exportCompatHint' => '노리츠부시와 같은 형식',
			'data.exportFull' => 'CSV 내보내기 (전체)',
			'data.exportFullHint' => '경로·날짜 포함',
			'data.exportedUtf8' => ({required Object name}) => 'UTF-8로 저장(일본어 CSV에 없는 글자 포함): ${name}',
			'data.exportFailed' => '내보내기 실패',
			'data.exportBackup' => '백업 파일 내보내기',
			'data.exportBackupHint' => '모든 기록을 파일 하나로 내보내기',
			'data.exportBackupContains' => '공유 전 확인 · 백업 포함: 메모 · 삭제한 기록 · 가져온 CSV 원문과 파일 이름 · 기기 식별자',
			'data.restoreFile' => '파일에서 복원',
			'data.restoreFileHint' => '내보낸 백업 파일 선택',
			'data.preview.title' => '병합 전 확인',
			'data.preview.revertTitle' => '되돌리기 전 확인',
			'data.preview.added' => '추가',
			'data.preview.changed' => '변경',
			'data.preview.deleted' => '삭제',
			'data.preview.revived' => '되살림',
			'data.preview.merge' => '병합',
			'data.preview.revert' => '되돌리기',
			'data.preview.cancel' => '취소',
			'data.preview.date' => '날짜',
			'data.preview.line' => '노선',
			'data.preview.from' => '출발역',
			'data.preview.to' => '도착역',
			'data.preview.station' => '역',
			'data.preview.distance' => '거리',
			'data.preview.name' => '이름',
			'data.preview.other' => '그 밖의 내용',
			'data.preview.change' => ({required Object field, required Object before, required Object after}) => '${field}: ${before} → ${after}',
			'data.preview.noDate' => '날짜 모름',
			'data.preview.none' => '바뀌는 기록 없음',
			'data.preview.settings' => '설정 포함',
			'data.preview.unseenDevice' => '처음 보는 기기의 기록 포함',
			'data.unsaved' => '병합 전 기록 저장 실패 · 기록 변경 없음',
			'data.reverted' => '되돌림 완료',
			'data.snapshots' => '병합 전 기록',
			'data.snapshotsHint' => ({required Object days}) => '${days}일간 보관',
			'data.snapshotRevert' => '이때로 되돌리기',
			'data.delete' => '삭제',
			'data.deleteTitle' => '완전히 삭제',
			'data.deleteBody' => ({required Object name}) => '${name} · 복구 불가',
			'data.salvage' => '이 파일에서 기록 살리기',
			'data.salvageHint' => '읽을 수 있는 기록만 현재 기록에 병합',
			'data.salvaged' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '살린 기록 ${n}건', ), 
			'data.salvageUnreadable' => '일부 기록 읽지 못함',
			'data.salvageNone' => '살릴 기록 없음',
			'data.closedCopies' => '보관 중인 손상 파일',
			'data.closedCopiesHint' => ({required Object days}) => '닫은 뒤 ${days}일간 보관',
			'data.salvageShort' => '살리기',
			'data.exportShort' => '내보내기',
			'data.exportShareHint' => '다른 사람에게 보낼 때는 「CSV 내보내기 (전체)」 권장',
			'data.restoreFailed' => '복원 실패 · 기록 변경 없음',
			'data.deleteFailed' => '삭제 실패',
			'importing.title' => '노리츠부시 기록 가져오기',
			'importing.entryHint' => '내려받은 CSV를 현재 기록에 추가',
			'importing.hint' => '노리츠부시 기록 편집 화면 하단에서 내려받은 CSV 선택. 일반판·코멘트판 모두 가능',
			'importing.choose' => '파일 고르기',
			'importing.refused' => ({required Object name}) => '노리츠부시 CSV 아님: ${name} · 다른 파일 선택 필요',
			'importing.failed' => '가져오기 실패 · 기록 변경 없음',
			'importing.undone' => '되돌림 완료 · 삭제한 기록은 다시 가져올 때 선택 가능',
			'importing.file' => '파일',
			'importing.fresh' => '새 기록',
			'importing.rows' => ({required Object count}) => '${count}건',
			'importing.distance' => '기록 거리 합계',
			'importing.broken' => ({required num n, required Object count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '읽지 못한 행 ${count}건', ), 
			'importing.brokenHint' => '형식 오류로 제외',
			'importing.kmDiffers' => ({required num n, required Object count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '거리가 다른 행 ${count}건', ), 
			'importing.kmDiffersHint' => '파일과 앱의 거리 차이',
			'importing.kmDiffersRow' => ({required Object raw, required Object km}) => '${raw} → 앱 ${km} km',
			'importing.nothing' => '새로 가져올 기록 없음',
			'importing.confirm' => ({required num n, required Object count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '${count}건 가져오기', ), 
			'importing.done' => ({required num n, required Object count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '${count}건 가져옴', ), 
			'importing.undated' => ({required num n, required Object count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '날짜 모름으로 넣은 행 ${count}건', ), 
			'importing.close' => '닫기',
			'importing.undo' => '되돌리기',
			'importing.fullHint' => ({required Object count}) => 'noriori 전체 내보내기 파일 · 기록 ${count}건 중 없는 것만 추가',
			'importing.alighted' => '양 끝 역을 승하차로',
			'importing.alightedHint' => '끄면 양 끝은 통과로 기록',
			'importing.groupFresh' => '새 기록',
			'importing.groupFreshHint' => '그대로 추가',
			'importing.groupDuplicate' => '중복 후보',
			'importing.groupDuplicateHint' => '같은 노선·구간·날짜의 기록 있음 · 기본 제외',
			'importing.groupMissed' => '노선을 찾지 못한 행',
			'importing.groupMissedHint' => '눌러서 노선·역 직접 선택 · 그대로 넣으면 완주율에서 제외',
			'importing.groupDeleted' => '삭제했던 기록',
			'importing.groupDeletedHint' => '고르면 삭제 표시 해제 · 기본 제외',
			'importing.groupExisting' => '이미 있는 기록',
			'importing.groupExistingHint' => '가져온 적 있는 행 · 건너뜀',
			'importing.duplicateOf' => ({required Object what}) => '기존: ${what}',
			'importing.manualBadge' => '직접 선택',
			'importing.manualClear' => '선택 해제',
			_ => null,
		} ?? switch (path) {
			'importing.manualPick' => '직접 선택하기',
			'importing.manualTitle' => '노선·역 직접 선택',
			'importing.manualOriginal' => '파일 원문',
			'importing.missLine' => '노선 없음',
			'importing.missStation' => '역 없음',
			'importing.missPath' => '경로 없음',
			'importing.stepLine' => '노선',
			'importing.stepFrom' => '출발역',
			'importing.stepTo' => '도착역',
			'importing.candidates' => '후보',
			'importing.searchHint' => '노선 이름 검색',
			'importing.noLines' => '찾는 노선 없음',
			'importing.allEras' => '모든 시기 역 보기',
			'importing.allErasHint' => '날짜가 틀렸거나 지금 없는 역일 때',
			'importing.manualConfirm' => '이 구간으로',
			'importing.manualNoPath' => '이 노선으로 갈 수 없는 구간',
			'importing.manualNone' => '선택한 구간 없음',
			'importing.alightDone' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '기록 ${n}건을 승하차로 변경', ), 
			'importing.filesAlight' => '양 끝 승하차로',
			'importing.filesAlightNone' => '바꿀 기록 없음',
			'importing.manualMissing' => '가져올 행 없음',
			'ticket.completeStamp' => '完乗',
			'ticket.rideStamp' => '乗車',
			'ticket.plannedStamp' => '予定',
			'ticket.undo' => '되돌리기',
			'ticket.noDate' => '날짜 모름',
			'ticket.allTime' => '역대',
			'ticket.close' => '닫기',
			'sources.title' => '데이터 출처',
			'sources.intro' => '이름·거리·날짜 등 사실 정보를 여러 출처에서 수집. noriori 데이터는 CC BY-SA 4.0. 선로 모양은 아래 원 자료의 조건을 따르며, OSM 선로 파일만 ODbL 1.0',
			'sources.n02.name' => '国土数値情報 鉄道データ (N02)',
			'sources.n02.use' => '선로 모양, 역 좌표 교정',
			'sources.n02.terms' => '국토교통성. 2020년 이후 판 CC BY 4.0, 그 전 판은 国土数値情報 이용 조건. 「国土数値情報（鉄道データ）」（国土交通省）を加工して作成。このデータは国土交通省が作成したものではありません。',
			'sources.n05.name' => '国土数値情報 鉄道時系列データ (N05)',
			'sources.n05.use' => 'N02와 OpenStreetMap에 없는 폐선 구간의 선로 모양, 폐역 등 일부 역의 좌표, 환승역의 노선별 승강장 위치',
			'sources.n05.terms' => '국토교통성. 国土数値情報 이용 조건 (비상업). 「国土数値情報（鉄道時系列データ）」（国土交通省）を加工して作成。このデータは国土交通省が作成したものではありません。',
			'sources.n03.name' => '국토수치정보 행정구역 (N03)',
			'sources.n03.use' => '일본 윤곽과 도도부현 경계, 경계를 넘는 구간의 도도부현별 거리, 배경 일부 섬의 모양',
			'sources.n03.terms' => '「国土数値情報（行政区域データ）」（国土交通省）を加工して作成。このデータは国土交通省が作成したものではありません。',
			'sources.naturalEarth.name' => 'Natural Earth',
			'sources.naturalEarth.use' => '일본 밖 주변 땅의 모양과 국경선 (배경)',
			'sources.naturalEarth.terms' => 'Public Domain. Made with Natural Earth',
			'sources.gsi.name' => '国土地理院 ベクトルタイル・最適化ベクトルタイル',
			'sources.gsi.use' => '현행 구간과 선로가 남은 폐선 구간의 선로 모양, 田端信号場 일대 선로 모양 일부, 옛 선로·정류장 위치를 읽은 공중사진',
			'sources.gsi.terms' => '国土地理院コンテンツ利用規約 (公共データ利用規約 第1.0版, PDL1.0). 出典：国土地理院最適化ベクトルタイル（https://github.com/gsi-cyberjapan/optimal_bvmap）。「国土地理院最適化ベクトルタイル（鉄道中心線）」を加工して作成。出典：国土地理院ベクトルタイル（鉄道中心線）を加工して作成',
			'sources.stationDatabase.name' => 'station_database',
			'sources.stationDatabase.use' => '역 목록과 좌표',
			'sources.stationDatabase.terms' => 'Seo-4d696b75. CC BY-SA 4.0',
			'sources.wikipedia.name' => '일본어 위키백과',
			'sources.wikipedia.use' => '노선도, 연결, 폐선 이력, 일본어 읽는 법',
			'sources.wikipedia.terms' => 'CC BY-SA 4.0',
			'sources.wikidata.name' => 'Wikidata',
			'sources.wikidata.use' => '영어 이름, 일부 역·시 좌표, 노선 색(근사)',
			'sources.wikidata.terms' => 'CC0 1.0',
			'sources.namuwiki.name' => '나무위키',
			'sources.namuwiki.use' => '한국어 표제어 표기. 본문은 쓰지 않음',
			'sources.namuwiki.terms' => '사이트 라이선스 CC BY-NC-SA 2.0 KR',
			'sources.noritsubushi.name' => '노리츠부시',
			'sources.noritsubushi.use' => '영업거리, 역 순서, 기본 날짜, 일본어 표기',
			'sources.noritsubushi.terms' => '사실 정보로 사용',
			'sources.others.name' => '그 밖의 사실 근거',
			'sources.others.use' => '사업자 공식 자료(영어 역 이름 등), 公共交通オープンデータセンター, 국립국회도서관·국립공문서관 공개 자료, 日本郵便 우편번호 자료, 역명판 사진',
			'sources.others.terms' => '사실 정보로 사용. 출처는 데이터 행마다 기록, 전체 목록은 저장소의 data/NOTICE.md',
			'sources.terrainTiles.name' => 'Terrain Tiles (Mapzen, AWS Open Data)',
			'sources.terrainTiles.use' => '지형 지도의 산 음영 (온라인)',
			'sources.terrainTiles.terms' => 'SRTM, GMTED2010: U.S. Geological Survey. ETOPO1: NOAA',
			'sources.openFreeMap.name' => 'OpenFreeMap',
			'sources.openFreeMap.use' => '지도의 호수·강·숲·도로·건물 (온라인)',
			'sources.openFreeMap.terms' => 'OpenFreeMap © OpenMapTiles. Data from OpenStreetMap',
			'sources.openStreetMap.name' => 'OpenStreetMap',
			'sources.openStreetMap.use' => 'N02에 없는 선로 모양',
			'sources.openStreetMap.terms' => '© OpenStreetMap contributors. ODbL 1.0. rail-osm.pmtiles 파일에만 적용',
			'sources.noto.name' => 'Noto Sans, Noto Sans CJK',
			'sources.noto.use' => '지도의 역 이름 글자',
			'sources.noto.terms' => 'SIL OFL 1.1. 전문은 오픈소스 라이선스 화면',
			'editRide.saved' => '수정됨',
			'editRide.transfers' => '환승한 역',
			'editRide.transfersHint' => '지나간 역 중 환승한 역 선택',
			'editRide.title' => '기록 수정',
			'editRide.missing' => '기록 없음',
			'editRide.date' => '탑승일',
			'editRide.times' => '시각',
			'editRide.train' => '열차명',
			'editRide.car' => '차량 편성',
			'editRide.note' => '메모',
			'editRide.fromAlighted' => '출발역에서 실제로 탔음',
			'editRide.toAlighted' => '도착역에서 실제로 내렸음',
			'editRide.endClosed' => '해당일 승하차 불가',
			'editRide.save' => '저장',
			'editRide.delete' => '삭제',
			'editRide.unridable' => '폐지·개업 전·운휴 또는 미정차 · 기록 변경 없음',
			'editRide.failed' => '저장 실패 · 기록 변경 없음',
			'editRide.route' => '구간',
			'editRide.routeEdit' => '구간 변경',
			'editRide.changed' => '변경됨',
			'editRide.reset' => '원래대로',
			'editRide.apply' => '적용',
			'editRide.changeLine' => '노선 변경',
			'editRide.reselectTo' => '도착역 다시 선택',
			'editRide.needsCheck' => '확인 필요',
			'editRide.multiLineLocked' => '여러 노선 기록 · 구간 변경 불가',
			'editRide.serviceLocked' => '운행 계통 기록 · 구간 변경 불가',
			'editRide.unridableHere' => '이 날짜에 탈 수 없는 구간',
			'editRide.discardTitle' => '저장 안 한 변경',
			'editRide.discardBody' => '나가면 변경 내용 삭제',
			'editRide.discard' => '나가기',
			'editRide.keepEditing' => '계속 수정',
			'editRide.split' => '기록 나누기',
			'editRide.saveBeforeSplit' => '저장 뒤 가능',
			'editRide.serviceRepick' => '계통으로 다시 고르기',
			'editRide.journeyHeader' => ({required Object i, required Object n}) => '이어 탄 기록 ${i}/${n}',
			'editRide.journeyOpen' => '전체 수정',
			'editRide.journeyLocked' => '이어 탄 기록의 구간 · 전체 수정에서 변경',
			'editRide.journeyInnerEnd' => '안쪽 끝은 전체 수정에서 변경',
			'editRide.journeyDate' => '이어 탄 기록 전체의 날짜',
			'split.title' => '기록 나누기',
			'split.pieces' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '기록 ${n}개', ), 
			'split.alightedAdded' => ({required Object n}) => '내린 역 +${n}',
			'split.copied' => '메모·열차 등 나머지 항목은 모든 조각에 복사됨',
			'split.lineBoundaries' => '노선 경계',
			'split.transfers' => '환승한 역',
			'split.hiddenSkipped' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '분기점 ${n}곳 제외', ), 
			'split.alightAtCuts' => '나눈 역에서 내림',
			'split.apply' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '${n}개로 나누기', ), 
			'split.applyNone' => '나누기',
			'split.done' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '기록 ${n}개로 나눔', ), 
			'split.occurrence' => ({required Object n}) => '${n}번째',
			'split.cutHere' => '여기서 나누기',
			'split.cutOn' => '나눔',
			'split.pickHint' => '나눌 역 선택',
			'split.whyNoStop' => '이 방향 열차가 서지 않는 역',
			'split.whyChangesPath' => '나누면 경로가 달라짐',
			'split.failed' => '나누지 못함',
			'lineDetail.soloMap' => '지도에서 이 노선만 보기',
			'lineDetail.current' => '현재 구간',
			'lineDetail.allTime' => '폐지 구간 포함',
			'lineDetail.km' => ({required Object num, required Object den}) => '${num} / ${den} km',
			'lineDetail.completeCurrent' => '현재 구간 완주',
			'lineDetail.selfScore' => '전체 통계 제외 노선 · 이 노선 거리만으로 집계',
			'lineDetail.selfScoreRoute' => '전체 통계 제외 구간 · 이 구간 거리만으로 집계',
			'lineDetail.open' => '노선 상세',
			'lineDetail.record' => '이 노선 기록하기',
			'lineDetail.clear' => '이 노선 탑승 기록 모두 지우기',
			'lineDetail.hint' => '구간 누르기: 탑승 표시 전환 · 길게 눌러 끌기: 여러 구간 전환 · 역의 점 누르기: 방문 표시 전환 · 역 이름 누르기: 역 상세',
			'lineDetail.sectionRidden' => ({required Object from, required Object to}) => '${from}~${to}, 탄 구간. 누르면 탑승 표시 해제',
			'lineDetail.sectionOpen' => ({required Object from, required Object to}) => '${from}~${to}, 안 탄 구간. 누르면 탑승 표시',
			'lineDetail.stopNode' => ({required Object name}) => '${name} 방문 표시 바꾸기',
			'lineDetail.turnedOff' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '기록 ${n}건 수정', ), 
			'lineDetail.turnedOn' => '탑승으로 표시됨',
			'lineDetail.restored' => '기록 복원됨',
			'lineDetail.blockedHidden' => '역이 아닌 지점에서 나뉘어 해제 불가 · 기록에서 직접 수정',
			'lineDetail.blockedPath' => '남은 기록의 경로·날짜가 달라져 해제 불가 · 기록에서 직접 수정',
			'lineDetail.blockedNoStop' => '이 방향 미정차역에서 나뉘어 해제 불가 · 기록에서 직접 수정',
			'lineDetail.blockedOn' => '여기서는 표시 불가 · 역 선택 화면에서 기록',
			'lineDetail.visitAdded' => '방문으로 표시됨',
			'lineDetail.visitRemoved' => '방문 삭제됨',
			'lineDetail.visitByRide' => '승하차 기록으로 표시된 역 · 기록에서 직접 수정',
			'lineDetail.undo' => '되돌리기',
			'lineDetail.joinsTo' => ({required Object name}) => '${name} →',
			'lineDetail.visitDated' => '방문일 변경됨',
			'lineDetail.missing' => '노선 없음',
			'service.kind' => '운행 계통',
			'service.none' => '해당일 운행하지 않은 운행 계통',
			'service.failed' => '기록할 수 없는 구간 · 날짜 확인 필요',
			'train.kind' => '열차',
			'train.kinds.shinkansen' => '신칸센',
			'train.kinds.ltdExp' => '특급',
			'train.kinds.express' => '급행',
			'train.kinds.rapid' => '쾌속',
			'train.kinds.local' => '보통',
			'train.kinds.liner' => '라이너',
			'train.kinds.sightseeing' => '관광',
			'train.kinds.night' => '야간',
			'train.stopsUnknown' => '정차역 미확인 · 경로의 모든 역 표시',
			'train.partial' => '일부 정차',
			'train.boardOnly' => '승차 전용',
			'train.alightOnly' => '하차 전용',
			'train.cannotAlight' => '승차 전용 · 도착역으로 선택 불가',
			'train.cannotBoard' => '하차 전용 · 출발역으로 선택 불가',
			'train.noWay' => '이 방향 정차 없음',
			'train.fullRoute' => '전 구간',
			'train.chooseRoute' => '경로 선택',
			'train.via' => ({required Object name}) => '${name} 경유',
			'train.elsewhere' => '다른 역에서 승하차 · 여러 노선 한 번에 기록',
			'train.missedLine' => ({required Object line, required Object km}) => '${line} ${km} km',
			'train.missed' => ({required Object lines}) => '${lines} 미승차',
			'train.oneLine' => '노선 1개',
			'train.through' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '노선 ${n}개 · 같은 열차로 직통', ), 
			'train.maybeRunning' => '해당일 운행 여부 미확인',
			'train.beforeConfirmed' => '확인된 기간보다 앞',
			'train.none' => '그날 탈 수 없는 구간',
			'train.atStation' => '이 역에 서는 열차',
			'train.all' => ({required Object n}) => '전체 ${n}',
			'train.onLine' => ({required Object n}) => '이 노선을 달리는 열차 · ${n}',
			'train.onLineTitle' => '이 노선을 달리는 열차',
			'train.pickTitle' => '이 구간의 열차',
			'train.unset' => '정하지 않음',
			'train.samePath' => ({required Object km}) => '지금 경로와 같음 · ${km} km',
			'train.otherPath' => ({required Object km, required Object diff}) => '다른 경로 · ${km} km (${diff})',
			'train.release' => '열차 지정 해제',
			'train.addFailed' => '열차 경로 추가 실패',
			'train.released' => ({required Object name}) => '${name} 경로와 다름 · 열차 표시 해제',
			'train.beforeStart' => '운행 시작 전 · 저장 불가',
			'train.betweenEditions' => '운행하지 않은 기간 · 저장 불가',
			'train.afterEnd' => '운행 종료 · 저장 불가',
			'train.stopGone' => ({required Object name}) => '${name} 정차 없음 · 구간 다시 선택',
			'train.pickAgain' => '그날 갈 수 없는 구간 · 다시 선택',
			'train.wayChanged' => ({required Object via}) => '경로 바뀜 · ${via}',
			'train.wayGone' => '고른 경유 없음 · 다시 선택',
			'train.routeLost' => '저장된 경로 없음 · 구간 다시 선택',
			'train.holidays' => '주말·휴일 운행',
			'train.weekdays' => '평일 운행',
			'train.someDays' => '특정일 운행',
			'train.holidaysTag' => '주말·휴일',
			'train.weekdaysTag' => '평일',
			'train.someDaysTag' => '특정일',
			'train.labelOff' => ({required Object name}) => '${name} 표시 해제',
			'confirmDelete.ride' => '기록 삭제',
			'confirmDelete.rides' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '기록 ${n}건 삭제', ), 
			'confirmDelete.journey' => '이어 탄 기록 삭제',
			'confirmDelete.trip' => '여정과 기록 삭제',
			'confirmDelete.visit' => '역 방문 삭제',
			'confirmDelete.tripRides' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '기록 ${n}건도 삭제', ), 
			'confirmDelete.line' => '노선 기록 삭제',
			'confirmDelete.lineTrimmed' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '그중 ${n}건은 이 노선 구간만 삭제, 나머지 유지', ), 
			'confirmDelete.failed' => '삭제 실패 · 기록 변경 없음',
			'deleted.fileOldest' => '예전에 가져온 기록',
			'deleted.title' => '삭제한 기록',
			'deleted.empty' => '삭제한 기록 없음',
			'deleted.keep' => ({required Object days}) => '삭제 후 ${days}일간 복원 가능',
			'deleted.restore' => '되살리기',
			'deleted.restored' => '기록 복원됨',
			'deleted.fileRides' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '기록 ${n}건', ), 
			'deleted.fileDelete' => '이 파일 기록 모두 지우기',
			'deleted.fileDeleteTitle' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '기록 ${n}건 삭제', ), 
			'deleted.fileDeleteBody' => ({required Object file, required Object days}) => '${file}에서 가져온 기록 모두 삭제. 설정의 삭제한 기록에서 ${days}일간 복원 가능',
			'deleted.fileDeleteConfirm' => '삭제',
			'deleted.fileDeleteCancel' => '취소',
			'deleted.fileDeleted' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '기록 ${n}건 삭제됨', ), 
			'deleted.restoredOutside' => '묶음 밖 기록으로 되살림',
			'complete.credit' => 'noriori로 기록',
			'complete.share' => '공유하기',
			'complete.close' => '닫기',
			'collection.title' => '수집',
			'collection.lines' => '노선',
			'collection.operators' => '회사',
			'collection.prefs' => '도도부현',
			'collection.stations' => '역',
			'collection.stationGoal' => ({required Object n}) => '역 ${n}곳',
			'collection.empty' => '없음',
			'collection.closed' => '폐선',
			'collection.closedEmpty' => '탄 구간 중 폐지 구간 없음',
			'collection.closedYear' => ({required Object year}) => '${year}년 폐지',
			'collection.closedUnknown' => '폐지 연도 미상',
			'collection.closedAfter' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '탄 지 ${n}년 뒤', ), 
			'collection.closedTotal' => ({required num n, required Object km}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '이제는 탈 수 없는 구간 ${n}곳 · ${km} km', ), 
			'visits.title' => '가 본 역',
			'visits.count' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '${n}곳', ), 
			'visits.split' => ({required Object open, required Object closed}) => '현행 ${open}곳 · 폐역 ${closed}곳',
			'visits.prefs' => ({required Object n}) => '도도부현 ${n} / 47',
			'visits.unknown' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '도도부현을 모르는 역 ${n}곳', ), 
			'visits.empty' => '가 본 역 없음',
			'visits.breakdown' => ({required Object a, required Object b}) => '승하차 ${a} · 방문 ${b}',
			'remaining.title' => '남은 구간',
			'remaining.entry' => '추천 보기',
			'remaining.shortest' => '곧 완주',
			'remaining.near' => '가까운 곳',
			'remaining.operators' => '회사별',
			'remaining.empty' => '남은 구간 없음',
			'remaining.noneRidden' => '탄 노선 없음',
			'remaining.noneStarted' => '타는 중인 노선 없음',
			'remaining.nearDenied' => '위치 사용 불가 · 설정에서 권한 허용 필요',
			'remaining.nearNone' => ({required Object km}) => '${km} km 안에 남은 구간 없음',
			'remaining.nearAway' => ({required Object km}) => '${km} km',
			'remaining.openSettings' => '설정 열기',
			'remaining.openLocation' => '위치 설정 열기',
			'remaining.nearOff' => '위치 서비스 꺼짐 · 기기 설정에서 켜기 필요',
			'remaining.nearFailed' => '위치 찾기 실패 · 신호 약함',
			'news.title' => '철도망 변경',
			'news.history' => '철도망 변경 내역',
			'news.keep' => ({required Object days}) => '최근 ${days}일 보관',
			'news.ok' => '확인',
			'news.lineOpened' => ({required Object line, required Object km}) => '${line} ${km} km 개업',
			'news.lineClosed' => ({required Object line, required Object km}) => '${line} ${km} km 폐지',
			'news.stationOpened' => ({required Object station, required Object line}) => '${station}역 개업 (${line})',
			'news.stationClosed' => ({required Object station, required Object line}) => '${station}역 폐역 (${line})',
			'news.more' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '그 밖에 ${n}건', ), 
			'news.lineReopened' => ({required Object line, required Object km}) => '${line} ${km} km 개업 · 완주 해제',
			'news.rideDistance' => ({required Object line, required Object before, required Object after}) => '${line} 기록 거리: ${before} km → ${after} km',
			'news.rideReview' => ({required Object line}) => '${line} 기록 확인 필요',
			'news.recordChanges' => '기록 변경',
			'news.networkChanges' => '철도망 변경',
			'news.latest' => ({required Object n}) => '최근 ${n}건',
			'transferKind.direct' => '환승',
			'transferKind.indirect' => '간접환승',
			'transferKind.walk' => '도보환승',
			'journey.title' => '여러 노선 한 번에 기록',
			'journey.hint' => '출발역과 도착역을 고르면 경로를 찾아 여정으로 기록',
			'journey.from' => '출발',
			'journey.to' => '도착',
			'journey.swapEnds' => '출발·도착 맞바꾸기',
			'journey.choose' => '고르기',
			'journey.none' => '이어지는 경로 없음',
			'journey.stationHint' => '역 이름',
			'journey.saved' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '기록 ${n}건 저장', ), 
			'journey.roundTrip' => '왕복',
			'journey.roundTripKm' => ({required Object km}) => '왕복 ${km} km',
			'journey.wayBackOneWay' => '같은 길로 돌아올 수 없음 · 한 방향 구간',
			'journey.wayBackStop' => ({required Object name}) => '같은 길로 돌아올 수 없음 · ${name} 한 방향 정차',
			'journey.wayBackOther' => '같은 길로 돌아올 수 없음',
			'journey.savedRoundTrip' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '왕복 기록 ${n}건 저장', ), 
			'journey.boundaryAlight' => '내려서 환승함',
			'journey.boundaryThrough' => '직통 가능',
			'journey.boundaryPassed' => '통과',
			'journey.boundaryLoading' => '확인 중',
			'journey.seamThrough' => ({required Object date}) => '${date} 이관 · 이후 직통',
			'journey.seamThroughUndated' => '이관 · 이후 직통',
			'journey.seam' => ({required Object date}) => '${date} 이관',
			'journey.seamUndated' => '이관',
			'journey.noStopFrom' => '출발역에 그날 서는 노선 없음',
			'journey.noStopTo' => '도착역에 그날 서는 노선 없음',
			'journey.suspendedMiss' => ({required Object lines}) => '${lines} 그날 운휴',
			'journey.detour' => ({required Object lines}) => '${lines} 그날 운휴 · 우회 경로',
			'journey.stationIdleDay' => '그날 정차 없음',
			'journey.stationIdlePeriod' => '그 시기 정차 없음',
			'journey.stationIdleNow' => '지금 정차 없음',
			'journey.linesMore' => ({required Object n}) => '외 ${n}',
			'journey.route' => '경로',
			'journey.routesTitle' => '경로 후보',
			'journey.routesLoading' => '다른 경로 찾는 중',
			'journey.routeOf' => ({required Object i, required Object n}) => '${i}/${n}',
			'journey.changes' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '환승 ${n}회', ), 
			'journey.changesNone' => '환승 없음',
			'journey.throughCount' => ({required Object n}) => '직통 가능 ${n}',
			'journey.via' => '경유',
			'journey.viaN' => ({required Object n}) => '경유 ${n}',
			'journey.viaAdd' => '경유역 추가',
			'journey.viaRemove' => '경유역 빼기',
			'journey.viaChange' => '여기서 환승',
			'journey.viaSame' => '출발·도착·경유와 같은 역',
			'journey.viaNone' => '경유역을 지나는 경로 없음',
			'journey.boundaryStop' => '내림',
			'journey.boundaryVia' => '경유',
			'journey.boundaryStayed' => '같은 열차로 직통',
			'journey.figure' => '경로 그림',
			'journey.figureExpand' => '펼치기',
			'journey.figureCollapse' => '접기',
			'journey.done' => '완료',
			'journey.comboChecking' => '조합 경로 확인 중',
			'journey.comboTitle' => '조합 경로',
			'journey.comboAdded' => ({required Object n}) => '조합 경로 추가 · ${n}번 후보',
			'journey.comboFallback' => ({required Object n}) => '조합 경로 없음 · ${n}번 후보로 변경',
			'journey.alsoChanged' => ({required Object ranges}) => '${ranges} 구간도 함께 변경',
			'journey.span' => ({required Object a, required Object b}) => '${a}～${b}',
			'journey.listSep' => ', ',
			'journey.recordedAs' => ({required Object line}) => '기록 노선 ${line}',
			'journey.autoService' => '직통 계통',
			'journey.pickService' => '운행 계통 고르기',
			'journey.changeService' => '바꾸기',
			'journey.servicesCount' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '계통 ${n}개', ), 
			'journey.serviceTitle' => '이 구간의 운행 계통',
			'journey.serviceNote' => '표시용 · 기록 노선은 그대로',
			'journey.serviceNone' => ({required Object line}) => '정하지 않음 · ${line}',
			'journey.servicePasses' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '이 구간 ${n}역 통과', ), 
			'journey.serviceAlso' => ({required Object range}) => '${range}도 함께',
			'journey.serviceMaybe' => '운행 시기 불확실',
			'journey.serviceBundled' => ({required Object range, required Object name}) => '${range} 구간도 함께 ${name}',
			'journey.noneHint' => '경로 미선택 · 경로를 누르면 선택',
			'journey.noRoute' => '경로 미선택',
			'journey.otherRoutes' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '다른 경로 ${n}개', ), 
			'journey.sameAsFirst' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '1번과 같음 · 노선 ${n}개', ), 
			'journey.linesShow' => '노선 이름 보기',
			'journey.linesHide' => '노선 이름 접기',
			'journey.viaStation' => ({required Object name}) => '${name} 경유',
			'journey.viaHint' => '원하는 경로가 없으면 경유역 추가',
			'journey.viaFull' => '경유역 바꾸기',
			'journey.stops' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '${n}개 역', ), 
			'journey.linesCount' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '노선 ${n}개', ), 
			'journey.candidate' => ({required Object n}) => '${n}번 후보',
			'journey.stopBoard' => '승차',
			'journey.stopExit' => '하차',
			'journey.walkStart' => ({required Object kind}) => '출발 ${kind}',
			'journey.walkEnd' => ({required Object kind}) => '도착 ${kind}',
			'journey.notRecorded' => '기록 제외',
			'journey.editTitle' => '이어 탄 기록 수정',
			'journey.editSave' => '저장',
			'journey.storedRoute' => '저장된 경로',
			'journey.storedRestore' => '저장된 경로로',
			'journey.datesDiffer' => '기록마다 날짜 다름 · 날짜를 고치면 하나로 맞춤',
			'journey.serviceCleared' => '그날 없는 운행 계통 · 정하지 않음으로 변경',
			'journey.memoLoss' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '메모가 있는 기록 ${n}건 삭제 · 「삭제한 기록」에 30일 보관', ), 
			'journey.memoMoved' => '메모가 옮겨지는 기록',
			'journey.editConfirm' => '저장 전 확인',
			'journey.editDelete' => '이어 탄 기록 삭제',
			'journey.editSaved' => '이어 탄 기록 수정됨',
			'journey.editStale' => '그사이 바뀐 기록 · 다시 열어 수정',
			'journey.overlapHint' => '확인 필요 · 경로를 고르면 정리',
			'journey.dateLines' => ({required Object from, required Object to}) => '노선 변경: ${from} → ${to}',
			'journey.dateLinesNow' => ({required Object lines}) => '노선 변경: ${lines}',
			'journey.dateTransferLost' => ({required Object stations}) => '환승 표시 해제: ${stations}',
			'journey.dateTransferForced' => ({required Object stations}) => '환승 필요: ${stations}',
			'journey.splitMerged' => '나눈 기록은 노선마다 한 건으로 합쳐짐',
			'journey.gapNote' => '끊긴 구간 · 다른 경로를 고르면 이어짐',
			'journey.pairNote' => '승하차가 기록마다 다름 · 저장하면 하나로 맞춤',
			'years.title' => '연도별',
			'years.activity' => '활동',
			'years.distance' => '거리',
			'years.count' => '기록 수',
			'years.fresh' => '새 구간',
			'years.busiest' => '가장 많이 탄 해',
			'years.undated' => '날짜 모름',
			'years.undatedHint' => '그래프·캘린더에서 제외',
			'years.empty' => '날짜가 있는 기록 없음',
			'years.activityHint' => '색이 진할수록 많이 탄 날',
			'years.noRides' => '기록 없음',
			'years.rides' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '${n}건', ), 
			'years.monthHead.0' => '1월',
			'years.monthHead.1' => '2월',
			'years.monthHead.2' => '3월',
			'years.monthHead.3' => '4월',
			'years.monthHead.4' => '5월',
			'years.monthHead.5' => '6월',
			'years.monthHead.6' => '7월',
			'years.monthHead.7' => '8월',
			'years.monthHead.8' => '9월',
			'years.monthHead.9' => '10월',
			'years.monthHead.10' => '11월',
			'years.monthHead.11' => '12월',
			'years.weekHead.0' => '월',
			'years.weekHead.1' => '수',
			'years.weekHead.2' => '금',
			'trip.make' => '여정으로 묶기',
			'trip.nameTitle' => '여정 이름',
			'trip.nameHint' => '간사이 여행',
			'trip.save' => '저장',
			'trip.rename' => '이름 바꾸기',
			'trip.dissolve' => '여정 풀기',
			'trip.dissolveHint' => '묶음만 해제 · 기록은 유지',
			'trip.dissolved' => '여정 해제됨',
			'trip.made' => '여정으로 묶음',
			'trip.empty' => '여정 없음',
			'trip.emptyHint' => '탑승 기록을 길게 눌러 여정으로 묶기',
			'trip.rides' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '기록 ${n}건', ), 
			'trip.delete' => '여정과 기록 삭제',
			'trip.deleted' => '여정과 기록 삭제됨',
			'trip.missing' => '여정 없음',
			'mapSheet.beyond' => '이 역 너머 폐지 구간',
			'mapSheet.unlocated' => '정확한 위치 모름',
			'mapSheet.rideCount' => ({required Object count}) => '내 탑승 기록 ${count}건',
			'mapSheet.viewSection' => '구간 보기',
			'mapSheet.unmapped' => '지도에 없음',
			'mapSheet.visited' => '이 역에 가 봤음',
			'mapSheet.visitedHint' => '완주율 제외 · 지도의 점만 표시',
			'mapSheet.visitedTone' => ({required Object tone}) => '이 역에 가 봤음 · ${tone}',
			'mapSheet.noVisits' => '따로 들른 역 없음 · 지도의 역이나 노선 상세의 역을 눌러 추가',
			'mapSheet.pickerLabel' => '이 자리를 지나는 노선',
			'mapSheet.partlyClosed' => '이 구간 폐지',
			'mapSheet.closed' => '폐선',
			'mapSheet.lineInfo' => ({required Object line}) => '${line} 노선 상세',
			'countryNames.0' => '러시아',
			'countryNames.1' => '대한민국',
			'countryNames.2' => '북한',
			'countryNames.3' => '중국',
			'countryNames.4' => '대만',
			'countryNames.5' => '필리핀',
			'prefNames.0' => '홋카이도',
			'prefNames.1' => '아오모리',
			'prefNames.2' => '이와테',
			'prefNames.3' => '미야기',
			'prefNames.4' => '아키타',
			'prefNames.5' => '야마가타',
			'prefNames.6' => '후쿠시마',
			'prefNames.7' => '이바라키',
			'prefNames.8' => '도치기',
			'prefNames.9' => '군마',
			'prefNames.10' => '사이타마',
			'prefNames.11' => '치바',
			'prefNames.12' => '도쿄',
			'prefNames.13' => '가나가와',
			'prefNames.14' => '니가타',
			'prefNames.15' => '도야마',
			'prefNames.16' => '이시카와',
			'prefNames.17' => '후쿠이',
			'prefNames.18' => '야마나시',
			'prefNames.19' => '나가노',
			'prefNames.20' => '기후',
			'prefNames.21' => '시즈오카',
			'prefNames.22' => '아이치',
			'prefNames.23' => '미에',
			'prefNames.24' => '시가',
			'prefNames.25' => '교토',
			'prefNames.26' => '오사카',
			'prefNames.27' => '효고',
			'prefNames.28' => '나라',
			'prefNames.29' => '와카야마',
			'prefNames.30' => '돗토리',
			'prefNames.31' => '시마네',
			'prefNames.32' => '오카야마',
			'prefNames.33' => '히로시마',
			'prefNames.34' => '야마구치',
			'prefNames.35' => '도쿠시마',
			'prefNames.36' => '카가와',
			'prefNames.37' => '에히메',
			'prefNames.38' => '고치',
			'prefNames.39' => '후쿠오카',
			'prefNames.40' => '사가',
			'prefNames.41' => '나가사키',
			'prefNames.42' => '구마모토',
			'prefNames.43' => '오이타',
			'prefNames.44' => '미야자키',
			'prefNames.45' => '가고시마',
			'prefNames.46' => '오키나와',
			_ => null,
		} ?? switch (path) {
			'date.months.0' => '1',
			'date.months.1' => '2',
			'date.months.2' => '3',
			'date.months.3' => '4',
			'date.months.4' => '5',
			'date.months.5' => '6',
			'date.months.6' => '7',
			'date.months.7' => '8',
			'date.months.8' => '9',
			'date.months.9' => '10',
			'date.months.10' => '11',
			'date.months.11' => '12',
			'date.day' => ({required Object year, required Object month, required Object day}) => '${year}.${month}.${day}',
			'date.month' => ({required Object year, required Object month}) => '${year}.${month}',
			'pack.inUse' => '사용 중',
			'pack.check' => '새 데이터 확인',
			'pack.checking' => '확인하는 중',
			'pack.upToDate' => '최신 데이터 사용 중',
			'pack.available' => ({required Object edition}) => '새 데이터 ${edition}',
			'pack.size' => ({required Object size}) => '내려받기 크기 ${size} MB',
			'pack.download' => '내려받기',
			'pack.downloading' => ({required Object percent}) => '내려받는 중 ${percent}%',
			'pack.cancel' => '취소',
			'pack.verifying' => '검증하는 중',
			'pack.installed' => ({required Object edition}) => '새 데이터 준비 완료 · ${edition}',
			'pack.installedHint' => '다음 시작 때 자동 적용',
			'pack.apply' => '지금 적용',
			'pack.refusedSignature' => '서명 확인 실패 · 받지 않음',
			'pack.refusedFormat' => '데이터 형식 오류 · 받지 않음',
			'pack.refusedDowngrade' => '이전에 본 것보다 오래된 데이터 · 받지 않음',
			'pack.needsApp' => '새 데이터는 앱 업데이트 필요',
			'pack.noSpace' => ({required Object size}) => '저장 공간 부족 · ${size} MB 필요',
			'pack.failed' => '내려받기 실패 · 사용 중인 데이터는 그대로',
			'pack.checkFailed' => '연결 실패 · 네트워크 확인',
			'pack.noRelease' => '공개된 새 데이터 없음 · 현재 버전 유지',
			'pack.cancelled' => '내려받기 취소함',
			'pack.hint' => '누를 때만 내려받음 · 서명 확인 뒤 적용',
			'pack.retry' => '다시 시도',
			'pack.recheck' => '다시 확인',
			'pack.details' => '자세히',
			'planned.badge' => '예정',
			'planned.daysLeft' => ({required Object n}) => 'D-${n}',
			'planned.legend' => '곧 탈 구간',
			'planned.dateNote' => '그날 0시(JST)부터 탄 기록',
			'planned.exactDay' => '예정은 연월일까지 입력',
			'planned.tooFar' => '1년 뒤까지 입력',
			'planned.save' => '예정 저장',
			'planned.added' => '예정 추가',
			'planned.ticket' => '곧 탈 승차권',
			'planned.newKm' => ({required Object km}) => '타면 새 구간 ${km} km',
			'planned.noNew' => '새 구간 없음',
			'planned.becomes' => '예정으로 바뀌면 통계에서 빠짐',
			'planned.bannerTitle' => ({required Object n}) => '지난 예정 ${n}건',
			'planned.bannerBody' => '탔으면 그대로 두기, 못 탔으면 수정·삭제',
			'planned.keep' => '그대로 두기',
			'planned.tripKm' => ({required Object ridden, required Object planned}) => '${ridden} km (+예정 ${planned} km)',
			'planned.summary' => ({required num n, required Object km}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '곧 탈 구간 ${n}건 · ${km} km', ), 
			'planned.exportSkipped' => ({required Object n}) => '예정 ${n}건 제외',
			'planned.section' => '탑승',
			'planned.ridden' => '탄 기록',
			'planned.plus' => ({required Object n}) => '+예정 ${n}',
			'station.open' => '역 상세',
			'station.expand' => '역 상세 펼치기',
			'station.collapse' => '역 상세 접기',
			'station.summary' => '요약만 보기',
			'station.close' => '닫기',
			'station.missing' => '역 없음',
			'station.number' => ({required Object line, required Object number}) => '${line}, 역 번호 ${number}',
			'station.numberOnly' => ({required Object number}) => '역 번호 ${number}',
			'station.formerNumber' => ({required Object line, required Object number}) => '${line}, 옛 역 번호 ${number}',
			'station.until' => ({required Object year}) => '~${year}',
			'station.visited' => '가 봤음',
			'station.rides' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '지난 기록 ${n}건', ), 
			'station.closed' => '폐역',
			'station.before' => '개업 전',
			'station.otherLines' => '이 역의 다른 노선',
			'station.more' => ({required Object name, required Object n}) => '${name} 외 ${n}',
			'station.nextTo' => ({required Object names}) => '이웃 역 ${names}',
			'station.visits' => '방문 기록',
			'station.editDate' => '방문일 수정',
			'station.history' => '연혁',
			'station.allEvents' => ({required Object n}) => '전체 ${n}건',
			'station.opened' => '개업',
			'station.closing' => '폐역',
			'station.lineOpened' => ({required Object lines}) => '${lines} 정차 시작',
			'station.lineClosed' => ({required Object lines}) => '${lines} 정차 종료',
			'station.lastDay' => ({required Object date}) => '마지막 영업일 ${date}',
			'station.downgraded' => '여객 취급 종료 · 신호장·분기점',
			'station.moved' => '이설',
			'station.suspended' => '운휴',
			'station.resumed' => '운행 재개',
			'station.onLines' => ({required Object lines, required Object what}) => '${lines} ${what}',
			'station.renamed' => ({required Object from, required Object to}) => '역 이름 ${from} → ${to}',
			'station.renumbered' => ({required Object from, required Object to}) => '역 번호 ${from} → ${to}',
			'station.beforeMove' => '이설 전 역',
			'station.afterMove' => '이설 뒤 역',
			'station.info' => '역 정보',
			'station.pref' => '도도부현',
			'station.location' => '위치',
			'station.operators' => '운영사',
			'station.lineTypes' => '노선 종류',
			'station.lineNames' => '노선별 이름',
			'station.aliases' => '다른 이름',
			'station.formerNames' => '옛 이름',
			'station.listed' => ({required Object line, required Object name}) => '${line}: ${name}',
			'station.services' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ko'))(n, other: '운행 계통', ), 
			'station.runsAs' => ({required Object name}) => '운행 계통 ${name}',
			'station.runsSpan' => ({required Object span}) => '운행 계통 ${span}',
			_ => null,
		};
	}
}
