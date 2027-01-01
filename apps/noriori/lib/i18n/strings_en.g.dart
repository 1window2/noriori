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
class TranslationsEn with BaseTranslations<AppLocale, Translations> implements Translations {
	/// You can call this constructor and build your own translation instance of this locale.
	/// Constructing via the enum [AppLocale.build] is preferred.
	TranslationsEn({Map<String, Node>? overrides, PluralResolver? cardinalResolver, PluralResolver? ordinalResolver, TranslationMetadata<AppLocale, Translations>? meta})
		: assert(overrides == null, 'Set "translation_overrides: true" in order to enable this feature.'),
		  _meta = meta ?? TranslationMetadata(
		    locale: AppLocale.en,
		    overrides: overrides ?? {},
		    cardinalResolver: cardinalResolver,
		    ordinalResolver: ordinalResolver,
		  ) {
		_meta.setFlatMapFunction(_flatMapFunction);
	}

	/// Metadata for the translations of <en>.
	final TranslationMetadata<AppLocale, Translations> _meta;
	@override TranslationMetadata<AppLocale, Translations> get $meta => _meta;

	/// Access flat map
	@override dynamic operator[](String key) => _meta.getTranslation(key);

	late final TranslationsEn _root = this; // ignore: unused_field

	@override 
	TranslationsEn $copyWith({TranslationMetadata<AppLocale, Translations>? meta}) => TranslationsEn(meta: meta ?? this.$meta);

	// Translations
	@override late final _Translations$app$en app = _Translations$app$en._(_root);
	@override late final _Translations$common$en common = _Translations$common$en._(_root);
	@override late final _Translations$tabs$en tabs = _Translations$tabs$en._(_root);
	@override late final _Translations$start$en start = _Translations$start$en._(_root);
	@override late final _Translations$map$en map = _Translations$map$en._(_root);
	@override late final _Translations$spotlight$en spotlight = _Translations$spotlight$en._(_root);
	@override late final _Translations$record$en record = _Translations$record$en._(_root);
	@override late final _Translations$stats$en stats = _Translations$stats$en._(_root);
	@override late final _Translations$settings$en settings = _Translations$settings$en._(_root);
	@override late final _Translations$search$en search = _Translations$search$en._(_root);
	@override late final _Translations$session$en session = _Translations$session$en._(_root);
	@override late final _Translations$data$en data = _Translations$data$en._(_root);
	@override late final _Translations$importing$en importing = _Translations$importing$en._(_root);
	@override late final _Translations$ticket$en ticket = _Translations$ticket$en._(_root);
	@override late final _Translations$sources$en sources = _Translations$sources$en._(_root);
	@override late final _Translations$editRide$en editRide = _Translations$editRide$en._(_root);
	@override late final _Translations$split$en split = _Translations$split$en._(_root);
	@override late final _Translations$lineDetail$en lineDetail = _Translations$lineDetail$en._(_root);
	@override late final _Translations$service$en service = _Translations$service$en._(_root);
	@override late final _Translations$train$en train = _Translations$train$en._(_root);
	@override late final _Translations$confirmDelete$en confirmDelete = _Translations$confirmDelete$en._(_root);
	@override late final _Translations$deleted$en deleted = _Translations$deleted$en._(_root);
	@override late final _Translations$complete$en complete = _Translations$complete$en._(_root);
	@override late final _Translations$collection$en collection = _Translations$collection$en._(_root);
	@override late final _Translations$visits$en visits = _Translations$visits$en._(_root);
	@override late final _Translations$remaining$en remaining = _Translations$remaining$en._(_root);
	@override late final _Translations$news$en news = _Translations$news$en._(_root);
	@override late final _Translations$transferKind$en transferKind = _Translations$transferKind$en._(_root);
	@override late final _Translations$journey$en journey = _Translations$journey$en._(_root);
	@override late final _Translations$years$en years = _Translations$years$en._(_root);
	@override late final _Translations$trip$en trip = _Translations$trip$en._(_root);
	@override late final _Translations$mapSheet$en mapSheet = _Translations$mapSheet$en._(_root);
	@override List<String> get countryNames => [
		'Russia',
		'South Korea',
		'North Korea',
		'China',
		'Taiwan',
		'Philippines',
	];
	@override List<String> get prefNames => [
		'Hokkaido',
		'Aomori',
		'Iwate',
		'Miyagi',
		'Akita',
		'Yamagata',
		'Fukushima',
		'Ibaraki',
		'Tochigi',
		'Gunma',
		'Saitama',
		'Chiba',
		'Tokyo',
		'Kanagawa',
		'Niigata',
		'Toyama',
		'Ishikawa',
		'Fukui',
		'Yamanashi',
		'Nagano',
		'Gifu',
		'Shizuoka',
		'Aichi',
		'Mie',
		'Shiga',
		'Kyoto',
		'Osaka',
		'Hyogo',
		'Nara',
		'Wakayama',
		'Tottori',
		'Shimane',
		'Okayama',
		'Hiroshima',
		'Yamaguchi',
		'Tokushima',
		'Kagawa',
		'Ehime',
		'Kochi',
		'Fukuoka',
		'Saga',
		'Nagasaki',
		'Kumamoto',
		'Oita',
		'Miyazaki',
		'Kagoshima',
		'Okinawa',
	];
	@override late final _Translations$date$en date = _Translations$date$en._(_root);
	@override late final _Translations$pack$en pack = _Translations$pack$en._(_root);
	@override late final _Translations$planned$en planned = _Translations$planned$en._(_root);
	@override late final _Translations$station$en station = _Translations$station$en._(_root);
}

// Path: app
class _Translations$app$en implements Translations$app$ko {
	_Translations$app$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get name => 'noriori';
	@override String get loadFailed => 'Couldn\'t load';
	@override String get reopen => 'Couldn\'t load. Reopen the app';
}

// Path: common
class _Translations$common$en implements Translations$common$ko {
	_Translations$common$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get jr => 'JR';
	@override String get nonJr => 'Non-JR';
	@override String get unnamed => 'No name';
}

// Path: tabs
class _Translations$tabs$en implements Translations$tabs$ko {
	_Translations$tabs$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get map => 'Map';
	@override String get record => 'Log';
	@override String get stats => 'Stats';
	@override String get settings => 'Settings';
}

// Path: start
class _Translations$start$en implements Translations$start$ko {
	_Translations$start$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get loading => 'Getting ready';
	@override String get updateTitle => 'App update needed';
	@override String get updateBody => 'Rides saved by a newer app. They\'re safe';
	@override String get retryTitle => 'Couldn\'t open your rides';
	@override String get retryBody => 'Your rides are safe. Try again in a moment';
	@override String get retryHint => 'If it keeps failing, check for an app update';
	@override String get restoreTitle => 'Ride data corrupted';
	@override String get restoreBody => 'The corrupted file is kept. Restore from a backup';
	@override String get retry => 'Try again';
	@override String get noSpaceTitle => 'Not enough storage';
	@override String get noSpaceBody => 'Your rides are safe. Free up space and try again';
	@override String get restoreAction => 'Restore';
	@override String get details => 'Details';
	@override String errorCode({required Object code}) => 'Code ${code}';
	@override String get rescue => 'Export ride file';
	@override String get rescueHint => 'Shares your rides as one file to restore on another device or after reinstalling';
	@override String get rescueOriginalHint => 'Shares the original ride files as they are';
	@override String get rescued => 'Ride file exported';
	@override String get rescuedOriginal => 'Original ride files exported';
	@override String get rescuedRaw => 'Couldn\'t read it as a backup. Exported the original file';
	@override String get rescueNone => 'No ride file to export';
	@override String get rescueFailed => 'Couldn\'t export the ride file';
}

// Path: map
class _Translations$map$en implements Translations$map$ko {
	_Translations$map$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get soloOff => 'Show all lines';
	@override String get add => 'Add ride';
	@override String get search => 'Search lines and stations';
	@override String get closed => 'Closed lines';
	@override String get names => 'Station names';
	@override String get wholeJapan => 'Show all of Japan';
	@override String get mapStyle => 'Map style';
	@override String get mapStylePlain => 'Plain';
	@override String get mapStylePlainDesc => 'Prefecture borders only';
	@override String get mapStyleStandard => 'Standard';
	@override String get mapStyleStandardDesc => 'Roads, buildings, place names';
	@override String get mapStyleTerrain => 'Terrain';
	@override String get mapStyleTerrainDesc => 'Standard plus mountains, forests, rivers';
	@override String get firstRide => 'Log your first ride';
	@override String get firstRideHint => 'Pick a line and tap 2 stations';
	@override String left({required Object km}) => '${km} km to go';
	@override String get continueTitle => 'Continue riding';
	@override String get sheetHandle => 'Show all lines in progress';
	@override String get year => 'Year';
	@override String get yearHint => 'Only sections ridden by that year';
	@override String get heat => 'Prefectures';
	@override String get legend => 'Legend';
	@override String get compass => 'Compass';
	@override String get about => 'About this map';
	@override String get legendLines => 'Lines';
	@override String get legendStations => 'Stations';
	@override String get legendOther => 'Other';
	@override String get legendOff => 'Off';
	@override String get legendRiddenJr => 'Ridden · JR/JNR';
	@override String get legendRiddenOther => 'Ridden · Non-JR';
	@override String get legendUnridden => 'Not ridden';
	@override String get legendPassed => 'Passed through';
	@override String get legendStepped => 'Got on/off or visited';
	@override String get legendTransfer => 'Transfer station';
	@override String get legendMixed => 'JR & Non-JR';
	@override String get legendClosedRidden => 'Closed · ridden';
	@override String get legendClosedUnridden => 'Closed · not ridden';
	@override String get legendClosedUnknown => 'Closed · route unknown';
	@override String get legendHeat => 'Prefecture ridden share';
	@override late final _Translations$map$chip$en chip = _Translations$map$chip$en._(_root);
	@override String completion({required Object percent}) => 'Completion ${percent}';
}

// Path: spotlight
class _Translations$spotlight$en implements Translations$spotlight$ko {
	_Translations$spotlight$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get mode => 'Line colors · rides hidden';
	@override String get close => 'Close line-color map';
	@override String get fit => 'Fit route';
	@override String mapFrom({required Object station}) => 'Show on map from ${station}';
	@override String mapOf({required Object name}) => 'Show ${name} on map';
	@override String get stop => 'Stop';
	@override String get pass => 'Pass';
	@override String get anchor => 'Reference station';
	@override String get outside => 'Off route';
	@override String get unknown => 'Stops unverified';
	@override String get noPosition => 'Location unknown';
	@override String asOf({required Object year}) => 'As of ${year}';
	@override String refocus({required Object name}) => 'Center map on ${name}';
	@override String get linesOpen => 'Expand lines';
	@override String get linesClose => 'Collapse lines';
	@override String get legendPartial => 'Some trains or directions stop';
	@override String get legendClosed => 'Closed section';
	@override String get legendAlt => 'Other branches';
	@override String stops({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: '${n} stop',
		other: '${n} stops',
	);
	@override String passes({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: '${n} passed',
		other: '${n} passed',
	);
	@override String stations({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: '${n} station',
		other: '${n} stations',
	);
	@override String lines({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: '${n} line',
		other: '${n} lines',
	);
}

// Path: record
class _Translations$record$en implements Translations$record$ko {
	_Translations$record$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String viaService({required Object name}) => 'Via ${name}';
	@override String get empty => 'No rides yet';
	@override String get emptyHint => 'Log your first ride from the line list or search';
	@override String get add => 'Add ride';
	@override String get dateUnknown => 'Date unknown';
	@override late final _Translations$record$status$en status = _Translations$record$status$en._(_root);
	@override String get deleted => 'Ride deleted';
	@override String deletedCount({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: '${n} ride deleted',
		other: '${n} rides deleted',
	);
	@override String get undo => 'Undo';
	@override String get delete => 'Delete';
	@override String km({required Object km}) => '${km} km';
	@override late final _Translations$record$view$en view = _Translations$record$view$en._(_root);
	@override late final _Translations$record$era$en era = _Translations$record$era$en._(_root);
	@override late final _Translations$record$category$en category = _Translations$record$category$en._(_root);
	@override String get title => 'Log';
	@override String get currentLabel => 'Current network';
	@override String get closedLabel => 'Closed sections';
	@override String of({required Object km}) => 'of ${km} km';
	@override String lineCount({required Object num, required Object den}) => '${num} / ${den} lines';
	@override String completeCount({required Object num}) => '${num} completed';
	@override late final _Translations$record$filter$en filter = _Translations$record$filter$en._(_root);
	@override String lineSub({required Object era, required Object num, required Object den, required Object percent}) => '${era} · ${num} / ${den} km · ${percent}';
	@override String get filterEmpty => 'No matching lines';
	@override String picked({required Object count}) => '${count} selected';
	@override String get pickAll => 'Select all';
	@override String deleteRide({required Object from, required Object to}) => 'Delete: ${from}→${to}';
	@override String boarded({required Object name}) => 'Boarded at ${name}';
	@override String gotOff({required Object name}) => 'Got off at ${name}';
	@override String passedAt({required Object name}) => 'Passed ${name}';
	@override String get sourceNoritsubushi => 'Noritsubushi';
	@override String get sourceImported => 'Imported';
	@override String transfers({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: '${n} transfer',
		other: '${n} transfers',
	);
	@override String get roleAlighted => 'Alighted';
	@override String get rolePassed => 'Passed';
	@override String connectedRides({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: '${n} connected ride',
		other: '${n} connected rides',
	);
	@override String get search => 'Search rides';
	@override String get searchHint => 'Line or station';
	@override String get searchClose => 'Close search';
	@override String get filterButton => 'Filter';
	@override String get filterActive => 'Filter on';
	@override String get sortButton => 'Sort';
	@override String get sortActive => 'Sort changed';
	@override String get filterTitle => 'Filter';
	@override String get matchScope => 'Search in';
	@override String get matchFrom => 'Boarding station';
	@override String get matchTo => 'Alighting station';
	@override String get matchVia => 'Stations en route';
	@override String get lines => 'Lines';
	@override String get source => 'Source';
	@override String get sourceManual => 'Entered';
	@override String get sortTitle => 'Sort';
	@override String get sortOrder => 'Order';
	@override String get descending => 'Descending';
	@override String get ascending => 'Ascending';
	@override String get sortBy => 'Sort by';
	@override String get byRideDate => 'Ride date';
	@override String get byDistance => 'Distance (km)';
	@override String get byAdded => 'Date added';
	@override String get byUpdated => 'Date edited';
	@override String get reset => 'Reset';
	@override String get cancel => 'Cancel';
	@override String get apply => 'OK';
	@override String get noMatch => 'No matching rides';
	@override String get resetFilter => 'Reset filter';
	@override String lineRides({required Object n}) => 'Rides on this line · ${n}';
	@override String get showRides => 'View rides';
	@override String visitEdit({required Object name}) => 'Edit visit date: ${name}';
	@override String visitDelete({required Object name}) => 'Delete: ${name}';
	@override String journeyVia({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: 'via ${n} line',
		other: 'via ${n} lines',
	);
	@override String journeyMatched({required Object k, required Object n}) => '${k}/${n} legs';
	@override String get journeyCheck => 'Needs check';
	@override String journeyEdit({required Object from, required Object to}) => 'Edit connected rides: ${from}→${to}';
	@override String journeyDelete({required Object from, required Object to}) => 'Delete connected rides: ${from}→${to}';
	@override String journeyDeleted({required Object n}) => '${n} connected rides deleted';
	@override String get journeyGapDeleted => 'Middle ride deleted · connection broken';
	@override String journeyPart({required Object i, required Object n}) => '${i} of ${n}';
	@override String get journeyDateSome => 'some unknown';
	@override String get searchHit => 'Search match';
	@override String get expand => 'Expand';
	@override String get collapse => 'Collapse';
}

// Path: stats
class _Translations$stats$en implements Translations$stats$ko {
	_Translations$stats$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String totalRidden({required Object km}) => 'Total distance ridden: ${km} km';
	@override String get empty => 'Add a ride to see your completion rate';
	@override String get current => 'Current';
	@override String get allTime => 'All time';
	@override String ridden({required Object num, required Object den}) => '${num} / ${den} km';
	@override String get operators => 'Operators';
	@override String get lines => 'Lines';
	@override String get title => 'Stats';
	@override String get year => 'Year';
	@override String get yearPick => 'Choose a year';
	@override String yearLabel({required Object year}) => '${year}';
	@override String rodeOf({required Object num, required Object den}) => '${num} / ${den} km';
	@override String month({required Object km}) => '+${km} km this month';
	@override late final _Translations$stats$kpi$en kpi = _Translations$stats$kpi$en._(_root);
	@override String get nearly => 'Almost complete';
	@override String left({required Object km}) => '${km} km to go';
	@override String get prefs => 'Prefectures';
	@override String get prefHint => '% ridden';
	@override String prefLabel({required Object name, required Object percent}) => '${name} ${percent}';
	@override String visited({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: '${n} station visited',
		other: '${n} stations visited',
	);
	@override String decade({required Object year}) => '${year}s';
	@override String undecided({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: '${n} section undetermined',
		other: '${n} sections undetermined',
	);
	@override String review({required num n, required Object km}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: 'Needs check: ${n} ride · ${km} km',
		other: 'Needs check: ${n} rides · ${km} km',
	);
	@override String badges({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: '${n} badge',
		other: '${n} badges',
	);
	@override String visitedClosed({required Object n}) => '${n} closed';
	@override String spokenRidden({required Object num, required Object den}) => '${num} of ${den} km';
	@override String spokenTotal({required Object den}) => '${den} km in total';
}

// Path: settings
class _Translations$settings$en implements Translations$settings$ko {
	_Translations$settings$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get version => 'App version';
	@override String get dataEdition => 'Data version';
	@override String packSummary({required Object stations, required Object lines}) => '${stations} stations · ${lines} lines';
	@override String get data => 'Backup and restore';
	@override String get licenses => 'Open source licenses';
	@override String get sources => 'Data sources';
	@override String get showClosed => 'Show closed stations and lines';
	@override String get showArchive => 'Include historic stations and lines';
	@override String get showBranches => 'Show lines at junctions';
	@override String get theme => 'Theme';
	@override String get themeLight => 'Light';
	@override String get themeDark => 'Dark';
	@override String get themeSystem => 'System';
	@override String get language => 'Language';
	@override String get carryover => 'Carry rides over when operators change';
	@override String get carryoverHint => 'When off, sections transferred from JR count as new lines';
	@override String get showClosedHint => 'Applies to Map and Log';
}

// Path: search
class _Translations$search$en implements Translations$search$ko {
	_Translations$search$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get showOnMap => 'Show on map';
	@override String get hint => 'Line, station or train';
	@override String get prompt => 'Search lines, stations and trains';
	@override String get none => 'No results';
	@override String get archive => 'View only';
	@override String formerly({required Object name}) => 'formerly ${name}';
	@override String get recent => 'Recent';
	@override String get clearRecent => 'Clear history';
	@override String get clearRecentConfirm => 'Clear all';
	@override String get recentCleared => 'History cleared';
	@override String get removeRecent => 'Remove from history';
	@override String get recentRemoved => 'Removed from history';
	@override String get stationIdleNow => 'No stop now';
	@override String get notRecordable => 'Not recordable';
}

// Path: session
class _Translations$session$en implements Translations$session$ko {
	_Translations$session$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String laps({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: '${n} lap',
		other: '${n} laps',
	);
	@override String get lapLess => 'Remove a lap';
	@override String get lapMore => 'Add a lap';
	@override String foldStops({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: '${n} stop',
		other: '${n} stops',
	);
	@override String away({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: '+${n} stop',
		other: '+${n} stops',
	);
	@override String get dateTitle => 'Ride date';
	@override String get visitDateTitle => 'Visit date';
	@override String get dateHint => '2015, 2015-03, 2015-03-14, 198X';
	@override String get dateUnknown => 'No date';
	@override String get dateUnknownHint => 'Date unknown: stations from all eras, connections as they last were';
	@override String get datePick => 'Pick from calendar';
	@override String get dateToday => 'Today';
	@override String get dateBad => 'Invalid date · e.g. 2015, 2015-03, 2015-03-14';
	@override String dateTooEarly({required Object year}) => '${year} or later';
	@override String get apply => 'Apply';
	@override String get cancel => 'Cancel';
	@override String get main => 'Main line';
	@override String get pickFrom => 'Pick the departure station';
	@override String get tempTag => 'Special';
	@override String get tempNotice => 'No regular passenger trains (special-train days only)';
	@override String get tempPickDay => 'Pick a special-train day';
	@override String get tempNoRun => 'No special train on this date. Pick a running day above';
	@override String get pickTo => 'Pick the arrival station';
	@override String get save => 'Save ride';
	@override String summary({required Object from, required Object to, required Object km}) => '${from} → ${to} · ${km} km';
	@override String get noPath => 'No route';
	@override late final _Translations$session$state$en state = _Translations$session$state$en._(_root);
	@override String savedAs({required Object line}) => 'Part of ${line} on that date';
	@override String movedTo({required Object name, required Object year}) => 'Moved to ${name} in ${year}';
	@override String handSince({required Object line, required Object date}) => '${line} from ${date}';
	@override String get handOpen => 'Open line ›';
	@override String get handNote => 'Saved to that line';
	@override String noticeSeasonSub({required Object from, required Object to}) => 'Usually runs ${from}–${to} · No service on this date';
	@override String noticeSeasonAnySub({required Object from, required Object to}) => 'Usually runs ${from}–${to}';
	@override String get chooseDirection => 'Choose direction';
	@override String directionKm({required Object km}) => '${km} km';
	@override String get chooseRelocation => 'Choose alignment';
	@override String relocationOption({required Object date, required Object km}) => 'As of ${date} · ${km} km';
	@override String get dontKnow => 'Not sure';
	@override String get today => 'Today';
	@override String get findStop => 'Find a station';
	@override String meta({required Object operator, required Object km}) => '${operator} · ${km}';
	@override String fresh({required Object km}) => 'New: ${km} km';
	@override String get noFresh => 'Already ridden';
	@override String change({required Object before, required Object after}) => '${before} → ${after}';
	@override String get nonePickable => 'No stations on this date. Change the date';
	@override String get maybeHint => 'Not confirmed open on this date';
	@override String get saveFailed => 'Couldn\'t save. No changes made';
	@override String spokenKm({required Object km}) => '${km} kilometers';
	@override String spokenTransfer({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: '${n} transfer',
		other: '${n} transfers',
	);
	@override String get spokenFrom => 'Selected as departure';
	@override String get spokenTo => 'Selected as arrival';
	@override String get showClosed => 'Closed stations';
	@override String get showArchive => 'Historic stations';
	@override String get clear => 'Clear';
	@override String get lap => 'One full loop';
	@override String stops({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: '${n} station',
		other: '${n} stations',
	);
	@override String closedSection({required Object year}) => '~${year} closed';
	@override String closedOffMap({required Object note}) => '${note} · not on map';
	@override String closedPartOffMap({required Object note, required Object parts}) => '${note} · ${parts} not on map';
	@override String stretch({required Object from, required Object to}) => '${from}–${to}';
	@override String openedSection({required Object year}) => 'Opens in ${year}';
	@override String archiveStop({required Object name, required Object year}) => '${name}: closed in ${year}, can\'t be logged';
	@override String archiveStopNow({required Object name, required Object year, required Object now}) => '${name}: closed in ${year}, can\'t be logged. Now ${now} station';
	@override String archiveStopNoYear({required Object name}) => '${name}: closed, can\'t be logged';
	@override String archiveStopNowNoYear({required Object name, required Object now}) => '${name}: closed, can\'t be logged. Now ${now} station';
	@override String archiveLine({required Object name}) => '${name}: historic line, can\'t be logged';
	@override String get from => 'From';
	@override String get to => 'To';
	@override String get whyClosed => 'Not open on this date';
	@override String get whyViewSignal => 'Signal or junction: no boarding or alighting';
	@override String get whyViewNoBoarding => 'This line doesn\'t stop here';
	@override String get whyViewStaff => 'No passenger service here';
	@override String get onlyDown => 'Down only';
	@override String get onlyUp => 'Up only';
	@override String get onlyOneWay => 'One way';
	@override String get spokenOnlyDown => 'Down trains only';
	@override String get spokenOnlyUp => 'Up trains only';
	@override String get spokenOnlyOneWay => 'Trains in one direction only';
	@override String stopDownTitle({required Object name}) => '${name}: down trains only';
	@override String stopUpTitle({required Object name}) => '${name}: up trains only';
	@override String stopOneWayTitle({required Object name}) => '${name}: one direction only';
	@override String towardOnly({required Object name}) => 'Boarding only toward ${name}';
	@override String get sectionTitle => 'One-way section';
	@override String get sectionDetail => 'No trains in this direction';
	@override String get aroundTitle => 'One-way loop';
	@override String aroundDetail({required Object km}) => 'Counted as ${km} km around the loop';
	@override String get reverse => 'Reverse direction';
	@override String get onlyAlight => 'Exit only';
	@override String get alightTitle => 'Alighting-only station';
	@override String get alightDetail => 'Arrival only';
	@override String get whySuspended => 'Suspended on this date';
	@override String bound({required Object names}) => 'For ${names}';
	@override String spokenClosed({required Object year}) => 'Closed in ${year}';
	@override String spokenSuspendedSince({required Object year}) => 'Suspended since ${year}';
	@override String get pastKari => 'temp.';
	@override String get pastRinji => 'seasonal';
	@override String get spokenPastKari => 'formerly a temporary stop';
	@override String get spokenPastRinji => 'formerly a seasonal station';
	@override String spokenBranch({required Object line, required Object next}) => '${line}, branch to ${next}';
	@override String reverseNow({required Object line}) => 'Reverses here, through to the ${line}';
	@override String reverseUsed({required Object line}) => 'Used to reverse here, through to the ${line}';
	@override String get spokenReverse => 'reverses direction';
	@override String leaving({required Object name}) => 'From ${name}';
	@override String progress({required Object num, required Object den, required Object percent}) => '${num} / ${den} km (${percent})';
	@override String get leaveTitle => 'Clear selection?';
	@override String get leaveBody => 'Switching lines clears the stations you picked';
	@override String get leave => 'Switch';
	@override String get unridableTitle => 'Not rideable on this date';
	@override String get unridableSave => 'Closed, not yet open, suspended or not stopping. Not saved';
	@override String get unridableDate => 'Closed, not yet open, suspended or not stopping. Date unchanged';
	@override String get unridableOk => 'OK';
	@override String get repick => 'Tap another station to start over';
	@override String get closedUnknown => 'Closed section';
	@override String get suspendedSection => 'Suspended';
	@override String get seasonSection => 'Seasonal line';
	@override String relocationOld({required Object km}) => 'Old alignment · ${km} km';
	@override String relocationNew({required Object km}) => 'New alignment · ${km} km';
	@override String get spokenOpen => 'open';
	@override String get spokenPassing => 'No boarding';
	@override String get spokenRidden => 'ridden';
	@override String get laneTerminus => 'terminus';
	@override String spokenLaneNext({required Object line, required Object next}) => '${line}, continues to ${next}';
	@override String spokenSince({required Object year}) => 'In service from ${year}';
	@override String get spokenNotOpen => 'Not open yet';
	@override String spokenBranchNoEnd({required Object line}) => '${line}, branch';
	@override String get swapEndpoints => 'Swap ends';
	@override String get lastTrainDay => 'Previous day (last train)';
}

// Path: data
class _Translations$data$en implements Translations$data$ko {
	_Translations$data$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get osBackupLarge => 'Over 20 MB: may not fit in Android cloud backup. Choose a backup folder';
	@override String get title => 'Backup and restore';
	@override String get folder => 'Backup folder';
	@override String get folderHint => 'Choose a location that stays after uninstall';
	@override String get folderNone => 'Not set';
	@override String get insideApp => 'Deleted with the app. Choose another folder';
	@override String get lastBackup => 'Last backup';
	@override String get never => 'Never';
	@override String get lastFailed => 'Last backup failed';
	@override String get backupNow => 'Back up now';
	@override String get backupDone => 'Backed up';
	@override String get backupCurrent => 'Nothing new to back up';
	@override String get restore => 'Restore';
	@override String get restoreHint => 'Merges a backup into your rides. For duplicates, the latest edit is kept';
	@override String get noFiles => 'No backup files';
	@override String fileRows({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: '${n} ride',
		other: '${n} rides',
	);
	@override String get fileTooNew => 'App update needed';
	@override String get fileUnreadable => 'Unreadable file';
	@override String get refused => 'Can\'t be restored';
	@override String get exportQuarantined => 'Export the corrupted file';
	@override String get exportHint => 'Saves a copy to the backup folder';
	@override String exported({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: 'Exported ${n} file',
		other: 'Exported ${n} files',
	);
	@override String get finish => 'Finish and open app';
	@override late final _Translations$data$notice$en notice = _Translations$data$notice$en._(_root);
	@override String get exportCompat => 'Export CSV (Noritsubushi format)';
	@override String get exportCompatHint => 'Same format as Noritsubushi';
	@override String get exportFull => 'Export CSV (full)';
	@override String get exportFullHint => 'Includes routes and dates';
	@override String exportedUtf8({required Object name}) => 'Saved as UTF-8 because some characters aren\'t supported in Shift-JIS: ${name}';
	@override String get exportFailed => 'Export failed';
	@override String get exportBackup => 'Export backup file';
	@override String get exportBackupHint => 'All rides in a single file';
	@override String get exportBackupContains => 'Before sharing: a backup file includes notes, deleted rides, imported CSV rows and file names, and a device identifier';
	@override String get restoreFile => 'Restore from a file';
	@override String get restoreFileHint => 'Choose an exported backup file';
	@override late final _Translations$data$preview$en preview = _Translations$data$preview$en._(_root);
	@override String get unsaved => 'Couldn\'t save the pre-merge copy. Nothing changed';
	@override String get reverted => 'Reverted';
	@override String get snapshots => 'Before merge';
	@override String snapshotsHint({required Object days}) => 'Kept for ${days} days';
	@override String get snapshotRevert => 'Revert to this';
	@override String get delete => 'Delete';
	@override String get deleteTitle => 'Delete permanently';
	@override String deleteBody({required Object name}) => '${name}. Can\'t be undone';
	@override String get salvage => 'Recover rides from this file';
	@override String get salvageHint => 'Merges the rides that can still be read';
	@override String salvaged({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: 'Recovered ${n} ride',
		other: 'Recovered ${n} rides',
	);
	@override String get salvageUnreadable => 'Some records unreadable';
	@override String get salvageNone => 'Nothing to recover';
	@override String get closedCopies => 'Kept corrupted files';
	@override String closedCopiesHint({required Object days}) => 'Kept for ${days} days after closing';
	@override String get salvageShort => 'Recover';
	@override String get exportShort => 'Export';
	@override String get exportShareHint => 'To send to someone else, use Export CSV (full)';
	@override String get restoreFailed => 'Couldn\'t restore. No changes made';
	@override String get deleteFailed => 'Couldn\'t delete';
}

// Path: importing
class _Translations$importing$en implements Translations$importing$ko {
	_Translations$importing$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get title => 'Import from Noritsubushi';
	@override String get entryHint => 'Adds a downloaded CSV to your rides';
	@override String get hint => 'Choose the CSV from the bottom of Noritsubushi\'s record editing page. Plain or with comments';
	@override String get choose => 'Choose file';
	@override String refused({required Object name}) => 'Not a Noritsubushi CSV: ${name}. Choose another file';
	@override String get failed => 'Import failed. No changes made';
	@override String get undone => 'Undone. Removed rides can be picked on the next import';
	@override String get file => 'File';
	@override String get fresh => 'New rides';
	@override String rows({required Object count}) => '${count}';
	@override String get distance => 'Total distance';
	@override String broken({required num n, required Object count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: '${count} row unreadable',
		other: '${count} rows unreadable',
	);
	@override String get brokenHint => 'Malformed, not imported';
	@override String kmDiffers({required num n, required Object count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: '${count} row differs in distance',
		other: '${count} rows differ in distance',
	);
	@override String get kmDiffersHint => 'File and app distances differ';
	@override String kmDiffersRow({required Object raw, required Object km}) => '${raw} → app ${km} km';
	@override String get nothing => 'No new rides to import';
	@override String confirm({required num n, required Object count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: 'Import ${count} ride',
		other: 'Import ${count} rides',
	);
	@override String done({required num n, required Object count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: 'Imported ${count} ride',
		other: 'Imported ${count} rides',
	);
	@override String undated({required num n, required Object count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: '${count} row added without a date',
		other: '${count} rows added without a date',
	);
	@override String get close => 'Close';
	@override String get undo => 'Undo';
	@override String fullHint({required Object count}) => 'Full noriori export. Adds only missing rides (${count} in the file)';
	@override String get alighted => 'Count both ends as stops';
	@override String get alightedHint => 'Off: ends are recorded as passing through';
	@override String get groupFresh => 'New rides';
	@override String get groupFreshHint => 'Added as is';
	@override String get groupDuplicate => 'Possible duplicates';
	@override String get groupDuplicateHint => 'Same line, section and date already recorded. Off by default';
	@override String get groupMissed => 'Rows with no match';
	@override String get groupMissedHint => 'Tap to pick the line and stations. Otherwise not counted toward completion';
	@override String get groupDeleted => 'Deleted rides';
	@override String get groupDeletedHint => 'Picking restores them. Off by default';
	@override String get groupExisting => 'Already in your rides';
	@override String get groupExistingHint => 'Imported before. Skipped';
	@override String duplicateOf({required Object what}) => 'Existing: ${what}';
	@override String get manualBadge => 'Picked';
	@override String get manualClear => 'Clear';
	@override String get manualPick => 'Pick manually';
	@override String get manualTitle => 'Pick line and stations';
	@override String get manualOriginal => 'Original row';
	@override String get missLine => 'No line';
	@override String get missStation => 'No station';
	@override String get missPath => 'No route';
	@override String get stepLine => 'Line';
	@override String get stepFrom => 'From';
	@override String get stepTo => 'To';
	@override String get candidates => 'Suggestions';
	@override String get searchHint => 'Search lines';
	@override String get noLines => 'No matching lines';
	@override String get allEras => 'Show stations from all eras';
	@override String get allErasHint => 'If the date is wrong or the station is gone';
	@override String get manualConfirm => 'Use this section';
	@override String get manualNoPath => 'Not connected on this line';
	@override String get manualNone => 'No section picked';
	@override String alightDone({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: 'Updated ${n} ride',
		other: 'Updated ${n} rides',
	);
	@override String get filesAlight => 'Ends as stops';
	@override String get filesAlightNone => 'Nothing to change';
	@override String get manualMissing => 'Import row not found';
}

// Path: ticket
class _Translations$ticket$en implements Translations$ticket$ko {
	_Translations$ticket$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get completeStamp => '完乗';
	@override String get rideStamp => '乗車';
	@override String get plannedStamp => '予定';
	@override String get undo => 'Undo';
	@override String get noDate => 'Date unknown';
	@override String get allTime => 'All time';
	@override String get close => 'Close';
}

// Path: sources
class _Translations$sources$en implements Translations$sources$ko {
	_Translations$sources$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get title => 'Data sources';
	@override String get intro => 'Facts such as names, distances and dates come from several sources. noriori data: CC BY-SA 4.0. Track shapes follow each source\'s terms; only the OSM track file is ODbL 1.0';
	@override late final _Translations$sources$n02$en n02 = _Translations$sources$n02$en._(_root);
	@override late final _Translations$sources$n05$en n05 = _Translations$sources$n05$en._(_root);
	@override late final _Translations$sources$n03$en n03 = _Translations$sources$n03$en._(_root);
	@override late final _Translations$sources$naturalEarth$en naturalEarth = _Translations$sources$naturalEarth$en._(_root);
	@override late final _Translations$sources$gsi$en gsi = _Translations$sources$gsi$en._(_root);
	@override late final _Translations$sources$stationDatabase$en stationDatabase = _Translations$sources$stationDatabase$en._(_root);
	@override late final _Translations$sources$wikipedia$en wikipedia = _Translations$sources$wikipedia$en._(_root);
	@override late final _Translations$sources$wikidata$en wikidata = _Translations$sources$wikidata$en._(_root);
	@override late final _Translations$sources$namuwiki$en namuwiki = _Translations$sources$namuwiki$en._(_root);
	@override late final _Translations$sources$noritsubushi$en noritsubushi = _Translations$sources$noritsubushi$en._(_root);
	@override late final _Translations$sources$others$en others = _Translations$sources$others$en._(_root);
	@override late final _Translations$sources$terrainTiles$en terrainTiles = _Translations$sources$terrainTiles$en._(_root);
	@override late final _Translations$sources$openFreeMap$en openFreeMap = _Translations$sources$openFreeMap$en._(_root);
	@override late final _Translations$sources$openStreetMap$en openStreetMap = _Translations$sources$openStreetMap$en._(_root);
	@override late final _Translations$sources$noto$en noto = _Translations$sources$noto$en._(_root);
}

// Path: editRide
class _Translations$editRide$en implements Translations$editRide$ko {
	_Translations$editRide$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get saved => 'Saved';
	@override String get transfers => 'Transfer stations';
	@override String get transfersHint => 'Pick the stations where you transferred';
	@override String get title => 'Edit ride';
	@override String get missing => 'Ride not found';
	@override String get date => 'Ride date';
	@override String get times => 'Departure and arrival times';
	@override String get train => 'Train name';
	@override String get car => 'Trainset';
	@override String get note => 'Note';
	@override String get fromAlighted => 'Boarded at the departure station';
	@override String get toAlighted => 'Got off at the arrival station';
	@override String get endClosed => 'No boarding or alighting on this date';
	@override String get save => 'Save';
	@override String get delete => 'Delete';
	@override String get unridable => 'Closed, not yet open, suspended or not stopping. No changes made';
	@override String get failed => 'Couldn\'t save. No changes made';
	@override String get route => 'Route';
	@override String get routeEdit => 'Change route';
	@override String get changed => 'Changed';
	@override String get reset => 'Revert';
	@override String get apply => 'Apply';
	@override String get changeLine => 'Change line';
	@override String get reselectTo => 'Pick arrival station again';
	@override String get needsCheck => 'Needs check';
	@override String get multiLineLocked => 'Multi-line ride · Route locked';
	@override String get serviceLocked => 'Through-service ride · Route locked';
	@override String get unridableHere => 'Not rideable on this date';
	@override String get discardTitle => 'Unsaved changes';
	@override String get discardBody => 'Leaving discards your changes';
	@override String get discard => 'Discard';
	@override String get keepEditing => 'Keep editing';
	@override String get split => 'Split ride';
	@override String get saveBeforeSplit => 'Save first';
	@override String get serviceRepick => 'Repick by service';
	@override String journeyHeader({required Object i, required Object n}) => 'Connected ride ${i}/${n}';
	@override String get journeyOpen => 'Edit all';
	@override String get journeyLocked => 'Part of connected rides · change in Edit all';
	@override String get journeyInnerEnd => 'Inner end: change in Edit all';
	@override String get journeyDate => 'Date of all connected rides';
}

// Path: split
class _Translations$split$en implements Translations$split$ko {
	_Translations$split$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get title => 'Split ride';
	@override String pieces({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: '${n} ride',
		other: '${n} rides',
	);
	@override String alightedAdded({required Object n}) => 'Got off +${n}';
	@override String get copied => 'Notes, train and other fields copied to every ride';
	@override String get lineBoundaries => 'Line changes';
	@override String get transfers => 'Transfers';
	@override String hiddenSkipped({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: '${n} junction excluded',
		other: '${n} junctions excluded',
	);
	@override String get alightAtCuts => 'Got off at split stations';
	@override String apply({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: 'Split into ${n}',
		other: 'Split into ${n}',
	);
	@override String get applyNone => 'Split';
	@override String done({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: 'Split into ${n} ride',
		other: 'Split into ${n} rides',
	);
	@override String occurrence({required Object n}) => 'visit ${n}';
	@override String get cutHere => 'Split here';
	@override String get cutOn => 'Split';
	@override String get pickHint => 'Pick stations to split at';
	@override String get whyNoStop => 'Trains this way don\'t stop here';
	@override String get whyChangesPath => 'Splitting would change the route';
	@override String get failed => 'Couldn\'t split';
}

// Path: lineDetail
class _Translations$lineDetail$en implements Translations$lineDetail$ko {
	_Translations$lineDetail$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get soloMap => 'Show only this line on the map';
	@override String get current => 'Current';
	@override String get allTime => 'All time';
	@override String km({required Object num, required Object den}) => '${num} / ${den} km';
	@override String get completeCurrent => 'Completed (current)';
	@override String get selfScore => 'Not in your totals. Progress is for this line alone';
	@override String get selfScoreRoute => 'Not in your totals. Progress is for this branch alone';
	@override String get open => 'Line details';
	@override String get record => 'Log a ride on this line';
	@override String get clear => 'Clear all rides on this line';
	@override String get hint => 'Tap a section: ridden or not · Long-press and drag: several sections · Tap a station dot: visited or not · Tap a station name: station details';
	@override String sectionRidden({required Object from, required Object to}) => '${from} to ${to}, ridden. Tap to clear';
	@override String sectionOpen({required Object from, required Object to}) => '${from} to ${to}, not ridden. Tap to mark as ridden';
	@override String stopNode({required Object name}) => 'Mark visit at ${name}';
	@override String turnedOff({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: 'Updated ${n} ride',
		other: 'Updated ${n} rides',
	);
	@override String get turnedOn => 'Marked as ridden';
	@override String get restored => 'Ride restored';
	@override String get blockedHidden => 'Would split at a non-station. Edit the ride instead';
	@override String get blockedPath => 'Would change the ride\'s route or date. Edit the ride instead';
	@override String get blockedNoStop => 'Would split where trains don\'t stop. Edit the ride instead';
	@override String get blockedOn => 'Can\'t be marked here. Log it from the station picker';
	@override String get visitAdded => 'Marked as visited';
	@override String get visitRemoved => 'Visit removed';
	@override String get visitByRide => 'From a ride. Edit that ride to change it';
	@override String get undo => 'Undo';
	@override String joinsTo({required Object name}) => '${name} →';
	@override String get visitDated => 'Visit date changed';
	@override String get missing => 'Line not found';
}

// Path: service
class _Translations$service$en implements Translations$service$ko {
	_Translations$service$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get kind => 'Service';
	@override String get none => 'Not running on this date';
	@override String get failed => 'Can\'t be logged. Check the date';
}

// Path: train
class _Translations$train$en implements Translations$train$ko {
	_Translations$train$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get kind => 'Named train';
	@override late final _Translations$train$kinds$en kinds = _Translations$train$kinds$en._(_root);
	@override String get stopsUnknown => 'Stops unconfirmed · all stations shown';
	@override String get partial => 'Some trains';
	@override String get boardOnly => 'Board only';
	@override String get alightOnly => 'Exit only';
	@override String get cannotAlight => 'Board only · not a destination';
	@override String get cannotBoard => 'Exit only · not an origin';
	@override String get noWay => 'No stop in this direction';
	@override String get fullRoute => 'Full route';
	@override String get chooseRoute => 'Choose route';
	@override String via({required Object name}) => 'via ${name}';
	@override String get elsewhere => 'Other stations · log several lines at once';
	@override String missedLine({required Object line, required Object km}) => '${line} ${km} km';
	@override String missed({required Object lines}) => 'Not ridden: ${lines}';
	@override String get oneLine => '1 line';
	@override String through({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		other: '${n} lines · same train',
	);
	@override String get maybeRunning => 'Service that day unconfirmed';
	@override String get beforeConfirmed => 'Before confirmed dates';
	@override String get none => 'Not rideable that day';
	@override String get atStation => 'Trains stopping here';
	@override String all({required Object n}) => 'All ${n}';
	@override String onLine({required Object n}) => 'Trains on this line · ${n}';
	@override String get onLineTitle => 'Trains on this line';
	@override String get pickTitle => 'Train for this section';
	@override String get unset => 'Not set';
	@override String samePath({required Object km}) => 'Same route · ${km} km';
	@override String otherPath({required Object km, required Object diff}) => 'Other route · ${km} km (${diff})';
	@override String get release => 'Remove train';
	@override String get addFailed => 'Couldn\'t add the train\'s route';
	@override String released({required Object name}) => 'Off the ${name} route · train label removed';
	@override String get beforeStart => 'Not started yet · can\'t save';
	@override String get betweenEditions => 'Not running then · can\'t save';
	@override String get afterEnd => 'Discontinued · can\'t save';
	@override String stopGone({required Object name}) => 'No stop at ${name} · choose again';
	@override String get pickAgain => 'Not reachable that day · choose again';
	@override String wayChanged({required Object via}) => 'Route changed · ${via}';
	@override String get wayGone => 'Route not available · choose again';
	@override String get routeLost => 'Saved route not found · choose again';
	@override String get holidays => 'Weekends & holidays';
	@override String get weekdays => 'Weekdays';
	@override String get someDays => 'Certain days';
	@override String get holidaysTag => 'Weekend/holiday';
	@override String get weekdaysTag => 'Weekdays';
	@override String get someDaysTag => 'Certain days';
	@override String labelOff({required Object name}) => '${name} label removed';
}

// Path: confirmDelete
class _Translations$confirmDelete$en implements Translations$confirmDelete$ko {
	_Translations$confirmDelete$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get ride => 'Delete ride?';
	@override String rides({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: 'Delete ${n} ride?',
		other: 'Delete ${n} rides?',
	);
	@override String get journey => 'Delete connected rides?';
	@override String get trip => 'Delete trip and rides?';
	@override String get visit => 'Delete visit?';
	@override String tripRides({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: 'Also deletes ${n} ride',
		other: 'Also deletes ${n} rides',
	);
	@override String get line => 'Delete rides on this line?';
	@override String lineTrimmed({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: '${n} of them: only the part on this line, the rest stays',
		other: '${n} of them: only the part on this line, the rest stays',
	);
	@override String get failed => 'Couldn\'t delete. No changes made';
}

// Path: deleted
class _Translations$deleted$en implements Translations$deleted$ko {
	_Translations$deleted$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get fileOldest => 'Earlier imports';
	@override String get title => 'Deleted rides';
	@override String get empty => 'No deleted rides';
	@override String keep({required Object days}) => 'Restorable for ${days} days after deletion';
	@override String get restore => 'Restore';
	@override String get restored => 'Ride restored';
	@override String fileRides({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: '${n} ride',
		other: '${n} rides',
	);
	@override String get fileDelete => 'Delete all';
	@override String fileDeleteTitle({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: 'Delete ${n} ride?',
		other: 'Delete ${n} rides?',
	);
	@override String fileDeleteBody({required Object file, required Object days}) => 'Deletes every ride imported from ${file}. Restore within ${days} days from Deleted rides in Settings';
	@override String get fileDeleteConfirm => 'Delete';
	@override String get fileDeleteCancel => 'Cancel';
	@override String fileDeleted({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: 'Deleted ${n} ride',
		other: 'Deleted ${n} rides',
	);
	@override String get restoredOutside => 'Restored as a separate ride';
}

// Path: complete
class _Translations$complete$en implements Translations$complete$ko {
	_Translations$complete$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get credit => 'Logged with noriori';
	@override String get share => 'Share';
	@override String get close => 'Close';
}

// Path: collection
class _Translations$collection$en implements Translations$collection$ko {
	_Translations$collection$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get title => 'Collection';
	@override String get lines => 'Lines';
	@override String get operators => 'Operators';
	@override String get prefs => 'Prefectures';
	@override String get stations => 'Stations';
	@override String stationGoal({required Object n}) => '${n} stations';
	@override String get empty => 'Nothing yet';
	@override String get closed => 'Closed';
	@override String get closedEmpty => 'No ridden sections have closed';
	@override String closedYear({required Object year}) => 'closed in ${year}';
	@override String get closedUnknown => 'Closing year unknown';
	@override String closedAfter({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: '${n} year after your ride',
		other: '${n} years after your ride',
	);
	@override String closedTotal({required num n, required Object km}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: '${n} section you can no longer ride · ${km} km',
		other: '${n} sections you can no longer ride · ${km} km',
	);
}

// Path: visits
class _Translations$visits$en implements Translations$visits$ko {
	_Translations$visits$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get title => 'Been there';
	@override String count({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: '${n} station',
		other: '${n} stations',
	);
	@override String split({required Object open, required Object closed}) => '${open} open · ${closed} closed';
	@override String prefs({required Object n}) => '${n} of 47 prefectures';
	@override String unknown({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: '${n} station with no prefecture',
		other: '${n} stations with no prefecture',
	);
	@override String get empty => 'No stations yet';
	@override String breakdown({required Object a, required Object b}) => '${a} got on/off · ${b} visits';
}

// Path: remaining
class _Translations$remaining$en implements Translations$remaining$ko {
	_Translations$remaining$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get title => 'Unridden sections';
	@override String get entry => 'See suggestions';
	@override String get shortest => 'Almost complete';
	@override String get near => 'Nearby';
	@override String get operators => 'By operator';
	@override String get empty => 'No sections left';
	@override String get noneRidden => 'No lines ridden';
	@override String get noneStarted => 'No lines in progress';
	@override String get nearDenied => 'Location unavailable. Turn it on in Settings';
	@override String nearNone({required Object km}) => 'No unridden sections within ${km} km';
	@override String nearAway({required Object km}) => '${km} km away';
	@override String get openSettings => 'Open Settings';
	@override String get openLocation => 'Location settings';
	@override String get nearOff => 'Location services are off. Turn them on in Settings';
	@override String get nearFailed => 'Location not found. Weak signal';
}

// Path: news
class _Translations$news$en implements Translations$news$ko {
	_Translations$news$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get title => 'Network changes';
	@override String get history => 'Network changes';
	@override String keep({required Object days}) => 'Last ${days} days';
	@override String get ok => 'OK';
	@override String lineOpened({required Object line, required Object km}) => '${line}: ${km} km opened';
	@override String lineClosed({required Object line, required Object km}) => '${line}: ${km} km closed';
	@override String stationOpened({required Object station, required Object line}) => '${station} station opened (${line})';
	@override String stationClosed({required Object station, required Object line}) => '${station} station closed (${line})';
	@override String more({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: 'and ${n} more',
		other: 'and ${n} more',
	);
	@override String lineReopened({required Object line, required Object km}) => '${line}: ${km} km opened, no longer complete';
	@override String rideDistance({required Object line, required Object before, required Object after}) => '${line} ride: ${before} km → ${after} km';
	@override String rideReview({required Object line}) => 'Check your ${line} ride';
	@override String get recordChanges => 'Record changes';
	@override String get networkChanges => 'Network updates';
	@override String latest({required Object n}) => 'Latest ${n}';
}

// Path: transferKind
class _Translations$transferKind$en implements Translations$transferKind$ko {
	_Translations$transferKind$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get direct => 'Transfer';
	@override String get indirect => 'Cross-station transfer';
	@override String get walk => 'Walk transfer';
}

// Path: journey
class _Translations$journey$en implements Translations$journey$ko {
	_Translations$journey$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get title => 'Log several lines at once';
	@override String get hint => 'Pick 2 stations to log the route as a trip';
	@override String get from => 'From';
	@override String get to => 'To';
	@override String get swapEnds => 'Swap From and To';
	@override String get choose => 'Choose';
	@override String get none => 'No connecting route';
	@override String get stationHint => 'Station name';
	@override String saved({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: 'Saved ${n} ride',
		other: 'Saved ${n} rides',
	);
	@override String get roundTrip => 'Round trip';
	@override String roundTripKm({required Object km}) => 'Round trip ${km} km';
	@override String get wayBackOneWay => 'No return on this route · one-way section';
	@override String wayBackStop({required Object name}) => 'No return on this route · ${name}: one direction only';
	@override String get wayBackOther => 'No return on this route';
	@override String savedRoundTrip({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: 'Saved round trip · ${n} ride',
		other: 'Saved round trip · ${n} rides',
	);
	@override String get boundaryAlight => 'Transferred';
	@override String get boundaryThrough => 'Through service';
	@override String get boundaryPassed => 'Passed';
	@override String get boundaryLoading => 'Checking';
	@override String seamThrough({required Object date}) => 'Handed over ${date} · through';
	@override String get seamThroughUndated => 'Handed over · through';
	@override String seam({required Object date}) => 'Handed over ${date}';
	@override String get seamUndated => 'Handed over';
	@override String get noStopFrom => 'No line stops at origin that day';
	@override String get noStopTo => 'No line stops at destination that day';
	@override String suspendedMiss({required Object lines}) => '${lines} suspended that day';
	@override String detour({required Object lines}) => '${lines} suspended · detour';
	@override String get stationIdleDay => 'No stop that day';
	@override String get stationIdlePeriod => 'No stop in that period';
	@override String get stationIdleNow => 'No stop now';
	@override String linesMore({required Object n}) => '+${n}';
	@override String get route => 'Route';
	@override String get routesTitle => 'Routes';
	@override String get routesLoading => 'Finding other routes';
	@override String routeOf({required Object i, required Object n}) => '${i}/${n}';
	@override String changes({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: '${n} transfer',
		other: '${n} transfers',
	);
	@override String get changesNone => 'No transfers';
	@override String throughCount({required Object n}) => '${n} through';
	@override String get via => 'Via';
	@override String viaN({required Object n}) => 'Via ${n}';
	@override String get viaAdd => 'Add via station';
	@override String get viaRemove => 'Remove via station';
	@override String get viaChange => 'Transfer here';
	@override String get viaSame => 'Same as another stop';
	@override String get viaNone => 'No route via these stations';
	@override String get boundaryStop => 'Got off';
	@override String get boundaryVia => 'Via';
	@override String get boundaryStayed => 'Stayed on the train';
	@override String get figure => 'Route map';
	@override String get figureExpand => 'Expand';
	@override String get figureCollapse => 'Collapse';
	@override String get done => 'Done';
	@override String get comboChecking => 'Checking combined route';
	@override String get comboTitle => 'Combined route';
	@override String comboAdded({required Object n}) => 'Combined route added · Route ${n}';
	@override String comboFallback({required Object n}) => 'No combined route · Route ${n} instead';
	@override String alsoChanged({required Object ranges}) => '${ranges} also changed';
	@override String span({required Object a, required Object b}) => '${a}–${b}';
	@override String get listSep => ', ';
	@override String recordedAs({required Object line}) => 'Recorded as ${line}';
	@override String get autoService => 'Through route';
	@override String get pickService => 'Choose service';
	@override String get changeService => 'Change';
	@override String servicesCount({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: '${n} service',
		other: '${n} services',
	);
	@override String get serviceTitle => 'Services on this section';
	@override String get serviceNote => 'Display only · Recorded line unchanged';
	@override String serviceNone({required Object line}) => 'Not set · ${line}';
	@override String servicePasses({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: 'Passes ${n} station here',
		other: 'Passes ${n} stations here',
	);
	@override String serviceAlso({required Object range}) => 'Also covers ${range}';
	@override String get serviceMaybe => 'Dates uncertain';
	@override String serviceBundled({required Object range, required Object name}) => '${range} also set to ${name}';
	@override String get noneHint => 'No route chosen · Tap a route';
	@override String get noRoute => 'No route chosen';
	@override String otherRoutes({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: '${n} other route',
		other: '${n} other routes',
	);
	@override String sameAsFirst({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: 'Same as 1 · ${n} line',
		other: 'Same as 1 · ${n} lines',
	);
	@override String get linesShow => 'Show lines';
	@override String get linesHide => 'Hide lines';
	@override String viaStation({required Object name}) => 'via ${name}';
	@override String get viaHint => 'Not here? Add a via station';
	@override String get viaFull => 'Change via stations';
	@override String stops({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: '${n} stop',
		other: '${n} stops',
	);
	@override String linesCount({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: '${n} line',
		other: '${n} lines',
	);
	@override String candidate({required Object n}) => 'Route ${n}';
	@override String get stopBoard => 'Board';
	@override String get stopExit => 'Exit';
	@override String walkStart({required Object kind}) => '${kind} at start';
	@override String walkEnd({required Object kind}) => '${kind} at end';
	@override String get notRecorded => 'Not recorded';
	@override String get editTitle => 'Edit connected rides';
	@override String get editSave => 'Save';
	@override String get storedRoute => 'Saved route';
	@override String get storedRestore => 'Back to saved route';
	@override String get datesDiffer => 'Dates differ · editing sets one date';
	@override String get serviceCleared => 'Service not running that day · cleared';
	@override String memoLoss({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: '${n} ride with notes will be deleted · kept in Deleted rides for 30 days',
		other: '${n} rides with notes will be deleted · kept in Deleted rides for 30 days',
	);
	@override String get memoMoved => 'Notes move to a changed ride';
	@override String get editConfirm => 'Before saving';
	@override String get editDelete => 'Delete connected rides';
	@override String get editSaved => 'Connected rides updated';
	@override String get editStale => 'Rides changed meanwhile · reopen to edit';
	@override String get overlapHint => 'Needs check · pick a route to tidy up';
	@override String dateLines({required Object from, required Object to}) => 'Lines changed: ${from} → ${to}';
	@override String dateLinesNow({required Object lines}) => 'Lines changed: ${lines}';
	@override String dateTransferLost({required Object stations}) => 'Transfer mark removed: ${stations}';
	@override String dateTransferForced({required Object stations}) => 'Transfer required: ${stations}';
	@override String get splitMerged => 'Split rides merge into one per line';
	@override String get gapNote => 'Gap in the route · pick a route to connect';
	@override String get pairNote => 'Boarding differs between rides · saving matches them';
}

// Path: years
class _Translations$years$en implements Translations$years$ko {
	_Translations$years$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get title => 'By year';
	@override String get activity => 'Activity';
	@override String get distance => 'Distance';
	@override String get count => 'Rides';
	@override String get fresh => 'New sections';
	@override String get busiest => 'Busiest year';
	@override String get undated => 'No date';
	@override String get undatedHint => 'Not in the chart or calendar';
	@override String get empty => 'No dated rides yet';
	@override String get activityHint => 'Darker days had more rides';
	@override String get noRides => 'No rides';
	@override String rides({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: '${n} ride',
		other: '${n} rides',
	);
	@override List<String> get monthHead => [
		'Jan',
		'Feb',
		'Mar',
		'Apr',
		'May',
		'Jun',
		'Jul',
		'Aug',
		'Sep',
		'Oct',
		'Nov',
		'Dec',
	];
	@override List<String> get weekHead => [
		'Mon',
		'Wed',
		'Fri',
	];
}

// Path: trip
class _Translations$trip$en implements Translations$trip$ko {
	_Translations$trip$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get make => 'Group into a trip';
	@override String get nameTitle => 'Trip name';
	@override String get nameHint => 'Kansai trip';
	@override String get save => 'Save';
	@override String get rename => 'Rename';
	@override String get dissolve => 'Ungroup trip';
	@override String get dissolveHint => 'Removes the group. Rides stay';
	@override String get dissolved => 'Trip ungrouped';
	@override String get made => 'Grouped into a trip';
	@override String get empty => 'No trips yet';
	@override String get emptyHint => 'Long-press rides to group them into a trip';
	@override String rides({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: '${n} ride',
		other: '${n} rides',
	);
	@override String get delete => 'Delete trip and rides';
	@override String get deleted => 'Trip and rides deleted';
	@override String get missing => 'Trip not found';
}

// Path: mapSheet
class _Translations$mapSheet$en implements Translations$mapSheet$ko {
	_Translations$mapSheet$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get beyond => 'Closed section beyond this station';
	@override String get unlocated => 'Exact location unknown';
	@override String rideCount({required Object count}) => 'Your rides: ${count}';
	@override String get viewSection => 'View section';
	@override String get unmapped => 'Not on map';
	@override String get visited => 'I\'ve been to this station';
	@override String get visitedHint => 'Not counted toward completion. Fills the dot only';
	@override String visitedTone({required Object tone}) => 'I\'ve been to this station · ${tone}';
	@override String get noVisits => 'No visits yet · Tap a station on the map or line detail to add';
	@override String get pickerLabel => 'Lines through this spot';
	@override String get partlyClosed => 'Closed here';
	@override String get closed => 'Closed line';
	@override String lineInfo({required Object line}) => '${line} line details';
}

// Path: date
class _Translations$date$en implements Translations$date$ko {
	_Translations$date$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override List<String> get months => [
		'Jan',
		'Feb',
		'Mar',
		'Apr',
		'May',
		'Jun',
		'Jul',
		'Aug',
		'Sep',
		'Oct',
		'Nov',
		'Dec',
	];
	@override String day({required Object month, required Object day, required Object year}) => '${month} ${day}, ${year}';
	@override String month({required Object month, required Object year}) => '${month} ${year}';
}

// Path: pack
class _Translations$pack$en implements Translations$pack$ko {
	_Translations$pack$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get inUse => 'In use';
	@override String get check => 'Check for new data';
	@override String get checking => 'Checking';
	@override String get upToDate => 'Up to date';
	@override String available({required Object edition}) => 'New data ${edition}';
	@override String size({required Object size}) => 'Download size ${size} MB';
	@override String get download => 'Download';
	@override String downloading({required Object percent}) => 'Downloading ${percent}%';
	@override String get cancel => 'Cancel';
	@override String get verifying => 'Verifying';
	@override String installed({required Object edition}) => 'New data ready: ${edition}';
	@override String get installedHint => 'Applied automatically on next launch';
	@override String get apply => 'Apply now';
	@override String get refusedSignature => 'Signature check failed. Not downloaded';
	@override String get refusedFormat => 'Invalid data format. Not downloaded';
	@override String get refusedDowngrade => 'Older than data seen before. Not downloaded';
	@override String get needsApp => 'New data needs an app update';
	@override String noSpace({required Object size}) => 'Not enough storage. Needs ${size} MB';
	@override String get failed => 'Download failed. Current data unchanged';
	@override String get checkFailed => 'Couldn\'t connect. Check your network';
	@override String get noRelease => 'No published update yet. Current version kept';
	@override String get cancelled => 'Download cancelled';
	@override String get hint => 'Downloads only when you tap. Applied after a signature check';
	@override String get retry => 'Try again';
	@override String get recheck => 'Check again';
	@override String get details => 'Details';
}

// Path: planned
class _Translations$planned$en implements Translations$planned$ko {
	_Translations$planned$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get badge => 'Planned';
	@override String daysLeft({required Object n}) => 'D-${n}';
	@override String get legend => 'Upcoming';
	@override String get dateNote => 'Counts as ridden from 0:00 JST that day';
	@override String get exactDay => 'Planned rides need a full date';
	@override String get tooFar => 'Up to 1 year ahead';
	@override String get save => 'Save plan';
	@override String get added => 'Plan added';
	@override String get ticket => 'Upcoming ticket';
	@override String newKm({required Object km}) => 'New when ridden: ${km} km';
	@override String get noNew => 'No new sections';
	@override String get becomes => 'Planned rides stay out of stats';
	@override String bannerTitle({required Object n}) => 'Past plans: ${n}';
	@override String get bannerBody => 'Keep if ridden; edit or delete if not';
	@override String get keep => 'Keep';
	@override String tripKm({required Object ridden, required Object planned}) => '${ridden} km (+${planned} km planned)';
	@override String summary({required num n, required Object km}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: 'Upcoming: ${n} ride · ${km} km',
		other: 'Upcoming: ${n} rides · ${km} km',
	);
	@override String exportSkipped({required Object n}) => '${n} planned excluded';
	@override String get section => 'Rides';
	@override String get ridden => 'Ridden';
	@override String plus({required Object n}) => '+${n} planned';
}

// Path: station
class _Translations$station$en implements Translations$station$ko {
	_Translations$station$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get open => 'Station details';
	@override String get expand => 'Expand station details';
	@override String get collapse => 'Collapse station details';
	@override String get summary => 'Show summary only';
	@override String get close => 'Close';
	@override String get missing => 'Station not found';
	@override String number({required Object line, required Object number}) => '${line}, station number ${number}';
	@override String numberOnly({required Object number}) => 'Station number ${number}';
	@override String formerNumber({required Object line, required Object number}) => '${line}, former station number ${number}';
	@override String until({required Object year}) => '~${year}';
	@override String get visited => 'Visited';
	@override String rides({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: '${n} ride',
		other: '${n} rides',
	);
	@override String get closed => 'Closed';
	@override String get before => 'Not open yet';
	@override String get otherLines => 'Other lines at this station';
	@override String more({required Object name, required Object n}) => '${name} +${n}';
	@override String nextTo({required Object names}) => 'Next to ${names}';
	@override String get visits => 'Visits';
	@override String get editDate => 'Edit visit date';
	@override String get history => 'History';
	@override String allEvents({required Object n}) => 'Show all ${n}';
	@override String get opened => 'Opened';
	@override String get closing => 'Closed';
	@override String lineOpened({required Object lines}) => '${lines} service began';
	@override String lineClosed({required Object lines}) => '${lines} service ended';
	@override String lastDay({required Object date}) => 'Last day of service ${date}';
	@override String get downgraded => 'Passenger service ended. Now a signal station or junction';
	@override String get moved => 'Relocated';
	@override String get suspended => 'Service suspended';
	@override String get resumed => 'Service resumed';
	@override String onLines({required Object lines, required Object what}) => '${lines}: ${what}';
	@override String renamed({required Object from, required Object to}) => 'Name ${from} → ${to}';
	@override String renumbered({required Object from, required Object to}) => 'Station number ${from} → ${to}';
	@override String get beforeMove => 'Station before relocation';
	@override String get afterMove => 'Station after relocation';
	@override String get info => 'Station info';
	@override String get pref => 'Prefecture';
	@override String get location => 'Location';
	@override String get operators => 'Operators';
	@override String get lineTypes => 'Line types';
	@override String get lineNames => 'Names by line';
	@override String get aliases => 'Other names';
	@override String get formerNames => 'Former names';
	@override String listed({required Object line, required Object name}) => '${line}: ${name}';
	@override String services({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n,
		one: 'Service',
		other: 'Services',
	);
	@override String runsAs({required Object name}) => 'Runs as ${name}';
	@override String runsSpan({required Object span}) => '${span} service';
}

// Path: map.chip
class _Translations$map$chip$en implements Translations$map$chip$ko {
	_Translations$map$chip$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get ridden => 'Ridden';
	@override String get closed => 'Closed';
	@override String get names => 'Names';
	@override String get heat => 'Prefs';
	@override String get year => 'Year';
}

// Path: record.status
class _Translations$record$status$en implements Translations$record$status$ko {
	_Translations$record$status$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get partial => 'Partially confirmed';
	@override String get needsInput => 'Needs check';
	@override String get unknownRef => 'Needs check';
	@override String get invalid => 'Needs check';
	@override String get error => 'Couldn\'t calculate';
}

// Path: record.view
class _Translations$record$view$en implements Translations$record$view$ko {
	_Translations$record$view$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get lines => 'Lines';
	@override String get rides => 'Rides';
	@override String get visits => 'Visits';
	@override String get trips => 'Trips';
}

// Path: record.era
class _Translations$record$era$en implements Translations$record$era$ko {
	_Translations$record$era$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get current => 'Current';
	@override String get closed => 'Closed';
}

// Path: record.category
class _Translations$record$category$en implements Translations$record$category$ko {
	_Translations$record$category$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get jr => 'JR';
	@override String get majorPrivate => 'Major private railways';
	@override String get semiMajorPrivate => 'Semi-major private railways';
	@override String get public => 'Public operators';
	@override String get generalPrivate => 'Other private railways';
	@override String get monorail => 'Monorails';
	@override String get agt => 'New transit (AGT)';
	@override String get cable => 'Cable cars';
}

// Path: record.filter
class _Translations$record$filter$en implements Translations$record$filter$ko {
	_Translations$record$filter$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get all => 'All';
	@override String get riding => 'In progress';
	@override String get unridden => 'Unridden';
	@override String get complete => 'Completed';
}

// Path: stats.kpi
class _Translations$stats$kpi$en implements Translations$stats$kpi$ko {
	_Translations$stats$kpi$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get lines => 'Lines';
	@override String get complete => 'Completed';
	@override String get stations => 'Stations';
	@override String get operators => 'Operators';
}

// Path: session.state
class _Translations$session$state$en implements Translations$session$state$ko {
	_Translations$session$state$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get maybe => '?';
	@override String get suspended => 'Suspended';
	@override String get offSeason => 'Off season';
	@override String suspendedSince({required Object year}) => 'Suspended ${year}~';
	@override String until({required Object year}) => '~${year}';
	@override String since({required Object year}) => '${year}~';
	@override String span({required Object from, required Object to}) => '${from}~${to}';
}

// Path: data.notice
class _Translations$data$notice$en implements Translations$data$notice$ko {
	_Translations$data$notice$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get needsMerge => 'Newer rides in the backup folder. Restore needed';
	@override String get failed => 'Automatic backup failed';
	@override String get folderLost => 'Choose the backup folder again';
	@override String get unreadable => 'Unreadable files in the backup folder';
	@override String get stale => 'Recent changes not backed up for over a week';
	@override String get noFolder => 'Choose a backup folder';
}

// Path: data.preview
class _Translations$data$preview$en implements Translations$data$preview$ko {
	_Translations$data$preview$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get title => 'Review before merging';
	@override String get revertTitle => 'Review before reverting';
	@override String get added => 'New';
	@override String get changed => 'Changed';
	@override String get deleted => 'Deleted';
	@override String get revived => 'Restored';
	@override String get merge => 'Merge';
	@override String get revert => 'Revert';
	@override String get cancel => 'Cancel';
	@override String get date => 'Date';
	@override String get line => 'Line';
	@override String get from => 'From';
	@override String get to => 'To';
	@override String get station => 'Station';
	@override String get distance => 'Distance';
	@override String get name => 'Name';
	@override String get other => 'Other details';
	@override String change({required Object field, required Object before, required Object after}) => '${field}: ${before} → ${after}';
	@override String get noDate => 'No date';
	@override String get none => 'No changes';
	@override String get settings => 'Settings included';
	@override String get unseenDevice => 'Includes records from a device not seen before';
}

// Path: sources.n02
class _Translations$sources$n02$en implements Translations$sources$n02$ko {
	_Translations$sources$n02$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get name => '国土数値情報 鉄道データ (N02)';
	@override String get use => 'Track geometry, station coordinate corrections';
	@override String get terms => 'MLIT. CC BY 4.0 for editions from 2020; earlier editions under the 国土数値情報 terms of use. 「国土数値情報（鉄道データ）」（国土交通省）を加工して作成。このデータは国土交通省が作成したものではありません。';
}

// Path: sources.n05
class _Translations$sources$n05$en implements Translations$sources$n05$ko {
	_Translations$sources$n05$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get name => '国土数値情報 鉄道時系列データ (N05)';
	@override String get use => 'Track geometry of closed sections missing from N02 and OpenStreetMap, coordinates of closed and some other stations, platform positions of each line at interchange stations';
	@override String get terms => 'MLIT. 国土数値情報 terms of use (non-commercial). 「国土数値情報（鉄道時系列データ）」（国土交通省）を加工して作成。このデータは国土交通省が作成したものではありません。';
}

// Path: sources.n03
class _Translations$sources$n03$en implements Translations$sources$n03$ko {
	_Translations$sources$n03$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get name => 'National Land Numerical Information: Administrative Zones (N03)';
	@override String get use => 'Outline of Japan, prefecture borders, per-prefecture distance of sections crossing them, and the shape of some islands in the background';
	@override String get terms => '「国土数値情報（行政区域データ）」（国土交通省）を加工して作成。このデータは国土交通省が作成したものではありません。';
}

// Path: sources.naturalEarth
class _Translations$sources$naturalEarth$en implements Translations$sources$naturalEarth$ko {
	_Translations$sources$naturalEarth$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get name => 'Natural Earth';
	@override String get use => 'Shape and borders of neighbouring land outside Japan (background)';
	@override String get terms => 'Public domain. Made with Natural Earth';
}

// Path: sources.gsi
class _Translations$sources$gsi$en implements Translations$sources$gsi$ko {
	_Translations$sources$gsi$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get name => 'GSI Vector Tiles and Optimised Vector Tiles (Geospatial Information Authority of Japan)';
	@override String get use => 'Track shapes of current sections and closed sections with tracks still in place, part of the track shapes around Tabata, aerial photographs used to place former tracks and stops';
	@override String get terms => 'GSI Content Terms of Use (Public Data License 1.0). 出典：国土地理院最適化ベクトルタイル（https://github.com/gsi-cyberjapan/optimal_bvmap）。「国土地理院最適化ベクトルタイル（鉄道中心線）」を加工して作成。出典：国土地理院ベクトルタイル（鉄道中心線）を加工して作成';
}

// Path: sources.stationDatabase
class _Translations$sources$stationDatabase$en implements Translations$sources$stationDatabase$ko {
	_Translations$sources$stationDatabase$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get name => 'station_database';
	@override String get use => 'Station list and coordinates';
	@override String get terms => 'Seo-4d696b75. CC BY-SA 4.0';
}

// Path: sources.wikipedia
class _Translations$sources$wikipedia$en implements Translations$sources$wikipedia$ko {
	_Translations$sources$wikipedia$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get name => 'Japanese Wikipedia';
	@override String get use => 'Line diagrams, connections, closure history, Japanese readings';
	@override String get terms => 'CC BY-SA 4.0';
}

// Path: sources.wikidata
class _Translations$sources$wikidata$en implements Translations$sources$wikidata$ko {
	_Translations$sources$wikidata$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get name => 'Wikidata';
	@override String get use => 'English names, some station and city coordinates, line colours (approx.)';
	@override String get terms => 'CC0 1.0';
}

// Path: sources.namuwiki
class _Translations$sources$namuwiki$en implements Translations$sources$namuwiki$ko {
	_Translations$sources$namuwiki$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get name => 'Namuwiki';
	@override String get use => 'Korean title spellings. Article text is not used';
	@override String get terms => 'Site license CC BY-NC-SA 2.0 KR';
}

// Path: sources.noritsubushi
class _Translations$sources$noritsubushi$en implements Translations$sources$noritsubushi$ko {
	_Translations$sources$noritsubushi$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get name => 'Noritsubushi';
	@override String get use => 'Operating kilometers, station order, key dates, Japanese names';
	@override String get terms => 'Factual data only';
}

// Path: sources.others
class _Translations$sources$others$en implements Translations$sources$others$ko {
	_Translations$sources$others$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get name => 'Other factual sources';
	@override String get use => 'Operator publications (official English names and more), Public Transportation Open Data Center, public materials of the National Diet Library and the National Archives of Japan, Japan Post postal code data, station sign photos';
	@override String get terms => 'Used as factual data. Sources are recorded per data row; full list in data/NOTICE.md';
}

// Path: sources.terrainTiles
class _Translations$sources$terrainTiles$en implements Translations$sources$terrainTiles$ko {
	_Translations$sources$terrainTiles$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get name => 'Terrain Tiles (Mapzen, AWS Open Data)';
	@override String get use => 'Mountain shading on the terrain map (online)';
	@override String get terms => 'SRTM, GMTED2010: U.S. Geological Survey. ETOPO1: NOAA';
}

// Path: sources.openFreeMap
class _Translations$sources$openFreeMap$en implements Translations$sources$openFreeMap$ko {
	_Translations$sources$openFreeMap$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get name => 'OpenFreeMap';
	@override String get use => 'Lakes, rivers, forests, roads, and buildings on the map (online)';
	@override String get terms => 'OpenFreeMap © OpenMapTiles. Data from OpenStreetMap';
}

// Path: sources.openStreetMap
class _Translations$sources$openStreetMap$en implements Translations$sources$openStreetMap$ko {
	_Translations$sources$openStreetMap$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get name => 'OpenStreetMap';
	@override String get use => 'Track geometry missing from N02';
	@override String get terms => '© OpenStreetMap contributors. ODbL 1.0. rail-osm.pmtiles only';
}

// Path: sources.noto
class _Translations$sources$noto$en implements Translations$sources$noto$ko {
	_Translations$sources$noto$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get name => 'Noto Sans, Noto Sans CJK';
	@override String get use => 'Station name lettering on the map';
	@override String get terms => 'SIL OFL 1.1. Full text in Open source licenses';
}

// Path: train.kinds
class _Translations$train$kinds$en implements Translations$train$kinds$ko {
	_Translations$train$kinds$en._(this._root);

	final TranslationsEn _root; // ignore: unused_field

	// Translations
	@override String get shinkansen => 'Shinkansen';
	@override String get ltdExp => 'Ltd. Exp.';
	@override String get express => 'Express';
	@override String get rapid => 'Rapid';
	@override String get local => 'Local';
	@override String get liner => 'Liner';
	@override String get sightseeing => 'Scenic';
	@override String get night => 'Night';
}

/// The flat map containing all translations for locale <en>.
/// Only for edge cases! For simple maps, use the map function of this library.
///
/// The Dart AOT compiler has issues with very large switch statements,
/// so the map is split into smaller functions (512 entries each).
extension on TranslationsEn {
	dynamic _flatMapFunction(String path) {
		return switch (path) {
			'app.name' => 'noriori',
			'app.loadFailed' => 'Couldn\'t load',
			'app.reopen' => 'Couldn\'t load. Reopen the app',
			'common.jr' => 'JR',
			'common.nonJr' => 'Non-JR',
			'common.unnamed' => 'No name',
			'tabs.map' => 'Map',
			'tabs.record' => 'Log',
			'tabs.stats' => 'Stats',
			'tabs.settings' => 'Settings',
			'start.loading' => 'Getting ready',
			'start.updateTitle' => 'App update needed',
			'start.updateBody' => 'Rides saved by a newer app. They\'re safe',
			'start.retryTitle' => 'Couldn\'t open your rides',
			'start.retryBody' => 'Your rides are safe. Try again in a moment',
			'start.retryHint' => 'If it keeps failing, check for an app update',
			'start.restoreTitle' => 'Ride data corrupted',
			'start.restoreBody' => 'The corrupted file is kept. Restore from a backup',
			'start.retry' => 'Try again',
			'start.noSpaceTitle' => 'Not enough storage',
			'start.noSpaceBody' => 'Your rides are safe. Free up space and try again',
			'start.restoreAction' => 'Restore',
			'start.details' => 'Details',
			'start.errorCode' => ({required Object code}) => 'Code ${code}',
			'start.rescue' => 'Export ride file',
			'start.rescueHint' => 'Shares your rides as one file to restore on another device or after reinstalling',
			'start.rescueOriginalHint' => 'Shares the original ride files as they are',
			'start.rescued' => 'Ride file exported',
			'start.rescuedOriginal' => 'Original ride files exported',
			'start.rescuedRaw' => 'Couldn\'t read it as a backup. Exported the original file',
			'start.rescueNone' => 'No ride file to export',
			'start.rescueFailed' => 'Couldn\'t export the ride file',
			'map.soloOff' => 'Show all lines',
			'map.add' => 'Add ride',
			'map.search' => 'Search lines and stations',
			'map.closed' => 'Closed lines',
			'map.names' => 'Station names',
			'map.wholeJapan' => 'Show all of Japan',
			'map.mapStyle' => 'Map style',
			'map.mapStylePlain' => 'Plain',
			'map.mapStylePlainDesc' => 'Prefecture borders only',
			'map.mapStyleStandard' => 'Standard',
			'map.mapStyleStandardDesc' => 'Roads, buildings, place names',
			'map.mapStyleTerrain' => 'Terrain',
			'map.mapStyleTerrainDesc' => 'Standard plus mountains, forests, rivers',
			'map.firstRide' => 'Log your first ride',
			'map.firstRideHint' => 'Pick a line and tap 2 stations',
			'map.left' => ({required Object km}) => '${km} km to go',
			'map.continueTitle' => 'Continue riding',
			'map.sheetHandle' => 'Show all lines in progress',
			'map.year' => 'Year',
			'map.yearHint' => 'Only sections ridden by that year',
			'map.heat' => 'Prefectures',
			'map.legend' => 'Legend',
			'map.compass' => 'Compass',
			'map.about' => 'About this map',
			'map.legendLines' => 'Lines',
			'map.legendStations' => 'Stations',
			'map.legendOther' => 'Other',
			'map.legendOff' => 'Off',
			'map.legendRiddenJr' => 'Ridden · JR/JNR',
			'map.legendRiddenOther' => 'Ridden · Non-JR',
			'map.legendUnridden' => 'Not ridden',
			'map.legendPassed' => 'Passed through',
			'map.legendStepped' => 'Got on/off or visited',
			'map.legendTransfer' => 'Transfer station',
			'map.legendMixed' => 'JR & Non-JR',
			'map.legendClosedRidden' => 'Closed · ridden',
			'map.legendClosedUnridden' => 'Closed · not ridden',
			'map.legendClosedUnknown' => 'Closed · route unknown',
			'map.legendHeat' => 'Prefecture ridden share',
			'map.chip.ridden' => 'Ridden',
			'map.chip.closed' => 'Closed',
			'map.chip.names' => 'Names',
			'map.chip.heat' => 'Prefs',
			'map.chip.year' => 'Year',
			'map.completion' => ({required Object percent}) => 'Completion ${percent}',
			'spotlight.mode' => 'Line colors · rides hidden',
			'spotlight.close' => 'Close line-color map',
			'spotlight.fit' => 'Fit route',
			'spotlight.mapFrom' => ({required Object station}) => 'Show on map from ${station}',
			'spotlight.mapOf' => ({required Object name}) => 'Show ${name} on map',
			'spotlight.stop' => 'Stop',
			'spotlight.pass' => 'Pass',
			'spotlight.anchor' => 'Reference station',
			'spotlight.outside' => 'Off route',
			'spotlight.unknown' => 'Stops unverified',
			'spotlight.noPosition' => 'Location unknown',
			'spotlight.asOf' => ({required Object year}) => 'As of ${year}',
			'spotlight.refocus' => ({required Object name}) => 'Center map on ${name}',
			'spotlight.linesOpen' => 'Expand lines',
			'spotlight.linesClose' => 'Collapse lines',
			'spotlight.legendPartial' => 'Some trains or directions stop',
			'spotlight.legendClosed' => 'Closed section',
			'spotlight.legendAlt' => 'Other branches',
			'spotlight.stops' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: '${n} stop', other: '${n} stops', ), 
			'spotlight.passes' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: '${n} passed', other: '${n} passed', ), 
			'spotlight.stations' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: '${n} station', other: '${n} stations', ), 
			'spotlight.lines' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: '${n} line', other: '${n} lines', ), 
			'record.viaService' => ({required Object name}) => 'Via ${name}',
			'record.empty' => 'No rides yet',
			'record.emptyHint' => 'Log your first ride from the line list or search',
			'record.add' => 'Add ride',
			'record.dateUnknown' => 'Date unknown',
			'record.status.partial' => 'Partially confirmed',
			'record.status.needsInput' => 'Needs check',
			'record.status.unknownRef' => 'Needs check',
			'record.status.invalid' => 'Needs check',
			'record.status.error' => 'Couldn\'t calculate',
			'record.deleted' => 'Ride deleted',
			'record.deletedCount' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: '${n} ride deleted', other: '${n} rides deleted', ), 
			'record.undo' => 'Undo',
			'record.delete' => 'Delete',
			'record.km' => ({required Object km}) => '${km} km',
			'record.view.lines' => 'Lines',
			'record.view.rides' => 'Rides',
			'record.view.visits' => 'Visits',
			'record.view.trips' => 'Trips',
			'record.era.current' => 'Current',
			'record.era.closed' => 'Closed',
			'record.category.jr' => 'JR',
			'record.category.majorPrivate' => 'Major private railways',
			'record.category.semiMajorPrivate' => 'Semi-major private railways',
			'record.category.public' => 'Public operators',
			'record.category.generalPrivate' => 'Other private railways',
			'record.category.monorail' => 'Monorails',
			'record.category.agt' => 'New transit (AGT)',
			'record.category.cable' => 'Cable cars',
			'record.title' => 'Log',
			'record.currentLabel' => 'Current network',
			'record.closedLabel' => 'Closed sections',
			'record.of' => ({required Object km}) => 'of ${km} km',
			'record.lineCount' => ({required Object num, required Object den}) => '${num} / ${den} lines',
			'record.completeCount' => ({required Object num}) => '${num} completed',
			'record.filter.all' => 'All',
			'record.filter.riding' => 'In progress',
			'record.filter.unridden' => 'Unridden',
			'record.filter.complete' => 'Completed',
			'record.lineSub' => ({required Object era, required Object num, required Object den, required Object percent}) => '${era} · ${num} / ${den} km · ${percent}',
			'record.filterEmpty' => 'No matching lines',
			'record.picked' => ({required Object count}) => '${count} selected',
			'record.pickAll' => 'Select all',
			'record.deleteRide' => ({required Object from, required Object to}) => 'Delete: ${from}→${to}',
			'record.boarded' => ({required Object name}) => 'Boarded at ${name}',
			'record.gotOff' => ({required Object name}) => 'Got off at ${name}',
			'record.passedAt' => ({required Object name}) => 'Passed ${name}',
			'record.sourceNoritsubushi' => 'Noritsubushi',
			'record.sourceImported' => 'Imported',
			'record.transfers' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: '${n} transfer', other: '${n} transfers', ), 
			'record.roleAlighted' => 'Alighted',
			'record.rolePassed' => 'Passed',
			'record.connectedRides' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: '${n} connected ride', other: '${n} connected rides', ), 
			'record.search' => 'Search rides',
			'record.searchHint' => 'Line or station',
			'record.searchClose' => 'Close search',
			'record.filterButton' => 'Filter',
			'record.filterActive' => 'Filter on',
			'record.sortButton' => 'Sort',
			'record.sortActive' => 'Sort changed',
			'record.filterTitle' => 'Filter',
			'record.matchScope' => 'Search in',
			'record.matchFrom' => 'Boarding station',
			'record.matchTo' => 'Alighting station',
			'record.matchVia' => 'Stations en route',
			'record.lines' => 'Lines',
			'record.source' => 'Source',
			'record.sourceManual' => 'Entered',
			'record.sortTitle' => 'Sort',
			'record.sortOrder' => 'Order',
			'record.descending' => 'Descending',
			'record.ascending' => 'Ascending',
			'record.sortBy' => 'Sort by',
			'record.byRideDate' => 'Ride date',
			'record.byDistance' => 'Distance (km)',
			'record.byAdded' => 'Date added',
			'record.byUpdated' => 'Date edited',
			'record.reset' => 'Reset',
			'record.cancel' => 'Cancel',
			'record.apply' => 'OK',
			'record.noMatch' => 'No matching rides',
			'record.resetFilter' => 'Reset filter',
			'record.lineRides' => ({required Object n}) => 'Rides on this line · ${n}',
			'record.showRides' => 'View rides',
			'record.visitEdit' => ({required Object name}) => 'Edit visit date: ${name}',
			'record.visitDelete' => ({required Object name}) => 'Delete: ${name}',
			'record.journeyVia' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: 'via ${n} line', other: 'via ${n} lines', ), 
			'record.journeyMatched' => ({required Object k, required Object n}) => '${k}/${n} legs',
			'record.journeyCheck' => 'Needs check',
			'record.journeyEdit' => ({required Object from, required Object to}) => 'Edit connected rides: ${from}→${to}',
			'record.journeyDelete' => ({required Object from, required Object to}) => 'Delete connected rides: ${from}→${to}',
			'record.journeyDeleted' => ({required Object n}) => '${n} connected rides deleted',
			'record.journeyGapDeleted' => 'Middle ride deleted · connection broken',
			'record.journeyPart' => ({required Object i, required Object n}) => '${i} of ${n}',
			'record.journeyDateSome' => 'some unknown',
			'record.searchHit' => 'Search match',
			'record.expand' => 'Expand',
			'record.collapse' => 'Collapse',
			'stats.totalRidden' => ({required Object km}) => 'Total distance ridden: ${km} km',
			'stats.empty' => 'Add a ride to see your completion rate',
			'stats.current' => 'Current',
			'stats.allTime' => 'All time',
			'stats.ridden' => ({required Object num, required Object den}) => '${num} / ${den} km',
			'stats.operators' => 'Operators',
			'stats.lines' => 'Lines',
			'stats.title' => 'Stats',
			'stats.year' => 'Year',
			'stats.yearPick' => 'Choose a year',
			'stats.yearLabel' => ({required Object year}) => '${year}',
			'stats.rodeOf' => ({required Object num, required Object den}) => '${num} / ${den} km',
			'stats.month' => ({required Object km}) => '+${km} km this month',
			'stats.kpi.lines' => 'Lines',
			'stats.kpi.complete' => 'Completed',
			'stats.kpi.stations' => 'Stations',
			'stats.kpi.operators' => 'Operators',
			'stats.nearly' => 'Almost complete',
			'stats.left' => ({required Object km}) => '${km} km to go',
			'stats.prefs' => 'Prefectures',
			'stats.prefHint' => '% ridden',
			'stats.prefLabel' => ({required Object name, required Object percent}) => '${name} ${percent}',
			'stats.visited' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: '${n} station visited', other: '${n} stations visited', ), 
			'stats.decade' => ({required Object year}) => '${year}s',
			'stats.undecided' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: '${n} section undetermined', other: '${n} sections undetermined', ), 
			'stats.review' => ({required num n, required Object km}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: 'Needs check: ${n} ride · ${km} km', other: 'Needs check: ${n} rides · ${km} km', ), 
			'stats.badges' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: '${n} badge', other: '${n} badges', ), 
			'stats.visitedClosed' => ({required Object n}) => '${n} closed',
			'stats.spokenRidden' => ({required Object num, required Object den}) => '${num} of ${den} km',
			'stats.spokenTotal' => ({required Object den}) => '${den} km in total',
			'settings.version' => 'App version',
			'settings.dataEdition' => 'Data version',
			'settings.packSummary' => ({required Object stations, required Object lines}) => '${stations} stations · ${lines} lines',
			'settings.data' => 'Backup and restore',
			'settings.licenses' => 'Open source licenses',
			'settings.sources' => 'Data sources',
			'settings.showClosed' => 'Show closed stations and lines',
			'settings.showArchive' => 'Include historic stations and lines',
			'settings.showBranches' => 'Show lines at junctions',
			'settings.theme' => 'Theme',
			'settings.themeLight' => 'Light',
			'settings.themeDark' => 'Dark',
			'settings.themeSystem' => 'System',
			'settings.language' => 'Language',
			'settings.carryover' => 'Carry rides over when operators change',
			'settings.carryoverHint' => 'When off, sections transferred from JR count as new lines',
			'settings.showClosedHint' => 'Applies to Map and Log',
			'search.showOnMap' => 'Show on map',
			'search.hint' => 'Line, station or train',
			'search.prompt' => 'Search lines, stations and trains',
			'search.none' => 'No results',
			'search.archive' => 'View only',
			'search.formerly' => ({required Object name}) => 'formerly ${name}',
			'search.recent' => 'Recent',
			'search.clearRecent' => 'Clear history',
			'search.clearRecentConfirm' => 'Clear all',
			'search.recentCleared' => 'History cleared',
			'search.removeRecent' => 'Remove from history',
			'search.recentRemoved' => 'Removed from history',
			'search.stationIdleNow' => 'No stop now',
			'search.notRecordable' => 'Not recordable',
			'session.laps' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: '${n} lap', other: '${n} laps', ), 
			'session.lapLess' => 'Remove a lap',
			'session.lapMore' => 'Add a lap',
			'session.foldStops' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: '${n} stop', other: '${n} stops', ), 
			'session.away' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: '+${n} stop', other: '+${n} stops', ), 
			'session.dateTitle' => 'Ride date',
			'session.visitDateTitle' => 'Visit date',
			'session.dateHint' => '2015, 2015-03, 2015-03-14, 198X',
			'session.dateUnknown' => 'No date',
			'session.dateUnknownHint' => 'Date unknown: stations from all eras, connections as they last were',
			'session.datePick' => 'Pick from calendar',
			'session.dateToday' => 'Today',
			'session.dateBad' => 'Invalid date · e.g. 2015, 2015-03, 2015-03-14',
			'session.dateTooEarly' => ({required Object year}) => '${year} or later',
			'session.apply' => 'Apply',
			'session.cancel' => 'Cancel',
			'session.main' => 'Main line',
			'session.pickFrom' => 'Pick the departure station',
			'session.tempTag' => 'Special',
			'session.tempNotice' => 'No regular passenger trains (special-train days only)',
			'session.tempPickDay' => 'Pick a special-train day',
			'session.tempNoRun' => 'No special train on this date. Pick a running day above',
			'session.pickTo' => 'Pick the arrival station',
			'session.save' => 'Save ride',
			'session.summary' => ({required Object from, required Object to, required Object km}) => '${from} → ${to} · ${km} km',
			'session.noPath' => 'No route',
			'session.state.maybe' => '?',
			'session.state.suspended' => 'Suspended',
			'session.state.offSeason' => 'Off season',
			'session.state.suspendedSince' => ({required Object year}) => 'Suspended ${year}~',
			'session.state.until' => ({required Object year}) => '~${year}',
			'session.state.since' => ({required Object year}) => '${year}~',
			'session.state.span' => ({required Object from, required Object to}) => '${from}~${to}',
			'session.savedAs' => ({required Object line}) => 'Part of ${line} on that date',
			'session.movedTo' => ({required Object name, required Object year}) => 'Moved to ${name} in ${year}',
			'session.handSince' => ({required Object line, required Object date}) => '${line} from ${date}',
			'session.handOpen' => 'Open line ›',
			'session.handNote' => 'Saved to that line',
			'session.noticeSeasonSub' => ({required Object from, required Object to}) => 'Usually runs ${from}–${to} · No service on this date',
			'session.noticeSeasonAnySub' => ({required Object from, required Object to}) => 'Usually runs ${from}–${to}',
			'session.chooseDirection' => 'Choose direction',
			'session.directionKm' => ({required Object km}) => '${km} km',
			'session.chooseRelocation' => 'Choose alignment',
			'session.relocationOption' => ({required Object date, required Object km}) => 'As of ${date} · ${km} km',
			'session.dontKnow' => 'Not sure',
			'session.today' => 'Today',
			'session.findStop' => 'Find a station',
			'session.meta' => ({required Object operator, required Object km}) => '${operator} · ${km}',
			'session.fresh' => ({required Object km}) => 'New: ${km} km',
			'session.noFresh' => 'Already ridden',
			'session.change' => ({required Object before, required Object after}) => '${before} → ${after}',
			'session.nonePickable' => 'No stations on this date. Change the date',
			'session.maybeHint' => 'Not confirmed open on this date',
			'session.saveFailed' => 'Couldn\'t save. No changes made',
			'session.spokenKm' => ({required Object km}) => '${km} kilometers',
			'session.spokenTransfer' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: '${n} transfer', other: '${n} transfers', ), 
			'session.spokenFrom' => 'Selected as departure',
			'session.spokenTo' => 'Selected as arrival',
			'session.showClosed' => 'Closed stations',
			'session.showArchive' => 'Historic stations',
			'session.clear' => 'Clear',
			'session.lap' => 'One full loop',
			'session.stops' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: '${n} station', other: '${n} stations', ), 
			'session.closedSection' => ({required Object year}) => '~${year} closed',
			'session.closedOffMap' => ({required Object note}) => '${note} · not on map',
			'session.closedPartOffMap' => ({required Object note, required Object parts}) => '${note} · ${parts} not on map',
			'session.stretch' => ({required Object from, required Object to}) => '${from}–${to}',
			'session.openedSection' => ({required Object year}) => 'Opens in ${year}',
			'session.archiveStop' => ({required Object name, required Object year}) => '${name}: closed in ${year}, can\'t be logged',
			'session.archiveStopNow' => ({required Object name, required Object year, required Object now}) => '${name}: closed in ${year}, can\'t be logged. Now ${now} station',
			'session.archiveStopNoYear' => ({required Object name}) => '${name}: closed, can\'t be logged',
			'session.archiveStopNowNoYear' => ({required Object name, required Object now}) => '${name}: closed, can\'t be logged. Now ${now} station',
			'session.archiveLine' => ({required Object name}) => '${name}: historic line, can\'t be logged',
			'session.from' => 'From',
			'session.to' => 'To',
			'session.whyClosed' => 'Not open on this date',
			'session.whyViewSignal' => 'Signal or junction: no boarding or alighting',
			'session.whyViewNoBoarding' => 'This line doesn\'t stop here',
			'session.whyViewStaff' => 'No passenger service here',
			'session.onlyDown' => 'Down only',
			'session.onlyUp' => 'Up only',
			'session.onlyOneWay' => 'One way',
			'session.spokenOnlyDown' => 'Down trains only',
			'session.spokenOnlyUp' => 'Up trains only',
			'session.spokenOnlyOneWay' => 'Trains in one direction only',
			'session.stopDownTitle' => ({required Object name}) => '${name}: down trains only',
			'session.stopUpTitle' => ({required Object name}) => '${name}: up trains only',
			'session.stopOneWayTitle' => ({required Object name}) => '${name}: one direction only',
			'session.towardOnly' => ({required Object name}) => 'Boarding only toward ${name}',
			'session.sectionTitle' => 'One-way section',
			'session.sectionDetail' => 'No trains in this direction',
			'session.aroundTitle' => 'One-way loop',
			'session.aroundDetail' => ({required Object km}) => 'Counted as ${km} km around the loop',
			'session.reverse' => 'Reverse direction',
			'session.onlyAlight' => 'Exit only',
			'session.alightTitle' => 'Alighting-only station',
			'session.alightDetail' => 'Arrival only',
			'session.whySuspended' => 'Suspended on this date',
			'session.bound' => ({required Object names}) => 'For ${names}',
			'session.spokenClosed' => ({required Object year}) => 'Closed in ${year}',
			'session.spokenSuspendedSince' => ({required Object year}) => 'Suspended since ${year}',
			'session.pastKari' => 'temp.',
			'session.pastRinji' => 'seasonal',
			'session.spokenPastKari' => 'formerly a temporary stop',
			'session.spokenPastRinji' => 'formerly a seasonal station',
			'session.spokenBranch' => ({required Object line, required Object next}) => '${line}, branch to ${next}',
			'session.reverseNow' => ({required Object line}) => 'Reverses here, through to the ${line}',
			'session.reverseUsed' => ({required Object line}) => 'Used to reverse here, through to the ${line}',
			'session.spokenReverse' => 'reverses direction',
			'session.leaving' => ({required Object name}) => 'From ${name}',
			'session.progress' => ({required Object num, required Object den, required Object percent}) => '${num} / ${den} km (${percent})',
			'session.leaveTitle' => 'Clear selection?',
			'session.leaveBody' => 'Switching lines clears the stations you picked',
			'session.leave' => 'Switch',
			'session.unridableTitle' => 'Not rideable on this date',
			'session.unridableSave' => 'Closed, not yet open, suspended or not stopping. Not saved',
			'session.unridableDate' => 'Closed, not yet open, suspended or not stopping. Date unchanged',
			'session.unridableOk' => 'OK',
			'session.repick' => 'Tap another station to start over',
			'session.closedUnknown' => 'Closed section',
			'session.suspendedSection' => 'Suspended',
			'session.seasonSection' => 'Seasonal line',
			'session.relocationOld' => ({required Object km}) => 'Old alignment · ${km} km',
			'session.relocationNew' => ({required Object km}) => 'New alignment · ${km} km',
			'session.spokenOpen' => 'open',
			'session.spokenPassing' => 'No boarding',
			'session.spokenRidden' => 'ridden',
			'session.laneTerminus' => 'terminus',
			'session.spokenLaneNext' => ({required Object line, required Object next}) => '${line}, continues to ${next}',
			'session.spokenSince' => ({required Object year}) => 'In service from ${year}',
			'session.spokenNotOpen' => 'Not open yet',
			'session.spokenBranchNoEnd' => ({required Object line}) => '${line}, branch',
			'session.swapEndpoints' => 'Swap ends',
			'session.lastTrainDay' => 'Previous day (last train)',
			'data.osBackupLarge' => 'Over 20 MB: may not fit in Android cloud backup. Choose a backup folder',
			'data.title' => 'Backup and restore',
			'data.folder' => 'Backup folder',
			'data.folderHint' => 'Choose a location that stays after uninstall',
			'data.folderNone' => 'Not set',
			'data.insideApp' => 'Deleted with the app. Choose another folder',
			'data.lastBackup' => 'Last backup',
			'data.never' => 'Never',
			'data.lastFailed' => 'Last backup failed',
			'data.backupNow' => 'Back up now',
			'data.backupDone' => 'Backed up',
			'data.backupCurrent' => 'Nothing new to back up',
			'data.restore' => 'Restore',
			'data.restoreHint' => 'Merges a backup into your rides. For duplicates, the latest edit is kept',
			'data.noFiles' => 'No backup files',
			'data.fileRows' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: '${n} ride', other: '${n} rides', ), 
			'data.fileTooNew' => 'App update needed',
			'data.fileUnreadable' => 'Unreadable file',
			'data.refused' => 'Can\'t be restored',
			'data.exportQuarantined' => 'Export the corrupted file',
			'data.exportHint' => 'Saves a copy to the backup folder',
			'data.exported' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: 'Exported ${n} file', other: 'Exported ${n} files', ), 
			'data.finish' => 'Finish and open app',
			'data.notice.needsMerge' => 'Newer rides in the backup folder. Restore needed',
			'data.notice.failed' => 'Automatic backup failed',
			'data.notice.folderLost' => 'Choose the backup folder again',
			'data.notice.unreadable' => 'Unreadable files in the backup folder',
			'data.notice.stale' => 'Recent changes not backed up for over a week',
			'data.notice.noFolder' => 'Choose a backup folder',
			'data.exportCompat' => 'Export CSV (Noritsubushi format)',
			'data.exportCompatHint' => 'Same format as Noritsubushi',
			'data.exportFull' => 'Export CSV (full)',
			'data.exportFullHint' => 'Includes routes and dates',
			'data.exportedUtf8' => ({required Object name}) => 'Saved as UTF-8 because some characters aren\'t supported in Shift-JIS: ${name}',
			'data.exportFailed' => 'Export failed',
			'data.exportBackup' => 'Export backup file',
			'data.exportBackupHint' => 'All rides in a single file',
			'data.exportBackupContains' => 'Before sharing: a backup file includes notes, deleted rides, imported CSV rows and file names, and a device identifier',
			'data.restoreFile' => 'Restore from a file',
			'data.restoreFileHint' => 'Choose an exported backup file',
			'data.preview.title' => 'Review before merging',
			'data.preview.revertTitle' => 'Review before reverting',
			'data.preview.added' => 'New',
			'data.preview.changed' => 'Changed',
			'data.preview.deleted' => 'Deleted',
			'data.preview.revived' => 'Restored',
			'data.preview.merge' => 'Merge',
			'data.preview.revert' => 'Revert',
			'data.preview.cancel' => 'Cancel',
			'data.preview.date' => 'Date',
			'data.preview.line' => 'Line',
			'data.preview.from' => 'From',
			'data.preview.to' => 'To',
			'data.preview.station' => 'Station',
			'data.preview.distance' => 'Distance',
			'data.preview.name' => 'Name',
			'data.preview.other' => 'Other details',
			'data.preview.change' => ({required Object field, required Object before, required Object after}) => '${field}: ${before} → ${after}',
			'data.preview.noDate' => 'No date',
			'data.preview.none' => 'No changes',
			'data.preview.settings' => 'Settings included',
			'data.preview.unseenDevice' => 'Includes records from a device not seen before',
			'data.unsaved' => 'Couldn\'t save the pre-merge copy. Nothing changed',
			'data.reverted' => 'Reverted',
			'data.snapshots' => 'Before merge',
			'data.snapshotsHint' => ({required Object days}) => 'Kept for ${days} days',
			'data.snapshotRevert' => 'Revert to this',
			'data.delete' => 'Delete',
			'data.deleteTitle' => 'Delete permanently',
			'data.deleteBody' => ({required Object name}) => '${name}. Can\'t be undone',
			'data.salvage' => 'Recover rides from this file',
			'data.salvageHint' => 'Merges the rides that can still be read',
			'data.salvaged' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: 'Recovered ${n} ride', other: 'Recovered ${n} rides', ), 
			'data.salvageUnreadable' => 'Some records unreadable',
			'data.salvageNone' => 'Nothing to recover',
			'data.closedCopies' => 'Kept corrupted files',
			'data.closedCopiesHint' => ({required Object days}) => 'Kept for ${days} days after closing',
			'data.salvageShort' => 'Recover',
			'data.exportShort' => 'Export',
			'data.exportShareHint' => 'To send to someone else, use Export CSV (full)',
			'data.restoreFailed' => 'Couldn\'t restore. No changes made',
			'data.deleteFailed' => 'Couldn\'t delete',
			'importing.title' => 'Import from Noritsubushi',
			'importing.entryHint' => 'Adds a downloaded CSV to your rides',
			'importing.hint' => 'Choose the CSV from the bottom of Noritsubushi\'s record editing page. Plain or with comments',
			'importing.choose' => 'Choose file',
			'importing.refused' => ({required Object name}) => 'Not a Noritsubushi CSV: ${name}. Choose another file',
			'importing.failed' => 'Import failed. No changes made',
			'importing.undone' => 'Undone. Removed rides can be picked on the next import',
			'importing.file' => 'File',
			'importing.fresh' => 'New rides',
			'importing.rows' => ({required Object count}) => '${count}',
			'importing.distance' => 'Total distance',
			'importing.broken' => ({required num n, required Object count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: '${count} row unreadable', other: '${count} rows unreadable', ), 
			'importing.brokenHint' => 'Malformed, not imported',
			'importing.kmDiffers' => ({required num n, required Object count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: '${count} row differs in distance', other: '${count} rows differ in distance', ), 
			'importing.kmDiffersHint' => 'File and app distances differ',
			'importing.kmDiffersRow' => ({required Object raw, required Object km}) => '${raw} → app ${km} km',
			'importing.nothing' => 'No new rides to import',
			'importing.confirm' => ({required num n, required Object count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: 'Import ${count} ride', other: 'Import ${count} rides', ), 
			'importing.done' => ({required num n, required Object count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: 'Imported ${count} ride', other: 'Imported ${count} rides', ), 
			'importing.undated' => ({required num n, required Object count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: '${count} row added without a date', other: '${count} rows added without a date', ), 
			'importing.close' => 'Close',
			'importing.undo' => 'Undo',
			'importing.fullHint' => ({required Object count}) => 'Full noriori export. Adds only missing rides (${count} in the file)',
			'importing.alighted' => 'Count both ends as stops',
			'importing.alightedHint' => 'Off: ends are recorded as passing through',
			'importing.groupFresh' => 'New rides',
			'importing.groupFreshHint' => 'Added as is',
			'importing.groupDuplicate' => 'Possible duplicates',
			'importing.groupDuplicateHint' => 'Same line, section and date already recorded. Off by default',
			'importing.groupMissed' => 'Rows with no match',
			'importing.groupMissedHint' => 'Tap to pick the line and stations. Otherwise not counted toward completion',
			'importing.groupDeleted' => 'Deleted rides',
			'importing.groupDeletedHint' => 'Picking restores them. Off by default',
			'importing.groupExisting' => 'Already in your rides',
			'importing.groupExistingHint' => 'Imported before. Skipped',
			'importing.duplicateOf' => ({required Object what}) => 'Existing: ${what}',
			'importing.manualBadge' => 'Picked',
			'importing.manualClear' => 'Clear',
			_ => null,
		} ?? switch (path) {
			'importing.manualPick' => 'Pick manually',
			'importing.manualTitle' => 'Pick line and stations',
			'importing.manualOriginal' => 'Original row',
			'importing.missLine' => 'No line',
			'importing.missStation' => 'No station',
			'importing.missPath' => 'No route',
			'importing.stepLine' => 'Line',
			'importing.stepFrom' => 'From',
			'importing.stepTo' => 'To',
			'importing.candidates' => 'Suggestions',
			'importing.searchHint' => 'Search lines',
			'importing.noLines' => 'No matching lines',
			'importing.allEras' => 'Show stations from all eras',
			'importing.allErasHint' => 'If the date is wrong or the station is gone',
			'importing.manualConfirm' => 'Use this section',
			'importing.manualNoPath' => 'Not connected on this line',
			'importing.manualNone' => 'No section picked',
			'importing.alightDone' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: 'Updated ${n} ride', other: 'Updated ${n} rides', ), 
			'importing.filesAlight' => 'Ends as stops',
			'importing.filesAlightNone' => 'Nothing to change',
			'importing.manualMissing' => 'Import row not found',
			'ticket.completeStamp' => '完乗',
			'ticket.rideStamp' => '乗車',
			'ticket.plannedStamp' => '予定',
			'ticket.undo' => 'Undo',
			'ticket.noDate' => 'Date unknown',
			'ticket.allTime' => 'All time',
			'ticket.close' => 'Close',
			'sources.title' => 'Data sources',
			'sources.intro' => 'Facts such as names, distances and dates come from several sources. noriori data: CC BY-SA 4.0. Track shapes follow each source\'s terms; only the OSM track file is ODbL 1.0',
			'sources.n02.name' => '国土数値情報 鉄道データ (N02)',
			'sources.n02.use' => 'Track geometry, station coordinate corrections',
			'sources.n02.terms' => 'MLIT. CC BY 4.0 for editions from 2020; earlier editions under the 国土数値情報 terms of use. 「国土数値情報（鉄道データ）」（国土交通省）を加工して作成。このデータは国土交通省が作成したものではありません。',
			'sources.n05.name' => '国土数値情報 鉄道時系列データ (N05)',
			'sources.n05.use' => 'Track geometry of closed sections missing from N02 and OpenStreetMap, coordinates of closed and some other stations, platform positions of each line at interchange stations',
			'sources.n05.terms' => 'MLIT. 国土数値情報 terms of use (non-commercial). 「国土数値情報（鉄道時系列データ）」（国土交通省）を加工して作成。このデータは国土交通省が作成したものではありません。',
			'sources.n03.name' => 'National Land Numerical Information: Administrative Zones (N03)',
			'sources.n03.use' => 'Outline of Japan, prefecture borders, per-prefecture distance of sections crossing them, and the shape of some islands in the background',
			'sources.n03.terms' => '「国土数値情報（行政区域データ）」（国土交通省）を加工して作成。このデータは国土交通省が作成したものではありません。',
			'sources.naturalEarth.name' => 'Natural Earth',
			'sources.naturalEarth.use' => 'Shape and borders of neighbouring land outside Japan (background)',
			'sources.naturalEarth.terms' => 'Public domain. Made with Natural Earth',
			'sources.gsi.name' => 'GSI Vector Tiles and Optimised Vector Tiles (Geospatial Information Authority of Japan)',
			'sources.gsi.use' => 'Track shapes of current sections and closed sections with tracks still in place, part of the track shapes around Tabata, aerial photographs used to place former tracks and stops',
			'sources.gsi.terms' => 'GSI Content Terms of Use (Public Data License 1.0). 出典：国土地理院最適化ベクトルタイル（https://github.com/gsi-cyberjapan/optimal_bvmap）。「国土地理院最適化ベクトルタイル（鉄道中心線）」を加工して作成。出典：国土地理院ベクトルタイル（鉄道中心線）を加工して作成',
			'sources.stationDatabase.name' => 'station_database',
			'sources.stationDatabase.use' => 'Station list and coordinates',
			'sources.stationDatabase.terms' => 'Seo-4d696b75. CC BY-SA 4.0',
			'sources.wikipedia.name' => 'Japanese Wikipedia',
			'sources.wikipedia.use' => 'Line diagrams, connections, closure history, Japanese readings',
			'sources.wikipedia.terms' => 'CC BY-SA 4.0',
			'sources.wikidata.name' => 'Wikidata',
			'sources.wikidata.use' => 'English names, some station and city coordinates, line colours (approx.)',
			'sources.wikidata.terms' => 'CC0 1.0',
			'sources.namuwiki.name' => 'Namuwiki',
			'sources.namuwiki.use' => 'Korean title spellings. Article text is not used',
			'sources.namuwiki.terms' => 'Site license CC BY-NC-SA 2.0 KR',
			'sources.noritsubushi.name' => 'Noritsubushi',
			'sources.noritsubushi.use' => 'Operating kilometers, station order, key dates, Japanese names',
			'sources.noritsubushi.terms' => 'Factual data only',
			'sources.others.name' => 'Other factual sources',
			'sources.others.use' => 'Operator publications (official English names and more), Public Transportation Open Data Center, public materials of the National Diet Library and the National Archives of Japan, Japan Post postal code data, station sign photos',
			'sources.others.terms' => 'Used as factual data. Sources are recorded per data row; full list in data/NOTICE.md',
			'sources.terrainTiles.name' => 'Terrain Tiles (Mapzen, AWS Open Data)',
			'sources.terrainTiles.use' => 'Mountain shading on the terrain map (online)',
			'sources.terrainTiles.terms' => 'SRTM, GMTED2010: U.S. Geological Survey. ETOPO1: NOAA',
			'sources.openFreeMap.name' => 'OpenFreeMap',
			'sources.openFreeMap.use' => 'Lakes, rivers, forests, roads, and buildings on the map (online)',
			'sources.openFreeMap.terms' => 'OpenFreeMap © OpenMapTiles. Data from OpenStreetMap',
			'sources.openStreetMap.name' => 'OpenStreetMap',
			'sources.openStreetMap.use' => 'Track geometry missing from N02',
			'sources.openStreetMap.terms' => '© OpenStreetMap contributors. ODbL 1.0. rail-osm.pmtiles only',
			'sources.noto.name' => 'Noto Sans, Noto Sans CJK',
			'sources.noto.use' => 'Station name lettering on the map',
			'sources.noto.terms' => 'SIL OFL 1.1. Full text in Open source licenses',
			'editRide.saved' => 'Saved',
			'editRide.transfers' => 'Transfer stations',
			'editRide.transfersHint' => 'Pick the stations where you transferred',
			'editRide.title' => 'Edit ride',
			'editRide.missing' => 'Ride not found',
			'editRide.date' => 'Ride date',
			'editRide.times' => 'Departure and arrival times',
			'editRide.train' => 'Train name',
			'editRide.car' => 'Trainset',
			'editRide.note' => 'Note',
			'editRide.fromAlighted' => 'Boarded at the departure station',
			'editRide.toAlighted' => 'Got off at the arrival station',
			'editRide.endClosed' => 'No boarding or alighting on this date',
			'editRide.save' => 'Save',
			'editRide.delete' => 'Delete',
			'editRide.unridable' => 'Closed, not yet open, suspended or not stopping. No changes made',
			'editRide.failed' => 'Couldn\'t save. No changes made',
			'editRide.route' => 'Route',
			'editRide.routeEdit' => 'Change route',
			'editRide.changed' => 'Changed',
			'editRide.reset' => 'Revert',
			'editRide.apply' => 'Apply',
			'editRide.changeLine' => 'Change line',
			'editRide.reselectTo' => 'Pick arrival station again',
			'editRide.needsCheck' => 'Needs check',
			'editRide.multiLineLocked' => 'Multi-line ride · Route locked',
			'editRide.serviceLocked' => 'Through-service ride · Route locked',
			'editRide.unridableHere' => 'Not rideable on this date',
			'editRide.discardTitle' => 'Unsaved changes',
			'editRide.discardBody' => 'Leaving discards your changes',
			'editRide.discard' => 'Discard',
			'editRide.keepEditing' => 'Keep editing',
			'editRide.split' => 'Split ride',
			'editRide.saveBeforeSplit' => 'Save first',
			'editRide.serviceRepick' => 'Repick by service',
			'editRide.journeyHeader' => ({required Object i, required Object n}) => 'Connected ride ${i}/${n}',
			'editRide.journeyOpen' => 'Edit all',
			'editRide.journeyLocked' => 'Part of connected rides · change in Edit all',
			'editRide.journeyInnerEnd' => 'Inner end: change in Edit all',
			'editRide.journeyDate' => 'Date of all connected rides',
			'split.title' => 'Split ride',
			'split.pieces' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: '${n} ride', other: '${n} rides', ), 
			'split.alightedAdded' => ({required Object n}) => 'Got off +${n}',
			'split.copied' => 'Notes, train and other fields copied to every ride',
			'split.lineBoundaries' => 'Line changes',
			'split.transfers' => 'Transfers',
			'split.hiddenSkipped' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: '${n} junction excluded', other: '${n} junctions excluded', ), 
			'split.alightAtCuts' => 'Got off at split stations',
			'split.apply' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: 'Split into ${n}', other: 'Split into ${n}', ), 
			'split.applyNone' => 'Split',
			'split.done' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: 'Split into ${n} ride', other: 'Split into ${n} rides', ), 
			'split.occurrence' => ({required Object n}) => 'visit ${n}',
			'split.cutHere' => 'Split here',
			'split.cutOn' => 'Split',
			'split.pickHint' => 'Pick stations to split at',
			'split.whyNoStop' => 'Trains this way don\'t stop here',
			'split.whyChangesPath' => 'Splitting would change the route',
			'split.failed' => 'Couldn\'t split',
			'lineDetail.soloMap' => 'Show only this line on the map',
			'lineDetail.current' => 'Current',
			'lineDetail.allTime' => 'All time',
			'lineDetail.km' => ({required Object num, required Object den}) => '${num} / ${den} km',
			'lineDetail.completeCurrent' => 'Completed (current)',
			'lineDetail.selfScore' => 'Not in your totals. Progress is for this line alone',
			'lineDetail.selfScoreRoute' => 'Not in your totals. Progress is for this branch alone',
			'lineDetail.open' => 'Line details',
			'lineDetail.record' => 'Log a ride on this line',
			'lineDetail.clear' => 'Clear all rides on this line',
			'lineDetail.hint' => 'Tap a section: ridden or not · Long-press and drag: several sections · Tap a station dot: visited or not · Tap a station name: station details',
			'lineDetail.sectionRidden' => ({required Object from, required Object to}) => '${from} to ${to}, ridden. Tap to clear',
			'lineDetail.sectionOpen' => ({required Object from, required Object to}) => '${from} to ${to}, not ridden. Tap to mark as ridden',
			'lineDetail.stopNode' => ({required Object name}) => 'Mark visit at ${name}',
			'lineDetail.turnedOff' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: 'Updated ${n} ride', other: 'Updated ${n} rides', ), 
			'lineDetail.turnedOn' => 'Marked as ridden',
			'lineDetail.restored' => 'Ride restored',
			'lineDetail.blockedHidden' => 'Would split at a non-station. Edit the ride instead',
			'lineDetail.blockedPath' => 'Would change the ride\'s route or date. Edit the ride instead',
			'lineDetail.blockedNoStop' => 'Would split where trains don\'t stop. Edit the ride instead',
			'lineDetail.blockedOn' => 'Can\'t be marked here. Log it from the station picker',
			'lineDetail.visitAdded' => 'Marked as visited',
			'lineDetail.visitRemoved' => 'Visit removed',
			'lineDetail.visitByRide' => 'From a ride. Edit that ride to change it',
			'lineDetail.undo' => 'Undo',
			'lineDetail.joinsTo' => ({required Object name}) => '${name} →',
			'lineDetail.visitDated' => 'Visit date changed',
			'lineDetail.missing' => 'Line not found',
			'service.kind' => 'Service',
			'service.none' => 'Not running on this date',
			'service.failed' => 'Can\'t be logged. Check the date',
			'train.kind' => 'Named train',
			'train.kinds.shinkansen' => 'Shinkansen',
			'train.kinds.ltdExp' => 'Ltd. Exp.',
			'train.kinds.express' => 'Express',
			'train.kinds.rapid' => 'Rapid',
			'train.kinds.local' => 'Local',
			'train.kinds.liner' => 'Liner',
			'train.kinds.sightseeing' => 'Scenic',
			'train.kinds.night' => 'Night',
			'train.stopsUnknown' => 'Stops unconfirmed · all stations shown',
			'train.partial' => 'Some trains',
			'train.boardOnly' => 'Board only',
			'train.alightOnly' => 'Exit only',
			'train.cannotAlight' => 'Board only · not a destination',
			'train.cannotBoard' => 'Exit only · not an origin',
			'train.noWay' => 'No stop in this direction',
			'train.fullRoute' => 'Full route',
			'train.chooseRoute' => 'Choose route',
			'train.via' => ({required Object name}) => 'via ${name}',
			'train.elsewhere' => 'Other stations · log several lines at once',
			'train.missedLine' => ({required Object line, required Object km}) => '${line} ${km} km',
			'train.missed' => ({required Object lines}) => 'Not ridden: ${lines}',
			'train.oneLine' => '1 line',
			'train.through' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, other: '${n} lines · same train', ), 
			'train.maybeRunning' => 'Service that day unconfirmed',
			'train.beforeConfirmed' => 'Before confirmed dates',
			'train.none' => 'Not rideable that day',
			'train.atStation' => 'Trains stopping here',
			'train.all' => ({required Object n}) => 'All ${n}',
			'train.onLine' => ({required Object n}) => 'Trains on this line · ${n}',
			'train.onLineTitle' => 'Trains on this line',
			'train.pickTitle' => 'Train for this section',
			'train.unset' => 'Not set',
			'train.samePath' => ({required Object km}) => 'Same route · ${km} km',
			'train.otherPath' => ({required Object km, required Object diff}) => 'Other route · ${km} km (${diff})',
			'train.release' => 'Remove train',
			'train.addFailed' => 'Couldn\'t add the train\'s route',
			'train.released' => ({required Object name}) => 'Off the ${name} route · train label removed',
			'train.beforeStart' => 'Not started yet · can\'t save',
			'train.betweenEditions' => 'Not running then · can\'t save',
			'train.afterEnd' => 'Discontinued · can\'t save',
			'train.stopGone' => ({required Object name}) => 'No stop at ${name} · choose again',
			'train.pickAgain' => 'Not reachable that day · choose again',
			'train.wayChanged' => ({required Object via}) => 'Route changed · ${via}',
			'train.wayGone' => 'Route not available · choose again',
			'train.routeLost' => 'Saved route not found · choose again',
			'train.holidays' => 'Weekends & holidays',
			'train.weekdays' => 'Weekdays',
			'train.someDays' => 'Certain days',
			'train.holidaysTag' => 'Weekend/holiday',
			'train.weekdaysTag' => 'Weekdays',
			'train.someDaysTag' => 'Certain days',
			'train.labelOff' => ({required Object name}) => '${name} label removed',
			'confirmDelete.ride' => 'Delete ride?',
			'confirmDelete.rides' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: 'Delete ${n} ride?', other: 'Delete ${n} rides?', ), 
			'confirmDelete.journey' => 'Delete connected rides?',
			'confirmDelete.trip' => 'Delete trip and rides?',
			'confirmDelete.visit' => 'Delete visit?',
			'confirmDelete.tripRides' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: 'Also deletes ${n} ride', other: 'Also deletes ${n} rides', ), 
			'confirmDelete.line' => 'Delete rides on this line?',
			'confirmDelete.lineTrimmed' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: '${n} of them: only the part on this line, the rest stays', other: '${n} of them: only the part on this line, the rest stays', ), 
			'confirmDelete.failed' => 'Couldn\'t delete. No changes made',
			'deleted.fileOldest' => 'Earlier imports',
			'deleted.title' => 'Deleted rides',
			'deleted.empty' => 'No deleted rides',
			'deleted.keep' => ({required Object days}) => 'Restorable for ${days} days after deletion',
			'deleted.restore' => 'Restore',
			'deleted.restored' => 'Ride restored',
			'deleted.fileRides' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: '${n} ride', other: '${n} rides', ), 
			'deleted.fileDelete' => 'Delete all',
			'deleted.fileDeleteTitle' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: 'Delete ${n} ride?', other: 'Delete ${n} rides?', ), 
			'deleted.fileDeleteBody' => ({required Object file, required Object days}) => 'Deletes every ride imported from ${file}. Restore within ${days} days from Deleted rides in Settings',
			'deleted.fileDeleteConfirm' => 'Delete',
			'deleted.fileDeleteCancel' => 'Cancel',
			'deleted.fileDeleted' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: 'Deleted ${n} ride', other: 'Deleted ${n} rides', ), 
			'deleted.restoredOutside' => 'Restored as a separate ride',
			'complete.credit' => 'Logged with noriori',
			'complete.share' => 'Share',
			'complete.close' => 'Close',
			'collection.title' => 'Collection',
			'collection.lines' => 'Lines',
			'collection.operators' => 'Operators',
			'collection.prefs' => 'Prefectures',
			'collection.stations' => 'Stations',
			'collection.stationGoal' => ({required Object n}) => '${n} stations',
			'collection.empty' => 'Nothing yet',
			'collection.closed' => 'Closed',
			'collection.closedEmpty' => 'No ridden sections have closed',
			'collection.closedYear' => ({required Object year}) => 'closed in ${year}',
			'collection.closedUnknown' => 'Closing year unknown',
			'collection.closedAfter' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: '${n} year after your ride', other: '${n} years after your ride', ), 
			'collection.closedTotal' => ({required num n, required Object km}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: '${n} section you can no longer ride · ${km} km', other: '${n} sections you can no longer ride · ${km} km', ), 
			'visits.title' => 'Been there',
			'visits.count' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: '${n} station', other: '${n} stations', ), 
			'visits.split' => ({required Object open, required Object closed}) => '${open} open · ${closed} closed',
			'visits.prefs' => ({required Object n}) => '${n} of 47 prefectures',
			'visits.unknown' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: '${n} station with no prefecture', other: '${n} stations with no prefecture', ), 
			'visits.empty' => 'No stations yet',
			'visits.breakdown' => ({required Object a, required Object b}) => '${a} got on/off · ${b} visits',
			'remaining.title' => 'Unridden sections',
			'remaining.entry' => 'See suggestions',
			'remaining.shortest' => 'Almost complete',
			'remaining.near' => 'Nearby',
			'remaining.operators' => 'By operator',
			'remaining.empty' => 'No sections left',
			'remaining.noneRidden' => 'No lines ridden',
			'remaining.noneStarted' => 'No lines in progress',
			'remaining.nearDenied' => 'Location unavailable. Turn it on in Settings',
			'remaining.nearNone' => ({required Object km}) => 'No unridden sections within ${km} km',
			'remaining.nearAway' => ({required Object km}) => '${km} km away',
			'remaining.openSettings' => 'Open Settings',
			'remaining.openLocation' => 'Location settings',
			'remaining.nearOff' => 'Location services are off. Turn them on in Settings',
			'remaining.nearFailed' => 'Location not found. Weak signal',
			'news.title' => 'Network changes',
			'news.history' => 'Network changes',
			'news.keep' => ({required Object days}) => 'Last ${days} days',
			'news.ok' => 'OK',
			'news.lineOpened' => ({required Object line, required Object km}) => '${line}: ${km} km opened',
			'news.lineClosed' => ({required Object line, required Object km}) => '${line}: ${km} km closed',
			'news.stationOpened' => ({required Object station, required Object line}) => '${station} station opened (${line})',
			'news.stationClosed' => ({required Object station, required Object line}) => '${station} station closed (${line})',
			'news.more' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: 'and ${n} more', other: 'and ${n} more', ), 
			'news.lineReopened' => ({required Object line, required Object km}) => '${line}: ${km} km opened, no longer complete',
			'news.rideDistance' => ({required Object line, required Object before, required Object after}) => '${line} ride: ${before} km → ${after} km',
			'news.rideReview' => ({required Object line}) => 'Check your ${line} ride',
			'news.recordChanges' => 'Record changes',
			'news.networkChanges' => 'Network updates',
			'news.latest' => ({required Object n}) => 'Latest ${n}',
			'transferKind.direct' => 'Transfer',
			'transferKind.indirect' => 'Cross-station transfer',
			'transferKind.walk' => 'Walk transfer',
			'journey.title' => 'Log several lines at once',
			'journey.hint' => 'Pick 2 stations to log the route as a trip',
			'journey.from' => 'From',
			'journey.to' => 'To',
			'journey.swapEnds' => 'Swap From and To',
			'journey.choose' => 'Choose',
			'journey.none' => 'No connecting route',
			'journey.stationHint' => 'Station name',
			'journey.saved' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: 'Saved ${n} ride', other: 'Saved ${n} rides', ), 
			'journey.roundTrip' => 'Round trip',
			'journey.roundTripKm' => ({required Object km}) => 'Round trip ${km} km',
			'journey.wayBackOneWay' => 'No return on this route · one-way section',
			'journey.wayBackStop' => ({required Object name}) => 'No return on this route · ${name}: one direction only',
			'journey.wayBackOther' => 'No return on this route',
			'journey.savedRoundTrip' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: 'Saved round trip · ${n} ride', other: 'Saved round trip · ${n} rides', ), 
			'journey.boundaryAlight' => 'Transferred',
			'journey.boundaryThrough' => 'Through service',
			'journey.boundaryPassed' => 'Passed',
			'journey.boundaryLoading' => 'Checking',
			'journey.seamThrough' => ({required Object date}) => 'Handed over ${date} · through',
			'journey.seamThroughUndated' => 'Handed over · through',
			'journey.seam' => ({required Object date}) => 'Handed over ${date}',
			'journey.seamUndated' => 'Handed over',
			'journey.noStopFrom' => 'No line stops at origin that day',
			'journey.noStopTo' => 'No line stops at destination that day',
			'journey.suspendedMiss' => ({required Object lines}) => '${lines} suspended that day',
			'journey.detour' => ({required Object lines}) => '${lines} suspended · detour',
			'journey.stationIdleDay' => 'No stop that day',
			'journey.stationIdlePeriod' => 'No stop in that period',
			'journey.stationIdleNow' => 'No stop now',
			'journey.linesMore' => ({required Object n}) => '+${n}',
			'journey.route' => 'Route',
			'journey.routesTitle' => 'Routes',
			'journey.routesLoading' => 'Finding other routes',
			'journey.routeOf' => ({required Object i, required Object n}) => '${i}/${n}',
			'journey.changes' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: '${n} transfer', other: '${n} transfers', ), 
			'journey.changesNone' => 'No transfers',
			'journey.throughCount' => ({required Object n}) => '${n} through',
			'journey.via' => 'Via',
			'journey.viaN' => ({required Object n}) => 'Via ${n}',
			'journey.viaAdd' => 'Add via station',
			'journey.viaRemove' => 'Remove via station',
			'journey.viaChange' => 'Transfer here',
			'journey.viaSame' => 'Same as another stop',
			'journey.viaNone' => 'No route via these stations',
			'journey.boundaryStop' => 'Got off',
			'journey.boundaryVia' => 'Via',
			'journey.boundaryStayed' => 'Stayed on the train',
			'journey.figure' => 'Route map',
			'journey.figureExpand' => 'Expand',
			'journey.figureCollapse' => 'Collapse',
			'journey.done' => 'Done',
			'journey.comboChecking' => 'Checking combined route',
			'journey.comboTitle' => 'Combined route',
			'journey.comboAdded' => ({required Object n}) => 'Combined route added · Route ${n}',
			'journey.comboFallback' => ({required Object n}) => 'No combined route · Route ${n} instead',
			'journey.alsoChanged' => ({required Object ranges}) => '${ranges} also changed',
			'journey.span' => ({required Object a, required Object b}) => '${a}–${b}',
			'journey.listSep' => ', ',
			'journey.recordedAs' => ({required Object line}) => 'Recorded as ${line}',
			'journey.autoService' => 'Through route',
			'journey.pickService' => 'Choose service',
			'journey.changeService' => 'Change',
			'journey.servicesCount' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: '${n} service', other: '${n} services', ), 
			'journey.serviceTitle' => 'Services on this section',
			'journey.serviceNote' => 'Display only · Recorded line unchanged',
			'journey.serviceNone' => ({required Object line}) => 'Not set · ${line}',
			'journey.servicePasses' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: 'Passes ${n} station here', other: 'Passes ${n} stations here', ), 
			'journey.serviceAlso' => ({required Object range}) => 'Also covers ${range}',
			'journey.serviceMaybe' => 'Dates uncertain',
			'journey.serviceBundled' => ({required Object range, required Object name}) => '${range} also set to ${name}',
			'journey.noneHint' => 'No route chosen · Tap a route',
			'journey.noRoute' => 'No route chosen',
			'journey.otherRoutes' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: '${n} other route', other: '${n} other routes', ), 
			'journey.sameAsFirst' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: 'Same as 1 · ${n} line', other: 'Same as 1 · ${n} lines', ), 
			'journey.linesShow' => 'Show lines',
			'journey.linesHide' => 'Hide lines',
			'journey.viaStation' => ({required Object name}) => 'via ${name}',
			'journey.viaHint' => 'Not here? Add a via station',
			'journey.viaFull' => 'Change via stations',
			'journey.stops' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: '${n} stop', other: '${n} stops', ), 
			'journey.linesCount' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: '${n} line', other: '${n} lines', ), 
			'journey.candidate' => ({required Object n}) => 'Route ${n}',
			'journey.stopBoard' => 'Board',
			'journey.stopExit' => 'Exit',
			'journey.walkStart' => ({required Object kind}) => '${kind} at start',
			'journey.walkEnd' => ({required Object kind}) => '${kind} at end',
			'journey.notRecorded' => 'Not recorded',
			'journey.editTitle' => 'Edit connected rides',
			'journey.editSave' => 'Save',
			'journey.storedRoute' => 'Saved route',
			'journey.storedRestore' => 'Back to saved route',
			'journey.datesDiffer' => 'Dates differ · editing sets one date',
			'journey.serviceCleared' => 'Service not running that day · cleared',
			'journey.memoLoss' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: '${n} ride with notes will be deleted · kept in Deleted rides for 30 days', other: '${n} rides with notes will be deleted · kept in Deleted rides for 30 days', ), 
			'journey.memoMoved' => 'Notes move to a changed ride',
			'journey.editConfirm' => 'Before saving',
			'journey.editDelete' => 'Delete connected rides',
			'journey.editSaved' => 'Connected rides updated',
			'journey.editStale' => 'Rides changed meanwhile · reopen to edit',
			'journey.overlapHint' => 'Needs check · pick a route to tidy up',
			'journey.dateLines' => ({required Object from, required Object to}) => 'Lines changed: ${from} → ${to}',
			'journey.dateLinesNow' => ({required Object lines}) => 'Lines changed: ${lines}',
			'journey.dateTransferLost' => ({required Object stations}) => 'Transfer mark removed: ${stations}',
			'journey.dateTransferForced' => ({required Object stations}) => 'Transfer required: ${stations}',
			'journey.splitMerged' => 'Split rides merge into one per line',
			'journey.gapNote' => 'Gap in the route · pick a route to connect',
			'journey.pairNote' => 'Boarding differs between rides · saving matches them',
			'years.title' => 'By year',
			'years.activity' => 'Activity',
			'years.distance' => 'Distance',
			'years.count' => 'Rides',
			'years.fresh' => 'New sections',
			'years.busiest' => 'Busiest year',
			'years.undated' => 'No date',
			'years.undatedHint' => 'Not in the chart or calendar',
			'years.empty' => 'No dated rides yet',
			'years.activityHint' => 'Darker days had more rides',
			'years.noRides' => 'No rides',
			'years.rides' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: '${n} ride', other: '${n} rides', ), 
			'years.monthHead.0' => 'Jan',
			'years.monthHead.1' => 'Feb',
			'years.monthHead.2' => 'Mar',
			'years.monthHead.3' => 'Apr',
			'years.monthHead.4' => 'May',
			'years.monthHead.5' => 'Jun',
			'years.monthHead.6' => 'Jul',
			'years.monthHead.7' => 'Aug',
			'years.monthHead.8' => 'Sep',
			'years.monthHead.9' => 'Oct',
			'years.monthHead.10' => 'Nov',
			'years.monthHead.11' => 'Dec',
			'years.weekHead.0' => 'Mon',
			'years.weekHead.1' => 'Wed',
			'years.weekHead.2' => 'Fri',
			'trip.make' => 'Group into a trip',
			'trip.nameTitle' => 'Trip name',
			'trip.nameHint' => 'Kansai trip',
			'trip.save' => 'Save',
			'trip.rename' => 'Rename',
			'trip.dissolve' => 'Ungroup trip',
			'trip.dissolveHint' => 'Removes the group. Rides stay',
			'trip.dissolved' => 'Trip ungrouped',
			'trip.made' => 'Grouped into a trip',
			'trip.empty' => 'No trips yet',
			'trip.emptyHint' => 'Long-press rides to group them into a trip',
			'trip.rides' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: '${n} ride', other: '${n} rides', ), 
			'trip.delete' => 'Delete trip and rides',
			'trip.deleted' => 'Trip and rides deleted',
			'trip.missing' => 'Trip not found',
			'mapSheet.beyond' => 'Closed section beyond this station',
			'mapSheet.unlocated' => 'Exact location unknown',
			'mapSheet.rideCount' => ({required Object count}) => 'Your rides: ${count}',
			'mapSheet.viewSection' => 'View section',
			'mapSheet.unmapped' => 'Not on map',
			'mapSheet.visited' => 'I\'ve been to this station',
			'mapSheet.visitedHint' => 'Not counted toward completion. Fills the dot only',
			'mapSheet.visitedTone' => ({required Object tone}) => 'I\'ve been to this station · ${tone}',
			'mapSheet.noVisits' => 'No visits yet · Tap a station on the map or line detail to add',
			'mapSheet.pickerLabel' => 'Lines through this spot',
			'mapSheet.partlyClosed' => 'Closed here',
			'mapSheet.closed' => 'Closed line',
			'mapSheet.lineInfo' => ({required Object line}) => '${line} line details',
			'countryNames.0' => 'Russia',
			'countryNames.1' => 'South Korea',
			'countryNames.2' => 'North Korea',
			'countryNames.3' => 'China',
			'countryNames.4' => 'Taiwan',
			'countryNames.5' => 'Philippines',
			'prefNames.0' => 'Hokkaido',
			'prefNames.1' => 'Aomori',
			'prefNames.2' => 'Iwate',
			'prefNames.3' => 'Miyagi',
			'prefNames.4' => 'Akita',
			'prefNames.5' => 'Yamagata',
			'prefNames.6' => 'Fukushima',
			'prefNames.7' => 'Ibaraki',
			'prefNames.8' => 'Tochigi',
			'prefNames.9' => 'Gunma',
			'prefNames.10' => 'Saitama',
			'prefNames.11' => 'Chiba',
			'prefNames.12' => 'Tokyo',
			'prefNames.13' => 'Kanagawa',
			'prefNames.14' => 'Niigata',
			'prefNames.15' => 'Toyama',
			'prefNames.16' => 'Ishikawa',
			'prefNames.17' => 'Fukui',
			'prefNames.18' => 'Yamanashi',
			'prefNames.19' => 'Nagano',
			'prefNames.20' => 'Gifu',
			'prefNames.21' => 'Shizuoka',
			'prefNames.22' => 'Aichi',
			'prefNames.23' => 'Mie',
			'prefNames.24' => 'Shiga',
			'prefNames.25' => 'Kyoto',
			'prefNames.26' => 'Osaka',
			'prefNames.27' => 'Hyogo',
			'prefNames.28' => 'Nara',
			'prefNames.29' => 'Wakayama',
			'prefNames.30' => 'Tottori',
			'prefNames.31' => 'Shimane',
			'prefNames.32' => 'Okayama',
			'prefNames.33' => 'Hiroshima',
			'prefNames.34' => 'Yamaguchi',
			'prefNames.35' => 'Tokushima',
			'prefNames.36' => 'Kagawa',
			'prefNames.37' => 'Ehime',
			'prefNames.38' => 'Kochi',
			'prefNames.39' => 'Fukuoka',
			'prefNames.40' => 'Saga',
			'prefNames.41' => 'Nagasaki',
			'prefNames.42' => 'Kumamoto',
			'prefNames.43' => 'Oita',
			'prefNames.44' => 'Miyazaki',
			'prefNames.45' => 'Kagoshima',
			'prefNames.46' => 'Okinawa',
			_ => null,
		} ?? switch (path) {
			'date.months.0' => 'Jan',
			'date.months.1' => 'Feb',
			'date.months.2' => 'Mar',
			'date.months.3' => 'Apr',
			'date.months.4' => 'May',
			'date.months.5' => 'Jun',
			'date.months.6' => 'Jul',
			'date.months.7' => 'Aug',
			'date.months.8' => 'Sep',
			'date.months.9' => 'Oct',
			'date.months.10' => 'Nov',
			'date.months.11' => 'Dec',
			'date.day' => ({required Object month, required Object day, required Object year}) => '${month} ${day}, ${year}',
			'date.month' => ({required Object month, required Object year}) => '${month} ${year}',
			'pack.inUse' => 'In use',
			'pack.check' => 'Check for new data',
			'pack.checking' => 'Checking',
			'pack.upToDate' => 'Up to date',
			'pack.available' => ({required Object edition}) => 'New data ${edition}',
			'pack.size' => ({required Object size}) => 'Download size ${size} MB',
			'pack.download' => 'Download',
			'pack.downloading' => ({required Object percent}) => 'Downloading ${percent}%',
			'pack.cancel' => 'Cancel',
			'pack.verifying' => 'Verifying',
			'pack.installed' => ({required Object edition}) => 'New data ready: ${edition}',
			'pack.installedHint' => 'Applied automatically on next launch',
			'pack.apply' => 'Apply now',
			'pack.refusedSignature' => 'Signature check failed. Not downloaded',
			'pack.refusedFormat' => 'Invalid data format. Not downloaded',
			'pack.refusedDowngrade' => 'Older than data seen before. Not downloaded',
			'pack.needsApp' => 'New data needs an app update',
			'pack.noSpace' => ({required Object size}) => 'Not enough storage. Needs ${size} MB',
			'pack.failed' => 'Download failed. Current data unchanged',
			'pack.checkFailed' => 'Couldn\'t connect. Check your network',
			'pack.noRelease' => 'No published update yet. Current version kept',
			'pack.cancelled' => 'Download cancelled',
			'pack.hint' => 'Downloads only when you tap. Applied after a signature check',
			'pack.retry' => 'Try again',
			'pack.recheck' => 'Check again',
			'pack.details' => 'Details',
			'planned.badge' => 'Planned',
			'planned.daysLeft' => ({required Object n}) => 'D-${n}',
			'planned.legend' => 'Upcoming',
			'planned.dateNote' => 'Counts as ridden from 0:00 JST that day',
			'planned.exactDay' => 'Planned rides need a full date',
			'planned.tooFar' => 'Up to 1 year ahead',
			'planned.save' => 'Save plan',
			'planned.added' => 'Plan added',
			'planned.ticket' => 'Upcoming ticket',
			'planned.newKm' => ({required Object km}) => 'New when ridden: ${km} km',
			'planned.noNew' => 'No new sections',
			'planned.becomes' => 'Planned rides stay out of stats',
			'planned.bannerTitle' => ({required Object n}) => 'Past plans: ${n}',
			'planned.bannerBody' => 'Keep if ridden; edit or delete if not',
			'planned.keep' => 'Keep',
			'planned.tripKm' => ({required Object ridden, required Object planned}) => '${ridden} km (+${planned} km planned)',
			'planned.summary' => ({required num n, required Object km}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: 'Upcoming: ${n} ride · ${km} km', other: 'Upcoming: ${n} rides · ${km} km', ), 
			'planned.exportSkipped' => ({required Object n}) => '${n} planned excluded',
			'planned.section' => 'Rides',
			'planned.ridden' => 'Ridden',
			'planned.plus' => ({required Object n}) => '+${n} planned',
			'station.open' => 'Station details',
			'station.expand' => 'Expand station details',
			'station.collapse' => 'Collapse station details',
			'station.summary' => 'Show summary only',
			'station.close' => 'Close',
			'station.missing' => 'Station not found',
			'station.number' => ({required Object line, required Object number}) => '${line}, station number ${number}',
			'station.numberOnly' => ({required Object number}) => 'Station number ${number}',
			'station.formerNumber' => ({required Object line, required Object number}) => '${line}, former station number ${number}',
			'station.until' => ({required Object year}) => '~${year}',
			'station.visited' => 'Visited',
			'station.rides' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: '${n} ride', other: '${n} rides', ), 
			'station.closed' => 'Closed',
			'station.before' => 'Not open yet',
			'station.otherLines' => 'Other lines at this station',
			'station.more' => ({required Object name, required Object n}) => '${name} +${n}',
			'station.nextTo' => ({required Object names}) => 'Next to ${names}',
			'station.visits' => 'Visits',
			'station.editDate' => 'Edit visit date',
			'station.history' => 'History',
			'station.allEvents' => ({required Object n}) => 'Show all ${n}',
			'station.opened' => 'Opened',
			'station.closing' => 'Closed',
			'station.lineOpened' => ({required Object lines}) => '${lines} service began',
			'station.lineClosed' => ({required Object lines}) => '${lines} service ended',
			'station.lastDay' => ({required Object date}) => 'Last day of service ${date}',
			'station.downgraded' => 'Passenger service ended. Now a signal station or junction',
			'station.moved' => 'Relocated',
			'station.suspended' => 'Service suspended',
			'station.resumed' => 'Service resumed',
			'station.onLines' => ({required Object lines, required Object what}) => '${lines}: ${what}',
			'station.renamed' => ({required Object from, required Object to}) => 'Name ${from} → ${to}',
			'station.renumbered' => ({required Object from, required Object to}) => 'Station number ${from} → ${to}',
			'station.beforeMove' => 'Station before relocation',
			'station.afterMove' => 'Station after relocation',
			'station.info' => 'Station info',
			'station.pref' => 'Prefecture',
			'station.location' => 'Location',
			'station.operators' => 'Operators',
			'station.lineTypes' => 'Line types',
			'station.lineNames' => 'Names by line',
			'station.aliases' => 'Other names',
			'station.formerNames' => 'Former names',
			'station.listed' => ({required Object line, required Object name}) => '${line}: ${name}',
			'station.services' => ({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: 'Service', other: 'Services', ), 
			'station.runsAs' => ({required Object name}) => 'Runs as ${name}',
			'station.runsSpan' => ({required Object span}) => '${span} service',
			_ => null,
		};
	}
}
