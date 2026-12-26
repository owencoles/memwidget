# MemWidget

A tiny native macOS desktop widget for the Mac mini: an Activity-Monitor-style
memory card that sits on the desktop (behind windows, on all Spaces) and shows
memory pressure at a glance.

![layout: MEMORY PRESSURE header + green history chart, Physical Memory /
Memory Used / Cached Files / Swap Used, App Memory / Wired Memory / Compressed]

## What it shows

- **Green area chart** — rolling ~8-minute history of memory used (2 s samples).
  Always green by preference; the kernel pressure level (`kern.memorystatus_vm_pressure_level`)
  is still sampled and available if a status cue is ever wanted.
- **Stat columns** — Physical Memory, Memory Used, Cached Files, Swap Used,
  App Memory, Wired Memory, Compressed (from `vm_stat`, `sysctl vm.swapusage`,
  `sysctl hw.memsize`).

## Behavior

- Desktop-level window (`kCGDesktopWindowLevel`): lives on the desktop, stays
  behind app windows, appears on every Space.
- **Drag** with the left mouse button anywhere on the card; position persists
  across restarts (UserDefaults `widgetOrigin`).
- **Right-click** menu: Keep on Top (floating level), Reset Position, Quit.
- No Dock icon (`LSUIElement`), kept alive by a user LaunchAgent
  (`app.owen.memwidget`, RunAtLoad + KeepAlive).

## Build & install

```bash
./build.sh          # compiles, bundles to ~/Applications/MemWidget.app,
                    # installs/refreshes the LaunchAgent, relaunches
```

Requires only the Xcode command-line tools (`swiftc`). Single file: `main.swift`.

`MemWidget --snapshot` renders the widget to a PNG for verification without a
screen (this Mac mini's `screencapture` and synthetic-input paths are TCC-gated).

## Pitfalls (learned the hard way, macOS 27 SDK)

- `NSBezierPath` no longer answers `mutableCopyWithZone:` — copying a path
  traps at runtime. Build the chart fill path in its own loop.
- `isMovableByWindowBackground` is unreliable on a borderless, non-key window:
  drag is implemented with explicit `mouseDown`/`mouseDragged`.
- `screencapture -x` can fail with "could not create image from display" even
  with a display attached; verify via `--snapshot` plus a
  `CGWindowListCopyWindowInfo` probe (without `.excludeDesktopElements`).
- Clicks received are logged to `~/Library/Logs/memwidget-input.log` as a
  diagnostic for desktop-level event routing.
