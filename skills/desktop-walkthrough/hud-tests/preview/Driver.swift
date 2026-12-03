// What the preview check uses to drive the HUD under test: letting the HUD's own timers run, the
// links of the fixture pages, the clock the check holds, and how the run ends when the process is
// stopped from outside. Compiled with every hud/*.swift but hud/main.swift.
import AppKit

/// Let the HUD's own timers, layout and drawing run for a while.
///
/// Why it exists: the check and the HUD share one thread. The check never calls the HUD's refresh
/// or tick itself; it waits here while the HUD's timers do their work, as they do in a walkthrough.
///
/// @param seconds - How long to run the run loop, on the real clock.
func spin(_ seconds: TimeInterval) {
    RunLoop.current.run(until: Date().addingTimeInterval(seconds))
}

/// Wait until something is true of the HUD.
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

/// The clock the check holds in place of the previews' own: it moves only when the check moves it.
///
/// Why it exists: a rest of 0.3 s timed on the real clock can be missed or mistaken on a busy
/// machine. The check steps this clock by an exact amount and lets the HUD's own timer take the step.
final class CheckClock {
    /// Seconds. It starts away from zero so that a clock that restarts at zero would show.
    var now: TimeInterval = 100
}

/// A link of the fixture pages (fixtures/code-preview), as the check finds it on the page and as
/// the HUD reads it.
struct FixtureLink {
    /// The end of its `href`: enough to find it on the page.
    let href: String
    let path: String
    let lines: ClosedRange<Int>?

    /// True when a link the HUD read is this one.
    func isThe(_ link: CodeLink?) -> Bool { link?.path == path && link?.lines == lines }
}

/// The links of the two fixture pages. Board.tsx has 581 rows and Card.tsx 40
/// (scripts/hud-preview-check writes both); the files under `src/status/` have the status of their
/// name, and those named `ok-file-…` an entry that says ok for a file the HUD cannot read.
enum Fixture {
    static let commit = "0123456789abcdef0123456789abcdef01234567"
    // Page 1
    static let board = FixtureLink(href: "src/board/Board.tsx#L289-L307", path: "src/board/Board.tsx", lines: 289...307)
    static let card = FixtureLink(href: "src/board/Card.tsx#L12", path: "src/board/Card.tsx", lines: 12...12)
    /// The link to Board.tsx that names no lines. No other link of the page ends in `Board.tsx`.
    static let withoutLines = FixtureLink(href: "src/board/Board.tsx", path: "src/board/Board.tsx", lines: nil)
    /// The link to rows 600 to 620 of Board.tsx, which has 581.
    static let pastTheEnd = FixtureLink(href: "src/board/Board.tsx#L600-L620", path: "src/board/Board.tsx", lines: 600...620)
    /// Six links to three rows each of Board.tsx: 10, 50, 90, 130, 170 and 210.
    static let pins = [10, 50, 90, 130, 170, 210].map {
        FixtureLink(href: "src/board/Board.tsx#L\($0)-L\($0 + 2)", path: "src/board/Board.tsx", lines: $0...($0 + 2))
    }
    static let later = FixtureLink(href: "src/status/later.ts#L1-L5", path: "src/status/later.ts", lines: 1...5)
    static func status(_ name: String) -> FixtureLink {
        FixtureLink(href: "src/status/\(name).ts#L1", path: "src/status/\(name).ts", lines: 1...1)
    }
    // Page 2, which is several screens long
    static let top = FixtureLink(href: "src/board/Board.tsx#L20-L30", path: "src/board/Board.tsx", lines: 20...30)
    static let middle = FixtureLink(href: "src/board/Board.tsx#L300-L330", path: "src/board/Board.tsx", lines: 300...330)
    static let bottom = FixtureLink(href: "src/board/Board.tsx#L560-L581", path: "src/board/Board.tsx", lines: 560...581)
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
    endingMessage = Array(("hud-preview-check: the check's process was ended by a signal (a crash, or \(limit) s passed) and nothing of it is left on screen; "
        + "kept \(folder): read preview.log there, then run the check again\n").utf8CString)
    for number in [SIGALRM, SIGSEGV, SIGBUS, SIGILL, SIGTRAP, SIGABRT] {
        signal(number) { _ in
            // The trailing zero byte is not written
            _ = write(STDOUT_FILENO, endingMessage, endingMessage.count - 1)
            _exit(1)
        }
    }
    alarm(limit)
}
