# Releasing Still

## Mac: GitHub Releases with self-update

```sh
bin/release.sh mac 2.0.0
```

The script archives the Mac app, exports it with Developer ID, notarizes and staples the app and the disk image, and publishes a GitHub release `v2.0.0` with these files:

| File | Use |
|---|---|
| `Still.dmg` | The stable download link: `releases/latest/download/Still.dmg` |
| `Still-2.0.0.dmg` | The file that the update feed points to |
| `appcast.xml` | The Sparkle update feed, read from `releases/latest/download/appcast.xml` |
| `Still-2.0.0-dSYMs.zip` | Debug symbols. A copy also stays in `~/Library/Developer/Xcode/Archives/Still-dSYMs/` |

If a file in `Extension/` changed since the last release, raise `version` in `Extension/manifest.json`. The extension reloads itself when the version on disk differs from the one that runs.

Installed copies check the feed once a day and install a new version when Still quits. Settings ▸ Updates turns off the checks or the automatic install.

Before a release, Xcode ▸ Settings ▸ Accounts has the Account Holder's Apple ID signed in. The export signs with the cloud-managed Developer ID certificate of that account, and Apple refuses that certificate to API keys. If a local **Developer ID Application** certificate is in the keychain, the script also signs the disk image with it.

The update signing key is the EdDSA key in the login keychain, account `still`. Its backup is the 1Password item `Home/still - Sparkle update signing key`. On a new Mac, restore it with `generate_keys --account still -f <file>`. If the key is lost, installed copies can not update again.

### Mac diagnostics

Set `STILL_SENTRY_DSN` to the public HTTPS DSN for the Still macOS Sentry project when running `bin/release.sh mac <version>`. Without a DSN the app only writes local logs. With a DSN, users can opt in under Settings ▸ Diagnostics. Still sends crash stacks on the next launch, recording-stage breadcrumbs and error codes, and recording success and failure counts. These diagnostics include app build and system information. Sentry adds a random installation identifier to counts. Meeting audio, captions, titles, and transcripts stay in the meeting library.

Upload the matching `Still.app.dSYM` from that release's dSYM archive to the same Sentry project using `sentry-cli debug-files upload --wait --org <org> --project <project> <path-to-Still.app.dSYM>`. Authenticate the CLI separately from the app DSN. The release's dSYM also works for local symbolication. [Sentry macOS symbol upload guide](https://docs.sentry.io/platforms/apple/guides/macos/dsym/)

To inspect recording logs on the Mac, run:

```sh
log show --last 1h --predicate 'subsystem == "com.andrii.still" AND category == "recording"'
```

To see why a transcription failed or waits for audio, run:

```sh
log show --last 1h --predicate 'subsystem == "com.andrii.still" AND category == "transcription"'
```

## iPhone: TestFlight

```sh
bin/release.sh ios
```

The build number is the UTC time, `YYYYMMDDHHMM`. The App Store Connect API key comes from 1Password, `Home/colouring - App Store Connect API`.

The Mac app is not on TestFlight: TestFlight for Mac needs the App Sandbox, and the sandbox does not allow Accessibility.
