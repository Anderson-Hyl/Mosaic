# hub-v1 · review notes

Status: full Stage A set, pending visual sign-off.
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

Shared scene: Payments (terminal + Git diff + note), Web (tests terminal), folded Release, free meeting note. Membership is `workspaceID`. Wires are default circuit.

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
- `session-diff` and `tour-beside` peek the Web hub on the right; the extra view aspect is empty world, not a second scene.
- `tour-waiting` truncates Payments / Release names so the 2-waiting pill and both waiting arcs stay in 660pt.
- Lobby action buttons and recent rooms capture; the hint row and ⌘N / ⌘K keycaps do not survive `cacheDisplay` of those layer-backed controls. The overlay is otherwise the live view.
- Soundtrack pill is empty on hero / waiting / overview. MusicKit is not a capture prerequisite.
- App Tour assets (`WhatsNew*.imageset`) and mosaic-web copy are still the previous cut. Stage B copies reviewed stills and updates wording.

## Commands

```sh
./Scripts/marketing-assets record
./Scripts/marketing-assets verify
./Scripts/marketing-assets export
```

Pixel tests skip unless `MOSAIC_MARKETING_ASSETS` is set. `MarketingSceneTests` always run.
