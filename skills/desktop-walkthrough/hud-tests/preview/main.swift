// The preview check's program, which scripts/hud-preview-check builds and becomes: the real HUD on a
// scratch state folder with two fixture pages, the pointer and the clock of its code previews held
// by the check, and read from inside this same process. Compiled with every hud/*.swift but
// hud/main.swift, whose place this file takes.
//
// Usage: hud-preview-check <scratch state folder> [--captures] [--keep]
//   The folder is always the first argument: the HUD takes its state folder from it and falls back
//   to the real one when it is missing or begins with "--". HUD_PREVIEW_CHECK_RUN names this run;
//   the folder must hold a marker file with the same name.
// Lines: S3, S4, the W assertions, then the last line (hud-tests/support/Report.swift).
// Exit: 0 passed; 1 an assertion or a setup step failed; 3 not checked (N0) and nothing failed.
import AppKit

let report = TestReport(script: "hud-preview-check")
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
        return ("state folder \(stateDir)", "the scratch folder as the first argument; run scripts/hud-preview-check, not this program")
    }
    // A marker written for this run alone, used up here: a folder cannot be used twice
    let marker = "\(scratchFolder)/.hud-preview-check"
    let run = ProcessInfo.processInfo.environment["HUD_PREVIEW_CHECK_RUN"] ?? ""
    let written = (try? String(contentsOfFile: marker, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !run.isEmpty, written == run else {
        return ("no marker of this run in \(scratchFolder)", "the marker scripts/hud-preview-check writes; run that script, which makes a new folder each time")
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
/// @param reason - Why assertions were not made (N0), when some were not.
func endRun(notChecked reason: String? = nil) -> Never {
    // A failed or unfinished run keeps its evidence (preview.log, build.log, pictures) and says
    // where, before the last line: the last line is always the one with the counts or the reason
    if report.failed == 0, reason == nil, !flags.contains("--keep"), !flags.contains("--captures") {
        try? FileManager.default.removeItem(atPath: scratchFolder)
    } else {
        print("hud-preview-check: kept \(scratchFolder)")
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
installEndings(folder: scratchFolder, limit: 300)

// N0: no screen to draw on (no window server session, as over ssh)
_ = NSApplication.shared
guard let screen = NSScreen.main else {
    endRun(notChecked: "N0, this process has no screen to draw on (no window server session, as over ssh): run it in a logged-in macOS session. Nothing was checked")
}

// The fixture: a bar of 1000 by 60 pt low on the main screen, clear of the notch, a fixed status
// line, and a turn that has ended. The explainer takes its default frame and shows page 1
try? "\(screen.frame.minX + 20),\(screen.frame.minY + 120)".write(toFile: positionPath, atomically: true, encoding: .utf8)
try? "1000".write(toFile: widthPath, atomically: true, encoding: .utf8)
try? "60".write(toFile: heightPath, atomically: true, encoding: .utf8)
try? "The preview check is running".write(toFile: statusPath, atomically: true, encoding: .utf8)
try? FileManager.default.createDirectory(atPath: bridgeDir, withIntermediateDirectories: true)
try? "{\"busy\": false}\n".write(toFile: statePath, atomically: true, encoding: .utf8)

// The user's own pointer plays no part: its moves never reach the scratch HUD's pages, so the page
// hears only where the check says the pointer is. (Clicks are left alone: buttons stay real)
NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .mouseEntered, .mouseExited]) { _ in nil }

// The real HUD, started as hud/main.swift starts it, and kept for as long as the app runs
let hud = startHUD()

Timer.scheduledTimer(withTimeInterval: 0.05, repeats: false) { _ in
    let check = PreviewCheck(hud: hud, report: report, scratch: scratchFolder, wantsCaptures: flags.contains("--captures"))
    // S4. Arrange and act: the HUD has started; wait for its bar and for page 1
    var s4 = Expectation()
    let drawn = reach(within: 10) { hud.panel.isVisible && hud.panel.frame.width == 1000 && hud.box.frame.width > 0 }
    let paged = reach(within: 10) { hud.explainer.shown == 1 && hud.explainer.panel.isVisible }
    // Assert: as the HUD ships, the previews read the real pointer and the system's clock, and hear every click
    s4.isTrue(drawn, found: "no bar of 1000 pt within 10 s (bar \(hud.panel.frame), visible: \(hud.panel.isVisible)); see \(scratchFolder)/preview.log",
              expected: "the status bar on screen")
    s4.isTrue(paged, found: "the explainer shows page \(hud.explainer.shown) (on screen: \(hud.explainer.panel.isVisible)) after 10 s",
              expected: "page 1 of the fixture in the explainer's panel")
    s4.equal([hud.stopHotKey.isEnabled, hud.toggleHotKey.isEnabled, hud.toggleChord.isEnabled, hud.copyHotKey.isEnabled], [false, false, false, false],
             "system-wide shortcuts registered (stop, hide key, hide chord, copy)")
    // The clock is read between two readings of the uptime, so a process that is held up between them fails nothing
    let uptimeBefore = ProcessInfo.processInfo.systemUptime
    let previewsClock = hud.codePreviews.clock()
    let uptimeAfter = ProcessInfo.processInfo.systemUptime
    s4.isTrue(uptimeBefore <= previewsClock && previewsClock <= uptimeAfter, found: "the previews' clock reads \(previewsClock)",
              expected: "the system's uptime in seconds, between \(uptimeBefore) and \(uptimeAfter)")
    s4.equal(hud.codePreviews.pointer(), NSEvent.mouseLocation, "where the previews read the pointer")
    s4.equal(hud.codePreviews.hearsClicks, true, "the previews hear a mouse-down in any app")
    guard drawn, paged else {
        report.record("S4", "the scratch HUD shows its bar and page 1, holds no system-wide shortcut, and its previews run on the real pointer and clock", s4)
        endRun()
    }
    // From here on the check holds the previews' pointer and clock, opens no link and says nothing to VoiceOver
    check.hold()
    // Act: the page has drawn its links once it answers where the first one is
    let answered = check.rest(on: Fixture.board, within: 15)
    s4.isTrue(answered, found: "the page reported no code link within 15 s; see \(scratchFolder)/preview.log",
              expected: "the box of the link to Board.tsx#L289-L307 on page 1")
    report.record("S4", "the scratch HUD shows its bar and page 1, holds no system-wide shortcut, and its previews run on the real pointer and clock", s4)
    guard answered else { endRun() }
    check.leave()
    endRun(notChecked: check.run())
}
NSApplication.shared.run()
