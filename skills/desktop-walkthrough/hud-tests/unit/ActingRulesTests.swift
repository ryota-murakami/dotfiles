// Unit tests of hud/ActingRules.swift: the state ring's arc and words (U8, U19, U30 to U33), the end
// of the bar (U9, U10), and what shows and what is said while the walkthrough acts (U18, U20, U21).
// Each test is named by what the user sees and compares with hard-coded values. U1 to U7 held the
// dots and the band of light of the acting label ("Claude using Mac"); they went with the label.
import Foundation

/// U8, U30 and U33: how Claude's arc turns and how the ring's words grow and fold.
func ringTimingTests(_ report: TestReport) {
    report.test("U30", "Claude's arc goes once around the stop every 1.1 seconds, clockwise from the top") { expect in
        // Arrange
        let moments = [0.0, 0.275, 0.55, 0.825, 1.1, 1.375]
        // Act
        let angles = moments.map { RingTiming.arcAngle(elapsed: $0) }
        // Assert
        expect.equal(angles, [0, 90, 180, 270, 0, 90], "degrees from the top at 0, 0.275, 0.55, 0.825, 1.1 and 1.375 s")
    }

    report.test("U8", "the arc stands still under Reduce motion and when its setting is off") { expect in
        // Arrange
        let cases: [(settingOn: Bool, reduceMotion: Bool)] = [(true, true), (false, false), (true, false)]
        // Act
        let spins = cases.map { RingTiming.spins(settingOn: $0.settingOn, reduceMotion: $0.reduceMotion) }
        // Assert
        expect.equal(spins, [false, false, true], "turns with Reduce motion, with the setting off, with neither")
    }

    report.test("U33", "the words grow out in 0.3 seconds, fold from wherever they are, and show or fold at once under Reduce motion") { expect in
        // Arrange
        let moments = [0.0, 0.15, 0.3, 0.6]
        // Act
        let growing = moments.map { RingTiming.revealProgress(from: 0, showing: true, elapsed: $0, animates: true) }
        let foldingFromHalfway = RingTiming.revealProgress(from: 0.5, showing: false, elapsed: 0.15, animates: true)
        let showingAtOnce = RingTiming.revealProgress(from: 0, showing: true, elapsed: 0, animates: false)
        let foldingAtOnce = RingTiming.revealProgress(from: 1, showing: false, elapsed: 0, animates: false)
        let shares = [0.0, 0.5, 1.0].map { RingTiming.revealedShare(progress: $0) }
        // Assert
        expect.equal(growing, [0, 0.5, 1, 1], "how far out at 0, 0.15, 0.3 and 0.6 s")
        expect.equal(foldingFromHalfway, 0, "how far out 0.15 s after words halfway out were asked to fold")
        expect.equal([showingAtOnce, foldingAtOnce], [1, 0], "how far out at once under Reduce motion, showing and folding")
        expect.equal(shares, [0, 0.875, 1], "share of the plate drawn halfway and all the way out (an ease out)")
    }
}

/// U9 and U10: the end of the bar keeps one width, and the words never reach past the status line.
func barEndTests(_ report: TestReport) {
    report.test("U9", "the words stay in the ring when they would reach past the start of the status line") { expect in
        // Arrange
        let statusStart = 38.0
        // Act
        let fromTheStart = BarEnd.wordsFit(wordsMinX: 38, statusMinX: statusStart)
        let pastTheStart = BarEnd.wordsFit(wordsMinX: 37.5, statusMinX: statusStart)
        let plate = BarEnd.wordsWidth(textWidth: 150.2)
        // Assert
        expect.equal([fromTheStart, pastTheStart], [true, false], "room for words starting at the status line, and half a point before it")
        expect.near(plate, 175, within: 1e-9, "plate for words of 150.2 pt (rounded up, 12 pt of room on either side)")
    }

    report.test("U10", "the end of the bar is 141 points in every state, 169 with the hand button, and its controls shrink on a thin bar") { expect in
        // Arrange
        let heights = [60.0, 34, 22]
        // Act
        let end = BarEnd.width(askShown: false)
        let withTheHand = BarEnd.width(askShown: true)
        let rings = heights.map { BarEnd.ringDiameter(barHeight: $0) }
        let buttons = heights.map { BarEnd.buttonHeight(barHeight: $0) }
        // Assert
        expect.near(end, 141, within: 1e-9, "end of the bar: three buttons, the divider, the ring, the resize handle")
        expect.near(withTheHand, 169, within: 1e-9, "end of the bar with the hand button")
        expect.equal(rings, [28, 28, 16], "the ring's diameter on bars of 60, 34 and 22 pt")
        expect.equal(buttons, [26, 26, 18], "the buttons' height on bars of 60, 34 and 22 pt (never under the 18 of a symbol's image)")
    }
}

/// U18 to U21 and U31, U32: every cue agrees about who has the Mac, and the ring's words say it.
func actingRuleTests(_ report: TestReport) {
    report.test("U18", "neither the border nor the acting words show while the user types in the Mirror") { expect in
        // Arrange
        let acting = true
        // Act
        let borderWhileTyping = ActingRule.showsBorder(performing: acting, typing: true, hudHidden: false, settingOn: true)
        let border = ActingRule.showsBorder(performing: acting, typing: false, hudHidden: false, settingOn: true)
        let borderWhileHidden = ActingRule.showsBorder(performing: acting, typing: false, hudHidden: true, settingOn: true)
        let borderSwitchedOff = ActingRule.showsBorder(performing: acting, typing: false, hudHidden: false, settingOn: false)
        let wordsWhileTyping = ActingRule.showsWords(sinceChange: 1, hovered: false, performing: acting, typing: true, fits: true, underNotch: false)
        let words = ActingRule.showsWords(sinceChange: 1, hovered: false, performing: acting, typing: false, fits: true, underNotch: false)
        let stoppedWordsWhileTyping = ActingRule.showsWords(sinceChange: 1, hovered: false, performing: false, typing: true, fits: true, underNotch: false)
        let handoffs = [ActingRule.handoff(performing: true, typing: false), ActingRule.handoff(performing: true, typing: true),
                        ActingRule.handoff(performing: false, typing: false)]
        // Assert
        expect.equal([borderWhileTyping, border, borderWhileHidden, borderSwitchedOff], [false, true, false, false],
                     "border while typing, acting, hidden, switched off")
        expect.equal([wordsWhileTyping, words, stoppedWordsWhileTyping], [false, true, true],
                     "words right after a change: acting while typing, acting, another state while typing")
        expect.equal(handoffs, [true, false, false], "the agent has the Mac while acting, while the user types, at rest")
    }

    report.test("U31", "the words are out for 5 seconds after a change and while the pointer rests on the ring, never without room or under the notch") { expect in
        // Arrange
        func shows(_ since: Double?, hovered: Bool = false, fits: Bool = true, underNotch: Bool = false) -> Bool {
            ActingRule.showsWords(sinceChange: since, hovered: hovered, performing: false, typing: false, fits: fits, underNotch: underNotch)
        }
        // Act
        let timeline = [0.0, 4.999, 5.0].map { shows($0) }
        let beforeAnyChange = shows(nil)
        let hoveredLater = shows(60, hovered: true)
        let onAReplacedClock = shows(-3)
        let withoutRoom = shows(1, hovered: true, fits: false)
        let underTheNotch = shows(1, hovered: true, underNotch: true)
        // Assert
        expect.equal(timeline, [true, true, false], "out 0, 4.999 and 5 s after the change")
        expect.equal([beforeAnyChange, hoveredLater, onAReplacedClock], [false, true, false],
                     "before any change, under the pointer a minute after it, after a change on a clock that was replaced since")
        expect.equal([withoutRoom, underTheNotch], [false, false], "without room, under the notch (under the pointer, right after a change)")
    }

    report.test("U32", "the words name each state, and under the pointer add what a click does where a click does something") { expect in
        // Arrange
        let states: [Activity] = [.performing, .stopped, .waiting, .skill, .other]
        // Act
        let words = states.map { RingLook.words($0) }
        let underThePointer = states.map { RingLook.hoverWords($0) ?? "nothing" }
        // Assert
        expect.equal(words, ["Claude が Mac を操作中", "停止しました", "待機中 — Mac はあなたの番です", "スキル更新中", "その他作業中"],
                     "words while acting, stopped, waiting, at skill work, at other work")
        expect.equal(underThePointer, ["クリックで停止", "クリックで解除", "nothing", "nothing", "nothing"],
                     "what the words add under the pointer, in the same states")
    }

    report.test("U19", "with Increase contrast the words are white") { expect in
        // Arrange
        let contrast = true
        // Act
        let white = RingLook.wordsColour(increaseContrast: contrast)
        let plain = RingLook.wordsColour(increaseContrast: false)
        // Assert
        expect.equal([white.red, white.green, white.blue], [255, 255, 255], "words' colour with Increase contrast")
        expect.equal([plain.red, plain.green, plain.blue], [233, 236, 245], "words' colour without it")
    }

    report.test("U20", "the words fold when any part of them lies under the notch or within 10 points of it, and show below it") { expect in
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
