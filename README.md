# MemWidget

A macOS desktop widget that shows memory at a glance, in the style of
Activity Monitor.

![MemWidget](docs/screenshot.png)

It sits on the desktop behind your windows, on every Space, and shows a
rolling history chart of memory used plus the same numbers as the Activity
Monitor memory footer.

## What it shows

- Memory used history chart, rolling ~8 minutes, updated every 2 seconds
- Memory used, app memory, wired memory and compressed, using the same
  definitions as Activity Monitor (memory used = app + wired + compressed)
- Cached files and swap used
- Physical memory total

The chart is drawn in a single green. Values come from `vm_stat`,
`sysctl hw.memsize` and `sysctl vm.swapusage`. No network access, no extra
permissions, nothing running except the widget itself.

## Install

Two ways.

### Prebuilt (no build)

Download `MemWidget-1.1.0.zip` from the releases page, unzip it, move
`MemWidget.app` to your Applications folder and open it once. To also start
it at login, run `enable-autostart.sh` from the unzipped folder.

### From source

    git clone https://github.com/owencoles/memwidget
    cd memwidget
    ./build.sh

`build.sh` is the entire build: it compiles `main.swift` with `swiftc`,
bundles the result into `~/Applications/MemWidget.app`, installs the
per-user LaunchAgent that starts the widget at login, and launches it.
Requires macOS 13 or newer and the Xcode command line tools. There is no
Xcode project and no other dependencies.

## Usage

- Move it: left-click and drag anywhere on the widget. The position is
  remembered across restarts.
- Right-click for the menu: Keep on Top, Reset Position, Quit Widget.
- The widget stays on the desktop: behind app windows, visible on every
  Space.

## Notes

- The window sits one level above the Finder desktop window. At lower
  "desktop" levels the Finder desktop window swallows all mouse events and
  the widget cannot be clicked.
- `MemWidget --snapshot` renders the widget to a PNG, useful on machines
  where screen capture is restricted.
- Everything lives in `main.swift`; there is no Xcode project.

## License

MIT. See LICENSE.
