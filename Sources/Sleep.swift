import Foundation
import IOKit

enum Sleep {
    /// Live system-wide value set by `pmset disablesleep`. Missing means normal sleep; nil means it can't be read.
    static func isDisabled() -> Bool? {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return nil }
        defer { IOObjectRelease(root) }
        guard let value = IORegistryEntryCreateCFProperty(root, "SleepDisabled" as CFString, kCFAllocatorDefault, 0) else {
            return false
        }
        return value.takeRetainedValue() as? Bool
    }
}
