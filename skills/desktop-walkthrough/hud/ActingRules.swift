// Rules of the acting UI as plain functions: how the state ring turns and when its words show, when
// the screen border shows, what VoiceOver hears, and how wide the end of the bar is.
// Foundation only: scripts/hud-unit compiles this file without the rest of the HUD (hud-tests/unit).
import Foundation

/// What the session is doing, as the state ring at the end of the bar shows it.
enum Activity: String {
    /// The walkthrough itself is acting (narrating, clicking, typing, selecting): the ring is the stop button.
    case performing
    /// The user pressed stop: the ring clears the stop.
    case stopped
    /// The turn has ended, or the agent waits for the user or for something it started.
    case waiting
    /// The agent is changing this skill (the HUD, `dw`, the hooks, the documents).
    case skill
    /// The agent is working on something else (reading, checking, preparing).
    case other
}

/// Timing of the state ring: Claude's arc running around the stop while the agent has the Mac, and
/// the words that grow out of the ring after a change of state.
///
/// Why it exists: a check must be able to ask "where is the arc 0.3 seconds in" or "are the words
/// still out 5 seconds after the change" without a screen or a clock. Read by {@link StateRing} and
/// {@link RingWords} for every drawing and by {@link ActingRule.showsWords}; U8 and U30 to U32 hold each value.
enum RingTiming {
    /// Seconds the arc takes to go once around the ring.
    static let turn = 1.1
    /// Seconds the words stay out after a change of state.
    static let wordsShown = 5.0
    /// Seconds the words take to grow out of the ring, and to fold back into it.
    static let reveal = 0.3

    /// Whole milliseconds of `seconds`, never negative.
    ///
    /// Why it exists: in floating point a rule written in seconds lands just beside its boundary
    /// (1.2 / 0.4 is just under 3). Every rule here counts in these whole numbers instead.
    ///
    /// @param seconds - A time in seconds; a negative one counts as 0.
    /// @returns The time in milliseconds, rounded to the nearest one.
    static func milliseconds(_ seconds: Double) -> Int {
        max(0, Int((seconds * 1000).rounded()))
    }

    /// Where the head of the arc is, in degrees clockwise from the top of the ring.
    ///
    /// Called by {@link StateRing} for every drawing while the arc turns.
    ///
    /// @param elapsed - Seconds since the arc appeared.
    /// @returns 0 up to (not including) 360: once around every {@link RingTiming.turn} seconds.
    static func arcAngle(elapsed: Double) -> Double {
        let period = milliseconds(turn)
        return Double(milliseconds(elapsed) % period) * 360 / Double(period)
    }

    /// True when the arc turns.
    ///
    /// The arc is the one repeating animation on the HUD, so two switches stop it: the setting
    /// `bar.shimmer`, and the system's "Reduce motion". A ring that stands still keeps its arc.
    ///
    /// @param settingOn - The value of the setting `bar.shimmer`.
    /// @param reduceMotion - The system's "Reduce motion" display setting.
    /// @returns False when either switch asks for a ring that stands still.
    static func spins(settingOn: Bool, reduceMotion: Bool) -> Bool {
        settingOn && !reduceMotion
    }

    /// How far the words are out, a moment after they were asked to show or to fold.
    ///
    /// They grow and fold at one steady pace, so words asked to fold halfway out fold from where
    /// they are. Called by {@link RingWords} for every drawing.
    ///
    /// @param from - How far out they were when asked, 0 (in the ring) to 1 (all out).
    /// @param showing - True when they were asked to show, false when asked to fold.
    /// @param elapsed - Seconds since they were asked.
    /// @param animates - False with "Reduce motion": they are out, or in, at once.
    /// @returns 0 to 1.
    static func revealProgress(from: Double, showing: Bool, elapsed: Double, animates: Bool) -> Double {
        guard animates else { return showing ? 1 : 0 }
        let step = Double(milliseconds(elapsed)) / Double(milliseconds(reveal))
        return showing ? min(1, from + step) : max(0, from - step)
    }

    /// Share of the words' plate that is drawn for a progress: fast at first, slowing to the end.
    ///
    /// @param progress - {@link RingTiming.revealProgress}.
    /// @returns 0 to 1, an ease out of the progress (1 − (1 − p)³).
    static func revealedShare(progress: Double) -> Double {
        let clamped = min(1, max(0, progress))
        return 1 - pow(1 - clamped, 3)
    }
}

/// What the state ring and its words say in each state, and their colours.
///
/// Why it exists: the ring, its words, the accessibility name and the checks must agree on one
/// wording per state. Read by {@link StateRing}, {@link RingWords} and {@link HUD.updateRingWords};
/// U32 and U33 hold the words and the colours.
enum RingLook {
    /// The red of the stop as sRGB bytes: the system's red in the dark appearance.
    static let red: (red: UInt8, green: UInt8, blue: UInt8) = (255, 69, 58)
    /// The stop's red under the pointer.
    static let hoverRed: (red: UInt8, green: UInt8, blue: UInt8) = (255, 105, 97)
    /// The stop's red while it is held.
    static let pressedRed: (red: UInt8, green: UInt8, blue: UInt8) = (214, 48, 40)
    /// Claude's orange: the arc fades in to it.
    static let claude: (red: UInt8, green: UInt8, blue: UInt8) = (217, 119, 87)
    /// The light orange at the arc's head.
    static let claudeLight: (red: UInt8, green: UInt8, blue: UInt8) = (255, 196, 170)
    /// The purple of skill work.
    static let purple: (red: UInt8, green: UInt8, blue: UInt8) = (191, 90, 242)
    /// The words' plate: the dark pill of the owner's reference capture.
    static let plate: (red: UInt8, green: UInt8, blue: UInt8) = (25, 31, 47)
    /// The words that say what a click on the ring does.
    static let hoverColour: (red: UInt8, green: UInt8, blue: UInt8) = (154, 163, 189)
    /// Opacity of the white rim around the words' plate: the strength of the bar's own outline, or a
    /// full line with "Increase contrast". Over a dark page the plate's shape is gone without it.
    static let rim: (plain: Double, increaseContrast: Double) = (0.14, 0.6)

    /// The words that grow out of the ring for a state.
    ///
    /// @param activity - The session's state.
    /// @returns One short line; the acting one names Claude and the Mac.
    static func words(_ activity: Activity) -> String {
        switch activity {
        case .performing: return "Claude が Mac を操作中"
        case .stopped: return "停止しました"
        case .waiting: return "待機中 — Mac はあなたの番です"
        case .skill: return "スキル更新中"
        case .other: return "その他作業中"
        }
    }

    /// What the words add while the pointer rests on the ring: what a click does.
    ///
    /// @param activity - The session's state.
    /// @returns The click's effect while the ring takes clicks (acting, stopped); nil otherwise.
    static func hoverWords(_ activity: Activity) -> String? {
        switch activity {
        case .performing: return "クリックで停止"
        case .stopped: return "クリックで解除"
        default: return nil
        }
    }

    /// The colour of the words.
    ///
    /// @param increaseContrast - The system's "Increase contrast" display setting.
    /// @returns The reference's near-white, or white with "Increase contrast".
    static func wordsColour(increaseContrast: Bool) -> (red: UInt8, green: UInt8, blue: UInt8) {
        increaseContrast ? (255, 255, 255) : (233, 236, 245)
    }
}

/// What shows, and what is said, while the walkthrough acts.
///
/// Why it exists: the screen border, the state ring and VoiceOver must agree about who has the
/// Mac, and each used to be decided where it was drawn. Asked by {@link HUD.updatePerformingBorder},
/// {@link HUD.applyActivity} and {@link HUD.updateRingWords}; U18, U20, U21 and U31 hold each rule.
enum ActingRule {
    /// What VoiceOver hears when the agent takes the Mac.
    static let takesLine = "Claude が Mac を操作します"
    /// What VoiceOver hears when the agent gives the Mac back.
    static let givesBackLine = "Claude の操作が終わりました"
    /// Points kept clear on either side of the display notch (the status line's hole uses it too).
    static let notchMargin = 10.0

    /// True when the user is told that the agent has the Mac.
    ///
    /// While the user types in the Mirror the status line says that the agent's screen actions
    /// wait, so no cue may say the opposite.
    ///
    /// @param performing - The session state is `.performing`.
    /// @param typing - The HUD's mode is `typing`.
    /// @returns True while the agent acts and the user is not typing.
    static func handoff(performing: Bool, typing: Bool) -> Bool {
        performing && !typing
    }

    /// True when the border around every screen is wanted.
    ///
    /// @param performing - The session state is `.performing`.
    /// @param typing - The HUD's mode is `typing`.
    /// @param hudHidden - The user has hidden the HUD with its shortcut.
    /// @param settingOn - The value of the setting `border.performing`.
    /// @returns True while the agent has the Mac, the HUD is in sight and the setting is on.
    static func showsBorder(performing: Bool, typing: Bool, hudHidden: Bool, settingOn: Bool) -> Bool {
        handoff(performing: performing, typing: typing) && !hudHidden && settingOn
    }

    /// True when the ring's words are out on the bar.
    ///
    /// They grow out of the ring for {@link RingTiming.wordsShown} seconds after each change of state
    /// and whenever the pointer rests on the ring. While the user types in the Mirror the acting
    /// words stay in: they would say the opposite of the status line.
    ///
    /// @param sinceChange - Seconds since the state last changed; nil before the first change.
    /// @param hovered - The pointer rests on the ring.
    /// @param performing - The session state is `.performing`.
    /// @param typing - The HUD's mode is `typing`.
    /// @param fits - The words have room on the bar ({@link BarEnd.wordsFit}).
    /// @param underNotch - The words would lie under the display notch ({@link ActingRule.underNotch}).
    /// @returns True while the words are wanted and have room in a place that can be read.
    static func showsWords(sinceChange: Double?, hovered: Bool, performing: Bool, typing: Bool, fits: Bool, underNotch: Bool) -> Bool {
        // A change on a clock that was replaced later reads as negative: no change since
        let recent = sinceChange.map { $0 >= 0 && RingTiming.milliseconds($0) < RingTiming.milliseconds(RingTiming.wordsShown) } ?? false
        return (recent || hovered) && !(performing && typing) && fits && !underNotch
    }

    /// True when a rectangle lies under the display notch widened by `margin` on its left and its right.
    ///
    /// Touching the widened notch is not under it: words that end where the margin begins show,
    /// and so do words on a bar below the notch. Called by {@link HUD.updateRingWords} with the
    /// words' place on screen.
    ///
    /// @param plate - The words' plate, in screen points.
    /// @param notch - The notch's rectangle, in screen points.
    /// @param margin - Points kept clear on either side of the notch.
    /// @returns True when any part of the plate is under the notch or within the margin beside it.
    static func underNotch(plate: CGRect, notch: CGRect, margin: Double) -> Bool {
        plate.intersects(notch.insetBy(dx: -margin, dy: 0))
    }

    /// The one line VoiceOver hears at a refresh: control of the Mac changing hands, a changed
    /// mode's own line, or both in one sentence.
    ///
    /// Why one line: two announcements in the same refresh talk over each other. A mode that takes
    /// the Mac away (the user types, the user stops the agent) says so in its own line, so the
    /// handoff's line is left out. A mode that gives it back (typing ended while the agent still
    /// acts) only brings the agent's status line, which does not say who has the Mac: the takeover
    /// is said first, because the agent's next key press may be a moment away.
    /// Called by {@link HUD.applyActivity} on every refresh tick.
    ///
    /// @param before - {@link ActingRule.handoff} at the previous refresh.
    /// @param after - {@link ActingRule.handoff} now.
    /// @param modeLine - The status line of a mode that changed in this refresh; nil when the mode did not change.
    /// @returns The line to announce, or nil when there is nothing to say.
    ///
    /// @example
    /// ```swift
    /// ActingRule.spokenLine(before: false, after: true, modeLine: "Safari を開きます")
    /// // "Claude が Mac を操作します。Safari を開きます"
    /// ```
    static func spokenLine(before: Bool, after: Bool, modeLine: String?) -> String? {
        let takes = !before && after
        // The mode did not change: only a change of hands is said
        guard let modeLine else {
            if takes { return takesLine }
            return before && !after ? givesBackLine : nil
        }
        // The mode changed and the agent takes the Mac: the takeover first, then the mode's line
        if takes { return modeLine.isEmpty ? takesLine : takesLine + "。" + modeLine }
        // The mode changed otherwise: its own line says what happened
        return modeLine.isEmpty ? nil : modeLine
    }
}

/// Widths at the trailing end of the bar: the panel buttons, the divider, the state ring and the
/// resize handle, and the room of the ring's words.
///
/// Why it exists: the end of the bar was 410 points (38-point buttons and a slot of 241 for the
/// acting label beside the stop button). Plate-less 26-point buttons and one ring make it 141, the
/// same in every state, so nothing left of it moves when the state changes. Read by
/// {@link HUD.buildStatusBar}, {@link HUD.setAskButton} and {@link HUD.layoutBarForHeight}; U9 and U10
/// hold the rules, and the acting check reads the real layout against them (W4, W10, W19, W21).
enum BarEnd {
    /// Width of a panel button (the hand, the book, the chat, the sliders): its largest height too.
    static let buttonWidth = 26.0
    /// Gap between two panel buttons.
    static let buttonGap = 2.0
    /// The panel buttons that always show; the hand shows only while a question is open.
    static let buttonCount = 3
    /// Room on either side of the divider.
    static let dividerMargin = 6.0
    /// Width of the divider.
    static let dividerWidth = 1.0
    /// Largest diameter of the ring.
    static let ring = 28.0
    /// Gap between the ring and the resize handle.
    static let ringMargin = 6.0
    /// Width of the resize handle at the bar's end.
    static let resizeWidth = 12.0
    /// Gap between the words' plate and the ring.
    static let wordsGap = 6.0
    /// Room of the words' plate on either side of its text.
    static let wordsInset = 12.0
    /// Point size of the words, semibold.
    static let typeSize = 13.0

    /// Width of the bar's end, from the first panel button's left edge to the bar's right edge.
    ///
    /// @param askShown - Whether the hand button shows (a question is open).
    /// @returns 141 points, or 169 with the hand button: the same in every state of the session.
    static func width(askShown: Bool) -> Double {
        let buttons = Double(buttonCount + (askShown ? 1 : 0))
        return buttons * buttonWidth + (buttons - 1) * buttonGap + 2 * dividerMargin + dividerWidth + ring + ringMargin + resizeWidth
    }

    /// Height of the panel buttons on a bar of a given height.
    ///
    /// @param barHeight - The bar's height, in points.
    /// @returns The button's width (a circle) on a bar of 30 points or more; 4 points less than the
    ///   bar below that, never under 18: the height of a 15-point symbol's image, and of a line of
    ///   13-point type (the ring's words, which are as high as the buttons).
    static func buttonHeight(barHeight: Double) -> Double {
        min(buttonWidth, max(18, barHeight - 4))
    }

    /// Diameter of the ring on a bar of a given height.
    ///
    /// @param barHeight - The bar's height, in points.
    /// @returns 28 on a bar of 34 points or more; 6 points less than the bar below that, never under 14.
    static func ringDiameter(barHeight: Double) -> Double {
        min(ring, max(14, barHeight - 6))
    }

    /// Width of the words' plate for a text of a given width.
    ///
    /// @param textWidth - Width of the words, in points.
    /// @returns The text rounded up to a whole point, and the plate's room on both sides.
    static func wordsWidth(textWidth: Double) -> Double {
        textWidth.rounded(.up) + 2 * wordsInset
    }

    /// True when the words have room: they grow over the panel buttons and the end of the status
    /// line, never past the status line's start.
    ///
    /// @param wordsMinX - Left edge of the words' plate, in the bar's points.
    /// @param statusMinX - Left edge of the status line, in the bar's points.
    /// @returns False on a bar too narrow for the words; they then stay in the ring.
    static func wordsFit(wordsMinX: Double, statusMinX: Double) -> Bool {
        wordsMinX >= statusMinX
    }
}
