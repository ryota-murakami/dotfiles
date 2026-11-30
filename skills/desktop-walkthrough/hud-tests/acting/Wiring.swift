// The W assertions of the acting check: wiring, layout and timing of the acting UI, read from the HUD's
// own objects along one timeline (phases A to H of the Testing Plan). No capture and no permission.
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
    var atRest: (divider: NSRect, status: NSRect, ring: NSRect, end: CGFloat)?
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
        return notChecked
    }

    // MARK: readings

    /// The border windows of the screens that are connected now.
    var borders: [NSPanel] { Array(hud.performingBorders.prefix(NSScreen.screens.count)) }
    /// How many border windows are on screen.
    var bordersOnScreen: Int { hud.performingBorders.filter { $0.isVisible }.count }
    /// The ring's name for assistive tools ("状態：待機中").
    var ringName: String { hud.ring.accessibilityLabel() ?? "" }
    /// Width of the bar's end, from the first panel button that shows to the bar's right edge, in points.
    var endWidth: CGFloat {
        let first = hud.askButton.isHidden ? hud.explainButton : hud.askButton
        return hud.box.bounds.maxX - first.frame.minX
    }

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

    /// True when the live ring's last drawing showed its arc at this angle (nil: no arc).
    func ringDrew(angle: Double?) -> Bool {
        guard let drawn = hud.ring.drawn else { return false }
        switch (drawn.angle, angle) {
        case (nil, nil): return true
        case let (found?, wanted?): return abs(found - wanted) < 1e-6
        default: return false
        }
    }

    /// The live ring's last drawing, in words for a failed line.
    var ringDrawing: String {
        guard let drawn = hud.ring.drawn else { return "no drawing yet" }
        return "\(drawn.look), arc at \(drawn.angle.map { String(format: "%.1f°", $0) } ?? "none")"
    }

    /// The next moment of the check's clock at which the arc's head is `degrees` clockwise from the
    /// top. The clock never goes back: the same angle, one or more turns later.
    func nextMoment(arcAt degrees: Double) -> TimeInterval {
        let start = hud.ring.arcStartedAt, turn = RingTiming.turn
        let phase = degrees / 360 * turn
        let turns = max(0, ((clock.now - start - phase) / turn).rounded(.up))
        return start + phase + turns * turn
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
        w1.equal(hud.ring.look, .state(.waiting), "the ring's look")
        w1.equal(hud.ring.takesClicks, false, "the ring takes clicks")
        w1.equal(hud.ringWords.wanted, false, "words out (the first state after launch is no change)")
        report.record("W1", "nothing says acting while the agent waits: no border, the ring shows the waiting symbol and takes no click, and no words after launch", w1)
        atRest = (hud.divider.frame, hud.label.frame, hud.ring.frame, endWidth)

        // W16. Arrange and act: the bridge names what a running turn does, before anything has acted
        var w16 = Expectation()
        w16.equal(ringName, "状態：待機中", "the ring's name with busy false")
        Session.toolClass("skill")
        Session.busy(true)
        reach { self.ringName == "状態：スキル更新中" }
        // Assert
        w16.equal(ringName, "状態：スキル更新中", "the ring's name with tool-class skill")
        w16.equal(hud.ringWords.words, "スキル更新中", "the words after the change to skill work")
        w16.equal(hud.ringWords.wanted, true, "words out after the change to skill work")
        Session.toolClass("other")
        reach { self.ringName == "状態：その他作業中" }
        w16.equal(ringName, "状態：その他作業中", "the ring's name with tool-class other")
        w16.equal(hud.ring.look, .state(.other), "the ring's look with tool-class other")
        w16.equal(hud.ringWords.words, "その他作業中", "the words after the change to other work")
        report.record("W16", "the ring names the state (待機中, スキル更新中, その他作業中), and each change brings its words out", w16)

        // W10, first half. Act: the narrowest bar, while nothing acts
        let narrowed = placeBar(x: home.minX, y: home.minY, width: 480)
        hud.box.layoutSubtreeIfNeeded()
        // Assert
        narrowBar.isTrue(narrowed, found: "bar \(hud.panel.frame.width) pt wide", expected: "480 pt after the request")
        narrowBar.equal(endWidth, 141, "end of a bar of 480 pt at rest")
        narrowBar.equal(hud.ringWords.wanted, true, "words out on a bar of 480 pt at rest")
        narrowBar.isTrue(hud.ringWords.frame.minX >= hud.label.frame.minX,
                         found: "the words start at \(hud.ringWords.frame.minX), the status line at \(hud.label.frame.minX)",
                         expected: "the words within the status line's start")
        placeBar(x: home.minX, y: home.minY, width: home.width)
        hud.box.layoutSubtreeIfNeeded()
    }

    // MARK: B, taking the Mac

    private func phaseTakingTheMac() {
        // Arrange: the clock stands still, so a fade cannot begin before the check steps it
        let spokenBefore = spoken.count
        // Act: dw has just acted on the screen
        Session.act()
        let acting = reach { self.hud.lastActivity == .performing && self.hud.ring.look == .acting(arc: true) }
        // Several of the HUD's fast ticks pass: what the refresh showed must still be there
        spin(0.15)
        hud.box.layoutSubtreeIfNeeded()

        // Assert
        var w2 = Expectation()
        w2.isTrue(acting, found: "state \(String(describing: hud.lastActivity)), ring \(hud.ring.look)", expected: "performing with the ring's arc")
        w2.equal(hud.borderTarget, 1, "border wanted")
        w2.equal(bordersOnScreen, NSScreen.screens.count, "border windows on screen (one per screen)")
        w2.equal(hud.ring.takesClicks, true, "the ring takes clicks (it is the stop)")
        w2.equal(hud.ringWords.words, "Claude が Mac を操作中", "the words")
        w2.equal(hud.ringWords.wanted, true, "words out")
        report.record("W2", "the agent takes the Mac: a border window on every screen, the ring is the stop with Claude's arc, and its words say so", w2)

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

        // W4. Assert: nothing on the bar moved
        var w4 = Expectation()
        if let atRest {
            w4.equal(hud.divider.frame, atRest.divider, "divider's frame while acting")
            w4.equal(hud.label.frame, atRest.status, "status line's frame while acting")
            w4.equal(hud.ring.frame, atRest.ring, "ring's frame while acting")
            w4.equal(atRest.end, 141, "end of the bar at rest")
        }
        w4.equal(endWidth, 141, "end of the bar while acting")
        w4.equal(hud.label.frame.width, 1000 - 191, "status line on a bar of 1000 pt (less 191 of fixed parts, the end of the bar among them)")
        report.record("W4", "nothing on the bar moves when the agent takes the Mac: its end is 141 points in every state", w4)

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
        w13.equal(hud.ring.spins, !reduceMotion, "the arc turns (Reduce motion is \(reduceMotion ? "on" : "off"))")
        w13.equal(hud.ringWords.animates, !reduceMotion, "the words grow and fold (Reduce motion is \(reduceMotion ? "on" : "off"))")
        let scale = max(1, Int((NSScreen.screens.first?.backingScaleFactor ?? 1).rounded(.up)))
        let glow = borderImage(0)?.pixel(64 * scale, 10 * scale).alpha ?? 0
        w13.equal(glow > 0, glowExpected, "the image has a glow 10 pt in (Reduce transparency is \(reduceTransparency ? "on" : "off"), Increase contrast is \(increaseContrast ? "on" : "off"))")
        w13.equal(hud.ring.increaseContrast, increaseContrast, "the ring in its Increase contrast form")
        w13.equal(hud.ringWords.increaseContrast, increaseContrast, "the words in their Increase contrast form")
        report.record("W13", "the border, the ring and its words follow Reduce motion, Reduce transparency and Increase contrast as this Mac has them", w13)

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

        // W14. Assert: a button for assistive tools, and the bar's own rule for the pointer
        var w14 = Expectation()
        w14.equal(hud.ring.isAccessibilityElement(), true, "the ring is an accessibility element")
        w14.equal(hud.ring.accessibilityRole(), .button, "role")
        w14.equal(hud.ring.accessibilityLabel(), "エージェントを停止（いま Claude が Mac を操作中）", "name")
        let ring = hud.screenRect(of: hud.ring), words = hud.screenRect(of: hud.ringWords)
        w14.equal(hud.barTakesPointer(at: NSPoint(x: ring.midX, y: ring.midY)), true, "the bar takes the pointer at the ring's centre")
        // The words' left end lies over the status line, where nothing takes a click
        w14.equal(hud.barTakesPointer(at: NSPoint(x: words.minX + 6, y: words.midY)), false, "the bar takes the pointer 6 pt inside the words' left end")
        let centre = hud.box.convert(NSPoint(x: hud.ringWords.frame.midX, y: hud.ringWords.frame.midY), to: hud.box.superview)
        let hit = hud.box.hitTest(centre)
        w14.isTrue(hit !== hud.ringWords, found: "the words answered a click at their centre", expected: "the view beneath them")
        report.record("W14", "the ring is a button for assistive tools and the bar takes a click on it; a click on its words goes to what lies beneath", w14)

        // W22. Arrange: the agent acted a moment ago. Act: its newest tool call is other work, newer
        // than that action, as when it reads or checks something between two performed steps
        var w22 = Expectation()
        let spokenBeforeThePause = spoken.count
        let wordsShownBeforeThePause = hud.ringWordsShownAt
        Session.toolClass("other")
        spin(0.7)
        // Assert: acting is held (six seconds past its last sign), so nothing blinks and nothing is said
        w22.equal(hud.lastActivity, .performing, "state during other work right after an action")
        w22.equal(hud.ring.look, .acting(arc: true), "the ring during the pause")
        w22.equal(hud.borderTarget, 1, "border wanted during the pause")
        w22.equal(hud.ringWordsShownAt, wordsShownBeforeThePause, "when the words last came out (again during the pause?)")
        w22.equal(Array(spoken[spokenBeforeThePause...]), [], "lines spoken during the pause")
        report.record("W22", "between two performed steps the agent's other work still shows as acting: no blink of the border or the arc, and no words again", w22)
        // The next step: dw acts again
        Session.act()
        spin(0.4)

        // W5. Act: the clock is set to moments at which the arc has turned a quarter further each
        // time; the HUD's fast timer asks the ring for a frame and the view draws it. Assert on what the live view drew
        var w5 = Expectation()
        for degrees in [90.0, 180, 270, 0] {
            clock.now = nextMoment(arcAt: degrees)
            let angle = reduceMotion ? 0 : degrees
            reach(within: 1) { self.ringDrew(angle: angle) }
            w5.isTrue(ringDrew(angle: angle), found: "drawn \(String(format: "%.3f", clock.now - hud.ring.arcStartedAt)) s after the arc appeared: \(ringDrawing)",
                      expected: "the arc at \(angle)°")
        }
        report.record("W5", "the live ring draws Claude's arc where the clock puts it, a quarter turn every 0.275 seconds (standing at the top with Reduce motion)", w5)

        // W6. Arrange: the words came out when the agent took the Mac. Act: the clock moves to just
        // before and to five seconds after that change
        var w6 = Expectation()
        if let shownAt = hud.ringWordsShownAt {
            clock.now = max(clock.now, shownAt + 4.9)
            spin(0.1)
            w6.equal(hud.ringWords.wanted, true, "words out 4.9 s after the change")
            clock.now = max(clock.now, shownAt + 5)
            reach(within: 1) { !self.hud.ringWords.wanted }
            w6.equal(hud.ringWords.wanted, false, "words out 5 s after the change")
            // They fold in 0.3 s (at once with Reduce motion), then leave the bar
            clock.now += reduceMotion ? 0 : RingTiming.reveal
            let folded = reach(within: 1) { self.hud.ringWords.isHidden }
            w6.isTrue(folded, found: "the words on the bar after folding: \(hud.ringWords.progress) out", expected: "hidden")
        } else {
            w6.isTrue(false, found: "no change of state was recorded", expected: "the moment the agent took the Mac")
        }
        report.record("W6", "the words stay out for 5 seconds after the agent takes the Mac, on the HUD's clock, then fold back into the ring", w6)

        // Written by the coverage audit of /gstack-ship.
        // Value: protects=hiding the HUD while the agent acts takes the screen border away at once and showing it
        //   again brings the border back in full at once, and the ring is not drawn while hidden;
        //   fails_when=the border fades when the HUD is hidden or shown (the change of hudHidden no longer reaches the
        //   fade's length), or the fast timer keeps asking a hidden ring for frames;
        //   why_new=U17 and U18 hold the two rules as plain functions; nothing hid the running HUD;
        //   seam=none;
        //   no_claim=the shortcut's keys (the scratch HUD registers none) and what the window server shows
        // W24. Arrange: the agent has the Mac, the border is fully shown, and the check's clock stands
        var w24 = Expectation()
        let drawnBeforeHiding = hud.ring.drawn?.at
        // Act: the user hides the HUD (the function its shortcut calls)
        hud.toggleHidden()
        // Assert: the border is gone at once, with no step of the clock
        w24.equal(hud.borderTarget, 0, "border wanted while the HUD is hidden")
        w24.equal(hud.borderOpacity, 0, "opacity the moment the HUD was hidden (the clock stands)")
        w24.equal(bordersOnScreen, 0, "border windows on screen while the HUD is hidden")
        // The clock moves on: a ring nobody can see is not drawn again
        clock.now += 0.4
        spin(0.2)
        w24.equal(hud.ring.drawn?.at, drawnBeforeHiding, "clock value of the ring's last drawing while the HUD is hidden (drawn again?)")
        // Act: the same shortcut brings the HUD back
        hud.toggleHidden()
        // Assert: the border is back in full at once, again with no step of the clock
        w24.equal(hud.borderTarget, 1, "border wanted after the HUD came back")
        w24.equal(hud.borderOpacity, 1, "opacity the moment the HUD came back (the clock stands)")
        w24.equal(bordersOnScreen, NSScreen.screens.count, "border windows on screen after the HUD came back")
        w24.equal(borders.map { Double($0.alphaValue) }, borders.map { _ in 1 }, "the windows' opacity after the HUD came back")
        report.record("W24", "hidden with its shortcut while the agent acts, the HUD takes the border away at once and brings it back at once, and draws no frame of the ring meanwhile", w24)
    }

    // MARK: C, settings

    private func phaseSettings() {
        // W8. Act: the arc's setting, changed the way the settings card changes it
        var w8 = Expectation()
        settings.set("bar.shimmer", 0)
        reach(within: 1) { !self.hud.ring.spins && self.ringDrew(angle: 0) }
        // Assert: the arc stands at the top, and no new drawing when the clock moves on
        w8.equal(hud.ring.spins, false, "the arc turns with the setting off")
        w8.isTrue(ringDrew(angle: 0), found: "drawn with the setting off: \(ringDrawing)", expected: "the arc at 0°")
        let drawnAt = hud.ring.drawn?.at
        clock.now += 0.4
        spin(0.2)
        w8.equal(hud.ring.drawn?.at, drawnAt, "clock value of the last drawing after the clock moved on (drawn again?)")
        // Act: back on
        settings.set("bar.shimmer", 1)
        reach(within: 1) { self.hud.ring.spins == !self.reduceMotion }
        clock.now = nextMoment(arcAt: 90)
        let angle = reduceMotion ? 0.0 : 90
        reach(within: 1) { self.ringDrew(angle: angle) }
        // Assert
        w8.equal(hud.ring.spins, !reduceMotion, "the arc turns with the setting on (Reduce motion is \(reduceMotion ? "on" : "off"))")
        w8.isTrue(ringDrew(angle: angle), found: "drawn after the setting came back: \(ringDrawing)", expected: "the arc at \(angle)°, where the clock puts it")
        // The setting's entry: with the border's two rows (the three rows of the acting UI sit
        // together, after the bar's own two), in the bar's section, a toggle that is on
        let ids = SettingsStore.registry.map { $0.id }
        let entry = SettingsStore.setting("bar.shimmer")
        let place = ids.firstIndex(of: "bar.shimmer") ?? -1
        w8.equal(Array(ids[max(0, place - 1)...min(ids.count - 1, place + 1)]), ["bar.opacity", "bar.shimmer", "border.performing"],
                 "the rows around bar.shimmer in the registry")
        w8.equal(entry?.title, "実演中は停止ボタンの周りのリングを回す", "title of bar.shimmer")
        w8.equal(entry?.section, "bar", "section of bar.shimmer")
        w8.equal(entry?.defaultValue, 1, "default of bar.shimmer")
        if let entry, case .toggle = entry.kind {} else { w8.isTrue(false, found: "bar.shimmer is not a toggle", expected: "a toggle") }
        report.record("W8", "the setting for the arc's motion stops it at once and starts it again, and sits with the border's settings, on by default", w8)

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
        let typing = reach { exists(typingPath) && self.hud.lastMode == "typing" && self.hud.ring.look == .acting(arc: false) }
        finishFade()
        let saidWhenTypingBegan = Array(spoken[spokenBefore...])
        let spokenBeforeTheEnd = spoken.count
        // The words are asked out, as a change of state does: the acting words must stay in
        hud.showRingWords()
        // Assert
        w7.isTrue(typing, found: "typing file: \(exists(typingPath)), mode \(hud.lastMode), ring \(hud.ring.look)",
                  expected: "the HUD's own typing file, the mode typing, the ring's stop without its arc")
        w7.equal(hud.borderTarget, 0, "border wanted while typing")
        w7.equal(bordersOnScreen, 0, "border windows on screen while typing")
        w7.equal(hud.ring.takesClicks, true, "the ring takes clicks while typing (the stop stays)")
        w7.equal(hud.ringWords.wanted, false, "the acting words out while typing, right after they were asked for")
        // Act: the draft is gone
        hud.input.stringValue = ""
        let back = reach { !exists(typingPath) && self.hud.lastMode == "running" && self.hud.ring.look == .acting(arc: true) && self.hud.borderTarget == 1 }
        finishFade()
        // Assert
        w7.isTrue(back, found: "typing file: \(exists(typingPath)), mode \(hud.lastMode), ring \(hud.ring.look), border wanted: \(hud.borderTarget)",
                  expected: "no typing file, the mode running, the arc and the border back")
        w7.equal(bordersOnScreen, NSScreen.screens.count, "border windows on screen after typing")
        report.record("W7", "while the user types in the Mirror neither the border, Claude's arc nor the acting words show, and the stop stays", w7)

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
        let endBefore = endWidth
        // Act: the stop switch goes on while the agent acts
        Session.stop(true)
        let stopped = reach { self.hud.lastActivity == .stopped && self.hud.ring.look == .stopped }
        finishFade()
        hud.box.layoutSubtreeIfNeeded()
        let saidWhenStopped = Array(spoken[spokenBefore...])
        let spokenBeforeTheEnd = spoken.count
        // Assert
        w15.isTrue(stopped, found: "state \(String(describing: hud.lastActivity)), ring \(hud.ring.look)", expected: "stopped with the ring that clears the stop")
        w15.equal(ringName, "停止を解除", "the ring's name while stopped")
        w15.equal(hud.ring.takesClicks, true, "the ring takes clicks while stopped")
        w15.equal(hud.ringWords.words, "停止しました", "the words after the stop")
        w15.equal(hud.borderTarget, 0, "border wanted while stopped")
        w15.equal(bordersOnScreen, 0, "border windows on screen while stopped")
        w15.equal(endWidth, endBefore, "end of the bar while stopped")
        // Act: the stop is cleared
        Session.stop(false)
        let back = reach { self.hud.lastActivity == .performing && self.hud.ring.look == .acting(arc: true) && self.hud.borderTarget == 1 }
        finishFade()
        // Assert
        w15.isTrue(back, found: "state \(String(describing: hud.lastActivity)), ring \(hud.ring.look), border wanted: \(hud.borderTarget)",
                   expected: "performing again with the arc and the border")
        w15.equal(ringName, "エージェントを停止（いま Claude が Mac を操作中）", "the ring's name after the stop was cleared")
        w15.equal(hud.ringWords.words, "Claude が Mac を操作中", "the words after the stop was cleared")
        report.record("W15", "stopped while acting: the ring clears the stop and its words say 停止しました, no border, and the end of the bar keeps its width", w15)

        // W11, in between. Assert: the stop speaks its own line; the cleared stop, with the agent
        // acting again, says the takeover first
        handoffSpoken.equal(saidWhenStopped, ["停止しました。ミラーの入力欄からメッセージを送ると再開します"], "lines spoken when the agent was stopped")
        handoffSpoken.equal(Array(spoken[spokenBeforeTheEnd...]), ["Claude が Mac を操作します。The acting check is running"],
                            "lines spoken when the stop was cleared and the agent acts again")

        // Written by the coverage audit of /gstack-ship.
        // Value: protects=after a stop is cleared, the agent's other work shows the ring's state and says no takeover:
        //   a stop ends the six seconds for which acting is held;
        //   fails_when=only a wait ends the hold, so a stop cleared during other work shows the border and the arc
        //   around the stop and tells VoiceOver that Claude took the Mac;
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
        let named = reach(within: 2) { self.ringName == "状態：その他作業中" }
        // Assert: a stop ends the hold, so the other work that follows it is not acting
        w23.isTrue(stoppedAgain, found: "state \(String(describing: hud.lastActivity))", expected: "stopped")
        w23.isTrue(named, found: "state \(String(describing: hud.lastActivity)), ring \(ringName)",
                   expected: "the ring その他作業中: other work after a cleared stop is not acting")
        w23.equal(hud.borderTarget, 0, "border wanted during other work after a cleared stop")
        w23.equal(hud.ring.takesClicks, false, "the ring takes clicks during other work after a cleared stop")
        w23.equal(Array(spoken[spokenBeforeTheStopCleared...]), ["The acting check is running"], "lines spoken when the stop was cleared during other work")
        report.record("W23", "a stop cleared while the agent does other work leaves the Mac with the user: the ring その他作業中, no border, no stop, no takeover said", w23)
        // The next step: dw acts again
        Session.act()
        reach { self.hud.lastActivity == .performing && self.hud.ring.look == .acting(arc: true) && self.hud.borderTarget == 1 }
        finishFade()
    }

    // MARK: F, the bar's size and place

    private func phaseBarSize() {
        // W10, second half. Act: the narrowest bar while the agent acts, with the words asked out
        let narrowed = placeBar(x: home.minX, y: home.minY, width: 480)
        hud.showRingWords()
        hud.box.layoutSubtreeIfNeeded()
        reach(within: 1) { self.hud.ringWords.wanted }
        // Assert
        narrowBar.isTrue(narrowed, found: "bar \(hud.panel.frame.width) pt wide", expected: "480 pt after the request")
        narrowBar.equal(endWidth, 141, "end of a bar of 480 pt while acting")
        narrowBar.equal(hud.ringWords.wanted, true, "words out on a bar of 480 pt while acting")
        narrowBar.isTrue(hud.ringWords.frame.minX >= hud.label.frame.minX,
                         found: "the words start at \(hud.ringWords.frame.minX), the status line at \(hud.label.frame.minX)",
                         expected: "the words within the status line's start")
        report.record("W10", "on the narrowest bar (480 points) the end keeps its 141 points and the words still have room, at rest and while acting", narrowBar)

        // W19. Act: every fixed part of the bar showing. The prompt button and the status icon are
        // shown through the HUD's own two functions, and read before the next refresh takes the
        // prompt button away again
        var w19 = Expectation()
        placeBar(x: home.minX, y: home.minY, width: home.width)
        hud.setAskButton(shown: true)
        hud.setStatusIcon("stop.circle.fill", tint: .labelColor)
        hud.box.layoutSubtreeIfNeeded()
        let end = endWidth, status = hud.label.frame.width
        hud.setAskButton(shown: false)
        hud.setStatusIcon(nil, tint: .labelColor)
        hud.box.layoutSubtreeIfNeeded()
        // Assert
        w19.equal(end, 169, "end of the bar with the hand button")
        w19.equal(status, 1000 - 249, "status line on a bar of 1000 pt with the hand button and the status icon (less 249 of fixed parts)")
        w19.equal(endWidth, 141, "end of the bar once the hand button is gone")
        report.record("W19", "with the hand button the end of the bar is 169 points, and the status line keeps the rest (751 of a bar of 1000)", w19)

        // W21. Act: the thinnest bar, set the way its edge handle sets it
        var w21 = Expectation()
        hud.resizeBarHeight(to: NSRect(x: home.minX, y: home.minY, width: home.width, height: 22))
        hud.box.layoutSubtreeIfNeeded()
        // Assert: the ring shrinks with the bar, and the words keep room for their line
        w21.equal(hud.panel.frame.height, 22, "bar height")
        w21.equal([hud.ring.frame.width, hud.ring.frame.height], [16, 16], "the ring's size on a bar of 22 pt")
        w21.equal(hud.ringWords.frame.height, 18, "the words' height on a bar of 22 pt")
        w21.equal(hud.explainButton.frame.height, 18, "a button's height on a bar of 22 pt (the height of its symbol's image)")
        w21.equal(endWidth, 141, "end of a bar of 22 pt")
        hud.resizeBarHeight(to: NSRect(x: home.minX, y: home.minY, width: home.width, height: home.height))
        hud.box.layoutSubtreeIfNeeded()
        w21.equal([hud.ring.frame.width, hud.ring.frame.height], [28, 28], "the ring's size back on a bar of 60 pt")
        w21.equal([hud.explainButton.frame.width, hud.explainButton.frame.height], [26, 26], "a button's size back on a bar of 60 pt (its plate a circle)")
        report.record("W21", "on the thinnest bar the ring shrinks to 16 points, the words and the buttons keep 18 points, and the end keeps its width; back at 60 points the buttons are 26-point circles", w21)

        // W26. Arrange: a ring whose arc stands still (its setting is off), drawn at the bar's usual
        // height. The clock then moves on, which by itself draws nothing (W8)
        var w26 = Expectation()
        settings.set("bar.shimmer", 0)
        reach(within: 1) { !self.hud.ring.spins }
        // Every drawing that is still owed is made and known to be made: the clock takes a small step
        // and the ring is asked for a drawing, which carries the clock's new value. After it nothing
        // draws the still ring
        clock.now += 0.01
        hud.ring.needsDisplay = true
        reach(within: 1) { self.hud.ring.drawn?.at == self.clock.now && self.ringDrew(angle: 0) }
        clock.now += 0.4
        spin(0.1)
        let drawnBeforeTheResize = hud.ring.drawn?.at
        // Act: the bar is made thin, the way its edge handle does it
        hud.resizeBarHeight(to: NSRect(x: home.minX, y: home.minY, width: home.width, height: 22))
        hud.box.layoutSubtreeIfNeeded()
        let drawnAgain = reach(within: 1) { self.hud.ring.drawn?.at == self.clock.now }
        // Assert: the ring was drawn for its new size, not stretched from its last drawing
        w26.equal(drawnBeforeTheResize == clock.now, false, "the last drawing before the resize is at the clock's present value")
        w26.equal(hud.ring.frame.height, 16, "the ring's height on a bar of 22 pt")
        w26.isTrue(drawnAgain, found: "last drawing at \(hud.ring.drawn?.at ?? -1) on a clock at \(clock.now)", expected: "a drawing after the ring's size changed")
        report.record("W26", "a ring that stands still is drawn again when the bar's height changes, not stretched from its last drawing", w26)
        // Back to the usual bar and the arc's motion
        hud.resizeBarHeight(to: NSRect(x: home.minX, y: home.minY, width: home.width, height: home.height))
        hud.box.layoutSubtreeIfNeeded()
        settings.set("bar.shimmer", 1)
        reach(within: 1) { self.hud.ring.spins == !self.reduceMotion }

        // W17. The notch, as this display has it. The words are asked out at each place, as a change
        // of state does
        var w17 = Expectation()
        placeBar(x: home.minX, y: home.minY, width: home.width)
        hud.showRingWords()
        reach(within: 1) { self.hud.ringWords.wanted }
        if let notch = hud.notchRect(), let screen = hud.panel.screen {
            let top = screen.frame.maxY - home.height
            // Act: the bar across the notch, so that the words lie under it (they end 52 pt before the bar's end)
            let underX = notch.midX + 52 + hud.ringWords.frame.width / 2 - home.width
            placeBar(x: underX, y: top, width: home.width)
            hud.showRingWords()
            reach(within: 1) { !self.hud.ringWords.wanted }
            // Assert
            w17.equal(hud.ringWords.wanted, false, "words out with the words under the notch")
            // Act: the bar across the notch, so that the status line crosses it and the words are clear
            let crossX = notch.minX - 138
            placeBar(x: crossX, y: top, width: home.width)
            hud.showRingWords()
            reach(within: 1) { self.hud.ringWords.wanted && self.hud.label.hole != nil }
            hud.box.layoutSubtreeIfNeeded()
            // Assert
            let text = hud.screenRect(of: hud.label)
            w17.equal(hud.ringWords.wanted, true, "words out with the words beside the notch")
            w17.equal(hud.label.hole?.width, notch.width + 20, "width of the status line's hole (the notch and 10 pt on either side)")
            w17.equal(hud.label.hole?.minX, notch.minX - 10 - text.minX, "left end of the status line's hole")
            // Act: the first place again, moved down below the notch
            placeBar(x: underX, y: top - 200, width: home.width)
            hud.showRingWords()
            reach(within: 1) { self.hud.ringWords.wanted && self.hud.label.hole == nil }
            // Assert
            w17.equal(hud.ringWords.wanted, true, "words out below the notch at the same place")
            w17.equal(hud.label.hole == nil, true, "the status line has no hole below the notch")
        } else {
            // Assert: a display without a notch
            w17.equal(hud.label.hole == nil, true, "the status line has no hole on a display without a notch")
            w17.equal(hud.ringWords.wanted, true, "words out on a display without a notch")
        }
        report.record("W17", "beside the display notch the status line keeps its hole and words under the notch stay in the ring; below it both are whole (no notch: no hole)", w17)

        // Back to the wide bar, clear of the notch, for the captures
        placeBar(x: home.minX, y: home.minY, width: home.width)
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
        w9.equal(hud.ring.look, .state(.waiting), "the ring's look after the turn ended")
        w9.equal(ringName, "状態：待機中", "the ring's name after the turn ended")
        w9.equal(hud.ringWords.words, "待機中 — Mac はあなたの番です", "the words after the turn ended")
        w9.equal(hud.ringWords.wanted, true, "words out after the turn ended")
        if reduceMotion {
            w9.equal(hud.borderOpacity, 0, "opacity with Reduce motion, before any step of the clock")
        } else {
            spin(0.15)
            w9.equal(hud.borderOpacity, 1, "opacity while the clock stands")
            let steps = stepFade()
            w9.isTrue(zip(steps, [0.75, 0.5, 0.25, 0]).allSatisfy { abs($0 - $1) < 1e-6 }, found: "opacity after four steps of 0.05 s: \(steps)", expected: "[0.75, 0.5, 0.25, 0.0]")
        }
        w9.equal(bordersOnScreen, 0, "border windows on screen after the fade")
        report.record("W9", "the agent gives the Mac back: the border fades out in equal steps and leaves the screen, and the ring's words say it is the user's turn", w9)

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
        let named = reach(within: 2) { self.ringName == "状態：その他作業中" }
        // Assert
        w20.isTrue(named, found: "state \(String(describing: hud.lastActivity)), ring \(ringName)",
                   expected: "the ring その他作業中: other work after a wait is not acting")
        w20.equal(hud.borderTarget, 0, "border wanted during other work after a wait")
        w20.equal(hud.ring.takesClicks, false, "the ring takes clicks during other work after a wait")
        w20.equal(Array(spoken[spokenBeforeOtherWork...]), [], "lines spoken during other work after a wait")
        report.record("W20", "after the agent gave the Mac back, other work is not shown or spoken as acting", w20)
        Session.busy(false)
        reach { self.hud.lastActivity == .waiting }

        waitingPixels()
    }
}
