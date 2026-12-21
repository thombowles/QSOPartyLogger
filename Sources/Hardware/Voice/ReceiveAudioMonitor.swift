import Foundation
import AVFoundation
import os

// The radio's receive audio, played on this Mac so the operator can hear what
// the RTTY pane is decoding — a radio whose phones jack is taken by the sound
// card's cable is otherwise silent (asked for at the KX2 bench, 2026-12-20).
// It plays on the Mac's own default output and nowhere else: never a device
// the app picks, so it can never be pointed at the radio by a setting. The
// one way it could still reach the radio — the Mac's default output being the
// very device the radio's transmit audio goes out on — is refused by the
// caller before anything is opened (`RTTYStore.monitorSameDeviceReason`):
// receive audio keys nothing (Article 11, "RTTY").

/// Where monitored receive audio goes, behind a protocol so what is worth
/// deciding is decided in `RTTYStore` and tested against a fake.
protocol ReceiveAudioMonitoring: AnyObject, Sendable {
    /// The UID of the device the monitor would play on — the Mac's default
    /// output as it is now — nil when the Mac has none. Reads a property;
    /// opens nothing.
    var outputDeviceUID: String? { get }
    /// Open the output for mono audio at `sampleRate`. `onStopped` is said
    /// once, on any thread, if the output stops by itself afterwards (the
    /// default output changed); never after `stop()`.
    func start(sampleRate: Double, onStopped: @escaping @Sendable () -> Void) throws
    /// Play the next samples. Any thread; nothing while not started.
    func play(_ samples: [Float])
    /// Close the output, if open. Idempotent.
    func stop()
}

/// `AVAudioEngine` on the default output. Thin on purpose, like
/// `EngineAudioOutput`: not unit-tested, because it is the one place the
/// Mac's speakers are opened.
///
/// The radio's sound card and the Mac's output run on different clocks, so
/// samples can arrive a little faster than they are played. What is waiting
/// to be played is counted, and a block that would push the wait past
/// `maxBacklogSeconds` is dropped: a click now and then, never a delay that
/// grows through a contest.
final class EngineReceiveMonitor: ReceiveAudioMonitoring, @unchecked Sendable {
    static let maxBacklogSeconds = 0.4

    enum MonitorError: Error { case format }

    private static let log = Logger(subsystem: "org.b5n.QSOPartyLogger", category: "rtty")

    /// One open output: its frames waiting, counted under the monitor's lock.
    private final class Run {
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        let format: AVAudioFormat
        let maxPending: Int
        var pending = 0
        var observer: (any NSObjectProtocol)?

        init(format: AVAudioFormat) {
            self.format = format
            maxPending = Int(format.sampleRate * EngineReceiveMonitor.maxBacklogSeconds)
        }
    }

    private let lock = NSLock()
    private var run: Run?
    private let changeQueue = DispatchQueue(label: "org.b5n.QSOPartyLogger.receive-monitor.change")

    deinit { stop() }

    var outputDeviceUID: String? { AudioDevices.defaultOutputUID() }

    func start(sampleRate: Double, onStopped: @escaping @Sendable () -> Void) throws {
        stop()
        guard sampleRate > 0, let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else {
            throw MonitorError.format
        }
        let run = Run(format: format)
        run.engine.attach(run.player)
        run.engine.connect(run.player, to: run.engine.mainMixerNode, format: format)
        try run.engine.start()
        run.player.play()
        lock.withLock { self.run = run }
        // The default output changing stops the engine: said upward, where
        // the device is looked at again before anything is reopened.
        run.observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: run.engine, queue: nil) { [weak self, weak run] _ in
            self?.changeQueue.async {
                guard let self, let run, self.close(run) else { return }
                Self.log.notice("receive monitor: the Mac's output changed; stopped")
                onStopped()
            }
        }
    }

    func play(_ samples: [Float]) {
        guard !samples.isEmpty else { return }
        let run: Run? = lock.withLock {
            guard let run = self.run, run.pending + samples.count <= run.maxPending else { return nil }
            run.pending += samples.count
            return run
        }
        guard let run else { return }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: run.format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0] else {
            lock.withLock { run.pending -= samples.count }
            return
        }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        for (i, s) in samples.enumerated() { channel[i] = max(-1, min(1, s)) }
        let count = samples.count
        run.player.scheduleBuffer(buffer, completionCallbackType: .dataConsumed) { [weak self, weak run] _ in
            guard let self, let run else { return }
            self.lock.withLock { run.pending -= count }
        }
    }

    func stop() {
        guard let run = lock.withLock({ self.run }) else { return }
        _ = close(run)
    }

    /// Close `run` if it is the open one; false when it was already let go.
    private func close(_ run: Run) -> Bool {
        let ours: Bool = lock.withLock {
            guard self.run === run else { return false }
            self.run = nil
            return true
        }
        guard ours else { return false }
        if let observer = run.observer { NotificationCenter.default.removeObserver(observer) }
        run.player.stop()
        run.engine.stop()
        return true
    }
}
