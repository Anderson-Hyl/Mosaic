# hub-v1 · review notes

Status: first sample, pending visual sign-off.
These stills are a deterministic fixture, not live agent evidence.

Recorded 2026-09-08 on this machine (macOS 26.5, Xcode 26.5, SnapshotTesting 1.19.4).
`manifest.json` `sourceCommit` is git HEAD; the pixels include the current Hub v3 working tree.

## What this revision covers

Hero (`hero-hubs`, 1440×900 @2×) and Tour page 1 (`tour-ground`, 660×412 @2×), dark and light.

Shared scene: Payments (terminal + Git diff + note), Web (tests terminal), folded Release, free meeting note. Membership is `workspaceID`. Wires are default circuit.

## What holds up

- Circle hubs with in-circle names; Payments / Web / Release are readable on hero.
- Explicit membership and circuit wires, not region frames.
- Git tile is a real dirty repo (`RetryPolicy.swift`, 72h → 24h) at `/tmp/mosaic-demo/payments`.
- Terminals are painted SwiftTerm screens, not empty-state chrome.
- Tour page 1 is one hub and three members; minimap and soundtrack are off so they do not cover the story.
- Pixel size matches the contract: 2880×1800 and 1320×824.
- Verify without `SNAPSHOT_TESTING_RECORD` passed on the recording machine.

## What to look at before expanding the set

- Git outline column still truncates `Changed` / `RetryPolicy.swift`; the preview heading carries the file name.
- Hero has empty canvas on the right. Tightening the camera would crop Web or the folded Release.
- Tour chrome (lobby / zoom / jump) sits on the top edge of the grok tile wire.
- Folded Release caption is `1 tile`; the hidden member is not shown, by design.
- Soundtrack pill is part of hero chrome and has no song (MusicKit is not a capture prerequisite).

`mosaic-web` now uses the dark Hero on desktop and the Tour page 1 crop on
phones. App Tour assets (`WhatsNew*.imageset`) are still the previous cut.

Old site stills that the HTML no longer references live in `mosaic-web/assets/archive/`.

## Commands

```sh
./Scripts/marketing-assets record
./Scripts/marketing-assets verify
./Scripts/marketing-assets export
```

Pixel tests skip unless `MOSAIC_MARKETING_ASSETS` is set. `MarketingSceneTests` always run.
