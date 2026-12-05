/// 고를 수 있는 데이터 팩 하나. 활성 판은 저장하지 않고 시작할 때마다 계산한다.
final class PackCandidate {
  const PackCandidate({
    required this.edition,
    required this.schemaVersion,
    required this.fromAssets,
    this.minAppBuild = 0,
    this.content = '',
  });

  /// `2026-11-03` 또는 같은 날의 고침 판 `2026-11-03.5`.
  final String edition;
  final int schemaVersion;
  final bool fromAssets;

  /// 이 팩을 읽을 수 있는 가장 낮은 앱 빌드 번호(매니페스트 `min_app_build`). 적지 않은 팩은 0이다.
  final int minAppBuild;

  /// 내용의 지문(파일 이름·해시·크기). 판 이름이 같은 두 팩이 같은 내용인지 가린다.
  final String content;
}

/// 판의 순서. 날짜가 같으면 고침 번호를 수로 비교한다. 없으면 0번이다.
int compareEditions(String a, String b) {
  (String, int) parts(String edition) {
    final at = edition.indexOf('.');
    if (at < 0) return (edition, 0);
    return (edition.substring(0, at), int.tryParse(edition.substring(at + 1)) ?? 0);
  }

  final (dayA, numberA) = parts(a);
  final (dayB, numberB) = parts(b);
  final day = dayA.compareTo(dayB);
  return day != 0 ? day : numberA.compareTo(numberB);
}

/// 앱이 지원하는 스키마이고 이 앱 빌드([appBuild])가 읽을 수 있는 팩 가운데 가장 높은 판.
///
/// 앱 자산과 판 이름이 같은 폴더 판은 내용까지 같을 때만 쓴다(다시 복사하지 않으려고). 내용이 다르면 앱 자산이다:
/// 판 이름을 올리지 않고 내용만 바뀐 앱이 올라왔을 때 옛 내용의 팩이 남지 않는다 (9회차 점검 A22).
/// 앱 자산은 그 앱이 지원하는 스키마이므로 후보가 비는 일은 없다.
PackCandidate choosePack({
  required PackCandidate assets,
  required Iterable<PackCandidate> folders,
  required int supportedSchema,
  required int appBuild,
}) {
  var best = assets;
  for (final pack in folders) {
    if (pack.schemaVersion != supportedSchema) continue;
    if (pack.minAppBuild > appBuild) continue;
    if (compareEditions(pack.edition, assets.edition) == 0 && pack.content != assets.content) continue;
    final order = compareEditions(pack.edition, best.edition);
    if (order > 0 || (order == 0 && best.fromAssets)) best = pack;
  }
  return best;
}
