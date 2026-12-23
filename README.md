# noriori

[![Flutter](https://img.shields.io/github/check-runs/1window2/noriori/main?nameFilter=flutter%20%2F%20flutter&label=Flutter&logo=flutter)](https://github.com/1window2/noriori/actions/workflows/ci.yml?query=branch%3Amain) [![Android](https://img.shields.io/github/check-runs/1window2/noriori/main?nameFilter=android%20%2F%20android&label=Android&logo=android)](https://github.com/1window2/noriori/actions/workflows/ci.yml?query=branch%3Amain) [![iOS](https://img.shields.io/github/check-runs/1window2/noriori/main?nameFilter=ios%20%2F%20ios&label=iOS&logo=apple)](https://github.com/1window2/noriori/actions/workflows/ci.yml?query=branch%3Amain)

An app for recording how much of Japan's railway network you have ridden. Pick the stretch you rode and it is painted on the map, with completion rates by line, operator and prefecture.

- Covers every passenger line in Japan that was open on or after 1 January 1950, including lines that have since closed: JR and the former JNR, private railways, subways, trams, monorails, AGT, cable cars, and the few guideway bus, trolleybus and maglev lines run as railways. Lines and stations that closed before 1950 are shown for reference only and cannot be recorded.
- Rides can be dated. Stations, distances, transfers and through services follow the network as it was on that day, so a ride on a line that has since closed or been renamed is recorded as it was. Transfer stations follow official operator guidance, not shared names alone.
- Saved rides can be edited: change the departure and arrival stations, swap them with one tap, pick the through service again, or split one ride into several at any station along the route.
- Upcoming rides can be logged up to 1 year ahead. They show as faded lines on the map, stay out of completion rates, and count as ridden from 0:00 JST on the day of travel.
- A trip across several lines can be logged in one go. Wherever staying on the train and changing are both possible, a switch records whether you actually changed there, and rides saved together are grouped in the ride list in travel order.
- The ride list can be searched by line, station or stations passed through, filtered and sorted; deleted rides can be undone for 5 seconds and are kept for 30 days.
- The map and line diagrams work offline. Pick a map style; JR (and the former JNR) and other operators are drawn in different colours, and neighbouring countries' land is drawn in a soft contrasting tone.
- Records stay on your device and are backed up automatically to a folder you choose. No account, no ads.
- Imports the CSV exported from Noritsubushi, with duplicate candidates, manual matching of unmatched rows and bulk change to alighted, and exports in the same format.
- The data pack can be updated online from Settings. Only packs signed with the project's Ed25519 keys are accepted (see [Verifying data packs](#verifying-data-packs)).
- If the app fails to start, a recovery screen lets you export your records.
- Available in English, Japanese and Korean. In Japanese, station names written in kanji show their reading in hiragana.
- Android first. iOS is distributed by sideloading.

## Install

- **Android**: download the APK from the [latest release](https://github.com/1window2/noriori/releases/latest). Release APKs are signed with the project's release key, which stays the same across versions, so a newer APK installs over the old one as an update and keeps your records.
- **iOS**: add the source below to AltStore or SideStore and install noriori. New versions then show up there as updates. Apps installed with a free Apple ID must be re-signed every 7 days, and AltStore or SideStore picks up updates when it re-signs.

  ```
  https://github.com/1window2/noriori/releases/latest/download/altstore.json
  ```

  In AltStore or SideStore, open `Sources`, tap `+` and paste this address. The source lists the app with its description, screenshots and release notes in English. To get the IPA directly, use `noriori-<version>-b<build>.ipa` from Releases. Pre-release builds (0.x) are not listed in the source.

## Data

Line composition and ownership follow official sources (the MLIT railway handbook 鉄道要覧 and legal records). Track geometry comes from the National Land Numerical Information datasets (N02, N05) and OpenStreetMap. Current sections across Japan follow the railway centre lines of the GSI optimised vector tiles (国土地理院最適化ベクトルタイル, used under the GSI terms of use, PDL 1.0), and a few sections are traced from GSI vector tiles and aerial photos. Station lists, dates, distances and readings are cross-checked against company histories, official statistics, the National Diet Library's digitised collections and Wikipedia. A fact is used only when 1 primary source or 2 independent secondary sources support it, and the source is kept with every corrected row. The only exception is readings found only in the railforum station lists, which are used and marked as resting on a single source. Dates are actual service dates. When only a range is known, the range is stored as is.

The current edition is `2026-12-23.14` (reference date 2026-11-20, 27,319.7 km of current route). 9,983 of the 10,029 current sections (99.5%) are drawn from the GSI railway centre lines. The database and its public IDs are frozen: two consecutive independent full audits found no errors, and IDs are locked across editions (`data/ids.lock`, with redirects for merged or renamed entities). Sources and licences per file are in [data/NOTICE.md](data/NOTICE.md).

## Help wanted

Some facts could not be confirmed from any public source, so they are stored as ranges or estimates, or left blank: old stop readings that rest on a single source, dates and existence of 1940s–60s tram stops, wartime closures, old through services and junction curves, line names under earlier operators, and a few official English names and distances. The full list is [docs/research/audit9-open.csv](docs/research/audit9-open.csv): 1,125 rows, 166 about current lines and services and 959 about past ones. 592 of them (129 current, 463 past) are dates known only as a span of years (bundle `Q`).

If you have material that settles any row (company histories, timetables, 官報 or official notices, old route maps, station sign photos), please open an [issue](https://github.com/1window2/noriori/issues) or a [discussion](https://github.com/1window2/noriori/discussions). The title, year and page alone help a lot.

## Verifying data packs

Data packs on Releases come as `noriori-pack-<edition>.zip` with a separate `manifest.json` and `manifest.json.sig`. Every release from 1.0.0 on carries the signature. The manifest lists the SHA-256 hash and size of every file in the pack and is signed with ed25519 using an offline key. The app accepts a downloaded pack only if the signature matches 1 of these 2 public keys, which are also built into the app (`manifestPublicKeys` in `packages/noriori_store/lib/src/pack/pack_signature.dart`):

| Key | SHA-256 of the public key (DER, SubjectPublicKeyInfo) |
|---|---|
| [`manifest-ed25519-1`](data/keys/manifest-ed25519-1.pub.pem) | `e7baaa0289e02b3ca14ac334c5c7704ca720bcf0ecbbd60217d8068cf447a23a` |
| [`manifest-ed25519-2`](data/keys/manifest-ed25519-2.pub.pem) | `a44f0515dc108e9635646e56435ff8b3dd9f5a739c1a7c513253216cc09fcee2` |

```bash
openssl pkey -pubin -in data/keys/manifest-ed25519-1.pub.pem -outform DER | shasum -a 256
python3 -I tools/sign_manifest.py keys    # raw keys, to compare with the app constants
python3 -I tools/sign_manifest.py verify <folder with manifest.json and manifest.json.sig>
gh attestation verify noriori-pack-<edition>.zip -R 1window2/noriori
```

See [SECURITY.md](SECURITY.md) for the security model and how to report a vulnerability.

## Development

Requires Flutter stable, Python 3 and tippecanoe.

```bash
bash tools/all.sh       # build the data pack
bash tools/sync_pack.sh # copy it into the app
cd apps/noriori && flutter run
```

Tests and checks:

```bash
bash tools/ci_local.sh              # the full local CI (data build, audits, Dart tests)
python3 -I tools/status.py --check  # docs/db-status.md matches the build
(cd packages/noriori_core && dart test)
(cd packages/noriori_store && dart test)
(cd apps/noriori && flutter test)
```

The repository is laid out as `apps/noriori` (app), `packages/noriori_core` (rules), `packages/noriori_store` (storage), `tools/` (data pipeline) and `data/` (sources). The design is described in [docs/DESIGN.md](docs/DESIGN.md) and [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md), which are written in Korean.

## License

Code is under the [Apache License 2.0](LICENSE) and data under [CC BY-SA 4.0](data/LICENSE). Track geometry follows the terms of its original sources. OpenStreetMap geometry (ODbL 1.0) is kept apart in its own file, `rail-osm.pmtiles`, and never mixed into the main database or tiles. Railway line symbols belong to the railway operators, and no licence for them is given here. Data derived from the MLIT N05 railway time series (mainly geometry and coordinates of closed stations) may be used for non-commercial purposes only; noriori is a free, ad-free, non-commercial tool. See [NOTICE](NOTICE) and [data/NOTICE.md](data/NOTICE.md) for details.
