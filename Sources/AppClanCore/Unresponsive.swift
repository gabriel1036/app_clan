import Foundation

/// Apps that do not answer. Every question to one of them takes until its time is up, and several in a row hold up
/// whatever waits behind them. Once the user has gone on to another app they are not asked any more until `lift`.
/// An app that is only slow, or that the user still waits for, is asked as always. May be used from any thread.
public final class Unresponsive {
    /// Shorter waits end for other reasons, such as an app that has just quit.
    public static let least: TimeInterval = 0.5
    private var silent: Set<Int32> = [], left: Set<Int32> = []
    private let lock = NSLock()

    public init() {}

    /// Takes note of how a question ended.
    public func note(_ pid: Int32, failed: Bool, after time: TimeInterval) {
        lock.withLock {
            if !failed { silent.remove(pid) } else if time >= Self.least { silent.insert(pid) }
        }
    }

    /// The user has gone on from these apps.
    public func leave(_ pids: Set<Int32>) { lock.withLock { left.formUnion(pids) } }

    /// What was still waiting for the apps left behind is through.
    public func lift() { lock.withLock { left = [] } }

    /// Whether there is no point in asking this app now.
    public func skips(_ pid: Int32) -> Bool { lock.withLock { left.contains(pid) && silent.contains(pid) } }
}
