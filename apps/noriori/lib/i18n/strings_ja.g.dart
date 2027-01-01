///
/// Generated file. Do not edit.
///
// coverage:ignore-file
// ignore_for_file: type=lint, unused_import
// dart format off

import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import 'package:slang/generated.dart';
import 'strings.g.dart';

// Path: <root>
class TranslationsJa with BaseTranslations<AppLocale, Translations> implements Translations {
	/// You can call this constructor and build your own translation instance of this locale.
	/// Constructing via the enum [AppLocale.build] is preferred.
	TranslationsJa({Map<String, Node>? overrides, PluralResolver? cardinalResolver, PluralResolver? ordinalResolver, TranslationMetadata<AppLocale, Translations>? meta})
		: assert(overrides == null, 'Set "translation_overrides: true" in order to enable this feature.'),
		  _meta = meta ?? TranslationMetadata(
		    locale: AppLocale.ja,
		    overrides: overrides ?? {},
		    cardinalResolver: cardinalResolver,
		    ordinalResolver: ordinalResolver,
		  ) {
		_meta.setFlatMapFunction(_flatMapFunction);
	}

	/// Metadata for the translations of <ja>.
	final TranslationMetadata<AppLocale, Translations> _meta;
	@override TranslationMetadata<AppLocale, Translations> get $meta => _meta;

	/// Access flat map
	@override dynamic operator[](String key) => _meta.getTranslation(key);

	late final TranslationsJa _root = this; // ignore: unused_field

	@override 
	TranslationsJa $copyWith({TranslationMetadata<AppLocale, Translations>? meta}) => TranslationsJa(meta: meta ?? this.$meta);

	// Translations
	@override late final _Translations$app$ja app = _Translations$app$ja._(_root);
	@override late final _Translations$common$ja common = _Translations$common$ja._(_root);
	@override late final _Translations$tabs$ja tabs = _Translations$tabs$ja._(_root);
	@override late final _Translations$start$ja start = _Translations$start$ja._(_root);
	@override late final _Translations$map$ja map = _Translations$map$ja._(_root);
	@override late final _Translations$spotlight$ja spotlight = _Translations$spotlight$ja._(_root);
	@override late final _Translations$record$ja record = _Translations$record$ja._(_root);
	@override late final _Translations$stats$ja stats = _Translations$stats$ja._(_root);
	@override late final _Translations$settings$ja settings = _Translations$settings$ja._(_root);
	@override late final _Translations$search$ja search = _Translations$search$ja._(_root);
	@override late final _Translations$session$ja session = _Translations$session$ja._(_root);
	@override late final _Translations$data$ja data = _Translations$data$ja._(_root);
	@override late final _Translations$importing$ja importing = _Translations$importing$ja._(_root);
	@override late final _Translations$ticket$ja ticket = _Translations$ticket$ja._(_root);
	@override late final _Translations$sources$ja sources = _Translations$sources$ja._(_root);
	@override late final _Translations$editRide$ja editRide = _Translations$editRide$ja._(_root);
	@override late final _Translations$split$ja split = _Translations$split$ja._(_root);
	@override late final _Translations$lineDetail$ja lineDetail = _Translations$lineDetail$ja._(_root);
	@override late final _Translations$service$ja service = _Translations$service$ja._(_root);
	@override late final _Translations$train$ja train = _Translations$train$ja._(_root);
	@override late final _Translations$confirmDelete$ja confirmDelete = _Translations$confirmDelete$ja._(_root);
	@override late final _Translations$deleted$ja deleted = _Translations$deleted$ja._(_root);
	@override late final _Translations$complete$ja complete = _Translations$complete$ja._(_root);
	@override late final _Translations$collection$ja collection = _Translations$collection$ja._(_root);
	@override late final _Translations$visits$ja visits = _Translations$visits$ja._(_root);
	@override late final _Translations$remaining$ja remaining = _Translations$remaining$ja._(_root);
	@override late final _Translations$news$ja news = _Translations$news$ja._(_root);
	@override late final _Translations$transferKind$ja transferKind = _Translations$transferKind$ja._(_root);
	@override late final _Translations$journey$ja journey = _Translations$journey$ja._(_root);
	@override late final _Translations$years$ja years = _Translations$years$ja._(_root);
	@override late final _Translations$trip$ja trip = _Translations$trip$ja._(_root);
	@override late final _Translations$mapSheet$ja mapSheet = _Translations$mapSheet$ja._(_root);
	@override List<String> get countryNames => [
		'ロシア',
		'韓国',
		'北朝鮮',
		'中国',
		'台湾',
		'フィリピン',
	];
	@override List<String> get prefNames => [
		'北海道',
		'青森',
		'岩手',
		'宮城',
		'秋田',
		'山形',
		'福島',
		'茨城',
		'栃木',
		'群馬',
		'埼玉',
		'千葉',
		'東京',
		'神奈川',
		'新潟',
		'富山',
		'石川',
		'福井',
		'山梨',
		'長野',
		'岐阜',
		'静岡',
		'愛知',
		'三重',
		'滋賀',
		'京都',
		'大阪',
		'兵庫',
		'奈良',
		'和歌山',
		'鳥取',
		'島根',
		'岡山',
		'広島',
		'山口',
		'徳島',
		'香川',
		'愛媛',
		'高知',
		'福岡',
		'佐賀',
		'長崎',
		'熊本',
		'大分',
		'宮崎',
		'鹿児島',
		'沖縄',
	];
	@override late final _Translations$date$ja date = _Translations$date$ja._(_root);
	@override late final _Translations$pack$ja pack = _Translations$pack$ja._(_root);
	@override late final _Translations$planned$ja planned = _Translations$planned$ja._(_root);
	@override late final _Translations$station$ja station = _Translations$station$ja._(_root);
}

// Path: app
class _Translations$app$ja implements Translations$app$ko {
	_Translations$app$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get name => 'noriori';
	@override String get loadFailed => '読み込み失敗';
	@override String get reopen => '読み込み失敗・アプリの再起動が必要';
}

// Path: common
class _Translations$common$ja implements Translations$common$ko {
	_Translations$common$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get jr => 'JR';
	@override String get nonJr => 'JR以外';
	@override String get unnamed => '名称なし';
}

// Path: tabs
class _Translations$tabs$ja implements Translations$tabs$ko {
	_Translations$tabs$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get map => '地図';
	@override String get record => '記録';
	@override String get stats => '統計';
	@override String get settings => '設定';
}

// Path: start
class _Translations$start$ja implements Translations$start$ko {
	_Translations$start$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get loading => '準備中';
	@override String get updateTitle => 'アプリの更新が必要';
	@override String get updateBody => 'より新しいアプリで保存された記録。記録はそのまま保管中';
	@override String get retryTitle => '記録の読み込み失敗';
	@override String get retryBody => '記録は無事。しばらくしてから再試行';
	@override String get retryHint => '繰り返し失敗する場合はアプリの更新を確認';
	@override String get restoreTitle => '記録ファイルの破損';
	@override String get restoreBody => '破損ファイルは保管済。バックアップから復元可能';
	@override String get retry => '再試行';
	@override String get noSpaceTitle => '空き容量不足';
	@override String get noSpaceBody => '記録は無事。空き容量の確保後に再試行';
	@override String get restoreAction => '復元する';
	@override String get details => '詳細';
	@override String errorCode({required Object code}) => 'コード ${code}';
	@override String get rescue => '記録ファイルを書き出す';
	@override String get rescueHint => '現在の記録を1ファイルで共有・別の端末や再インストール後に復元可能';
	@override String get rescueOriginalHint => '現在の記録ファイルの原本をそのまま共有';
	@override String get rescued => '記録ファイルを書き出し済';
	@override String get rescuedOriginal => '記録ファイルの原本を書き出し済';
	@override String get rescuedRaw => 'バックアップ形式で読めず元のファイルで書き出し';
	@override String get rescueNone => '書き出す記録ファイルなし';
	@override String get rescueFailed => '記録ファイルの書き出し失敗';
}

// Path: map
class _Translations$map$ja implements Translations$map$ko {
	_Translations$map$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get soloOff => '全路線を表示';
	@override String get add => '記録';
	@override String get search => '路線・駅を検索';
	@override String get closed => '廃線';
	@override String get names => '駅名';
	@override String get wholeJapan => '全国を表示';
	@override String get mapStyle => '地図スタイル';
	@override String get mapStylePlain => 'プレーン地図';
	@override String get mapStylePlainDesc => '都道府県境のみ';
	@override String get mapStyleStandard => '標準地図';
	@override String get mapStyleStandardDesc => '道路・建物・地名';
	@override String get mapStyleTerrain => '地形地図';
	@override String get mapStyleTerrainDesc => '標準地図＋山地・森林・川';
	@override String get firstRide => '最初の乗車を記録';
	@override String get firstRideHint => '路線を選んで2駅をタップ';
	@override String left({required Object km}) => '残り ${km} km';
	@override String get continueTitle => '乗りつぶし中の路線';
	@override String get sheetHandle => '乗りつぶし中の路線一覧を開く';
	@override String get year => '年';
	@override String get yearHint => 'その年までの乗車区間のみ色表示';
	@override String get heat => '都道府県';
	@override String get legend => '凡例';
	@override String get compass => '方位磁針';
	@override String get about => '地図の出典情報';
	@override String get legendLines => '路線';
	@override String get legendStations => '駅';
	@override String get legendOther => 'その他';
	@override String get legendOff => '非表示';
	@override String get legendRiddenJr => '乗車済 · JR・国鉄';
	@override String get legendRiddenOther => '乗車済 · JR以外';
	@override String get legendUnridden => '未乗車';
	@override String get legendPassed => '通過した駅';
	@override String get legendStepped => '乗降・訪問した駅';
	@override String get legendTransfer => '乗換駅';
	@override String get legendMixed => 'JRとJR以外の乗車駅';
	@override String get legendClosedRidden => '乗車済の廃線';
	@override String get legendClosedUnridden => '未乗車の廃線';
	@override String get legendClosedUnknown => '位置不明の廃線';
	@override String get legendHeat => '都道府県の乗車率';
	@override late final _Translations$map$chip$ja chip = _Translations$map$chip$ja._(_root);
	@override String completion({required Object percent}) => '完乗率 ${percent}';
}

// Path: spotlight
class _Translations$spotlight$ja implements Translations$spotlight$ko {
	_Translations$spotlight$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get mode => '路線色の地図・乗車記録は非表示';
	@override String get close => '路線色の地図を閉じる';
	@override String get fit => '対象に合わせる';
	@override String mapFrom({required Object station}) => '地図で見る、${station}基準';
	@override String mapOf({required Object name}) => '${name}を地図で見る';
	@override String get stop => '停車';
	@override String get pass => '通過';
	@override String get anchor => '基準駅';
	@override String get outside => '経路外';
	@override String get unknown => '停車駅未確認';
	@override String get noPosition => '位置不明';
	@override String asOf({required Object year}) => '${year}年時点';
	@override String refocus({required Object name}) => '${name}に地図を合わせる';
	@override String get linesOpen => '路線一覧を開く';
	@override String get linesClose => '路線一覧を閉じる';
	@override String get legendPartial => '一部の列車・方向のみ停車';
	@override String get legendClosed => '廃線区間';
	@override String get legendAlt => '別の経路';
	@override String stops({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '停車 ${n}',
	);
	@override String passes({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '通過 ${n}',
	);
	@override String stations({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '${n}駅',
	);
	@override String lines({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '${n}路線',
	);
}

// Path: record
class _Translations$record$ja implements Translations$record$ko {
	_Translations$record$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String viaService({required Object name}) => '${name}で乗車';
	@override String get empty => '記録なし';
	@override String get emptyHint => '路線一覧や検索から最初の乗車を記録';
	@override String get add => '記録を追加';
	@override String get dateUnknown => '日付不明';
	@override late final _Translations$record$status$ja status = _Translations$record$status$ja._(_root);
	@override String get deleted => '記録を削除済';
	@override String deletedCount({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '記録${n}件を削除済',
	);
	@override String get undo => '元に戻す';
	@override String get delete => '削除';
	@override String km({required Object km}) => '${km} km';
	@override late final _Translations$record$view$ja view = _Translations$record$view$ja._(_root);
	@override late final _Translations$record$era$ja era = _Translations$record$era$ja._(_root);
	@override late final _Translations$record$category$ja category = _Translations$record$category$ja._(_root);
	@override String get title => '記録';
	@override String get currentLabel => '現行路線網';
	@override String get closedLabel => '廃止区間';
	@override String of({required Object km}) => '${km} km 中';
	@override String lineCount({required Object num, required Object den}) => '${num} / ${den}路線';
	@override String completeCount({required Object num}) => '完乗 ${num}';
	@override late final _Translations$record$filter$ja filter = _Translations$record$filter$ja._(_root);
	@override String lineSub({required Object era, required Object num, required Object den, required Object percent}) => '${era} · ${num} / ${den} km · ${percent}';
	@override String get filterEmpty => '該当路線なし';
	@override String picked({required Object count}) => '${count}件選択';
	@override String get pickAll => 'すべて';
	@override String deleteRide({required Object from, required Object to}) => '削除: ${from}→${to}';
	@override String boarded({required Object name}) => '${name} 乗車';
	@override String gotOff({required Object name}) => '${name} 下車';
	@override String passedAt({required Object name}) => '${name} 通過';
	@override String get sourceNoritsubushi => '乗りつぶし';
	@override String get sourceImported => 'インポート';
	@override String transfers({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '乗換${n}回',
	);
	@override String get roleAlighted => '乗降';
	@override String get rolePassed => '通過';
	@override String connectedRides({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '乗り継ぎ記録 ${n}件',
	);
	@override String get search => '乗車記録を検索';
	@override String get searchHint => '路線名・駅名';
	@override String get searchClose => '検索を閉じる';
	@override String get filterButton => '絞り込み';
	@override String get filterActive => '絞り込み中';
	@override String get sortButton => '並べ替え';
	@override String get sortActive => '並べ替え変更中';
	@override String get filterTitle => '絞り込み';
	@override String get matchScope => '検索の対象';
	@override String get matchFrom => '乗車駅';
	@override String get matchTo => '降車駅';
	@override String get matchVia => '区間内の駅';
	@override String get lines => '路線';
	@override String get source => '出典';
	@override String get sourceManual => '手入力';
	@override String get sortTitle => '並べ替え';
	@override String get sortOrder => '順序';
	@override String get descending => '降順';
	@override String get ascending => '昇順';
	@override String get sortBy => '並べ替えの基準';
	@override String get byRideDate => '乗車日';
	@override String get byDistance => '距離(km)';
	@override String get byAdded => '追加日';
	@override String get byUpdated => '更新日';
	@override String get reset => 'リセット';
	@override String get cancel => 'キャンセル';
	@override String get apply => 'OK';
	@override String get noMatch => '条件に合う記録なし';
	@override String get resetFilter => '絞り込みをリセット';
	@override String lineRides({required Object n}) => 'この路線の記録 · ${n}件';
	@override String get showRides => '記録を見る';
	@override String visitEdit({required Object name}) => '訪問日を変更: ${name}';
	@override String visitDelete({required Object name}) => '削除: ${name}';
	@override String journeyVia({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '${n}路線経由',
	);
	@override String journeyMatched({required Object k, required Object n}) => '${k}/${n}区間';
	@override String get journeyCheck => '要確認';
	@override String journeyEdit({required Object from, required Object to}) => '乗り継ぎ記録を編集: ${from}→${to}';
	@override String journeyDelete({required Object from, required Object to}) => '乗り継ぎ記録を削除: ${from}→${to}';
	@override String journeyDeleted({required Object n}) => '乗り継ぎ記録${n}件を削除';
	@override String get journeyGapDeleted => '中間の記録を削除・乗り継ぎが途切れた';
	@override String journeyPart({required Object n, required Object i}) => '${n}件中${i}件目';
	@override String get journeyDateSome => '一部不明';
	@override String get searchHit => '検索結果';
	@override String get expand => '展開';
	@override String get collapse => '折りたたむ';
}

// Path: stats
class _Translations$stats$ja implements Translations$stats$ko {
	_Translations$stats$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String decade({required Object year}) => '${year}年代';
	@override String totalRidden({required Object km}) => '累計乗車距離 ${km} km';
	@override String get empty => '記録を追加すると完乗率を表示';
	@override String get current => '現行';
	@override String get allTime => '廃線含む';
	@override String ridden({required Object num, required Object den}) => '${num} / ${den} km';
	@override String get operators => '事業者';
	@override String get lines => '路線';
	@override String get title => '統計';
	@override String get year => '年';
	@override String get yearPick => '年を選択';
	@override String yearLabel({required Object year}) => '${year}年';
	@override String rodeOf({required Object num, required Object den}) => '${num} / ${den} km';
	@override String month({required Object km}) => '今月 +${km} km';
	@override late final _Translations$stats$kpi$ja kpi = _Translations$stats$kpi$ja._(_root);
	@override String get nearly => 'もうすぐ完乗';
	@override String left({required Object km}) => '残り ${km} km';
	@override String get prefs => '都道府県';
	@override String get prefHint => '乗車率';
	@override String prefLabel({required Object name, required Object percent}) => '${name} ${percent}';
	@override String visited({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '乗降・訪問した駅 ${n}駅',
	);
	@override String undecided({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '判定不可 ${n}区間',
	);
	@override String review({required num n, required Object km}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '要確認 ${n}件 · ${km} km',
	);
	@override String badges({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: 'バッジ${n}個',
	);
	@override String visitedClosed({required Object n}) => '廃駅${n}駅';
	@override String spokenRidden({required Object den, required Object num}) => '全${den} km中${num} km';
	@override String spokenTotal({required Object den}) => '全${den} km';
}

// Path: settings
class _Translations$settings$ja implements Translations$settings$ko {
	_Translations$settings$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get language => '言語';
	@override String get version => 'アプリのバージョン';
	@override String get dataEdition => 'データのバージョン';
	@override String packSummary({required Object stations, required Object lines}) => '${stations}駅 · ${lines}路線';
	@override String get data => 'バックアップと復元';
	@override String get licenses => 'オープンソースライセンス';
	@override String get sources => 'データの出典';
	@override String get showClosed => '廃駅・廃線を表示';
	@override String get showArchive => '記録対象外の駅・路線も表示';
	@override String get showBranches => '分岐する路線を表示';
	@override String get theme => 'テーマ';
	@override String get themeLight => 'ライト';
	@override String get themeDark => 'ダーク';
	@override String get themeSystem => 'システム設定';
	@override String get carryover => '事業者変更時に記録を引き継ぐ';
	@override String get carryoverHint => 'オフにするとJRから移管された区間は新路線として集計';
	@override String get showClosedHint => '地図・記録で共通';
}

// Path: search
class _Translations$search$ja implements Translations$search$ko {
	_Translations$search$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get showOnMap => '地図で見る';
	@override String get hint => '路線・駅・列車名';
	@override String get prompt => '路線・駅・列車を検索';
	@override String get none => '検索結果なし';
	@override String get archive => '閲覧のみ';
	@override String formerly({required Object name}) => '旧 ${name}';
	@override String get recent => '最近の検索';
	@override String get clearRecent => '履歴を消去';
	@override String get clearRecentConfirm => 'すべて削除';
	@override String get recentCleared => '履歴を消去済み';
	@override String get removeRecent => '履歴から削除';
	@override String get recentRemoved => '履歴から削除済み';
	@override String get stationIdleNow => '現在停車なし';
	@override String get notRecordable => '記録不可';
}

// Path: session
class _Translations$session$ja implements Translations$session$ko {
	_Translations$session$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String laps({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '${n}周',
	);
	@override String get lapLess => '1周減らす';
	@override String get lapMore => '1周増やす';
	@override String foldStops({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '${n}駅',
	);
	@override String away({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '+${n}駅',
	);
	@override String get dateTitle => '乗車日';
	@override String get visitDateTitle => '訪問日';
	@override String get dateHint => '2015, 2015-03, 2015-03-14, 198X';
	@override String get dateUnknown => '日付不明';
	@override String get dateUnknownHint => '日付不明・駅は全期間、直通・乗換は最後の状態';
	@override String get datePick => 'カレンダーから選ぶ';
	@override String get dateToday => '今日';
	@override String get dateBad => '日付の形式エラー・例：2015、2015-03、2015-03-14';
	@override String dateTooEarly({required Object year}) => '${year}年以降の日付のみ';
	@override String get apply => '適用';
	@override String get cancel => 'キャンセル';
	@override String get main => '本線';
	@override String get pickFrom => '乗車駅を選択';
	@override String get tempTag => '臨時';
	@override String get tempNotice => '定期旅客列車なし（臨時列車の運行日のみ記録可）';
	@override String get tempPickDay => '臨時列車の運行日を選択';
	@override String get tempNoRun => 'この日は臨時列車なし・上の運行日を選択';
	@override String get pickTo => '降車駅を選択';
	@override String get save => '記録する';
	@override String summary({required Object from, required Object to, required Object km}) => '${from} → ${to} · ${km} km';
	@override String get noPath => '経路なし';
	@override late final _Translations$session$state$ja state = _Translations$session$state$ja._(_root);
	@override String savedAs({required Object line}) => '当時は${line}';
	@override String movedTo({required Object year, required Object name}) => '${year}年 ${name}へ移転';
	@override String handSince({required Object date, required Object line}) => '${date}から${line}';
	@override String get handOpen => '路線を見る ›';
	@override String get handNote => '移管先の路線で記録';
	@override String noticeSeasonSub({required Object from, required Object to}) => '例年${from}月～${to}月運行・この日は運休';
	@override String noticeSeasonAnySub({required Object from, required Object to}) => '例年${from}月～${to}月運行';
	@override String get chooseDirection => '方向を選択';
	@override String directionKm({required Object km}) => '${km} km';
	@override String get chooseRelocation => '線路の時期を選択';
	@override String relocationOption({required Object date, required Object km}) => '${date}時点 · ${km} km';
	@override String get dontKnow => 'わからない';
	@override String get today => '今日';
	@override String get findStop => '駅を検索';
	@override String meta({required Object operator, required Object km}) => '${operator} · ${km}';
	@override String fresh({required Object km}) => '新規乗車 ${km} km';
	@override String get noFresh => '乗車済の区間';
	@override String change({required Object before, required Object after}) => '${before} → ${after}';
	@override String get nonePickable => 'この日は選択可能な駅なし・乗車日の変更が必要';
	@override String get maybeHint => 'この日の営業は未確認';
	@override String get saveFailed => '保存失敗・記録の変更なし';
	@override String spokenKm({required Object km}) => '${km}キロメートル';
	@override String spokenTransfer({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '乗換 ${n}路線',
	);
	@override String get spokenFrom => '乗車駅に選択';
	@override String get spokenTo => '降車駅に選択';
	@override String get showClosed => '廃駅・廃線を表示';
	@override String get showArchive => '記録対象外の駅・路線も表示';
	@override String get clear => '解除';
	@override String get lap => '1周';
	@override String stops({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '${n}駅',
	);
	@override String closedSection({required Object year}) => '~${year} 廃止';
	@override String closedOffMap({required Object note}) => '${note}・地図になし';
	@override String closedPartOffMap({required Object note, required Object parts}) => '${note}・${parts} 地図になし';
	@override String stretch({required Object from, required Object to}) => '${from}〜${to}';
	@override String openedSection({required Object year}) => '${year}年開業';
	@override String archiveStop({required Object name, required Object year}) => '${name}: 廃止（${year}年）・記録対象外';
	@override String archiveStopNow({required Object name, required Object year, required Object now}) => '${name}: 廃止（${year}年）・記録対象外・現${now}駅の位置';
	@override String archiveStopNoYear({required Object name}) => '${name}: 廃止・記録対象外';
	@override String archiveStopNowNoYear({required Object name, required Object now}) => '${name}: 廃止・記録対象外・現${now}駅の位置';
	@override String archiveLine({required Object name}) => '${name}: 過去の路線・記録対象外';
	@override String get from => '乗車';
	@override String get to => '降車';
	@override String get whyClosed => 'この日は営業していない駅';
	@override String get whyViewSignal => '信号場・分岐点：乗降不可';
	@override String get whyViewNoBoarding => 'この路線の列車は通過：乗降不可';
	@override String get whyViewStaff => '旅客扱いなし：乗降不可';
	@override String get onlyDown => '下りのみ';
	@override String get onlyUp => '上りのみ';
	@override String get onlyOneWay => '片方向のみ';
	@override String get spokenOnlyDown => '下り列車のみ停車';
	@override String get spokenOnlyUp => '上り列車のみ停車';
	@override String get spokenOnlyOneWay => '片方向の列車のみ停車';
	@override String stopDownTitle({required Object name}) => '${name}：下りのみ停車';
	@override String stopUpTitle({required Object name}) => '${name}：上りのみ停車';
	@override String stopOneWayTitle({required Object name}) => '${name}：片方向のみ停車';
	@override String towardOnly({required Object name}) => '${name}方面のみ乗車可能';
	@override String get sectionTitle => '一方通行の区間';
	@override String get sectionDetail => 'この方向の列車なし';
	@override String get aroundTitle => '一方通行の循環区間';
	@override String aroundDetail({required Object km}) => '循環距離${km} kmで集計';
	@override String get reverse => '方向を反転';
	@override String get onlyAlight => '降車専用';
	@override String get alightTitle => '降車専用駅';
	@override String get alightDetail => '降車駅としてのみ選択可能';
	@override String get whySuspended => 'この日は運休中の区間';
	@override String bound({required Object names}) => '${names}⁠方⁠面';
	@override String spokenClosed({required Object year}) => '${year}年廃止';
	@override String spokenSuspendedSince({required Object year}) => '${year}年から運休';
	@override String get pastKari => '仮';
	@override String get pastRinji => '臨';
	@override String get spokenPastKari => 'かつての仮乗降場';
	@override String get spokenPastRinji => 'かつての臨時駅';
	@override String spokenBranch({required Object line, required Object next}) => '${line}、${next}方面の分岐';
	@override String reverseNow({required Object line}) => '進行方向を変えて${line}へ直通';
	@override String reverseUsed({required Object line}) => '進行方向を変えて${line}へ直通（過去）';
	@override String get spokenReverse => 'スイッチバック';
	@override String leaving({required Object name}) => '${name}から乗車';
	@override String progress({required Object num, required Object den, required Object percent}) => '${num} / ${den} km (${percent})';
	@override String get leaveTitle => '選択中の駅を解除';
	@override String get leaveBody => '別の路線へ移動すると選択中の駅を解除';
	@override String get leave => '移動する';
	@override String get unridableTitle => 'この日は乗車不可の区間';
	@override String get unridableSave => '廃止・開業前・運休または通過・記録なし';
	@override String get unridableDate => '廃止・開業前・運休または通過・乗車日の変更なし';
	@override String get unridableOk => 'OK';
	@override String get repick => '別の駅をタップして選び直し';
	@override String get closedUnknown => '廃止区間';
	@override String get suspendedSection => '運休中';
	@override String get seasonSection => '季節運行';
	@override String relocationOld({required Object km}) => '旧線 · ${km} km';
	@override String relocationNew({required Object km}) => '新線 · ${km} km';
	@override String get spokenOpen => '営業中';
	@override String get spokenPassing => '旅客扱いなし';
	@override String get spokenRidden => '乗車済み';
	@override String get laneTerminus => '終点';
	@override String spokenLaneNext({required Object line, required Object next}) => '${line}、${next}へ続く';
	@override String spokenSince({required Object year}) => '${year}年から営業';
	@override String get spokenNotOpen => '開業前';
	@override String spokenBranchNoEnd({required Object line}) => '${line}、分岐';
	@override String get swapEndpoints => '乗車・降車を入れ替え';
	@override String get lastTrainDay => '終電基準で前日';
}

// Path: data
class _Translations$data$ja implements Translations$data$ko {
	_Translations$data$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get osBackupLarge => '記録ファイル20MB超・Androidのクラウドバックアップ対象外の可能性・バックアップフォルダの選択が必要';
	@override String get title => 'バックアップと復元';
	@override String get folder => 'バックアップフォルダ';
	@override String get folderHint => 'アプリ削除後も残る場所を選択';
	@override String get folderNone => '未選択';
	@override String get insideApp => 'アプリ削除時に消える場所・別のフォルダを選択';
	@override String get lastBackup => '最終バックアップ';
	@override String get never => 'なし';
	@override String get lastFailed => '前回のバックアップ失敗';
	@override String get backupNow => '今すぐバックアップ';
	@override String get backupDone => 'バックアップ完了';
	@override String get backupCurrent => '新しくバックアップする内容なし';
	@override String get restore => '復元';
	@override String get restoreHint => 'バックアップファイルを現在の記録に統合。同じ記録は後に編集した方を保持';
	@override String get noFiles => 'バックアップファイルなし';
	@override String fileRows({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '記録 ${n}件',
	);
	@override String get fileTooNew => 'アプリの更新が必要';
	@override String get fileUnreadable => '読み込めないファイル';
	@override String get refused => '復元できないファイル';
	@override String get exportQuarantined => '破損したファイルを書き出す';
	@override String get exportHint => 'バックアップフォルダにコピーを保存';
	@override String exported({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '${n}個のファイルを書き出し済',
	);
	@override String get finish => '復元を完了して始める';
	@override late final _Translations$data$notice$ja notice = _Translations$data$notice$ja._(_root);
	@override String get exportCompat => 'CSV書き出し (乗りつぶしオンライン互換)';
	@override String get exportCompatHint => '乗りつぶしオンラインと同じ形式';
	@override String get exportFull => 'CSV書き出し (完全版)';
	@override String get exportFullHint => '経路・日付を含む';
	@override String exportedUtf8({required Object name}) => 'シフトJISにない文字のためUTF-8で保存: ${name}';
	@override String get exportFailed => '書き出し失敗';
	@override String get exportBackup => 'バックアップを書き出す';
	@override String get exportBackupHint => '全記録を1つのファイルに書き出し';
	@override String get exportBackupContains => '共有前に確認: バックアップにはメモ・削除した記録・取り込んだCSVの原文とファイル名・端末識別子を含む';
	@override String get restoreFile => 'ファイルから復元';
	@override String get restoreFileHint => '書き出したバックアップを選択';
	@override late final _Translations$data$preview$ja preview = _Translations$data$preview$ja._(_root);
	@override String get unsaved => '統合前の記録を保存できず・記録は変更なし';
	@override String get reverted => '元に戻し済';
	@override String get snapshots => '統合前の記録';
	@override String snapshotsHint({required Object days}) => '${days}日間保管';
	@override String get snapshotRevert => 'この時点に戻す';
	@override String get delete => '削除';
	@override String get deleteTitle => '完全に削除';
	@override String deleteBody({required Object name}) => '${name}・復元不可';
	@override String get salvage => 'このファイルから記録を復旧';
	@override String get salvageHint => '読み込める記録だけを現在の記録に統合';
	@override String salvaged({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '復旧した記録 ${n}件',
	);
	@override String get salvageUnreadable => '一部の記録は読み込み不可';
	@override String get salvageNone => '復旧できる記録なし';
	@override String get closedCopies => '保管中の破損ファイル';
	@override String closedCopiesHint({required Object days}) => '閉じてから${days}日間保管';
	@override String get salvageShort => '復旧';
	@override String get exportShort => '書き出し';
	@override String get exportShareHint => '他の人に送るときは「CSV書き出し (完全版)」がおすすめ';
	@override String get restoreFailed => '復元失敗・記録の変更なし';
	@override String get deleteFailed => '削除失敗';
}

// Path: importing
class _Translations$importing$ja implements Translations$importing$ko {
	_Translations$importing$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get title => '乗りつぶしオンラインから取り込む';
	@override String get entryHint => 'ダウンロードしたCSVを現在の記録に追加';
	@override String get hint => '乗りつぶしオンライン「登録した記録を編集する」画面下部のCSVを選択。コメント付きも可';
	@override String get choose => 'ファイルを選ぶ';
	@override String refused({required Object name}) => '乗りつぶしオンラインのCSVではないファイル: ${name}・別のファイルを選択';
	@override String get failed => '取り込み失敗・記録の変更なし';
	@override String get undone => '元に戻し済・削除した記録は再取り込み時に選択可能';
	@override String get file => 'ファイル';
	@override String get fresh => '新しい記録';
	@override String rows({required Object count}) => '${count}件';
	@override String get distance => '記録距離の合計';
	@override String broken({required num n, required Object count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '読み込めなかった行 ${count}件',
	);
	@override String get brokenHint => '形式エラーのため対象外';
	@override String kmDiffers({required num n, required Object count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '距離が異なる行 ${count}件',
	);
	@override String get kmDiffersHint => 'ファイルとアプリの距離の差';
	@override String kmDiffersRow({required Object raw, required Object km}) => '${raw} → アプリ ${km}km';
	@override String get nothing => '新しく取り込む記録なし';
	@override String confirm({required num n, required Object count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '${count}件を取り込む',
	);
	@override String done({required num n, required Object count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '${count}件を取り込み済',
	);
	@override String undated({required num n, required Object count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '日付不明で取り込んだ行 ${count}件',
	);
	@override String get close => '閉じる';
	@override String get undo => '元に戻す';
	@override String fullHint({required Object count}) => 'noriori完全版・記録${count}件のうち未登録分のみ追加';
	@override String get alighted => '両端の駅を乗降扱いに';
	@override String get alightedHint => 'オフなら両端は通過として記録';
	@override String get groupFresh => '新しい記録';
	@override String get groupFreshHint => 'そのまま追加';
	@override String get groupDuplicate => '重複の候補';
	@override String get groupDuplicateHint => '同じ路線・区間・日付の記録あり・既定で除外';
	@override String get groupMissed => '一致しなかった行';
	@override String get groupMissedHint => 'タップで路線・駅を選択・そのままなら完乗率の対象外';
	@override String get groupDeleted => '削除した記録';
	@override String get groupDeletedHint => '選ぶと削除を解除・既定で除外';
	@override String get groupExisting => 'すでにある記録';
	@override String get groupExistingHint => '取り込み済の行・スキップ';
	@override String duplicateOf({required Object what}) => '既存: ${what}';
	@override String get manualBadge => '手動で選択';
	@override String get manualClear => '選択を解除';
	@override String get manualPick => '手動で選ぶ';
	@override String get manualTitle => '路線・駅を選択';
	@override String get manualOriginal => 'ファイルの原文';
	@override String get missLine => '路線なし';
	@override String get missStation => '駅なし';
	@override String get missPath => '経路なし';
	@override String get stepLine => '路線';
	@override String get stepFrom => '乗車駅';
	@override String get stepTo => '降車駅';
	@override String get candidates => '候補';
	@override String get searchHint => '路線名で検索';
	@override String get noLines => '該当する路線なし';
	@override String get allEras => '全期間の駅を表示';
	@override String get allErasHint => '日付の誤りや現存しない駅の場合';
	@override String get manualConfirm => 'この区間で';
	@override String get manualNoPath => 'この路線ではつながらない区間';
	@override String get manualNone => '区間が未選択';
	@override String alightDone({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '記録${n}件を乗降扱いに変更済',
	);
	@override String get filesAlight => '両端を乗降に';
	@override String get filesAlightNone => '変更する記録なし';
	@override String get manualMissing => '取り込む行なし';
}

// Path: ticket
class _Translations$ticket$ja implements Translations$ticket$ko {
	_Translations$ticket$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get completeStamp => '完乗';
	@override String get rideStamp => '乗車';
	@override String get plannedStamp => '予定';
	@override String get undo => '元に戻す';
	@override String get noDate => '日付不明';
	@override String get allTime => '歴代';
	@override String get close => '閉じる';
}

// Path: sources
class _Translations$sources$ja implements Translations$sources$ko {
	_Translations$sources$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get title => 'データの出典';
	@override String get intro => '名称・距離・日付などの事実情報を複数の出典から収集。norioriのデータはCC BY-SA 4.0。線路形状は下記の原資料の条件に従い、OSM線路ファイルのみODbL 1.0';
	@override late final _Translations$sources$n02$ja n02 = _Translations$sources$n02$ja._(_root);
	@override late final _Translations$sources$n05$ja n05 = _Translations$sources$n05$ja._(_root);
	@override late final _Translations$sources$n03$ja n03 = _Translations$sources$n03$ja._(_root);
	@override late final _Translations$sources$naturalEarth$ja naturalEarth = _Translations$sources$naturalEarth$ja._(_root);
	@override late final _Translations$sources$gsi$ja gsi = _Translations$sources$gsi$ja._(_root);
	@override late final _Translations$sources$stationDatabase$ja stationDatabase = _Translations$sources$stationDatabase$ja._(_root);
	@override late final _Translations$sources$wikipedia$ja wikipedia = _Translations$sources$wikipedia$ja._(_root);
	@override late final _Translations$sources$wikidata$ja wikidata = _Translations$sources$wikidata$ja._(_root);
	@override late final _Translations$sources$namuwiki$ja namuwiki = _Translations$sources$namuwiki$ja._(_root);
	@override late final _Translations$sources$noritsubushi$ja noritsubushi = _Translations$sources$noritsubushi$ja._(_root);
	@override late final _Translations$sources$others$ja others = _Translations$sources$others$ja._(_root);
	@override late final _Translations$sources$terrainTiles$ja terrainTiles = _Translations$sources$terrainTiles$ja._(_root);
	@override late final _Translations$sources$openFreeMap$ja openFreeMap = _Translations$sources$openFreeMap$ja._(_root);
	@override late final _Translations$sources$openStreetMap$ja openStreetMap = _Translations$sources$openStreetMap$ja._(_root);
	@override late final _Translations$sources$noto$ja noto = _Translations$sources$noto$ja._(_root);
}

// Path: editRide
class _Translations$editRide$ja implements Translations$editRide$ko {
	_Translations$editRide$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get saved => '修正済';
	@override String get transfers => '乗り換えた駅';
	@override String get transfersHint => '通過駅のうち乗り換えた駅を選択';
	@override String get title => '記録の編集';
	@override String get missing => '記録なし';
	@override String get date => '乗車日';
	@override String get times => '時刻';
	@override String get train => '列車名';
	@override String get car => '編成';
	@override String get note => 'メモ';
	@override String get fromAlighted => '始点の駅で実際に乗車した';
	@override String get toAlighted => '終点の駅で実際に降車した';
	@override String get endClosed => 'この日は乗降不可';
	@override String get save => '保存';
	@override String get delete => '削除';
	@override String get unridable => '廃止・開業前・運休または通過・記録の変更なし';
	@override String get failed => '保存失敗・記録の変更なし';
	@override String get route => '区間';
	@override String get routeEdit => '区間変更';
	@override String get changed => '変更あり';
	@override String get reset => '元に戻す';
	@override String get apply => '適用';
	@override String get changeLine => '路線変更';
	@override String get reselectTo => '降車駅を再選択';
	@override String get needsCheck => '要確認';
	@override String get multiLineLocked => '複数路線の記録・区間変更不可';
	@override String get serviceLocked => '運転系統の記録・区間変更不可';
	@override String get unridableHere => 'この日は乗車不可の区間';
	@override String get discardTitle => '未保存の変更';
	@override String get discardBody => '移動すると変更を破棄';
	@override String get discard => '破棄';
	@override String get keepEditing => '編集を続ける';
	@override String get split => '記録を分割';
	@override String get saveBeforeSplit => '保存後に可能';
	@override String get serviceRepick => '運転系統から選び直し';
	@override String journeyHeader({required Object i, required Object n}) => '乗り継ぎ記録 ${i}/${n}';
	@override String get journeyOpen => 'まとめて編集';
	@override String get journeyLocked => '乗り継ぎ記録の区間・まとめて編集で変更';
	@override String get journeyInnerEnd => '内側の端はまとめて編集で変更';
	@override String get journeyDate => '乗り継ぎ記録全体の日付';
}

// Path: split
class _Translations$split$ja implements Translations$split$ko {
	_Translations$split$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get title => '記録を分割';
	@override String pieces({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '記録${n}件',
	);
	@override String alightedAdded({required Object n}) => '降車駅 +${n}';
	@override String get copied => 'メモ・列車などの項目は全ての記録に複製';
	@override String get lineBoundaries => '路線の境界';
	@override String get transfers => '乗換駅';
	@override String hiddenSkipped({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '分岐点${n}か所を除外',
	);
	@override String get alightAtCuts => '分割駅で降車';
	@override String apply({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '${n}件に分割',
	);
	@override String get applyNone => '分割';
	@override String done({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '記録を${n}件に分割',
	);
	@override String occurrence({required Object n}) => '${n}回目';
	@override String get cutHere => 'ここで分割';
	@override String get cutOn => '分割';
	@override String get pickHint => '分割する駅を選択';
	@override String get whyNoStop => 'この方向の列車が停車しない駅';
	@override String get whyChangesPath => '分割すると経路が変わる';
	@override String get failed => '分割不可';
}

// Path: lineDetail
class _Translations$lineDetail$ja implements Translations$lineDetail$ko {
	_Translations$lineDetail$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get soloMap => '地図でこの路線だけ表示';
	@override String get current => '現行';
	@override String get allTime => '廃止区間含む';
	@override String km({required Object num, required Object den}) => '${num} / ${den} km';
	@override String get completeCurrent => '完乗';
	@override String get selfScore => '全体の集計対象外・この路線内のみで集計';
	@override String get selfScoreRoute => '全体の集計対象外・この区間内のみで集計';
	@override String get open => '路線詳細';
	@override String get record => 'この路線を記録する';
	@override String get clear => 'この路線の記録をすべて消す';
	@override String get hint => '区間をタップ：乗車表示の切替・長押ししてなぞる：複数区間の切替・駅の丸をタップ：訪問表示の切替・駅名をタップ：駅の詳細';
	@override String sectionRidden({required Object from, required Object to}) => '${from}〜${to}、乗車済。タップで解除';
	@override String sectionOpen({required Object from, required Object to}) => '${from}〜${to}、未乗。タップで乗車済';
	@override String stopNode({required Object name}) => '${name}の訪問を切り替える';
	@override String turnedOff({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '記録${n}件を修正',
	);
	@override String get turnedOn => '乗車済に変更';
	@override String get restored => '記録を復元済';
	@override String get blockedHidden => '駅以外の地点で分割になるため解除不可・記録から編集';
	@override String get blockedPath => '残る記録の経路・日付が変わるため解除不可・記録から編集';
	@override String get blockedNoStop => 'この方向の通過駅で分割になるため解除不可・記録から編集';
	@override String get blockedOn => 'ここでは変更不可・駅の選択画面から記録';
	@override String get visitAdded => '訪問済に変更';
	@override String get visitRemoved => '訪問を削除済';
	@override String get visitByRide => '乗降記録による表示・記録から編集';
	@override String get undo => '元に戻す';
	@override String joinsTo({required Object name}) => '${name} →';
	@override String get visitDated => '訪問日を変更済';
	@override String get missing => '路線なし';
}

// Path: service
class _Translations$service$ja implements Translations$service$ko {
	_Translations$service$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get kind => '運転系統';
	@override String get none => 'この日は運行していない運転系統';
	@override String get failed => '記録できない区間・日付の確認が必要';
}

// Path: train
class _Translations$train$ja implements Translations$train$ko {
	_Translations$train$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get kind => '列車';
	@override late final _Translations$train$kinds$ja kinds = _Translations$train$kinds$ja._(_root);
	@override String get stopsUnknown => '停車駅は未確認・経路の全駅を表示';
	@override String get partial => '一部停車';
	@override String get boardOnly => '乗車専用';
	@override String get alightOnly => '降車専用';
	@override String get cannotAlight => '乗車専用・到着駅に選択不可';
	@override String get cannotBoard => '降車専用・出発駅に選択不可';
	@override String get noWay => 'この方向の停車なし';
	@override String get fullRoute => '全区間';
	@override String get chooseRoute => '経路を選択';
	@override String via({required Object name}) => '${name}経由';
	@override String get elsewhere => 'ほかの駅で乗り降り・複数路線をまとめて記録';
	@override String missedLine({required Object line, required Object km}) => '${line} ${km} km';
	@override String missed({required Object lines}) => '${lines} 未乗車';
	@override String get oneLine => '1路線';
	@override String through({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '${n}路線 · 同じ列車で直通',
	);
	@override String get maybeRunning => 'その日の運転は未確認';
	@override String get beforeConfirmed => '確認できた期間より前';
	@override String get none => 'その日は乗れない区間';
	@override String get atStation => 'この駅に停まる列車';
	@override String all({required Object n}) => '全${n}件';
	@override String onLine({required Object n}) => 'この路線を走る列車 · ${n}';
	@override String get onLineTitle => 'この路線を走る列車';
	@override String get pickTitle => 'この区間の列車';
	@override String get unset => '指定なし';
	@override String samePath({required Object km}) => '今の経路と同じ · ${km} km';
	@override String otherPath({required Object km, required Object diff}) => '別の経路 · ${km} km (${diff})';
	@override String get release => '列車の指定を解除';
	@override String get addFailed => '列車の経路の追加に失敗';
	@override String released({required Object name}) => '${name}の経路と不一致・列車表示を解除';
	@override String get beforeStart => '運転開始前・保存不可';
	@override String get betweenEditions => '運転のない期間・保存不可';
	@override String get afterEnd => '運転終了・保存不可';
	@override String stopGone({required Object name}) => '${name}の停車なし・区間を選び直し';
	@override String get pickAgain => 'その日は行けない区間・選び直し';
	@override String wayChanged({required Object via}) => '経路の変更・${via}';
	@override String get wayGone => '選んだ経由なし・選び直し';
	@override String get routeLost => '保存した経路なし・区間を選び直し';
	@override String get holidays => '土休日運転';
	@override String get weekdays => '平日運転';
	@override String get someDays => '特定日運転';
	@override String get holidaysTag => '土休日';
	@override String get weekdaysTag => '平日';
	@override String get someDaysTag => '特定日';
	@override String labelOff({required Object name}) => '${name}の表示を解除';
}

// Path: confirmDelete
class _Translations$confirmDelete$ja implements Translations$confirmDelete$ko {
	_Translations$confirmDelete$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get ride => '記録を削除';
	@override String rides({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '記録${n}件を削除',
	);
	@override String get journey => '乗り継ぎ記録を削除';
	@override String get trip => '旅程と記録を削除';
	@override String get visit => '駅訪問を削除';
	@override String tripRides({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '記録${n}件も削除',
	);
	@override String get line => '路線の記録を削除';
	@override String lineTrimmed({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: 'うち${n}件はこの路線の区間のみ削除、残りは保持',
	);
	@override String get failed => '削除失敗・記録の変更なし';
}

// Path: deleted
class _Translations$deleted$ja implements Translations$deleted$ko {
	_Translations$deleted$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get fileOldest => '以前に取り込んだ記録';
	@override String get title => '削除した記録';
	@override String get empty => '削除した記録なし';
	@override String keep({required Object days}) => '削除後${days}日間復元可能';
	@override String get restore => '元に戻す';
	@override String get restored => '記録を復元済';
	@override String fileRides({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '記録 ${n}件',
	);
	@override String get fileDelete => 'ファイルごと削除';
	@override String fileDeleteTitle({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '記録${n}件を削除',
	);
	@override String fileDeleteBody({required Object file, required Object days}) => '${file}から取り込んだ記録をすべて削除。設定の「削除した記録」から${days}日間復元可能';
	@override String get fileDeleteConfirm => '削除';
	@override String get fileDeleteCancel => 'キャンセル';
	@override String fileDeleted({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '記録${n}件を削除済',
	);
	@override String get restoredOutside => 'まとまりの外に復元';
}

// Path: complete
class _Translations$complete$ja implements Translations$complete$ko {
	_Translations$complete$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get credit => 'norioriで記録';
	@override String get share => '共有する';
	@override String get close => '閉じる';
}

// Path: collection
class _Translations$collection$ja implements Translations$collection$ko {
	_Translations$collection$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get title => 'コレクション';
	@override String get lines => '路線';
	@override String get operators => '事業者';
	@override String get prefs => '都道府県';
	@override String get stations => '駅';
	@override String stationGoal({required Object n}) => '${n}駅';
	@override String get empty => 'なし';
	@override String get closed => '廃線';
	@override String get closedEmpty => '乗車区間に廃止区間なし';
	@override String closedYear({required Object year}) => '${year}年廃止';
	@override String get closedUnknown => '廃止年不明';
	@override String closedAfter({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '乗車の${n}年後',
	);
	@override String closedTotal({required num n, required Object km}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: 'もう乗れない区間 ${n}箇所 · ${km} km',
	);
}

// Path: visits
class _Translations$visits$ja implements Translations$visits$ko {
	_Translations$visits$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get title => '行った駅';
	@override String count({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '${n}駅',
	);
	@override String split({required Object open, required Object closed}) => '現行 ${open}駅 · 廃駅 ${closed}駅';
	@override String prefs({required Object n}) => '都道府県 ${n} / 47';
	@override String unknown({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '都道府県不明の駅 ${n}駅',
	);
	@override String get empty => '行った駅なし';
	@override String breakdown({required Object a, required Object b}) => '乗降 ${a}駅 · 訪問 ${b}駅';
}

// Path: remaining
class _Translations$remaining$ja implements Translations$remaining$ko {
	_Translations$remaining$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get title => '未乗区間';
	@override String get entry => 'おすすめを見る';
	@override String get shortest => 'もうすぐ完乗';
	@override String get near => '近く';
	@override String get operators => '事業者別';
	@override String get empty => '未乗区間なし';
	@override String get noneRidden => '乗った路線なし';
	@override String get noneStarted => '途中の路線なし';
	@override String get nearDenied => '位置情報を利用不可・設定で許可が必要';
	@override String nearNone({required Object km}) => '${km} km以内に未乗区間なし';
	@override String nearAway({required Object km}) => '${km} km';
	@override String get openSettings => '設定を開く';
	@override String get openLocation => '位置情報の設定';
	@override String get nearOff => '位置情報サービスがオフ・端末の設定でオンが必要';
	@override String get nearFailed => '現在地の取得失敗・電波が弱い';
}

// Path: news
class _Translations$news$ja implements Translations$news$ko {
	_Translations$news$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get title => '鉄道網の変更';
	@override String get history => '鉄道網の変更履歴';
	@override String keep({required Object days}) => '直近${days}日を保管';
	@override String get ok => 'OK';
	@override String lineOpened({required Object line, required Object km}) => '${line} ${km} km 開業';
	@override String lineClosed({required Object line, required Object km}) => '${line} ${km} km 廃止';
	@override String stationOpened({required Object station, required Object line}) => '${station}駅 開業（${line}）';
	@override String stationClosed({required Object station, required Object line}) => '${station}駅 廃止（${line}）';
	@override String more({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: 'ほか${n}件',
	);
	@override String lineReopened({required Object line, required Object km}) => '${line} ${km} km 開業・完乗解除';
	@override String rideDistance({required Object line, required Object before, required Object after}) => '${line}の記録の距離：${before} km → ${after} km';
	@override String rideReview({required Object line}) => '${line}の記録の確認が必要';
	@override String get recordChanges => '記録の変更';
	@override String get networkChanges => '路線網の変更';
	@override String latest({required Object n}) => '最新${n}件';
}

// Path: transferKind
class _Translations$transferKind$ja implements Translations$transferKind$ko {
	_Translations$transferKind$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get direct => '乗り換え';
	@override String get indirect => '駅間乗換';
	@override String get walk => '徒歩連絡';
}

// Path: journey
class _Translations$journey$ja implements Translations$journey$ko {
	_Translations$journey$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get title => '複数路線をまとめて記録';
	@override String get hint => '2駅を選ぶと経路を探して旅程として記録';
	@override String get from => '出発';
	@override String get to => '到着';
	@override String get swapEnds => '出発・到着を入れ替え';
	@override String get choose => '選ぶ';
	@override String get none => 'つながる経路なし';
	@override String get stationHint => '駅名';
	@override String saved({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '記録${n}件を保存',
	);
	@override String get roundTrip => '往復';
	@override String roundTripKm({required Object km}) => '往復 ${km} km';
	@override String get wayBackOneWay => '同じ経路の復路なし・一方通行の区間';
	@override String wayBackStop({required Object name}) => '同じ経路の復路なし・${name}は片方向のみ停車';
	@override String get wayBackOther => '同じ経路の復路なし';
	@override String savedRoundTrip({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '往復の記録${n}件を保存',
	);
	@override String get boundaryAlight => '降りて乗り換えた';
	@override String get boundaryThrough => '直通あり';
	@override String get boundaryPassed => '通過';
	@override String get boundaryLoading => '確認中';
	@override String seamThrough({required Object date}) => '${date} 移管・以降直通';
	@override String get seamThroughUndated => '移管・以降直通';
	@override String seam({required Object date}) => '${date} 移管';
	@override String get seamUndated => '移管';
	@override String get noStopFrom => '出発駅に当日停車する路線なし';
	@override String get noStopTo => '到着駅に当日停車する路線なし';
	@override String suspendedMiss({required Object lines}) => '${lines} 当日運休';
	@override String detour({required Object lines}) => '${lines} 当日運休・迂回経路';
	@override String get stationIdleDay => '当日停車なし';
	@override String get stationIdlePeriod => '当時停車なし';
	@override String get stationIdleNow => '現在停車なし';
	@override String linesMore({required Object n}) => '他${n}';
	@override String get route => '経路';
	@override String get routesTitle => '経路候補';
	@override String get routesLoading => '他の経路を検索中';
	@override String routeOf({required Object i, required Object n}) => '${i}/${n}';
	@override String changes({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '乗換${n}回',
	);
	@override String get changesNone => '乗換なし';
	@override String throughCount({required Object n}) => '直通あり${n}';
	@override String get via => '経由';
	@override String viaN({required Object n}) => '経由${n}';
	@override String get viaAdd => '経由駅を追加';
	@override String get viaRemove => '経由駅を削除';
	@override String get viaChange => 'ここで乗り換え';
	@override String get viaSame => '出発・到着・経由と同じ駅';
	@override String get viaNone => '経由駅を通る経路なし';
	@override String get boundaryStop => '下車';
	@override String get boundaryVia => '経由';
	@override String get boundaryStayed => '同じ列車で直通';
	@override String get figure => '経路図';
	@override String get figureExpand => '開く';
	@override String get figureCollapse => '閉じる';
	@override String get done => '完了';
	@override String get comboChecking => '組み合わせ経路を確認中';
	@override String get comboTitle => '組み合わせ経路';
	@override String comboAdded({required Object n}) => '組み合わせ経路を追加・候補${n}';
	@override String comboFallback({required Object n}) => '組み合わせ経路なし・候補${n}に変更';
	@override String alsoChanged({required Object ranges}) => '${ranges}も変更';
	@override String span({required Object a, required Object b}) => '${a}～${b}';
	@override String get listSep => '、';
	@override String recordedAs({required Object line}) => '記録路線 ${line}';
	@override String get autoService => '直通系統';
	@override String get pickService => '運転系統を選択';
	@override String get changeService => '変更';
	@override String servicesCount({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '${n}系統',
	);
	@override String get serviceTitle => 'この区間の運転系統';
	@override String get serviceNote => '表示のみ・記録路線はそのまま';
	@override String serviceNone({required Object line}) => '指定なし・${line}';
	@override String servicePasses({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: 'この区間${n}駅通過',
	);
	@override String serviceAlso({required Object range}) => '${range}も含む';
	@override String get serviceMaybe => '運行時期不確定';
	@override String serviceBundled({required Object range, required Object name}) => '${range}も${name}に';
	@override String get noneHint => '経路未選択・経路をタップ';
	@override String get noRoute => '経路未選択';
	@override String otherRoutes({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '他の経路${n}件',
	);
	@override String sameAsFirst({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '1と同じ・${n}路線',
	);
	@override String get linesShow => '路線名を表示';
	@override String get linesHide => '路線名を隠す';
	@override String viaStation({required Object name}) => '${name}経由';
	@override String get viaHint => '目的の経路がなければ経由駅を追加';
	@override String get viaFull => '経由駅を変更';
	@override String stops({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '${n}駅',
	);
	@override String linesCount({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '${n}路線',
	);
	@override String candidate({required Object n}) => '候補${n}';
	@override String get stopBoard => '乗車';
	@override String get stopExit => '降車';
	@override String walkStart({required Object kind}) => '出発 ${kind}';
	@override String walkEnd({required Object kind}) => '到着 ${kind}';
	@override String get notRecorded => '記録対象外';
	@override String get editTitle => '乗り継ぎ記録を編集';
	@override String get editSave => '保存';
	@override String get storedRoute => '保存した経路';
	@override String get storedRestore => '保存した経路に戻す';
	@override String get datesDiffer => '記録ごとに日付が異なる・日付を直すと統一';
	@override String get serviceCleared => 'その日に無い運転系統・未指定に変更';
	@override String memoLoss({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: 'メモのある記録${n}件を削除・「削除した記録」に30日保管',
	);
	@override String get memoMoved => 'メモが移る記録';
	@override String get editConfirm => '保存前の確認';
	@override String get editDelete => '乗り継ぎ記録を削除';
	@override String get editSaved => '乗り継ぎ記録を更新';
	@override String get editStale => '途中で変わった記録・開き直して編集';
	@override String get overlapHint => '要確認・経路を選ぶと整理';
	@override String dateLines({required Object from, required Object to}) => '路線変更：${from} → ${to}';
	@override String dateLinesNow({required Object lines}) => '路線変更：${lines}';
	@override String dateTransferLost({required Object stations}) => '乗り換え解除：${stations}';
	@override String dateTransferForced({required Object stations}) => '乗り換えが必要：${stations}';
	@override String get splitMerged => '分割した記録は路線ごとに1件にまとまる';
	@override String get gapNote => '途切れた区間・経路を選ぶとつながる';
	@override String get pairNote => '乗降が記録ごとに異なる・保存すると統一';
}

// Path: years
class _Translations$years$ja implements Translations$years$ko {
	_Translations$years$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get title => '年別';
	@override String get activity => 'アクティビティ';
	@override String get distance => '距離';
	@override String get count => '記録数';
	@override String get fresh => '新規区間';
	@override String get busiest => '一番乗った年';
	@override String get undated => '日付不明';
	@override String get undatedHint => 'グラフ・カレンダーの対象外';
	@override String get empty => '日付のある記録なし';
	@override String get activityHint => '色が濃いほど乗車の多い日';
	@override String get noRides => '記録なし';
	@override String rides({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '${n}件',
	);
	@override List<String> get monthHead => [
		'1月',
		'2月',
		'3月',
		'4月',
		'5月',
		'6月',
		'7月',
		'8月',
		'9月',
		'10月',
		'11月',
		'12月',
	];
	@override List<String> get weekHead => [
		'月',
		'水',
		'金',
	];
}

// Path: trip
class _Translations$trip$ja implements Translations$trip$ko {
	_Translations$trip$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get make => '旅程にまとめる';
	@override String get nameTitle => '旅程の名前';
	@override String get nameHint => '関西旅行';
	@override String get save => '保存';
	@override String get rename => '名前を変更';
	@override String get dissolve => '旅程を解除';
	@override String get dissolveHint => 'まとまりのみ解除・記録は維持';
	@override String get dissolved => '旅程を解除済';
	@override String get made => '旅程に統合済';
	@override String get empty => '旅程なし';
	@override String get emptyHint => '乗車記録を長押しして旅程に統合';
	@override String rides({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '${n}件',
	);
	@override String get delete => '旅程と記録を削除';
	@override String get deleted => '旅程と記録を削除済';
	@override String get missing => '旅程なし';
}

// Path: mapSheet
class _Translations$mapSheet$ja implements Translations$mapSheet$ko {
	_Translations$mapSheet$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get beyond => 'この駅の先の廃止区間';
	@override String get unlocated => '正確な位置は未確認';
	@override String rideCount({required Object count}) => '自分の乗車記録 ${count}件';
	@override String get viewSection => '区間を見る';
	@override String get unmapped => '地図に表示なし';
	@override String get visited => 'この駅に行ったことがある';
	@override String get visitedHint => '完乗率の対象外・地図の丸のみ表示';
	@override String visitedTone({required Object tone}) => 'この駅に行ったことがある・${tone}';
	@override String get noVisits => '立ち寄り記録なし · 地図や路線詳細の駅をタップして追加';
	@override String get pickerLabel => 'この場所を通る路線';
	@override String get partlyClosed => 'この区間は廃止';
	@override String get closed => '廃線';
	@override String lineInfo({required Object line}) => '${line} 路線詳細';
}

// Path: date
class _Translations$date$ja implements Translations$date$ko {
	_Translations$date$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override List<String> get months => [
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
	@override String day({required Object year, required Object month, required Object day}) => '${year}.${month}.${day}';
	@override String month({required Object year, required Object month}) => '${year}.${month}';
}

// Path: pack
class _Translations$pack$ja implements Translations$pack$ko {
	_Translations$pack$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get inUse => '使用中';
	@override String get check => '新しいデータを確認';
	@override String get checking => '確認中';
	@override String get upToDate => '最新のデータを使用中';
	@override String available({required Object edition}) => '新しいデータ ${edition}';
	@override String size({required Object size}) => 'ダウンロードサイズ ${size} MB';
	@override String get download => 'ダウンロード';
	@override String downloading({required Object percent}) => 'ダウンロード中 ${percent}%';
	@override String get cancel => 'キャンセル';
	@override String get verifying => '検証中';
	@override String installed({required Object edition}) => '新しいデータの準備完了・${edition}';
	@override String get installedHint => '次回起動時に自動で適用';
	@override String get apply => '今すぐ適用';
	@override String get refusedSignature => '署名を確認できず・ダウンロードせず';
	@override String get refusedFormat => 'データ形式エラー・ダウンロードせず';
	@override String get refusedDowngrade => '以前より古いデータ・ダウンロードせず';
	@override String get needsApp => '新しいデータにはアプリの更新が必要';
	@override String noSpace({required Object size}) => '空き容量不足・${size} MB必要';
	@override String get failed => 'ダウンロード失敗・使用中のデータはそのまま';
	@override String get checkFailed => '接続失敗・ネットワークを確認';
	@override String get noRelease => '公開中の新しいデータなし・現在のバージョンを維持';
	@override String get cancelled => 'ダウンロードをキャンセル済';
	@override String get hint => 'タップした時のみダウンロード・署名の確認後に適用';
	@override String get retry => '再試行';
	@override String get recheck => '再確認';
	@override String get details => '詳細';
}

// Path: planned
class _Translations$planned$ja implements Translations$planned$ko {
	_Translations$planned$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get badge => '予定';
	@override String daysLeft({required Object n}) => 'あと${n}日';
	@override String get legend => '乗車予定';
	@override String get dateNote => '当日0時(JST)から乗車記録';
	@override String get exactDay => '予定は年月日まで入力';
	@override String get tooFar => '1年先まで入力';
	@override String get save => '予定を保存';
	@override String get added => '予定を追加';
	@override String get ticket => '乗車予定券';
	@override String newKm({required Object km}) => '乗れば新区間 ${km} km';
	@override String get noNew => '新区間なし';
	@override String get becomes => '予定にすると統計から除外';
	@override String bannerTitle({required Object n}) => '過ぎた予定 ${n}件';
	@override String get bannerBody => '乗ったらそのまま、乗れなかったら修正・削除';
	@override String get keep => 'そのまま';
	@override String tripKm({required Object ridden, required Object planned}) => '${ridden} km（+予定 ${planned} km）';
	@override String summary({required num n, required Object km}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '乗車予定 ${n}件 · ${km} km',
	);
	@override String exportSkipped({required Object n}) => '予定 ${n}件を除外';
	@override String get section => '乗車';
	@override String get ridden => '乗車済み';
	@override String plus({required Object n}) => '+予定 ${n}';
}

// Path: station
class _Translations$station$ja implements Translations$station$ko {
	_Translations$station$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get open => '駅の詳細';
	@override String get expand => '駅の詳細を開く';
	@override String get collapse => '駅の詳細を閉じる';
	@override String get summary => '概要だけ表示';
	@override String get close => '閉じる';
	@override String get missing => '駅なし';
	@override String number({required Object line, required Object number}) => '${line}、駅番号 ${number}';
	@override String numberOnly({required Object number}) => '駅番号 ${number}';
	@override String formerNumber({required Object line, required Object number}) => '${line}、旧駅番号 ${number}';
	@override String until({required Object year}) => '~${year}';
	@override String get visited => '訪問済み';
	@override String rides({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '記録${n}件',
	);
	@override String get closed => '廃駅';
	@override String get before => '開業前';
	@override String get otherLines => 'この駅の他の路線';
	@override String more({required Object name, required Object n}) => '${name} 他${n}';
	@override String nextTo({required Object names}) => '隣の駅 ${names}';
	@override String get visits => '訪問記録';
	@override String get editDate => '訪問日を変更';
	@override String get history => '沿革';
	@override String allEvents({required Object n}) => '全${n}件';
	@override String get opened => '開業';
	@override String get closing => '廃駅';
	@override String lineOpened({required Object lines}) => '${lines} 停車開始';
	@override String lineClosed({required Object lines}) => '${lines} 停車終了';
	@override String lastDay({required Object date}) => '最終営業日 ${date}';
	@override String get downgraded => '旅客扱い終了・信号場・分岐点';
	@override String get moved => '移転';
	@override String get suspended => '運休';
	@override String get resumed => '運行再開';
	@override String onLines({required Object lines, required Object what}) => '${lines} ${what}';
	@override String renamed({required Object from, required Object to}) => '駅名 ${from} → ${to}';
	@override String renumbered({required Object from, required Object to}) => '駅番号 ${from} → ${to}';
	@override String get beforeMove => '移転前の駅';
	@override String get afterMove => '移転後の駅';
	@override String get info => '駅情報';
	@override String get pref => '都道府県';
	@override String get location => '位置';
	@override String get operators => '運営会社';
	@override String get lineTypes => '路線の種類';
	@override String get lineNames => '路線別の駅名';
	@override String get aliases => '別名';
	@override String get formerNames => '旧駅名';
	@override String listed({required Object line, required Object name}) => '${line}：${name}';
	@override String services({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n,
		other: '運転系統',
	);
	@override String runsAs({required Object name}) => '運転系統 ${name}';
	@override String runsSpan({required Object span}) => '運転系統 ${span}';
}

// Path: map.chip
class _Translations$map$chip$ja implements Translations$map$chip$ko {
	_Translations$map$chip$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get ridden => '乗車のみ';
	@override String get closed => '廃線';
	@override String get names => '駅名';
	@override String get heat => '都道府県';
	@override String get year => '年';
}

// Path: record.status
class _Translations$record$status$ja implements Translations$record$status$ko {
	_Translations$record$status$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get partial => '一部のみ確定';
	@override String get needsInput => '要確認';
	@override String get unknownRef => '要確認';
	@override String get invalid => '要確認';
	@override String get error => '計算失敗';
}

// Path: record.view
class _Translations$record$view$ja implements Translations$record$view$ko {
	_Translations$record$view$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get lines => '路線';
	@override String get rides => '乗車記録';
	@override String get visits => '駅訪問';
	@override String get trips => '旅程';
}

// Path: record.era
class _Translations$record$era$ja implements Translations$record$era$ko {
	_Translations$record$era$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get current => '現行';
	@override String get closed => '廃線';
}

// Path: record.category
class _Translations$record$category$ja implements Translations$record$category$ko {
	_Translations$record$category$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get jr => 'JR';
	@override String get majorPrivate => '大手私鉄';
	@override String get semiMajorPrivate => '準大手私鉄';
	@override String get public => '公営';
	@override String get generalPrivate => '中小私鉄・三セク';
	@override String get monorail => 'モノレール';
	@override String get agt => '新交通';
	@override String get cable => '鋼索線';
}

// Path: record.filter
class _Translations$record$filter$ja implements Translations$record$filter$ko {
	_Translations$record$filter$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get all => 'すべて';
	@override String get riding => '一部乗車';
	@override String get unridden => '未乗の路線';
	@override String get complete => '完乗';
}

// Path: stats.kpi
class _Translations$stats$kpi$ja implements Translations$stats$kpi$ko {
	_Translations$stats$kpi$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get lines => '乗車路線';
	@override String get complete => '完乗';
	@override String get stations => '経由駅';
	@override String get operators => '事業者';
}

// Path: session.state
class _Translations$session$state$ja implements Translations$session$state$ko {
	_Translations$session$state$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get maybe => '?';
	@override String get suspended => '運休';
	@override String get offSeason => 'シーズン外';
	@override String suspendedSince({required Object year}) => '運休 ${year}~';
	@override String until({required Object year}) => '~${year}';
	@override String since({required Object year}) => '${year}~';
	@override String span({required Object from, required Object to}) => '${from}~${to}';
}

// Path: data.notice
class _Translations$data$notice$ja implements Translations$data$notice$ko {
	_Translations$data$notice$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get needsMerge => 'バックアップフォルダにより新しい記録あり・復元が必要';
	@override String get failed => '自動バックアップ失敗';
	@override String get folderLost => 'バックアップフォルダの再選択が必要';
	@override String get unreadable => 'バックアップフォルダに読み込めないファイルあり';
	@override String get stale => '最近の変更が1週間以上未バックアップ';
	@override String get noFolder => 'バックアップフォルダの選択が必要';
}

// Path: data.preview
class _Translations$data$preview$ja implements Translations$data$preview$ko {
	_Translations$data$preview$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get title => '統合前の確認';
	@override String get revertTitle => '元に戻す前の確認';
	@override String get added => '追加';
	@override String get changed => '変更';
	@override String get deleted => '削除';
	@override String get revived => '復活';
	@override String get merge => '統合';
	@override String get revert => '元に戻す';
	@override String get cancel => 'キャンセル';
	@override String get date => '日付';
	@override String get line => '路線';
	@override String get from => '出発駅';
	@override String get to => '到着駅';
	@override String get station => '駅';
	@override String get distance => '距離';
	@override String get name => '名前';
	@override String get other => 'その他の内容';
	@override String change({required Object field, required Object before, required Object after}) => '${field}: ${before} → ${after}';
	@override String get noDate => '日付不明';
	@override String get none => '変更される記録なし';
	@override String get settings => '設定を含む';
	@override String get unseenDevice => '初めて見る端末の記録を含む';
}

// Path: sources.n02
class _Translations$sources$n02$ja implements Translations$sources$n02$ko {
	_Translations$sources$n02$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get name => '国土数値情報 鉄道データ (N02)';
	@override String get use => '線路形状、駅座標の補正';
	@override String get terms => '国土交通省。2020年以降の版はCC BY 4.0、それ以前の版は国土数値情報の利用条件。「国土数値情報（鉄道データ）」（国土交通省）を加工して作成。このデータは国土交通省が作成したものではありません。';
}

// Path: sources.n05
class _Translations$sources$n05$ja implements Translations$sources$n05$ko {
	_Translations$sources$n05$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get name => '国土数値情報 鉄道時系列データ (N05)';
	@override String get use => 'N02とOpenStreetMapにない廃止区間の線路形状、廃駅など一部の駅の座標、乗換駅の路線別のりば位置';
	@override String get terms => '国土交通省。国土数値情報の利用条件（非商用）。「国土数値情報（鉄道時系列データ）」（国土交通省）を加工して作成。このデータは国土交通省が作成したものではありません。';
}

// Path: sources.n03
class _Translations$sources$n03$ja implements Translations$sources$n03$ko {
	_Translations$sources$n03$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get name => '国土数値情報 行政区域データ (N03)';
	@override String get use => '日本の輪郭と都道府県境、県境をまたぐ区間の都道府県別キロ、背景の一部の島の形';
	@override String get terms => '「国土数値情報（行政区域データ）」（国土交通省）を加工して作成。このデータは国土交通省が作成したものではありません。';
}

// Path: sources.naturalEarth
class _Translations$sources$naturalEarth$ja implements Translations$sources$naturalEarth$ko {
	_Translations$sources$naturalEarth$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get name => 'Natural Earth';
	@override String get use => '日本の外の周辺の陸地の形と国境線（背景）';
	@override String get terms => 'パブリックドメイン。Made with Natural Earth';
}

// Path: sources.gsi
class _Translations$sources$gsi$ja implements Translations$sources$gsi$ko {
	_Translations$sources$gsi$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get name => '国土地理院 ベクトルタイル・最適化ベクトルタイル';
	@override String get use => '現行区間と線路の残る廃止区間の線路形状、田端信号場付近の線路形状の一部、旧線路・停留場の位置を読み取った空中写真';
	@override String get terms => '国土地理院コンテンツ利用規約（公共データ利用規約 第1.0版、PDL1.0）。出典：国土地理院最適化ベクトルタイル（https://github.com/gsi-cyberjapan/optimal_bvmap）。「国土地理院最適化ベクトルタイル（鉄道中心線）」を加工して作成。出典：国土地理院ベクトルタイル（鉄道中心線）を加工して作成';
}

// Path: sources.stationDatabase
class _Translations$sources$stationDatabase$ja implements Translations$sources$stationDatabase$ko {
	_Translations$sources$stationDatabase$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get name => 'station_database';
	@override String get use => '駅一覧と座標';
	@override String get terms => 'Seo-4d696b75. CC BY-SA 4.0';
}

// Path: sources.wikipedia
class _Translations$sources$wikipedia$ja implements Translations$sources$wikipedia$ko {
	_Translations$sources$wikipedia$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get name => '日本語版ウィキペディア';
	@override String get use => '路線図、接続、廃線履歴、読み';
	@override String get terms => 'CC BY-SA 4.0';
}

// Path: sources.wikidata
class _Translations$sources$wikidata$ja implements Translations$sources$wikidata$ko {
	_Translations$sources$wikidata$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get name => 'Wikidata';
	@override String get use => '英語名、一部の駅・市の座標、路線色（近似）';
	@override String get terms => 'CC0 1.0';
}

// Path: sources.namuwiki
class _Translations$sources$namuwiki$ja implements Translations$sources$namuwiki$ko {
	_Translations$sources$namuwiki$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get name => 'ナムウィキ';
	@override String get use => '韓国語の見出し表記。本文は不使用';
	@override String get terms => 'サイトライセンス CC BY-NC-SA 2.0 KR';
}

// Path: sources.noritsubushi
class _Translations$sources$noritsubushi$ja implements Translations$sources$noritsubushi$ko {
	_Translations$sources$noritsubushi$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get name => '乗りつぶしオンライン';
	@override String get use => '営業キロ、駅の順序、開業日・廃止日、日本語表記';
	@override String get terms => '事実情報として使用';
}

// Path: sources.others
class _Translations$sources$others$ja implements Translations$sources$others$ko {
	_Translations$sources$others$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get name => 'その他の事実情報の出典';
	@override String get use => '事業者の公式資料（英語駅名など）、公共交通オープンデータセンター、国立国会図書館・国立公文書館の公開資料、日本郵便の郵便番号データ、駅名標の写真';
	@override String get terms => '事実情報として使用。出典はデータの行ごとに記録、一覧はリポジトリのdata/NOTICE.md';
}

// Path: sources.terrainTiles
class _Translations$sources$terrainTiles$ja implements Translations$sources$terrainTiles$ko {
	_Translations$sources$terrainTiles$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get name => 'Terrain Tiles (Mapzen, AWS Open Data)';
	@override String get use => '地形地図の山の陰影 (オンライン)';
	@override String get terms => 'SRTM, GMTED2010: U.S. Geological Survey. ETOPO1: NOAA';
}

// Path: sources.openFreeMap
class _Translations$sources$openFreeMap$ja implements Translations$sources$openFreeMap$ko {
	_Translations$sources$openFreeMap$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get name => 'OpenFreeMap';
	@override String get use => '地図の湖・川・森林・道路・建物 (オンライン)';
	@override String get terms => 'OpenFreeMap © OpenMapTiles. Data from OpenStreetMap';
}

// Path: sources.openStreetMap
class _Translations$sources$openStreetMap$ja implements Translations$sources$openStreetMap$ko {
	_Translations$sources$openStreetMap$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get name => 'OpenStreetMap';
	@override String get use => 'N02にない線路形状';
	@override String get terms => '© OpenStreetMap contributors. ODbL 1.0。rail-osm.pmtilesのみ';
}

// Path: sources.noto
class _Translations$sources$noto$ja implements Translations$sources$noto$ko {
	_Translations$sources$noto$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get name => 'Noto Sans, Noto Sans CJK';
	@override String get use => '地図の駅名の文字';
	@override String get terms => 'SIL OFL 1.1。全文はオープンソースライセンス画面';
}

// Path: train.kinds
class _Translations$train$kinds$ja implements Translations$train$kinds$ko {
	_Translations$train$kinds$ja._(this._root);

	final TranslationsJa _root; // ignore: unused_field

	// Translations
	@override String get shinkansen => '新幹線';
	@override String get ltdExp => '特急';
	@override String get express => '急行';
	@override String get rapid => '快速';
	@override String get local => '普通';
	@override String get liner => 'ライナー';
	@override String get sightseeing => '観光';
	@override String get night => '夜行';
}

/// The flat map containing all translations for locale <ja>.
/// Only for edge cases! For simple maps, use the map function of this library.
///
/// The Dart AOT compiler has issues with very large switch statements,
/// so the map is split into smaller functions (512 entries each).
extension on TranslationsJa {
	dynamic _flatMapFunction(String path) {
		return switch (path) {
			'app.name' => 'noriori',
			'app.loadFailed' => '読み込み失敗',
			'app.reopen' => '読み込み失敗・アプリの再起動が必要',
			'common.jr' => 'JR',
			'common.nonJr' => 'JR以外',
			'common.unnamed' => '名称なし',
			'tabs.map' => '地図',
			'tabs.record' => '記録',
			'tabs.stats' => '統計',
			'tabs.settings' => '設定',
			'start.loading' => '準備中',
			'start.updateTitle' => 'アプリの更新が必要',
			'start.updateBody' => 'より新しいアプリで保存された記録。記録はそのまま保管中',
			'start.retryTitle' => '記録の読み込み失敗',
			'start.retryBody' => '記録は無事。しばらくしてから再試行',
			'start.retryHint' => '繰り返し失敗する場合はアプリの更新を確認',
			'start.restoreTitle' => '記録ファイルの破損',
			'start.restoreBody' => '破損ファイルは保管済。バックアップから復元可能',
			'start.retry' => '再試行',
			'start.noSpaceTitle' => '空き容量不足',
			'start.noSpaceBody' => '記録は無事。空き容量の確保後に再試行',
			'start.restoreAction' => '復元する',
			'start.details' => '詳細',
			'start.errorCode' => ({required Object code}) => 'コード ${code}',
			'start.rescue' => '記録ファイルを書き出す',
			'start.rescueHint' => '現在の記録を1ファイルで共有・別の端末や再インストール後に復元可能',
			'start.rescueOriginalHint' => '現在の記録ファイルの原本をそのまま共有',
			'start.rescued' => '記録ファイルを書き出し済',
			'start.rescuedOriginal' => '記録ファイルの原本を書き出し済',
			'start.rescuedRaw' => 'バックアップ形式で読めず元のファイルで書き出し',
			'start.rescueNone' => '書き出す記録ファイルなし',
			'start.rescueFailed' => '記録ファイルの書き出し失敗',
			'map.soloOff' => '全路線を表示',
			'map.add' => '記録',
			'map.search' => '路線・駅を検索',
			'map.closed' => '廃線',
			'map.names' => '駅名',
			'map.wholeJapan' => '全国を表示',
			'map.mapStyle' => '地図スタイル',
			'map.mapStylePlain' => 'プレーン地図',
			'map.mapStylePlainDesc' => '都道府県境のみ',
			'map.mapStyleStandard' => '標準地図',
			'map.mapStyleStandardDesc' => '道路・建物・地名',
			'map.mapStyleTerrain' => '地形地図',
			'map.mapStyleTerrainDesc' => '標準地図＋山地・森林・川',
			'map.firstRide' => '最初の乗車を記録',
			'map.firstRideHint' => '路線を選んで2駅をタップ',
			'map.left' => ({required Object km}) => '残り ${km} km',
			'map.continueTitle' => '乗りつぶし中の路線',
			'map.sheetHandle' => '乗りつぶし中の路線一覧を開く',
			'map.year' => '年',
			'map.yearHint' => 'その年までの乗車区間のみ色表示',
			'map.heat' => '都道府県',
			'map.legend' => '凡例',
			'map.compass' => '方位磁針',
			'map.about' => '地図の出典情報',
			'map.legendLines' => '路線',
			'map.legendStations' => '駅',
			'map.legendOther' => 'その他',
			'map.legendOff' => '非表示',
			'map.legendRiddenJr' => '乗車済 · JR・国鉄',
			'map.legendRiddenOther' => '乗車済 · JR以外',
			'map.legendUnridden' => '未乗車',
			'map.legendPassed' => '通過した駅',
			'map.legendStepped' => '乗降・訪問した駅',
			'map.legendTransfer' => '乗換駅',
			'map.legendMixed' => 'JRとJR以外の乗車駅',
			'map.legendClosedRidden' => '乗車済の廃線',
			'map.legendClosedUnridden' => '未乗車の廃線',
			'map.legendClosedUnknown' => '位置不明の廃線',
			'map.legendHeat' => '都道府県の乗車率',
			'map.chip.ridden' => '乗車のみ',
			'map.chip.closed' => '廃線',
			'map.chip.names' => '駅名',
			'map.chip.heat' => '都道府県',
			'map.chip.year' => '年',
			'map.completion' => ({required Object percent}) => '完乗率 ${percent}',
			'spotlight.mode' => '路線色の地図・乗車記録は非表示',
			'spotlight.close' => '路線色の地図を閉じる',
			'spotlight.fit' => '対象に合わせる',
			'spotlight.mapFrom' => ({required Object station}) => '地図で見る、${station}基準',
			'spotlight.mapOf' => ({required Object name}) => '${name}を地図で見る',
			'spotlight.stop' => '停車',
			'spotlight.pass' => '通過',
			'spotlight.anchor' => '基準駅',
			'spotlight.outside' => '経路外',
			'spotlight.unknown' => '停車駅未確認',
			'spotlight.noPosition' => '位置不明',
			'spotlight.asOf' => ({required Object year}) => '${year}年時点',
			'spotlight.refocus' => ({required Object name}) => '${name}に地図を合わせる',
			'spotlight.linesOpen' => '路線一覧を開く',
			'spotlight.linesClose' => '路線一覧を閉じる',
			'spotlight.legendPartial' => '一部の列車・方向のみ停車',
			'spotlight.legendClosed' => '廃線区間',
			'spotlight.legendAlt' => '別の経路',
			'spotlight.stops' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '停車 ${n}', ), 
			'spotlight.passes' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '通過 ${n}', ), 
			'spotlight.stations' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '${n}駅', ), 
			'spotlight.lines' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '${n}路線', ), 
			'record.viaService' => ({required Object name}) => '${name}で乗車',
			'record.empty' => '記録なし',
			'record.emptyHint' => '路線一覧や検索から最初の乗車を記録',
			'record.add' => '記録を追加',
			'record.dateUnknown' => '日付不明',
			'record.status.partial' => '一部のみ確定',
			'record.status.needsInput' => '要確認',
			'record.status.unknownRef' => '要確認',
			'record.status.invalid' => '要確認',
			'record.status.error' => '計算失敗',
			'record.deleted' => '記録を削除済',
			'record.deletedCount' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '記録${n}件を削除済', ), 
			'record.undo' => '元に戻す',
			'record.delete' => '削除',
			'record.km' => ({required Object km}) => '${km} km',
			'record.view.lines' => '路線',
			'record.view.rides' => '乗車記録',
			'record.view.visits' => '駅訪問',
			'record.view.trips' => '旅程',
			'record.era.current' => '現行',
			'record.era.closed' => '廃線',
			'record.category.jr' => 'JR',
			'record.category.majorPrivate' => '大手私鉄',
			'record.category.semiMajorPrivate' => '準大手私鉄',
			'record.category.public' => '公営',
			'record.category.generalPrivate' => '中小私鉄・三セク',
			'record.category.monorail' => 'モノレール',
			'record.category.agt' => '新交通',
			'record.category.cable' => '鋼索線',
			'record.title' => '記録',
			'record.currentLabel' => '現行路線網',
			'record.closedLabel' => '廃止区間',
			'record.of' => ({required Object km}) => '${km} km 中',
			'record.lineCount' => ({required Object num, required Object den}) => '${num} / ${den}路線',
			'record.completeCount' => ({required Object num}) => '完乗 ${num}',
			'record.filter.all' => 'すべて',
			'record.filter.riding' => '一部乗車',
			'record.filter.unridden' => '未乗の路線',
			'record.filter.complete' => '完乗',
			'record.lineSub' => ({required Object era, required Object num, required Object den, required Object percent}) => '${era} · ${num} / ${den} km · ${percent}',
			'record.filterEmpty' => '該当路線なし',
			'record.picked' => ({required Object count}) => '${count}件選択',
			'record.pickAll' => 'すべて',
			'record.deleteRide' => ({required Object from, required Object to}) => '削除: ${from}→${to}',
			'record.boarded' => ({required Object name}) => '${name} 乗車',
			'record.gotOff' => ({required Object name}) => '${name} 下車',
			'record.passedAt' => ({required Object name}) => '${name} 通過',
			'record.sourceNoritsubushi' => '乗りつぶし',
			'record.sourceImported' => 'インポート',
			'record.transfers' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '乗換${n}回', ), 
			'record.roleAlighted' => '乗降',
			'record.rolePassed' => '通過',
			'record.connectedRides' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '乗り継ぎ記録 ${n}件', ), 
			'record.search' => '乗車記録を検索',
			'record.searchHint' => '路線名・駅名',
			'record.searchClose' => '検索を閉じる',
			'record.filterButton' => '絞り込み',
			'record.filterActive' => '絞り込み中',
			'record.sortButton' => '並べ替え',
			'record.sortActive' => '並べ替え変更中',
			'record.filterTitle' => '絞り込み',
			'record.matchScope' => '検索の対象',
			'record.matchFrom' => '乗車駅',
			'record.matchTo' => '降車駅',
			'record.matchVia' => '区間内の駅',
			'record.lines' => '路線',
			'record.source' => '出典',
			'record.sourceManual' => '手入力',
			'record.sortTitle' => '並べ替え',
			'record.sortOrder' => '順序',
			'record.descending' => '降順',
			'record.ascending' => '昇順',
			'record.sortBy' => '並べ替えの基準',
			'record.byRideDate' => '乗車日',
			'record.byDistance' => '距離(km)',
			'record.byAdded' => '追加日',
			'record.byUpdated' => '更新日',
			'record.reset' => 'リセット',
			'record.cancel' => 'キャンセル',
			'record.apply' => 'OK',
			'record.noMatch' => '条件に合う記録なし',
			'record.resetFilter' => '絞り込みをリセット',
			'record.lineRides' => ({required Object n}) => 'この路線の記録 · ${n}件',
			'record.showRides' => '記録を見る',
			'record.visitEdit' => ({required Object name}) => '訪問日を変更: ${name}',
			'record.visitDelete' => ({required Object name}) => '削除: ${name}',
			'record.journeyVia' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '${n}路線経由', ), 
			'record.journeyMatched' => ({required Object k, required Object n}) => '${k}/${n}区間',
			'record.journeyCheck' => '要確認',
			'record.journeyEdit' => ({required Object from, required Object to}) => '乗り継ぎ記録を編集: ${from}→${to}',
			'record.journeyDelete' => ({required Object from, required Object to}) => '乗り継ぎ記録を削除: ${from}→${to}',
			'record.journeyDeleted' => ({required Object n}) => '乗り継ぎ記録${n}件を削除',
			'record.journeyGapDeleted' => '中間の記録を削除・乗り継ぎが途切れた',
			'record.journeyPart' => ({required Object n, required Object i}) => '${n}件中${i}件目',
			'record.journeyDateSome' => '一部不明',
			'record.searchHit' => '検索結果',
			'record.expand' => '展開',
			'record.collapse' => '折りたたむ',
			'stats.decade' => ({required Object year}) => '${year}年代',
			'stats.totalRidden' => ({required Object km}) => '累計乗車距離 ${km} km',
			'stats.empty' => '記録を追加すると完乗率を表示',
			'stats.current' => '現行',
			'stats.allTime' => '廃線含む',
			'stats.ridden' => ({required Object num, required Object den}) => '${num} / ${den} km',
			'stats.operators' => '事業者',
			'stats.lines' => '路線',
			'stats.title' => '統計',
			'stats.year' => '年',
			'stats.yearPick' => '年を選択',
			'stats.yearLabel' => ({required Object year}) => '${year}年',
			'stats.rodeOf' => ({required Object num, required Object den}) => '${num} / ${den} km',
			'stats.month' => ({required Object km}) => '今月 +${km} km',
			'stats.kpi.lines' => '乗車路線',
			'stats.kpi.complete' => '完乗',
			'stats.kpi.stations' => '経由駅',
			'stats.kpi.operators' => '事業者',
			'stats.nearly' => 'もうすぐ完乗',
			'stats.left' => ({required Object km}) => '残り ${km} km',
			'stats.prefs' => '都道府県',
			'stats.prefHint' => '乗車率',
			'stats.prefLabel' => ({required Object name, required Object percent}) => '${name} ${percent}',
			'stats.visited' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '乗降・訪問した駅 ${n}駅', ), 
			'stats.undecided' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '判定不可 ${n}区間', ), 
			'stats.review' => ({required num n, required Object km}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '要確認 ${n}件 · ${km} km', ), 
			'stats.badges' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: 'バッジ${n}個', ), 
			'stats.visitedClosed' => ({required Object n}) => '廃駅${n}駅',
			'stats.spokenRidden' => ({required Object den, required Object num}) => '全${den} km中${num} km',
			'stats.spokenTotal' => ({required Object den}) => '全${den} km',
			'settings.language' => '言語',
			'settings.version' => 'アプリのバージョン',
			'settings.dataEdition' => 'データのバージョン',
			'settings.packSummary' => ({required Object stations, required Object lines}) => '${stations}駅 · ${lines}路線',
			'settings.data' => 'バックアップと復元',
			'settings.licenses' => 'オープンソースライセンス',
			'settings.sources' => 'データの出典',
			'settings.showClosed' => '廃駅・廃線を表示',
			'settings.showArchive' => '記録対象外の駅・路線も表示',
			'settings.showBranches' => '分岐する路線を表示',
			'settings.theme' => 'テーマ',
			'settings.themeLight' => 'ライト',
			'settings.themeDark' => 'ダーク',
			'settings.themeSystem' => 'システム設定',
			'settings.carryover' => '事業者変更時に記録を引き継ぐ',
			'settings.carryoverHint' => 'オフにするとJRから移管された区間は新路線として集計',
			'settings.showClosedHint' => '地図・記録で共通',
			'search.showOnMap' => '地図で見る',
			'search.hint' => '路線・駅・列車名',
			'search.prompt' => '路線・駅・列車を検索',
			'search.none' => '検索結果なし',
			'search.archive' => '閲覧のみ',
			'search.formerly' => ({required Object name}) => '旧 ${name}',
			'search.recent' => '最近の検索',
			'search.clearRecent' => '履歴を消去',
			'search.clearRecentConfirm' => 'すべて削除',
			'search.recentCleared' => '履歴を消去済み',
			'search.removeRecent' => '履歴から削除',
			'search.recentRemoved' => '履歴から削除済み',
			'search.stationIdleNow' => '現在停車なし',
			'search.notRecordable' => '記録不可',
			'session.laps' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '${n}周', ), 
			'session.lapLess' => '1周減らす',
			'session.lapMore' => '1周増やす',
			'session.foldStops' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '${n}駅', ), 
			'session.away' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '+${n}駅', ), 
			'session.dateTitle' => '乗車日',
			'session.visitDateTitle' => '訪問日',
			'session.dateHint' => '2015, 2015-03, 2015-03-14, 198X',
			'session.dateUnknown' => '日付不明',
			'session.dateUnknownHint' => '日付不明・駅は全期間、直通・乗換は最後の状態',
			'session.datePick' => 'カレンダーから選ぶ',
			'session.dateToday' => '今日',
			'session.dateBad' => '日付の形式エラー・例：2015、2015-03、2015-03-14',
			'session.dateTooEarly' => ({required Object year}) => '${year}年以降の日付のみ',
			'session.apply' => '適用',
			'session.cancel' => 'キャンセル',
			'session.main' => '本線',
			'session.pickFrom' => '乗車駅を選択',
			'session.tempTag' => '臨時',
			'session.tempNotice' => '定期旅客列車なし（臨時列車の運行日のみ記録可）',
			'session.tempPickDay' => '臨時列車の運行日を選択',
			'session.tempNoRun' => 'この日は臨時列車なし・上の運行日を選択',
			'session.pickTo' => '降車駅を選択',
			'session.save' => '記録する',
			'session.summary' => ({required Object from, required Object to, required Object km}) => '${from} → ${to} · ${km} km',
			'session.noPath' => '経路なし',
			'session.state.maybe' => '?',
			'session.state.suspended' => '運休',
			'session.state.offSeason' => 'シーズン外',
			'session.state.suspendedSince' => ({required Object year}) => '運休 ${year}~',
			'session.state.until' => ({required Object year}) => '~${year}',
			'session.state.since' => ({required Object year}) => '${year}~',
			'session.state.span' => ({required Object from, required Object to}) => '${from}~${to}',
			'session.savedAs' => ({required Object line}) => '当時は${line}',
			'session.movedTo' => ({required Object year, required Object name}) => '${year}年 ${name}へ移転',
			'session.handSince' => ({required Object date, required Object line}) => '${date}から${line}',
			'session.handOpen' => '路線を見る ›',
			'session.handNote' => '移管先の路線で記録',
			'session.noticeSeasonSub' => ({required Object from, required Object to}) => '例年${from}月～${to}月運行・この日は運休',
			'session.noticeSeasonAnySub' => ({required Object from, required Object to}) => '例年${from}月～${to}月運行',
			'session.chooseDirection' => '方向を選択',
			'session.directionKm' => ({required Object km}) => '${km} km',
			'session.chooseRelocation' => '線路の時期を選択',
			'session.relocationOption' => ({required Object date, required Object km}) => '${date}時点 · ${km} km',
			'session.dontKnow' => 'わからない',
			'session.today' => '今日',
			'session.findStop' => '駅を検索',
			'session.meta' => ({required Object operator, required Object km}) => '${operator} · ${km}',
			'session.fresh' => ({required Object km}) => '新規乗車 ${km} km',
			'session.noFresh' => '乗車済の区間',
			'session.change' => ({required Object before, required Object after}) => '${before} → ${after}',
			'session.nonePickable' => 'この日は選択可能な駅なし・乗車日の変更が必要',
			'session.maybeHint' => 'この日の営業は未確認',
			'session.saveFailed' => '保存失敗・記録の変更なし',
			'session.spokenKm' => ({required Object km}) => '${km}キロメートル',
			'session.spokenTransfer' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '乗換 ${n}路線', ), 
			'session.spokenFrom' => '乗車駅に選択',
			'session.spokenTo' => '降車駅に選択',
			'session.showClosed' => '廃駅・廃線を表示',
			'session.showArchive' => '記録対象外の駅・路線も表示',
			'session.clear' => '解除',
			'session.lap' => '1周',
			'session.stops' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '${n}駅', ), 
			'session.closedSection' => ({required Object year}) => '~${year} 廃止',
			'session.closedOffMap' => ({required Object note}) => '${note}・地図になし',
			'session.closedPartOffMap' => ({required Object note, required Object parts}) => '${note}・${parts} 地図になし',
			'session.stretch' => ({required Object from, required Object to}) => '${from}〜${to}',
			'session.openedSection' => ({required Object year}) => '${year}年開業',
			'session.archiveStop' => ({required Object name, required Object year}) => '${name}: 廃止（${year}年）・記録対象外',
			'session.archiveStopNow' => ({required Object name, required Object year, required Object now}) => '${name}: 廃止（${year}年）・記録対象外・現${now}駅の位置',
			'session.archiveStopNoYear' => ({required Object name}) => '${name}: 廃止・記録対象外',
			'session.archiveStopNowNoYear' => ({required Object name, required Object now}) => '${name}: 廃止・記録対象外・現${now}駅の位置',
			'session.archiveLine' => ({required Object name}) => '${name}: 過去の路線・記録対象外',
			'session.from' => '乗車',
			'session.to' => '降車',
			'session.whyClosed' => 'この日は営業していない駅',
			'session.whyViewSignal' => '信号場・分岐点：乗降不可',
			'session.whyViewNoBoarding' => 'この路線の列車は通過：乗降不可',
			'session.whyViewStaff' => '旅客扱いなし：乗降不可',
			'session.onlyDown' => '下りのみ',
			'session.onlyUp' => '上りのみ',
			'session.onlyOneWay' => '片方向のみ',
			'session.spokenOnlyDown' => '下り列車のみ停車',
			'session.spokenOnlyUp' => '上り列車のみ停車',
			'session.spokenOnlyOneWay' => '片方向の列車のみ停車',
			'session.stopDownTitle' => ({required Object name}) => '${name}：下りのみ停車',
			'session.stopUpTitle' => ({required Object name}) => '${name}：上りのみ停車',
			'session.stopOneWayTitle' => ({required Object name}) => '${name}：片方向のみ停車',
			'session.towardOnly' => ({required Object name}) => '${name}方面のみ乗車可能',
			'session.sectionTitle' => '一方通行の区間',
			'session.sectionDetail' => 'この方向の列車なし',
			'session.aroundTitle' => '一方通行の循環区間',
			'session.aroundDetail' => ({required Object km}) => '循環距離${km} kmで集計',
			'session.reverse' => '方向を反転',
			'session.onlyAlight' => '降車専用',
			'session.alightTitle' => '降車専用駅',
			'session.alightDetail' => '降車駅としてのみ選択可能',
			'session.whySuspended' => 'この日は運休中の区間',
			'session.bound' => ({required Object names}) => '${names}⁠方⁠面',
			'session.spokenClosed' => ({required Object year}) => '${year}年廃止',
			'session.spokenSuspendedSince' => ({required Object year}) => '${year}年から運休',
			'session.pastKari' => '仮',
			'session.pastRinji' => '臨',
			'session.spokenPastKari' => 'かつての仮乗降場',
			'session.spokenPastRinji' => 'かつての臨時駅',
			'session.spokenBranch' => ({required Object line, required Object next}) => '${line}、${next}方面の分岐',
			'session.reverseNow' => ({required Object line}) => '進行方向を変えて${line}へ直通',
			'session.reverseUsed' => ({required Object line}) => '進行方向を変えて${line}へ直通（過去）',
			'session.spokenReverse' => 'スイッチバック',
			'session.leaving' => ({required Object name}) => '${name}から乗車',
			'session.progress' => ({required Object num, required Object den, required Object percent}) => '${num} / ${den} km (${percent})',
			'session.leaveTitle' => '選択中の駅を解除',
			'session.leaveBody' => '別の路線へ移動すると選択中の駅を解除',
			'session.leave' => '移動する',
			'session.unridableTitle' => 'この日は乗車不可の区間',
			'session.unridableSave' => '廃止・開業前・運休または通過・記録なし',
			'session.unridableDate' => '廃止・開業前・運休または通過・乗車日の変更なし',
			'session.unridableOk' => 'OK',
			'session.repick' => '別の駅をタップして選び直し',
			'session.closedUnknown' => '廃止区間',
			'session.suspendedSection' => '運休中',
			'session.seasonSection' => '季節運行',
			'session.relocationOld' => ({required Object km}) => '旧線 · ${km} km',
			'session.relocationNew' => ({required Object km}) => '新線 · ${km} km',
			'session.spokenOpen' => '営業中',
			'session.spokenPassing' => '旅客扱いなし',
			'session.spokenRidden' => '乗車済み',
			'session.laneTerminus' => '終点',
			'session.spokenLaneNext' => ({required Object line, required Object next}) => '${line}、${next}へ続く',
			'session.spokenSince' => ({required Object year}) => '${year}年から営業',
			'session.spokenNotOpen' => '開業前',
			'session.spokenBranchNoEnd' => ({required Object line}) => '${line}、分岐',
			'session.swapEndpoints' => '乗車・降車を入れ替え',
			'session.lastTrainDay' => '終電基準で前日',
			'data.osBackupLarge' => '記録ファイル20MB超・Androidのクラウドバックアップ対象外の可能性・バックアップフォルダの選択が必要',
			'data.title' => 'バックアップと復元',
			'data.folder' => 'バックアップフォルダ',
			'data.folderHint' => 'アプリ削除後も残る場所を選択',
			'data.folderNone' => '未選択',
			'data.insideApp' => 'アプリ削除時に消える場所・別のフォルダを選択',
			'data.lastBackup' => '最終バックアップ',
			'data.never' => 'なし',
			'data.lastFailed' => '前回のバックアップ失敗',
			'data.backupNow' => '今すぐバックアップ',
			'data.backupDone' => 'バックアップ完了',
			'data.backupCurrent' => '新しくバックアップする内容なし',
			'data.restore' => '復元',
			'data.restoreHint' => 'バックアップファイルを現在の記録に統合。同じ記録は後に編集した方を保持',
			'data.noFiles' => 'バックアップファイルなし',
			'data.fileRows' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '記録 ${n}件', ), 
			'data.fileTooNew' => 'アプリの更新が必要',
			'data.fileUnreadable' => '読み込めないファイル',
			'data.refused' => '復元できないファイル',
			'data.exportQuarantined' => '破損したファイルを書き出す',
			'data.exportHint' => 'バックアップフォルダにコピーを保存',
			'data.exported' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '${n}個のファイルを書き出し済', ), 
			'data.finish' => '復元を完了して始める',
			'data.notice.needsMerge' => 'バックアップフォルダにより新しい記録あり・復元が必要',
			'data.notice.failed' => '自動バックアップ失敗',
			'data.notice.folderLost' => 'バックアップフォルダの再選択が必要',
			'data.notice.unreadable' => 'バックアップフォルダに読み込めないファイルあり',
			'data.notice.stale' => '最近の変更が1週間以上未バックアップ',
			'data.notice.noFolder' => 'バックアップフォルダの選択が必要',
			'data.exportCompat' => 'CSV書き出し (乗りつぶしオンライン互換)',
			'data.exportCompatHint' => '乗りつぶしオンラインと同じ形式',
			'data.exportFull' => 'CSV書き出し (完全版)',
			'data.exportFullHint' => '経路・日付を含む',
			'data.exportedUtf8' => ({required Object name}) => 'シフトJISにない文字のためUTF-8で保存: ${name}',
			'data.exportFailed' => '書き出し失敗',
			'data.exportBackup' => 'バックアップを書き出す',
			'data.exportBackupHint' => '全記録を1つのファイルに書き出し',
			'data.exportBackupContains' => '共有前に確認: バックアップにはメモ・削除した記録・取り込んだCSVの原文とファイル名・端末識別子を含む',
			'data.restoreFile' => 'ファイルから復元',
			'data.restoreFileHint' => '書き出したバックアップを選択',
			'data.preview.title' => '統合前の確認',
			'data.preview.revertTitle' => '元に戻す前の確認',
			'data.preview.added' => '追加',
			'data.preview.changed' => '変更',
			'data.preview.deleted' => '削除',
			'data.preview.revived' => '復活',
			'data.preview.merge' => '統合',
			'data.preview.revert' => '元に戻す',
			'data.preview.cancel' => 'キャンセル',
			'data.preview.date' => '日付',
			'data.preview.line' => '路線',
			'data.preview.from' => '出発駅',
			'data.preview.to' => '到着駅',
			'data.preview.station' => '駅',
			'data.preview.distance' => '距離',
			'data.preview.name' => '名前',
			'data.preview.other' => 'その他の内容',
			'data.preview.change' => ({required Object field, required Object before, required Object after}) => '${field}: ${before} → ${after}',
			'data.preview.noDate' => '日付不明',
			'data.preview.none' => '変更される記録なし',
			'data.preview.settings' => '設定を含む',
			'data.preview.unseenDevice' => '初めて見る端末の記録を含む',
			'data.unsaved' => '統合前の記録を保存できず・記録は変更なし',
			'data.reverted' => '元に戻し済',
			'data.snapshots' => '統合前の記録',
			'data.snapshotsHint' => ({required Object days}) => '${days}日間保管',
			'data.snapshotRevert' => 'この時点に戻す',
			'data.delete' => '削除',
			'data.deleteTitle' => '完全に削除',
			'data.deleteBody' => ({required Object name}) => '${name}・復元不可',
			'data.salvage' => 'このファイルから記録を復旧',
			'data.salvageHint' => '読み込める記録だけを現在の記録に統合',
			'data.salvaged' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '復旧した記録 ${n}件', ), 
			'data.salvageUnreadable' => '一部の記録は読み込み不可',
			'data.salvageNone' => '復旧できる記録なし',
			'data.closedCopies' => '保管中の破損ファイル',
			'data.closedCopiesHint' => ({required Object days}) => '閉じてから${days}日間保管',
			'data.salvageShort' => '復旧',
			'data.exportShort' => '書き出し',
			'data.exportShareHint' => '他の人に送るときは「CSV書き出し (完全版)」がおすすめ',
			'data.restoreFailed' => '復元失敗・記録の変更なし',
			'data.deleteFailed' => '削除失敗',
			'importing.title' => '乗りつぶしオンラインから取り込む',
			'importing.entryHint' => 'ダウンロードしたCSVを現在の記録に追加',
			'importing.hint' => '乗りつぶしオンライン「登録した記録を編集する」画面下部のCSVを選択。コメント付きも可',
			'importing.choose' => 'ファイルを選ぶ',
			'importing.refused' => ({required Object name}) => '乗りつぶしオンラインのCSVではないファイル: ${name}・別のファイルを選択',
			'importing.failed' => '取り込み失敗・記録の変更なし',
			'importing.undone' => '元に戻し済・削除した記録は再取り込み時に選択可能',
			'importing.file' => 'ファイル',
			'importing.fresh' => '新しい記録',
			'importing.rows' => ({required Object count}) => '${count}件',
			'importing.distance' => '記録距離の合計',
			'importing.broken' => ({required num n, required Object count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '読み込めなかった行 ${count}件', ), 
			'importing.brokenHint' => '形式エラーのため対象外',
			'importing.kmDiffers' => ({required num n, required Object count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '距離が異なる行 ${count}件', ), 
			'importing.kmDiffersHint' => 'ファイルとアプリの距離の差',
			'importing.kmDiffersRow' => ({required Object raw, required Object km}) => '${raw} → アプリ ${km}km',
			'importing.nothing' => '新しく取り込む記録なし',
			'importing.confirm' => ({required num n, required Object count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '${count}件を取り込む', ), 
			'importing.done' => ({required num n, required Object count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '${count}件を取り込み済', ), 
			'importing.undated' => ({required num n, required Object count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '日付不明で取り込んだ行 ${count}件', ), 
			'importing.close' => '閉じる',
			'importing.undo' => '元に戻す',
			'importing.fullHint' => ({required Object count}) => 'noriori完全版・記録${count}件のうち未登録分のみ追加',
			'importing.alighted' => '両端の駅を乗降扱いに',
			'importing.alightedHint' => 'オフなら両端は通過として記録',
			'importing.groupFresh' => '新しい記録',
			'importing.groupFreshHint' => 'そのまま追加',
			'importing.groupDuplicate' => '重複の候補',
			'importing.groupDuplicateHint' => '同じ路線・区間・日付の記録あり・既定で除外',
			'importing.groupMissed' => '一致しなかった行',
			'importing.groupMissedHint' => 'タップで路線・駅を選択・そのままなら完乗率の対象外',
			'importing.groupDeleted' => '削除した記録',
			'importing.groupDeletedHint' => '選ぶと削除を解除・既定で除外',
			'importing.groupExisting' => 'すでにある記録',
			'importing.groupExistingHint' => '取り込み済の行・スキップ',
			'importing.duplicateOf' => ({required Object what}) => '既存: ${what}',
			'importing.manualBadge' => '手動で選択',
			'importing.manualClear' => '選択を解除',
			_ => null,
		} ?? switch (path) {
			'importing.manualPick' => '手動で選ぶ',
			'importing.manualTitle' => '路線・駅を選択',
			'importing.manualOriginal' => 'ファイルの原文',
			'importing.missLine' => '路線なし',
			'importing.missStation' => '駅なし',
			'importing.missPath' => '経路なし',
			'importing.stepLine' => '路線',
			'importing.stepFrom' => '乗車駅',
			'importing.stepTo' => '降車駅',
			'importing.candidates' => '候補',
			'importing.searchHint' => '路線名で検索',
			'importing.noLines' => '該当する路線なし',
			'importing.allEras' => '全期間の駅を表示',
			'importing.allErasHint' => '日付の誤りや現存しない駅の場合',
			'importing.manualConfirm' => 'この区間で',
			'importing.manualNoPath' => 'この路線ではつながらない区間',
			'importing.manualNone' => '区間が未選択',
			'importing.alightDone' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '記録${n}件を乗降扱いに変更済', ), 
			'importing.filesAlight' => '両端を乗降に',
			'importing.filesAlightNone' => '変更する記録なし',
			'importing.manualMissing' => '取り込む行なし',
			'ticket.completeStamp' => '完乗',
			'ticket.rideStamp' => '乗車',
			'ticket.plannedStamp' => '予定',
			'ticket.undo' => '元に戻す',
			'ticket.noDate' => '日付不明',
			'ticket.allTime' => '歴代',
			'ticket.close' => '閉じる',
			'sources.title' => 'データの出典',
			'sources.intro' => '名称・距離・日付などの事実情報を複数の出典から収集。norioriのデータはCC BY-SA 4.0。線路形状は下記の原資料の条件に従い、OSM線路ファイルのみODbL 1.0',
			'sources.n02.name' => '国土数値情報 鉄道データ (N02)',
			'sources.n02.use' => '線路形状、駅座標の補正',
			'sources.n02.terms' => '国土交通省。2020年以降の版はCC BY 4.0、それ以前の版は国土数値情報の利用条件。「国土数値情報（鉄道データ）」（国土交通省）を加工して作成。このデータは国土交通省が作成したものではありません。',
			'sources.n05.name' => '国土数値情報 鉄道時系列データ (N05)',
			'sources.n05.use' => 'N02とOpenStreetMapにない廃止区間の線路形状、廃駅など一部の駅の座標、乗換駅の路線別のりば位置',
			'sources.n05.terms' => '国土交通省。国土数値情報の利用条件（非商用）。「国土数値情報（鉄道時系列データ）」（国土交通省）を加工して作成。このデータは国土交通省が作成したものではありません。',
			'sources.n03.name' => '国土数値情報 行政区域データ (N03)',
			'sources.n03.use' => '日本の輪郭と都道府県境、県境をまたぐ区間の都道府県別キロ、背景の一部の島の形',
			'sources.n03.terms' => '「国土数値情報（行政区域データ）」（国土交通省）を加工して作成。このデータは国土交通省が作成したものではありません。',
			'sources.naturalEarth.name' => 'Natural Earth',
			'sources.naturalEarth.use' => '日本の外の周辺の陸地の形と国境線（背景）',
			'sources.naturalEarth.terms' => 'パブリックドメイン。Made with Natural Earth',
			'sources.gsi.name' => '国土地理院 ベクトルタイル・最適化ベクトルタイル',
			'sources.gsi.use' => '現行区間と線路の残る廃止区間の線路形状、田端信号場付近の線路形状の一部、旧線路・停留場の位置を読み取った空中写真',
			'sources.gsi.terms' => '国土地理院コンテンツ利用規約（公共データ利用規約 第1.0版、PDL1.0）。出典：国土地理院最適化ベクトルタイル（https://github.com/gsi-cyberjapan/optimal_bvmap）。「国土地理院最適化ベクトルタイル（鉄道中心線）」を加工して作成。出典：国土地理院ベクトルタイル（鉄道中心線）を加工して作成',
			'sources.stationDatabase.name' => 'station_database',
			'sources.stationDatabase.use' => '駅一覧と座標',
			'sources.stationDatabase.terms' => 'Seo-4d696b75. CC BY-SA 4.0',
			'sources.wikipedia.name' => '日本語版ウィキペディア',
			'sources.wikipedia.use' => '路線図、接続、廃線履歴、読み',
			'sources.wikipedia.terms' => 'CC BY-SA 4.0',
			'sources.wikidata.name' => 'Wikidata',
			'sources.wikidata.use' => '英語名、一部の駅・市の座標、路線色（近似）',
			'sources.wikidata.terms' => 'CC0 1.0',
			'sources.namuwiki.name' => 'ナムウィキ',
			'sources.namuwiki.use' => '韓国語の見出し表記。本文は不使用',
			'sources.namuwiki.terms' => 'サイトライセンス CC BY-NC-SA 2.0 KR',
			'sources.noritsubushi.name' => '乗りつぶしオンライン',
			'sources.noritsubushi.use' => '営業キロ、駅の順序、開業日・廃止日、日本語表記',
			'sources.noritsubushi.terms' => '事実情報として使用',
			'sources.others.name' => 'その他の事実情報の出典',
			'sources.others.use' => '事業者の公式資料（英語駅名など）、公共交通オープンデータセンター、国立国会図書館・国立公文書館の公開資料、日本郵便の郵便番号データ、駅名標の写真',
			'sources.others.terms' => '事実情報として使用。出典はデータの行ごとに記録、一覧はリポジトリのdata/NOTICE.md',
			'sources.terrainTiles.name' => 'Terrain Tiles (Mapzen, AWS Open Data)',
			'sources.terrainTiles.use' => '地形地図の山の陰影 (オンライン)',
			'sources.terrainTiles.terms' => 'SRTM, GMTED2010: U.S. Geological Survey. ETOPO1: NOAA',
			'sources.openFreeMap.name' => 'OpenFreeMap',
			'sources.openFreeMap.use' => '地図の湖・川・森林・道路・建物 (オンライン)',
			'sources.openFreeMap.terms' => 'OpenFreeMap © OpenMapTiles. Data from OpenStreetMap',
			'sources.openStreetMap.name' => 'OpenStreetMap',
			'sources.openStreetMap.use' => 'N02にない線路形状',
			'sources.openStreetMap.terms' => '© OpenStreetMap contributors. ODbL 1.0。rail-osm.pmtilesのみ',
			'sources.noto.name' => 'Noto Sans, Noto Sans CJK',
			'sources.noto.use' => '地図の駅名の文字',
			'sources.noto.terms' => 'SIL OFL 1.1。全文はオープンソースライセンス画面',
			'editRide.saved' => '修正済',
			'editRide.transfers' => '乗り換えた駅',
			'editRide.transfersHint' => '通過駅のうち乗り換えた駅を選択',
			'editRide.title' => '記録の編集',
			'editRide.missing' => '記録なし',
			'editRide.date' => '乗車日',
			'editRide.times' => '時刻',
			'editRide.train' => '列車名',
			'editRide.car' => '編成',
			'editRide.note' => 'メモ',
			'editRide.fromAlighted' => '始点の駅で実際に乗車した',
			'editRide.toAlighted' => '終点の駅で実際に降車した',
			'editRide.endClosed' => 'この日は乗降不可',
			'editRide.save' => '保存',
			'editRide.delete' => '削除',
			'editRide.unridable' => '廃止・開業前・運休または通過・記録の変更なし',
			'editRide.failed' => '保存失敗・記録の変更なし',
			'editRide.route' => '区間',
			'editRide.routeEdit' => '区間変更',
			'editRide.changed' => '変更あり',
			'editRide.reset' => '元に戻す',
			'editRide.apply' => '適用',
			'editRide.changeLine' => '路線変更',
			'editRide.reselectTo' => '降車駅を再選択',
			'editRide.needsCheck' => '要確認',
			'editRide.multiLineLocked' => '複数路線の記録・区間変更不可',
			'editRide.serviceLocked' => '運転系統の記録・区間変更不可',
			'editRide.unridableHere' => 'この日は乗車不可の区間',
			'editRide.discardTitle' => '未保存の変更',
			'editRide.discardBody' => '移動すると変更を破棄',
			'editRide.discard' => '破棄',
			'editRide.keepEditing' => '編集を続ける',
			'editRide.split' => '記録を分割',
			'editRide.saveBeforeSplit' => '保存後に可能',
			'editRide.serviceRepick' => '運転系統から選び直し',
			'editRide.journeyHeader' => ({required Object i, required Object n}) => '乗り継ぎ記録 ${i}/${n}',
			'editRide.journeyOpen' => 'まとめて編集',
			'editRide.journeyLocked' => '乗り継ぎ記録の区間・まとめて編集で変更',
			'editRide.journeyInnerEnd' => '内側の端はまとめて編集で変更',
			'editRide.journeyDate' => '乗り継ぎ記録全体の日付',
			'split.title' => '記録を分割',
			'split.pieces' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '記録${n}件', ), 
			'split.alightedAdded' => ({required Object n}) => '降車駅 +${n}',
			'split.copied' => 'メモ・列車などの項目は全ての記録に複製',
			'split.lineBoundaries' => '路線の境界',
			'split.transfers' => '乗換駅',
			'split.hiddenSkipped' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '分岐点${n}か所を除外', ), 
			'split.alightAtCuts' => '分割駅で降車',
			'split.apply' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '${n}件に分割', ), 
			'split.applyNone' => '分割',
			'split.done' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '記録を${n}件に分割', ), 
			'split.occurrence' => ({required Object n}) => '${n}回目',
			'split.cutHere' => 'ここで分割',
			'split.cutOn' => '分割',
			'split.pickHint' => '分割する駅を選択',
			'split.whyNoStop' => 'この方向の列車が停車しない駅',
			'split.whyChangesPath' => '分割すると経路が変わる',
			'split.failed' => '分割不可',
			'lineDetail.soloMap' => '地図でこの路線だけ表示',
			'lineDetail.current' => '現行',
			'lineDetail.allTime' => '廃止区間含む',
			'lineDetail.km' => ({required Object num, required Object den}) => '${num} / ${den} km',
			'lineDetail.completeCurrent' => '完乗',
			'lineDetail.selfScore' => '全体の集計対象外・この路線内のみで集計',
			'lineDetail.selfScoreRoute' => '全体の集計対象外・この区間内のみで集計',
			'lineDetail.open' => '路線詳細',
			'lineDetail.record' => 'この路線を記録する',
			'lineDetail.clear' => 'この路線の記録をすべて消す',
			'lineDetail.hint' => '区間をタップ：乗車表示の切替・長押ししてなぞる：複数区間の切替・駅の丸をタップ：訪問表示の切替・駅名をタップ：駅の詳細',
			'lineDetail.sectionRidden' => ({required Object from, required Object to}) => '${from}〜${to}、乗車済。タップで解除',
			'lineDetail.sectionOpen' => ({required Object from, required Object to}) => '${from}〜${to}、未乗。タップで乗車済',
			'lineDetail.stopNode' => ({required Object name}) => '${name}の訪問を切り替える',
			'lineDetail.turnedOff' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '記録${n}件を修正', ), 
			'lineDetail.turnedOn' => '乗車済に変更',
			'lineDetail.restored' => '記録を復元済',
			'lineDetail.blockedHidden' => '駅以外の地点で分割になるため解除不可・記録から編集',
			'lineDetail.blockedPath' => '残る記録の経路・日付が変わるため解除不可・記録から編集',
			'lineDetail.blockedNoStop' => 'この方向の通過駅で分割になるため解除不可・記録から編集',
			'lineDetail.blockedOn' => 'ここでは変更不可・駅の選択画面から記録',
			'lineDetail.visitAdded' => '訪問済に変更',
			'lineDetail.visitRemoved' => '訪問を削除済',
			'lineDetail.visitByRide' => '乗降記録による表示・記録から編集',
			'lineDetail.undo' => '元に戻す',
			'lineDetail.joinsTo' => ({required Object name}) => '${name} →',
			'lineDetail.visitDated' => '訪問日を変更済',
			'lineDetail.missing' => '路線なし',
			'service.kind' => '運転系統',
			'service.none' => 'この日は運行していない運転系統',
			'service.failed' => '記録できない区間・日付の確認が必要',
			'train.kind' => '列車',
			'train.kinds.shinkansen' => '新幹線',
			'train.kinds.ltdExp' => '特急',
			'train.kinds.express' => '急行',
			'train.kinds.rapid' => '快速',
			'train.kinds.local' => '普通',
			'train.kinds.liner' => 'ライナー',
			'train.kinds.sightseeing' => '観光',
			'train.kinds.night' => '夜行',
			'train.stopsUnknown' => '停車駅は未確認・経路の全駅を表示',
			'train.partial' => '一部停車',
			'train.boardOnly' => '乗車専用',
			'train.alightOnly' => '降車専用',
			'train.cannotAlight' => '乗車専用・到着駅に選択不可',
			'train.cannotBoard' => '降車専用・出発駅に選択不可',
			'train.noWay' => 'この方向の停車なし',
			'train.fullRoute' => '全区間',
			'train.chooseRoute' => '経路を選択',
			'train.via' => ({required Object name}) => '${name}経由',
			'train.elsewhere' => 'ほかの駅で乗り降り・複数路線をまとめて記録',
			'train.missedLine' => ({required Object line, required Object km}) => '${line} ${km} km',
			'train.missed' => ({required Object lines}) => '${lines} 未乗車',
			'train.oneLine' => '1路線',
			'train.through' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '${n}路線 · 同じ列車で直通', ), 
			'train.maybeRunning' => 'その日の運転は未確認',
			'train.beforeConfirmed' => '確認できた期間より前',
			'train.none' => 'その日は乗れない区間',
			'train.atStation' => 'この駅に停まる列車',
			'train.all' => ({required Object n}) => '全${n}件',
			'train.onLine' => ({required Object n}) => 'この路線を走る列車 · ${n}',
			'train.onLineTitle' => 'この路線を走る列車',
			'train.pickTitle' => 'この区間の列車',
			'train.unset' => '指定なし',
			'train.samePath' => ({required Object km}) => '今の経路と同じ · ${km} km',
			'train.otherPath' => ({required Object km, required Object diff}) => '別の経路 · ${km} km (${diff})',
			'train.release' => '列車の指定を解除',
			'train.addFailed' => '列車の経路の追加に失敗',
			'train.released' => ({required Object name}) => '${name}の経路と不一致・列車表示を解除',
			'train.beforeStart' => '運転開始前・保存不可',
			'train.betweenEditions' => '運転のない期間・保存不可',
			'train.afterEnd' => '運転終了・保存不可',
			'train.stopGone' => ({required Object name}) => '${name}の停車なし・区間を選び直し',
			'train.pickAgain' => 'その日は行けない区間・選び直し',
			'train.wayChanged' => ({required Object via}) => '経路の変更・${via}',
			'train.wayGone' => '選んだ経由なし・選び直し',
			'train.routeLost' => '保存した経路なし・区間を選び直し',
			'train.holidays' => '土休日運転',
			'train.weekdays' => '平日運転',
			'train.someDays' => '特定日運転',
			'train.holidaysTag' => '土休日',
			'train.weekdaysTag' => '平日',
			'train.someDaysTag' => '特定日',
			'train.labelOff' => ({required Object name}) => '${name}の表示を解除',
			'confirmDelete.ride' => '記録を削除',
			'confirmDelete.rides' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '記録${n}件を削除', ), 
			'confirmDelete.journey' => '乗り継ぎ記録を削除',
			'confirmDelete.trip' => '旅程と記録を削除',
			'confirmDelete.visit' => '駅訪問を削除',
			'confirmDelete.tripRides' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '記録${n}件も削除', ), 
			'confirmDelete.line' => '路線の記録を削除',
			'confirmDelete.lineTrimmed' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: 'うち${n}件はこの路線の区間のみ削除、残りは保持', ), 
			'confirmDelete.failed' => '削除失敗・記録の変更なし',
			'deleted.fileOldest' => '以前に取り込んだ記録',
			'deleted.title' => '削除した記録',
			'deleted.empty' => '削除した記録なし',
			'deleted.keep' => ({required Object days}) => '削除後${days}日間復元可能',
			'deleted.restore' => '元に戻す',
			'deleted.restored' => '記録を復元済',
			'deleted.fileRides' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '記録 ${n}件', ), 
			'deleted.fileDelete' => 'ファイルごと削除',
			'deleted.fileDeleteTitle' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '記録${n}件を削除', ), 
			'deleted.fileDeleteBody' => ({required Object file, required Object days}) => '${file}から取り込んだ記録をすべて削除。設定の「削除した記録」から${days}日間復元可能',
			'deleted.fileDeleteConfirm' => '削除',
			'deleted.fileDeleteCancel' => 'キャンセル',
			'deleted.fileDeleted' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '記録${n}件を削除済', ), 
			'deleted.restoredOutside' => 'まとまりの外に復元',
			'complete.credit' => 'norioriで記録',
			'complete.share' => '共有する',
			'complete.close' => '閉じる',
			'collection.title' => 'コレクション',
			'collection.lines' => '路線',
			'collection.operators' => '事業者',
			'collection.prefs' => '都道府県',
			'collection.stations' => '駅',
			'collection.stationGoal' => ({required Object n}) => '${n}駅',
			'collection.empty' => 'なし',
			'collection.closed' => '廃線',
			'collection.closedEmpty' => '乗車区間に廃止区間なし',
			'collection.closedYear' => ({required Object year}) => '${year}年廃止',
			'collection.closedUnknown' => '廃止年不明',
			'collection.closedAfter' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '乗車の${n}年後', ), 
			'collection.closedTotal' => ({required num n, required Object km}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: 'もう乗れない区間 ${n}箇所 · ${km} km', ), 
			'visits.title' => '行った駅',
			'visits.count' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '${n}駅', ), 
			'visits.split' => ({required Object open, required Object closed}) => '現行 ${open}駅 · 廃駅 ${closed}駅',
			'visits.prefs' => ({required Object n}) => '都道府県 ${n} / 47',
			'visits.unknown' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '都道府県不明の駅 ${n}駅', ), 
			'visits.empty' => '行った駅なし',
			'visits.breakdown' => ({required Object a, required Object b}) => '乗降 ${a}駅 · 訪問 ${b}駅',
			'remaining.title' => '未乗区間',
			'remaining.entry' => 'おすすめを見る',
			'remaining.shortest' => 'もうすぐ完乗',
			'remaining.near' => '近く',
			'remaining.operators' => '事業者別',
			'remaining.empty' => '未乗区間なし',
			'remaining.noneRidden' => '乗った路線なし',
			'remaining.noneStarted' => '途中の路線なし',
			'remaining.nearDenied' => '位置情報を利用不可・設定で許可が必要',
			'remaining.nearNone' => ({required Object km}) => '${km} km以内に未乗区間なし',
			'remaining.nearAway' => ({required Object km}) => '${km} km',
			'remaining.openSettings' => '設定を開く',
			'remaining.openLocation' => '位置情報の設定',
			'remaining.nearOff' => '位置情報サービスがオフ・端末の設定でオンが必要',
			'remaining.nearFailed' => '現在地の取得失敗・電波が弱い',
			'news.title' => '鉄道網の変更',
			'news.history' => '鉄道網の変更履歴',
			'news.keep' => ({required Object days}) => '直近${days}日を保管',
			'news.ok' => 'OK',
			'news.lineOpened' => ({required Object line, required Object km}) => '${line} ${km} km 開業',
			'news.lineClosed' => ({required Object line, required Object km}) => '${line} ${km} km 廃止',
			'news.stationOpened' => ({required Object station, required Object line}) => '${station}駅 開業（${line}）',
			'news.stationClosed' => ({required Object station, required Object line}) => '${station}駅 廃止（${line}）',
			'news.more' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: 'ほか${n}件', ), 
			'news.lineReopened' => ({required Object line, required Object km}) => '${line} ${km} km 開業・完乗解除',
			'news.rideDistance' => ({required Object line, required Object before, required Object after}) => '${line}の記録の距離：${before} km → ${after} km',
			'news.rideReview' => ({required Object line}) => '${line}の記録の確認が必要',
			'news.recordChanges' => '記録の変更',
			'news.networkChanges' => '路線網の変更',
			'news.latest' => ({required Object n}) => '最新${n}件',
			'transferKind.direct' => '乗り換え',
			'transferKind.indirect' => '駅間乗換',
			'transferKind.walk' => '徒歩連絡',
			'journey.title' => '複数路線をまとめて記録',
			'journey.hint' => '2駅を選ぶと経路を探して旅程として記録',
			'journey.from' => '出発',
			'journey.to' => '到着',
			'journey.swapEnds' => '出発・到着を入れ替え',
			'journey.choose' => '選ぶ',
			'journey.none' => 'つながる経路なし',
			'journey.stationHint' => '駅名',
			'journey.saved' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '記録${n}件を保存', ), 
			'journey.roundTrip' => '往復',
			'journey.roundTripKm' => ({required Object km}) => '往復 ${km} km',
			'journey.wayBackOneWay' => '同じ経路の復路なし・一方通行の区間',
			'journey.wayBackStop' => ({required Object name}) => '同じ経路の復路なし・${name}は片方向のみ停車',
			'journey.wayBackOther' => '同じ経路の復路なし',
			'journey.savedRoundTrip' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '往復の記録${n}件を保存', ), 
			'journey.boundaryAlight' => '降りて乗り換えた',
			'journey.boundaryThrough' => '直通あり',
			'journey.boundaryPassed' => '通過',
			'journey.boundaryLoading' => '確認中',
			'journey.seamThrough' => ({required Object date}) => '${date} 移管・以降直通',
			'journey.seamThroughUndated' => '移管・以降直通',
			'journey.seam' => ({required Object date}) => '${date} 移管',
			'journey.seamUndated' => '移管',
			'journey.noStopFrom' => '出発駅に当日停車する路線なし',
			'journey.noStopTo' => '到着駅に当日停車する路線なし',
			'journey.suspendedMiss' => ({required Object lines}) => '${lines} 当日運休',
			'journey.detour' => ({required Object lines}) => '${lines} 当日運休・迂回経路',
			'journey.stationIdleDay' => '当日停車なし',
			'journey.stationIdlePeriod' => '当時停車なし',
			'journey.stationIdleNow' => '現在停車なし',
			'journey.linesMore' => ({required Object n}) => '他${n}',
			'journey.route' => '経路',
			'journey.routesTitle' => '経路候補',
			'journey.routesLoading' => '他の経路を検索中',
			'journey.routeOf' => ({required Object i, required Object n}) => '${i}/${n}',
			'journey.changes' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '乗換${n}回', ), 
			'journey.changesNone' => '乗換なし',
			'journey.throughCount' => ({required Object n}) => '直通あり${n}',
			'journey.via' => '経由',
			'journey.viaN' => ({required Object n}) => '経由${n}',
			'journey.viaAdd' => '経由駅を追加',
			'journey.viaRemove' => '経由駅を削除',
			'journey.viaChange' => 'ここで乗り換え',
			'journey.viaSame' => '出発・到着・経由と同じ駅',
			'journey.viaNone' => '経由駅を通る経路なし',
			'journey.boundaryStop' => '下車',
			'journey.boundaryVia' => '経由',
			'journey.boundaryStayed' => '同じ列車で直通',
			'journey.figure' => '経路図',
			'journey.figureExpand' => '開く',
			'journey.figureCollapse' => '閉じる',
			'journey.done' => '完了',
			'journey.comboChecking' => '組み合わせ経路を確認中',
			'journey.comboTitle' => '組み合わせ経路',
			'journey.comboAdded' => ({required Object n}) => '組み合わせ経路を追加・候補${n}',
			'journey.comboFallback' => ({required Object n}) => '組み合わせ経路なし・候補${n}に変更',
			'journey.alsoChanged' => ({required Object ranges}) => '${ranges}も変更',
			'journey.span' => ({required Object a, required Object b}) => '${a}～${b}',
			'journey.listSep' => '、',
			'journey.recordedAs' => ({required Object line}) => '記録路線 ${line}',
			'journey.autoService' => '直通系統',
			'journey.pickService' => '運転系統を選択',
			'journey.changeService' => '変更',
			'journey.servicesCount' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '${n}系統', ), 
			'journey.serviceTitle' => 'この区間の運転系統',
			'journey.serviceNote' => '表示のみ・記録路線はそのまま',
			'journey.serviceNone' => ({required Object line}) => '指定なし・${line}',
			'journey.servicePasses' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: 'この区間${n}駅通過', ), 
			'journey.serviceAlso' => ({required Object range}) => '${range}も含む',
			'journey.serviceMaybe' => '運行時期不確定',
			'journey.serviceBundled' => ({required Object range, required Object name}) => '${range}も${name}に',
			'journey.noneHint' => '経路未選択・経路をタップ',
			'journey.noRoute' => '経路未選択',
			'journey.otherRoutes' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '他の経路${n}件', ), 
			'journey.sameAsFirst' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '1と同じ・${n}路線', ), 
			'journey.linesShow' => '路線名を表示',
			'journey.linesHide' => '路線名を隠す',
			'journey.viaStation' => ({required Object name}) => '${name}経由',
			'journey.viaHint' => '目的の経路がなければ経由駅を追加',
			'journey.viaFull' => '経由駅を変更',
			'journey.stops' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '${n}駅', ), 
			'journey.linesCount' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '${n}路線', ), 
			'journey.candidate' => ({required Object n}) => '候補${n}',
			'journey.stopBoard' => '乗車',
			'journey.stopExit' => '降車',
			'journey.walkStart' => ({required Object kind}) => '出発 ${kind}',
			'journey.walkEnd' => ({required Object kind}) => '到着 ${kind}',
			'journey.notRecorded' => '記録対象外',
			'journey.editTitle' => '乗り継ぎ記録を編集',
			'journey.editSave' => '保存',
			'journey.storedRoute' => '保存した経路',
			'journey.storedRestore' => '保存した経路に戻す',
			'journey.datesDiffer' => '記録ごとに日付が異なる・日付を直すと統一',
			'journey.serviceCleared' => 'その日に無い運転系統・未指定に変更',
			'journey.memoLoss' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: 'メモのある記録${n}件を削除・「削除した記録」に30日保管', ), 
			'journey.memoMoved' => 'メモが移る記録',
			'journey.editConfirm' => '保存前の確認',
			'journey.editDelete' => '乗り継ぎ記録を削除',
			'journey.editSaved' => '乗り継ぎ記録を更新',
			'journey.editStale' => '途中で変わった記録・開き直して編集',
			'journey.overlapHint' => '要確認・経路を選ぶと整理',
			'journey.dateLines' => ({required Object from, required Object to}) => '路線変更：${from} → ${to}',
			'journey.dateLinesNow' => ({required Object lines}) => '路線変更：${lines}',
			'journey.dateTransferLost' => ({required Object stations}) => '乗り換え解除：${stations}',
			'journey.dateTransferForced' => ({required Object stations}) => '乗り換えが必要：${stations}',
			'journey.splitMerged' => '分割した記録は路線ごとに1件にまとまる',
			'journey.gapNote' => '途切れた区間・経路を選ぶとつながる',
			'journey.pairNote' => '乗降が記録ごとに異なる・保存すると統一',
			'years.title' => '年別',
			'years.activity' => 'アクティビティ',
			'years.distance' => '距離',
			'years.count' => '記録数',
			'years.fresh' => '新規区間',
			'years.busiest' => '一番乗った年',
			'years.undated' => '日付不明',
			'years.undatedHint' => 'グラフ・カレンダーの対象外',
			'years.empty' => '日付のある記録なし',
			'years.activityHint' => '色が濃いほど乗車の多い日',
			'years.noRides' => '記録なし',
			'years.rides' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '${n}件', ), 
			'years.monthHead.0' => '1月',
			'years.monthHead.1' => '2月',
			'years.monthHead.2' => '3月',
			'years.monthHead.3' => '4月',
			'years.monthHead.4' => '5月',
			'years.monthHead.5' => '6月',
			'years.monthHead.6' => '7月',
			'years.monthHead.7' => '8月',
			'years.monthHead.8' => '9月',
			'years.monthHead.9' => '10月',
			'years.monthHead.10' => '11月',
			'years.monthHead.11' => '12月',
			'years.weekHead.0' => '月',
			'years.weekHead.1' => '水',
			'years.weekHead.2' => '金',
			'trip.make' => '旅程にまとめる',
			'trip.nameTitle' => '旅程の名前',
			'trip.nameHint' => '関西旅行',
			'trip.save' => '保存',
			'trip.rename' => '名前を変更',
			'trip.dissolve' => '旅程を解除',
			'trip.dissolveHint' => 'まとまりのみ解除・記録は維持',
			'trip.dissolved' => '旅程を解除済',
			'trip.made' => '旅程に統合済',
			'trip.empty' => '旅程なし',
			'trip.emptyHint' => '乗車記録を長押しして旅程に統合',
			'trip.rides' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '${n}件', ), 
			'trip.delete' => '旅程と記録を削除',
			'trip.deleted' => '旅程と記録を削除済',
			'trip.missing' => '旅程なし',
			'mapSheet.beyond' => 'この駅の先の廃止区間',
			'mapSheet.unlocated' => '正確な位置は未確認',
			'mapSheet.rideCount' => ({required Object count}) => '自分の乗車記録 ${count}件',
			'mapSheet.viewSection' => '区間を見る',
			'mapSheet.unmapped' => '地図に表示なし',
			'mapSheet.visited' => 'この駅に行ったことがある',
			'mapSheet.visitedHint' => '完乗率の対象外・地図の丸のみ表示',
			'mapSheet.visitedTone' => ({required Object tone}) => 'この駅に行ったことがある・${tone}',
			'mapSheet.noVisits' => '立ち寄り記録なし · 地図や路線詳細の駅をタップして追加',
			'mapSheet.pickerLabel' => 'この場所を通る路線',
			'mapSheet.partlyClosed' => 'この区間は廃止',
			'mapSheet.closed' => '廃線',
			'mapSheet.lineInfo' => ({required Object line}) => '${line} 路線詳細',
			'countryNames.0' => 'ロシア',
			'countryNames.1' => '韓国',
			'countryNames.2' => '北朝鮮',
			'countryNames.3' => '中国',
			'countryNames.4' => '台湾',
			'countryNames.5' => 'フィリピン',
			'prefNames.0' => '北海道',
			'prefNames.1' => '青森',
			'prefNames.2' => '岩手',
			'prefNames.3' => '宮城',
			'prefNames.4' => '秋田',
			'prefNames.5' => '山形',
			'prefNames.6' => '福島',
			'prefNames.7' => '茨城',
			'prefNames.8' => '栃木',
			'prefNames.9' => '群馬',
			'prefNames.10' => '埼玉',
			'prefNames.11' => '千葉',
			'prefNames.12' => '東京',
			'prefNames.13' => '神奈川',
			'prefNames.14' => '新潟',
			'prefNames.15' => '富山',
			'prefNames.16' => '石川',
			'prefNames.17' => '福井',
			'prefNames.18' => '山梨',
			'prefNames.19' => '長野',
			'prefNames.20' => '岐阜',
			'prefNames.21' => '静岡',
			'prefNames.22' => '愛知',
			'prefNames.23' => '三重',
			'prefNames.24' => '滋賀',
			'prefNames.25' => '京都',
			'prefNames.26' => '大阪',
			'prefNames.27' => '兵庫',
			'prefNames.28' => '奈良',
			'prefNames.29' => '和歌山',
			'prefNames.30' => '鳥取',
			'prefNames.31' => '島根',
			'prefNames.32' => '岡山',
			'prefNames.33' => '広島',
			'prefNames.34' => '山口',
			'prefNames.35' => '徳島',
			'prefNames.36' => '香川',
			'prefNames.37' => '愛媛',
			'prefNames.38' => '高知',
			'prefNames.39' => '福岡',
			'prefNames.40' => '佐賀',
			'prefNames.41' => '長崎',
			'prefNames.42' => '熊本',
			'prefNames.43' => '大分',
			'prefNames.44' => '宮崎',
			'prefNames.45' => '鹿児島',
			'prefNames.46' => '沖縄',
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
			'pack.inUse' => '使用中',
			'pack.check' => '新しいデータを確認',
			'pack.checking' => '確認中',
			'pack.upToDate' => '最新のデータを使用中',
			'pack.available' => ({required Object edition}) => '新しいデータ ${edition}',
			'pack.size' => ({required Object size}) => 'ダウンロードサイズ ${size} MB',
			'pack.download' => 'ダウンロード',
			'pack.downloading' => ({required Object percent}) => 'ダウンロード中 ${percent}%',
			'pack.cancel' => 'キャンセル',
			'pack.verifying' => '検証中',
			'pack.installed' => ({required Object edition}) => '新しいデータの準備完了・${edition}',
			'pack.installedHint' => '次回起動時に自動で適用',
			'pack.apply' => '今すぐ適用',
			'pack.refusedSignature' => '署名を確認できず・ダウンロードせず',
			'pack.refusedFormat' => 'データ形式エラー・ダウンロードせず',
			'pack.refusedDowngrade' => '以前より古いデータ・ダウンロードせず',
			'pack.needsApp' => '新しいデータにはアプリの更新が必要',
			'pack.noSpace' => ({required Object size}) => '空き容量不足・${size} MB必要',
			'pack.failed' => 'ダウンロード失敗・使用中のデータはそのまま',
			'pack.checkFailed' => '接続失敗・ネットワークを確認',
			'pack.noRelease' => '公開中の新しいデータなし・現在のバージョンを維持',
			'pack.cancelled' => 'ダウンロードをキャンセル済',
			'pack.hint' => 'タップした時のみダウンロード・署名の確認後に適用',
			'pack.retry' => '再試行',
			'pack.recheck' => '再確認',
			'pack.details' => '詳細',
			'planned.badge' => '予定',
			'planned.daysLeft' => ({required Object n}) => 'あと${n}日',
			'planned.legend' => '乗車予定',
			'planned.dateNote' => '当日0時(JST)から乗車記録',
			'planned.exactDay' => '予定は年月日まで入力',
			'planned.tooFar' => '1年先まで入力',
			'planned.save' => '予定を保存',
			'planned.added' => '予定を追加',
			'planned.ticket' => '乗車予定券',
			'planned.newKm' => ({required Object km}) => '乗れば新区間 ${km} km',
			'planned.noNew' => '新区間なし',
			'planned.becomes' => '予定にすると統計から除外',
			'planned.bannerTitle' => ({required Object n}) => '過ぎた予定 ${n}件',
			'planned.bannerBody' => '乗ったらそのまま、乗れなかったら修正・削除',
			'planned.keep' => 'そのまま',
			'planned.tripKm' => ({required Object ridden, required Object planned}) => '${ridden} km（+予定 ${planned} km）',
			'planned.summary' => ({required num n, required Object km}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '乗車予定 ${n}件 · ${km} km', ), 
			'planned.exportSkipped' => ({required Object n}) => '予定 ${n}件を除外',
			'planned.section' => '乗車',
			'planned.ridden' => '乗車済み',
			'planned.plus' => ({required Object n}) => '+予定 ${n}',
			'station.open' => '駅の詳細',
			'station.expand' => '駅の詳細を開く',
			'station.collapse' => '駅の詳細を閉じる',
			'station.summary' => '概要だけ表示',
			'station.close' => '閉じる',
			'station.missing' => '駅なし',
			'station.number' => ({required Object line, required Object number}) => '${line}、駅番号 ${number}',
			'station.numberOnly' => ({required Object number}) => '駅番号 ${number}',
			'station.formerNumber' => ({required Object line, required Object number}) => '${line}、旧駅番号 ${number}',
			'station.until' => ({required Object year}) => '~${year}',
			'station.visited' => '訪問済み',
			'station.rides' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '記録${n}件', ), 
			'station.closed' => '廃駅',
			'station.before' => '開業前',
			'station.otherLines' => 'この駅の他の路線',
			'station.more' => ({required Object name, required Object n}) => '${name} 他${n}',
			'station.nextTo' => ({required Object names}) => '隣の駅 ${names}',
			'station.visits' => '訪問記録',
			'station.editDate' => '訪問日を変更',
			'station.history' => '沿革',
			'station.allEvents' => ({required Object n}) => '全${n}件',
			'station.opened' => '開業',
			'station.closing' => '廃駅',
			'station.lineOpened' => ({required Object lines}) => '${lines} 停車開始',
			'station.lineClosed' => ({required Object lines}) => '${lines} 停車終了',
			'station.lastDay' => ({required Object date}) => '最終営業日 ${date}',
			'station.downgraded' => '旅客扱い終了・信号場・分岐点',
			'station.moved' => '移転',
			'station.suspended' => '運休',
			'station.resumed' => '運行再開',
			'station.onLines' => ({required Object lines, required Object what}) => '${lines} ${what}',
			'station.renamed' => ({required Object from, required Object to}) => '駅名 ${from} → ${to}',
			'station.renumbered' => ({required Object from, required Object to}) => '駅番号 ${from} → ${to}',
			'station.beforeMove' => '移転前の駅',
			'station.afterMove' => '移転後の駅',
			'station.info' => '駅情報',
			'station.pref' => '都道府県',
			'station.location' => '位置',
			'station.operators' => '運営会社',
			'station.lineTypes' => '路線の種類',
			'station.lineNames' => '路線別の駅名',
			'station.aliases' => '別名',
			'station.formerNames' => '旧駅名',
			'station.listed' => ({required Object line, required Object name}) => '${line}：${name}',
			'station.services' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('ja'))(n, other: '運転系統', ), 
			'station.runsAs' => ({required Object name}) => '運転系統 ${name}',
			'station.runsSpan' => ({required Object span}) => '運転系統 ${span}',
			_ => null,
		};
	}
}
