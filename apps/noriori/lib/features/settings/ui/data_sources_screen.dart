import 'package:flutter/material.dart';

import '../../../app/widgets/app_bar_title.dart';
import '../../../app/widgets/text_rules.dart';
import '../../../i18n/strings.g.dart';

/// 데이터 출처. 라이선스가 요구하는 표기이기도 하다 (DESIGN §13).
class DataSourcesScreen extends StatelessWidget {
  const DataSourcesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.t.sources;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: AppBarTitle(t.title)),
      body: ListView(
        padding: EdgeInsets.fromLTRB(24, 8, 24, 24 + MediaQuery.paddingOf(context).bottom),
        children: [
          NoticeText(t.intro, style: text.bodyMedium),
          const SizedBox(height: 16),
          for (final (name, use, terms, url) in [
            (t.n02.name, t.n02.use, t.n02.terms, 'https://nlftp.mlit.go.jp/ksj/'),
            (t.n05.name, t.n05.use, t.n05.terms, 'https://nlftp.mlit.go.jp/ksj/gml/datalist/KsjTmplt-N05-2024.html'),
            (t.n03.name, t.n03.use, t.n03.terms, 'https://nlftp.mlit.go.jp/ksj/'),
            (t.naturalEarth.name, t.naturalEarth.use, t.naturalEarth.terms, 'https://www.naturalearthdata.com/'),
            (t.gsi.name, t.gsi.use, t.gsi.terms, 'https://github.com/gsi-cyberjapan/optimal_bvmap'),
            (
              t.stationDatabase.name,
              t.stationDatabase.use,
              t.stationDatabase.terms,
              'https://github.com/Seo-4d696b75/station_database',
            ),
            (t.wikipedia.name, t.wikipedia.use, t.wikipedia.terms, 'https://creativecommons.org/licenses/by-sa/4.0/'),
            (
              t.openStreetMap.name,
              t.openStreetMap.use,
              t.openStreetMap.terms,
              'https://www.openstreetmap.org/copyright',
            ),
            (t.wikidata.name, t.wikidata.use, t.wikidata.terms, 'https://www.wikidata.org/'),
            (t.namuwiki.name, t.namuwiki.use, t.namuwiki.terms, 'https://namu.wiki/'),
            (t.noritsubushi.name, t.noritsubushi.use, t.noritsubushi.terms, 'https://www.noritsubushi.org/'),
            (t.others.name, t.others.use, t.others.terms, 'https://github.com/1window2/noriori/blob/main/data/NOTICE.md'),
            (t.openFreeMap.name, t.openFreeMap.use, t.openFreeMap.terms, 'https://openfreemap.org/'),
            (t.terrainTiles.name, t.terrainTiles.use, t.terrainTiles.terms, 'https://registry.opendata.aws/terrain-tiles/'),
            (t.noto.name, t.noto.use, t.noto.terms, 'https://openfontlicense.org/'),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(name, style: text.titleSmall),
                  NoticeText(use, style: text.bodyMedium),
                  NoticeText(terms, style: text.bodySmall),
                  SelectableText(url, style: text.bodySmall),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
