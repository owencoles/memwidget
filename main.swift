import Cocoa

// MARK: - Stats

struct MemStats {
    var totalBytes: Double = 0
    var usedBytes: Double = 0
    var appBytes: Double = 0
    var wiredBytes: Double = 0
    var compressedBytes: Double = 0
    var cachedBytes: Double = 0
    var swapUsedBytes: Double = 0
    var pressureLevel: Int = 0   // 0 normal, 1 warn, 2 critical
}

func sysctlUInt64(_ name: String) -> UInt64 {
    var value: UInt64 = 0
    var size = MemoryLayout<UInt64>.size
    if sysctlbyname(name, &value, &size, nil, 0) == 0 { return value }
    return 0
}

func runCapture(_ path: String, _ args: [String]) -> String {
    let task = Process()
    task.launchPath = path
    task.arguments = args
    let pipe = Pipe()
    task.standardOutput = pipe
    do { try task.run() } catch { return "" }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    task.waitUntilExit()
    return String(data: data, encoding: .utf8) ?? ""
}

func fmtBytes(_ b: Double) -> String {
    let gb = b / 1_073_741_824
    if gb >= 1 { return String(format: "%.2f GB", gb) }
    return String(format: "%.1f MB", b / 1_048_576)
}

func collectStats() -> MemStats {
    var s = MemStats()
    s.totalBytes = Double(sysctlUInt64("hw.memsize"))

    var level: Int32 = 0
    var size = MemoryLayout<Int32>.size
    if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 {
        s.pressureLevel = Int(max(0, min(2, level)))
    }

    let text = runCapture("/usr/bin/vm_stat", [])
    var pageSize = 4096
    if let r = text.range(of: #"page size of \d+ bytes"#, options: .regularExpression) {
        let digits = text[r].filter { $0.isNumber }
        pageSize = Int(digits) ?? 4096
    }

    var active = 0.0, inactive = 0.0, speculative = 0.0
    var wired = 0.0, compOccupied = 0.0, purgeable = 0.0, fileBacked = 0.0, anonymous = 0.0
    for line in text.split(separator: "\n") {
        let parts = line.split(separator: ":", omittingEmptySubsequences: true)
        guard parts.count == 2 else { continue }
        let key = parts[0].trimmingCharacters(in: .whitespaces)
        let val = Double(parts[1].trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: ".", with: "")) ?? 0
        switch key {
        case "Pages active": active = val
        case "Pages inactive": inactive = val
        case "Pages speculative": speculative = val
        case "Pages wired down": wired = val
        case "Pages occupied by compressor": compOccupied = val
        case "Pages purgeable": purgeable = val
        case "File-backed pages": fileBacked = val
        case "Anonymous pages": anonymous = val
        default: break
        }
    }
    let ps = Double(pageSize)
    // Activity Monitor footer parity: Memory Used = App Memory + Wired Memory +
    // Compressed Memory. App Memory ~ anonymous pages; Cached Files ~
    // file-backed pages. (Counting every non-free page as "used" overcounts:
    // AM books inactive/file-cache pages under Cached Files instead.)
    s.appBytes = anonymous * ps
    s.wiredBytes = wired * ps
    s.compressedBytes = compOccupied * ps
    s.cachedBytes = fileBacked * ps
    s.usedBytes = s.appBytes + s.wiredBytes + s.compressedBytes

    // Swap used via sysctl CLI text ("used = 142.25M")
    let sw = runCapture("/usr/sbin/sysctl", ["vm.swapusage"])
    if let r = sw.range(of: #"used = [\d.]+[MGT]?B?"#, options: .regularExpression) {
        let num = sw[r].replacingOccurrences(of: "used = ", with: "")
        var mult = 1_048_576.0
        if num.hasSuffix("G") { mult = 1_073_741_824 }
        else if num.hasSuffix("T") { mult = 1_099_511_627_776 }
        s.swapUsedBytes = (Double(num.filter { $0.isNumber || $0 == "." }) ?? 0) * mult
    }
    return s
}

// MARK: - Widget view

final class WidgetView: NSView {
    var stats = MemStats() { didSet { needsDisplay = true } }
    var history: [Double] = []   // rolling used-fraction samples, 0...1
    let historyMax = 240

    func pushSample(_ frac: Double) {
        if history.isEmpty { history.append(contentsOf: Array(repeating: frac, count: 90)) }
        history.append(frac)
        if history.count > historyMax { history.removeFirst(history.count - historyMax) }
        needsDisplay = true
    }

    // Explicit drag: isMovableByWindowBackground is unreliable on a
    // borderless, non-key window at desktop level.
    private var dragStartScreen: NSPoint = .zero
    private var dragStartOrigin: NSPoint = .zero

    override func mouseDown(with event: NSEvent) {
        dragStartScreen = NSEvent.mouseLocation
        dragStartOrigin = window?.frame.origin ?? .zero
        // diagnostic: prove clicks reach the widget (TCC blocks synthetic input)
        let log = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Logs/memwidget-input.log")
        let line = "mouseDown at \(dragStartScreen)\n"
        if let data = line.data(using: .utf8) {
            if let fh = try? FileHandle(forWritingTo: log) {
                fh.seekToEndOfFile(); fh.write(data); try? fh.close()
            } else {
                try? data.write(to: log)
            }
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let w = window else { return }
        let now = NSEvent.mouseLocation
        w.setFrameOrigin(NSPoint(x: dragStartOrigin.x + now.x - dragStartScreen.x,
                                 y: dragStartOrigin.y + now.y - dragStartScreen.y))
    }

    override func rightMouseDown(with event: NSEvent) {
        guard let delegate = NSApp.delegate as? AppDelegate else { return }
        let menu = NSMenu()
        let topItem = NSMenuItem(title: "Keep on Top", action: #selector(AppDelegate.toggleKeepOnTop(_:)), keyEquivalent: "")
        topItem.target = delegate
        topItem.state = delegate.keepOnTop ? .on : .off
        menu.addItem(topItem)
        let resetItem = NSMenuItem(title: "Reset Position", action: #selector(AppDelegate.resetPosition(_:)), keyEquivalent: "")
        resetItem.target = delegate
        menu.addItem(resetItem)
        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: "Quit Widget", action: #selector(AppDelegate.quit(_:)), keyEquivalent: "")
        quitItem.target = delegate
        menu.addItem(quitItem)
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    override func draw(_ dirtyRect: NSRect) {
        let card = bounds.insetBy(dx: 4, dy: 4)
        let cardPath = NSBezierPath(roundedRect: card, xRadius: 14, yRadius: 14)
        NSColor(calibratedWhite: 0.06, alpha: 0.94).setFill()
        cardPath.fill()
        NSColor(white: 1, alpha: 0.10).setStroke()
        cardPath.lineWidth = 1
        cardPath.stroke()

        // Chart fill is always green (Owen's preference); the kernel pressure
        // level stays in stats.pressureLevel if a status cue is wanted later.
        let levelColor = NSColor.systemGreen

        // MARK: left panel — header, rule, pressure history chart
        let panelW: CGFloat = 224
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 9.5, weight: .semibold),
            .foregroundColor: NSColor(white: 1, alpha: 0.6),
            .kern: 1.1,
        ]
        let title = "MEMORY PRESSURE" as NSString
        let tw = title.size(withAttributes: titleAttrs).width
        title.draw(at: CGPoint(x: card.minX + (panelW - tw) / 2, y: card.maxY - 26),
                   withAttributes: titleAttrs)

        let ruleY = card.maxY - 34
        let rule = NSBezierPath()
        rule.move(to: CGPoint(x: card.minX + 10, y: ruleY))
        rule.line(to: CGPoint(x: card.minX + panelW - 10, y: ruleY))
        NSColor(white: 1, alpha: 0.22).setStroke()
        rule.lineWidth = 1
        rule.stroke()

        let chartRect = NSRect(x: card.minX + 10, y: card.minY + 12,
                               width: panelW - 20, height: ruleY - 10 - (card.minY + 12))
        drawChart(in: chartRect, color: levelColor)

        // MARK: dividers
        let divX1 = card.minX + panelW
        let colW: CGFloat = 178
        let divX2 = divX1 + 18 + colW + 18
        NSColor(white: 1, alpha: 0.12).setStroke()
        for dx in [divX1, divX2] {
            let p = NSBezierPath()
            p.move(to: CGPoint(x: dx, y: card.minY + 12))
            p.line(to: CGPoint(x: dx, y: card.maxY - 12))
            p.lineWidth = 1
            p.stroke()
        }

        // MARK: stat columns
        let labelAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: NSColor(white: 1, alpha: 0.92),
        ]
        let valueAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .regular),
            .foregroundColor: NSColor(white: 1, alpha: 0.80),
        ]

        func row(_ label: String, _ value: String, x: CGFloat, valueRight: CGFloat, y: CGFloat) {
            (label as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: labelAttrs)
            let v = value as NSString
            let vw = v.size(withAttributes: valueAttrs).width
            v.draw(at: CGPoint(x: valueRight - vw, y: y), withAttributes: valueAttrs)
        }

        let rowSpacing: CGFloat = 27
        var y = card.maxY - 40
        let midX = divX1 + 18
        let midRight = divX1 + 18 + colW
        row("Physical Memory:", fmtBytes(stats.totalBytes), x: midX, valueRight: midRight, y: y); y -= rowSpacing
        row("Memory Used:", fmtBytes(stats.usedBytes), x: midX, valueRight: midRight, y: y); y -= rowSpacing
        row("Cached Files:", fmtBytes(stats.cachedBytes), x: midX, valueRight: midRight, y: y); y -= rowSpacing
        row("Swap Used:", fmtBytes(stats.swapUsedBytes), x: midX, valueRight: midRight, y: y)

        let rightX = divX2 + 18
        let rightRight = card.maxX - 16
        var yr = card.maxY - 54
        row("App Memory:", fmtBytes(stats.appBytes), x: rightX, valueRight: rightRight, y: yr); yr -= rowSpacing
        row("Wired Memory:", fmtBytes(stats.wiredBytes), x: rightX, valueRight: rightRight, y: yr); yr -= rowSpacing
        row("Compressed:", fmtBytes(stats.compressedBytes), x: rightX, valueRight: rightRight, y: yr)
    }

    private func drawChart(in r: NSRect, color: NSColor) {
        guard history.count > 1 else { return }
        let n = history.count
        let top = NSBezierPath()
        let fill = NSBezierPath()
        for i in 0..<n {
            let x = r.minX + r.width * CGFloat(i) / CGFloat(n - 1)
            let y = r.minY + CGFloat(min(1, max(0, history[i]))) * r.height
            let pt = CGPoint(x: x, y: y)
            if i == 0 { top.move(to: pt); fill.move(to: pt) }
            else { top.line(to: pt); fill.line(to: pt) }
        }
        fill.line(to: CGPoint(x: r.maxX, y: r.minY))
        fill.line(to: CGPoint(x: r.minX, y: r.minY))
        fill.close()
        color.withAlphaComponent(0.9).setFill()
        fill.fill()
        // brighter top edge
        if let edge = color.blended(withFraction: 0.4, of: .white) {
            edge.setStroke()
            top.lineWidth = 1.5
            top.stroke()
        }
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let widgetW: CGFloat = 640
    let widgetH: CGFloat = 152
    var window: NSWindow!
    let view = WidgetView()
    var timer: Timer?
    var keepOnTop = false

    // Desktop-widget band: above the Finder desktop window (-2147483603, which
    // eats all clicks at lower levels) but below normal app windows (0).
    // Key 2 (-2147483623) sits BELOW Finder's desktop window = no mouse events.
    let desktopLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(CGWindowLevelKey(rawValue: 3)!)))

    func applicationDidFinishLaunching(_ notification: Notification) {
        let screen = (NSScreen.main ?? NSScreen.screens.first)!.frame
        let def = UserDefaults.standard
        var origin = CGPoint(x: screen.maxX - widgetW - 28, y: screen.minY + 28)
        if let s = def.string(forKey: "widgetOrigin") {
            let parts = s.split(separator: ",").compactMap { Double($0) }
            if parts.count == 2 { origin = CGPoint(x: parts[0], y: parts[1]) }
        }
        // clamp into screen (size changed since last run)
        origin.x = min(max(origin.x, screen.minX + 8), screen.maxX - widgetW - 8)
        origin.y = min(max(origin.y, screen.minY + 8), screen.maxY - widgetH - 8)
        keepOnTop = def.bool(forKey: "keepOnTop")

        window = NSWindow(
            contentRect: NSRect(x: origin.x, y: origin.y, width: widgetW, height: widgetH),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.level = keepOnTop ? .floating : desktopLevel
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.isMovable = true
        window.isMovableByWindowBackground = false  // view implements drag itself
        window.delegate = self
        window.contentView = view
        window.orderFrontRegardless()

        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    func refresh() {
        let s = collectStats()
        view.stats = s
        if s.totalBytes > 0 {
            view.pushSample(min(1, max(0, s.usedBytes / s.totalBytes)))
        }
    }

    func windowDidMove(_ notification: Notification) {
        if let w = notification.object as? NSWindow {
            let o = w.frame.origin
            UserDefaults.standard.set("\(o.x),\(o.y)", forKey: "widgetOrigin")
        }
    }
}

extension AppDelegate {
    @objc func toggleKeepOnTop(_ sender: NSMenuItem) {
        keepOnTop.toggle()
        window.level = keepOnTop ? .floating : desktopLevel
        UserDefaults.standard.set(keepOnTop, forKey: "keepOnTop")
    }

    @objc func resetPosition(_ sender: Any?) {
        guard let screen = NSScreen.main else { return }
        let origin = CGPoint(x: screen.frame.maxX - widgetW - 28, y: screen.frame.minY + 28)
        window.setFrameOrigin(origin)
        UserDefaults.standard.set("\(origin.x),\(origin.y)", forKey: "widgetOrigin")
    }

    @objc func quit(_ sender: Any?) {
        NSApp.terminate(nil)
    }
}

let app = NSApplication.shared
let appDelegate = AppDelegate()
app.delegate = appDelegate
app.setActivationPolicy(.accessory)

// Snapshot mode for verification: render the widget to a PNG and exit.
if CommandLine.arguments.contains("--snapshot") {
    let v = WidgetView(frame: NSRect(x: 0, y: 0, width: 640, height: 152))
    var s = MemStats()
    s.totalBytes = 34_359_738_368
    s.appBytes = 2.86 * 1_073_741_824
    s.wiredBytes = 23.68 * 1_073_741_824
    s.compressedBytes = 2.28 * 1_073_741_824
    s.cachedBytes = 2.44 * 1_073_741_824
    s.usedBytes = s.appBytes + s.wiredBytes + s.compressedBytes
    s.swapUsedBytes = 142.3 * 1_048_576
    s.pressureLevel = 1   // snapshot proves the chart stays green even at Warning
    v.stats = s
    for i in 0..<120 {
        let wobble = 0.015 * sin(Double(i) / 7.0) + 0.01 * sin(Double(i) / 2.3)
        v.history.append(0.90 + wobble)
    }
    let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
    v.cacheDisplay(in: v.bounds, to: rep)
    let data = rep.representation(using: .png, properties: [:])!
    try! data.write(to: URL(fileURLWithPath: "/Users/owen/.hermes/profiles/splash/cache/scratch/memwidget/snapshot.png"))
    exit(0)
}

app.run()
