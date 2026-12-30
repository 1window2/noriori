/// 긴 계산을 화면이 멎지 않게 끊어 간다. 마지막으로 쉰 뒤 [limit]를 넘겼을 때만 한 번 자리를 내준다.
/// 자리를 내준 사이 화면이 닫혔을 수 있으므로 부르는 쪽이 돌아온 뒤 `mounted`를 본다.
final class TimeSlice {
  TimeSlice({this.limit = const Duration(milliseconds: 8)});

  final Duration limit;
  final _since = Stopwatch()..start();

  Future<void> rest() async {
    if (_since.elapsed < limit) return;
    await Future<void>.delayed(Duration.zero);
    _since.reset();
  }
}
