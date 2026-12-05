import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

// 기준: tools/appsim.py의 edtf_range, state_on, normalize_date.
void main() {
  group('DateSpan', () {
    test('하루, 달, 해, 연대', () {
      expect(DateSpan.parse('1985-05-01').lo, '1985-05-01');
      expect(DateSpan.parse('1985-05-01').isDay, isTrue);
      expect(DateSpan.parse('2024-02-XX').hi, '2024-02-29');
      expect(DateSpan.parse('2023-02-XX').hi, '2023-02-28');
      expect(DateSpan.parse('1900-02-XX').hi, '1900-02-28');
      expect(DateSpan.parse('1985-XX-XX').lo, '1985-01-01');
      expect(DateSpan.parse('1985-XX-XX').hi, '1985-12-31');
      expect(DateSpan.parse('201X-XX-XX').lo, '2010-01-01');
      expect(DateSpan.parse('201X-XX-XX').hi, '2019-12-31');
      expect(DateSpan.parse('201X-XX-XX').isDay, isFalse);
    });

    test('100년과 범위 [A..B]', () {
      final century = DateSpan.parse('19XX-XX-XX');
      expect((century.lo, century.hi), ('1900-01-01', '1999-12-31'));
      final range = DateSpan.parse('[1950-XX-XX..1965-04-XX]');
      expect((range.lo, range.hi), ('1950-01-01', '1965-04-30'));
      expect(DateSpan.parse('[..1950-12-31]').lo, '0000-01-01');
      expect(DateSpan.parse('[1960-03-XX..]').hi, DateSpan.maxDate);
      expect(() => DateSpan.parse('[1970-XX-XX..1960-XX-XX]'), throwsFormatException);
    });

    test('ongoing은 끝이 없다', () {
      expect(DateSpan.parse('ongoing').hi, DateSpan.maxDate);
    });

    test('해석할 수 없는 값은 거부한다', () {
      expect(() => DateSpan.parse('1985/05/01'), throwsFormatException);
      expect(() => DateSpan.parse('XXXX-XX-XX'), throwsFormatException);
      expect(() => DateSpan.parse('19X5-XX-XX'), throwsFormatException);
    });
  });

  group('normalizeRideDate', () {
    test('기준일 앞은 날짜 모름', () {
      expect(normalizeRideDate(DateSpan.parse('1949-12-31'), floor: defaultFloorDate), isNull);
      expect(normalizeRideDate(DateSpan.parse('1950-01-01'), floor: defaultFloorDate), isNotNull);
    });

    test('범위가 기준일에 걸쳐도 날짜 모름', () {
      expect(normalizeRideDate(DateSpan.parse('1949-XX-XX'), floor: defaultFloorDate), isNull);
      expect(normalizeRideDate(DateSpan.parse('194X-XX-XX'), floor: defaultFloorDate), isNull);
      expect(normalizeRideDate(DateSpan.parse('1950-XX-XX'), floor: defaultFloorDate), isNotNull);
      expect(normalizeRideDate(DateSpan.parse('195X-XX-XX'), floor: defaultFloorDate), isNotNull);
    });
  });

  group('stateOfPeriod', () {
    const open = '1950-06-01';
    const close = '2000-06-01';
    PeriodState on(String? d) => stateOfPeriod(
          d == null ? null : DateSpan.parse(d),
          const NetPeriod.fromRow(fromLo: open, fromHi: open, toLo: close, toHi: close),
        );

    test('날짜 없음', () => expect(on(null), PeriodState.unknown));
    test('기간 안', () {
      expect(on('1985-05-01'), PeriodState.yes);
      expect(on('2000-05-31'), PeriodState.yes);
      expect(on('199X-XX-XX'), PeriodState.yes);
    });
    test('개업 전', () => expect(on('194X-XX-XX'), PeriodState.before));
    test('폐지일부터는 뒤', () {
      expect(on('2000-06-01'), PeriodState.after);
      expect(on('2001-XX-XX'), PeriodState.after);
    });
    test('범위가 경계에 걸치면 maybe', () {
      expect(on('1950-XX-XX'), PeriodState.maybe);
      expect(on('195X-XX-XX'), PeriodState.maybe);
      expect(on('2000-XX-XX'), PeriodState.maybe);
    });
    test('개업일을 범위로만 알면 그 범위 안은 maybe', () {
      const period = NetPeriod.fromRow(fromLo: NetPeriod.minDate, fromHi: '1990-01-01', toLo: close, toHi: close);
      expect(stateOfPeriod(DateSpan.parse('1985-05-01'), period), PeriodState.maybe);
      expect(stateOfPeriod(DateSpan.parse('1995-05-01'), period), PeriodState.yes);
    });
    test('폐지일 불확실', () {
      expect(
        stateOfPeriod(
          DateSpan.parse('1985-XX-XX'),
          const NetPeriod.fromRow(fromLo: open, fromHi: open, toLo: '1985-01-01', toHi: '1986-12-31'),
        ),
        PeriodState.maybe,
      );
    });
  });

  group('jstDate', () {
    test('UTC 15시는 JST 다음 날이다', () {
      final at = DateTime.utc(2026, 11, 1, 15).millisecondsSinceEpoch;
      expect(jstDate(at), '2026-11-02');
    });
    test('UTC 14시 59분은 같은 날이다', () {
      final at = DateTime.utc(2026, 11, 1, 14, 59).millisecondsSinceEpoch;
      expect(jstDate(at), '2026-11-01');
    });
  });

  test('다음 JST 자정까지 남은 시간', () {
    final noon = DateTime.utc(2026, 11, 2, 3).millisecondsSinceEpoch;
    expect(millisToNextJstDay(noon), const Duration(hours: 12).inMilliseconds);
    final midnight = DateTime.utc(2026, 11, 1, 15).millisecondsSinceEpoch;
    expect(millisToNextJstDay(midnight), const Duration(hours: 24).inMilliseconds);
    expect(jstDate(noon + millisToNextJstDay(noon)), '2026-11-03');
  });

  test('아는 만큼만 해를 쓴다', () {
    expect(yearLabel('2017-03-04', '2017-03-04'), '2017');
    expect(yearLabel('2017-01-01', '2017-12-31'), '2017');
    expect(yearLabel('1970-01-01', '1979-12-31'), '197?');
    expect(yearLabel('1970-01-01', '1985-12-31'), '?');
    expect(yearLabel(null, null), '?');
    // 다음 해 1월 1일에서 끝나는 범위는 그 해다 (DESIGN §5.4, 10회차 G1 kanto_2-014 武田)
    expect(yearLabel('1949-09-01', '1950-01-01'), '1949');
    expect(yearLabel('1949-09-01', '1950-01-02'), '?');
  });

  test('숫자가 아닌 입력과 없는 달은 형식 오류다', () {
    expect(() => parseDateInput('+201'), throwsFormatException);
    expect(() => parseDateInput('20-15'), throwsFormatException);
    expect(() => DateSpan.parse('2015-13-XX'), throwsFormatException);
    expect(() => DateSpan.parse('2015-00-XX'), throwsFormatException);
  });

  test('연대를 입력할 수 있다', () {
    for (final text in ['198X', '198x', '1980s', '1980년대', '1980年代']) {
      expect(parseDateInput(text), '198X-XX-XX');
    }
    expect(DateSpan.parse('198X-XX-XX').lo, '1980-01-01');
  });

  test('기준일에 끝난 것은 그 전에 있던 것이다', () {
    expect(endsBeforeFloor('1950-01-01', floor: defaultFloorDate), isTrue);
    expect(endsBeforeFloor('1950-01-02', floor: defaultFloorDate), isFalse);
    // 기준일은 팩이 정한다. 다른 기준일이면 답도 따라간다
    expect(endsBeforeFloor('1950-01-02', floor: '1960-01-01'), isTrue);
  });

  test('하루 전 날짜', () {
    expect(dayBefore('1987-04-01'), '1987-03-31');
    expect(dayBefore('1988-03-01'), '1988-02-29');
  });

  test('다음 해 1월 1일에서 끝나는 범위는 그 해 안이다', () {
    expect(sameYear('1949-09-01', '1950-01-01'), isTrue);
    expect(sameYear('1949-09-01', '1950-01-02'), isFalse);
  });

  test('앞날 탑승일은 받지 않는다', () {
    expect(parseRideInput('2026-12-01', today: '2026-12-01'), '2026-12-01');
    expect(() => parseRideInput('2026-12-02', today: '2026-12-01'), throwsFormatException);
  });
}
