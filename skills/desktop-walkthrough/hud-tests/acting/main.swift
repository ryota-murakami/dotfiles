// The acting check's program, which scripts/hud-acting-check builds and becomes: the real HUD on a
// scratch state folder, made to act through the files a session writes, and read from inside this
// same process. Compiled with every hud/*.swift but hud/main.swift, whose place this file takes.
//
// Usage: hud-acting-check <scratch state folder> [--no-screen] [--keep]
//   The folder is always the first argument: the HUD takes its state folder from it and falls back
//   to the real one when it is missing or begins with "--". HUD_ACTING_CHECK_RUN names this run;
//   the folder must hold a marker file with the same name.
// Lines: S3, S4, the W assertions, the R assertions, then the last line (hud-tests/support/Report.swift).
// Exit: 0 passed; 1 an assertion or a setup step failed; 3 not checked (N0, N1) and nothing failed.
import AppKit

let report = TestReport(script: "hud-acting-check")
let arguments = CommandLine.arguments
let scratchFolder = arguments.count > 1 ? arguments[1] : ""
let flags = Array(arguments.dropFirst(2))

/// S3: the folder is the one the script made for this run, nobody else's HUD lives in it, and its
/// settings keep the scratch HUD off the keyboard. Checked before the HUD exists, so a wrong
/// folder is never touched.
///
/// @returns What is wrong with the folder, or nil when the HUD may be created on it.
func scratchFolderFault() -> (found: String, expected: String)? {
    // The HUD's own rule for its state folder (hud/HUD.swift): argument 1, unless it is missing or a flag
    guard arguments.count > 1, !scratchFolder.hasPrefix("--"), stateDir == scratchFolder else {
        return ("state folder \(stateDir)", "the scratch folder as the first argument; run scripts/hud-acting-check, not this program")
    }
    // A marker written for this run alone, used up here: a folder cannot be used twice
    let marker = "\(scratchFolder)/.hud-acting-check"
    let run = ProcessInfo.processInfo.environment["HUD_ACTING_CHECK_RUN"] ?? ""
    let written = (try? String(contentsOfFile: marker, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !run.isEmpty, written == run else {
        return ("no marker of this run in \(scratchFolder)", "the marker scripts/hud-acting-check writes; run that script, which makes a new folder each time")
    }
    // A HUD that is alive in this folder is somebody's HUD
    if let text = try? String(contentsOfFile: pidPath, encoding: .utf8), let pid = pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines)),
       pid > 0, kill(pid, 0) == 0 {
        return ("a HUD is running on \(scratchFolder) (process \(pid))", "a folder no HUD uses")
    }
    // The settings as the HUD will read them: a missing or broken file would arm the default shortcuts
    guard !settings.isOn("stop.hotkey"), settings.value("hud.toggleKey") == 0 else {
        return ("settings that register a system-wide shortcut (stop.hotkey \(settings.value("stop.hotkey")), hud.toggleKey \(settings.value("hud.toggleKey")))",
                "both 0 in \(scratchFolder)/settings.json")
    }
    try? FileManager.default.removeItem(atPath: marker)
    return nil
}

/// Print the last line, keep or remove the scratch folder, and end the process.
///
/// @param reason - Why assertions were not made (N0, N1), when some were not.
func endRun(notChecked reason: String? = nil) -> Never {
    // A failed or unfinished run keeps its evidence (captures, acting.log, build.log) and says where,
    // before the last line: the last line is always the one with the counts or the reason
    if report.failed == 0, reason == nil, !flags.contains("--keep") {
        try? FileManager.default.removeItem(atPath: scratchFolder)
    } else {
        print("hud-acting-check: kept \(scratchFolder)")
    }
    exit(report.finish(notChecked: reason))
}

// S3, before anything is created or written
if let fault = scratchFolderFault() {
    var s3 = Expectation()
    s3.isTrue(false, found: fault.found, expected: fault.expected)
    report.record("S3", "the HUD under test runs on the scratch folder made for this run, off the keyboard", s3)
    // The folder may be somebody's: it is neither removed nor called kept
    exit(report.finish())
}
report.record("S3", "the HUD under test runs on the scratch folder made for this run, off the keyboard", Expectation())
installEndings(folder: scratchFolder, limit: 180)

// N0: no screen to draw on (no window server session, as over ssh)
_ = NSApplication.shared
guard let screen = NSScreen.main else {
    endRun(notChecked: "N0, this process has no screen to draw on (no window server session, as over ssh): run it in a logged-in macOS session. Nothing was checked")
}

// The fixture: a bar of 1000 by 60 pt low on the main screen, clear of the notch, a fixed status
// line, and a turn that has ended
try? "\(screen.frame.minX + 20),\(screen.frame.minY + 120)".write(toFile: positionPath, atomically: true, encoding: .utf8)
try? "1000".write(toFile: widthPath, atomically: true, encoding: .utf8)
try? "60".write(toFile: heightPath, atomically: true, encoding: .utf8)
try? "The acting check is running".write(toFile: statusPath, atomically: true, encoding: .utf8)
Session.busy(false)

// The real HUD, started as hud/main.swift starts it, and kept for as long as the app runs
let hud = startHUD()

Timer.scheduledTimer(withTimeInterval: 0.05, repeats: false) { _ in
    // S4. Arrange and act: the HUD has started; wait for its bar
    var s4 = Expectation()
    let drawn = reach(within: 10) { hud.panel.isVisible && hud.panel.frame.width == 1000 && hud.box.frame.width > 0 }
    // Assert
    s4.isTrue(drawn, found: "no bar of 1000 pt within 10 s (bar \(hud.panel.frame), visible: \(hud.panel.isVisible)); see \(scratchFolder)/acting.log",
              expected: "the status bar on screen")
    s4.equal([hud.stopHotKey.isEnabled, hud.toggleHotKey.isEnabled, hud.toggleChord.isEnabled], [false, false, false],
             "system-wide shortcuts registered (stop, hide key, hide chord)")
    s4.isTrue(abs(hud.actingClock() - ProcessInfo.processInfo.systemUptime) < 0.05, found: "the HUD's clock reads \(hud.actingClock())",
              expected: "the system's uptime in seconds, \(ProcessInfo.processInfo.systemUptime)")
    report.record("S4", "the scratch HUD draws its bar, holds no system-wide shortcut, and runs on the system's clock", s4)
    guard drawn else { endRun() }

    // From here on the check holds the HUD's clock and its voice: a scratch HUD says nothing to VoiceOver
    let check = ActingCheck(hud: hud, report: report, scratch: scratchFolder, wantsCaptures: !flags.contains("--no-screen"))
    hud.actingClock = { check.clock.now }
    hud.speak = { check.spoken.append($0) }
    // The fade's next step starts from the check's clock
    spin(0.1)
    endRun(notChecked: check.run())
}
NSApplication.shared.run()
