import Foundation

@main
struct DecisionChecks {
    static func main() {
        var settings = Settings(enabled: true, session: UUID(), timerMinutes: 60,
                                deadline: 1000, thermalLimit: 2)

        func decision(thermal: Int = 0, battery: Bool = true, now: Double = 900,
                      previous: ServiceStatus? = nil) -> Decision {
            evaluate(settings, previous: previous, thermal: thermal, batteryOK: battery, now: now)
        }

        // The user-selected state is independent of any running application.
        precondition(decision().active)

        let expired = decision(now: 1000)
        precondition(!expired.active && expired.reason == .timer && expired.latched)
        let hot = decision(thermal: 2)
        precondition(!hot.active && hot.reason == .thermal && hot.latched)

        let before = ServiceStatus(session: settings.session, active: true, reason: nil,
                                   latched: false, thermal: 0, error: nil)
        let thermalStop = ServiceStatus(session: settings.session, active: false, reason: .thermal,
                                        latched: true, thermal: 2, error: nil)
        precondition(decision(previous: thermalStop).reason == .thermal)
        precondition(shouldRequestSleep(thermalStop, previous: before))
        precondition(shouldSynchronizePower(decision(), previous: nil))
        precondition(!shouldRequestSleep(thermalStop, previous: thermalStop))

        let timerStop = ServiceStatus(session: settings.session, active: false, reason: .timer,
                                      latched: true, thermal: 0, error: nil)
        precondition(shouldRequestSleep(timerStop, previous: before))
        precondition(decision(previous: timerStop).reason == .timer)

        settings.thermalLimit = 3
        precondition(decision(thermal: 2).active)
        precondition(decision(thermal: 3).reason == .thermal)
        precondition(decision(battery: false).reason == .battery)
        precondition(decision(battery: true).active)

        var failedRequest = timerStop
        failedRequest.error = "simulated sleep request error"
        precondition(!shouldRequestSleep(failedRequest, previous: before))
        precondition(shouldRequestSleep(timerStop, previous: failedRequest))

        settings.stop()
        precondition(!decision().active)
        precondition(!shouldSynchronizePower(decision(), previous: nil))
        precondition(shouldSynchronizePower(decision(), previous: before))
        settings.timerMinutes = 0
        settings.start()
        precondition(settings.deadline == nil)
        precondition(decision().active)

        print("Power decision, timer, temperature, battery, and sleep request checks passed.")
    }
}
