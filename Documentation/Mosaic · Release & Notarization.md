# Mosaic · Release & Notarization

How a Release build becomes something another Mac will open. `Scripts/release`
runs the whole path; this document is the part a script cannot do — the one-time
account setup, the decisions behind the signing configuration, and the checks
that only a human can make.

Team **J24ZKG6Q2X** — the same account the Debug build signs with.

---

## One-time setup

Both steps need a person with the Apple ID that owns team J24ZKG6Q2X. Neither
can be scripted, and `Scripts/release preflight` refuses to build until both are
done.

### 1. A Developer ID Application certificate

Notarization only accepts binaries signed with **Developer ID Application**. An
Apple Development certificate (what the Debug build and every earlier Release
build used) carries `get-task-allow=true` and is rejected; Apple Distribution is
for the App Store, a different channel with different requirements.

Xcode ▸ Settings ▸ Accounts ▸ *(the Apple ID for team J24ZKG6Q2X)* ▸
**Manage Certificates** ▸ **+** ▸ **Developer ID Application**.

The private key lands in the login keychain. Back it up — Apple issues a limited
number of Developer ID certificates per account, and losing the key is not a
routine thing to recover from. Confirm with:

```sh
security find-identity -v -p codesigning | grep "Developer ID Application"
```

### 2. Notary credentials in the keychain

Create an app-specific password at
[appleid.apple.com](https://appleid.apple.com) ▸ Sign-In and Security ▸
App-Specific Passwords, then store it once under the profile the script expects:

```sh
xcrun notarytool store-credentials mosaic-notary \
  --apple-id <the Apple ID for team J24ZKG6Q2X> \
  --team-id J24ZKG6Q2X \
  --password <app-specific-password>
```

An App Store Connect API key works too (`--key` / `--key-id` / `--issuer`) and is
the better choice once this runs on CI, where an app-specific password would be a
shared secret with no scoping.

A first submission can come back **statusCode 7000**: "Team is not yet
configured for notarization." That is the team, not the binary — retrying
`Scripts/release` will get the same rejection. The Account Holder should accept
any outstanding agreements on [developer.apple.com](https://developer.apple.com)
and App Store Connect, then if it persists open a ticket under Development and
Technical / Other Development or Technical Questions. Once Apple enables the
team, the internal notarize stage can be retried in the retained clean release checkout,
without replacing the verified source or test receipt.

---

## Cutting a build

```sh
Scripts/release --plan          # read-only overview
Scripts/release                 # fresh origin/main → all tests → signed/notarized DMG
Scripts/release --validate      # current checkout: full tests + archive/export only
Scripts/release --publish --notes /absolute/path/release-notes.md
```

| Stage | What it does |
| ----- | ------------ |
| `preflight` | certificate, notary profile, tools, version, working-tree cleanliness |
| `archive` | `xcodegen generate` then `xcodebuild archive -configuration Release` |
| `export` | `-exportArchive` with `Scripts/ExportOptions.plist` — re-signs Developer ID |
| `verify` | signature, Developer ID authority, hardened runtime on, `get-task-allow` absent |
| `notarize` | zip → `notarytool submit --wait` → `stapler staple`; prints the notary log on rejection |
| `dmg` | disk image with an `/Applications` symlink, signed, notarized, stapled |
| `check` | `stapler validate` + `spctl --assess` on both artifacts |

Default releases run in a fresh detached checkout under `.build/Releases/`. Its
`.build/Distribution/` contains `Mosaic.app`, `Mosaic-<version>-<build>.dmg`, and
`release.json`. After a successful run `Scripts/release` calls `Scripts/build-cleanup`:
published files of every snapshot (DMG, `release.json`, notes, appcast,
packaging and stage logs, dSYMs) are copied to `.release-archive/Mosaic-<version>-<build>-<sha>/`,
the run's build caches (`DerivedDataRelease*`, `SparkleTools`, `Archives`,
result bundles) are dropped, and the snapshots are removed: none is kept by
default, since a release can be rebuilt from its commit (`--keep-snapshots N`
to keep some, or `--keep-all-snapshots` to skip). Snapshots go
through `git worktree remove` without `--force`. A failed run after the last
published one is kept whole for a retry, and removed once a later run is
published. The
archive is never pruned. See `Mosaic · Release Pipeline & Xcode Cloud.md` for the full
test gate, Cloud archive handoff, website publication, and local validation mode.

Version comes from `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` in
`project.yml` and is bumped by editing that file. There is no bump script and no
tagging convention yet.

---

## Why the entitlements files are empty

`Mosaic/Mosaic.Release.entitlements` is an empty dict, and that is correct for
this app rather than an oversight:

- **No App Sandbox.** Mosaic spawns shells, `git`, and agent CLIs against
  arbitrary user directories. Sandboxing it would mean a bookmark-scoped
  redesign of every directory binding. That also rules out the Mac App Store,
  which is a channel decision, not an accident.
- **Screen Recording** (`windowStream` tiles) and **Apple Music** are TCC
  prompts driven by the `Info.plist` usage strings, not entitlements.
- **MusicKit** needs the App Service ticked on the App ID in the developer
  portal for *both* bundle ids — a portal setting, not an entitlement.
- **WKWebView** needs no JIT entitlement; WebKit's JavaScript runs in Apple's own
  XPC processes.

The one entitlement the app would need is `com.apple.security.automation.apple-events`,
and only if it ever sends Apple Events again. It does not — but
`NSAppleEventsUsageDescription` is still declared in `project.yml` from the
deleted Music.app fallback. Harmless to notarization, false as documentation;
worth removing.

The shipped Debug build is the evidence that nothing here needs more. It carries
exactly one entitlement, `com.apple.security.get-task-allow`, and **no
`embedded.provisionprofile`** — automatic signing decided this app claims no
capability that requires a profile. A Developer ID export therefore only swaps
the certificate and drops `get-task-allow`, leaving an empty entitlement set.

---

## What the pipeline cannot prove

`spctl` accepting the app on the machine that built it is weak evidence. After
the first notarized build, check by hand:

1. **A Mac that never built it.** Copy the disk image over, open it. This is the
   only real Gatekeeper test. Locally, `xattr -w com.apple.quarantine` on the
   image approximates it.
2. **Soundtrack.** Open the chrome music pill and bind a song. MusicKit keys off
   bundle id and team, both unchanged by the certificate swap, and the Debug
   build already plays without a provisioning profile — so this should hold. It
   is still the least load-bearing assumption in the configuration, and the
   Release bundle id needs MusicKit ticked on its own App ID. Test it, don't
   reason about it.
3. **Window stream.** Point a tile at a window and grant Screen Recording. The
   Release bundle id (`com.stareraadaspace.mosaic`) has its own TCC record,
   independent of every Debug grant.
4. **A first launch with no database.** Release keeps its data in
   `~/Library/Application Support/Mosaic/` and runs the v1→v9 migration chain for
   real — Debug erases on schema change and never exercises it. Move that folder
   aside and launch. Note that `MosaicApplication.swift:11` bootstraps the
   database with `try!`, so a migration failure is a launch crash with no message.

---

## Not solved here

- **Cloud configuration pending activation.** Shared scheme now includes all seven test
  targets; local release and Cloud Archive preflight use the same fail-closed test gate.
  Commit/merge the pipeline and connect the initial Cloud workflow before claiming CI is live.
- **Updater lifecycle still pending.** Sparkle 2.9.6 and the Release public key are
  configured; D2 must connect the updater/menu/feed before the first public release.
  `Documentation/Mosaic · Sparkle Integration.md` records the remaining work.
- **No crash reporting.** dSYMs are produced next to the archive and then
  forgotten.
- **`MosaicControl` still links into Release** (`project.yml`), so the whole
  UIDriver ships as dead code. The control socket is `#if DEBUG` and never
  starts, but the symbols are in the binary.
- **`/tmp` logging in Release** — `SoundtrackDebugLog.swift` and
  `WeatherRainView.swift` append unconditionally.
