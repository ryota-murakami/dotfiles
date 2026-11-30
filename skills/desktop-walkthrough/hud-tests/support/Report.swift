// What the two checks of the acting UI share (scripts/hud-unit and scripts/hud-acting-check): the
// lines a check prints and how a test says what it found. The lines are those of scripts/dw-check:
// "  ✓ <id> <name>", "  ✗ <id> <name>: <found>, expected <what>", "  - <id> <name> (not checked)",
// and one last line with the counts and the time taken.
import Foundation

/// What one test compares. The first comparison that does not hold is what the test's line reports.
///
/// Why it exists: a failed line must carry the value found beside the value expected, so that an
/// agent reading the output can act on it without opening the test. Handed to the body of
/// {@link TestReport.test}, or filled over time and handed to {@link TestReport.record}.
struct Expectation {
    /// The first comparison that did not hold; nil while every one has held.
    private(set) var failure: (found: String, expected: String)?

    /// Two values are equal.
    ///
    /// @param found - The value the code under test gave.
    /// @param expected - The hard-coded value it should give.
    /// @param what - What the value is, for the failed line ("dots at 1.2 s").
    mutating func equal<Value: Equatable>(_ found: Value, _ expected: Value, _ what: String = "") {
        guard failure == nil, found != expected else { return }
        failure = (label(what, "\(found)"), "\(expected)")
    }

    /// Two decimals differ by no more than a tolerance.
    ///
    /// @param found - The value the code under test gave.
    /// @param expected - The hard-coded value it should give.
    /// @param tolerance - The most the two may differ.
    /// @param what - What the value is, for the failed line.
    mutating func near(_ found: Double, _ expected: Double, within tolerance: Double, _ what: String = "") {
        guard failure == nil, !(abs(found - expected) <= tolerance) else { return }
        failure = (label(what, "\(found)"), "\(expected) within \(tolerance)")
    }

    /// A condition holds.
    ///
    /// @param condition - What must be true.
    /// @param found - What was there instead, for the failed line.
    /// @param expected - What should have been there.
    mutating func isTrue(_ condition: Bool, found: String, expected: String) {
        guard failure == nil, !condition else { return }
        failure = (found, expected)
    }

    /// "what: value", or the value alone.
    private func label(_ what: String, _ value: String) -> String { what.isEmpty ? value : "\(what): \(value)" }
}

/// Prints one line per test and the last line of a check, and says how the check ends.
///
/// Why it exists: both checks speak as scripts/dw-check does, so one reader (a person, an agent,
/// scripts/check) understands all three. Created once by each check's main.swift.
final class TestReport {
    private let script: String
    private let started: Date
    private(set) var passed = 0
    private(set) var failed = 0
    private(set) var unchecked = 0

    /// @param script - The script's name, which the last line starts with ("hud-unit").
    init(script: String) {
        self.script = script
        // The script hands over when it started, so the last line counts its build too
        if let text = ProcessInfo.processInfo.environment["HUD_CHECK_STARTED"], let seconds = Double(text) {
            started = Date(timeIntervalSince1970: seconds)
        } else {
            started = Date()
        }
    }

    /// Run one test and print its line.
    ///
    /// @param id - The test's id in the Testing Plan ("U3").
    /// @param name - What the user sees when the behaviour holds.
    /// @param body - The test: arrange, act, and compare through the {@link Expectation}.
    func test(_ id: String, _ name: String, _ body: (inout Expectation) -> Void) {
        var expectation = Expectation()
        body(&expectation)
        record(id, name, expectation)
    }

    /// Print the line of a test whose comparisons were made over time.
    ///
    /// @param id - The test's id in the Testing Plan ("W3").
    /// @param name - What the user sees when the behaviour holds.
    /// @param expectation - The comparisons the test made.
    func record(_ id: String, _ name: String, _ expectation: Expectation) {
        if let failure = expectation.failure {
            failed += 1
            line("  ✗ \(id) \(name): \(failure.found), expected \(failure.expected)")
        } else {
            passed += 1
            line("  ✓ \(id) \(name)")
        }
    }

    /// Print the line of a test this run could not make.
    ///
    /// @param id - The test's id in the Testing Plan ("R1").
    /// @param name - What the test would have shown.
    func notChecked(_ id: String, _ name: String) {
        unchecked += 1
        line("  - \(id) \(name) (not checked)")
    }

    /// Print the last line and say how the check ends.
    ///
    /// @param reason - Why tests were not made (a named condition such as N1), when some were not.
    /// @returns The exit status: 1 when a test failed, 3 when none failed and some were not made, 0 otherwise.
    func finish(notChecked reason: String? = nil) -> Int32 {
        let seconds = String(format: "%.1f", Date().timeIntervalSince(started))
        if failed > 0 {
            line("\(script): \(failed) of \(passed + failed) failed in \(seconds) s")
            return 1
        }
        if let reason {
            line("\(script): \(passed) passed in \(seconds) s")
            line("\(script): not checked: \(reason)")
            return 3
        }
        line("\(script): \(passed) passed in \(seconds) s")
        return 0
    }

    /// One line to standard output, at once: a check that is killed has said what it saw.
    private func line(_ text: String) {
        print(text)
        fflush(stdout)
    }
}
