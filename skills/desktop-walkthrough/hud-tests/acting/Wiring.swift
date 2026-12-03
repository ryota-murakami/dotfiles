// The W assertions of the acting check: wiring, layout and timing of the acting UI, read from the HUD's
// own objects along one timeline (phases A to H of the Testing Plan; phase I, preparing, is in
// Preparing.swift). No capture and no permission.
// The check holds the HUD's clock and its voice: every amount of time below is a step of that
// clock, taken by the HUD's own fast timer and drawn by the view's own draw path.
import AppKit

/// One run of the acting check: the HUD under test and what the check has learnt about it so far.
///
/// Why it exists: the assertions share one timeline (a reading taken at rest is compared again
/// while acting), so they are methods of one object that keeps those readings. Created once by
/// hud-tests/acting/main.swift after the HUD has started.
final class ActingCheck {
    let hud: HUD
    let report: TestReport
    /// The scratch state folder: captures are written into it.
    let scratch: String
    /// False with `--no-screen`: the R assertions are left out.
    let wantsCaptures: Bool
    /// The clock the HUD's acting UI reads during the check.
    let clock = CheckClock()
    /// Every line the HUD would have said to VoiceOver, in order.
    var spoken: [String] = []
    // The display settings, read once before the first assertion: each assertion that depends on
    // one of them names the form for the setting on and for the setting off
    let reduceMotion = DisplayOptions.reduceMotion
    let reduceTransparency = DisplayOptions.reduceTransparency
    let increaseContrast = DisplayOptions.increaseContrast
    /// The border has its glow unless "Reduce transparency" or "Increase contrast" asks for the line alone.
    var glowExpected: Bool { !(reduceTransparency || increaseContrast) }
    /// The bar's frame at the start: 1000 pt wide, low on the main screen, clear of the notch.
    let home: NSRect
    /// Frames read while nothing acts, compared again while acting (W4).
    var atRest: (divider: NSRect, status: NSRect, slot: CGFloat)?
    /// W10 and W11 are read in two phases each; their line is printed when the second is done.
    var narrowBar = Expectation()
    var handoffSpoken = Expectation()
    /// True once the window server allowed captures (R0 passed its preflight).
    var capturesAllowed = false

    init(hud: HUD, report: TestReport, scratch: String, wantsCaptures: Bool) {
        self.hud = hud
        self.report = report
        self.scratch = scratch
        self.wantsCaptures = wantsCaptures
        home = hud.panel.frame
    }

    /// Run the whole timeline.
    ///
    /// @returns Why assertions were not made (N1), or nil when everything asked for was checked.
    func run() -> String? {
        phaseAtRest()
        phaseTakingTheMac()
        phaseSettings()
        phaseTyping()
        phaseStopped()
        phaseBarSize()
        let notChecked = phasePixels()
        phaseGivingBack()
        phasePreparing()
        return notChecked
    }

    // MARK: readings

    /// The border windows of the screens that are connected now.
    var borders: [NSPanel] { Array(hud.performingBorders.prefix(NSScreen.screens.count)) }
    /// How many border windows are on screen.
    var bordersOnScreen: Int { hud.performingBorders.filter { $0.isVisible }.count }
    /// The state badge's name for assistive tools ("状態：待機中").
    var badgeName: String { hud.stateBadge.accessibilityLabel() ?? "" }
    /// Width of the trailing slot, in points.
    var slotWidth: CGFloat { hud.trailingSlot.frame.width }
    /// Width of the plate, in points: 145 with the type of this check's first Mac (U10 and V6 hold
    /// that number). The system's type differs a little between macOS versions, so the layout's
    /// other numbers are stated from the plate's width: on that Mac 241, 540 and 734.
    var plate: CGFloat { hud.actingLabel.plateWidth }
    /// The slot while the label fits: the plate, 8 pt, and the stop button's 88 pt.
    var fullSlot: CGFloat { plate + 8 + 88 }
    /// The narrowest bar the label fits on: the bar's fixed 293 pt, the slot, and 200 pt of status line.
    var fitThreshold: CGFloat { 293 + fullSlot + 200 }

    /// Step the check's clock by 0.05 s a number of times and read the border's opacity after each step.
    ///
    /// The HUD's fast timer takes each step: the check only moves the clock and waits for the timer.
    ///
    /// @param steps - How many steps to take: four are a whole fade.
    /// @returns The opacity after each step.
    func stepFade(steps: Int = 4) -> [Double] {
        var readings: [Double] = []
        for _ in 0..<steps {
            let before = hud.borderOpacity
            clock.now += 0.05
            reach(within: 1) { self.hud.borderOpacity != before }
            readings.append(hud.borderOpacity)
        }
        return readings
    }

    /// Let a fade that is not under test run to its end.
    func finishFade() {
        clock.now += 1
        reach(within: 1) { self.hud.borderOpacity == self.hud.borderTarget }
    }

    /// The image a border window stretches over its screen, as pixels.
    func borderImage(_ index: Int) -> PixelGrid? {
        guard index < hud.performingBorders.count, let contents = hud.performingBorders[index].contentView?.layer?.contents else { return nil }
        let object = contents as CFTypeRef
        guard CFGetTypeID(object) == CGImage.typeID else { return nil }
        return PixelGrid(image: object as! CGImage)
    }

    /// True when the live label's last drawing showed these dots and this band.
    func labelDrew(dots: Int, centre: Double?) -> Bool {
        guard let drawn = hud.actingLabel.drawn, drawn.dots == dots else { return false }
        switch (drawn.centre, centre) {
        case (nil, nil): return true
        case let (found?, wanted?): return abs(found - wanted) < 1e-6
        default: return false
        }
    }

    /// The live label's last drawing, in words for a failed line.
    var labelDrawing: String {
        guard let drawn = hud.actingLabel.drawn else { return "no drawing yet" }
        return "\(drawn.dots) dots, band at \(drawn.centre.map { String(format: "%.3f", $0) } ?? "none")"
    }

    /// Move the bar and wait until the HUD has applied the request.
    @discardableResult
    func placeBar(x: CGFloat, y: CGFloat, width: CGFloat) -> Bool {
        Session.placeBar(x: x, y: y, width: width)
        return reach { abs(self.hud.panel.frame.width - width) < 0.5 && abs(self.hud.panel.frame.minX - x) < 0.5 && abs(self.hud.panel.frame.minY - y) < 0.5 }
    }

    // MARK: A, at rest

    private func phaseAtRest() {
        // Arrange: the fixture starts with a turn that has ended
        let waiting = reach { self.hud.lastActivity == .waiting }
        hud.box.layoutSubtreeIfNeeded()

        // Assert
        var w1 = Expectation()
        w1.isTrue(waiting, found: "state \(String(describing: hud.lastActivity))", expected: "waiting")
        w1.equal(hud.borderTarget, 0, "border wanted")
        w1.equal(bordersOnScreen, 0, "border windows on screen")
        w1.equal(hud.actingLabel.isHidden, true, "plate hidden")
        w1.equal(hud.stateBadge.isHidden, false, "badge hidden")
        w1.equal(hud.stopButton.isHidden, true, "stop button hidden")
        report.record("W1", "nothing says acting while the agent waits: no border, no plate, the state badge in the stop button's place", w1)
        atRest = (hud.divider.frame, hud.label.frame, slotWidth)

        // W16. Arrange and act: the bridge names what a running turn does, before anything has acted
        var w16 = Expectation()
        w16.equal(badgeName, "状態：待機中", "badge with busy false")
        Session.toolClass("skill")
        Session.busy(true)
        reach { self.badgeName == "状態：スキル更新中" }
        // Assert
        w16.equal(badgeName, "状態：スキル更新中", "badge with tool-class skill")
        Session.toolClass("other")
        reach { self.badgeName == "状態：その他作業中" }
        w16.equal(badgeName, "状態：その他作業中", "badge with tool-class other")
        w16.equal(hud.stateBadge.isHidden, false, "badge hidden")
        report.record("W16", "the state badge names the state: 待機中, スキル更新中, その他作業中", w16)

        // W10, first half. Act: a bar too narrow for the label, while nothing acts
        let narrowed = placeBar(x: home.minX, y: home.minY, width: 700)
        hud.box.layoutSubtreeIfNeeded()
        // Assert
        narrowBar.isTrue(narrowed, found: "bar \(hud.panel.frame.width) pt wide", expected: "700 pt after the request")
        narrowBar.equal(slotWidth, 132, "slot on a bar of 700 pt at rest")
        placeBar(x: home.minX, y: home.minY, width: home.width)
        hud.box.layoutSubtreeIfNeeded()
    }

    // MARK: B, taking the Mac

    private func phaseTakingTheMac() {
        // Arrange: the clock stands still, so a fade cannot begin before the check steps it
        let spokenBefore = spoken.count
        // Act: dw has just acted on the screen
        Session.act()
        let acting = reach { self.hud.lastActivity == .performing && !self.hud.actingLabel.isHidden }
        // Several of the HUD's fast ticks pass: what the refresh showed must still be there
        spin(0.15)
        hud.box.layoutSubtreeIfNeeded()

        // Assert
        var w2 = Expectation()
        w2.isTrue(acting, found: "state \(String(describing: hud.lastActivity)), plate hidden: \(hud.actingLabel.isHidden)", expected: "performing with the plate shown")
        w2.equal(hud.borderTarget, 1, "border wanted")
        w2.equal(bordersOnScreen, NSScreen.screens.count, "border windows on screen (one per screen)")
        w2.equal(hud.stopButton.isHidden, false, "stop button hidden")
        w2.equal(hud.stateBadge.isHidden, true, "badge hidden")
        report.record("W2", "the agent takes the Mac: a border window on every screen, the plate and the stop button on the bar", w2)

        // W3. Act and assert: the fade in, a quarter for every 0.05 s of the clock
        var w3 = Expectation()
        if reduceMotion {
            w3.equal(hud.borderOpacity, 1, "opacity with Reduce motion, before any step of the clock")
        } else {
            // With the check's clock standing, nothing may have moved in those ticks
            w3.equal(hud.borderOpacity, 0, "opacity while the clock stands")
            w3.equal(borders.map { Double($0.alphaValue) }, borders.map { _ in 0 }, "the windows' opacity while the clock stands")
            let steps = stepFade()
            w3.isTrue(zip(steps, [0.25, 0.5, 0.75, 1]).allSatisfy { abs($0 - $1) < 1e-6 }, found: "opacity after four steps of 0.05 s: \(steps)", expected: "[0.25, 0.5, 0.75, 1.0]")
            clock.now += 0.05
            spin(0.1)
        }
        w3.equal(borders.map { Double($0.alphaValue) }, borders.map { _ in 1 }, "the windows' opacity at the end")
        report.record("W3", "the border fades in over 0.2 seconds in equal steps (at once with Reduce motion)", w3)

        // W11, first half. Assert: the handoff was said once
        handoffSpoken.equal(Array(spoken[spokenBefore...]), [ActingRule.takesLine], "lines spoken when the agent took the Mac")

        // W4. Assert: nothing left of the slot moved
        var w4 = Expectation()
        if let atRest {
            w4.equal(hud.divider.frame, atRest.divider, "divider's frame while acting")
            w4.equal(hud.label.frame, atRest.status, "status line's frame while acting")
            w4.equal(atRest.slot, fullSlot, "slot at rest (the plate's \(plate) pt, 8 and 88)")
        }
        w4.equal(slotWidth, fullSlot, "slot while acting (the plate's \(plate) pt, 8 and 88)")
        w4.equal(hud.label.frame.width, 1000 - 219 - fullSlot, "status line on a bar of 1000 pt (less 219 of fixed parts and the slot)")
        report.record("W4", "nothing on the bar moves when the agent takes the Mac: one slot for the plate and the stop button in every state", w4)

        // W12. Assert: the border's windows let everything through and stretch one small image
        var w12 = Expectation()
        for (index, screen) in NSScreen.screens.enumerated() where index < hud.performingBorders.count {
            let window = hud.performingBorders[index]
            let scale = max(1, Int(screen.backingScaleFactor.rounded(.up)))
            w12.equal(window.ignoresMouseEvents, true, "screen \(index): ignores the mouse")
            w12.equal(window.isOpaque, false, "screen \(index): opaque")
            w12.equal(window.hasShadow, false, "screen \(index): has a shadow")
            w12.equal(window.level, .statusBar, "screen \(index): level")
            w12.equal(window.frame, screen.frame, "screen \(index): frame")
            let layer = window.contentView?.layer
            let image = borderImage(index)
            w12.equal([image?.width ?? 0, image?.height ?? 0], [129 * scale, 129 * scale], "screen \(index): pixels of the image")
            let centre = layer?.contentsCenter ?? .zero
            let wanted = CGRect(x: 64.0 / 129, y: 64.0 / 129, width: 1.0 / 129, height: 1.0 / 129)
            w12.isTrue(abs(centre.minX - wanted.minX) < 1e-9 && abs(centre.minY - wanted.minY) < 1e-9 && abs(centre.width - wanted.width) < 1e-9
                && abs(centre.height - wanted.height) < 1e-9, found: "screen \(index): centre rectangle \(centre)", expected: "\(wanted)")
            w12.equal(layer?.contentsGravity, .resize, "screen \(index): gravity")
            w12.equal(layer?.contentsScale, CGFloat(scale), "screen \(index): scale of the contents")
        }
        report.record("W12", "the border is a click-through overlay that stretches one image of 129 points over each screen", w12)

        // W13. Assert: the forms the display settings select
        var w13 = Expectation()
        w13.equal(hud.actingLabel.animates, !reduceMotion, "label animates (Reduce motion is \(reduceMotion ? "on" : "off"))")
        let scale = max(1, Int((NSScreen.screens.first?.backingScaleFactor ?? 1).rounded(.up)))
        let glow = borderImage(0)?.pixel(64 * scale, 10 * scale).alpha ?? 0
        w13.equal(glow > 0, glowExpected, "the image has a glow 10 pt in (Reduce transparency is \(reduceTransparency ? "on" : "off"), Increase contrast is \(increaseContrast ? "on" : "off"))")
        w13.equal(hud.actingLabel.increaseContrast, increaseContrast, "label in its Increase contrast form")
        report.record("W13", "the border and the label follow Reduce motion, Reduce transparency and Increase contrast as this Mac has them", w13)

        // W27. Written by the coverage audit of /gstack-ship.
        // Value: protects=the live HUD started on a settings.json with border.width 64 draws an 8 pt line and keeps the
        //   stretched middle (the whole screen) clear;
        //   fails_when=performingBorderWidth stops calling BorderGlow.lineWidth or loses its ceiling, so every screen
        //   turns 34 to 38% blue while the agent acts;
        //   why_new=U24 and U25 call BorderGlow directly; the store's set() clamps, so only a file read at launch holds 64;
        //   seam=none;
        //   no_claim=what the settings card prints for the stored 64; the window server's pixels (R1 to R3)
        // Arrange: the script wrote border.width 64 into the scratch settings.json, and the first border is built
        var w27 = Expectation()
        let lastRowOfWidest = 8 * scale - 1
        // Act
        let storedWidth = settings.value("border.width")
        let onTheLine = Int(borderImage(0)?.pixel(64 * scale, lastRowOfWidest).alpha ?? 0)
        let justInside = Int(borderImage(0)?.pixel(64 * scale, lastRowOfWidest + 1).alpha ?? 255)
        let middle = Int(borderImage(0)?.pixel(64 * scale, 64 * scale).alpha ?? 255)
        // Assert
        w27.equal(storedWidth, 64, "border.width as settings.json holds it")
        w27.equal(onTheLine, 255, "opacity of pixel row \(lastRowOfWidest), the last of an 8 pt line")
        w27.isTrue(justInside < 255, found: "opacity of pixel row \(lastRowOfWidest + 1), just inside an 8 pt line: \(justInside)",
                   expected: "below 255 (the glow, or nothing)")
        w27.equal(middle, 0, "opacity of the image's middle, stretched over the screen")
        // Act: back to the usual 2 pt for the rest of the run, the way the settings card sets it
        settings.set("border.width", 2)
        let rebuilt = reach(within: 1) { (self.borderImage(0)?.pixel(64 * scale, 2 * scale).alpha ?? 255) < 255 }
        w27.isTrue(rebuilt, found: "opacity of pixel row \(2 * scale) after setting 2 pt: \(borderImage(0)?.pixel(64 * scale, 2 * scale).alpha ?? 255)",
                   expected: "below 255 (a line of 2 pt)")
        report.record("W27", "a border width edited by hand far above the slider's top is drawn as an 8-point line, and the screen's middle stays clear", w27)

        // W14. Assert: a label for assistive tools, and the bar's own rule for the pointer
        var w14 = Expectation()
        w14.equal(hud.actingLabel.isAccessibilityElement(), true, "the label is an accessibility element")
        w14.equal(hud.actingLabel.accessibilityRole(), .staticText, "role")
        w14.equal(hud.actingLabel.accessibilityLabel(), "状態：Claude が Mac を操作中", "name")
        let plate = hud.screenRect(of: hud.actingLabel), stop = hud.screenRect(of: hud.stopButton)
        w14.equal(hud.barTakesPointer(at: NSPoint(x: plate.midX, y: plate.midY)), false, "the bar takes the pointer at the plate's centre")
        w14.equal(hud.barTakesPointer(at: NSPoint(x: stop.midX, y: stop.midY)), true, "the bar takes the pointer at the stop button's centre")
        report.record("W14", "the label is static text for assistive tools, a click on it goes through the bar, and the stop button takes one", w14)

        // W22. Arrange: the agent acted a moment ago. Act: its newest tool call is other work, newer
        // than that action, as when it reads or checks something between two performed steps
        var w22 = Expectation()
        let spokenBeforeThePause = spoken.count
        Session.toolClass("other")
        spin(0.7)
        // Assert: acting is held (six seconds past its last sign), so nothing blinks and nothing is said
        w22.equal(hud.lastActivity, .performing, "state during other work right after an action")
        w22.equal(hud.actingLabel.isHidden, false, "plate hidden during the pause")
        w22.equal(hud.borderTarget, 1, "border wanted during the pause")
        w22.equal(hud.stopButton.isHidden, false, "stop button hidden during the pause")
        w22.equal(Array(spoken[spokenBeforeThePause...]), [], "lines spoken during the pause")
        report.record("W22", "between two performed steps the agent's other work still shows as acting: no blink of the border, the plate or the stop button", w22)
        // The next step: dw acts again
        Session.act()
        spin(0.4)

        // W5 and W6. Act: the clock is set to moments after the label appeared; the HUD's fast timer
        // asks the label for a frame and the view draws it. Assert on what the live view drew
        var w5 = Expectation(), w6 = Expectation()
        let appeared = hud.actingLabel.shownAt
        // (seconds after the label appeared, dots, centre of the band)
        let moments: [(at: Double, dots: Int, centre: Double?)] = [
            (0.2, 0, -0.21 + 1.42 * 200 / 1200), (0.4, 1, -0.21 + 1.42 * 400 / 1200), (0.6, 1, 0.5), (0.8, 2, -0.21 + 1.42 * 800 / 1200),
            (1.2, 3, nil), (1.6, 0, nil), (1.7, 0, nil), (2.0, 1, nil), (2.2, 1, -0.21), (2.8, 3, 0.5),
        ]
        for moment in moments {
            clock.now = appeared + moment.at
            let dots = reduceMotion ? 3 : moment.dots, centre = reduceMotion ? nil : moment.centre
            reach(within: 1) { self.labelDrew(dots: dots, centre: centre) }
            let drawn = hud.actingLabel.drawn
            if [0.2, 0.4, 0.8, 1.2, 1.6, 2.0].contains(moment.at) {
                w5.equal(drawn?.dots ?? -1, dots, "dots drawn \(moment.at) s after the label appeared")
            }
            if [0.6, 1.7, 2.2, 2.8].contains(moment.at) {
                w6.isTrue(labelDrew(dots: dots, centre: centre), found: "drawn \(moment.at) s after the label appeared: \(labelDrawing)",
                          expected: "band at \(centre.map { String(format: "%.3f", $0) } ?? "none")")
            }
        }
        report.record("W5", "the live label draws its dots one by one, 0.4 seconds each, and starts over (three still dots with Reduce motion)", w5)
        report.record("W6", "the live label draws the band across in 1.2 seconds, rests, and starts again at 2.2 seconds (no band with Reduce motion)", w6)

        // Written by the coverage audit of /gstack-ship.
        // Value: protects=hiding the HUD while the agent acts takes the screen border away at once and showing it
        //   again brings the border back in full at once, and the label is not drawn while hidden;
        //   fails_when=the border fades when the HUD is hidden or shown (the change of hudHidden no longer reaches the
        //   fade's length), or the fast timer keeps asking a hidden label for frames;
        //   why_new=U17 and U18 hold the two rules as plain functions; nothing hid the running HUD;
        //   seam=none;
        //   no_claim=the shortcut's keys (the scratch HUD registers none) and what the window server shows
        // W24. Arrange: the agent has the Mac, the border is fully shown, and the check's clock stands
        var w24 = Expectation()
        let drawnBeforeHiding = hud.actingLabel.drawn?.at
        // Act: the user hides the HUD (the function its shortcut calls)
        hud.toggleHidden()
        // Assert: the border is gone at once, with no step of the clock
        w24.equal(hud.borderTarget, 0, "border wanted while the HUD is hidden")
        w24.equal(hud.borderOpacity, 0, "opacity the moment the HUD was hidden (the clock stands)")
        w24.equal(bordersOnScreen, 0, "border windows on screen while the HUD is hidden")
        // The clock moves on: a label nobody can see is not drawn again
        clock.now += 0.4
        spin(0.2)
        w24.equal(hud.actingLabel.drawn?.at, drawnBeforeHiding, "clock value of the label's last drawing while the HUD is hidden (drawn again?)")
        // Act: the same shortcut brings the HUD back
        hud.toggleHidden()
        // Assert: the border is back in full at once, again with no step of the clock
        w24.equal(hud.borderTarget, 1, "border wanted after the HUD came back")
        w24.equal(hud.borderOpacity, 1, "opacity the moment the HUD came back (the clock stands)")
        w24.equal(bordersOnScreen, NSScreen.screens.count, "border windows on screen after the HUD came back")
        w24.equal(borders.map { Double($0.alphaValue) }, borders.map { _ in 1 }, "the windows' opacity after the HUD came back")
        report.record("W24", "hidden with its shortcut while the agent acts, the HUD takes the border away at once and brings it back at once, and draws no label meanwhile", w24)
    }

    // MARK: C, settings

    private func phaseSettings() {
        // W8. Act: the label's setting, changed the way the settings card changes it
        var w8 = Expectation()
        settings.set("bar.shimmer", 0)
        reach(within: 1) { !self.hud.actingLabel.animates && self.labelDrew(dots: 3, centre: nil) }
        // Assert: three still dots, and no new drawing when the clock moves on
        w8.equal(hud.actingLabel.animates, false, "label animates with the setting off")
        w8.isTrue(labelDrew(dots: 3, centre: nil), found: "drawn with the setting off: \(labelDrawing)", expected: "3 dots, band at none")
        let drawnAt = hud.actingLabel.drawn?.at
        clock.now += 0.4
        spin(0.2)
        w8.equal(hud.actingLabel.drawn?.at, drawnAt, "clock value of the last drawing after the clock moved on (drawn again?)")
        // Act: back on
        settings.set("bar.shimmer", 1)
        reach(within: 1) { self.hud.actingLabel.animates == !self.reduceMotion }
        clock.now += 0.4
        let dots = reduceMotion ? 3 : ActingTiming.dotCount(elapsed: clock.now - hud.actingLabel.shownAt)
        let centre = reduceMotion ? nil : ActingTiming.bandCentre(elapsed: clock.now - hud.actingLabel.shownAt)
        reach(within: 1) { self.labelDrew(dots: dots, centre: centre) }
        // Assert
        w8.equal(hud.actingLabel.animates, !reduceMotion, "label animates with the setting on (Reduce motion is \(reduceMotion ? "on" : "off"))")
        w8.isTrue(labelDrew(dots: dots, centre: centre), found: "drawn after the setting came back: \(labelDrawing)", expected: "the clock's frame")
        // The setting's entry: with the border's two rows (the three rows of the acting UI sit
        // together, after the bar's own two), in the bar's section, a toggle that is on
        let ids = SettingsStore.registry.map { $0.id }
        let entry = SettingsStore.setting("bar.shimmer")
        let place = ids.firstIndex(of: "bar.shimmer") ?? -1
        w8.equal(Array(ids[max(0, place - 1)...min(ids.count - 1, place + 1)]), ["bar.opacity", "bar.shimmer", "border.performing"],
                 "the rows around bar.shimmer in the registry")
        w8.equal(entry?.title, "実演中のラベルを動かす（光とドット）", "title of bar.shimmer")
        w8.equal(entry?.section, "bar", "section of bar.shimmer")
        w8.equal(entry?.defaultValue, 1, "default of bar.shimmer")
        if let entry, case .toggle = entry.kind {} else { w8.isTrue(false, found: "bar.shimmer is not a toggle", expected: "a toggle") }
        report.record("W8", "the setting for the label's motion stops it at once and starts it again, and sits with the border's settings, on by default", w8)

        // W18. Act: the border's switch
        var w18 = Expectation()
        settings.set("border.performing", 0)
        reach(within: 1) { self.hud.borderTarget == 0 }
        finishFade()
        // Assert
        w18.equal(hud.borderTarget, 0, "border wanted with border.performing off")
        w18.equal(bordersOnScreen, 0, "border windows on screen with border.performing off")
        settings.set("border.performing", 1)
        reach(within: 1) { self.hud.borderTarget == 1 }
        finishFade()
        w18.equal(bordersOnScreen, NSScreen.screens.count, "border windows on screen with border.performing on again")
        // Act: the line's width. A pixel 3 pt in is on a line of 4 pt and in the glow of a line of 2 pt
        let scale = max(1, Int((NSScreen.screens.first?.backingScaleFactor ?? 1).rounded(.up)))
        let row = Int(3.25 * Double(scale))
        settings.set("border.width", 4)
        reach(within: 1) { self.borderImage(0)?.pixel(64 * scale, row).alpha == 255 }
        // Assert
        w18.equal(Int(borderImage(0)?.pixel(64 * scale, row).alpha ?? 0), 255, "opacity of the image 3 pt in with a line of 4 pt")
        settings.set("border.width", 2)
        reach(within: 1) { (self.borderImage(0)?.pixel(64 * scale, row).alpha ?? 255) < 255 }
        let inside = Int(borderImage(0)?.pixel(64 * scale, row).alpha ?? 255)
        w18.isTrue(glowExpected ? (inside > 0 && inside < 255) : inside == 0, found: "opacity of the image 3 pt in with a line of 2 pt: \(inside)",
                   expected: glowExpected ? "the glow, between 1 and 254" : "0 (Reduce transparency or Increase contrast: no glow)")
        report.record("W18", "the border's settings reach it at once: its switch takes it away and brings it back, its width builds a new image", w18)

        // W28. Written by the coverage audit of /gstack-ship.
        // Value: protects=the width setting stops at 8 pt, the widest line drawn, and its thinnest line is one physical
        //   pixel on this screen (two points with Increase contrast);
        //   fails_when=the slider's top goes back to a literal other than BorderGlow.widestLine (a dead zone above 8), or
        //   performingBorderWidth hands lineWidth a scale of 1 on a Retina screen, or Increase contrast fixed on;
        //   why_new=W18 sets 4 and 2 pt only; Settings.swift and Border.swift are not in the unit build;
        //   seam=none;
        //   no_claim=how NSSlider draws its knob; on a Retina screen with Increase contrast off, the 0.5 pt half also
        //   passes with no scale floor at all and with Increase contrast fixed off
        var w28 = Expectation()
        // Act: past the slider's top, the way the settings card sets the width
        settings.set("border.width", 20)
        reach(within: 1) { (self.borderImage(0)?.pixel(64 * scale, 8 * scale - 1).alpha ?? 0) == 255 }
        // Assert
        w28.equal(settings.value("border.width"), 8, "border.width stored after asking for 20")
        w28.equal(Int(borderImage(0)?.pixel(64 * scale, 8 * scale - 1).alpha ?? 0), 255, "opacity of pixel row \(8 * scale - 1), the last of an 8 pt line")
        let pastTheTop = Int(borderImage(0)?.pixel(64 * scale, 8 * scale).alpha ?? 255)
        w28.isTrue(pastTheTop < 255, found: "opacity of pixel row \(8 * scale), just inside an 8 pt line: \(pastTheTop)", expected: "below 255")
        // Act: the slider's bottom. One physical pixel on a Retina screen (0.5 pt) and on a 1x screen (1 pt) alike,
        // two points with Increase contrast
        settings.set("border.width", 0.5)
        let solidRows = increaseContrast ? 2 * scale : 1
        reach(within: 1) { (self.borderImage(0)?.pixel(64 * scale, solidRows).alpha ?? 255) < 255 }
        // Assert
        w28.equal(settings.value("border.width"), 0.5, "border.width stored after asking for 0.5")
        w28.equal(Int(borderImage(0)?.pixel(64 * scale, solidRows - 1).alpha ?? 0), 255, "opacity of pixel row \(solidRows - 1), the last of the thinnest line")
        let pastTheBottom = Int(borderImage(0)?.pixel(64 * scale, solidRows).alpha ?? 255)
        w28.isTrue(pastTheBottom < 255, found: "opacity of pixel row \(solidRows), after the thinnest line: \(pastTheBottom)",
                   expected: "below 255: the line is \(solidRows) pixel row(s) wide")
        // Act: back to 2 pt for the rest of the run
        settings.set("border.width", 2)
        let restored = reach(within: 1) {
            (self.borderImage(0)?.pixel(64 * scale, 2 * scale - 1).alpha ?? 0) == 255 && (self.borderImage(0)?.pixel(64 * scale, 2 * scale).alpha ?? 255) < 255
        }
        w28.isTrue(restored, found: "pixel rows \(2 * scale - 1) and \(2 * scale) did not show a line of 2 pt", expected: "a line of 2 pt again")
        report.record("W28", "the border's width setting stops at 8 pt, and its thinnest line is one physical pixel (two points with Increase contrast)", w28)
    }

    // MARK: D, typing

    private func phaseTyping() {
        // Arrange
        var w7 = Expectation()
        let spokenBefore = spoken.count
        // Act: a draft in the message box, as a user leaves one
        hud.input.stringValue = "a draft"
        let typing = reach { exists(typingPath) && self.hud.lastMode == "typing" && self.hud.actingLabel.isHidden }
        finishFade()
        let saidWhenTypingBegan = Array(spoken[spokenBefore...])
        let spokenBeforeTheEnd = spoken.count
        // Assert
        w7.isTrue(typing, found: "typing file: \(exists(typingPath)), mode \(hud.lastMode), plate hidden: \(hud.actingLabel.isHidden)", expected: "the HUD's own typing file, the mode typing, the plate hidden")
        w7.equal(hud.borderTarget, 0, "border wanted while typing")
        w7.equal(bordersOnScreen, 0, "border windows on screen while typing")
        w7.equal(hud.stopButton.isHidden, false, "stop button hidden while typing")
        // Act: the draft is gone
        hud.input.stringValue = ""
        let back = reach { !exists(typingPath) && self.hud.lastMode == "running" && !self.hud.actingLabel.isHidden && self.hud.borderTarget == 1 }
        finishFade()
        // Assert
        w7.isTrue(back, found: "typing file: \(exists(typingPath)), mode \(hud.lastMode), plate hidden: \(hud.actingLabel.isHidden), border wanted: \(hud.borderTarget)",
                  expected: "no typing file, the mode running, the plate and the border back")
        w7.equal(bordersOnScreen, NSScreen.screens.count, "border windows on screen after typing")
        report.record("W7", "while the user types in the Mirror neither the border nor the plate shows, and the stop button stays", w7)

        // W11, in between. Assert: typing takes the Mac away in the mode's own line; when it ends
        // while the agent acts, the takeover is said first, in one line with the status
        handoffSpoken.equal(saidWhenTypingBegan, ["入力中のため、エージェントの画面操作は待機しています"], "lines spoken when the user began to type")
        handoffSpoken.equal(Array(spoken[spokenBeforeTheEnd...]), ["Claude が Mac を操作します。The acting check is running"],
                            "lines spoken when the user stopped typing while the agent acts")
    }

    // MARK: E, stopped

    private func phaseStopped() {
        // Arrange
        var w15 = Expectation()
        let spokenBefore = spoken.count
        let slotBefore = slotWidth
        // Act: the stop switch goes on while the agent acts
        Session.stop(true)
        let stopped = reach { self.hud.lastActivity == .stopped && self.hud.actingLabel.isHidden }
        finishFade()
        hud.box.layoutSubtreeIfNeeded()
        let saidWhenStopped = Array(spoken[spokenBefore...])
        let spokenBeforeTheEnd = spoken.count
        // Assert
        w15.isTrue(stopped, found: "state \(String(describing: hud.lastActivity)), plate hidden: \(hud.actingLabel.isHidden)", expected: "stopped with the plate hidden")
        w15.equal(hud.stopButton.isHidden, false, "stop button hidden while stopped")
        w15.equal(hud.stopButton.attributedTitle.string.trimmingCharacters(in: .whitespaces), "解除", "the button's title while stopped")
        w15.equal(hud.stateBadge.isHidden, true, "badge hidden while stopped")
        w15.equal(hud.borderTarget, 0, "border wanted while stopped")
        w15.equal(bordersOnScreen, 0, "border windows on screen while stopped")
        w15.equal(slotWidth, slotBefore, "slot while stopped")
        // Act: the stop is cleared
        Session.stop(false)
        let back = reach { self.hud.lastActivity == .performing && !self.hud.actingLabel.isHidden && self.hud.borderTarget == 1 }
        finishFade()
        // Assert
        w15.isTrue(back, found: "state \(String(describing: hud.lastActivity)), plate hidden: \(hud.actingLabel.isHidden), border wanted: \(hud.borderTarget)",
                   expected: "performing again with the plate and the border")
        w15.equal(hud.stopButton.attributedTitle.string.trimmingCharacters(in: .whitespaces), "停止", "the button's title after the stop was cleared")
        report.record("W15", "stopped while acting: the 解除 button alone, no border, no plate, and the slot keeps its width", w15)

        // W11, in between. Assert: the stop speaks its own line; the cleared stop, with the agent
        // acting again, says the takeover first
        handoffSpoken.equal(saidWhenStopped, ["停止しました。ミラーの入力欄からメッセージを送ると再開します"], "lines spoken when the agent was stopped")
        handoffSpoken.equal(Array(spoken[spokenBeforeTheEnd...]), ["Claude が Mac を操作します。The acting check is running"],
                            "lines spoken when the stop was cleared and the agent acts again")

        // Written by the coverage audit of /gstack-ship.
        // Value: protects=after a stop is cleared, the agent's other work shows the state badge and says no takeover:
        //   a stop ends the six seconds for which acting is held;
        //   fails_when=only a wait ends the hold, so a stop cleared during other work shows the border, the plate and
        //   the stop button and tells VoiceOver that Claude took the Mac;
        //   why_new=W15 clears its stop after a newer action on screen, where the agent acts again whatever the hold
        //   says; W20 covers a wait alone;
        //   seam=none;
        //   no_claim=a real session's timing (the check writes the files a session writes)
        // W23. Arrange: the user stops the agent again, and while it is stopped the agent's newest
        // tool call becomes other work, newer than its last action on screen
        var w23 = Expectation()
        Session.stop(true)
        let stoppedAgain = reach { self.hud.lastActivity == .stopped }
        finishFade()
        Session.toolClass("other")
        let spokenBeforeTheStopCleared = spoken.count
        // Act: the stop is cleared a moment later, well inside the six seconds for which acting is held
        Session.stop(false)
        let named = reach(within: 2) { self.badgeName == "状態：その他作業中" && !self.hud.stateBadge.isHidden }
        // Assert: a stop ends the hold, so the other work that follows it is not acting
        w23.isTrue(stoppedAgain, found: "state \(String(describing: hud.lastActivity))", expected: "stopped")
        w23.isTrue(named, found: "state \(String(describing: hud.lastActivity)), badge \(badgeName), badge hidden: \(hud.stateBadge.isHidden)",
                   expected: "the badge その他作業中: other work after a cleared stop is not acting")
        w23.equal(hud.borderTarget, 0, "border wanted during other work after a cleared stop")
        w23.equal(hud.actingLabel.isHidden, true, "plate hidden during other work after a cleared stop")
        w23.equal(hud.stopButton.isHidden, true, "stop button hidden during other work after a cleared stop")
        w23.equal(Array(spoken[spokenBeforeTheStopCleared...]), ["The acting check is running"], "lines spoken when the stop was cleared during other work")
        report.record("W23", "a stop cleared while the agent does other work leaves the Mac with the user: the badge その他作業中, no border, no plate, no takeover said", w23)
        // The next step: dw acts again
        Session.act()
        reach { self.hud.lastActivity == .performing && !self.hud.actingLabel.isHidden && self.hud.borderTarget == 1 }
        finishFade()
    }

    // MARK: F, the bar's size and place

    private func phaseBarSize() {
        // W10, second half. Act: the bar is made too narrow for the label while the agent acts
        let narrowed = placeBar(x: home.minX, y: home.minY, width: 700)
        reach(within: 1) { self.hud.actingLabel.isHidden }
        hud.box.layoutSubtreeIfNeeded()
        // Assert
        narrowBar.isTrue(narrowed, found: "bar \(hud.panel.frame.width) pt wide", expected: "700 pt after the request")
        narrowBar.equal(hud.actingLabel.isHidden, true, "plate hidden on a bar of 700 pt while acting")
        narrowBar.equal(slotWidth, 132, "slot on a bar of 700 pt while acting")
        report.record("W10", "a bar too narrow for the label leaves it out and keeps one slot of 132 points, at rest and while acting", narrowBar)

        // W19. Act: around the threshold, with every fixed part of the bar showing. The prompt
        // button and the status icon are shown through the HUD's own two functions, and read before
        // the next refresh takes the prompt button away again
        var w19 = Expectation()
        func widths(bar: CGFloat) -> (slot: CGFloat, status: CGFloat) {
            placeBar(x: home.minX, y: home.minY, width: bar)
            hud.setAskButton(shown: true)
            hud.setStatusIcon("stop.circle.fill", tint: .labelColor)
            hud.box.layoutSubtreeIfNeeded()
            return (slotWidth, hud.label.frame.width)
        }
        let fits = widths(bar: fitThreshold)
        let tooNarrow = widths(bar: fitThreshold - 1)
        hud.setAskButton(shown: false)
        hud.setStatusIcon(nil, tint: .labelColor)
        // Assert
        w19.equal(fits.slot, fullSlot, "slot on a bar of \(fitThreshold) pt")
        w19.equal(fits.status, 200, "status line on a bar of \(fitThreshold) pt with the prompt button and the status icon")
        w19.equal(tooNarrow.slot, 132, "slot on a bar of \(fitThreshold - 1) pt")
        w19.equal(tooNarrow.status, fitThreshold - 1 - 293 - 132, "status line on a bar of \(fitThreshold - 1) pt with the prompt button and the status icon")
        report.record("W19", "the label fits from the bar's fixed 293 points, the slot and 200 points of status line on (734 with a plate of 145)", w19)

        // W21. Act: the thinnest bar, set the way its edge handle sets it
        var w21 = Expectation()
        placeBar(x: home.minX, y: home.minY, width: home.width)
        hud.resizeBarHeight(to: NSRect(x: home.minX, y: home.minY, width: home.width, height: 22))
        hud.box.layoutSubtreeIfNeeded()
        // Assert: the controls that carry text keep room for their line
        w21.equal(hud.panel.frame.height, 22, "bar height")
        w21.equal(hud.stopButton.frame.height, 18, "stop button's height on a bar of 22 pt")
        w21.equal(hud.actingLabel.frame.height, 18, "plate's height on a bar of 22 pt")
        w21.equal(hud.stateBadge.frame.height, 18, "state badge's height on a bar of 22 pt")
        hud.resizeBarHeight(to: NSRect(x: home.minX, y: home.minY, width: home.width, height: home.height))
        hud.box.layoutSubtreeIfNeeded()
        w21.equal(hud.stopButton.frame.height, 36, "stop button's height back on a bar of 60 pt")
        report.record("W21", "on the thinnest bar the stop button, the badge and the acting label keep 18 points for their line of text", w21)

        // W26. Arrange: a label that stands still (its setting is off), drawn at the bar's usual height.
        // The clock then moves on, which by itself draws nothing (W8)
        var w26 = Expectation()
        reach(within: 1) { !self.hud.actingLabel.isHidden }
        settings.set("bar.shimmer", 0)
        reach(within: 1) { !self.hud.actingLabel.animates }
        // Every drawing that is still owed (the setting's, the bar's last change of height) is made
        // and known to be made: the clock takes a small step and the label is asked for a drawing,
        // which carries the clock's new value. After it nothing draws the still label
        clock.now += 0.01
        hud.actingLabel.needsDisplay = true
        reach(within: 1) { self.hud.actingLabel.drawn?.at == self.clock.now && self.labelDrew(dots: 3, centre: nil) }
        clock.now += 0.4
        spin(0.1)
        let drawnBeforeTheResize = hud.actingLabel.drawn?.at
        // Act: the bar is made thin, the way its edge handle does it
        hud.resizeBarHeight(to: NSRect(x: home.minX, y: home.minY, width: home.width, height: 22))
        hud.box.layoutSubtreeIfNeeded()
        let drawnAgain = reach(within: 1) { self.hud.actingLabel.drawn?.at == self.clock.now }
        // Assert: the plate was drawn for its new height, not stretched from its last drawing
        w26.equal(drawnBeforeTheResize == clock.now, false, "the last drawing before the resize is at the clock's present value")
        w26.equal(hud.actingLabel.frame.height, 18, "plate's height on a bar of 22 pt")
        w26.isTrue(drawnAgain, found: "last drawing at \(hud.actingLabel.drawn?.at ?? -1) on a clock at \(clock.now)", expected: "a drawing after the plate's height changed")
        report.record("W26", "a label that stands still is drawn again when the bar's height changes, not stretched from its last drawing", w26)
        // Back to the usual bar and the label's motion
        hud.resizeBarHeight(to: NSRect(x: home.minX, y: home.minY, width: home.width, height: home.height))
        hud.box.layoutSubtreeIfNeeded()
        settings.set("bar.shimmer", 1)
        reach(within: 1) { self.hud.actingLabel.animates == !self.reduceMotion }

        // W17. The notch, as this display has it
        var w17 = Expectation()
        placeBar(x: home.minX, y: home.minY, width: home.width)
        reach(within: 1) { !self.hud.actingLabel.isHidden }
        if let notch = hud.notchRect(), let screen = hud.panel.screen {
            let top = screen.frame.maxY - home.height
            // Act: the bar across the notch, so that the plate lies under it (the plate ends 114 pt
            // before the bar's end)
            let underX = notch.midX + 114 + plate / 2 - home.width
            placeBar(x: underX, y: top, width: home.width)
            reach(within: 1) { self.hud.actingLabel.isHidden }
            // Assert
            w17.equal(hud.actingLabel.isHidden, true, "plate hidden with the plate under the notch")
            // Act: the bar across the notch, so that the status line crosses it and the plate is clear
            let crossX = notch.minX - 138
            placeBar(x: crossX, y: top, width: home.width)
            reach(within: 1) { !self.hud.actingLabel.isHidden && self.hud.label.hole != nil }
            hud.box.layoutSubtreeIfNeeded()
            // Assert
            let text = hud.screenRect(of: hud.label)
            w17.equal(hud.actingLabel.isHidden, false, "plate hidden with the plate beside the notch")
            w17.equal(hud.label.hole?.width, notch.width + 20, "width of the status line's hole (the notch and 10 pt on either side)")
            w17.equal(hud.label.hole?.minX, notch.minX - 10 - text.minX, "left end of the status line's hole")
            // Act: the first place again, moved down below the notch
            placeBar(x: underX, y: top - 200, width: home.width)
            reach(within: 1) { !self.hud.actingLabel.isHidden && self.hud.label.hole == nil }
            // Assert
            w17.equal(hud.actingLabel.isHidden, false, "plate hidden below the notch at the same place")
            w17.equal(hud.label.hole == nil, true, "the status line has no hole below the notch")
        } else {
            // Assert: a display without a notch
            w17.equal(hud.label.hole == nil, true, "the status line has no hole on a display without a notch")
            w17.equal(hud.actingLabel.isHidden, false, "plate hidden on a display without a notch")
        }
        report.record("W17", "beside the display notch the status line keeps its hole and a plate under the notch hides; below it both are whole (no notch: no hole)", w17)

        // Back to the wide bar, clear of the notch, for the captures
        placeBar(x: home.minX, y: home.minY, width: home.width)
        reach(within: 1) { !self.hud.actingLabel.isHidden }
        hud.box.layoutSubtreeIfNeeded()
    }

    // MARK: H, giving the Mac back

    private func phaseGivingBack() {
        // W25. Arrange: the agent has the Mac, the border is fully shown, the check's clock stands
        var w25 = Expectation()
        // Act: the turn ends, and the fade out takes two of its four steps
        Session.busy(false)
        reach { self.hud.lastActivity == .waiting && self.hud.borderTarget == 0 }
        if reduceMotion {
            // Assert: nothing fades with Reduce motion, so there is nothing to turn around
            w25.equal(hud.borderOpacity, 0, "opacity with Reduce motion, before any step of the clock")
        } else {
            let halfway = stepFade(steps: 2)
            // Assert: halfway out, and still on every screen
            w25.isTrue(zip(halfway, [0.75, 0.5]).allSatisfy { abs($0 - $1) < 1e-6 }, found: "opacity after two steps of 0.05 s: \(halfway)", expected: "[0.75, 0.5]")
            w25.equal(bordersOnScreen, NSScreen.screens.count, "border windows on screen halfway through the fade out")
        }
        // Act: the agent acts again before the fade has ended
        Session.busy(true)
        Session.act()
        reach { self.hud.lastActivity == .performing && self.hud.borderTarget == 1 }
        if reduceMotion {
            w25.equal(hud.borderOpacity, 1, "opacity with Reduce motion after the agent acted again")
        } else {
            let turned = stepFade(steps: 1)
            // Assert: the fade turns around from where it is
            w25.isTrue(abs((turned.first ?? -1) - 0.75) < 1e-6, found: "opacity one step after the agent acted again: \(turned)", expected: "[0.75]: up from 0.5, not from 0")
        }
        report.record("W25", "a border on its way out stays on screen while it fades, and turns around from where it is when the agent acts again (at once with Reduce motion)", w25)
        finishFade()

        // Arrange
        var w9 = Expectation()
        let spokenBefore = spoken.count
        // Act: the turn has ended
        Session.busy(false)
        let waiting = reach { self.hud.lastActivity == .waiting && self.hud.borderTarget == 0 }
        // Assert
        w9.isTrue(waiting, found: "state \(String(describing: hud.lastActivity)), border wanted: \(hud.borderTarget)", expected: "waiting with the border not wanted")
        w9.equal(hud.actingLabel.isHidden, true, "plate hidden after the turn ended")
        w9.equal(hud.stateBadge.isHidden, false, "badge hidden after the turn ended")
        w9.equal(badgeName, "状態：待機中", "badge after the turn ended")
        if reduceMotion {
            w9.equal(hud.borderOpacity, 0, "opacity with Reduce motion, before any step of the clock")
        } else {
            spin(0.15)
            w9.equal(hud.borderOpacity, 1, "opacity while the clock stands")
            let steps = stepFade()
            w9.isTrue(zip(steps, [0.75, 0.5, 0.25, 0]).allSatisfy { abs($0 - $1) < 1e-6 }, found: "opacity after four steps of 0.05 s: \(steps)", expected: "[0.75, 0.5, 0.25, 0.0]")
        }
        w9.equal(bordersOnScreen, 0, "border windows on screen after the fade")
        report.record("W9", "the agent gives the Mac back: the border fades out in equal steps and leaves the screen, the badge takes the plate's place", w9)

        // W11, second half. Assert
        handoffSpoken.equal(Array(spoken[spokenBefore...]), [ActingRule.givesBackLine], "lines spoken when the agent gave the Mac back")
        report.record("W11", "VoiceOver hears who has the Mac: each takeover (at the start, after typing, after a cleared stop), the give-back, and a mode's own line when it takes the Mac away", handoffSpoken)

        // W20. Arrange: the agent gave the Mac back a moment ago, well inside the six seconds for
        // which acting is held between two performed steps
        var w20 = Expectation()
        let spokenBeforeOtherWork = spoken.count
        // Act: a new turn does other work (its tool call is newer than the last action on screen)
        Session.toolClass("other")
        Session.busy(true)
        let named = reach(within: 2) { self.badgeName == "状態：その他作業中" && !self.hud.stateBadge.isHidden }
        // Assert
        w20.isTrue(named, found: "state \(String(describing: hud.lastActivity)), badge \(badgeName), badge hidden: \(hud.stateBadge.isHidden)",
                   expected: "the badge その他作業中: other work after a wait is not acting")
        w20.equal(hud.borderTarget, 0, "border wanted during other work after a wait")
        w20.equal(hud.actingLabel.isHidden, true, "plate hidden during other work after a wait")
        w20.equal(Array(spoken[spokenBeforeOtherWork...]), [], "lines spoken during other work after a wait")
        report.record("W20", "after the agent gave the Mac back, other work is not shown or spoken as acting", w20)
        Session.busy(false)
        reach { self.hud.lastActivity == .waiting }

        waitingPixels()
    }
}
