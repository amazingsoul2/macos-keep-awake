import Foundation
import IOKit
import OSLog

private let logger = Logger(subsystem: "com.local.macoskeepawake.helper", category: "sleep")

func pmset(_ arguments: [String]) throws -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
    process.arguments = arguments
    let output = Pipe()
    process.standardOutput = output
    process.standardError = output
    try process.run()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    let text = String(decoding: data, as: UTF8.self)
    guard process.terminationStatus == 0 else {
        throw NSError(domain: "pmset", code: Int(process.terminationStatus),
                      userInfo: [NSLocalizedDescriptionKey: text.trimmingCharacters(in: .whitespacesAndNewlines)])
    }
    return text
}

func batteryAllowsAwake() -> Bool {
    guard let text = try? pmset(["-g", "batt"]) else { return false }
    if text.components(separatedBy: .newlines).first?.contains("AC Power") == true {
        return true
    }
    guard let match = text.range(of: #"[0-9]+%;"#, options: .regularExpression),
          let percent = Int(text[match].dropLast(2)) else { return false }
    return percent > 10
}

func sleepDisabled() throws -> Bool {
    let output = try pmset(["-g"])
    for line in output.split(separator: "\n") {
        let columns = line.split(whereSeparator: \.isWhitespace)
        if columns.count == 2 && columns[0] == "SleepDisabled" {
            return columns[1] == "1"
        }
    }
    return false
}

func synchronizePower(_ desired: Bool) throws {
    if try sleepDisabled() != desired {
        _ = try pmset(["-a", "disablesleep", desired ? "1" : "0"])
    }
    guard try sleepDisabled() == desired else {
        throw NSError(domain: "pmset", code: 1, userInfo: [NSLocalizedDescriptionKey: "防休眠状态未同步"])
    }
}

func writeStatus(_ status: ServiceStatus) throws {
    if readStatus() != status {
        try JSONEncoder().encode(status).write(to: statusURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: statusURL.path)
    }
}

func lidClosed() -> Bool {
    let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
    guard root != 0 else { return false }
    defer { IOObjectRelease(root) }
    let value = IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)
    return value?.takeRetainedValue() as? Bool ?? false
}

@main
struct Helper {
    static func main() {
        let thermal = ProcessInfo.processInfo.thermalState.rawValue
        let previous = readStatus()
        let settings = try? readSettings()
        let decision: Decision
        if let settings {
            decision = evaluate(settings, previous: previous, thermal: thermal,
                                batteryOK: batteryAllowsAwake(), now: Date().timeIntervalSince1970)
        } else {
            decision = Decision(active: false, reason: .settingsError, latched: false)
        }

        var status = ServiceStatus(session: settings?.session, active: false, reason: decision.reason,
                                   latched: decision.latched, thermal: thermal, error: nil)
        do {
            if shouldSynchronizePower(decision, previous: previous) {
                try synchronizePower(decision.active)
            }
            status.active = decision.active
        } catch {
            status.active = (try? sleepDisabled()) ?? false
            status.error = error.localizedDescription
        }
        do {
            try writeStatus(status)
        } catch {
            logger.error("Failed to save status: \(error.localizedDescription, privacy: .public)")
            return
        }

        if shouldRequestSleep(status, previous: previous), lidClosed(), let reason = status.reason {
            logger.notice("Requesting system sleep with lid closed, reason: \(reason.rawValue, privacy: .public)")
            do {
                _ = try pmset(["sleepnow"])
                logger.notice("System sleep request accepted")
            } catch {
                status.error = error.localizedDescription
                try? writeStatus(status)
                logger.error("System sleep request failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
