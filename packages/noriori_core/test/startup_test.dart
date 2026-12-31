import 'package:noriori_core/noriori_core.dart';
import 'package:test/test.dart';

const assets = PackCandidate(edition: '2026-11-02', schemaVersion: 1, fromAssets: true, content: 'a');

PackCandidate folder(String edition, {int schema = 1, int minAppBuild = 0, String content = 'a'}) =>
    PackCandidate(edition: edition, schemaVersion: schema, fromAssets: false, minAppBuild: minAppBuild, content: content);

BackupFileView file(String name, {bool readable = true, bool noop = true, bool premerge = false}) =>
    BackupFileView(name: name, readable: readable, mergeChangesNothing: noop, premerge: premerge);

void main() {
  group('choosePack', () {
    PackCandidate pick(List<PackCandidate> folders, {int appBuild = 4}) =>
        choosePack(assets: assets, folders: folders, supportedSchema: 1, appBuild: appBuild);

    test('폴더가 비면 앱 자산', () => expect(pick(const []).fromAssets, isTrue));
    test('가장 높은 판', () {
      expect(pick([folder('2026-12-01'), folder('2027-01-01')]).edition, '2027-01-01');
    });
    test('낮은 판은 자산에 진다', () => expect(pick([folder('2026-01-01')]).fromAssets, isTrue));
    test('같은 판이고 내용도 같으면 폴더', () => expect(pick([folder('2026-11-02')]).fromAssets, isFalse));
    test('판 이름이 같아도 내용이 다르면 앱 자산', () {
      // 판 이름을 올리지 않고 내용만 바뀐 앱이 올라왔다. 폴더의 옛 내용을 쓰지 않는다 (A22)
      expect(pick([folder('2026-11-02', content: 'b')]).fromAssets, isTrue);
      expect(pick([folder('2026-11-02.0', content: 'b')]).fromAssets, isTrue, reason: '고침 번호 0은 번호 없음과 같은 판이다');
    });
    test('더 새 앱을 요구하는 판은 고르지 않는다', () {
      expect(pick([folder('2027-01-01', minAppBuild: 5)]).fromAssets, isTrue);
      expect(pick([folder('2027-01-01', minAppBuild: 5)], appBuild: 5).edition, '2027-01-01');
      expect(pick([folder('2027-01-01', minAppBuild: 5), folder('2026-12-01', minAppBuild: 4)]).edition, '2026-12-01');
    });
    test('지원 안 하는 스키마는 고르지 않는다', () {
      expect(pick([folder('2099-01-01', schema: 2)]).fromAssets, isTrue);
    });
  });

  group('decideUserDb', () {
    UserDbAction decide(UserDbProbe probe, {bool quarantine = false}) => decideUserDb(
          probe: probe,
          quarantinePresent: quarantine,
          appUserVersion: 3,
        );

    test('파일이 없으면 연다', () => expect(decide(const UserDbAbsent()), UserDbAction.open));
    test('같은 버전이면 연다', () => expect(decide(const UserDbReadable(3)), UserDbAction.open));
    test('0은 만들어지지 않은 DB', () => expect(decide(const UserDbReadable(0)), UserDbAction.open));
    test('낮으면 마이그레이션', () => expect(decide(const UserDbReadable(2)), UserDbAction.migrate));
    test('높으면 앱 갱신', () {
      expect(decide(const UserDbReadable(4)), UserDbAction.askAppUpdate);
    });
    test('손상이면 격리', () => expect(decide(const UserDbCorrupt()), UserDbAction.quarantine));
    test('다른 오류는 손상이 아니다', () {
      expect(decide(const UserDbUnavailable('권한')), UserDbAction.retryLater);
      expect(decide(const UserDbUnavailable('FULL', noSpace: true)), UserDbAction.retryLater);
      expect(const UserDbUnavailable('권한').noSpace, isFalse);
    });
    test('격리 파일이 있으면 어떤 상태든 빈 DB로 넘어가지 않는다', () {
      for (final probe in const [UserDbAbsent(), UserDbReadable(3), UserDbCorrupt()]) {
        expect(decide(probe, quarantine: true), UserDbAction.holdRestoreOnly);
      }
    });
  });

  group('rotationVictims', () {
    test('세 개 이하면 지우지 않는다', () {
      expect(rotationVictims([file('a'), file('b'), file('c')]), isEmpty);
    });

    test('넘치면 오래된 무변경 파일부터', () {
      expect(rotationVictims([file('a'), file('b'), file('c'), file('d')]), ['a']);
    });

    test('방금 쓴 파일은 지우지 않는다', () {
      final files = [file('a', noop: false), file('b', noop: false), file('c', noop: false), file('d')];
      expect(rotationVictims(files), isEmpty);
    });

    test('재설치 뒤 옛 기록이 든 파일은 남는다', () {
      final files = [
        file('old1', noop: false),
        file('old2', noop: false),
        file('old3', noop: false),
        file('new1'),
        file('new2'),
      ];
      expect(rotationVictims(files), ['new1']);
    });

    test('읽지 못한 파일은 지우지 않고 세지도 않는다', () {
      final files = [
        file('cloud1', readable: false, noop: false),
        file('cloud2', readable: false, noop: false),
        file('cloud3', readable: false, noop: false),
        file('a'),
        file('b'),
        file('c'),
      ];
      expect(rotationVictims(files), isEmpty);
    });

    test('읽을 수 있는 파일 3개를 유지한다', () {
      final files = [
        file('cloud', readable: false, noop: false),
        file('a'),
        file('b'),
        file('c'),
        file('d'),
      ];
      expect(rotationVictims(files), ['a']);
    });

    test('빈 폴더', () => expect(rotationVictims(const []), isEmpty));

    test('병합 직전 스냅샷은 회전이 지우지도 세지도 않는다', () {
      final snap = file('snap', premerge: true);
      // 스냅샷이 어디에 끼어 있든 보통 파일은 그대로 3개가 남는다
      expect(rotationVictims([file('a'), file('b'), file('c'), snap, file('d')]), ['a']);
      expect(rotationVictims([file('c'), snap, file('d'), file('e'), file('f')]), ['c']);
      // 회전을 몇 번 겪어도 같다. 스냅샷은 만든 뒤 180일에 따로 지운다
      expect(rotationVictims([snap, file('d'), file('e'), file('f'), file('g')]), ['d']);
      expect(rotationVictims([snap, for (var i = 0; i < 20; i++) file('f$i')]), [for (var i = 0; i < 17; i++) 'f$i']);
      // 스냅샷뿐이면 지울 것이 없다
      expect(rotationVictims([for (var i = 0; i < 9; i++) file('s$i', premerge: true)]), isEmpty);
    });

    test('더 새로운 값이 든 스냅샷과 읽지 못한 스냅샷도 지우지 않는다', () {
      final newer = file('snap', premerge: true, noop: false);
      expect(rotationVictims([newer, file('d'), file('e'), file('f'), file('g')]), ['d']);
      final cloud = file('cloud', premerge: true, readable: false, noop: false);
      expect(rotationVictims([cloud, file('d'), file('e'), file('f'), file('g')]), ['d']);
    });

    test('스냅샷은 이름으로 알아본다', () {
      expect(isPremergeBackup('noriori-1764700000000-premerge.json'), isTrue);
      expect(isPremergeBackup('noriori-1764700000000.json'), isFalse);
      expect(isPremergeBackup('other-premerge.json'), isFalse);
      expect(premergeName(1764700000000), 'noriori-1764700000000-premerge.json');
      expect(premergeTakenAt('noriori-1764700000000-premerge.json'), 1764700000000);
      expect(premergeTakenAt('noriori-1764700000000.json'), isNull);
      expect(premergeTakenAt('noriori-x-premerge.json'), isNull);
    });

    test('스냅샷은 만든 뒤 180일에 지운다. 시각을 모르는 이름은 지우지 않는다', () {
      const day = 24 * 60 * 60 * 1000;
      const now = 400 * day;
      final names = [
        premergeName(now - 181 * day),
        premergeName(now - keepDays * day),
        premergeName(now - keepDays * day + 1),
        premergeName(now),
        'noriori-x-premerge.json',
        'noriori-${now - 300 * day}.json',
      ];
      expect(expiredSnapshots(names, now: now), [names[0], names[1]]);
    });
  });

  group('백업 머리말', () {
    test('왕복', () {
      const header = BackupHeader(
        userVersion: 1,
        edition: '2026-11-02',
        appBuild: 7,
        exportedAt: 123,
      );
      final back = BackupHeader.fromJson(header.toJson());
      expect(back.userVersion, 1);
      expect(back.edition, '2026-11-02');
      expect(back.appBuild, 7);
      expect(back.exportedAt, 123);
    });

    test('다른 파일은 거부', () {
      expect(() => BackupHeader.fromJson(const {'kind': 'x'}), throwsFormatException);
    });

    test('필드가 빠지면 거부', () {
      expect(
        () => BackupHeader.fromJson(const {'kind': BackupHeader.formatName, 'format': 1}),
        throwsFormatException,
      );
    });

    test('복원 경로', () {
      BackupHeader file(int version, {int format = BackupHeader.currentFormat}) => BackupHeader(
            userVersion: version,
            edition: 'e',
            appBuild: 1,
            exportedAt: 1,
            format: format,
          );
      expect(restorePath(header: file(3), appVersion: 2), RestorePath.refuse);
      expect(restorePath(header: file(1), appVersion: 2), RestorePath.upgradeFirst);
      expect(restorePath(header: file(2), appVersion: 2), RestorePath.direct);
      expect(
        restorePath(header: file(2, format: BackupHeader.currentFormat + 1), appVersion: 2),
        RestorePath.refuse,
      );
    });
  });

  test('고침 판은 수로 비교한다', () {
    expect(compareEditions('2026-11-03.10', '2026-11-03.9'), greaterThan(0));
    expect(compareEditions('2026-11-03.1', '2026-11-03'), greaterThan(0));
    expect(compareEditions('2026-11-04', '2026-11-03.10'), greaterThan(0));
    expect(compareEditions('2026-11-03', '2026-11-03'), 0);
  });
}
