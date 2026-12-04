/// [value]를 [min]과 [max] 사이로 맞춘다. 자리가 모자라 [max]가 [min]보다 작으면 [max]다.
///
/// `num.clamp`는 아래 한도가 위 한도보다 크면 던진다. 화면 폭에서 뺀 값을 위 한도로 쓰는 곳(말풍선의 왼쪽 자리, 막대의 가장 짧은 길이)은
/// 분할 화면·화면 확대처럼 폭이 아주 좁을 때 그 꼴이 되므로 이 함수를 쓴다 (9회차 4차 점검 R4B-09).
double fitWithin(double value, double min, double max) => max < min ? max : value.clamp(min, max).toDouble();
