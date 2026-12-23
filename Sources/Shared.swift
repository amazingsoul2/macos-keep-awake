import Foundation
import Darwin

let serviceDirectory = URL(fileURLWithPath: "/Library/Application Support/Mac Keep Awake", isDirectory: true)
let settingsURL = serviceDirectory.appendingPathComponent("settings.json")
let statusURL = serviceDirectory.appendingPathComponent("status.json")

struct Settings: Codable {
    var enabled: Bool
    var session: UUID
    var timerMinutes: Int
    var deadline: Double?
    var thermalLimit: Int

    mutating func start() {
        enabled = true
        session = UUID()
        deadline = timerMinutes > 0 ? Date().timeIntervalSince1970 + Double(timerMinutes) * 60 : nil
    }

    mutating func stop() {
        enabled = false
        session = UUID()
        deadline = nil
    }

    var valid: Bool {
        (0...10080).contains(timerMinutes) && (2...3).contains(thermalLimit)
            && (!enabled || timerMinutes == 0 || deadline != nil)
    }
}

enum StopReason: String, Codable {
    case timer
    case thermal
    case battery
    case settingsError
}

struct ServiceStatus: Codable, Equatable {
    var session: UUID?
    var active: Bool
    var reason: StopReason?
    var latched: Bool
    var thermal: Int
    var error: String?
}

struct Decision: Equatable {
    var active: Bool
    var reason: StopReason?
    var latched: Bool
}

func evaluate(_ settings: Settings, previous: ServiceStatus?, thermal: Int,
              batteryOK: Bool, now: Double) -> Decision {
    guard settings.enabled else {
        return Decision(active: false, reason: nil, latched: false)
    }
    if let previous, previous.session == settings.session, previous.latched {
        return Decision(active: false, reason: previous.reason, latched: true)
    }
    if let deadline = settings.deadline, deadline <= now {
        return Decision(active: false, reason: .timer, latched: true)
    }
    if thermal >= settings.thermalLimit {
        return Decision(active: false, reason: .thermal, latched: true)
    }
    if !batteryOK {
        return Decision(active: false, reason: .battery, latched: false)
    }
    return Decision(active: true, reason: nil, latched: false)
}

private func fileError() -> NSError {
    NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
}

private func withSettingsFile<T>(writing: Bool, _ operation: (FileHandle) throws -> T) throws -> T {
    let fd = open(settingsURL.path, (writing ? O_RDWR : O_RDONLY) | O_NOFOLLOW)
    guard fd >= 0 else { throw fileError() }
    defer { Darwin.close(fd) }
    guard flock(fd, writing ? LOCK_EX : LOCK_SH) == 0 else { throw fileError() }
    defer { flock(fd, LOCK_UN) }
    return try operation(FileHandle(fileDescriptor: fd, closeOnDealloc: false))
}

func readSettings() throws -> Settings {
    try withSettingsFile(writing: false) { handle in
        let data = try handle.read(upToCount: 4096) ?? Data()
        let settings = try JSONDecoder().decode(Settings.self, from: data)
        guard settings.valid else { throw CocoaError(.fileReadCorruptFile) }
        return settings
    }
}

func writeSettings(_ settings: Settings) throws {
    let data = try JSONEncoder().encode(settings)
    try withSettingsFile(writing: true) { handle in
        try handle.seek(toOffset: 0)
        try handle.write(contentsOf: data)
        try handle.truncate(atOffset: UInt64(data.count))
        try handle.synchronize()
    }
}

func readStatus() -> ServiceStatus? {
    guard let data = try? Data(contentsOf: statusURL) else { return nil }
    return try? JSONDecoder().decode(ServiceStatus.self, from: data)
}

func shouldRequestSleep(_ status: ServiceStatus, previous: ServiceStatus?) -> Bool {
    guard !status.active, status.error == nil,
          let reason = status.reason, [.timer, .thermal, .battery].contains(reason) else { return false }
    return previous?.session != status.session || previous?.reason != reason
        || previous?.active == true || previous?.error != nil
}

// A disabled session should leave another application's power assertion alone.
func shouldSynchronizePower(_ decision: Decision, previous: ServiceStatus?) -> Bool {
    decision.active || previous?.active == true
}
