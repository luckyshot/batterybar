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

precondition(Sleep.disabled(in: " SleepDisabled     1\nCurrently in use:") == true)
precondition(Sleep.disabled(in: " SleepDisabled 0") == false)
precondition(Sleep.disabled(in: "Currently in use:\n sleep 1 (sleep prevented by Claude)") == false)
precondition(Sleep.disabled(in: "System-wide power settings:") == nil)
precondition(Sleep.disabled(in: " SleepDisabled ?\nCurrently in use:") == nil)
