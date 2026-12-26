/// 노선 기호 그림의 갈래 (팩 `emblem.show`). 운영사 파일 → 원본의 윤곽을 옮긴 벡터 → 공통 글자 배지 차례로 내려간다.
enum EmblemShow {
  official,
  vector,
  common;

  static EmblemShow parse(String? value) => switch (value) {
        'official' => official,
        'vector' => vector,
        _ => common,
      };
}

/// 운영사 파일에서 오릴 원(파일의 화소).
typedef EmblemCircle = ({double x, double y, double radius});

/// 노선 기호 그림 하나 (팩 `emblem` 표, docs/research/v1.1.0-line-emblems.md).
///
/// 어느 그림을 어떻게 보일지는 모두 팩의 값이다. 갈래·그림 파일·너비를 바꾸는 데 앱 코드는 필요 없다.
/// 그림 자체는 앱 자산이고, 팩이 가리키는 그림이 앱에 없으면 화면이 다음 갈래로 내려간다.
final class LineEmblem {
  const LineEmblem({
    required this.id,
    required this.show,
    this.official,
    this.vector,
    this.combineVector,
    this.aspect = 1,
    this.circle,
    this.rim = 0,
    this.clear = 0,
    this.minSize = 16,
  });

  final String id;
  final EmblemShow show;

  /// 운영사 파일의 이름(「운영사/기호.jpg」).
  final String? official;

  /// 벡터의 이름(「운영사/기호」).
  final String? vector;

  /// 역 번호와 이어 그릴 때 [vector] 대신 쓰는 벡터. [vector]에 견본 번호(00)가 든 기호에만 있고, 없으면 [vector] 그대로다.
  final String? combineVector;

  /// 역 번호와 이어 그릴 때의 벡터.
  String? get numberVector => combineVector ?? vector;

  /// 그림의 너비 ÷ 높이.
  final double aspect;

  /// 운영사 파일에서 기호의 바깥 원(파일의 화소). 원 밖의 바탕은 그리지 않는다.
  final EmblemCircle? circle;

  /// 둥근 기호의 둘레에 두르는 흰 원의 폭(반지름의 배수). 운영사 지침이 정한 기호에만 있고 0이면 없다.
  final double rim;

  /// 이름이나 다른 기호를 두지 않는 옆 둘레(기호 높이의 배수). 빈자리일 뿐 아무것도 그리지 않는다.
  final double clear;

  /// 가장 작은 기호 높이(dp). 이보다 작게 그릴 자리면 화면이 색 칩을 쓴다.
  final double minSize;

  @override
  bool operator ==(Object other) =>
      other is LineEmblem &&
      other.id == id &&
      other.show == show &&
      other.official == official &&
      other.vector == vector &&
      other.combineVector == combineVector &&
      other.aspect == aspect &&
      other.circle == circle &&
      other.rim == rim &&
      other.clear == clear &&
      other.minSize == minSize;

  @override
  int get hashCode => Object.hash(id, show, official, vector, combineVector, aspect, circle, rim, clear, minSize);

  @override
  String toString() => 'LineEmblem($id ${show.name})';
}
