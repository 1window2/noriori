import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:noriori_core/noriori_core.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../app/session_providers.dart';
import '../../../app/widgets/nav_tile.dart';
import '../../../app/widgets/pills.dart';
import '../../../app/widgets/tab_title.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';

/// 앱 버전 줄.
final _versionProvider = FutureProvider<String>((ref) async {
  final info = await PackageInfo.fromPlatform();
  return '${info.version} (${info.buildNumber})';
});

/// 언어 이름은 번역하지 않는다. 다른 언어로 잘못 바꿔도 찾을 수 있어야 한다.
const _languages = {AppLocale.ko: '한국어', AppLocale.en: 'English', AppLocale.ja: '日本語'};

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 기록·통계와 같은 제목 줄 (14회차)
            TabTitle(context.t.tabs.settings),
            Expanded(child: _list(context, ref)),
          ],
        ),
      );

  Widget _list(BuildContext context, WidgetRef ref) => ListView(
          children: [
            NavTile(
              title: context.t.settings.dataEdition,
              subtitle: switch (ref.watch(packFactsProvider)) {
                AsyncData(value: final v) => context.t.settings.packSummary(
                    stations: countLabel(v.stations),
                    lines: countLabel(v.lines),
                  ),
                _ => null,
              },
              value: ref.watch(editionProvider),
              // 새 데이터 확인과 내려받기 (ARCHITECTURE §4.5 P1)
              onTap: () => context.push('/settings/pack'),
            ),
            _Choice(
              title: context.t.settings.language,
              child: SlidingChoice<AppLocale>(
                values: _languages.keys.toList(),
                label: (value) => _languages[value]!,
                selected: ref.watch(languageProvider),
                onChanged: (value) => ref.read(languageProvider.notifier).set(value),
              ),
            ),
            _Choice(
              title: context.t.settings.theme,
              child: SlidingChoice<ThemeChoice>(
                values: ThemeChoice.values,
                label: (value) => switch (value) {
                  ThemeChoice.light => context.t.settings.themeLight,
                  ThemeChoice.dark => context.t.settings.themeDark,
                  ThemeChoice.system => context.t.settings.themeSystem,
                },
                selected: ref.watch(themeChoiceProvider),
                onChanged: ref.read(themeChoiceProvider.notifier).set,
              ),
            ),
            for (final (label, hint, value, change) in [
              (
                context.t.settings.showClosed,
                // 지도와 기록(노선 고르기·노선 상세)이 같은 설정을 본다
                context.t.settings.showClosedHint,
                ref.watch(displayOptionsProvider).showClosed,
                (bool next) =>
                    ref.read(displayOptionsProvider.notifier).update(showClosed: next),
              ),
              // 옛 역·노선은 폐역·폐선 표시가 켜져 있을 때만 보인다. 꺼져 있으면 눌러도 효과가 없으므로 선택기의 막대와 같이 끈다
              (
                context.t.settings.showArchive,
                null,
                ref.watch(displayOptionsProvider).showArchive,
                ref.watch(displayOptionsProvider).showClosed
                    ? (bool next) => ref.read(displayOptionsProvider.notifier).update(showArchive: next)
                    : null,
              ),
              (
                context.t.settings.showBranches,
                null,
                ref.watch(displayOptionsProvider).showBranches,
                (bool next) =>
                    ref.read(displayOptionsProvider.notifier).update(showBranches: next),
              ),
            ])
              SwitchListTile(
                title: NoticeText(label),
                subtitle: hint == null ? null : NoticeText(hint),
                value: value,
                onChanged: change,
              ),
            SwitchListTile(
              title: NoticeText(context.t.settings.carryover),
              subtitle: NoticeText(context.t.settings.carryoverHint),
              value: ref.watch(carryoverProvider),
              onChanged: (next) => ref.read(displayOptionsProvider.notifier).update(carryover: next),
            ),
            NavTile(title: context.t.settings.data, onTap: () => context.push('/settings/data')),
            NavTile(title: context.t.news.history, onTap: () => context.push('/settings/news')),
            NavTile(title: context.t.deleted.title, onTap: () => context.push('/settings/deleted')),
            NavTile(title: context.t.settings.sources, onTap: () => context.push('/settings/sources')),
            NavTile(
              title: context.t.settings.licenses,
              onTap: () => showLicensePage(
                context: context,
                applicationName: context.t.app.name,
              ),
            ),
            ListTile(
              title: Text(context.t.settings.version),
              trailing: Text(ref.watch(_versionProvider).value ?? ''),
            ),
          ],
        );
}

/// 제목 아래의 고르기 단추 한 벌.
class _Choice extends StatelessWidget {
  const _Choice({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(pageGutter, 12, pageGutter, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            child,
          ],
        ),
      );
}
