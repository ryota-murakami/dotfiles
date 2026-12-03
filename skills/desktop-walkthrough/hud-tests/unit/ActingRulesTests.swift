// Unit tests of hud/ActingRules.swift: the label's dots and band (U1 to U8), the end of the bar
// (U9, U10), what shows and what is said while the walkthrough acts (U18 to U21), and which state
// the bar shows between two stretches of a walkthrough (U71 to U77).
// Each test is named by what the user sees and compares with hard-coded values.
import Foundation

/// U1 to U8: how the acting label's dots and light run.
func actingTimingTests(_ report: TestReport) {
    report.test("U1", "the acting label starts with no dots and gains one every 0.4 seconds up to three") { expect in
        // Arrange
        let moments = [0.0, 0.4, 0.8, 1.2]
        // Act
        let dots = moments.map { ActingTiming.dotCount(elapsed: $0) }
        // Assert
        expect.equal(dots, [0, 1, 2, 3], "dots at 0, 0.4, 0.8 and 1.2 s")
    }

    report.test("U2", "the dots start over after the third") { expect in
        // Arrange
        let moments = [1.6, 2.0]
        // Act
        let dots = moments.map { ActingTiming.dotCount(elapsed: $0) }
        // Assert
        expect.equal(dots, [0, 1], "dots at 1.6 and 2.0 s")
    }

    report.test("U3", "a dot does not show before its 0.4 seconds are up, and shows when they are") { expect in
        // Arrange
        let moments = [0.39, 0.79, 1.199, 1.2]
        // Act
        let dots = moments.map { ActingTiming.dotCount(elapsed: $0) }
        // Assert
        expect.equal(dots, [0, 1, 2, 3], "dots at 0.39, 0.79, 1.199 and 1.2 s")
    }

    report.test("U4", "the light enters before the first letter and is at the middle halfway through a pass") { expect in
        // Arrange
        let start = 0.0, halfway = 0.6
        // Act
        let entering = ActingTiming.bandCentre(elapsed: start)
        let middle = ActingTiming.bandCentre(elapsed: halfway)
        // Assert
        expect.near(entering ?? .nan, -0.21, within: 1e-9, "band centre at 0 s")
        expect.near(middle ?? .nan, 0.5, within: 1e-9, "band centre at 0.6 s")
    }

    report.test("U5", "nothing is lit between two passes") { expect in
        // Arrange
        let afterThePass = 1.2, beforeTheNext = 2.19, resting = 1.7
        // Act
        let first = ActingTiming.bandCentre(elapsed: afterThePass)
        let second = ActingTiming.bandCentre(elapsed: beforeTheNext)
        let light = ActingTiming.light(at: 0.5, elapsed: resting)
        // Assert
        expect.isTrue(first == nil, found: "band centre at 1.2 s: \(String(describing: first))", expected: "nil")
        expect.isTrue(second == nil, found: "band centre at 2.19 s: \(String(describing: second))", expected: "nil")
        expect.near(light, 0, within: 1e-9, "light on the middle letter at 1.7 s")
    }

    report.test("U6", "a new pass starts every 2.2 seconds") { expect in
        // Arrange
        let secondStart = 2.2, secondHalfway = 2.8
        // Act
        let entering = ActingTiming.bandCentre(elapsed: secondStart)
        let middle = ActingTiming.bandCentre(elapsed: secondHalfway)
        // Assert
        expect.near(entering ?? .nan, -0.21, within: 1e-9, "band centre at 2.2 s")
        expect.near(middle ?? .nan, 0.5, within: 1e-9, "band centre at 2.8 s")
    }

    report.test("U7", "a letter under the middle of the band is fully lit and one 0.21 of the label away is not") { expect in
        // Arrange
        let halfway = 0.6
        // Act
        let under = ActingTiming.light(at: 0.5, elapsed: halfway)
        let away = ActingTiming.light(at: 0.71, elapsed: halfway)
        let between = ActingTiming.light(at: 0.605, elapsed: halfway)
        // Assert
        expect.near(under, 1, within: 1e-9, "light at 0.5")
        expect.near(away, 0, within: 1e-9, "light at 0.71")
        expect.near(between, 0.5, within: 1e-9, "light at 0.605")
    }

    report.test("U8", "the label stands still under Reduce motion and when its setting is off") { expect in
        // Arrange
        let cases: [(settingOn: Bool, reduceMotion: Bool)] = [(true, true), (false, false), (true, false)]
        // Act
        let animates = cases.map { ActingTiming.animates(settingOn: $0.settingOn, reduceMotion: $0.reduceMotion) }
        // Assert
        expect.equal(animates, [false, false, true], "animates with Reduce motion, with the setting off, with neither")
    }
}

/// U9 and U10: the end of the bar keeps one width, and a narrow bar leaves the label out.
func trailingSlotTests(_ report: TestReport) {
    report.test("U9", "the label is left out when the status line would get under 200 points") { expect in
        // Arrange
        let plate = 145.0
        // Act
        let atTheLimit = TrailingSlot.labelFits(barWidth: 734, plateWidth: plate)
        let onePointLess = TrailingSlot.labelFits(barWidth: 733, plateWidth: plate)
        // Assert
        expect.equal(atTheLimit, true, "fits on a bar of 734 pt")
        expect.equal(onePointLess, false, "fits on a bar of 733 pt")
    }

    report.test("U10", "the end of the bar has one width whatever the state") { expect in
        // Arrange
        let textWidth = 124.28
        // Act
        let plate = TrailingSlot.plateWidth(textWidth: textWidth)
        let withLabel = TrailingSlot.width(plateWidth: 145, labelFits: true)
        let withoutLabel = TrailingSlot.width(plateWidth: 145, labelFits: false)
        let shortPlate = TrailingSlot.width(plateWidth: 30, labelFits: true)
        // Assert
        expect.near(plate, 145, within: 1e-9, "plate for a text of 124.28 pt")
        expect.near(withLabel, 241, within: 1e-9, "slot with the label")
        expect.near(withoutLabel, 132, within: 1e-9, "slot without the label")
        expect.near(shortPlate, 132, within: 1e-9, "slot with a plate of 30 pt")
    }
}

/// U18 to U21: every cue agrees about who has the Mac.
func actingRuleTests(_ report: TestReport) {
    report.test("U18", "neither the border nor the label shows while the user types in the Mirror") { expect in
        // Arrange
        let acting = true
        // Act
        let borderWhileTyping = ActingRule.showsBorder(performing: acting, typing: true, hudHidden: false, settingOn: true)
        let border = ActingRule.showsBorder(performing: acting, typing: false, hudHidden: false, settingOn: true)
        let borderWhileHidden = ActingRule.showsBorder(performing: acting, typing: false, hudHidden: true, settingOn: true)
        let borderSwitchedOff = ActingRule.showsBorder(performing: acting, typing: false, hudHidden: false, settingOn: false)
        let labelWhileTyping = ActingRule.showsLabel(performing: acting, typing: true, fits: true, underNotch: false)
        let label = ActingRule.showsLabel(performing: acting, typing: false, fits: true, underNotch: false)
        let labelWithoutRoom = ActingRule.showsLabel(performing: acting, typing: false, fits: false, underNotch: false)
        let labelUnderNotch = ActingRule.showsLabel(performing: acting, typing: false, fits: true, underNotch: true)
        let labelAtRest = ActingRule.showsLabel(performing: false, typing: false, fits: true, underNotch: false)
        let handoffs = [ActingRule.handoff(performing: true, typing: false), ActingRule.handoff(performing: true, typing: true),
                        ActingRule.handoff(performing: false, typing: false)]
        // Assert
        expect.equal([borderWhileTyping, border, borderWhileHidden, borderSwitchedOff], [false, true, false, false],
                     "border while typing, acting, hidden, switched off")
        expect.equal([labelWhileTyping, label, labelWithoutRoom, labelUnderNotch, labelAtRest], [false, true, false, false, false],
                     "label while typing, acting, without room, under the notch, at rest")
        expect.equal(handoffs, [true, false, false], "the agent has the Mac while acting, while the user types, at rest")
    }

    report.test("U19", "with Increase contrast the label is white at rest") { expect in
        // Arrange
        let contrast = true
        // Act
        let white = ActingTiming.restingColour(increaseContrast: contrast)
        let dim = ActingTiming.restingColour(increaseContrast: false)
        // Assert
        expect.equal([white.red, white.green, white.blue], [255, 255, 255], "resting colour with Increase contrast")
        expect.equal([dim.red, dim.green, dim.blue], [150, 159, 180], "resting colour without it")
    }

    report.test("U20", "the plate hides when any part of it lies under the notch or within 10 points of it, and shows below it") { expect in
        // Arrange
        let notch = CGRect(x: 771.5, y: 1085, width: 185, height: 32)
        func under(x: Double, y: Double) -> Bool {
            ActingRule.underNotch(plate: CGRect(x: x, y: y, width: 145, height: 36), notch: notch, margin: 10)
        }
        // Act
        let endsAtTheMargin = under(x: 616.5, y: 1081)
        let reachesIntoTheMargin = under(x: 617, y: 1081)
        let startsAtTheMargin = under(x: 966.5, y: 1081)
        let startsInTheMargin = under(x: 966, y: 1081)
        let inside = under(x: 800, y: 1081)
        let below = under(x: 800, y: 1000)
        // Assert
        expect.equal([endsAtTheMargin, reachesIntoTheMargin, startsAtTheMargin, startsInTheMargin, inside, below],
                     [false, true, false, true, true, false],
                     "under the notch: ending at the margin, reaching into it, starting at it, starting in it, inside, below it")
    }

    report.test("U21", "VoiceOver hears one line per change: the handoff each way, and the takeover first when typing ends while the agent acts") { expect in
        // Arrange
        let typing = "入力中のため、エージェントの画面操作は待機しています", narration = "Safari を開きます"
        let cases: [(before: Bool, after: Bool, modeLine: String?)] = [
            (false, true, nil), (true, false, nil), (true, true, nil), (false, false, nil),
            (true, false, typing), (false, true, narration), (false, true, ""), (false, false, typing), (false, false, ""),
        ]
        // Act
        let lines = cases.map { ActingRule.spokenLine(before: $0.before, after: $0.after, modeLine: $0.modeLine) ?? "nothing" }
        // Assert
        expect.equal(lines, [
            "Claude が Mac を操作します", "Claude の操作が終わりました", "nothing", "nothing",
            "入力中のため、エージェントの画面操作は待機しています", "Claude が Mac を操作します。Safari を開きます", "Claude が Mac を操作します",
            "入力中のため、エージェントの画面操作は待機しています", "nothing",
        ], "lines for: taking, giving back, no change while acting, no change at rest; typing takes the Mac away, typing ends while acting (with and without a status line), a mode changes at rest (with and without a line)")
    }
}

/// U71 to U77: between two stretches of a walkthrough the bar says Claude is preparing, not
/// その他作業中, and nowhere else.
func activityRuleTests(_ report: TestReport) {
    /// The moment of the last dw action in every test below.
    let actedAt = Date(timeIntervalSinceReferenceDate: 0)

    // Value: protects=other work 6 s after a dw action shows "Claude preparing" instead of ⚙ その他作業中;
    //   fails_when=the bar falls back to その他作業中, or keeps saying Claude using Mac, once the hold ends;
    //   no_claim=that the HUD calls the rule (W29 does)
    report.test("U71", "the bar says Claude preparing once the six-second hold after a dw action ends") { expect in
        // Arrange
        let now = actedAt.addingTimeInterval(6.0)
        // Act
        let step = ActivityRule.step(raw: .other, lastPerformingAt: actedAt, now: now, bridge: true)
        // Assert
        expect.equal(step.shown, .preparing, "state 6.0 s after a dw action")
        expect.equal(step.lastPerformingAt, actedAt, "the dw action is kept")
    }

    // Value: protects=the hold after a dw action is as before: Claude using Mac, the border and 停止 stay for 6 s;
    //   fails_when=the preparing state cuts the hold short, for other work or for a skill edit;
    //   no_claim=none beyond protects
    report.test("U72", "the bar still says Claude using Mac within six seconds of a dw action") { expect in
        // Arrange
        let now = actedAt.addingTimeInterval(5.9)
        // Act
        let other = ActivityRule.step(raw: .other, lastPerformingAt: actedAt, now: now, bridge: true).shown
        let skill = ActivityRule.step(raw: .skill, lastPerformingAt: actedAt, now: now, bridge: true).shown
        let acting = ActivityRule.step(raw: .performing, lastPerformingAt: actedAt, now: now, bridge: true)
        // Assert
        expect.equal([other, skill], [.performing, .performing], "other work and a skill edit 5.9 s after a dw action")
        expect.equal(acting.shown, .performing, "a dw action")
        expect.equal(acting.lastPerformingAt, now, "a dw action is remembered at its own moment")
    }

    // Value: protects=work with no dw action since the last wait or stop still says ⚙ その他作業中;
    //   fails_when=plain work outside a walkthrough is shown as Claude preparing;
    //   no_claim=none beyond protects
    report.test("U73", "plain work with no dw action since the last wait still says その他作業中") { expect in
        // Arrange
        let now = actedAt.addingTimeInterval(60)
        // Act
        let step = ActivityRule.step(raw: .other, lastPerformingAt: nil, now: now, bridge: true)
        // Assert
        expect.equal(step.shown, .other, "state of other work with no dw action")
        expect.equal(step.lastPerformingAt, nil, "no dw action is made up")
    }

    // Value: protects=a skill edit in the middle of a walkthrough shows スキル更新中, and other work after it is
    //   Claude preparing again;
    //   fails_when=the skill edit forgets the dw action, so the next preparation reads その他作業中;
    //   no_claim=none beyond protects
    report.test("U74", "after a skill edit mid-walkthrough the bar goes back to Claude preparing") { expect in
        // Arrange
        let acted = ActivityRule.step(raw: .performing, lastPerformingAt: nil, now: actedAt, bridge: true)
        // Act
        let skill = ActivityRule.step(raw: .skill, lastPerformingAt: acted.lastPerformingAt, now: actedAt.addingTimeInterval(10), bridge: true)
        let other = ActivityRule.step(raw: .other, lastPerformingAt: skill.lastPerformingAt, now: actedAt.addingTimeInterval(20), bridge: true)
        // Assert
        expect.equal([acted.shown, skill.shown, other.shown], [.performing, .skill, .preparing],
                     "a dw action, a skill edit 10 s later, other work 20 s later")
    }

    // Value: protects=a wait (待機中) or a stop ends the stretch: other work after either says ⚙ その他作業中;
    //   fails_when=the dw action survives a wait or a stop, so the next turn's plain work reads Claude preparing;
    //   no_claim=that the bridge reports the end of a turn as a wait (the bridge's own tests do)
    report.test("U75", "a wait or a stop ends the walkthrough stretch: plain work after it says その他作業中") { expect in
        // Arrange
        let later = actedAt.addingTimeInterval(30), after = actedAt.addingTimeInterval(40)
        // Act
        let waited = ActivityRule.step(raw: .waiting, lastPerformingAt: actedAt, now: later, bridge: true)
        let afterWait = ActivityRule.step(raw: .other, lastPerformingAt: waited.lastPerformingAt, now: after, bridge: true)
        let stopped = ActivityRule.step(raw: .stopped, lastPerformingAt: actedAt, now: later, bridge: true)
        let afterStop = ActivityRule.step(raw: .other, lastPerformingAt: stopped.lastPerformingAt, now: after, bridge: true)
        // Assert
        expect.equal([waited.shown, afterWait.shown], [.waiting, .other], "a wait, then other work")
        expect.equal([stopped.shown, afterStop.shown], [.stopped, .other], "a stop, then other work")
    }

    // Value: protects=without the bridge (no turns) the bar never says Claude preparing;
    //   fails_when=a HUD without the bridge says Claude preparing for ever after its first dw action;
    //   no_claim=none beyond protects
    report.test("U76", "without the bridge the bar never says Claude preparing") { expect in
        // Arrange
        let now = actedAt.addingTimeInterval(60)
        // Act
        let step = ActivityRule.step(raw: .other, lastPerformingAt: actedAt, now: now, bridge: false)
        // Assert
        expect.equal(step.shown, .other, "state of other work 60 s after a dw action, without the bridge")
    }

    // Value: protects=the preparing plate shows only while preparing, on a bar wide enough, away from the notch,
    //   and typing in the Mirror does not hide it;
    //   fails_when=any of the five rows is inverted;
    //   no_claim=which badge shows in its place (W31 reads that)
    report.test("U77", "the preparing plate shows only while preparing, on a bar wide enough, away from the notch") { expect in
        // Arrange
        let cases: [(preparing: Bool, fits: Bool, underNotch: Bool)] = [
            (true, true, false), (true, false, false), (true, true, true), (false, true, false), (false, false, true),
        ]
        // Act
        let shows = cases.map { ActingRule.showsPreparingLabel(preparing: $0.preparing, fits: $0.fits, underNotch: $0.underNotch) }
        // Assert
        expect.equal(shows, [true, false, false, false, false],
                     "plate while preparing with room, on a narrow bar, under the notch; at rest; at rest on a narrow bar under the notch")
    }
}
