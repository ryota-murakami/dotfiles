// Screen border of the HUD: a glowing blue line around every screen while the agent has the Mac,
// the way an agent marks the page it operates. It says "the agent is driving this Mac now: using it
// yourself would collide". The border's shape, colour and fade are plain functions in
// BorderGlow.swift; this file gives each screen a click-through window that shows them.
// Methods of the HUD class.
import AppKit

/// What a border window's image was built for. A window gets a new image only when one of these
/// differs for its screen.
struct BorderImageKey: Equatable {
    /// Pixels per point of the screen.
    let scale: Int
    /// Width of the opaque line, in points.
    let lineWidth: Double
    /// False with "Reduce transparency" or "Increase contrast": the line alone.
    let glow: Bool
}

extension HUD {
    // MARK: screen border

    /// Decide whether the border shows, and keep one window per screen in step with the displays.
    ///
    /// Why it exists: the user switched to another app in the middle of a performed step, the agent's
    /// keys were refused or went nowhere and the step fell apart; while the agent only waits, edits
    /// its skill or checks something, the user is free to use the Mac. The stop button says the same
    /// at one end of the bar; the border says it wherever the user is looking.
    /// It takes no argument: {@link ActingRule.showsBorder} decides from the state and the mode the
    /// HUD last saw, so every caller gets the same answer. Called by {@link HUD.applyActivity} on
    /// every refresh tick (a display that was connected or rearranged is followed), and by
    /// {@link HUD.applySetting} and {@link HUD.applyDisplayOptions}.
    /// It only sets what is wanted; {@link HUD.stepBorderFade} moves the opacity there.
    func updatePerformingBorder() {
        let wanted = ActingRule.showsBorder(performing: lastActivity == .performing, typing: lastMode == "typing",
                                            hudHidden: hudHidden, settingOn: settings.isOn("border.performing"))
        borderTarget = wanted ? 1 : 0
        // Hidden or shown with the HUD's shortcut, or "Reduce motion": the border goes and comes at once
        let hiddenChanged = hudHidden != borderHudHidden
        borderHudHidden = hudHidden
        if BorderGlow.fadeDuration(reduceMotion: DisplayOptions.reduceMotion, hudHidden: hudHidden || hiddenChanged) == 0 {
            borderOpacity = borderTarget
        }
        // Neither wanted nor on its way out: no window stays on screen
        guard wanted || borderOpacity > 0 else {
            for window in performingBorders where window.isVisible { window.orderOut(nil) }
            return
        }
        let screens = NSScreen.screens
        // One click-through window per screen, created when a screen appears
        while performingBorders.count < screens.count {
            performingBorders.append(makeBorderWindow())
            performingBorderImages.append(nil)
        }
        for (index, window) in performingBorders.enumerated() {
            guard index < screens.count else {
                if window.isVisible { window.orderOut(nil) }
                continue
            }
            let screen = screens[index]
            if window.frame != screen.frame { window.setFrame(screen.frame, display: true) }
            applyBorderImage(at: index, on: screen)
            // A window made for a screen that was connected meanwhile takes the current opacity at once
            window.alphaValue = CGFloat(borderOpacity)
            if !window.isVisible { window.orderFrontRegardless() }
        }
    }

    /// Move the border's opacity one step toward what is wanted.
    ///
    /// Why it exists: the border fades in and out over 0.2 s, and the fade is plain state stepped by
    /// a timer, not an animation of the window server: a change of mind turns it around from where
    /// it is, and a check can read it. Called by the fast timer; the time passed is read from
    /// {@link HUD.actingClock}.
    func stepBorderFade() {
        let now = actingClock()
        let passed = now - (borderFadeTick ?? now)
        borderFadeTick = now
        guard borderOpacity != borderTarget else { return }
        let duration = BorderGlow.fadeDuration(reduceMotion: DisplayOptions.reduceMotion, hudHidden: hudHidden)
        borderOpacity = BorderGlow.fadeStep(current: borderOpacity, target: borderTarget, dt: passed, duration: duration)
        for window in performingBorders { window.alphaValue = CGFloat(borderOpacity) }
        // Faded out: the windows leave the screen. Not at the start of a fade in, which is at 0 too
        if borderOpacity == 0, borderTarget == 0 {
            for window in performingBorders where window.isVisible { window.orderOut(nil) }
        }
    }

    /// Give one border window the image for its screen, when the one it has was built for something else.
    ///
    /// @param index - Index of the window in {@link HUD.performingBorders}.
    /// @param screen - The screen the window surrounds.
    private func applyBorderImage(at index: Int, on screen: NSScreen) {
        let key = BorderImageKey(scale: max(1, Int(screen.backingScaleFactor.rounded(.up))),
                                 lineWidth: Double(performingBorderWidth(on: screen)),
                                 glow: BorderGlow.glows(reduceTransparency: DisplayOptions.reduceTransparency,
                                                        increaseContrast: DisplayOptions.increaseContrast))
        guard performingBorderImages[index] != key, let layer = performingBorders[index].contentView?.layer else { return }
        let side = Int(BorderGlow.side) * key.scale
        let bytes = Data(BorderGlow.pixels(scale: key.scale, lineWidth: key.lineWidth, glow: key.glow))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let provider = CGDataProvider(data: bytes as CFData),
              let image = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
                                  space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return }
        layer.contents = image
        // A hosted layer's scale is ours to keep: it says how many of the image's pixels are one point
        layer.contentsScale = CGFloat(key.scale)
        performingBorderImages[index] = key
    }

    /// Width of the line on one screen, in points.
    ///
    /// Why it exists: the width is the user's choice (the setting `border.width`, two points unless
    /// changed), and two rules of the display bound it. Called by {@link HUD.applyBorderImage}
    /// for every screen, on every refresh tick and when the setting changes.
    ///
    /// @param screen - The screen the line surrounds; its scale gives the size of one physical pixel.
    /// @returns The chosen width, at least one physical pixel, and at least two points with "Increase contrast".
    private func performingBorderWidth(on screen: NSScreen) -> CGFloat {
        let chosen = CGFloat(settings.value("border.width"))
        // Thinner than one physical pixel is drawn as a faint blur
        let visible = max(chosen, 1 / max(1, screen.backingScaleFactor))
        return DisplayOptions.increaseContrast ? max(2, visible) : visible
    }

    /// A transparent window that only shows the border's image and lets every click through.
    private func makeBorderWindow() -> NSPanel {
        let window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        // Above the menu bar and the Dock, like the bar; not screen-saver level (that blocks Space switching)
        window.level = .statusBar
        window.collectionBehavior = hudCollectionBehavior
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.hidesOnDeactivate = false
        let outline = NSView()
        // A layer of its own, given before wantsLayer: AppKit may replace the contents of a layer it
        // manages. One small image is stretched over the screen: its corners and edges keep their
        // size, and only the one point in its middle grows
        let layer = CALayer()
        layer.contentsGravity = .resize
        let cap = CGFloat(BorderGlow.cap / BorderGlow.side)
        layer.contentsCenter = CGRect(x: cap, y: cap, width: CGFloat(1 / BorderGlow.side), height: CGFloat(1 / BorderGlow.side))
        outline.layer = layer
        outline.wantsLayer = true
        window.contentView = outline
        return window
    }
}
