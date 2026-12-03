// The acting label of the Status bar: "Claude using Mac" with dots and a band of light, on a dark
// plate left of the stop button while the agent has the Mac; and the preparing label, the same plate
// reading "Claude preparing" while the agent prepares the next stretch of a walkthrough. This file uses only AppKit and the
// plain functions of ActingRules.swift, so scripts/hud-unit draws it off screen without the rest of
// the HUD (hud-tests/unit/ActingLabelRenderTests.swift).
import AppKit

/// The plate and its label: who has the Mac, said in words beside the control that takes it back;
/// or, with other words, that the agent prepares its next stretch while the Mac is the user's.
///
/// Why it exists: a thin line around the screen alone did not read as "Claude is operating" at a
/// glance. The plate carries the label's contrast itself, because the bar behind it is translucent
/// (over a white page its background is mid-grey, and the label's resting colour would be 2.2:1).
/// The HUD has two: {@link ActingLabel.acting} while the agent has the Mac, and
/// {@link ActingLabel.preparing} between two stretches of a walkthrough, so a ⚙ その他作業中 badge
/// does not read as "Claude stopped". Built by {@link HUD.buildStatusBar}; {@link HUD.applyActivity}
/// shows and hides them on every refresh tick, and {@link HUD.updateActingLabel} asks them for the
/// next frame on the fast timer. The HUD hands them what they need to know (whether they animate,
/// "Increase contrast"); they read no setting themselves.
///
/// @example
/// ```swift
/// let label = ActingLabel.acting()
/// label.frame = NSRect(x: 0, y: 0, width: label.plateWidth, height: 36)
/// label.animates = ActingTiming.animates(settingOn: true, reduceMotion: false)
/// ```
final class ActingLabel: NSView {
    /// The label's type: the state badge's, at every bar height, so the status line stays the larger text.
    static let font = NSFont.systemFont(ofSize: CGFloat(TrailingSlot.typeSize), weight: .semibold)
    /// Opacity of the white rim around the plate: the strength of the bar's own outline, or the
    /// state badge's with "Increase contrast". Over a dark page the bar is as dark as the plate, and
    /// without a rim the plate's shape is gone; the reference's pill has one too.
    static let rim: (plain: CGFloat, increaseContrast: CGFloat) = (0.14, 0.6)

    /// The label of the acting state: "Claude using Mac", read as "状態：Claude が Mac を操作中".
    static func acting() -> ActingLabel {
        ActingLabel(words: ActingTiming.words, spokenName: "状態：Claude が Mac を操作中")
    }

    /// The label of the preparing state: "Claude preparing", read as "状態：Claude が次の操作を準備中".
    static func preparing() -> ActingLabel {
        ActingLabel(words: ActingTiming.preparingWords, spokenName: "状態：Claude が次の操作を準備中")
    }

    /// The words the label draws; its dots follow them without a space.
    let words: String
    /// What assistive tools read: the same form as the state badge's name ("状態：待機中").
    let spokenName: String

    /// Where the label's characters are: the width of the words with all their dots, and each
    /// character's horizontal centre as a fraction of that width. Worked out once per label: the
    /// type and the words never change.
    private let layout: (width: Double, centres: [Double])

    /// Measure a text in the label's type.
    ///
    /// @param words - The label's words; the most dots are added to them.
    /// @returns The width of the words with all their dots, and each character's centre as a fraction of it.
    private static func measure(_ words: String) -> (width: Double, centres: [Double]) {
        let text = words + String(repeating: ".", count: ActingTiming.dotLimit)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        let width = CTLineGetTypographicBounds(line, nil, nil, nil)
        let count = (text as NSString).length
        // Offsets of the gaps between characters: one more than there are characters
        let offsets = (0...count).map { Double(CTLineGetOffsetForStringIndex(line, $0, nil)) }
        let centres = (0..<count).map { (offsets[$0] + offsets[$0 + 1]) / 2 / width }
        return (width, centres)
    }

    /// Width of the words with all their dots, in points. The label always has this width, so the
    /// words do not move as dots come and go.
    var textWidth: Double { layout.width }
    /// Width of the plate, in points: the text and the plate's room on both sides.
    var plateWidth: CGFloat { CGFloat(TrailingSlot.plateWidth(textWidth: layout.width)) }

    /// False while the label stands still: three dots, the resting colour, no redraw on the timer
    /// (the setting `bar.shimmer` is off, or "Reduce motion" is on).
    var animates = true { didSet { if oldValue != animates { needsDisplay = true } } }
    /// True with "Increase contrast": white letters and a strong rim around the plate.
    var increaseContrast = false { didSet { if oldValue != increaseContrast { needsDisplay = true } } }
    /// The clock the light and the dots run on, in seconds. {@link HUD.buildStatusBar} gives it the
    /// HUD's own ({@link HUD.actingClock}); a test replaces it to draw a chosen moment.
    var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    /// When the label last went from hidden to shown, on {@link ActingLabel.now}'s clock.
    private(set) var shownAt: TimeInterval = ProcessInfo.processInfo.systemUptime
    /// What the last drawing showed: its dots, the band's centre, and the clock's value at that
    /// moment. The timer asks for a new drawing only when the dots or the band have moved since, and
    /// the acting check reads here what the live view drew (hud-tests/acting).
    private(set) var drawn: (dots: Int, centre: Double?, at: TimeInterval)?

    /// A label with its words and what assistive tools read; {@link ActingLabel.acting} and
    /// {@link ActingLabel.preparing} give the HUD's two.
    ///
    /// @param words - The words to draw, without dots.
    /// @param spokenName - What VoiceOver reads for the label.
    init(words: String, spokenName: String) {
        self.words = words
        self.spokenName = spokenName
        layout = Self.measure(words)
        super.init(frame: .zero)
        wantsLayer = true
        // Drawn again whenever its size changes: a label that stands still asks for no frame of its
        // own, and a layer left as it was is stretched to the bar's new height
        layerContentsRedrawPolicy = .duringViewResize
        translatesAutoresizingMaskIntoConstraints = false
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Seconds since the label last went from hidden to shown.
    var elapsed: TimeInterval { now() - shownAt }
    /// Dots after the words right now: 0 to 3 while it animates, all three while it stands still.
    var dotCount: Int { animates ? ActingTiming.dotCount(elapsed: elapsed) : ActingTiming.dotLimit }
    /// Centre of the band right now as a fraction of the label's width; nil between two passes and
    /// while the label stands still.
    var bandCentre: Double? { animates ? ActingTiming.bandCentre(elapsed: elapsed) : nil }

    /// The light starts over whenever the label appears, whatever had hidden it.
    override var isHidden: Bool {
        didSet { if oldValue, !isHidden { restart() } }
    }

    /// Start the light and the dots over from now.
    ///
    /// Called when the label goes from hidden to shown, and by a test after it replaced the clock.
    func restart() {
        shownAt = now()
        needsDisplay = true
    }

    /// Ask for a new drawing when the dots or the band have moved since the last one.
    ///
    /// Why it exists: the label has no timer of its own. {@link HUD.updateActingLabel} calls this on
    /// the fast timer while the label can be seen; between two passes of the band only the dots
    /// change, and nothing is drawn again until they do.
    func advance() {
        guard animates, !isHidden else { return }
        let dots = dotCount, centre = bandCentre
        if drawn == nil || drawn?.dots != dots || drawn?.centre != centre { needsDisplay = true }
    }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        // One moment for the whole drawing: the dots and the band belong to the same frame
        let clock = now()
        let moment = clock - shownAt
        let dots = animates ? ActingTiming.dotCount(elapsed: moment) : ActingTiming.dotLimit
        let centre = animates ? ActingTiming.bandCentre(elapsed: moment) : nil
        drawn = (dots, centre, clock)

        // The plate: an opaque capsule as high as the bar's controls
        let plate = ActingTiming.plateColour
        let radius = bounds.height / 2
        Self.color(plate.red, plate.green, plate.blue).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
        // The rim: one point of white inside the plate's edge, faint as the bar's own outline, and as
        // strong as the state badge's with "Increase contrast"
        NSColor.white.withAlphaComponent(increaseContrast ? Self.rim.increaseContrast : Self.rim.plain).setStroke()
        let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: radius - 0.5, yRadius: radius - 0.5)
        outline.lineWidth = 1
        outline.stroke()

        // The words and their dots, each character in its own colour
        let resting = ActingTiming.restingColour(increaseContrast: increaseContrast)
        let lit = ActingTiming.litColour
        let string = words + String(repeating: ".", count: dots)
        let text = NSMutableAttributedString(string: string, attributes: [.font: Self.font])
        for index in 0..<(string as NSString).length {
            // How lit this character is: by where its centre lies under the band
            let light = centre == nil ? 0 : ActingTiming.light(at: layout.centres[index], elapsed: moment)
            let colour = Self.color(Self.mix(resting.red, lit.red, light), Self.mix(resting.green, lit.green, light),
                                    Self.mix(resting.blue, lit.blue, light))
            text.addAttribute(.foregroundColor, value: colour, range: NSRange(location: index, length: 1))
        }
        let size = text.size()
        text.draw(at: NSPoint(x: CGFloat(TrailingSlot.plateInset), y: (bounds.height - size.height) / 2))
    }

    /// One colour channel between the resting and the lit value.
    private static func mix(_ resting: UInt8, _ lit: UInt8, _ light: Double) -> UInt8 {
        UInt8((Double(resting) + (Double(lit) - Double(resting)) * light).rounded())
    }

    /// An opaque colour from sRGB bytes.
    private static func color(_ red: UInt8, _ green: UInt8, _ blue: UInt8) -> NSColor {
        NSColor(srgbRed: CGFloat(red) / 255, green: CGFloat(green) / 255, blue: CGFloat(blue) / 255, alpha: 1)
    }

    // Drawn by hand, so it says what it is. No notification per dot or per frame
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
    override func accessibilityLabel() -> String? { spokenName }
}
