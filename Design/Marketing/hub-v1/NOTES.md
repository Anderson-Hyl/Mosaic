# hub-v1 · review notes

Status: Tour v3 visually approved by Anderson on 2026-09-08; website-wide stills retain their previous review status.
These stills are a deterministic fixture, not live agent evidence.

Recorded 2026-09-08 on this machine (macOS 26.5, Xcode 26.5, SnapshotTesting 1.19.4).
`manifest.json` `sourceCommit` is git HEAD.

## What this revision covers

Website (dark + light, 2×):

| ID | Size | Question |
| --- | --- | --- |
| `hero-hubs` | 1440×900 | Several threads on one canvas |
| `hub-membership` | 1080×720 | What belongs together |
| `hub-folded` | 1080×720 | Same IDs, members folded away |
| `attention-waiting` | 1080×720 | Who is waiting |
| `overview` | 1080×720 | Locked overview |
| `session-diff` | 1080×720 | Question beside a real diff |
| `lobby` | 1080×720 | Empty lobby quick start |
| `tile-maximized` | 1080×720 | One tile filling the window |

Tour (dark + light, 660×412 @2×): `tour-ground`, `tour-waiting`, `tour-beside`, `tour-glance`.

Website scene: Payments (terminal + Git diff + note), Web (tests terminal), folded Release, free meeting note. Membership is `workspaceID`. Wires are default circuit.

The first two Tour images retain their `tour-v2` composition: complete Payments
membership and two explicit asks including folded Release. The last two now use
`TourArtworkStage` (`tour-v3`) to compose separately captured native surfaces:
conversation + enlarged Git preview + handoff, then overview + the selected live
session. The 660×412 @2× artwork has transparency around the overlapping panels;
`MosaicTourBackdropView` supplies the continuous accent-blue radial gradient
field and fades into the reading panel. Source screenshots keep their aspect
ratio, and the native diff's complete changed lines remain visible. The overview
and foreground session share the same tile ID, title and waiting question.

## What holds up

- Circle hubs with in-circle names; explicit membership and circuit wires.
- Git tile is a real dirty repo (`RetryPolicy.swift`, 72h → 24h) at `/tmp/mosaic-demo/payments`.
- Terminals are painted SwiftTerm screens.
- Waiting count 2 is grok · payments (visible tag) plus grok · release (folded Release hub). The pill matches that pair.
- `hub-folded` uses the same camera as `hub-membership`; members hide without moving.
- Locked overview keeps hub circles, not old region plates. Free meeting note is a glance card.
- Maximized Git shows the full working-tree diff under the Payments header.
- Lobby is the current empty quick start, with Payments / Web as recent rooms.
- Pixel sizes match the contract. Verify passed on this machine with local raster tolerance (`precision` 0.99, `perceptualPrecision` 0.98) for SwiftTerm / Git AA.

## What to look at before Stage B

- Git outline column still truncates `Changed` / `RetryPolicy.swift` at tile size; maximize is the readable diff.
- `hub-folded` is sparse by design — same geometry, tiles gone.
- Overview does not paint failed on a hub. Failed is a tile glance status; workspace members are grouped into hubs, which only caption waiting. `grok · release` is reported failed in the fixture, but the still shows waiting on Payments plus the meeting-note card.
- Website `session-diff` still peeks the Web hub on the right. Tour has an independent composition with no neighbouring hub crop.
- Lobby action buttons and recent rooms capture; the hint row and ⌘N / ⌘K keycaps do not survive `cacheDisplay` of those layer-backed controls. The overlay is otherwise the live view.
- Soundtrack pill is empty on hero / waiting / overview. MusicKit is not a capture prerequisite.
- App Tour assets (`WhatsNew*.imageset`) use the new dark/light artwork. The Tour content revision is `tour-v3`; website delivery remains separate.

## Commands

```sh
./Scripts/marketing-assets record
./Scripts/marketing-assets verify
./Scripts/marketing-assets export
```

Pixel tests skip unless `MOSAIC_MARKETING_ASSETS` is set. `MarketingSceneTests` always run.

Tour-only verification (2026-09-08: two successive passes, dark and light):

```sh
MOSAIC_MARKETING_ASSETS=1 swift test --package-path MosaicPackage --filter 'HomepageSnapshotTests.*tour'
```

The focused run including `MarketingSceneTests`, `MosaicTourTests` and
`WhatsNewRecordTests` passed all 29 tests; the Debug app built successfully.
