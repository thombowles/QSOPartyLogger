import Foundation

/// Repeat CQ in RTTY, out of the view so a test can drive it: send the CQ,
/// wait for its end, and only when the radio itself finished it hold the
/// interval and send again. Any other end — a failure, the radio's own stop,
/// a stop from this side (Esc, a QSY, another window, another transmission),
/// a send refused because the path was not ready, a cancelled wait — ends
/// the loop, so a broken stream is never re-tried unattended. The caller
/// pauses the repeat then (`MainView.pauseRepeat`, as a keystroke does): the
/// mode stays armed and F1 starts it again; the failure's reason stays where
/// the controller put it.
@MainActor
enum RTTYRepeatLoop {

    enum Ending: Equatable {
        /// The mode was turned off between passes.
        case disarmed
        /// The task running the loop was cancelled.
        case cancelled
        /// A CQ ended other than by the radio's own finish.
        case sendDidNotFinish
    }

    /// The one decision: whether a CQ that ended this way schedules the next.
    nonisolated static func repeatsAfter(_ end: RTTYSendEnd) -> Bool {
        end == .finished
    }

    /// Run the loop. `send` resolves and sends the CQ (it may send nothing);
    /// `pause` holds the gap and throws when cancelled.
    static func run(
        radio: RadioController,
        send: @MainActor () -> Void,
        interval: @MainActor () -> TimeInterval,
        armed: @MainActor () -> Bool,
        pause: @MainActor (TimeInterval) async throws -> Void = { seconds in
            try await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
        }
    ) async -> Ending {
        while armed() {
            if Task.isCancelled { return .cancelled }
            send()
            let end = await radio.waitUntilRTTYIdle()
            if Task.isCancelled { return .cancelled }
            guard repeatsAfter(end) else {
                RTTYStore.log.notice("repeat CQ paused: the CQ did not finish on the air")
                return .sendDidNotFinish
            }
            do {
                try await pause(interval())
            } catch {
                return .cancelled
            }
        }
        return .disarmed
    }
}
