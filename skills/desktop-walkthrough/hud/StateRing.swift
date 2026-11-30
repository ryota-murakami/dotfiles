// The state ring at the end of the Status bar, and the words that grow out of it. This file uses
// only AppKit and the plain functions of ActingRules.swift, so scripts/hud-unit draws both off
// screen without the rest of the HUD (hud-tests/unit/StateRingRenderTests.swift).
import AppKit

/// An opaque colour from sRGB bytes, or a translucent one with `alpha`.
private func colour(_ bytes: (red: UInt8, green: UInt8, blue: UInt8), alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(bytes.red) / 255, green: CGFloat(bytes.green) / 255, blue: CGFloat(bytes.blue) / 255, alpha: alpha)
}

/// One circle at the end of the bar that says what the session is doing, and is the stop button
/// while there is something on screen to stop.
///
/// Why it exists: the end of the bar held a slot of 241 points, the acting label beside an
/// 88-point stop button, or a 132-point state badge. One 28-point circle says the same. While the
/// agent has the Mac it is the red stop with Claude's orange arc running around it. While stopped
/// it is the outlined button that clears the stop. Otherwise it carries the state's symbol, and a
/// click on it goes through the bar. Words grow out of it for a few seconds after each change
/// ({@link RingWords}). Built by {@link HUD.buildStatusBar}; {@link HUD.applyActivity} sets its look
/// on every refresh tick, and {@link HUD.updateRing} asks it for the next frame on the fast timer.
/// The HUD hands it what it needs to know (whether the arc turns, "Increase contrast"); it reads no
/// setting itself.
///
/// @example
/// ```swift
/// let ring = StateRing(frame: NSRect(x: 0, y: 0, width: 28, height: 28))
/// ring.look = .acting(arc: true)
/// ring.onPress = { print("stop") }
/// ```
final class StateRing: NSView {
    /// What the ring shows.
    enum Look: Equatable {
        /// The agent acts: the red stop. `arc` is false while the user types in the Mirror: the
        /// stop stays, the sign that the agent has the Mac does not.
        case acting(arc: Bool)
        /// The user stopped the agent: a click clears the stop.
        case stopped
        /// Waiting, skill work or other work: the state's symbol. The ring takes no click.
        case state(Activity)
    }

    /// What the ring shows; {@link HUD.applyActivity} sets it from the session's state.
    var look: Look = .state(.waiting) {
        didSet {
            guard oldValue != look else { return }
            // The arc starts again from the top each time it appears
            if showsArc { arcStartedAt = now() }
            toolTip = Self.toolTip(look)
            needsDisplay = true
        }
    }
    /// Set by the bar's pointer polling: the bar ignores mouse events until the pointer rests on a
    /// control, so a tracking area alone would miss the first hover.
    var isHovered = false { didSet { if oldValue != isHovered { needsDisplay = true } } }
    /// False while the arc stands still (the setting `bar.shimmer` is off, or "Reduce motion" is on).
    var spins = true { didSet { if oldValue != spins { needsDisplay = true } } }
    /// True with "Increase contrast": the circle and the stop's disc get a white outline.
    var increaseContrast = false { didSet { if oldValue != increaseContrast { needsDisplay = true } } }
    /// The clock the arc runs on, in seconds. {@link HUD.buildStatusBar} gives it the HUD's own
    /// ({@link HUD.actingClock}); a test replaces it to draw a chosen moment.
    var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    /// What a click does while the ring takes one: the HUD's stop, which also clears a stop.
    var onPress: (() -> Void)?
    /// When the arc last appeared, on {@link StateRing.now}'s clock.
    private(set) var arcStartedAt: TimeInterval = ProcessInfo.processInfo.systemUptime
    /// What the last drawing showed: the look, the arc's angle (nil without an arc) and the clock's
    /// value at that moment. The fast timer asks for a new drawing only when the arc has moved
    /// since, and the acting check reads here what the live view drew (hud-tests/acting).
    private(set) var drawn: (look: Look, angle: Double?, at: TimeInterval)?
    /// True while the mouse button is held on the ring.
    private var isPressed = false { didSet { if oldValue != isPressed { needsDisplay = true } } }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        // Drawn again whenever its size changes: a ring that stands still asks for no frame of its
        // own, and a layer left as it was is stretched to the bar's new height
        layerContentsRedrawPolicy = .duringViewResize
        translatesAutoresizingMaskIntoConstraints = false
        toolTip = Self.toolTip(look)
    }

    convenience init() { self.init(frame: .zero) }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// True while a click on the ring does something: acting (stop) and stopped (clear the stop).
    var takesClicks: Bool {
        if case .state = look { return false }
        return true
    }

    /// True while Claude's arc runs around the stop: the agent has the Mac.
    var showsArc: Bool { look == .acting(arc: true) }

    /// Where the head of the arc is at a moment of the ring's clock.
    ///
    /// @param moment - A value of {@link StateRing.now}.
    /// @returns Degrees clockwise from the top; 0 while the arc stands still; nil without an arc.
    func arcAngle(at moment: TimeInterval) -> Double? {
        guard showsArc else { return nil }
        return spins ? RingTiming.arcAngle(elapsed: moment - arcStartedAt) : 0
    }

    /// Ask for a new drawing when the arc has moved since the last one.
    ///
    /// Why it exists: the ring has no timer of its own. {@link HUD.updateRing} calls this on the
    /// fast timer while the HUD can be seen; a ring without a turning arc is not drawn again.
    func advance() {
        guard showsArc, spins, !isHidden else { return }
        if drawn?.angle != arcAngle(at: now()) { needsDisplay = true }
    }

    /// One click must act even when the window is not the key window (the HUD rarely is).
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // The press shows for as long as the button is held, and counts where it is let go
    override func mouseDown(with event: NSEvent) { isPressed = takesClicks }

    override func mouseDragged(with event: NSEvent) {
        guard takesClicks else { return }
        isPressed = bounds.contains(convert(event.locationInWindow, from: nil))
    }

    override func mouseUp(with event: NSEvent) {
        let released = isPressed && bounds.contains(convert(event.locationInWindow, from: nil))
        isPressed = false
        // Only while the ring still takes clicks: the state may have changed during the press
        if released, takesClicks { onPress?() }
    }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        // One moment for the whole drawing
        let clock = now()
        let angle = arcAngle(at: clock)
        drawn = (look, angle, clock)
        let diameter = min(bounds.width, bounds.height)
        let circle = NSRect(x: (bounds.width - diameter) / 2, y: (bounds.height - diameter) / 2, width: diameter, height: diameter)
        // Sizes are given for the largest ring and follow its diameter on a thinner bar
        let scale = diameter / CGFloat(BarEnd.ring)
        switch look {
        case .acting:
            if let angle { drawArc(in: circle, headAt: angle) }
            // The stop: a red disc 4 points inside the ring, so that the arc runs around it
            let core = circle.insetBy(dx: 4 * scale, dy: 4 * scale)
            colour(isPressed ? RingLook.pressedRed : isHovered ? RingLook.hoverRed : RingLook.red).setFill()
            NSBezierPath(ovalIn: core).fill()
            // "Increase contrast": the disc's outline shows, not only its colour
            if increaseContrast { stroke(core, alpha: 0.9) }
            // The square of stop.fill, white
            let side = (9 * scale).rounded()
            let square = NSRect(x: circle.midX - side / 2, y: circle.midY - side / 2, width: side, height: side)
            NSColor.white.setFill()
            NSBezierPath(roundedRect: square, xRadius: side * 0.2, yRadius: side * 0.2).fill()
        case .stopped:
            NSColor.white.withAlphaComponent(isPressed ? 0.38 : (isHovered ? 0.30 : 0.16)).setFill()
            NSBezierPath(ovalIn: circle).fill()
            stroke(circle, alpha: 0.8)
            drawSymbol("arrow.uturn.backward", tint: .white, pointSize: 11 * scale, weight: .bold, in: circle)
        case .state(let activity):
            NSColor.white.withAlphaComponent(increaseContrast ? 0.20 : 0.10).setFill()
            NSBezierPath(ovalIn: circle).fill()
            if increaseContrast { stroke(circle, alpha: 0.6) }
            let symbol = Self.symbol(activity)
            drawSymbol(symbol.name, tint: symbol.tint, pointSize: 13 * scale, weight: .semibold, in: circle)
        }
    }

    /// Claude's arc: a comet whose head is at `angle` and whose tail fades out 234° behind it, on
    /// the ring's outer 2.75 points.
    ///
    /// Drawn as wedges from the centre inside the band. Smoothed wedges would each cover half of the
    /// pixels on their shared edges, and two half-covered translucent pixels make a darker seam: the
    /// arc showed faint spokes. So the band's own edges are smoothed (the clip), and the wedges are
    /// not: every pixel then belongs to one wedge.
    private func drawArc(in circle: NSRect, headAt angle: Double) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let band = 2.75 * circle.width / CGFloat(BarEnd.ring)
        // Past the band's outer edge, so that every wedge covers the band whole
        let reach = circle.width / 2 + 2
        let tail = 234.0, pieces = 96
        NSGraphicsContext.saveGraphicsState()
        let annulus = NSBezierPath(ovalIn: circle)
        annulus.append(NSBezierPath(ovalIn: circle.insetBy(dx: band, dy: band)))
        annulus.windingRule = .evenOdd
        annulus.addClip()
        context.setShouldAntialias(false)
        for piece in 0..<pieces {
            // Shares of the arc from the tail's end (0) to the head (1)
            let start = Double(piece) / Double(pieces), end = Double(piece + 1) / Double(pieces)
            let wedge = NSBezierPath()
            wedge.move(to: NSPoint(x: circle.midX, y: circle.midY))
            for share in [start, end] {
                let radians = (angle - tail * (1 - share)) * .pi / 180
                // Clockwise from the top in this flipped view, where y grows downwards
                wedge.line(to: NSPoint(x: circle.midX + reach * CGFloat(sin(radians)), y: circle.midY - reach * CGFloat(cos(radians))))
            }
            wedge.close()
            Self.arcColour(at: (start + end) / 2).setFill()
            wedge.fill()
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    /// Colour of the arc at a share of its length: it fades in from nothing to Claude's orange over
    /// its first two thirds, then lightens to the head.
    ///
    /// @param share - 0 at the tail's end, 1 at the head.
    static func arcColour(at share: Double) -> NSColor {
        let fadeIn = 0.66
        guard share >= fadeIn else { return colour(RingLook.claude, alpha: CGFloat(share / fadeIn)) }
        let light = (share - fadeIn) / (1 - fadeIn)
        func mix(_ from: UInt8, _ to: UInt8) -> UInt8 { UInt8((Double(from) + (Double(to) - Double(from)) * light).rounded()) }
        let (a, b) = (RingLook.claude, RingLook.claudeLight)
        return colour((mix(a.red, b.red), mix(a.green, b.green), mix(a.blue, b.blue)))
    }

    /// A one-point white outline just inside a circle.
    private func stroke(_ circle: NSRect, alpha: CGFloat) {
        NSColor.white.withAlphaComponent(alpha).setStroke()
        let outline = NSBezierPath(ovalIn: circle.insetBy(dx: 0.5, dy: 0.5))
        outline.lineWidth = 1
        outline.stroke()
    }

    /// Draw an SF Symbol in one colour at the circle's centre.
    private func drawSymbol(_ name: String, tint: NSColor, pointSize: CGFloat, weight: NSFont.Weight, in circle: NSRect) {
        let configuration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
            .applying(NSImage.SymbolConfiguration(paletteColors: [tint]))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(configuration) else { return }
        let size = image.size
        let rect = NSRect(x: circle.midX - size.width / 2, y: circle.midY - size.height / 2, width: size.width, height: size.height)
        image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    /// The symbol of a state that has nothing to stop, and its colour. The ring has no colour of its
    /// own then: on the bar colour is kept for the stop and the screen border ("the agent operates
    /// the Mac"), and the symbols tell the states apart.
    static func symbol(_ activity: Activity) -> (name: String, tint: NSColor) {
        switch activity {
        case .skill: return ("hammer.fill", colour(RingLook.purple))
        case .other: return ("gearshape.fill", NSColor.white.withAlphaComponent(0.6))
        default: return ("pause.circle.fill", NSColor.white.withAlphaComponent(0.6))
        }
    }

    /// The short name of a state, as the ring's name and tooltip give it ("待機中").
    static func stateName(_ activity: Activity) -> String {
        switch activity {
        case .performing: return "Claude が Mac を操作中"
        case .stopped: return "停止中"
        case .waiting: return "待機中"
        case .skill: return "スキル更新中"
        case .other: return "その他作業中"
        }
    }

    /// What assistive tools read: what a click does while the ring takes one, the state otherwise.
    var spokenName: String {
        switch look {
        case .acting(let arc): return arc ? "エージェントを停止（いま Claude が Mac を操作中）" : "エージェントを停止"
        case .stopped: return "停止を解除"
        case .state(let activity): return "状態：" + Self.stateName(activity)
        }
    }

    private static func toolTip(_ look: Look) -> String {
        switch look {
        case .acting: return "エージェントの処理を今すぐ止めます（⌃⌥⌘. でも止められます）"
        case .stopped: return "停止を解除します（メッセージを送っても解除されます）"
        case .state(let activity): return "セッションの状態：\(stateName(activity))（⌃⌥⌘. でいつでも止められます）"
        }
    }

    // Drawn by hand, so it says what it is: a button while it takes a click, a label otherwise
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { takesClicks ? .button : .staticText }
    override func accessibilityLabel() -> String? { spokenName }

    override func accessibilityPerformPress() -> Bool {
        guard takesClicks else { return false }
        onPress?()
        return true
    }
}

/// The words that grow out of the ring: what the session is doing, in a few words on a dark plate.
///
/// Why it exists: the ring alone is a symbol, and a change of state must still be read once in
/// words. They grow out of the ring to the left, over the panel buttons and the end of the status
/// line, stay for {@link RingTiming.wordsShown} seconds after the change and while the pointer rests
/// on the ring, then fold back. They take no click: a click on them reaches the button or the app
/// beneath. Built by {@link HUD.buildStatusBar}; {@link HUD.updateRingWords} decides on the fast timer
/// whether they are wanted and asks them for their next frame. The plate carries its own contrast,
/// because the bar behind it is translucent.
final class RingWords: NSView {
    /// The state's words: semibold, at the size of the old state badge.
    static let font = NSFont.systemFont(ofSize: CGFloat(BarEnd.typeSize), weight: .semibold)
    /// What a click does, after the state's words.
    static let hoverFont = NSFont.systemFont(ofSize: CGFloat(BarEnd.typeSize), weight: .medium)

    /// The state's words ({@link RingLook.words}).
    var words = "" { didSet { if oldValue != words { textChanged() } } }
    /// What a click on the ring does, shown while the pointer rests on it; nil otherwise.
    var hoverWords: String? { didSet { if oldValue != hoverWords { textChanged() } } }
    /// False with "Reduce motion": the words show and fold at once.
    var animates = true
    /// True with "Increase contrast": white words and a strong rim around the plate.
    var increaseContrast = false { didSet { if oldValue != increaseContrast { needsDisplay = true } } }
    /// The clock the words grow and fold on, in seconds (the HUD's {@link HUD.actingClock}).
    var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    /// True while the words are wanted out.
    private(set) var wanted = false
    /// When they were last asked to show or to fold, and how far out they were then.
    private var askedAt: TimeInterval = 0
    private var askedFrom = 0.0
    /// What the last drawing showed: how far out, the text, and the clock's value at that moment.
    private(set) var drawn: (progress: Double, text: String, at: TimeInterval)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layerContentsRedrawPolicy = .duringViewResize
        translatesAutoresizingMaskIntoConstraints = false
        isHidden = true
    }

    convenience init() { self.init(frame: .zero) }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// The words as drawn: the state's, then what a click does in a dimmer colour.
    var text: NSAttributedString {
        let line = NSMutableAttributedString(string: words, attributes: [
            .font: Self.font, .foregroundColor: colour(RingLook.wordsColour(increaseContrast: increaseContrast)),
        ])
        if let hoverWords {
            line.append(NSAttributedString(string: "\u{2002}· " + hoverWords, attributes: [
                .font: Self.hoverFont, .foregroundColor: increaseContrast ? NSColor.white : colour(RingLook.hoverColour),
            ]))
        }
        return line
    }

    /// Width of the plate for the words as they are now, in points.
    var plateWidth: CGFloat { CGFloat(BarEnd.wordsWidth(textWidth: Double(text.size().width))) }

    // The bar pins the plate's right end and its height; the words give its width
    override var intrinsicContentSize: NSSize { NSSize(width: plateWidth, height: NSView.noIntrinsicMetric) }

    private func textChanged() {
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }

    /// How far out the words are right now, 0 (in the ring) to 1.
    var progress: Double {
        RingTiming.revealProgress(from: askedFrom, showing: wanted, elapsed: now() - askedAt, animates: animates)
    }

    /// Ask the words to grow out, or to fold back into the ring.
    ///
    /// Called by {@link HUD.updateRingWords} on the fast timer; nothing happens while the wish is the same.
    ///
    /// @param value - True to show them.
    func setWanted(_ value: Bool) {
        guard value != wanted else { return }
        // From where they are: words asked to fold halfway out fold from there
        askedFrom = progress
        askedAt = now()
        wanted = value
        if value { isHidden = false }
        needsDisplay = true
    }

    /// Ask for a new drawing while the words grow or fold, and hide them once folded.
    ///
    /// Called by {@link HUD.updateRing} on the fast timer.
    func advance() {
        let current = progress
        // Folded back into the ring: nothing is drawn until they are wanted again
        if !wanted, current == 0 {
            if !isHidden { isHidden = true }
            return
        }
        if drawn?.progress != current || drawn?.text != text.string { needsDisplay = true }
    }

    // A click on the words reaches what lies beneath them: a panel button, or the app under the bar
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let clock = now()
        let current = RingTiming.revealProgress(from: askedFrom, showing: wanted, elapsed: clock - askedAt, animates: animates)
        let line = text
        drawn = (current, line.string, clock)
        guard current > 0, let context = NSGraphicsContext.current?.cgContext else { return }
        let radius = bounds.height / 2
        // Revealed from the ring's side: the right part of the plate, as wide as the share drawn
        let shown = bounds.width * CGFloat(RingTiming.revealedShare(progress: current))
        let visible = NSRect(x: bounds.width - shown, y: 0, width: shown, height: bounds.height)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: visible, xRadius: min(radius, shown / 2), yRadius: radius).addClip()
        // They fade in a little faster than they grow
        context.setAlpha(CGFloat(min(1, current * 1.5)))
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        colour(RingLook.plate).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
        // The rim: one point of white inside the plate's edge
        NSColor.white.withAlphaComponent(CGFloat(increaseContrast ? RingLook.rim.increaseContrast : RingLook.rim.plain)).setStroke()
        let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: radius - 0.5, yRadius: radius - 0.5)
        outline.lineWidth = 1
        outline.stroke()
        let size = line.size()
        line.draw(at: NSPoint(x: CGFloat(BarEnd.wordsInset), y: (bounds.height - size.height) / 2))
        context.endTransparencyLayer()
        NSGraphicsContext.restoreGraphicsState()
    }

    // The ring says the same to assistive tools, and VoiceOver hears each change of hands
    override func isAccessibilityElement() -> Bool { false }
}
