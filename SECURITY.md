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
| Latest release | Yes |
| Older releases, and pre-releases (0.x) | No |

Security fixes ship as a new release on [Releases](https://github.com/1window2/noriori/releases); update to it. The data pack is fixed by updating to the newest pack edition, which the app can download from Settings.

## Security model

- **No server.** The app works offline. It has no account, analytics or telemetry. The only network requests are the map background tiles and, when you tap them in Settings, the data pack check and download from GitHub Releases. Ride records stay on the device and in the backup folder you choose.
- **Signed data packs.** Each data pack edition has a `manifest.json` listing the SHA-256 hash and size of every file. The manifest is signed with ed25519 (`manifest.json.sig`). Every release from 1.0.0 on is signed, except 1.0.3, which was published without a signature. The private keys are never stored in the repository. They are kept offline, and since 1.1.0 the signing key is also a secret of the GitHub environment `release`, which only version tags can use and only the publishing job reads. The app holds 2 public keys (see [Verifying a release yourself](#verifying-a-release-yourself)) and accepts a downloaded pack only if its signature matches 1 of them.
- **Build provenance.** The release workflow attaches build attestations to the IPA, the data pack archive (`noriori-pack-<edition>.zip`) and `manifest.json`, and since 1.1.0 also to the APK and the manifest signature. Build jobs that run third-party code have no access to the signing secrets. Since 1.1.0 the publishing job also signs the APK, with the project's release key from the same environment. The key stays the same across versions, so a newer APK installs over the old one as an update.
- **Download checks.** Pack downloads use HTTPS only, follow at most 5 redirects to an allow-list of GitHub hosts, and enforce size limits on the manifest (64 KiB), the signature (1 KiB) and the archive. The archive is unpacked as a stream: only the file names listed in the signed manifest are extracted, names that could leave the pack folder are rejected, a file that grows past its declared size is stopped at once, and every file must match its hash and size before the edition is installed with an atomic rename.
- **Downgrade protection.** The app remembers the highest pack edition it has seen and refuses older editions, so a replayed old release cannot roll the data back. Packs that need a newer app (`schema_version`, `min_app_build`) are not used.
- **Sharing your data.** The automatic backup file (JSON) is meant for restoring your own records. It includes notes, deleted rides, the original rows and file names of imported CSV files, and a device identifier, and the export screen says so. To send your records to someone else, use **Export CSV (full)**, which leaves those out.

## Verifying a release yourself

Data packs on Releases come as `noriori-pack-<edition>.zip` with a separate `manifest.json` and `manifest.json.sig`. The signature must match 1 of these 2 public keys, which are also built into the app (`manifestPublicKeys` in `packages/noriori_store/lib/src/pack/pack_signature.dart`):

| Key | SHA-256 of the public key (DER, SubjectPublicKeyInfo) |
|---|---|
| [`manifest-ed25519-1`](data/keys/manifest-ed25519-1.pub.pem) | `e7baaa0289e02b3ca14ac334c5c7704ca720bcf0ecbbd60217d8068cf447a23a` |
| [`manifest-ed25519-2`](data/keys/manifest-ed25519-2.pub.pem) | `a44f0515dc108e9635646e56435ff8b3dd9f5a739c1a7c513253216cc09fcee2` |

```bash
# build provenance
gh attestation verify noriori-pack-<edition>.zip -R 1window2/noriori
gh attestation verify manifest.json -R 1window2/noriori
# manifest signature, checked against data/keys/ (this and the commands below need OpenSSL 3 or later)
python3 -I tools/sign_manifest.py verify <folder with manifest.json and manifest.json.sig>
# fingerprints of the public keys, and the raw keys to compare with the app
openssl pkey -pubin -in data/keys/manifest-ed25519-1.pub.pem -outform DER | shasum -a 256
python3 -I tools/sign_manifest.py keys
```
