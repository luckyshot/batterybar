import Foundation

enum Sleep {
    // pmset normally omits SleepDisabled when normal sleep is enabled.
    static func disabled(in output: String) -> Bool? {
        for line in output.split(whereSeparator: \.isNewline) {
            let fields = line.split(whereSeparator: \.isWhitespace)
            guard fields.first == "SleepDisabled" else { continue }
            guard fields.count == 2 else { return nil }
            switch fields[1] {
            case "1": return true
            case "0": return false
            default: return nil
            }
        }
        return output.contains("Currently in use:") ? false : nil
    }

    static func isDisabled() -> Bool? {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        task.arguments = ["-g"]
        let pipe = Pipe()
        task.standardOutput = pipe
        do { try task.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { return nil }
        return disabled(in: String(decoding: data, as: UTF8.self))
    }
}
