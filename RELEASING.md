# Releasing MicTrigger

MicTrigger uses Sparkle 2 for in-app updates and GitHub Releases for distribution. The stable appcast URL is:

`https://github.com/josh-vincent/dji-mic-mini/releases/latest/download/appcast.xml`

The release workflow is intentionally fail-closed: it will not publish unless Developer ID signing, notarization, Sparkle signing, GitHub publication, and live-feed verification all succeed.

## One-time setup

### 1. Developer ID and notarization

Create or obtain a **Developer ID Application** certificate from the Apple Developer account, install it with its private key, and export both as a password-protected `.p12` file.

Add these GitHub Actions secrets to the **production-release** environment under **Settings → Environments**. That environment must remain restricted to the `main` branch; do not move release secrets to repository scope.

- `DEVELOPER_ID_CERTIFICATE_BASE64` — base64 of the exported `.p12`
- `DEVELOPER_ID_CERTIFICATE_PASSWORD` — password used when exporting the `.p12`
- `APPLE_ID` — Apple ID used for notarization
- `APPLE_TEAM_ID` — ten-character Apple Developer team ID
- `APPLE_APP_SPECIFIC_PASSWORD` — app-specific password for `notarytool`

To send the certificate to GitHub without printing it:

```sh
base64 -i DeveloperID.p12 | gh secret set DEVELOPER_ID_CERTIFICATE_BASE64 \
  --env production-release \
  --repo josh-vincent/dji-mic-mini
```

Set the remaining values through GitHub’s encrypted secret UI or `gh secret set`, which prompts for the value.

### 2. Sparkle update key

The `production-release` environment already has `SPARKLE_PRIVATE_KEY` configured. The matching public key is embedded by `scripts/build-app.sh` as `SUPublicEDKey`.

Keep an offline backup of the private seed. To generate a replacement for a different product or organization:

```sh
./scripts/generate-sparkle-key.swift ~/.config/mictrigger/sparkle-private-key
gh secret set SPARKLE_PRIVATE_KEY \
  --env production-release \
  --repo josh-vincent/dji-mic-mini \
  < ~/.config/mictrigger/sparkle-private-key
```

Generating a different key for MicTrigger requires a planned Sparkle key rotation. Do not casually replace the existing secret or embedded public key.

## Publishing a release

1. Merge and push the verified source to `main`.
2. Choose a semantic version such as `0.2.0`.
3. Increment `CFBundleVersion`; build numbers must never decrease or be reused.
4. Run **Actions → Release MicTrigger → Run workflow**, or use:

```sh
gh workflow run release.yml \
  --repo josh-vincent/dji-mic-mini \
  -f version=0.2.0 \
  -f build_number=4 \
  -f release_notes='Focused assistant routing and secure in-app updates.'
```

The workflow:

1. Rejects non-main source revisions, existing version tags/releases, and non-increasing versions/builds. Releases that predate appcasts are checked by downloading their exact-tag DMG and reading its embedded build number.
2. Imports the Developer ID certificate into an ephemeral keychain.
3. Builds the app and embeds/re-signs Sparkle.
4. Creates the DMG.
5. Submits it to Apple notarization and staples the ticket.
6. Signs the DMG, release notes, and appcast with Sparkle Ed25519.
7. Creates `v<version>` as a draft, verifies that the remote tag points to the intended source SHA, and uploads the DMG, notes, and `appcast.xml`.
8. Downloads the draft assets, compares them byte-for-byte, and verifies the exact version, build, URLs, lengths, and Ed25519 signatures.
9. Promotes the verified draft to latest, verifies all stable download URLs, and rolls it back to a verified draft state on errors, interruption, or failed readback.

If any step fails, no trusted OTA release should be considered complete. Fix the failure and rerun with the same version only if no release was created; otherwise increment the version/build.

## Local validation

Create an ad-hoc test package:

```sh
SIGNING_IDENTITY=- ./scripts/create-dmg.sh
```

Generate and verify a local signed appcast:

```sh
VERSION=0.1.2 \
SPARKLE_PRIVATE_KEY_FILE=~/.config/mictrigger/sparkle-private-key \
RELEASE_NOTES_FILE=dist/MicTrigger-0.1.2.md \
./scripts/generate-appcast.sh
```

Ad-hoc packages are for development only. Production OTA builds must use Developer ID signing and notarization so Gatekeeper, Accessibility, Input Monitoring, and Sparkle’s replacement process see a stable trusted application identity.
