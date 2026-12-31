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
    static let loadItemWidth: CGFloat = 76   // room for the rings beside the bolt and leaf
    /// Ring steps 0...5. A nil GPU hides its ring.
    struct Load: Equatable {
        let cpu: Int
        let gpu: Int?
    }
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
    private var load: Load?
    private var awake = false

    func update(_ state: BatteryState?, load newLoad: Load?, awake newAwake: Bool) {
        let next = state.map { s in
            Icon(percent: s.percent, limit: s.limit, full: s.atLimit || s.percent == 100,
                 lowPower: s.lowPower, watts: s.charging ? Int(s.watts.rounded()) : nil,
                 time: s.plugged && !s.charging ? (s.atLimit ? "Full" : "On hold") : s.minutes.map(Self.fmt) ?? "–:––")
        }
        guard next != icon || newLoad != load || newAwake != awake else { return }
        icon = next
        load = newLoad
        awake = newAwake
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

        let fillColor: NSColor
        if (icon?.percent ?? 100) <= 20 {
            fillColor = NSColor.systemRed.withAlphaComponent(dark ? 0.6 : 0.5)
        } else {
            fillColor = NSColor(white: dark ? 1 : 0, alpha: dark ? 0.24 : 0.12)
        }
        let px = 1 / max(window?.backingScaleFactor ?? 2, 1)
        // Fill (battery level)
        if let s = icon {
            NSGraphicsContext.saveGraphicsState()
            outline.addClip()
            fillColor.setFill()
            // Reaching the charge limit counts as full while plugged in: body and tip draw completely filled
            let level = min(1, CGFloat(s.percent) / CGFloat(s.limit))
            let fillWidth = s.full ? rect.width + capW : rect.width * level
            NSRect(x: rect.minX, y: rect.minY, width: fillWidth, height: rect.height).fill()
            NSGraphicsContext.restoreGraphicsState()
        }

        // The outline matches the fill, or is a thicker cyan while sleep is disabled. The clip hides its outer half.
        NSGraphicsContext.saveGraphicsState()
        outline.addClip()
        outline.lineWidth = awake ? 3 : 2 * px
        (awake ? NSColor.systemCyan : fillColor).setStroke()
        outline.stroke()
        NSGraphicsContext.restoreGraphicsState()

        guard let s = icon else {
            drawRings(right: rect.maxX - 4.5, midY: rect.midY, color: text)
            draw("–", at: NSPoint(x: rect.minX + 6, y: rect.midY - 6), font: .systemFont(ofSize: 10.5, weight: .semibold), color: text)
            return
        }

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
        let ringsLeft = drawRings(right: rect.maxX - 4.5, midY: iconMid, color: text)
        if s.lowPower && x + 9 <= ringsLeft {   // no room only at 100% while still charging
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

    /// CPU then GPU, filling clockwise from the top. Returns the left edge.
    @discardableResult
    private func drawRings(right: CGFloat, midY: CGFloat, color: NSColor) -> CGFloat {
        guard let load else { return right }
        let size: CGFloat = 7, line: CGFloat = 1.75, gap: CGFloat = 1.5
        var x = right
        for level in [load.gpu, load.cpu].compactMap({ $0 }) {
            let center = NSPoint(x: x - size / 2, y: midY)
            func arc(_ fraction: CGFloat, alpha: CGFloat) {
                let path = NSBezierPath()
                path.appendArc(withCenter: center, radius: (size - line) / 2,
                               startAngle: 90, endAngle: 90 - 360 * fraction, clockwise: true)
                path.lineWidth = line
                color.withAlphaComponent(alpha).setStroke()
                path.stroke()
            }
            arc(1, alpha: 0.2)
            if level > 0 { arc(CGFloat(level) / 5, alpha: 0.85) }
            x -= size + gap
        }
        return x + gap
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
    private var loadMonitor: LoadMonitor?   // nil while hidden, so nothing is read

    static var showLoad: Bool {
        get { UserDefaults.standard.object(forKey: "showLoad") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "showLoad") }
    }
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

        applyLoadSetting()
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

    private func applyLoadSetting() {
        loadMonitor = Self.showLoad ? LoadMonitor() : nil
        item.length = Self.showLoad ? BarView.loadItemWidth : BarView.itemWidth
        refresh()
    }

    @discardableResult
    private func refresh() -> BatteryState? {
        loadMonitor?.update(now: ProcessInfo.processInfo.systemUptime)
        let load = loadMonitor.map { BarView.Load(cpu: $0.cpuLevel, gpu: $0.gpu == nil ? nil : $0.gpuLevel) }
        let awake = Sleep.isDisabled() == true
        let extras = loadText + (awake ? ["Keep Awake on"] : [])
        guard let reading = Battery.read() else {
            monitor = BatteryMonitor(detectedLimit: Self.detectedLimit)
            view.update(nil, load: load, awake: awake)
            item.button?.setAccessibilityLabel((["Battery unavailable"] + extras).joined(separator: ", "))
            return nil
        }
        let oldLimit = monitor.detectedLimit
        let s = monitor.update(reading, setting: Self.limitSetting, now: ProcessInfo.processInfo.systemUptime)
        if oldLimit != monitor.detectedLimit { Self.detectedLimit = monitor.detectedLimit }
        view.update(s, load: load, awake: awake)
        item.button?.setAccessibilityLabel((accessibilityText(s) + extras).joined(separator: ", "))
        return s
    }

    private func accessibilityText(_ s: BatteryState) -> [String] {
        var parts = ["Battery \(s.percent)%"]
        if s.charging { parts.append("charging at \(Int(s.watts.rounded())) watts") }
        if s.plugged && !s.charging { parts.append(s.atLimit ? "Full" : "On hold") }
        if let m = s.minutes { parts.append("\(BarView.fmt(m)) \(s.charging ? "to " + s.target : "remaining")") }
        if s.lowPower { parts.append("Low Power Mode on") }
        return parts
    }

    private var loadText: [String] {
        [loadMonitor?.cpu.map { "CPU \($0)%" }, loadMonitor?.gpu.map { "GPU \($0)%" }].compactMap { $0 }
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
        if !loadText.isEmpty { info(loadText.joined(separator: " · ")) }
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
        let load = NSMenuItem(title: "Show CPU and GPU Load", action: #selector(toggleLoad), keyEquivalent: "")
        load.target = self
        load.state = Self.showLoad ? .on : .off
        menu.addItem(load)
        menu.addItem(awakeItem())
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

    @objc private func toggleLoad() {
        Self.showLoad.toggle()
        applyLoadSetting()
    }

    /// Submenu tags: minutes, or one of these.
    private enum Awake { static let off = 0, forever = -1, custom = -2 }

    static var customMinutes: Int {
        get { UserDefaults.standard.object(forKey: "awakeMinutes") as? Int ?? 45 }
        set { UserDefaults.standard.set(newValue, forKey: "awakeMinutes") }
    }

    private func awakeItem() -> NSMenuItem {
        let item = NSMenuItem(title: "Keep Awake with Lid Closed", action: nil, keyEquivalent: "")
        guard let disabled = Sleep.isDisabled() else {
            item.title += " (Unavailable)"
            item.isEnabled = false
            return item
        }
        item.state = disabled ? .on : .off
        let submenu = NSMenu()
        let end = disabled ? Sleep.deadline() : nil
        if let end {
            let left = max(1, Int((end.timeIntervalSinceNow / 60).rounded(.up)))
            item.title += " (\(BarView.fmt(left)) left)"
            let time = DateFormatter.localizedString(from: end, dateStyle: .none, timeStyle: .short)
            submenu.addItem(withTitle: "On until \(time)", action: nil, keyEquivalent: "").isEnabled = false
            submenu.addItem(.separator())
        }
        func add(_ title: String, _ tag: Int, on: Bool = false) {
            let i = submenu.addItem(withTitle: title, action: #selector(setAwake(_:)), keyEquivalent: "")
            i.target = self
            i.tag = tag
            i.state = on ? .on : .off
        }
        add("Off", Awake.off, on: !disabled)
        submenu.addItem(.separator())
        for m in [15, 30, 60, 120, 240, 480] {
            add(m < 60 ? "\(m) Minutes" : m == 60 ? "1 Hour" : "\(m / 60) Hours", m)
        }
        add("Custom…", Awake.custom)
        submenu.addItem(.separator())
        add("Until Turned Off", Awake.forever, on: disabled && end == nil)
        item.submenu = submenu
        return item
    }

    @objc private func setAwake(_ sender: NSMenuItem) {
        let enable = sender.tag != Awake.off
        if !enable && Sleep.isDisabled() == false { return }
        NSApp.activate(ignoringOtherApps: true) // Menu bar apps otherwise open alerts behind other windows
        var minutes = sender.tag > 0 ? sender.tag : nil
        if enable {
            let warning = NSAlert()
            warning.messageText = "Keep this Mac awake with the lid closed?"
            warning.informativeText = (sender.tag == Awake.forever
                ? "This disables sleep system-wide until you turn it off, even on battery and after BatteryBar quits."
                : "This disables sleep system-wide, even on battery and after BatteryBar quits. Normal sleep returns when the time is up. If you restart the Mac before then, turn it off in the menu.")
                + " It can drain the battery and cause heat buildup. Keep your Mac on a ventilated surface and turn this off before putting it in a bag."
            warning.addButton(withTitle: "Keep Awake")
            warning.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
            var field: NSTextField?
            if sender.tag == Awake.custom {
                let input = NSTextField(string: "\(Self.customMinutes)")
                input.frame.size = NSSize(width: 60, height: 24)
                input.setAccessibilityLabel("Minutes")
                let row = NSStackView(views: [input, NSTextField(labelWithString: "minutes (1 to 1440)")])
                input.widthAnchor.constraint(equalToConstant: 60).isActive = true
                row.frame.size = NSSize(width: 220, height: 24)
                warning.accessoryView = row
                warning.window.initialFirstResponder = input
                field = input
            }
            while true {
                guard warning.runModal() == .alertFirstButtonReturn else { return }
                guard let field else { break }
                if let value = Sleep.minutes(from: field.stringValue) {
                    minutes = value
                    Self.customMinutes = value
                    break
                }
                NSSound.beep()
            }
        }
        let end = minutes.map { Date().addingTimeInterval(Double($0) * 60) }
        let script = (enable ? Sleep.onScript(until: end) : Sleep.offScript())
            .replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        var error: NSDictionary?
        NSAppleScript(source: "do shell script \"\(script)\" with administrator privileges")?.executeAndReturnError(&error)
        refresh()
        if error?[NSAppleScript.errorNumber] as? Int == -128 { return }
        guard error != nil || Sleep.isDisabled() != enable else { return }
        let alert = NSAlert()
        alert.messageText = "Couldn’t confirm the sleep setting"
        alert.informativeText = error?[NSAppleScript.errorMessage] as? String
            ?? "Check the menu again. To restore normal sleep, run sudo pmset -a disablesleep 0 in Terminal."
        alert.runModal()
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
        st(63, plugged: false, charging: false, w: 7.2, m: 252, low: false),
    ]
    if !CommandLine.arguments.contains("--samples"), let live = Battery.read() {
        var monitor = BatteryMonitor(detectedLimit: AppDelegate.detectedLimit)
        states.insert(monitor.update(live, setting: AppDelegate.limitSetting, now: 0), at: 0)
    }
    let loads = [(5, 3), (1, 0), (0, 0), (2, 1), (3, 5), (1, 4), (4, 2)].map { BarView.Load(cpu: $0.0, gpu: $0.1) }
    let scale: CGFloat = 4, cellW = BarView.loadItemWidth, cellH: CGFloat = 22, pad: CGFloat = 8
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
            v.update(s, load: loads[row % loads.count], awake: row == states.count - 1)   // last row: Keep Awake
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
