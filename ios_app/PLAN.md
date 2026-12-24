# MC-101 Pad — iPad touchscreen controller (plan)

Turn the Roland MC-101 into a touchscreen instrument: an iPadOS app that shows a bigger,
richer view of the device (clip grid, scene bank, track/tone info) and sends touch control
(clip/scene launch, ZEN-Core edits) over USB MIDI SysEx. The MC-101 stays stock; unplug the
iPad and it's a normal MC-101.

## Base

- Fork: `github.com/esaba12/mc-programmer` (MIT), from `douglas-carmichael/mc-programmer`.
- `swift_lib/` is a Swift Package (`MCProgrammer`) with a CoreMIDI transport, `MCClient`,
  `AddressMap`, `ZenCore` (389 named params), `Protocol` (SysEx build/parse).
- App lives in `ios_app/MC101Controller/` and depends on the package via
  `packages: MCProgrammer: path: ../../swift_lib`. iPad-only, deployment target 17.0.

## What the library covers vs. what we add

The library already does the hard wire format: RQ1 reads, DT1 writes, checksums, 7-bit
nibble packing, notes/steps, all 389 ZEN-Core params, scene/clip switching (Program Change),
tone name read/write, full project dump/restore.

We add on top (library gaps):

- **Clip-grid read-back** — read the 8×16 clip names at the `0x20` layer
  (`AddressMap.clipBase(track:clip:)`, 12 bytes each) and render as a grid.
- **Project name** — read 16 bytes at `0x10000000` (`0x10` layer).
- **Tempo / time signature** — the `0x40` metadata block is unmapped; reverse-engineer later.
- **Scene names / params, active-scene/active-clip** — not exposed via SysEx; the UI tracks
  its own selection state.
- **Non-blocking writes** — the library's `transfer` blocks ~50 ms per DT1 write. Live control
  must send `transport.sendRaw(RolandProtocol.buildDT1(...))` on a serial queue, or the
  Program-Change path (`selectClip`/`selectScene`, already non-blocking).
- **Drum-kit tone editing, note-on helpers, hotplug** — later.

## Wire format (agreed by REPORT §12, mcpoker, and the library)

```
RQ1: F0 41 10 00 00 00 5E 11 [A3 A2 A1 A0] [S3..S0] CK F7
DT1: F0 41 10 00 00 00 5E 12 [A3 A2 A1 A0] [data...]   CK F7
CK = (128 - (sum(addr + count|data) % 128)) & 0x7F
```

Address top byte = layer: `0x10` system/project, `0x20` clips/sequencer, `0x30` ZEN-Core
tones, `0x40` system metadata. DT1 has no ack — verify with RQ1 ~300 ms later.

## Known library issues (fix in the fork before relying on step reads)

1. `CoreMIDITransport.handleIncoming` reads packets from a fixed 256-byte struct copy (out-of-
   bounds past the first/long packet). Harmless for our small name reads; must fix for 256-byte
   step reads.
2. `var weakSelf` is captured strongly (leak; `deinit` never runs) — fix to `[weak self]`.
3. `transfer` blocks with a single non-looping `condition.wait` — add a predicate loop + deadline.
4. No hotplug / no client notify block — must rebuild transport on reconnect.

## Open hardware questions (settle on the real unit, first connect)

- Clip-grid **stride conflict**: REPORT's `clip_grid_scan` used `0x220000*track + 0x20000*clip`,
  but the library uses `trkOffset 0x1080000` / `clipOffset 0x80000`. Milestone 1 must confirm
  which stride returns all 64 clip names. Current read: the library's is correct.
- Exact MIDI source/destination display names the MC-101 presents on iPadOS, and its port count.
- `0x40` tempo/time-signature byte offsets (unmapped).

## Milestones

- **M1 — connect + read state (this scaffold).** CoreMIDI connect, enumerate the MC-101, read
  project name + 8×16 clip names into the grid. No firmware/tone writes yet.
- **M2 — touch control.** Tap-to-launch clips and scenes (Program Change), plus a working
  non-blocking ZEN-Core param write path.
- **M3 — richer read-back.** Tone names, track settings, and (with RE) tempo/scene names;
  fix the library's transport bugs and add hotplug.

## Build / install (no paid account)

1. Xcode → Settings → Accounts → add Apple ID (Personal Team).
2. In the project, Signing & Capabilities → automatic, Team = Personal Team. Bundle id
   `com.esaba.mc101controller`.
3. Plug iPad into the Mac, Trust, set a passcode, enable Developer Mode (appears after first
   Xcode connection).
4. Run. First install may need Settings → General → VPN & Device Management → Trust.
5. Free-tier: ~7-day re-sign (re-Run weekly), 3 apps/device, 10 App IDs/7 days. No App Store.

## Physical connection

MC-101 USB-B port = host-side connection. USB-C iPad → one USB-B→USB-C data cable (no adapter).
Lightning iPad → Apple Camera Connection Kit. Run the MC-101 on 4 AA batteries, or use a
powered hub. No iPad driver: MIDI is class-compliant.