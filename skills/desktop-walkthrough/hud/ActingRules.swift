// Rules of the acting UI as plain functions: how the acting label's light and dots run, when the
// screen border and the label show, what VoiceOver hears, and how wide the end of the bar is.
// Foundation only: scripts/hud-unit compiles this file without the rest of the HUD (hud-tests/unit).
import Foundation

/// Timing and colours of the acting label ("Claude using Mac" with dots and a band of light).
///
/// Why it exists: the numbers were measured from the owner's reference capture, and a check must be
/// able to ask "what shows 1.2 seconds in" without a screen or a clock. Read by {@link ActingLabel}
/// for every drawing; U1 to U8 and U19 in hud-tests/unit hold each value.
enum ActingTiming {
    /// The label's words; the dots follow them without a space.
    static let words = "Claude using Mac"
    /// Seconds from the start of one pass of the band to the start of the next.
    static let period = 2.2
    /// Seconds the band takes to cross the label; nothing is lit for the rest of the period.
    static let sweep = 1.2
    /// How far the band reaches to either side of its centre, as a fraction of the label's width.
    static let bandHalfWidth = 0.21
    /// Seconds each number of dots stays.
    static let dotStep = 0.4
    /// Most dots after the words; the label's width is always that of the words with all of them.
    static let dotLimit = 3

    /// The lit colour as sRGB bytes.
    static let litColour: (red: UInt8, green: UInt8, blue: UInt8) = (255, 255, 255)
    /// The plate's fill as sRGB bytes: the dark pill the reference's text sits on.
    static let plateColour: (red: UInt8, green: UInt8, blue: UInt8) = (25, 31, 47)

    /// Whole milliseconds of `elapsed` seconds, never negative.
    ///
    /// Why it exists: in floating point 1.2 / 0.4 is just under 3, so a rule written in seconds showed
    /// two dots at 1.2 s. Every rule below counts in these whole numbers instead.
    ///
    /// @param elapsed - Seconds since the label last went from hidden to shown.
    /// @returns The elapsed time in milliseconds, rounded to the nearest one.
    private static func milliseconds(_ elapsed: Double) -> Int {
        max(0, Int((elapsed * 1000).rounded()))
    }

    /// Dots after the words: 0, 1, 2, 3, 0, … one step every 0.4 s.
    ///
    /// Called by {@link ActingLabel} for every drawing while it animates.
    ///
    /// @param elapsed - Seconds since the label last went from hidden to shown.
    /// @returns The number of dots to draw, 0 to {@link ActingTiming.dotLimit}.
    static func dotCount(elapsed: Double) -> Int {
        let step = Int((dotStep * 1000).rounded())
        return (milliseconds(elapsed) / step) % (dotLimit + 1)
    }

    /// Centre of the band of light as a fraction of the label's width.
    ///
    /// The band enters from before the first letter (−0.21) and leaves after the last (1.21), so a
    /// pass begins and ends with nothing lit.
    ///
    /// @param elapsed - Seconds since the label last went from hidden to shown.
    /// @returns The centre while a pass runs; nil between two passes.
    static func bandCentre(elapsed: Double) -> Double? {
        let phase = milliseconds(elapsed) % Int((period * 1000).rounded())
        let sweepTime = Int((sweep * 1000).rounded())
        guard phase < sweepTime else { return nil }
        return -bandHalfWidth + (1 + 2 * bandHalfWidth) * Double(phase) / Double(sweepTime)
    }

    /// How lit a point of the label is: 1 under the middle of the band, falling in a straight line
    /// to 0 at {@link ActingTiming.bandHalfWidth} away from it.
    ///
    /// Called by {@link ActingLabel} once per character, with the character's horizontal centre.
    ///
    /// @param x - The point as a fraction of the label's width (0 is its left end).
    /// @param elapsed - Seconds since the label last went from hidden to shown.
    /// @returns 0 (the resting colour) to 1 (the lit colour).
    static func light(at x: Double, elapsed: Double) -> Double {
        guard let centre = bandCentre(elapsed: elapsed) else { return 0 }
        return max(0, 1 - abs(x - centre) / bandHalfWidth)
    }

    /// True when the light and the dots run.
    ///
    /// The motion is the one repeating animation on the HUD, so two switches stop it: the setting
    /// `bar.shimmer`, and the system's "Reduce motion".
    ///
    /// @param settingOn - The value of the setting `bar.shimmer`.
    /// @param reduceMotion - The system's "Reduce motion" display setting.
    /// @returns False when either switch asks for a label that stands still.
    static func animates(settingOn: Bool, reduceMotion: Bool) -> Bool {
        settingOn && !reduceMotion
    }

    /// The label's colour at rest as sRGB bytes.
    ///
    /// @param increaseContrast - The system's "Increase contrast" display setting.
    /// @returns The reference's dim blue-grey, or the lit colour with "Increase contrast": the
    ///   label is then white, the band cannot be seen, and the dots still run.
    static func restingColour(increaseContrast: Bool) -> (red: UInt8, green: UInt8, blue: UInt8) {
        increaseContrast ? litColour : (150, 159, 180)
    }
}

/// What shows, and what is said, while the walkthrough acts.
///
/// Why it exists: the screen border, the acting label and VoiceOver must agree about who has the
/// Mac, and each used to be decided where it was drawn. Asked by {@link HUD.updatePerformingBorder}
/// and {@link HUD.applyActivity} on every refresh tick; U18, U20 and U21 hold each rule.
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

    /// True when the plate and its label show on the bar.
    ///
    /// @param performing - The session state is `.performing`.
    /// @param typing - The HUD's mode is `typing`.
    /// @param fits - The bar is wide enough for the label ({@link TrailingSlot.labelFits}).
    /// @param underNotch - The plate lies under the display notch ({@link ActingRule.underNotch}).
    /// @returns True while the agent has the Mac and the plate has room in a place that can be read.
    static func showsLabel(performing: Bool, typing: Bool, fits: Bool, underNotch: Bool) -> Bool {
        handoff(performing: performing, typing: typing) && fits && !underNotch
    }

    /// True when the plate lies under the display notch widened by `margin` on its left and its right.
    ///
    /// Touching the widened notch is not under it: a plate that ends where the margin begins shows,
    /// and so does a plate on a bar below the notch. Called by {@link HUD.applyActivity} on every
    /// refresh tick with the plate's place on screen.
    ///
    /// @param plate - The plate's rectangle, in screen points.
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
    /// is said first, because the agent's next key press may be a moment away. A question that
    /// arrives in the same refresh is announced by its prompt and says that the agent waits for
    /// the user: the give-back's line is left out, so the question is not said over it.
    /// Called by {@link HUD.applyActivity} on every refresh tick.
    ///
    /// @param before - {@link ActingRule.handoff} at the previous refresh.
    /// @param after - {@link ActingRule.handoff} now.
    /// @param modeLine - The status line of a mode that changed in this refresh; nil when the mode did not change.
    /// @param questionArrives - A question's prompt announces itself in this same refresh ({@link HUD.updateAsk}).
    /// @returns The line to announce, or nil when there is nothing to say.
    ///
    /// @example
    /// ```swift
    /// ActingRule.spokenLine(before: false, after: true, modeLine: "Safari を開きます")
    /// // "Claude が Mac を操作します。Safari を開きます"
    /// ```
    static func spokenLine(before: Bool, after: Bool, modeLine: String?, questionArrives: Bool = false) -> String? {
        let takes = !before && after
        // The mode did not change: only a change of hands is said
        guard let modeLine else {
            if takes { return takesLine }
            // A question in this refresh already says that the agent waits for the user
            return before && !after && !questionArrives ? givesBackLine : nil
        }
        // The mode changed and the agent takes the Mac: the takeover first, then the mode's line
        if takes { return modeLine.isEmpty ? takesLine : takesLine + "。" + modeLine }
        // The mode changed otherwise: its own line says what happened
        return modeLine.isEmpty ? nil : modeLine
    }
}

/// Widths at the trailing end of the bar: the slot that holds the acting label with the stop
/// button, or the state badge.
///
/// Why it exists: the slot used to be 88 points wide for the stop button and 132 for the badge, so
/// the divider and the three icon buttons jumped by 44 points at every change of state. It now has
/// one width in every state. Read by {@link HUD.buildStatusBar} and {@link HUD.layoutBarForHeight};
/// U9 and U10 hold the rules, and the acting check reads the real layout against them (W4, W10).
enum TrailingSlot {
    /// Width of the stop button.
    static let stopWidth = 88.0
    /// Width of the state badge: its longest label fits.
    static let badgeWidth = 132.0
    /// Gap between the plate and the stop button.
    static let gap = 8.0
    /// Room of the plate on either side of its text.
    static let plateInset = 10.0
    /// Point size of the type in the slot: the state badge and the acting label, both semibold.
    static let typeSize = 13.0
    /// The bar's fixed parts with the prompt button and the status icon showing: the grip, the
    /// icon and its gaps, the four buttons and their gaps, the divider and the resize handle.
    static let fixedChrome = 293.0
    /// The least width the status line keeps, whatever else shows.
    static let minimumStatusWidth = 200.0

    /// Width of the plate for a text of a given width.
    ///
    /// @param textWidth - Width of the words with all their dots, in points.
    /// @returns The text rounded up to a whole point, and the plate's room on both sides.
    static func plateWidth(textWidth: Double) -> Double {
        textWidth.rounded(.up) + 2 * plateInset
    }

    /// True when the status line keeps its least width with the label on the bar.
    ///
    /// @param barWidth - Width of the bar, in points.
    /// @param plateWidth - Width of the plate ({@link TrailingSlot.plateWidth}).
    /// @returns False on a bar too narrow for the label; the label is then never shown.
    static func labelFits(barWidth: Double, plateWidth: Double) -> Bool {
        barWidth - fixedChrome - width(plateWidth: plateWidth, labelFits: true) >= minimumStatusWidth
    }

    /// Width of the slot, the same in every state of the session.
    ///
    /// @param plateWidth - Width of the plate ({@link TrailingSlot.plateWidth}).
    /// @param labelFits - Whether the bar has room for the label ({@link TrailingSlot.labelFits}).
    /// @returns The plate, the gap and the stop button, never less than the badge; the badge's
    ///   width when the label does not fit.
    static func width(plateWidth: Double, labelFits: Bool) -> Double {
        labelFits ? max(badgeWidth, plateWidth + gap + stopWidth) : badgeWidth
    }
}
