# Security policy

## Reporting a vulnerability

Please do not report security problems in public issues, discussions or pull requests.

- Report privately through GitHub's private vulnerability reporting, which is enabled for this repository: open the **Security** tab and choose **Report a vulnerability** (<https://github.com/1window2/noriori/security/advisories/new>).
- If you cannot use it, open a public issue titled "Security contact request" **without any details** of the problem, and the maintainer will reply with a private channel.

Include the app version and build, the platform (Android or iOS), the data pack edition, and the steps or files needed to reproduce the problem. Remove anything personal, such as your ride records, from attachments.

Once a fix is released, the advisory is published, crediting you if you want to be named.

## Supported versions

| Version | Supported |
|---|---|
| 1.0.x | Yes |
| 0.x (pre-releases) | No |

Security fixes ship as a new release of the latest 1.0.x version on [Releases](https://github.com/1window2/noriori/releases); update to it. The data pack is fixed by updating to the newest pack edition, which the app can download from Settings.

## Security model

- **No server.** The app works offline. It has no account, analytics or telemetry. The only network requests are the map background tiles and, when you tap them in Settings, the data pack check and download from GitHub Releases. Ride records stay on the device and in the backup folder you choose.
- **Signed data packs.** Each data pack edition has a `manifest.json` listing the SHA-256 hash and size of every file. The manifest is signed with ed25519 (`manifest.json.sig`) using an offline key that is never stored in the repository or in CI. Every release from 1.0.0 on is signed. The app holds two public keys (see [README](README.md#verifying-data-packs) for their fingerprints) and accepts a downloaded pack only if its signature matches one of them.
- **Build provenance.** The release workflow attaches build attestations to the IPA, the data pack archive (`noriori-pack-<edition>.zip`) and `manifest.json`. Before signing, the maintainer checks them with `gh attestation verify`, checks every file hash and size, and compares the database contents with a local build of the same commit. The Android APK is built and signed locally with the release key, which is kept offline and never in CI, and is uploaded to the same release.
- **Download checks.** Pack downloads use HTTPS only, follow at most 5 redirects to an allow-list of GitHub hosts, and enforce size limits on the manifest (64 KiB), the signature (1 KiB) and the archive. The archive is unpacked as a stream: only the file names listed in the signed manifest are extracted, names that could leave the pack folder are rejected, a file that grows past its declared size is stopped at once, and every file must match its hash and size before the edition is installed with an atomic rename.
- **Downgrade protection.** The app remembers the highest pack edition it has seen and refuses older editions, so a replayed old release cannot roll the data back. Packs that need a newer app (`schema_version`, `min_app_build`) are not used.
- **Sharing your data.** The automatic backup file (JSON) is meant for restoring your own records. It includes notes, deleted rides, the original rows and file names of imported CSV files, and a device identifier, and the export screen says so. To send your records to someone else, use **Export CSV (full)**, which leaves those out.

## Verifying a release yourself

```bash
gh attestation verify noriori-pack-<edition>.zip -R 1window2/noriori
gh attestation verify manifest.json -R 1window2/noriori
python3 -I tools/sign_manifest.py verify <folder with manifest.json and manifest.json.sig>
```

The last command checks the manifest signature against the public keys in `data/keys/`.
