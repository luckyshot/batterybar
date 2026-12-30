import Foundation
import IOKit

/// Reads CPU and GPU load in-process. Nothing runs between calls.
final class LoadMonitor {
    private(set) var cpu: Int?   // percent of all cores, averaged since the previous sample
    private(set) var gpu: Int?   // percent, as last reported by the driver
    private(set) var cpuLevel = 0
    private(set) var gpuLevel = 0

    private let host = mach_host_self()
    private var gpus: [io_registry_entry_t] = []
    private var last: (ticks: [UInt32], time: TimeInterval)?

    init() {
        var iterator: io_iterator_t = 0
        if IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS {
            while case let service = IOIteratorNext(iterator), service != 0 { gpus.append(service) }
            IOObjectRelease(iterator)
        }
    }

    deinit {
        gpus.forEach { IOObjectRelease($0) }
        mach_port_deallocate(mach_task_self_, host)
    }

    func update(now: TimeInterval) {
        // Menu opens and power events can land right after a timer tick, too soon for a useful average.
        if let last, now - last.time < 1 { return }
        if let ticks = readTicks() {
            if let last { cpu = Self.busyPercent(from: last.ticks, to: ticks) ?? cpu }
            last = (ticks, now)
        }
        gpu = gpus.compactMap(Self.readGPU).max()
        cpuLevel = Self.level(cpu ?? 0, previous: cpuLevel)
        gpuLevel = Self.level(gpu ?? 0, previous: gpuLevel)
    }

    /// Ticks are user, system, idle, nice. The counters are 32-bit and wrap.
    static func busyPercent(from old: [UInt32], to new: [UInt32]) -> Int? {
        let delta = zip(new, old).map { Double($0 &- $1) }
        let total = delta.reduce(0, +)
        guard delta.count == 4, total > 0 else { return nil }
        return Int(((total - delta[2]) / total * 100).rounded())
    }

    /// Ring steps 0...5. The first is low enough to show one busy core out of ten.
    /// A step is only dropped once load is clearly below it, so the icon doesn't flicker or redraw needlessly.
    static func level(_ percent: Int, previous: Int) -> Int {
        let steps = [8, 25, 45, 65, 85]
        let up = steps.filter { percent >= $0 }.count
        let down = steps.filter { percent >= $0 - 4 }.count
        return min(max(previous, up), down)
    }

    private func readTicks() -> [UInt32]? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let t = info.cpu_ticks
        return [t.0, t.1, t.2, t.3]
    }

    // Undocumented, so it may be missing on some Macs.
    private static func readGPU(_ service: io_registry_entry_t) -> Int? {
        let stats = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? [String: Any]
        return (stats?["Device Utilization %"] as? NSNumber).map { min(100, max(0, $0.intValue)) }
    }
}
