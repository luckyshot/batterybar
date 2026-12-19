import AppKit
import IOKit
import IOKit.ps
import ServiceManagement

// MARK: - Battery reading

enum Battery {
    static func read() -> BatteryState? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }

        var props: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let d = props?.takeRetainedValue() as? [String: Any] else { return nil }

        var state = BatteryState.decode(d)
        state?.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        return state
    }

    static func adapterWatts() -> Int? {
        let details = IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String: Any]
        return details?[kIOPSPowerAdapterWattsKey] as? Int
    }
}

// MARK: - Menu bar drawing

final class BarView: NSView {
    static let itemWidth: CGFloat = 66
    // Ignore changes to menu-only details and sub-watt fluctuations.
    private struct Icon: Equatable {
        let percent: Int
        let limit: Int
        let full: Bool
        let lowPower: Bool
        let watts: Int?
        let time: String
    }
    private var icon: Icon?

    func update(_ state: BatteryState?) {
        let next = state.map { s in
            Icon(percent: s.percent, limit: s.limit, full: s.atLimit || s.percent == 100,
                 lowPower: s.lowPower, watts: s.charging ? Int(s.watts.rounded()) : nil,
                 time: s.plugged && !s.charging ? (s.atLimit ? "Full" : "On hold") : s.minutes.map(Self.fmt) ?? "–:––")
        }
        guard next != icon else { return }
        icon = next
        needsDisplay = true
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }   // let the status button get clicks

    override func draw(_ dirtyRect: NSRect) {
        effectiveAppearance.performAsCurrentDrawingAppearance { self.drawContents() }
    }

    private func drawContents() {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        // 1pt below, 2pt above: leaves a hairline of breathing room under the top of the menu bar
        let h = min(bounds.height - 2.5, 21)
        let capW: CGFloat = 1.5
        let rect = NSRect(x: 1, y: 1, width: bounds.width - 2 - capW, height: h)
        let radius: CGFloat = 5
        let text = NSColor.labelColor

        // Track
        NSColor(white: dark ? 1 : 0, alpha: dark ? 0.10 : 0.06).setFill()
        // Trace the terminal as part of the body so there is no internal seam.
        let outline = NSBezierPath()
        let minX = rect.minX, right = rect.maxX
        let bottom = rect.minY, top = rect.maxY
        let tipBottom = rect.midY - 3.5, tipTop = rect.midY + 3.5
        func corner(_ x: CGFloat, _ y: CGFloat, toward next: NSPoint, radius: CGFloat) {
            outline.appendArc(from: NSPoint(x: x, y: y), to: next, radius: radius)
        }
        outline.move(to: NSPoint(x: rect.midX, y: bottom))
        corner(right, bottom, toward: NSPoint(x: right, y: tipBottom), radius: radius)
        outline.line(to: NSPoint(x: right, y: tipBottom))
        corner(right + capW, tipBottom, toward: NSPoint(x: right + capW, y: tipTop), radius: capW / 2)
        corner(right + capW, tipTop, toward: NSPoint(x: right, y: tipTop), radius: capW / 2)
        outline.line(to: NSPoint(x: right, y: tipTop))
        corner(right, top, toward: NSPoint(x: minX, y: top), radius: radius)
        corner(minX, top, toward: NSPoint(x: minX, y: bottom), radius: radius)
        corner(minX, bottom, toward: NSPoint(x: right, y: bottom), radius: radius)
        outline.close()
        outline.fill()

        // Use the charged portion's color for the outline as well.
        let fillColor: NSColor
        if (icon?.percent ?? 100) <= 20 {
            fillColor = NSColor.systemRed.withAlphaComponent(dark ? 0.6 : 0.5)
        } else {
            fillColor = NSColor(white: dark ? 1 : 0, alpha: dark ? 0.24 : 0.12)
        }
        let px = 1 / max(window?.backingScaleFactor ?? 2, 1)
        NSGraphicsContext.saveGraphicsState()
        outline.addClip()
        outline.lineWidth = 2 * px
        fillColor.setStroke()
        outline.stroke()
        NSGraphicsContext.restoreGraphicsState()

        guard let s = icon else {
            draw("–", at: NSPoint(x: rect.minX + 6, y: rect.midY - 6), font: .systemFont(ofSize: 10.5, weight: .semibold), color: text)
            return
        }

        // Fill (battery level)
        NSGraphicsContext.saveGraphicsState()
        outline.addClip()
        fillColor.setFill()
        // Reaching the charge limit counts as full while plugged in: body and tip draw completely filled
        let level = min(1, CGFloat(s.percent) / CGFloat(s.limit))
        let fillWidth = s.full ? rect.width + capW : rect.width * level
        NSRect(x: rect.minX, y: rect.minY, width: fillWidth, height: rect.height).fill()
        NSGraphicsContext.restoreGraphicsState()

        // Two lines centred as a block on their cap heights (not line boxes, which carry extra padding)
        let topFont = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold)
        let botFont = NSFont.monospacedDigitSystemFont(ofSize: 8, weight: .regular)
        let gap: CGFloat = 2
        let block = topFont.capHeight + gap + botFont.capHeight
        let botBase = ((rect.midY - block / 2 - 0.5) / px).rounded() * px   // -0.5: optical, digits/% sit a touch above cap height
        let topBase = botBase + botFont.capHeight + gap
        let topY = topBase + topFont.descender     // draw(at:) takes the line's bottom, below the baseline
        let botY = botBase + botFont.descender
        let iconMid = topBase + topFont.capHeight / 2

        // Line 1: percentage + bolt + leaf
        let left = rect.minX + 5
        var x = left + draw("\(s.percent)%", at: NSPoint(x: left, y: topY), font: topFont, color: text) + 1.5
        if s.watts != nil {
            x += symbol("bolt.fill", centeredAt: NSPoint(x: x, y: iconMid), size: 8, color: text) + 1
        }
        if s.lowPower {
            symbol("leaf.fill", centeredAt: NSPoint(x: x, y: iconMid), size: 7.5, color: text.withAlphaComponent(0.8))
        }

        // Line 2: time left-aligned, wattage right-aligned while charging
        draw(s.time, at: NSPoint(x: left, y: botY), font: botFont, color: text)
        if let watts = s.watts {
            let w = "\(watts) W"
            let width = (w as NSString).size(withAttributes: [.font: botFont]).width
            draw(w, at: NSPoint(x: rect.maxX - 5 - width, y: botY), font: botFont, color: text)
        }
    }

    static func fmt(_ m: Int) -> String { String(format: "%d:%02d", m / 60, m % 60) }

    @discardableResult
    private func draw(_ str: String, at p: NSPoint, font: NSFont, color: NSColor) -> CGFloat {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        (str as NSString).draw(at: p, withAttributes: attrs)
        return (str as NSString).size(withAttributes: attrs).width
    }

    @discardableResult
    private func symbol(_ name: String, centeredAt p: NSPoint, size: CGFloat, color: NSColor) -> CGFloat {
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: .bold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        guard let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else { return 0 }
        img.draw(in: NSRect(x: p.x, y: p.y - img.size.height / 2, width: img.size.width, height: img.size.height))
        return img.size.width
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: BarView.itemWidth)
    private let view = BarView()
    private var timer: Timer?
    private var monitor = BatteryMonitor(detectedLimit: AppDelegate.detectedLimit)

    /// Limit chosen in the menu: 0 = Auto (learned from where charging stops), otherwise 80...100.
    static var limitSetting: Int {
        get { UserDefaults.standard.integer(forKey: "chargeLimit") }
        set { UserDefaults.standard.set(newValue, forKey: "chargeLimit") }
    }
    /// Last level at which the Mac was seen holding (plugged in, not charging, not full). 0 = none yet.
    static var detectedLimit: Int {
        get { UserDefaults.standard.integer(forKey: "detectedLimit") }
        set { UserDefaults.standard.set(newValue, forKey: "detectedLimit") }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let button = item.button else { return }
        view.frame = button.bounds
        view.autoresizingMask = [.width, .height]
        button.addSubview(view)

        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu

        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in self?.refresh() }
        timer?.tolerance = 3

        // Instant updates when plugging/unplugging or toggling Low Power Mode
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        if let src = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            Unmanaged<AppDelegate>.fromOpaque(ctx).takeUnretainedValue().refresh()
        }, ctx)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
        }
        NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            self?.refresh()
        }
    }

    @discardableResult
    private func refresh() -> BatteryState? {
        guard let reading = Battery.read() else {
            monitor = BatteryMonitor(detectedLimit: Self.detectedLimit)
            view.update(nil)
            item.button?.setAccessibilityLabel("Battery unavailable")
            return nil
        }
        let oldLimit = monitor.detectedLimit
        let s = monitor.update(reading, setting: Self.limitSetting, now: ProcessInfo.processInfo.systemUptime)
        if oldLimit != monitor.detectedLimit { Self.detectedLimit = monitor.detectedLimit }
        view.update(s)
        item.button?.setAccessibilityLabel(accessibilityText(s))
        return s
    }

    private func accessibilityText(_ s: BatteryState) -> String {
        var parts = ["Battery \(s.percent)%"]
        if s.charging { parts.append("charging at \(Int(s.watts.rounded())) watts") }
        if s.plugged && !s.charging { parts.append(s.atLimit ? "Full" : "On hold") }
        if let m = s.minutes { parts.append("\(BarView.fmt(m)) \(s.charging ? "to " + s.target : "remaining")") }
        if s.lowPower { parts.append("Low Power Mode on") }
        return parts.joined(separator: ", ")
    }

    // Build the menu fresh each time it opens
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func info(_ title: String) {
            menu.addItem(withTitle: title, action: nil, keyEquivalent: "").isEnabled = false
        }
        if let s = refresh() {
            info("Battery: \(s.percent)%")
            if s.charging {
                info("Charging: \(String(format: "%.1f", s.watts)) W")
                info("Time to \(s.target): \(s.minutes.map(BarView.fmt) ?? "Calculating…")")
            } else if s.plugged {
                info(s.full ? "Fully charged" : s.atLimit ? "Charged to \(s.limit)% limit" : "Plugged in, not charging")
            } else {
                info("Using: \(String(format: "%.1f", s.watts)) W")
                info("Time left: \(s.minutes.map(BarView.fmt) ?? "Calculating…")")
            }
            if s.plugged, let a = Battery.adapterWatts() { info("Charger: \(a) W") }
            info("Low Power Mode: \(s.lowPower ? "On" : "Off")")
            if let h = s.healthPercent { info("Health: \(h)%" + (s.cycles.map { " · \($0) cycles" } ?? "")) }
            else if let cycles = s.cycles { info("Cycles: \(cycles)") }
            if let t = s.temperatureC { info("Temperature: \(String(format: "%.1f", t)) °C") }
        } else {
            info("Battery unavailable")
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Battery Settings…", action: #selector(openSettings), keyEquivalent: "").target = self
        let limitItem = NSMenuItem(title: "Charge Limit", action: nil, keyEquivalent: "")
        let limitMenu = NSMenu()
        for v in [0, 80, 85, 90, 95, 100] {
            let title: String
            switch v {
            case 0: title = Self.detectedLimit > 0 ? "Auto (detected \(Self.detectedLimit)%)" : "Auto (detects where charging stops)"
            case 100: title = "None (100%)"
            default: title = "\(v)%"
            }
            let i = NSMenuItem(title: title, action: #selector(setLimit(_:)), keyEquivalent: "")
            i.target = self
            i.tag = v
            i.state = Self.limitSetting == v ? .on : .off
            limitMenu.addItem(i)
        }
        limitItem.submenu = limitMenu
        menu.addItem(limitItem)
        let login = NSMenuItem(title: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        let status = SMAppService.mainApp.status
        login.state = status == .enabled ? .on : .off
        if status == .requiresApproval { login.title = "Approve Open at Login…" }
        menu.addItem(login)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit BatteryBar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    @objc private func openSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension")!)
    }

    @objc private func setLimit(_ sender: NSMenuItem) {
        Self.limitSetting = sender.tag
        refresh()
    }

    @objc private func toggleLogin() {
        do {
            let service = SMAppService.mainApp
            switch service.status {
            case .enabled: try service.unregister()
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
            default:
                try service.register()
                if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            }
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}

// `BatteryBar --render out.png` draws sample states (light and dark) to an image, for checking the design.
func renderPreview(to path: String) throws {
    func st(_ p: Int, plugged: Bool, charging: Bool, full: Bool = false, w: Double, m: Int?, low: Bool) -> BatteryState {
        BatteryState(percent: p, plugged: plugged, charging: charging, full: full,
                     watts: w, minutes: m, lowPower: low, limit: 80)
    }
    var states: [BatteryState?] = [
        st(42, plugged: true, charging: true, w: 36.4, m: 65, low: true),
        st(42, plugged: true, charging: true, w: 36.4, m: 65, low: false),
        st(80, plugged: true, charging: false, w: 0, m: nil, low: true),
        st(100, plugged: true, charging: false, full: true, w: 0, m: nil, low: false),
        st(63, plugged: false, charging: false, w: 7.2, m: 252, low: true),
        st(63, plugged: false, charging: false, w: 7.2, m: nil, low: false),
        st(14, plugged: false, charging: false, w: 6, m: 48, low: true),
    ]
    if !CommandLine.arguments.contains("--samples"), let live = Battery.read() {
        var monitor = BatteryMonitor(detectedLimit: AppDelegate.detectedLimit)
        states.insert(monitor.update(live, setting: AppDelegate.limitSetting, now: 0), at: 0)
    }
    let scale: CGFloat = 4, cellW = BarView.itemWidth, cellH: CGFloat = 22, pad: CGFloat = 8
    let size = NSSize(width: (cellW + pad) * 2 + pad, height: (cellH + pad) * CGFloat(states.count) + pad)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    for (col, name) in [NSAppearance.Name.aqua, .darkAqua].enumerated() {
        let x = pad + CGFloat(col) * (cellW + pad)
        NSColor(white: col == 0 ? 0.93 : 0.17, alpha: 1).setFill()
        NSRect(x: x - pad / 2, y: 0, width: cellW + pad, height: size.height).fill()
        for (row, s) in states.enumerated() {
            let v = BarView(frame: NSRect(x: 0, y: 0, width: cellW, height: cellH))
            v.appearance = NSAppearance(named: name)
            v.update(s)
            let y = size.height - CGFloat(row + 1) * (cellH + pad)
            NSGraphicsContext.current?.saveGraphicsState()
            let t = NSAffineTransform(); t.translateX(by: x, yBy: y); t.concat()
            v.draw(v.bounds)
            NSGraphicsContext.current?.restoreGraphicsState()
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    guard let png = rep.representation(using: .png, properties: [:]) else {
        throw CocoaError(.fileWriteUnknown)
    }
    try png.write(to: URL(fileURLWithPath: path), options: .atomic)
}

if let i = CommandLine.arguments.firstIndex(of: "--render") {
    guard i + 1 < CommandLine.arguments.count, !CommandLine.arguments[i + 1].hasPrefix("--") else {
        fputs("Usage: BatteryBar --render output.png [--samples]\n", stderr)
        exit(2)
    }
    do {
        try renderPreview(to: CommandLine.arguments[i + 1])
        exit(0)
    } catch {
        fputs("Cannot render preview: \(error.localizedDescription)\n", stderr)
        exit(1)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
