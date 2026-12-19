/// 지도에서 탄 선과 점을 칠하는 갈래 (DESIGN §7.1·§7.2). 사업자 분류(§2.5)가 `jr`인 회사(JR 6사와 国鉄)는 녹색,
/// 그 밖의 회사는 파랑이다. 지금 달리지 않는 구간은 회사와 상관없이 빨강이라 이 갈래에 들지 않는다.
///
/// 역 방문(`visit.tone`)도 이 갈래로 환승역의 반쪽을 고른다. DB와 백업에는 [code]로 적는다.
enum RailTone {
  jr,
  other;

  /// DB·백업에 적는 값. `'jr'` 또는 `'other'`.
  String get code => name;

  /// [code]를 읽는다. 없거나 모르는 값이면 null(갈래를 가리지 않은 방문)이다.
  static RailTone? parse(String? code) => switch (code) {
        'jr' => RailTone.jr,
        'other' => RailTone.other,
        _ => null,
      };

  /// 반대 갈래.
  RailTone get opposite => this == RailTone.jr ? RailTone.other : RailTone.jr;
}
