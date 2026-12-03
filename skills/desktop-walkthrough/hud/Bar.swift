// Status bar of the HUD: building, placing and resizing it, click-through, colours and the change
// effect; the trailing slot with the acting label, the preparing label, the stop button and the state
// badge, and who has the Mac (applyActivity). Methods of the HUD class; its stored views and the timers that call these
// are in HUD.swift.
import AppKit
import QuartzCore

/// Right edge of the bar: drag it to change the bar's width.
/// It draws nothing; the pointer turns into the right-edge resize cursor over it.
final class ResizeHandle: HoverCursorView {
    private let resizeCursor = frameResizeCursor(for: [.right])
    override var hoverCursor: NSCursor { resizeCursor }
    var onResize: ((CGFloat) -> Void)?
    private var startX: CGFloat = 0
    private var startWidth: CGFloat = 0
    override func mouseDown(with event: NSEvent) {
        startX = NSEvent.mouseLocation.x
        startWidth = window?.frame.width ?? 0
    }
    override func mouseDragged(with event: NSEvent) {
        resizeCursor.set()
        onResize?(startWidth + NSEvent.mouseLocation.x - startX)
    }
}

/// The status line of the bar: text that fills the bar's height line by line and leaves a hole empty.
///
/// Why it exists: on a MacBook the bar can be dragged up beside the display notch, and text drawn
/// under the camera housing cannot be read; and a taller bar should show more of a long status than
/// one truncated line. Each row is filled span by span (beside the hole there are two), and the
/// last span ends in an ellipsis when text is left over.
/// Built by {@link HUD.buildStatusBar}; {@link HUD.refresh} keeps `hole` in step with where the bar is.
final class StatusLabel: NSView {
    var stringValue = "" {
        didSet {
            guard oldValue != stringValue else { return }
            needsDisplay = true
            // The text is drawn by hand, so assistive tools are told when it changes
            NSAccessibility.post(element: self, notification: .valueChanged)
        }
    }
    var font = NSFont.systemFont(ofSize: 17, weight: .bold) { didSet { needsDisplay = true } }
    /// Part of the view that must stay empty, in this view's coordinates (nil = none).
    var hole: NSRect? { didSet { if oldValue != hole { needsDisplay = true } } }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        // One paragraph: a status that carries a command on further lines flows on like prose
        let flat = stringValue.replacingOccurrences(of: "\n", with: "  ")
        guard !flat.isEmpty else { return }
        // The material under the bar carries the contrast; the shadow only lifts the glyph edges
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.5)
        shadow.shadowBlurRadius = 2
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let text = NSAttributedString(string: flat, attributes: [
            .font: font, .foregroundColor: NSColor.labelColor, .shadow: shadow, .paragraphStyle: style,
        ])
        let lineHeight = ceil(font.ascender - font.descender + font.leading) + 2
        let maxRows = max(1, Int((bounds.height - 4) / lineHeight))
        let typesetter = CTTypesetterCreateWithAttributedString(text)

        /// One piece of the text and where it goes.
        struct Piece { let range: NSRange; let rect: NSRect }
        // Lay the text out in `rows` rows, centred vertically; nil when it needs more rows than that
        func layout(rows: Int, mustFit: Bool) -> [Piece]? {
            let top = (bounds.height - CGFloat(rows) * lineHeight) / 2
            var pieces: [Piece] = []
            var start = 0
            for row in 0..<rows {
                let y = top + CGFloat(row) * lineHeight
                // Where this row may hold text: all of it, or the parts beside the hole
                var spans: [(from: CGFloat, to: CGFloat)] = [(0, bounds.width)]
                if let hole, hole.minY < y + lineHeight, hole.maxY > y, hole.minX < bounds.width, hole.maxX > 0 {
                    spans = [(0, max(0, hole.minX)), (min(bounds.width, hole.maxX), bounds.width)].filter { $0.to - $0.from > 24 }
                }
                for (index, span) in spans.enumerated() where start < text.length {
                    let isLast = row == rows - 1 && index == spans.count - 1
                    let width = span.to - span.from
                    let fits = min(max(CTTypesetterSuggestLineBreak(typesetter, start, Double(width)), 0), text.length - start)
                    // The last span takes all that is left and ends in an ellipsis when it does not fit
                    let count = isLast ? text.length - start : fits
                    guard count > 0 else { continue }
                    if isLast, mustFit, fits < count { return nil }
                    pieces.append(Piece(range: NSRange(location: start, length: count),
                                        rect: NSRect(x: span.from, y: y, width: width + (isLast ? 0 : 6), height: lineHeight)))
                    start += count
                }
            }
            return pieces
        }
        // As few rows as hold the whole text, so a short status sits in the middle of a tall bar
        var pieces: [Piece] = []
        for rows in 1...maxRows {
            if let fitted = layout(rows: rows, mustFit: rows < maxRows) { pieces = fitted; break }
        }
        for piece in pieces {
            text.attributedSubstring(from: piece.range)
                .draw(with: piece.rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        }
    }

    // A custom view is invisible to VoiceOver unless it says what it is: the bar's main content
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
    override func accessibilityLabel() -> String? { "ステータス" }
    override func accessibilityValue() -> Any? { stringValue }
}

extension HUD {
    // MARK: status bar

    /// The display notch of the bar's screen, in screen points; nil on a display without one.
    ///
    /// Why it exists: two things on the bar must stay out from under the camera housing, the status
    /// text and the acting label's plate, and each asks where the notch is. Called by
    /// {@link HUD.notchHole} and {@link HUD.updateActingLabelVisibility} on every refresh tick.
    func notchRect() -> NSRect? {
        guard let screen = panel.screen, screen.safeAreaInsets.top > 0,
              let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea else { return nil }
        let notch = NSRect(x: left.maxX, y: screen.frame.maxY - screen.safeAreaInsets.top,
                           width: right.minX - left.maxX, height: screen.safeAreaInsets.top)
        return notch.width > 0 ? notch : nil
    }

    /// Part of the status text that the display notch would hide (in the label's coordinates, origin
    /// at its top left), when the bar sits beside the notch; nil on a display without one or with the bar elsewhere.
    func notchHole() -> NSRect? {
        guard let notch = notchRect() else { return nil }
        let text = screenRect(of: label)
        guard text.intersects(notch) else { return nil }
        let margin = CGFloat(ActingRule.notchMargin)
        return NSRect(x: notch.minX - margin - text.minX, y: text.maxY - notch.maxY, width: notch.width + margin * 2, height: notch.height)
    }

    func buildStatusBar() {
        // Not .screenSaver: windows at screen-saver level make macOS refuse Space switching (3-finger swipe)
        panel.level = .statusBar
        panel.collectionBehavior = hudCollectionBehavior
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.ignoresMouseEvents = true
        panel.delegate = self

        // The box is the bar's tint over the material: its colour darkens what the material blurred
        box.wantsLayer = true
        box.layer?.masksToBounds = true
        applyBarColor()

        label.font = NSFont.systemFont(ofSize: 17, weight: .bold)
        label.wantsLayer = true
        label.layerContentsRedrawPolicy = .onSetNeedsDisplay

        resizeHandle.onResize = { [weak self] w in self?.resizeBar(to: w) }
        // Top and bottom edges: drag either to change the bar's height
        for handle in [barTopHandle, barBottomHandle] {
            handle.onResize = { [weak self] frame in self?.resizeBarHeight(to: frame) }
            handle.toolTip = "ドラッグでバーの高さを変更"
        }
        gripLabel.font = NSFont.systemFont(ofSize: 22, weight: .bold)
        gripLabel.textColor = NSColor.white.withAlphaComponent(0.8)
        gripLabel.translatesAutoresizingMaskIntoConstraints = false
        grip.addSubview(gripLabel)
        grip.toolTip = "ドラッグでバーを移動"
        resizeHandle.toolTip = "ドラッグでバーの幅を変更"
        // A hairline keeps the stop button visually apart from the everyday controls
        divider.wantsLayer = true
        divider.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.35).cgColor

        // Each toggle wears the colour of the surface it stands for and is lit while that surface is
        // before the user; the hand, orange like its card, also gets an orange plate
        explainButton.activeSymbol = "book.fill"
        explainButton.activeTint = explainAccent
        mirrorButton.activeSymbol = "bubble.left.and.text.bubble.right.fill"
        mirrorButton.activeTint = accent
        askButton.activeSymbol = "hand.raised.fill"
        askButton.activeTint = .systemOrange
        askButton.activeFill = NSColor.systemOrange.withAlphaComponent(0.35)
        askButton.isHidden = true
        statusIcon.imageScaling = .scaleNone
        // The two labels read the HUD's clock and follow its settings; the acting label shows only while
        // the agent has the Mac, the preparing label only between two stretches of a walkthrough
        for plate in [actingLabel, preparingLabel] {
            plate.now = { [unowned self] in self.actingClock() }
            plate.isHidden = true
        }
        applyActingLabelLook()
        for v in [grip, statusIcon, label, askButton, explainButton, mirrorButton, settingsButton, divider, actingLabel, preparingLabel, stopButton, stateBadge, resizeHandle] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            box.addSubview(v)
        }
        // The trailing slot keeps one width in every state, so the divider and the buttons left of it
        // never move when the state changes ({@link TrailingSlot}; layoutBarForHeight sets the width):
        //
        //             |<------------------ slot: 241 ------------------>|
        // acting:    … [settings] | [ Claude using Mac... ] 8 [■ 停止   ]
        // preparing: … [settings] | [ Claude preparing... ]       99 empty
        // stopped:   … [settings] |          153 empty        [↩ 解除   ]
        // otherwise: … [settings] |     109 empty     [⏸ 待機中         ]
        //                         ^ the divider does not move
        box.addLayoutGuide(trailingSlot)
        let slot = trailingSlot.widthAnchor.constraint(equalToConstant: StateBadge.width)
        slotWidth = slot
        // No width and no gap while it is hidden: the status line keeps that room
        let askSlot = askButton.widthAnchor.constraint(equalToConstant: 0)
        let askGap = askButton.trailingAnchor.constraint(equalTo: explainButton.leadingAnchor, constant: 0)
        askButtonWidth = askSlot
        askButtonGap = askGap
        // The leading symbol takes room only while a line has one
        let iconSlot = statusIcon.widthAnchor.constraint(equalToConstant: 0)
        let iconGap = label.leadingAnchor.constraint(equalTo: statusIcon.trailingAnchor, constant: 0)
        statusIconWidth = iconSlot
        statusIconGap = iconGap
        NSLayoutConstraint.activate([
            grip.leadingAnchor.constraint(equalTo: box.leadingAnchor),
            grip.topAnchor.constraint(equalTo: box.topAnchor),
            grip.bottomAnchor.constraint(equalTo: box.bottomAnchor),
            grip.widthAnchor.constraint(equalToConstant: 34),
            gripLabel.centerXAnchor.constraint(equalTo: grip.centerXAnchor),
            gripLabel.centerYAnchor.constraint(equalTo: grip.centerYAnchor),
            statusIcon.leadingAnchor.constraint(equalTo: grip.trailingAnchor, constant: 4),
            statusIcon.centerYAnchor.constraint(equalTo: box.centerYAnchor),
            iconSlot,
            iconGap,
            label.trailingAnchor.constraint(equalTo: askButton.leadingAnchor, constant: -12),
            askSlot,
            askGap,
            askButton.centerYAnchor.constraint(equalTo: box.centerYAnchor),
            askButton.heightAnchor.constraint(equalToConstant: 36),
            label.topAnchor.constraint(equalTo: box.topAnchor),
            label.bottomAnchor.constraint(equalTo: box.bottomAnchor),
            explainButton.trailingAnchor.constraint(equalTo: mirrorButton.leadingAnchor, constant: -6),
            explainButton.centerYAnchor.constraint(equalTo: box.centerYAnchor),
            explainButton.widthAnchor.constraint(equalToConstant: 38),
            explainButton.heightAnchor.constraint(equalToConstant: 36),
            mirrorButton.trailingAnchor.constraint(equalTo: settingsButton.leadingAnchor, constant: -6),
            mirrorButton.centerYAnchor.constraint(equalTo: box.centerYAnchor),
            mirrorButton.widthAnchor.constraint(equalToConstant: 38),
            mirrorButton.heightAnchor.constraint(equalToConstant: 36),
            settingsButton.trailingAnchor.constraint(equalTo: divider.leadingAnchor, constant: -12),
            settingsButton.centerYAnchor.constraint(equalTo: box.centerYAnchor),
            settingsButton.widthAnchor.constraint(equalToConstant: 38),
            settingsButton.heightAnchor.constraint(equalToConstant: 36),
            divider.trailingAnchor.constraint(equalTo: trailingSlot.leadingAnchor, constant: -12),
            divider.centerYAnchor.constraint(equalTo: box.centerYAnchor),
            divider.widthAnchor.constraint(equalToConstant: 1),
            divider.heightAnchor.constraint(equalToConstant: 26),
            trailingSlot.trailingAnchor.constraint(equalTo: resizeHandle.leadingAnchor, constant: -6),
            slot,
            stopButton.trailingAnchor.constraint(equalTo: trailingSlot.trailingAnchor),
            stopButton.centerYAnchor.constraint(equalTo: box.centerYAnchor),
            stopButton.widthAnchor.constraint(equalToConstant: CGFloat(TrailingSlot.stopWidth)),
            stopButton.heightAnchor.constraint(equalToConstant: 36),
            // The badge takes the stop button's place at the slot's trailing end
            stateBadge.trailingAnchor.constraint(equalTo: trailingSlot.trailingAnchor),
            stateBadge.centerYAnchor.constraint(equalTo: box.centerYAnchor),
            stateBadge.widthAnchor.constraint(equalToConstant: StateBadge.width),
            stateBadge.heightAnchor.constraint(equalToConstant: 36),
            // The plate is as high as the stop button and ends a gap before it. It is pinned to the
            // stop button alone: hidden on a bar too narrow for it, it never constrains the slot
            actingLabel.trailingAnchor.constraint(equalTo: stopButton.leadingAnchor, constant: -CGFloat(TrailingSlot.gap)),
            actingLabel.centerYAnchor.constraint(equalTo: box.centerYAnchor),
            actingLabel.widthAnchor.constraint(equalToConstant: actingLabel.plateWidth),
            actingLabel.heightAnchor.constraint(equalTo: stopButton.heightAnchor),
            // The preparing plate starts where the acting plate starts on a bar with room for both
            // (the slot is then the acting plate, the gap and the stop button): "Claude" stays in place
            // from acting to preparing, and only the words after it and the stop button change
            preparingLabel.leadingAnchor.constraint(equalTo: trailingSlot.leadingAnchor),
            preparingLabel.centerYAnchor.constraint(equalTo: box.centerYAnchor),
            preparingLabel.widthAnchor.constraint(equalToConstant: preparingLabel.plateWidth),
            preparingLabel.heightAnchor.constraint(equalTo: stopButton.heightAnchor),
            resizeHandle.trailingAnchor.constraint(equalTo: box.trailingAnchor),
            resizeHandle.topAnchor.constraint(equalTo: box.topAnchor),
            resizeHandle.bottomAnchor.constraint(equalTo: box.bottomAnchor),
            resizeHandle.widthAnchor.constraint(equalToConstant: 12),
        ])
        // The controls shrink with a thin bar: their heights are set by layoutBarForHeight()
        barControlHeights = [askButton, explainButton, mirrorButton, settingsButton, stopButton, stateBadge, divider].map { view in
            box.constraints.first { $0.firstItem === view && $0.firstAttribute == .height }
                ?? view.constraints.first { $0.firstAttribute == .height }!
        }
        // Edge handles go on last, above everything, as thin strips along the top and the bottom
        for (handle, edge) in [(barTopHandle, box.topAnchor), (barBottomHandle, box.bottomAnchor)] {
            handle.translatesAutoresizingMaskIntoConstraints = false
            box.addSubview(handle)
            NSLayoutConstraint.activate([
                handle.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 14),
                handle.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -14),
                handle.heightAnchor.constraint(equalToConstant: 5),
                handle === barTopHandle ? handle.topAnchor.constraint(equalTo: edge) : handle.bottomAnchor.constraint(equalTo: edge),
            ])
        }
        // The material lies under the box and blurs whatever the bar covers (often the menu bar)
        let content = NSView()
        for layer in [barMaterial, box] as [NSView] {
            layer.frame = content.bounds
            layer.autoresizingMask = [.width, .height]
            content.addSubview(layer)
        }
        panel.contentView = content
        placeStatusBar()
        panel.orderFrontRegardless()
    }

    /// Fit the bar's contents to its height: control heights, corner radii, text sizes.
    /// Called whenever the bar's frame is set.
    func layoutBarForHeight() {
        let h = panel.frame.height
        let controlHeight = min(36, max(14, h - 8))
        // The controls that carry a line of text (the stop button, the state badge, and the acting
        // label, which takes the stop button's height) never get under 18 points: a line of 13 point
        // type is 16 high, and on the thinnest bar a control of 14 cut the feet off its letters
        let textControlHeight = max(18, controlHeight)
        for (index, constraint) in barControlHeights.enumerated() {
            let view = constraint.firstItem as? NSView
            // The divider (last) is a hairline 10 points shorter than the buttons
            constraint.constant = index == barControlHeights.count - 1 ? min(26, max(8, h - 18))
                : (view === stopButton || view === stateBadge) ? textControlHeight : controlHeight
        }
        // A capsule while the bar is one line high, like the system's own bars; the controls in it
        // are capsules too, so their corners follow the bar's
        let radius = min(h / 2, 22)
        box.layer?.cornerRadius = radius
        barMaterial.maskImage = roundedMask(radius: radius)
        for control in [askButton, explainButton, mirrorButton, settingsButton, stopButton, stateBadge] as [NSView] {
            control.layer?.cornerRadius = (control === stopButton || control === stateBadge ? textControlHeight : controlHeight) / 2
        }
        // Never under 13 points, the system's size for a line of text on the Mac
        label.font = NSFont.systemFont(ofSize: min(17, max(13, (h - 8) * 0.42 + 2)), weight: .bold)
        gripLabel.font = NSFont.systemFont(ofSize: min(22, max(12, h * 0.42)), weight: .bold)
        statusIcon.symbolConfiguration = .init(pointSize: label.font.pointSize, weight: .semibold)
        // The slot is wide enough for the plate beside the stop button when the bar has the room; on
        // a narrower bar the label is left out and the slot is the badge's width in every state
        let plate = Double(actingLabel.plateWidth)
        actingLabelFits = TrailingSlot.labelFits(barWidth: Double(panel.frame.width), plateWidth: plate)
        slotWidth?.constant = CGFloat(TrailingSlot.width(plateWidth: plate, labelFits: actingLabelFits))
        // At once, not on the next tick: a plate left showing would lie over the buttons of a bar made narrower
        updateActingLabelVisibility()
        updatePreparingLabelVisibility()
    }

    /// The bar's tint over its material: as dark as the user chose (opaque while "Reduce
    /// transparency" is on), or red while stopped.
    func barColor(stopped: Bool) -> NSColor {
        let alpha = surfaceAlpha(CGFloat(settings.value("bar.opacity")))
        return stopped
            ? NSColor(calibratedRed: 0.70, green: 0.08, blue: 0.10, alpha: max(0.66, alpha))
            : NSColor(calibratedRed: 0.03, green: 0.04, blue: 0.08, alpha: alpha)
    }

    /// Tint and outline of the bar. The outline carries no colour: on the bar colour is kept for
    /// the stop button. With "Increase contrast" it is a full line.
    func applyBarColor() {
        let contrast = DisplayOptions.increaseContrast
        box.layer?.backgroundColor = barColor(stopped: isStopOn()).cgColor
        box.layer?.borderWidth = surfaceBorderWidth
        box.layer?.borderColor = NSColor.white.withAlphaComponent(contrast ? 1 : 0.14).cgColor
        divider.layer?.backgroundColor = NSColor.white.withAlphaComponent(contrast ? 1 : 0.35).cgColor
    }

    /// Show a symbol before the status line, or none (the agent's own narration has none).
    func setStatusIcon(_ symbol: String?, tint: NSColor) {
        statusIcon.image = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
        statusIcon.contentTintColor = tint
        statusIconWidth?.constant = symbol == nil ? 0 : ceil(label.font.pointSize * 1.45)
        statusIconGap?.constant = symbol == nil ? 0 : 5
    }

    func placeStatusBar() {
        guard !positioned, let screen = NSScreen.main else { return }
        positioned = true
        let f = screen.frame
        var w: CGFloat = min(1240, f.width - 40)
        if let saved = try? String(contentsOfFile: widthPath, encoding: .utf8), let v = Double(saved.trimmingCharacters(in: .whitespacesAndNewlines)) {
            w = CGFloat(v)
        }
        var origin = NSPoint(x: f.midX - w / 2, y: f.minY + 22)
        if let saved = try? String(contentsOfFile: positionPath, encoding: .utf8) {
            let parts = saved.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
            if parts.count == 2 { origin = NSPoint(x: parts[0], y: parts[1]) }
        }
        var h = HUD.defaultBarHeight
        if let saved = try? String(contentsOfFile: heightPath, encoding: .utf8), let v = Double(saved.trimmingCharacters(in: .whitespacesAndNewlines)) {
            h = CGFloat(v)
        }
        panel.setFrame(NSRect(x: origin.x, y: origin.y, width: w, height: h), display: true)
        layoutBarForHeight()
    }

    /// Change the bar's height from its top or bottom edge (the opposite edge stays put) and remember it.
    func resizeBarHeight(to proposed: NSRect) {
        var frame = panel.frame
        let height = min(max(22, proposed.height), 400)
        // Dragging the bottom edge moves the origin; dragging the top edge leaves it
        if proposed.minY != frame.minY { frame.origin.y = frame.maxY - height }
        frame.size.height = height
        panel.setFrame(frame, display: true)
        layoutBarForHeight()
        try? "\(height)".write(toFile: heightPath, atomically: true, encoding: .utf8)
        try? "\(frame.origin.x),\(frame.origin.y)".write(toFile: positionPath, atomically: true, encoding: .utf8)
    }

    /// Change the bar's width from the right-edge handle and remember it.
    func resizeBar(to width: CGFloat) {
        guard let screen = NSScreen.main else { return }
        var frame = panel.frame
        frame.size.width = min(max(480, width), screen.frame.maxX - frame.minX)
        panel.setFrame(frame, display: true)
        layoutBarForHeight()
        try? "\(frame.width)".write(toFile: widthPath, atomically: true, encoding: .utf8)
    }

    /// Settings → bar → reset: back to the bottom centre at the default width and height.
    func resetBarFrame() {
        try? FileManager.default.removeItem(atPath: positionPath)
        try? FileManager.default.removeItem(atPath: widthPath)
        try? FileManager.default.removeItem(atPath: heightPath)
        positioned = false
        placeStatusBar()
    }

    func screenRect(of view: NSView) -> NSRect { panel.convertToScreen(view.convert(view.bounds, to: nil)) }

    /// Show the prompt's button on the bar while a question is open, and take it away afterwards.
    /// Called by {@link HUD.updateAsk} on every refresh tick.
    func setAskButton(shown: Bool) {
        guard askButton.isHidden == shown else { return }
        askButton.isHidden = !shown
        askButtonWidth?.constant = shown ? 38 : 0
        askButtonGap?.constant = shown ? -6 : 0
        if !shown {
            askButton.isActive = false
            askButton.badgeColor = nil
        }
    }

    /// True when the bar takes the pointer at a point on screen: over a control or a handle.
    ///
    /// Why it exists: the bar lets every click through to the app underneath except over its
    /// controls, and what counts as "over a control" is this one rule. The state badge and the
    /// acting label's plate are labels and are not in it. Called by {@link HUD.updateClickThrough}
    /// on the fast timer with the pointer's place; the acting check asks it at the plate's centre
    /// and at the stop button's.
    ///
    /// @param point - A point in screen coordinates.
    /// @returns True over a button that shows, the grip, the resize handle or a height handle.
    func barTakesPointer(at point: NSPoint) -> Bool {
        // The stop button takes the pointer only while it shows; the state badge and the acting label let clicks through
        let controls: [NSView] = [explainButton, mirrorButton, settingsButton, resizeHandle, grip]
            + (stopButton.isHidden ? [] : [stopButton]) + (askButton.isHidden ? [] : [askButton])
        var hot = controls.map { screenRect(of: $0).insetBy(dx: -4, dy: -4) }
        // The height handles are thin on purpose: only a few points along each edge take the pointer
        hot += [barTopHandle, barBottomHandle].map { screenRect(of: $0).insetBy(dx: 0, dy: -2) }
        return hot.contains { $0.contains(point) }
    }

    /// Accept mouse events only over the controls and the handles; everything else clicks through.
    func updateClickThrough() {
        // Hidden by the user's shortcut: the bar is concealed and lets every click through
        guard !hudHidden else { return }
        let mouse = NSEvent.mouseLocation
        askButton.isHovered = !askButton.isHidden && screenRect(of: askButton).contains(mouse)
        explainButton.isHovered = screenRect(of: explainButton).contains(mouse)
        mirrorButton.isHovered = screenRect(of: mirrorButton).contains(mouse)
        settingsButton.isHovered = screenRect(of: settingsButton).contains(mouse)
        stopButton.isHovered = !stopButton.isHidden && screenRect(of: stopButton).contains(mouse)
        let dragging = NSEvent.pressedMouseButtons & 1 == 1 && !panel.ignoresMouseEvents
        panel.ignoresMouseEvents = !(barTakesPointer(at: mouse) || dragging)
        // The bar ignores the pointer until it rests on a control, so a tracking area misses a pointer
        // that arrived meanwhile: this polling also shows the cursor of the grip and of the three edges
        let edge: HoverCursorView? = screenRect(of: resizeHandle).contains(mouse) ? resizeHandle
            : screenRect(of: grip).contains(mouse) ? grip
            : [barTopHandle, barBottomHandle].first { screenRect(of: $0).insetBy(dx: 0, dy: -2).contains(mouse) }
        if let edge, panel.isVisible {
            edge.hoverCursor.set()
            barEdgeHovered = true
        } else if barEdgeHovered, !dragging {
            barEdgeHovered = false
            NSCursor.arrow.set()
        }
    }

    /// What the session is doing right now, held steady: between two performed steps the agent often
    /// reads or checks something for a second or two, and a stop button and a screen border that
    /// blink off and on would say "you may use the Mac" when the next key press is a moment away.
    /// So "acting" lasts a few seconds past its last sign, unless the agent has started to wait. Other
    /// work after that, until a wait or a stop, is the agent preparing its next stretch.
    ///
    /// @returns The state for the bar's trailing end and the screen border (see {@link Activity}).
    func currentActivity() -> Activity {
        let step = ActivityRule.step(raw: rawActivity(), lastPerformingAt: lastPerformingAt, now: Date(), bridge: modBusy != nil)
        lastPerformingAt = step.lastPerformingAt
        return step.shown
    }

    /// The state as the files say it this instant, from the bridge's turn state, the class of its
    /// newest tool call and the times `dw` last acted or narrated.
    private func rawActivity() -> Activity {
        if isStopOn() { return .stopped }
        let tool = mtime(toolClassPath)
        let action = mtime(actionStampPath), narration = mtime(narrationStampPath)
        /// True when `dw` did that since the newest tool call began (without a tool class from the
        /// bridge: within the last seconds).
        func since(_ stamp: Date?) -> Bool {
            guard let stamp else { return false }
            return tool.map { stamp >= $0 } ?? (Date().timeIntervalSince(stamp) < 15)
        }
        guard let busy = modBusy else {
            // No bridge: only `dw` itself tells. Recent action or narration counts as the walkthrough acting
            let recent = [action, narration].compactMap { $0 }.max().map { Date().timeIntervalSince($0) < 15 } ?? false
            return recent ? .performing : (exists(askPath) ? .waiting : .other)
        }
        // The turn has ended: the agent waits for the user, or for something it started in the background
        if !busy { return .waiting }
        // Keys, clicks and window moves outrank everything: this is when a stop button is needed
        if since(action) { return .performing }
        let toolClass = ((try? String(contentsOfFile: toolClassPath, encoding: .utf8)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if toolClass == "skill" { return .skill }
        if toolClass == "waiting" { return .waiting }
        return since(narration) ? .performing : .other
    }

    /// Show who has the Mac: the border and the acting label while the agent has it, the stop button
    /// while the walkthrough acts (or was stopped), the preparing label between two stretches of a
    /// walkthrough, the state badge otherwise; and say a change of hands to VoiceOver.
    ///
    /// Called by {@link HUD.refresh} on every tick. The border and the label are worked out again
    /// each time, because the mode, the bar's width and the notch change what shows while the state
    /// stays the same; only the stop button and the badge follow the state alone.
    ///
    /// @param activity - The session's state ({@link HUD.currentActivity}).
    /// @param modeLine - The status line of a mode that changed in this refresh (stopped, typing,
    ///   running again); nil when the mode did not change.
    func applyActivity(_ activity: Activity, modeLine: String?) {
        let changed = activity != lastActivity
        lastActivity = activity
        // Every tick: a screen that was connected or rearranged gets its border too
        updatePerformingBorder()
        updateActingLabelVisibility()
        // One line for VoiceOver per refresh: a change of hands, a changed mode's own line, or both
        let handoff = ActingRule.handoff(performing: activity == .performing, typing: lastMode == "typing")
        if let line = ActingRule.spokenLine(before: lastHandoff, after: handoff, modeLine: modeLine) { announce(line) }
        lastHandoff = handoff
        if changed {
            let button = activity == .performing || activity == .stopped
            stopButton.isHidden = !button
            stateBadge.isHidden = button
            if !button { stateBadge.show(activity) }
        }
        // Every tick, after the switches above: the preparing plate and the badge share a place, and
        // the bar's width and the notch, not the state alone, decide between them
        updatePreparingLabelVisibility()
    }

    /// Show the preparing plate while the agent prepares the next stretch of a walkthrough and the
    /// plate has room in a place that can be read; the state badge (その他作業中) stands in otherwise.
    ///
    /// Called by {@link HUD.applyActivity} on every refresh tick and by {@link HUD.layoutBarForHeight}
    /// when the bar's frame changes. {@link ActingRule.showsPreparingLabel} decides.
    func updatePreparingLabelVisibility() {
        let plate = screenRect(of: preparingLabel)
        let underNotch = notchRect().map { ActingRule.underNotch(plate: plate, notch: $0, margin: ActingRule.notchMargin) } ?? false
        let preparing = lastActivity == .preparing
        let shows = ActingRule.showsPreparingLabel(preparing: preparing, fits: actingLabelFits, underNotch: underNotch)
        // Set only on a change: the label's light starts over each time it appears
        if preparingLabel.isHidden == shows { preparingLabel.isHidden = !shows }
        // While preparing the badge takes the place of a plate without room; in every other state
        // applyActivity has set it
        if preparing, stateBadge.isHidden != shows { stateBadge.isHidden = shows }
    }

    /// Show the acting label's plate while the agent has the Mac and the plate has room in a place
    /// that can be read; hide it otherwise.
    ///
    /// Called by {@link HUD.applyActivity} on every refresh tick and by {@link HUD.layoutBarForHeight}
    /// when the bar's frame changes. {@link ActingRule.showsLabel} decides.
    func updateActingLabelVisibility() {
        let plate = screenRect(of: actingLabel)
        let underNotch = notchRect().map { ActingRule.underNotch(plate: plate, notch: $0, margin: ActingRule.notchMargin) } ?? false
        let shows = ActingRule.showsLabel(performing: lastActivity == .performing, typing: lastMode == "typing",
                                          fits: actingLabelFits, underNotch: underNotch)
        // Set only on a change: the label's light starts over each time it appears
        if actingLabel.isHidden == shows { actingLabel.isHidden = !shows }
    }

    /// Ask the acting label and the preparing label for their next frame. Called by the fast timer;
    /// a hidden label asks for none.
    func updateActingLabel() {
        // Hidden with the HUD's shortcut: nothing is drawn again while nobody can see it
        guard !hudHidden else { return }
        actingLabel.advance()
        preparingLabel.advance()
    }

    /// Give the acting label and the preparing label their form: whether their light and dots run
    /// (the setting `bar.shimmer`, "Reduce motion"), and "Increase contrast".
    ///
    /// Called when the bar is built, when the setting changes ({@link HUD.applySetting}) and when a
    /// display setting changes ({@link HUD.applyDisplayOptions}).
    func applyActingLabelLook() {
        let animates = ActingTiming.animates(settingOn: settings.isOn("bar.shimmer"), reduceMotion: DisplayOptions.reduceMotion)
        for plate in [actingLabel, preparingLabel] {
            plate.animates = animates
            plate.increaseContrast = DisplayOptions.increaseContrast
        }
    }

    /// The chat button: bring the mirror here when it is open on another desktop, otherwise show or hide it.
    @objc func toggleMirror() {
        if settings.isOn("mirror.visible"), mirror.isOnAnotherSpace {
            mirror.orderFrontOnActiveSpace()
        } else {
            settings.toggle("mirror.visible")
        }
    }

    /// The book button: bring the explainer forward when it is open on another desktop or another
    /// window covers it (the button is then not lit, see {@link Explainer.isInSight}), otherwise show or hide it.
    @objc func toggleExplainer() {
        if settings.isOn("explain.visible"), explainer.isOnAnotherSpace || explainer.isCovered {
            explainer.bringToFront()
        } else {
            settings.toggle("explain.visible")
        }
    }

    /// Show that the status line changed.
    ///
    /// The line changes many times a minute at the edge of the user's vision, all day, so a new line
    /// only fades in. The bar flashes once when the mode itself changes (stopped, the user typing),
    /// and not at all while "Reduce motion" is on.
    ///
    /// @param modeChanged - True when the mode changed, not only the text.
    /// @param flashColor - Colour of the flash for the new mode.
    /// @param base - The bar's tint after the change.
    func playChangeEffect(modeChanged: Bool, flashColor: NSColor, base: NSColor) {
        guard let layer = box.layer else { return }
        let fade = CATransition()
        fade.type = .fade
        fade.duration = DisplayOptions.reduceMotion ? 0.15 : 0.2
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        label.layer?.add(fade, forKey: "change")
        statusIcon.layer?.add(fade, forKey: "change")
        layer.backgroundColor = base.cgColor
        guard modeChanged, settings.isOn("bar.flash"), !DisplayOptions.reduceMotion else { return }
        let flash = CABasicAnimation(keyPath: "backgroundColor")
        flash.fromValue = flashColor.withAlphaComponent(0.45).hudCG
        flash.toValue = base.cgColor
        flash.duration = 0.3
        flash.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(flash, forKey: "flash")
    }

    /// Say a change of the bar's state to VoiceOver. Used for the changes that matter (stopped, the
    /// agent waits for the user, a question arrived, control of the Mac changing hands), not for
    /// every line. The line goes through {@link HUD.speak}.
    func announce(_ text: String) {
        speak(text)
    }
}
