<div align="center">

<img src="../distribution/readme/icon.png" width="112" height="112" alt="norioriのアプリアイコン: 青い電車の正面">

# noriori

**日本の鉄道の乗りつぶし記録アプリ**<br>
乗った区間を選ぶと、地図に色がつきます。

[English](../README.md) · [한국어](README.ko.md) · 日本語

**[iOSにインストール](#インストール)** · **[Androidをダウンロード](https://github.com/1window2/noriori/releases/latest)**

[![最新リリース](https://img.shields.io/github/v/release/1window2/noriori?label=release)](https://github.com/1window2/noriori/releases/latest) [![CI](https://github.com/1window2/noriori/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/1window2/noriori/actions/workflows/ci.yml?query=branch%3Amain)

<br>

<img src="../distribution/readme/ja/01-map.webp" width="144" alt="関西の乗車済み路線を色で、未乗車の路線を灰色で描いた地図と乗車率10.5%"> <img src="../distribution/readme/ja/02-spotlight.webp" width="144" alt="野洲から関西空港までのはるかの経路を路線色で示す地図のスポットライトと、走行する5路線"> <img src="../distribution/readme/ja/03-station.webp" width="144" alt="地図の下に開いた大阪駅のパネルと、東海道本線の下にまとめた運行系統"> <img src="../distribution/readme/ja/04-stats.webp" width="144" alt="全体の乗車率と、もうすぐ完乗の路線を示す統計">

</div>

## 機能

### 乗ったとおりに記録

- 路線と2駅を選んで記録。複数の路線を乗り継いだときは、出発駅と到着駅を決めて最大5件の経路候補から選択。最初の候補は乗車時間・乗り換え・徒歩時間から決定
- 経路図で分岐と合流を確認。目的の経路がなければ経由駅を追加
- 降りて乗り換えた駅と直通した駅を区別し、上野東京ラインのように実際に乗った運行系統を選択。現在と過去の運行系統417件を収録し、確認できた固有の色と路線記号で表示
- はるかやくろしおなど、列車からも記録。現在と過去の列車愛称274件を収録し、時刻表を確認できた時期は乗車日の停車駅で表示。列車が通る複数の路線は一度に記録
- まとめて記録した区間は一覧でもひとまとまりで表示し、まとめて編集
- 1年先までの乗車予定も記録。地図では薄く表示し、乗車日から集計

### どこまで乗ったかを一目で

- 路線・事業者・都道府県・年ごとの統計
- 完乗した路線・事業者・都道府県と、通った駅の数に応じたバッジ
- もうすぐ完乗の路線と、近くの未乗区間
- 地図のスポットライトで、路線・運行系統・列車を1つだけ固有の色で強調し、ほかは薄く表示。1路線だけの表示では、その路線と自分の記録だけを表示。どちらも乗換駅をその路線の線上に表示
- 駅パネルは短い要約から全画面まで3段階で開閉。路線ごとの公式の路線記号と駅番号、路線ごとにまとめた運行系統、停車する列車を確認
- プレーン・標準・地形の3種類の地図。それぞれライトとダークに対応。鉄道路線網と路線図はオフラインでも利用でき、湖・川・道路・建物・地形はオンライン時に表示

### 廃線も記録

- 1950年1月1日以降に営業していたすべての旅客路線を収録。JRと国鉄、私鉄、地下鉄、路面電車、モノレール、ケーブルカーのほか、その後に廃止された路線も対象。データ版2027-01-01.2で1,211路線・15,304駅
- 廃線は実際に走っていた場所に描き、移転した駅は元の場所にも点で表示
- 乗車日を入れると、駅・距離・乗り換え・直通をその日の路線網で記録
- 乗換駅は駅名の一致ではなく、事業者の公式な乗換案内に準拠。京都の烏丸駅と四条駅のように、歩いて乗り換える経路にも対応

### 記録は手元に

- アカウント・広告・トラッキングなし。記録は端末に保存し、選んだフォルダに自動バックアップ
- 乗りつぶしオンラインのCSVを取り込み、同じ形式で書き出し
- 乗車記録はCSV、全データは1つのJSONバックアップファイルとして書き出し
- 日本語・英語・韓国語に対応。日本語では漢字の駅名に読みがなを表示

## インストール

### iOS

AltStore ClassicまたはSideStoreに、次のアドレスを追加します。

```
https://github.com/1window2/noriori/releases/latest/download/altstore.json
```

1. `Sources`を開く
2. `+`をタップし、アドレスを貼り付ける
3. ソースを追加し、norioriをインストールする

新しいバージョンは、同じ画面にアップデートとして表示されます。

どちらのアプリもない場合は、先にインストールが必要です。norioriとは別のプロジェクトで、手順は公式ガイドにあります（英語）: [AltStore Classic](https://faq.altstore.io/altstore-classic/how-to-install-altstore-macos)（[Windows](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows)） · [SideStore](https://docs.sidestore.io/docs/installation/prerequisites)

<details>
<summary>iOSへのインストールについて</summary>
<br>

- iOS 15以降が必要です。
- 無料のApple IDでインストールしたアプリは、7日ごとに再署名が必要です。
- AltStore PALはAppleの公証を受けたアプリ専用のため、norioriはインストールできません。
- `.ipa`ファイルは[リリースページ](https://github.com/1window2/noriori/releases/latest)にあります。プレリリース版（0.x）はソースに表示されません。

</details>

### Android

[最新リリース](https://github.com/1window2/noriori/releases/latest)から`.apk`ファイルをダウンロードして開きます。Android 7.0以降が必要です。新しいバージョンは上書きでインストールでき、記録はそのまま残ります。

### データの更新

新しい鉄道データは、アプリを更新しなくても設定からダウンロードでき、このプロジェクトのEd25519鍵で署名されたデータだけが適用されます。確認方法は[SECURITY.md](../SECURITY.md#verifying-a-release-yourself)（英語）にあります。

## 鉄道データ

路線と事業者は、国土交通省監修の『鉄道要覧』などの公的資料に準拠しています。線路の形は国土地理院、国土数値情報、OpenStreetMapのデータから作成しました。日付・距離・駅名の読みは社史や公式統計などの公開資料と照合し、修正した値には出典を残しています。[データの詳細](../data/README.md#about-the-data-english)（英語） · [現在の収録数](db-status.md)（韓国語）

### 資料を探しています

公開資料だけでは確認できなかった事実があります。昔の時刻表に載る特急・急行の停車駅、直通運転の開始日、位置の分からない廃駅、1940〜60年代の路面電車の停留場や戦時中の休止などです。これらは範囲・推定・空欄のまま収録しています。何が足りないか、どう知らせるかは[資料を探しています](help-wanted.ja.md)にまとめました。

社史、時刻表、官報などの公文書、古い路線図、駅名標の写真など、確認できる資料をお持ちでしたら[Issue](https://github.com/1window2/noriori/issues)でお知らせください。資料名と年、ページだけでも大きな助けになります。

## 開発

FlutterアプリとPythonのデータ処理ツールで構成されています。ビルドにはFlutter stable、Python 3、tippecanoeが必要です。

```bash
bash tools/all.sh        # データパックを作成
bash tools/sync_pack.sh  # アプリにコピー
cd apps/noriori && flutter run
```

`bash tools/ci_local.sh`は、現在のコミットに対して一通りの検査を実行します。設計文書の[DESIGN.md](DESIGN.md)と[ARCHITECTURE.md](ARCHITECTURE.md)は韓国語です。セキュリティ上の問題は[SECURITY.md](../SECURITY.md)（英語）の方法でお知らせください。

## ライセンス

- コードは[Apache License 2.0](../LICENSE)、データは以下を除き[CC BY-SA 4.0](../data/LICENSE)
- 線路の形は元データの条件に従う。OpenStreetMap由来の線形（ODbL 1.0）は別ファイルに分け、本体のデータベースには混ぜない
- 国土数値情報の鉄道時系列データ（N05）に由来する値（主に廃線と廃駅）は非商用利用のみ

詳しい条件と出典表示は[NOTICE](../NOTICE)（英語）と[data/NOTICE.md](../data/NOTICE.md)（韓国語）にあります。スクリーンショットの背景地図: OpenFreeMap © OpenMapTiles, data from OpenStreetMap. 地形: [Terrain Tiles](https://github.com/tilezen/joerd/blob/master/docs/attribution.md) (Mapzen; SRTM, GMTED2010: U.S. Geological Survey; ETOPO1: NOAA).

norioriは無料の非営利プロジェクトで、鉄道事業者とは一切関係ありません。路線名と路線記号の権利は各権利者に帰属し、路線を区別する目的でのみ使用しています。
