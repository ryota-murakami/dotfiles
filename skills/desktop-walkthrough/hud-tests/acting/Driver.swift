// What the acting check uses to drive the HUD under test: letting the HUD's own timers run, the
// files a session would write, the clock and the voice the check holds, and how the run ends when
// the process is stopped from outside. Compiled with every hud/*.swift but hud/main.swift.
import AppKit

/// Let the HUD's own timers, layout and drawing run for a while.
///
/// Why it exists: the check and the HUD share one thread. The check never calls the HUD's refresh
/// itself; it waits here while the HUD's timers do their work, as they do in a walkthrough.
///
/// @param seconds - How long to run the run loop, on the real clock.
func spin(_ seconds: TimeInterval) {
    RunLoop.current.run(until: Date().addingTimeInterval(seconds))
}

/// Wait until something is true of the HUD: "reached" in the Testing Plan.
///
/// On the real clock the check asserts only that a state is reached, never how long it took: a
/// timer on a busy machine fires late.
///
/// @param limit - Seconds on the real clock after which the state counts as not reached.
/// @param condition - What must become true.
/// @returns False when the condition did not hold within the limit.
@discardableResult
func reach(within limit: TimeInterval = 3, _ condition: () -> Bool) -> Bool {
    let deadline = Date().addingTimeInterval(limit)
    while !condition() {
        if Date() > deadline { return false }
        spin(0.02)
    }
    return true
}

/// The files a session writes, written here in its place (paths from hud/HUD.swift).
enum Session {
    /// `bridge/state.json`: whether a turn runs.
    static func busy(_ value: Bool) {
        try? FileManager.default.createDirectory(atPath: bridgeDir, withIntermediateDirectories: true)
        try? "{\"busy\": \(value)}\n".write(toFile: statePath, atomically: true, encoding: .utf8)
    }

    /// `activity-action`: `dw` has just acted on the screen.
    static func act() {
        FileManager.default.createFile(atPath: actionStampPath, contents: Data())
    }

    /// `bridge/tool-class`: what the newest tool call of the turn is ("skill", "other").
    static func toolClass(_ name: String) {
        try? name.write(toFile: toolClassPath, atomically: true, encoding: .utf8)
    }

    /// `bridge/stop`: the stop switch.
    static func stop(_ on: Bool) {
        try? (on ? "on" : "off").write(toFile: stopSwitchPath, atomically: true, encoding: .utf8)
    }

    /// `place.json`: where `dw stage` wants the bar, applied by the HUD on its next refresh.
    static func placeBar(x: CGFloat, y: CGFloat, width: CGFloat) {
        try? "{\"bar\": [\(x), \(y), \(width)]}\n".write(toFile: placeRequestPath, atomically: true, encoding: .utf8)
    }
}

/// The clock the check holds in place of the HUD's own: it moves only when the check moves it.
///
/// Why it exists: a fade or a rhythm timed on the real clock can be missed or mistaken on a busy
/// machine. The check steps this clock by an exact amount and lets the HUD's own timer take the step.
final class CheckClock {
    /// Seconds. It starts away from zero so that a clock that restarts at zero would show.
    var now: TimeInterval = 100
}

// MARK: endings

/// What the process writes when a signal ends it: prepared ahead, because a signal handler may
/// only call a few functions.
private var endingMessage: [CChar] = []

/// End the run with a line that says where the evidence is, when the process crashes or runs too long.
///
/// Why it exists: the script becomes this program, so no wrapper is left to say what happened. A
/// crash or a hang would otherwise end without a last line and with a scratch HUD nobody explains.
///
/// @param folder - The scratch folder, named in the line.
/// @param limit - Seconds after which the run ends itself, whatever it is doing.
func installEndings(folder: String, limit: UInt32) {
    endingMessage = Array(("hud-acting-check: the check's process was ended by a signal (a crash, or \(limit) s passed) and nothing of it is left on screen; "
        + "kept \(folder): read acting.log there, then run the check again\n").utf8CString)
    for number in [SIGALRM, SIGSEGV, SIGBUS, SIGILL, SIGTRAP, SIGABRT] {
        signal(number) { _ in
            // The trailing zero byte is not written
            _ = write(STDOUT_FILENO, endingMessage, endingMessage.count - 1)
            _exit(1)
        }
    }
    alarm(limit)
}
