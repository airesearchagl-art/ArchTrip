import Foundation

#if DEBUG
/// Simulator-check hook for stopping a free time search midway: Apple Maps usually answers
/// before anyone could change a condition or leave the tab. Debug builds only, and only when
/// the app is launched with the environment variable below. The answers are Apple Maps' own,
/// only later. No UI is added, nothing is compiled into Release.
///
/// - `ARCHTRIP_DEBUG_FREE_TIME_FAULT` = `slowRoutes`: every travel time is asked for
///   `delay` late. The way there and the way on take two delays, which stays within the
///   search's deadline of 30 seconds.
enum FreeTimeFaults {
    static let key = "ARCHTRIP_DEBUG_FREE_TIME_FAULT"
    static let delay: Duration = .seconds(10)

    enum Fault: String {
        case slowRoutes
    }

    /// The screen's router: `base`, wrapped when the fault is set.
    static func router(
        wrapping base: any TravelRouting, delay: Duration = delay,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> any TravelRouting {
        guard let raw = environment[key], let fault = Fault(rawValue: raw) else { return base }
        switch fault {
        case .slowRoutes: return SlowRouter(base: base, delay: delay)
        }
    }

    private struct SlowRouter: TravelRouting {
        let base: any TravelRouting
        let delay: Duration

        func route(from: TravelPoint, to: TravelPoint, mode: TravelMode, anchor: TravelAnchor) async throws -> TravelResult {
            try await Task.sleep(for: delay)
            return try await base.route(from: from, to: to, mode: mode, anchor: anchor)
        }
    }
}
#endif
