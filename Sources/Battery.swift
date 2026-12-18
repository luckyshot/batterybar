import Foundation

struct BatteryState {
    var percent: Int
    var plugged = false
    var charging = false
    var full = false
    var watts: Double = 0
    var minutes: Int?
    var amps: Int = 0     // mA, negative when discharging
    var rawMax: Int?      // mAh
    var lowPower = false
    var cycles: Int?
    var healthPercent: Int?
    var temperatureC: Double?
    var limit = 100

    var atLimit: Bool { plugged && !charging && (full || percent >= limit) }
    var target: String { limit < 100 ? "\(limit)%" : "full" }

    static func decode(_ properties: [String: Any]) -> Self? {
        let nested = properties["BatteryData"] as? [String: Any] ?? [:]
        func number(_ key: String) -> NSNumber? {
            properties[key] as? NSNumber ?? nested[key] as? NSNumber
        }
        func int(_ key: String) -> Int? { number(key)?.intValue }
        func time(_ key: String) -> Int? {
            guard let t = int(key), (1..<65535).contains(t) else { return nil }
            return t
        }

        // Some controllers report charge units instead of a percentage.
        let maximum = int("MaxCapacity") ?? 100
        guard let current = int("CurrentCapacity"), current >= 0, maximum > 0 else { return nil }
        let fraction = Double(min(current, maximum)) / Double(maximum)
        var s = Self(percent: Int((fraction * 100).rounded()))
        s.plugged = number("ExternalConnected")?.boolValue ?? false
        s.charging = s.plugged && number("IsCharging")?.boolValue == true
        s.full = number("FullyCharged")?.boolValue ?? false
        s.cycles = int("CycleCount")
        if let t = int("Temperature") { s.temperatureC = Double(t) / 100 }

        s.amps = int("InstantAmperage") ?? int("Amperage") ?? 0
        let volts = int("Voltage") ?? 0
        if volts > 0 && volts < 100_000 && (-100_000...100_000).contains(s.amps) {
            s.watts = abs(Double(s.amps) * Double(volts)) / 1_000_000
        }
        let raw = int("AppleRawCurrentCapacity") ?? (maximum > 100 ? current : nil)
        s.rawMax = int("AppleRawMaxCapacity") ?? (maximum > 100 ? maximum : nil)
        if let capacity = s.rawMax, capacity > 0, let design = int("DesignCapacity"), design > 0 {
            s.healthPercent = Int(exactly: (Double(capacity) / Double(design) * 100).rounded())
        }

        if s.charging {
            s.minutes = time("AvgTimeToFull")
            if s.minutes == nil, let raw, raw >= 0, let capacity = s.rawMax, capacity > raw {
                s.minutes = estimate(mAh: Double(capacity - raw), mA: Double(s.amps))
            }
        } else if !s.plugged {
            s.minutes = time("AvgTimeToEmpty") ?? time("TimeRemaining")
            if s.minutes == nil, let raw {
                s.minutes = estimate(mAh: Double(raw), mA: -Double(s.amps))
            }
        }
        return s
    }

    static func estimate(mAh: Double, mA: Double) -> Int? {
        guard mAh > 0, mA > 50 else { return nil }
        let minutes = (mAh / mA * 60).rounded()
        guard minutes < 65535 else { return nil }
        return max(1, Int(minutes))
    }
}

struct BatteryMonitor {
    private var hold: (percent: Int, since: TimeInterval)?
    private var previous: BatteryState?
    private var smoothedAmps = 0.0
    private(set) var detectedLimit: Int

    init(detectedLimit: Int) {
        self.detectedLimit = (50...99).contains(detectedLimit) ? detectedLimit : 0
    }

    mutating func update(_ reading: BatteryState, setting: Int, now: TimeInterval) -> BatteryState {
        var s = reading
        // Menu opens and power notifications can arrive between timer ticks.
        if s.percent > detectedLimit { detectedLimit = 0 }
        if s.plugged && !s.charging && !s.full && (50...99).contains(s.percent) {
            if let hold, hold.percent == s.percent {
                if now - hold.since >= 20 { detectedLimit = s.percent }
            } else {
                hold = (s.percent, now)
            }
        } else {
            hold = nil
        }

        if let previous, previous.plugged == s.plugged, previous.charging == s.charging {
            s.watts = previous.watts * 0.6 + s.watts * 0.4
            smoothedAmps = smoothedAmps * 0.6 + Double(s.amps) * 0.4
        } else {
            smoothedAmps = Double(s.amps)
        }
        let limit = setting == 0 ? detectedLimit : setting
        // If charging continues past a manual target, show the system estimate to full.
        if (50...99).contains(limit) && !(s.charging && s.percent >= limit) {
            s.limit = limit
            if s.charging {
                s.minutes = s.rawMax.flatMap { capacity in
                    let needed = Double(limit - s.percent) / 100 * Double(capacity)
                    return BatteryState.estimate(mAh: needed, mA: smoothedAmps)
                }
            }
        }
        previous = s
        return s
    }
}
