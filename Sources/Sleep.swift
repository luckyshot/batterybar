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

    /// Holds the end time of the running timer. Only root can write here, and macOS clears it on restart.
    static let timerFile = "/var/run/com.xaviesteve.batterybar.awake"

    /// When the running timer restores normal sleep. nil means there is no timer.
    static func deadline(file: String = timerFile) -> Date? {
        guard let text = try? String(contentsOfFile: file, encoding: .utf8),
              let seconds = TimeInterval(text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }

    /// Minutes typed by the user, from one minute to a day.
    static func minutes(from text: String) -> Int? {
        Int(text.trimmingCharacters(in: .whitespaces)).flatMap { (1...1440).contains($0) ? $0 : nil }
    }

    static func offScript(file: String = timerFile, pmset: String = "/usr/bin/pmset") -> String {
        "/bin/rm -f \(file); \(pmset) -a disablesleep 0"
    }

    /// Runs as root. The timer is started under the same approval, because nobody can type a password with the lid closed.
    /// It outlives BatteryBar, and stops by itself once the file is removed or names another end time.
    static func onScript(until end: Date?, file: String = timerFile, pmset: String = "/usr/bin/pmset",
                         ioreg: String = "/usr/sbin/ioreg", poll: Int = 5) -> String {
        let on = "\(pmset) -a disablesleep 1"
        guard let end else { return "/bin/rm -f \(file); \(on)" }
        let t = Int(end.timeIntervalSince1970)
        // Closing the lid already happened, so ask for sleep if it is shut and no external display keeps the Mac in use.
        let timer = """
        while [ "$(/bin/cat \(file) 2>/dev/null)" = \(t) ]; do \
        if [ "$(/bin/date +%s)" -ge \(t) ]; then \
        /bin/rm -f \(file); \(pmset) -a disablesleep 0; /bin/sleep 2; \
        if [ "$(\(ioreg) -rd1 -c IOPMrootDomain | /usr/bin/grep -cE "AppleClamshell(State|CausesSleep).* = Yes")" = 2 ]; \
        then \(pmset) sleepnow; fi; exit; fi; /bin/sleep \(poll); done
        """
        return "\(on) || exit 1; umask 022; echo \(t) > \(file) || { \(pmset) -a disablesleep 0; exit 1; }; "
            + "/usr/bin/nohup /bin/sh -c '\(timer)' </dev/null >/dev/null 2>&1 &"
    }
}
