/// 조용히 끝나던 한도를 지켜본다 (9회차 앱 2차 점검 B11).
///
/// 이어 그리기의 반복 횟수나 단순 경로의 개수처럼 「이만큼이면 충분하다」로 둔 한도는 닿아도 결과가
/// 조금 모자랄 뿐 오류가 나지 않는다. 그래서 닿았다는 사실이 어디에도 남지 않았다. 닿으면 여기로 알리고,
/// 전 노선을 도는 시험이 [hits]가 0인지 본다. core는 I/O가 없어 기록은 앱이 [onHit]에 꽂는다.
abstract final class LimitWatch {
  /// 한도에 닿은 횟수.
  static int hits = 0;

  /// 닿았을 때 부른다. 앱이 로그 함수를 꽂는다.
  static void Function(String what)? onHit;

  static void hit(String what) {
    hits++;
    onHit?.call(what);
    // 개발 중에는 바로 멈춘다. 릴리스에서는 모자란 결과로 계속 간다
    assert(false, '한도에 닿음: $what');
  }
}
