// Phase I of the acting check: the preparing label between two stretches of a walkthrough (W29 to
// W33, and R7 in Captures.swift), read from the HUD's own objects. The hold after a dw action runs on
// the real clock ({@link ActivityRule.holdSeconds}), so this phase waits it out once, about 6 s.
import AppKit

extension ActingCheck {
    // MARK: I, preparing

    /// W29 to W33 and R7: the agent acts, then does other work past the hold, edits its skill,
    /// prepares again, and ends its turn.
    func phasePreparing() {
        // Arrange: a turn runs and dw acts; read where the acting plate and the divider are
        Session.busy(true)
        Session.act()
        reach { self.hud.lastActivity == .performing && !self.hud.actingLabel.isHidden }
        finishFade()
        hud.box.layoutSubtreeIfNeeded()
        let actingFrame = hud.actingLabel.frame, divider = hud.divider.frame
        let spokenBefore = spoken.count
        // Act: the newest tool call is other work, newer than that action, and the hold runs out on the real clock
        Session.toolClass("other")
        let preparing = reach(within: ActivityRule.holdSeconds + 3) { self.hud.lastActivity == .preparing && !self.hud.preparingLabel.isHidden }

        // W33. Value: protects=the live preparing label's dots and light run on the HUD's clock while it shows;
        //   fails_when=the preparing label stands still while the setting is on, or the timer does not advance it;
        //   no_claim=frame rate on a real display (the check holds the clock)
        // Act: the check's clock steps from the moment the preparing label appeared
        var w33 = Expectation()
        let appeared = hud.preparingLabel.shownAt
        for moment in [(at: 0.2, dots: 0), (at: 0.4, dots: 1), (at: 0.8, dots: 2)] {
            clock.now = appeared + moment.at
            let dots = reduceMotion ? ActingTiming.dotLimit : moment.dots
            reach(within: 1) { self.hud.preparingLabel.drawn?.dots == dots }
            // Assert
            w33.equal(hud.preparingLabel.drawn?.dots ?? -1, dots, "dots drawn \(moment.at) s after the preparing label appeared")
        }
        report.record("W33", "the live preparing label draws its dots one by one, 0.4 seconds each (three still dots with Reduce motion)", w33)

        // The border's fade out runs to its end before the layout and the screen are read
        finishFade()
        hud.box.layoutSubtreeIfNeeded()

        // W29. Value: protects=a dw action then other work past the hold shows Claude preparing with no border, no
        //   stop button and no badge;
        //   fails_when=the bar keeps acting, falls back to the badge, or leaves the border or 停止 up;
        //   no_claim=real dw commands (the session files stand in for them)
        // Assert
        var w29 = Expectation()
        w29.isTrue(preparing, found: "state \(String(describing: hud.lastActivity)), preparing plate hidden: \(hud.preparingLabel.isHidden)",
                   expected: "preparing, with its plate, within \(ActivityRule.holdSeconds + 3) s")
        w29.equal(hud.preparingLabel.isHidden, false, "preparing plate hidden")
        w29.equal(hud.actingLabel.isHidden, true, "acting plate hidden")
        w29.equal(hud.stopButton.isHidden, true, "stop button hidden")
        w29.equal(hud.stateBadge.isHidden, true, "badge hidden")
        w29.equal(hud.borderTarget, 0, "border wanted")
        w29.equal(bordersOnScreen, 0, "border windows on screen")
        report.record("W29", "a dw action then other work past the six-second hold shows Claude preparing and gives the Mac back: no border, no stop button, no badge", w29)

        // W30. Value: protects="Claude" stays in place from acting to preparing and the divider does not move;
        //   fails_when=the preparing plate or the divider jumps when the state changes;
        //   no_claim=how it looks on screen (R7 reads that)
        // Assert
        var w30 = Expectation()
        w30.near(Double(hud.preparingLabel.frame.minX), Double(actingFrame.minX), within: 0.5, "left end of the preparing plate against the acting plate's")
        w30.near(Double(hud.preparingLabel.frame.width), Double(hud.preparingLabel.plateWidth), within: 0.5, "preparing plate width in the layout")
        w30.equal(hud.divider.frame, divider, "divider while preparing against while acting")
        if let atRest { w30.equal(hud.divider.frame, atRest.divider, "divider while preparing against at rest") }
        report.record("W30", "Claude stays in place from acting to preparing: the plate starts where the acting plate started and the divider does not move", w30)

        // R7: what the screen shows while preparing
        preparingPixels()

        // W31. Value: protects=a bar too narrow for the preparing plate shows the badge その他作業中, and the plate
        //   comes back with the width;
        //   fails_when=the badge says 待機中, the slot is empty, or the plate does not come back;
        //   no_claim=the notch path (same rule input; the VM has no notch, U77 holds the rule)
        // Act: the bar is made too narrow for the plate while preparing
        var w31 = Expectation()
        let narrowed = placeBar(x: home.minX, y: home.minY, width: 700)
        reach(within: 1) { self.hud.preparingLabel.isHidden && !self.hud.stateBadge.isHidden }
        // Assert
        w31.isTrue(narrowed, found: "bar \(hud.panel.frame.width) pt wide", expected: "700 pt after the request")
        w31.equal(hud.preparingLabel.isHidden, true, "preparing plate hidden on a bar of 700 pt")
        w31.equal(hud.stateBadge.isHidden, false, "badge hidden on a bar of 700 pt")
        w31.equal(badgeName, "状態：その他作業中", "badge on a bar of 700 pt while preparing")
        // Act: the bar gets its width back
        placeBar(x: home.minX, y: home.minY, width: home.width)
        let back = reach(within: 1) { !self.hud.preparingLabel.isHidden && self.hud.stateBadge.isHidden }
        // Assert
        w31.isTrue(back, found: "preparing plate hidden: \(hud.preparingLabel.isHidden), badge hidden: \(hud.stateBadge.isHidden)",
                   expected: "the plate back and the badge hidden on a bar of \(home.width) pt")
        report.record("W31", "a bar too narrow for the plate shows the badge その他作業中 while preparing, never 待機中 or an empty slot, and the plate comes back with the width", w31)

        // W32. Value: protects=VoiceOver hears the give-back once when preparing begins and nothing after a skill
        //   edit, preparing again or the end of the turn;
        //   fails_when=no line, a second line or a takeover line is said;
        //   no_claim=real VoiceOver speech (the check holds the voice)
        // Assert: what was said when preparing began
        var w32 = Expectation()
        w32.equal(Array(spoken[spokenBefore...]), [ActingRule.givesBackLine], "lines spoken from acting to preparing")
        let spokenWhilePreparing = spoken.count
        // Act: a skill edit
        Session.toolClass("skill")
        let skill = reach { self.hud.lastActivity == .skill && self.badgeName == "状態：スキル更新中" && !self.hud.stateBadge.isHidden }
        // Assert
        w32.isTrue(skill, found: "state \(String(describing: hud.lastActivity)), badge \(badgeName), badge hidden: \(hud.stateBadge.isHidden)",
                   expected: "the badge スキル更新中 during a skill edit")
        w32.equal(hud.preparingLabel.isHidden, true, "preparing plate hidden during a skill edit")
        // Act: other work again, then the turn ends
        Session.toolClass("other")
        let again = reach { self.hud.lastActivity == .preparing && !self.hud.preparingLabel.isHidden }
        w32.isTrue(again, found: "state \(String(describing: hud.lastActivity)), preparing plate hidden: \(hud.preparingLabel.isHidden)",
                   expected: "Claude preparing again after the skill edit")
        Session.busy(false)
        let waiting = reach { self.hud.lastActivity == .waiting && self.badgeName == "状態：待機中" && !self.hud.stateBadge.isHidden }
        // Assert
        w32.isTrue(waiting, found: "state \(String(describing: hud.lastActivity)), badge \(badgeName)", expected: "the badge 待機中 after the turn ended")
        w32.equal(hud.preparingLabel.isHidden, true, "preparing plate hidden after the turn ended")
        w32.equal(Array(spoken[spokenWhilePreparing...]), [], "lines spoken from preparing to a skill edit, back to preparing, and to waiting")
        report.record("W32", "VoiceOver hears the give-back once when preparing begins, and nothing when a skill edit, preparing again or the end of the turn follows", w32)
    }
}
