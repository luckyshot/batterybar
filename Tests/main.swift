import Foundation

// Synthetic IORegistry snapshots keep these checks independent of the host battery.
assert(BatteryState.decode([:]) == nil)
assert(BatteryState.decode(["CurrentCapacity": 12, "MaxCapacity": 0]) == nil)
let legacy = BatteryState.decode(["CurrentCapacity": 2250, "MaxCapacity": 5000,
                                  "Amperage": -1500, "Voltage": 12000, "AvgTimeToEmpty": 65535])!
assert(legacy.percent == 45 && legacy.minutes == 90 && legacy.watts == 18)
let fallback = BatteryState.decode(["CurrentCapacity": 25, "TimeRemaining": 35, "AvgTimeToEmpty": 0])!
assert(fallback.minutes == 35)
let unknown = BatteryState.decode(["CurrentCapacity": 25, "TimeRemaining": 65535,
                                   "AppleRawCurrentCapacity": 1000, "Amperage": -1])!
assert(unknown.minutes == nil)

let charging = BatteryState.decode([
    "CurrentCapacity": 60, "ExternalConnected": true, "IsCharging": true,
    "AvgTimeToFull": 95, "InstantAmperage": 2000, "Voltage": 12000,
    "BatteryData": ["AppleRawMaxCapacity": 5000, "DesignCapacity": 6250, "CycleCount": 17]
])!
assert(charging.healthPercent == 80 && charging.cycles == 17 && charging.minutes == 95)
var monitor = BatteryMonitor(detectedLimit: 0)
let manual = monitor.update(charging, setting: 80, now: 0)
assert(manual.minutes == 30 && manual.target == "80%")
var continued = charging
continued.percent = 81
assert(monitor.update(continued, setting: 80, now: 10).target == "full")
assert(monitor.update(legacy, setting: 0, now: 15).watts == 18)

func held(_ percent: Int, _ now: Double) -> BatteryState {
    monitor.update(BatteryState(percent: percent, plugged: true), setting: 0, now: now)
}
assert(!held(79, 20).atLimit)
assert(!held(80, 31).atLimit)
assert(!held(80, 31).atLimit)
assert(!held(80, 50).atLimit)
assert(held(80, 51).atLimit && monitor.detectedLimit == 80)
assert(monitor.update(charging, setting: 100, now: 55).minutes == 95)
assert(monitor.update(charging, setting: 0, now: 60).minutes == 30)
let full = BatteryState(percent: 100, plugged: true, full: true)
assert(monitor.update(full, setting: 0, now: 70).atLimit && monitor.detectedLimit == 0)

let invalid = BatteryState.decode(["CurrentCapacity": 99, "IsCharging": true, "ExternalConnected": true,
                                   "AvgTimeToFull": 65535, "AppleRawCurrentCapacity": 5100,
                                   "AppleRawMaxCapacity": 5000, "InstantAmperage": 1000])!
assert(invalid.minutes == nil)
assert(!held(70, 80).atLimit)
_ = monitor.update(legacy, setting: 0, now: 90)
assert(!held(70, 102).atLimit)
assert(held(70, 122).atLimit)
assert(monitor.update(continued, setting: 0, now: 130).limit == 100)
assert(monitor.detectedLimit == 0)

// CPU ticks are user, system, idle, nice, and wrap at 32 bits.
assert(LoadMonitor.busyPercent(from: [0, 0, 0, 0], to: [10, 5, 80, 5]) == 20)
assert(LoadMonitor.busyPercent(from: [UInt32.max, 0, 0, 0], to: [9, 0, 90, 0]) == 10)
assert(LoadMonitor.busyPercent(from: [1, 1, 1, 1], to: [1, 1, 1, 1]) == nil)
assert([0, 7, 8, 25, 45, 65, 85, 100].map { LoadMonitor.level($0, previous: 0) } == [0, 0, 1, 2, 3, 4, 5, 5])
assert(LoadMonitor.level(22, previous: 2) == 2 && LoadMonitor.level(20, previous: 2) == 1)
assert(LoadMonitor.level(0, previous: 5) == 0)
print("Battery and load checks passed")

// Keep Awake timer: the real scripts run through AppleScript as the app does, with stand-ins for pmset and ioreg.
assert(Sleep.minutes(from: " 45 ") == 45 && Sleep.minutes(from: "1440") == 1440)
assert(["0", "-5", "1441", "1.5", "", "abc"].allSatisfy { Sleep.minutes(from: $0) == nil })
let dir = FileManager.default.temporaryDirectory.appendingPathComponent("batterybar-\(UUID().uuidString)")
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
func stub(_ name: String, _ body: String) throws -> String {
    let url = dir.appendingPathComponent(name)
    try "#!/bin/sh\n\(body)\n".write(to: url, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    return url.path
}
func run(_ script: String) -> Bool {
    let escaped = script.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    var error: NSDictionary?
    NSAppleScript(source: "do shell script \"\(escaped)\"")?.executeAndReturnError(&error)
    return error == nil
}
func timerCase(_ name: String, lid: String, causesSleep: String) throws -> (file: String, on: (Double?) -> String, off: String, log: () -> [String]) {
    let log = dir.appendingPathComponent("\(name).log").path, file = dir.appendingPathComponent("\(name).timer").path
    let pmset = try stub("\(name)-pmset", "echo \"$*\" >> \(log)")
    let ioreg = try stub("\(name)-ioreg", "echo '  \"AppleClamshellState\" = \(lid)'; echo '  \"AppleClamshellCausesSleep\" = \(causesSleep)'")
    return (file, { Sleep.onScript(until: $0.map { Date().addingTimeInterval($0) }, file: file, pmset: pmset, ioreg: ioreg, poll: 1) },
            Sleep.offScript(file: file, pmset: pmset),
            { ((try? String(contentsOfFile: log, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init) })
}
let on = "-a disablesleep 1", off = "-a disablesleep 0"
let shut = try timerCase("shut", lid: "Yes", causesSleep: "Yes")
let open = try timerCase("open", lid: "No", causesSleep: "No")
let display = try timerCase("display", lid: "Yes", causesSleep: "No")
let replaced = try timerCase("replaced", lid: "No", causesSleep: "No")
let cancelled = try timerCase("cancelled", lid: "No", causesSleep: "No")
let forever = try timerCase("forever", lid: "No", causesSleep: "No")
let started = Date()
for c in [shut, open, display, replaced, cancelled, forever] { assert(run(c.on(10))) }
assert(run(replaced.on(600)) && run(cancelled.off) && run(forever.on(nil)))
assert(Date().timeIntervalSince(started) < 10, "Starting a timer must not wait for it")
assert(Sleep.deadline(file: shut.file) != nil && Sleep.deadline(file: forever.file) == nil)
Thread.sleep(forTimeInterval: 18)
assert(shut.log() == [on, off, "sleepnow"], "\(shut.log())")
assert(open.log() == [on, off] && display.log() == [on, off])
assert(replaced.log() == [on, on] && Sleep.deadline(file: replaced.file)!.timeIntervalSinceNow > 500)
assert(cancelled.log() == [on, off] && forever.log() == [on, on])
assert(Sleep.deadline(file: shut.file) == nil)
assert(run(replaced.off))
Thread.sleep(forTimeInterval: 2)   // let the last timer notice before its folder goes
try FileManager.default.removeItem(at: dir)
print("Keep Awake timer checks passed")
