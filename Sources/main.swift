import AppKit
import IOKit
import IOKit.ps
import ServiceManagement

// MARK: - Battery reading

struct BatteryState {
    var percent: Int = 0
    var plugged = false
    var charging = false
    var full = false
    var watts: Double = 0          // power into (charging) or out of (discharging) the battery
    var minutes: Int?              // to the charge limit while charging, to empty on battery; nil = calculating
    var amps: Int = 0              // mA, negative when discharging
    var rawCurrent: Int?           // mAh
    var rawMax: Int?               // mAh
    var lowPower = false
    var cycles: Int?
    var healthPercent: Int?
    var adapterWatts: Int?
    var temperatureC: Double?
}

enum Battery {
    static func read() -> BatteryState? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }

        var props: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let d = props?.takeRetainedValue() as? [String: Any] else { return nil }

        // Newer macOS keeps some keys (raw capacities, design capacity) only inside "BatteryData"
        let nested = d["BatteryData"] as? [String: Any] ?? [:]
        func int(_ key: String) -> Int? {
            ((d[key] ?? nested[key]) as? NSNumber).map { Int(truncatingIfNeeded: $0.int64Value) }
        }
        func bool(_ key: String) -> Bool { (d[key] as? NSNumber)?.boolValue ?? false }

        var s = BatteryState()
        s.percent = max(0, min(100, int("CurrentCapacity") ?? 0))
        s.plugged = bool("ExternalConnected")
        s.charging = bool("IsCharging")
        s.full = bool("FullyCharged")
        s.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        s.cycles = int("CycleCount")
        if let t = int("Temperature") { s.temperatureC = Double(t) / 100 }

        let amps = int("InstantAmperage") ?? int("Amperage") ?? 0   // mA, negative when discharging
        let volts = int("Voltage") ?? 0                              // mV
        s.watts = abs(Double(amps) * Double(volts)) / 1_000_000

        let rawCurrent = int("AppleRawCurrentCapacity")   // mAh
        let rawMax = int("AppleRawMaxCapacity")           // mAh
        s.amps = amps
        s.rawCurrent = rawCurrent
        s.rawMax = rawMax
        if let rawMax, let design = int("DesignCapacity"), design > 0 {
            s.healthPercent = Int((Double(rawMax) / Double(design) * 100).rounded())
        }

        let invalid = 65535
        if s.charging {
            if let t = int("AvgTimeToFull"), t > 0, t < invalid {
                s.minutes = t
            } else if let cur = rawCurrent, let mx = rawMax, amps > 0 {
                s.minutes = Int(Double(mx - cur) / Double(amps) * 60)
            }
        } else if !s.plugged {
            if let t = int("AvgTimeToEmpty"), t > 0, t < invalid {
                s.minutes = t
            } else if let t = int("TimeRemaining"), t > 0, t < invalid {
                s.minutes = t
            } else if let cur = rawCurrent, amps < 0 {
                s.minutes = Int(Double(cur) / Double(-amps) * 60)
            }
        }

        if let details = IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String: Any],
           let w = details[kIOPSPowerAdapterWattsKey] as? Int {
            s.adapterWatts = w
        }
        return s
    }
}

// MARK: - Menu bar drawing

final class BarView: NSView {
    var state: BatteryState? { didSet { needsDisplay = true } }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }   // let the status button get clicks

    override func draw(_ dirtyRect: NSRect) {
        effectiveAppearance.performAsCurrentDrawingAppearance { self.drawContents() }
    }

    private func drawContents() {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        // 1pt below, 2pt above: leaves a hairline of breathing room under the top of the menu bar
        let h = min(bounds.height - 2.5, 21)
        let capW: CGFloat = 1.5, capGap: CGFloat = 1
        let rect = NSRect(x: 1, y: 1, width: bounds.width - 2 - capW - capGap, height: h)
        let radius: CGFloat = 5
        let text = NSColor.labelColor

        // Track
        NSColor(white: dark ? 1 : 0, alpha: dark ? 0.10 : 0.06).setFill()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()

        // Battery tip on the right
        NSColor(white: dark ? 1 : 0, alpha: dark ? 0.10 : 0.06).setFill()   // same as the empty track
        let cap = NSBezierPath()
        cap.appendRoundedRect(NSRect(x: rect.maxX + capGap, y: rect.midY - 3.5, width: capW, height: 7),
                              xRadius: capW / 2, yRadius: capW / 2)
        cap.fill()

        guard let s = state else {
            draw("–", at: NSPoint(x: rect.minX + 6, y: rect.midY - 6), font: .systemFont(ofSize: 10.5, weight: .semibold), color: text)
            return
        }

        // Fill (battery level)
        let fillColor: NSColor
        if s.percent <= 20 {
            fillColor = NSColor.systemRed.withAlphaComponent(dark ? 0.6 : 0.5)
        } else {
            fillColor = NSColor(white: dark ? 1 : 0, alpha: dark ? 0.24 : 0.12)
        }
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).addClip()
        fillColor.setFill()
        // Reaching the charge limit counts as full while plugged in: body and tip draw completely filled
        let looksFull = s.percent >= 100 || (s.plugged && !s.charging && s.percent >= AppDelegate.chargeLimit)
        // The bar is scaled to the charge limit: with an 80% limit, 80% fills it completely
        let level = looksFull ? 1 : min(1, CGFloat(s.percent) / CGFloat(AppDelegate.chargeLimit))
        NSRect(x: rect.minX, y: rect.minY, width: rect.width * level, height: rect.height).fill()
        NSGraphicsContext.restoreGraphicsState()
        if looksFull { cap.fill() }   // the tip fills too (same layered colour as the body)

        // Two lines centred as a block on their cap heights (not line boxes, which carry extra padding)
        let topFont = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold)
        let botFont = NSFont.monospacedDigitSystemFont(ofSize: 8, weight: .regular)
        let gap: CGFloat = 2
        let block = topFont.capHeight + gap + botFont.capHeight
        let px = 1 / max(window?.backingScaleFactor ?? 2, 1)
        let botBase = ((rect.midY - block / 2 - 0.5) / px).rounded() * px   // -0.5: optical, digits/% sit a touch above cap height
        let topBase = botBase + botFont.capHeight + gap
        let topY = topBase + topFont.descender     // draw(at:) takes the line's bottom, below the baseline
        let botY = botBase + botFont.descender
        let iconMid = topBase + topFont.capHeight / 2

        // Line 1: percentage + bolt + leaf
        let left = rect.minX + 5
        var x = left + draw("\(s.percent)%", at: NSPoint(x: left, y: topY), font: topFont, color: text) + 1.5
        if s.charging {
            x += symbol("bolt.fill", centeredAt: NSPoint(x: x, y: iconMid), size: 8, color: text) + 1
        }
        if s.lowPower {
            symbol("leaf.fill", centeredAt: NSPoint(x: x, y: iconMid), size: 7.5, color: text.withAlphaComponent(0.8))
        }

        // Line 2: time left-aligned, wattage right-aligned while charging
        let time: String
        if s.charging {
            time = s.minutes.map(Self.fmt) ?? "–:––"
        } else if s.plugged {
            time = (s.full || s.percent >= AppDelegate.chargeLimit) ? "Full" : "On hold"   // at the limit counts as full
        } else {
            time = s.minutes.map(Self.fmt) ?? "–:––"
        }
        draw(time, at: NSPoint(x: left, y: botY), font: botFont, color: text)
        if s.charging {
            let w = "\(Int(s.watts.rounded())) W"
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
    private let item = NSStatusBar.system.statusItem(withLength: 67)
    private let view = BarView()
    private var timer: Timer?
    private var smoothedWatts: Double?
    private var smoothedAmps: Double?

    private var holdReads = 0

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
    /// macOS doesn't expose the limit set by its own settings or tools like AlDente, so it's chosen or learned.
    static var chargeLimit: Int {
        let v = limitSetting != 0 ? limitSetting : detectedLimit
        return (50...100).contains(v) ? v : 100
    }

    /// Learn the limit: holding at the same level for 2+ reads (~20 s) means charging was stopped there.
    private func learnLimit(_ s: BatteryState) {
        if s.plugged && !s.charging && !s.full && (50...99).contains(s.percent) {
            holdReads += 1
            if holdReads >= 2 && Self.detectedLimit != s.percent { Self.detectedLimit = s.percent }
        } else {
            holdReads = 0
            // Charging past the learned level means the limit was raised or removed
            if s.charging && Self.detectedLimit > 0 && s.percent > Self.detectedLimit { Self.detectedLimit = 0 }
        }
    }

    /// Below ~80% Li-ion charges at near-constant current, so a linear estimate is accurate up to the usual limits.
    static func minutesToLimit(_ s: BatteryState, amps: Double) -> Int? {
        guard let mx = s.rawMax, amps > 50 else { return nil }
        let need = Double(chargeLimit - s.percent) / 100 * Double(mx)
        return need <= 0 ? 0 : Int((need / amps * 60).rounded())
    }
    private var state: BatteryState?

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
            let me = Unmanaged<AppDelegate>.fromOpaque(ctx).takeUnretainedValue()
            me.smoothedWatts = nil
            me.smoothedAmps = nil
            me.refresh()
        }, ctx)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
        }
        NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            self?.refresh()
        }
    }

    private func refresh() {
        guard var s = Battery.read() else { view.state = nil; return }
        // Smooth the jumpy instantaneous wattage a little
        smoothedWatts = smoothedWatts.map { $0 * 0.6 + s.watts * 0.4 } ?? s.watts
        s.watts = smoothedWatts ?? s.watts
        smoothedAmps = smoothedAmps.map { $0 * 0.6 + Double(s.amps) * 0.4 } ?? Double(s.amps)
        learnLimit(s)
        if s.charging && Self.chargeLimit < 100 {
            s.minutes = Self.minutesToLimit(s, amps: smoothedAmps ?? Double(s.amps))
        }
        state = s
        view.state = s
        item.button?.setAccessibilityLabel(accessibilityText(s))
    }

    private func accessibilityText(_ s: BatteryState) -> String {
        var parts = ["Battery \(s.percent)%"]
        if s.charging { parts.append("charging at \(Int(s.watts.rounded())) watts") }
        if let m = s.minutes { parts.append("\(BarView.fmt(m)) \(s.charging ? (Self.chargeLimit < 100 ? "to \(Self.chargeLimit)%" : "to full") : "remaining")") }
        if s.lowPower { parts.append("Low Power Mode on") }
        return parts.joined(separator: ", ")
    }

    // Build the menu fresh each time it opens
    func menuNeedsUpdate(_ menu: NSMenu) {
        refresh()
        menu.removeAllItems()
        if let s = state {
            func info(_ t: String) { let i = NSMenuItem(title: t, action: nil, keyEquivalent: ""); i.isEnabled = false; menu.addItem(i) }
            info("Battery: \(s.percent)%")
            if s.charging {
                info("Charging: \(String(format: "%.1f", s.watts)) W")
                let target = Self.chargeLimit < 100 ? "\(Self.chargeLimit)%" : "full"
                info("Time to \(target): \(s.minutes.map(BarView.fmt) ?? "Calculating…")")
            } else if s.plugged {
                info(s.full ? "Fully charged" : s.percent >= Self.chargeLimit ? "Charged to \(Self.chargeLimit)% limit" : "Plugged in, not charging")
            } else {
                info("Using: \(String(format: "%.1f", s.watts)) W")
                info("Time left: \(s.minutes.map(BarView.fmt) ?? "Calculating…")")
            }
            if let a = s.adapterWatts, s.plugged { info("Charger: \(a) W") }
            info("Low Power Mode: \(s.lowPower ? "On" : "Off")")
            if let h = s.healthPercent { info("Health: \(h)%" + (s.cycles.map { " · \($0) cycles" } ?? "")) }
            if let t = s.temperatureC { info("Temperature: \(String(format: "%.1f", t)) °C") }
        } else {
            let i = NSMenuItem(title: "No battery found", action: nil, keyEquivalent: ""); i.isEnabled = false; menu.addItem(i)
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
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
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
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            NSSound.beep()
        }
    }
}

// `BatteryBar --render out.png` draws sample states (light and dark) to an image, for checking the design.
func renderPreview(to path: String) {
    func st(_ p: Int, plugged: Bool, charging: Bool, full: Bool = false, w: Double, m: Int?, low: Bool) -> BatteryState {
        var s = BatteryState(); s.percent = p; s.plugged = plugged; s.charging = charging; s.full = full
        s.watts = w; s.minutes = m; s.lowPower = low; return s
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
    if !CommandLine.arguments.contains("--samples"), let live = Battery.read() { states.insert(live, at: 0) }
    let scale: CGFloat = 4, cellW: CGFloat = 67, cellH: CGFloat = 22, pad: CGFloat = 8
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
            v.state = s
            let y = size.height - CGFloat(row + 1) * (cellH + pad)
            NSGraphicsContext.current?.saveGraphicsState()
            let t = NSAffineTransform(); t.translateX(by: x, yBy: y); t.concat()
            v.draw(v.bounds)
            NSGraphicsContext.current?.restoreGraphicsState()
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
}

if let i = CommandLine.arguments.firstIndex(of: "--render"), i + 1 < CommandLine.arguments.count {
    renderPreview(to: CommandLine.arguments[i + 1])
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
