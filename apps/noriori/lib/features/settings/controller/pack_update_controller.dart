import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noriori_core/noriori_core.dart' show compareEditions;
import 'package:noriori_store/noriori_store.dart';

import '../../../app/log.dart';
import '../../../app/session_providers.dart';
import '../../../app/storage_space.dart';

/// 받을 곳. 빌드할 때 `--dart-define=PACK_SOURCE=...`로 바꾼다 (ARCHITECTURE §4.5).
const packSource = String.fromEnvironment('PACK_SOURCE', defaultValue: defaultPackSource);

/// 이 세션의 팩 내려받기. 시험은 받는 길([PackFetch])을 바꿔 끼운다.
final packDownloaderProvider = Provider.autoDispose<PackDownloader>((ref) {
  final session = ref.watch(sessionProvider);
  final source = Uri.parse(packSource);
  final fetcher = HttpPackFetcher(allowedHosts: HttpPackFetcher.hostsFor(source));
  ref.onDispose(fetcher.close);
  final datasets = session.paths.datasets;
  return PackDownloader(
    support: session.paths.support,
    datasets: datasets,
    fetch: fetcher.open,
    appBuild: session.appBuild,
    source: packSource,
    freeBytes: () => freeBytesAt(session.paths.support.path),
    warn: logFailure,
  );
});

/// 받아 두고 아직 적용하지 않은 새 판. 없으면 null이다. 화면을 나갔다 와도 「지금 적용」이 남고 같은 판을 다시 받지 않게 한다.
/// 시험이 바꿔 끼운다.
final waitingPackProvider = FutureProvider.autoDispose<String?>((ref) {
  final session = ref.watch(sessionProvider);
  return waitingEdition(session.paths.datasets, current: ref.watch(editionProvider), appBuild: session.appBuild);
}, retry: (_, _) => null);

/// 데이터 버전 화면의 단계 (ARCHITECTURE §4.5 P1). 사용자가 누를 때만 받는다.
sealed class PackStep {
  const PackStep();
}

final class PackIdle extends PackStep {
  const PackIdle();
}

final class PackChecking extends PackStep {
  const PackChecking();
}

final class PackCurrent extends PackStep {
  const PackCurrent();
}

/// 받을 수 있는 새 판.
final class PackOffer extends PackStep {
  const PackOffer(this.offer);

  final PackAvailable offer;
}

final class PackDownloading extends PackStep {
  const PackDownloading({required this.received, required this.total});

  final int received;
  final int total;

  /// 0~100.
  int get percent => total == 0 ? 0 : (received * 100 ~/ total).clamp(0, 100);
}

/// 다 받고 매니페스트를 적는 중.
final class PackVerifying extends PackStep {
  const PackVerifying();
}

/// 새 판을 깔았다. 「지금 적용」하거나 다음 시작에 쓴다.
final class PackReady extends PackStep {
  const PackReady(this.edition);

  final String edition;
}

final class PackStopped extends PackStep {
  const PackStopped(this.reason, {this.detail = '', this.bytes = 0});

  final PackStopReason reason;

  /// 「자세히」에 두는 원문.
  final String detail;

  /// 공간 부족일 때 필요한 바이트.
  final int bytes;
}

/// [noRelease]: 받을 곳에 공개한 판이 아직 없다(매니페스트 HTTP 404). 실패가 아니라 지금 판을 그대로 쓴다는 안내다
enum PackStopReason { signature, format, downgrade, needsApp, noSpace, failed, checkFailed, noRelease, cancelled }

final packUpdateControllerProvider = NotifierProvider.autoDispose<PackUpdateController, PackStep>(PackUpdateController.new);

class PackUpdateController extends Notifier<PackStep> {
  /// 진행 표시를 고치는 가장 짧은 간격. 1% 넘게 움직였을 때만 고친다.
  static const throttle = Duration(milliseconds: 250);

  PackDownloader? _running;

  @override
  PackStep build() {
    unawaited(_resume());
    return const PackIdle();
  }

  /// 앞서 받아 둔 판이 있으면 「지금 적용」부터 보인다. 그사이 확인을 눌렀으면 그쪽이 상태를 맡는다.
  Future<void> _resume() async {
    final waiting = await _waiting();
    if (ref.mounted && waiting != null && state is PackIdle) state = PackReady(waiting);
  }

  Future<String?> _waiting() async {
    try {
      return await ref.read(waitingPackProvider.future);
    } on Object catch (error) {
      logFailure('받아 둔 데이터 확인 실패', error);
      return null;
    }
  }

  Future<void> check() async {
    if (state is PackChecking || state is PackDownloading || state is PackVerifying) return;
    state = const PackChecking();
    final alive = ref.keepAlive();
    // read로 꺼내면 autoDispose가 다음 틀에 내려받기를 버려 HttpClient를 닫는다(「Bad state: Client is closed」).
    // 일이 끝날 때까지 구독을 쥐고 있다가 finally에서 놓아 fetcher.close가 그때 불리게 한다
    final sub = ref.listen(packDownloaderProvider, (_, _) {});
    try {
      final result = await sub.read().check(currentEdition: ref.read(editionProvider));
      if (!ref.mounted) return;
      final waiting = result is PackAvailable ? await _waiting() : null;
      if (!ref.mounted) return;
      state = switch (result) {
        PackUpToDate() => const PackCurrent(),
        // 이미 받아 둔 판이면 다시 받지 않는다
        PackAvailable() when waiting != null && compareEditions(waiting, result.edition) >= 0 => PackReady(waiting),
        PackAvailable() => PackOffer(result),
        PackNeedsAppUpdate() => const PackStopped(PackStopReason.needsApp),
        PackRefused(reason: PackRefusal.signature, :final detail) => PackStopped(PackStopReason.signature, detail: detail),
        PackRefused(reason: PackRefusal.format, :final detail) => PackStopped(PackStopReason.format, detail: detail),
        PackRefused(reason: PackRefusal.downgrade, :final detail) => PackStopped(PackStopReason.downgrade, detail: detail),
        PackNoRelease() => const PackStopped(PackStopReason.noRelease),
        PackCheckFailed(:final reason) => PackStopped(PackStopReason.checkFailed, detail: reason),
      };
    } on Object catch (error) {
      logFailure('데이터 확인 실패', error);
      if (!ref.mounted) return;
      state = PackStopped(PackStopReason.checkFailed, detail: '$error');
    } finally {
      sub.close();
      alive.close();
    }
  }

  /// 화면을 나가도 끝까지 받는다(ref.keepAlive). 진행은 [throttle]과 1%로 솎는다.
  Future<void> download() async {
    final ready = state;
    if (ready is! PackOffer) return;
    final alive = ref.keepAlive();
    // [check]와 같다. 다 받을 때까지 구독을 쥐어 HttpClient가 중간에 닫히지 않게 한다
    final sub = ref.listen(packDownloaderProvider, (_, _) {});
    var shownAt = DateTime.fromMillisecondsSinceEpoch(0);
    var shownPercent = 0;
    try {
      final pack = sub.read();
      _running = pack;
      final total = ready.offer.totalBytes;
      state = PackDownloading(received: 0, total: total);
      final result = await pack.download(
        ready.offer,
        onProgress: (received, total) {
          if (!ref.mounted) return;
          // 전체 크기를 모르면(0) 다 받았는지 알 수 없다. 받는 중으로 두어 취소할 수 있게 한다
          if (total > 0 && received >= total) {
            state = const PackVerifying();
            return;
          }
          final step = PackDownloading(received: received, total: total);
          final now = DateTime.now();
          if (step.percent - shownPercent < 1 || now.difference(shownAt) < throttle) return;
          shownAt = now;
          shownPercent = step.percent;
          state = step;
        },
      );
      if (!ref.mounted) return;
      state = switch (result) {
        PackInstalled(:final edition) => PackReady(edition),
        PackNoSpace(:final needed) => PackStopped(PackStopReason.noSpace, bytes: needed),
        PackCancelled() => const PackStopped(PackStopReason.cancelled),
        PackDownloadFailed(:final reason) => PackStopped(PackStopReason.failed, detail: reason),
      };
    } on Object catch (error) {
      logFailure('데이터 내려받기 실패', error);
      if (ref.mounted) state = PackStopped(PackStopReason.failed, detail: '$error');
    } finally {
      _running = null;
      sub.close();
      alive.close();
    }
  }

  /// 받기를 멈춘다. 받던 임시 폴더는 내려받기가 지운다.
  void cancel() => _running?.abort();
}
