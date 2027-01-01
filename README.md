<div align="center">

<img src="distribution/readme/icon.png" width="112" height="112" alt="noriori app icon: the front of a blue train">

# noriori

**A ride log for Japan's railways**<br>
Pick the stretch you rode and it is painted on the map.

English · [한국어](docs/README.ko.md) · [日本語](docs/README.ja.md)

**[Install on iOS](#install)** · **[Download for Android](https://github.com/1window2/noriori/releases/latest)**

[![Latest release](https://img.shields.io/github/v/release/1window2/noriori?label=release)](https://github.com/1window2/noriori/releases/latest) [![CI](https://github.com/1window2/noriori/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/1window2/noriori/actions/workflows/ci.yml?query=branch%3Amain)

<br>

<img src="distribution/readme/en/01-map.webp" width="144" alt="Map of the Kansai area with ridden lines in colour and the rest in grey, 10.5% complete"> <img src="distribution/readme/en/02-spotlight.webp" width="144" alt="Map Spotlight on the Haruka in its line colours from Yasu to Kansai-airport, with the 5 lines it runs on"> <img src="distribution/readme/en/03-station.webp" width="144" alt="Osaka station panel under the map, with services grouped under the Tokaido Main Line"> <img src="distribution/readme/en/04-stats.webp" width="144" alt="Stats with the overall completion rate and nearly complete lines">

</div>

## Features

### Log rides the way you took them

- Pick a line and 2 stations. For a trip over several lines, give the start and end and choose from up to 5 routes. The first is picked by riding time, transfers and walking.
- The route map shows where the routes split and join. If the one you took is missing, add a via station.
- Mark where you changed trains and where you stayed on a through service, and choose the service you took, such as the Ueno-Tokyo Line. 417 past and present rail services appear in their own colours and line symbols where known.
- Log a ride by its train, such as the Haruka or the Kuroshio. 274 named trains, past and present, follow the timetable of the day you rode where it is known, and every line a train runs through is logged at once.
- Rides logged in one go stay together in the list and can be edited as one.
- Upcoming rides can be logged up to 1 year ahead. They are drawn faded and count only from the day of travel.

### See how far you have come

- Completion by line, operator, prefecture and year.
- Badges for completed lines, operators and prefectures, and for station milestones.
- Lines you have nearly finished, and unridden sections near you.
- Map Spotlight shows one line, service or named train in its own colours while the rest of the network fades back. Solo view keeps only one line on the map, with your own rides on it. In both, transfer stations sit on the line itself.
- The station panel opens in 3 steps, from a short summary to the full page. It shows each line's official symbol and station number, with services grouped under the line they run on, and the trains that stop there.
- Plain, Standard and Terrain maps, each in light and dark. The railway network and line diagrams work offline. Lakes, rivers, roads, buildings and terrain load when you are online.

### Ride the past as well

- Every passenger line open on or after 1 January 1950, including those that have since closed: JR and the former JNR, private railways, subways, trams, monorails and cable cars. Data edition 2027-01-01.2 holds 1,211 lines and 15,304 stations.
- Closed track is drawn where it ran, and a station that moved keeps a dot at its old site.
- Give a ride a date, and stations, distances, transfers and through services follow the network of that day.
- Transfers follow the operators' own guidance, not just matching station names. Routes can include a walk between 2 stations, such as Karasuma and Shijo in Kyoto.

### Keep your records

- No account, no ads, no tracking. Records stay on your device and are backed up automatically to a folder you choose.
- Import the CSV exported from Noritsubushi (乗りつぶしオンライン), and export in the same format.
- Export your rides as CSV, or everything as a single JSON backup file.
- In English, Korean and Japanese. In Japanese, kanji station names show their reading.

## Install

### iOS

Copy this address into AltStore Classic or SideStore:

```
https://github.com/1window2/noriori/releases/latest/download/altstore.json
```

1. Open `Sources`.
2. Tap `+` and paste the address.
3. Add the source and install noriori.

New versions appear there as updates.

Neither app yet? They are separate projects with their own guides: [AltStore Classic](https://faq.altstore.io/altstore-classic/how-to-install-altstore-macos) ([Windows](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows)) · [SideStore](https://docs.sidestore.io/docs/installation/prerequisites)

<details>
<summary>More about installing on iOS</summary>
<br>

- Needs iOS 15 or later.
- Apps installed with a free Apple ID must be re-signed every 7 days.
- AltStore PAL cannot install noriori, because it only takes apps notarised by Apple.
- The `.ipa` file is on the [release page](https://github.com/1window2/noriori/releases/latest). Pre-releases (0.x) are not in the source.

</details>

### Android

Download the `.apk` file from the [latest release](https://github.com/1window2/noriori/releases/latest) and open it. It needs Android 7.0 or later. Newer versions install over the old one and keep your records.

### Data updates

New railway data can be downloaded from Settings without updating the app. Only data signed with the project's Ed25519 keys is accepted: see [how to verify a release](SECURITY.md#verifying-a-release-yourself).

## Railway data

Lines and operators follow official records such as 鉄道要覧, the handbook of Japan's transport ministry. Track shapes come from the Geospatial Information Authority of Japan, National Land Numerical Information and OpenStreetMap. Dates, distances and readings are checked against company histories, official statistics and other published sources, and corrections keep a note of their source. [More about the data](data/README.md#about-the-data-english) · [Current totals](docs/db-status.md) (in Korean)

### Help wanted

Some facts could not be settled from public sources: stops of named trains in old timetables, the first day of some through services, sites of a few closed stations, and tram stops and wartime closures of the 1940s to 1960s. They are kept as ranges, estimates or blanks. [Help wanted](docs/help-wanted.md) lists what is missing and how to send a source.

If you have a company history, timetable, official notice, old route map or station sign photo that settles one, please open an [issue](https://github.com/1window2/noriori/issues). The title, year and page alone help a lot.

## Development

noriori is a Flutter app with a Python data pipeline. Building needs Flutter stable, Python 3 and tippecanoe.

```bash
bash tools/all.sh        # build the data pack
bash tools/sync_pack.sh  # copy it into the app
cd apps/noriori && flutter run
```

`bash tools/ci_local.sh` runs the full set of checks on the current commit. The [design](docs/DESIGN.md) and [architecture](docs/ARCHITECTURE.md) documents are in Korean. Please report security problems as described in [SECURITY.md](SECURITY.md).

## Licence

- Code: [Apache License 2.0](LICENSE). Data: [CC BY-SA 4.0](data/LICENSE), except for the parts below.
- Track shapes keep the terms of their sources. OpenStreetMap shapes (ODbL 1.0) are kept in a separate file and never mixed into the main database.
- Data derived from the MLIT railway time series (N05), mainly closed lines and stations, is for non-commercial use only.

Details and attributions are in [NOTICE](NOTICE) and [data/NOTICE.md](data/NOTICE.md). Map background in the screenshots: OpenFreeMap © OpenMapTiles, data from OpenStreetMap; terrain from [Terrain Tiles](https://github.com/tilezen/joerd/blob/master/docs/attribution.md) (Mapzen; SRTM, GMTED2010: U.S. Geological Survey; ETOPO1: NOAA).

noriori is a free, non-commercial project and is not affiliated with any railway operator. Line names, codes and symbols belong to their owners and are used only to identify the lines.
