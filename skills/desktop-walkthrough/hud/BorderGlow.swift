// Shape, colour and fade of the screen border as plain functions: the outline's distance field,
// the fall-off of the glow, the stretchable image Border.swift hands to a layer, and one step of
// the fade. Foundation only: scripts/hud-unit compiles this file without the rest of the HUD.
import Foundation

/// The glowing blue border around every screen while the agent has the Mac.
///
/// Why it exists: the border is drawn from one small image that a layer stretches over the screen,
/// and the image's pixels are numbers a test can check without a screen (U11 to U17). The numbers
/// were measured from the owner's reference capture. Read by {@link HUD.updatePerformingBorder},
/// which builds the image per screen, and by {@link HUD.stepBorderFade}.
enum BorderGlow {
    /// The border's colour as sRGB bytes (`#409CFF`), line and glow alike.
    ///
    /// This blue means "the agent has the Mac": it is the glow at the edge of the screen and is
    /// used for nothing else. The Mirror's blue ({@link accent}) is a thin line on a window and
    /// means the conversation.
    static let red: UInt8 = 64
    static let green: UInt8 = 156
    static let blue: UInt8 = 255
    /// Corner radius of the outline, in points: the reference's, not the floating surfaces'.
    static let cornerRadius = 15.0
    /// Points the glow reaches inside the line; beyond it the screen is clear.
    static let reach = 48.0
    /// The widest line the image is built for, in points: the top of the setting `border.width`.
    static let widestLine = 8.0
    /// Points of the image that are never stretched, on every side: more than the widest line
    /// with the reach, and more than the corner radius.
    static let cap = 64.0
    /// Side of the stretchable image in points: a cap on each side and one point between them.
    static let side = 129.0
    /// Seconds the border takes to fade in or out.
    static let fade = 0.2

    /// Distance from a point to the outline of a rounded square.
    ///
    /// The usual rounded-box distance with its sign turned, so that the inside counts up from the
    /// outline.
    ///
    /// @param x - The point's distance from the square's left edge, in points.
    /// @param y - The point's distance from the square's top edge.
    /// @param side - Side of the square.
    /// @param radius - Corner radius of the square.
    /// @returns Points to the outline: positive inside, negative outside.
    static func depth(x: Double, y: Double, side: Double, radius: Double) -> Double {
        let half = side / 2 - radius
        let qx = abs(x - side / 2) - half
        let qy = abs(y - side / 2) - half
        return radius - (hypot(max(qx, 0), max(qy, 0)) + min(max(qx, qy), 0))
    }

    /// Opacity of the border at a depth inside the outline.
    ///
    /// The line is opaque so that it shows over any page; the glow starts at 42% just inside it and
    /// falls off as the reference's does (within 0.03 of its nine measured points).
    ///
    /// @param depth - Points inside the outline; negative is outside.
    /// @param lineWidth - Width of the opaque line, in points.
    /// @param glow - False with "Reduce transparency" or "Increase contrast": the line alone.
    /// @returns 1 across the line, the glow inside it up to {@link BorderGlow.reach}, 0 elsewhere.
    static func alpha(depth: Double, lineWidth: Double, glow: Bool) -> Double {
        // Outside the outline nothing is drawn
        if depth < 0 { return 0 }
        if depth < lineWidth { return 1 }
        let inside = depth - lineWidth
        if !glow || inside > reach { return 0 }
        return 0.29 * exp(-inside / 1.6) + 0.13 * exp(-inside * inside / 512)
    }

    /// Width of the line on one screen, in points.
    ///
    /// Why it exists: the width is the user's choice (the setting `border.width`, two points unless
    /// changed), and the display and the image bound it. `settings.json` is read as it is, so a value
    /// edited by hand can lie far above the slider's top; the image keeps its middle clear only for
    /// lines up to {@link BorderGlow.widestLine}, and a wider line spreads the glow over the stretched
    /// middle until the whole screen is blue. Called by {@link HUD.applyBorderImage} (through
    /// `performingBorderWidth`) for every screen, on every refresh tick and when the setting changes.
    ///
    /// @param chosen - The setting `border.width`, in points, as it is stored.
    /// @param scale - Pixels per point of the screen; one physical pixel is the thinnest line drawn.
    /// @param increaseContrast - The system's "Increase contrast": the line is at least two points.
    /// @returns The chosen width, at least one physical pixel (two points with "Increase contrast"),
    ///   and at most {@link BorderGlow.widestLine}.
    ///
    /// @example
    /// ```swift
    /// BorderGlow.lineWidth(chosen: 64, scale: 2, increaseContrast: false)  // 8
    /// ```
    static func lineWidth(chosen: Double, scale: Double, increaseContrast: Bool) -> Double {
        // Thinner than one physical pixel is drawn as a faint blur
        let visible = max(chosen, 1 / max(1, scale))
        let wanted = increaseContrast ? max(2, visible) : visible
        // Above the slider's top (a settings.json edited by hand): the widest line the image is built for
        return min(widestLine, wanted)
    }

    /// The stretchable image of the border.
    ///
    /// Called by {@link HUD.updatePerformingBorder} when a screen's scale, the line's width or the
    /// glow differs from what its image was built for.
    ///
    /// @param scale - Pixels per point of the screen the image is for.
    /// @param lineWidth - Width of the opaque line, in points.
    /// @param glow - False with "Reduce transparency" or "Increase contrast".
    /// @returns Premultiplied RGBA bytes in sRGB, `side · scale` pixels square, rows from the top.
    ///
    /// @example
    /// ```swift
    /// let bytes = BorderGlow.pixels(scale: 2, lineWidth: 2, glow: true)  // 258 × 258 × 4 bytes
    /// ```
    static func pixels(scale: Int, lineWidth: Double, glow: Bool) -> [UInt8] {
        let scale = max(1, scale)
        let count = Int(side) * scale
        var bytes = [UInt8](repeating: 0, count: count * count * 4)
        for row in 0..<count {
            for column in 0..<count {
                // The pixel's centre, in points
                let x = (Double(column) + 0.5) / Double(scale)
                let y = (Double(row) + 0.5) / Double(scale)
                let inside = depth(x: x, y: y, side: side, radius: cornerRadius)
                // A pixel that the outline crosses takes a part of the line: a smooth corner
                let coverage = min(max(inside * Double(scale) + 0.5, 0), 1)
                let opacity = alpha(depth: max(inside, 0), lineWidth: lineWidth, glow: glow) * coverage
                let offset = (row * count + column) * 4
                bytes[offset] = UInt8((Double(red) * opacity).rounded())
                bytes[offset + 1] = UInt8((Double(green) * opacity).rounded())
                bytes[offset + 2] = UInt8((Double(blue) * opacity).rounded())
                bytes[offset + 3] = UInt8((255 * opacity).rounded())
            }
        }
        return bytes
    }

    /// True when the border has its glow, false when it is the line alone.
    ///
    /// "Reduce transparency" asks for no see-through glow. "Increase contrast" asks for a crisp
    /// edge: over a light page the glow beside the line softens it (2.8:1 down to about 2:1).
    /// Called by {@link HUD.updatePerformingBorder} for every screen's image.
    ///
    /// @param reduceTransparency - The system's "Reduce transparency" display setting.
    /// @param increaseContrast - The system's "Increase contrast" display setting.
    /// @returns False when either setting is on.
    static func glows(reduceTransparency: Bool, increaseContrast: Bool) -> Bool {
        !(reduceTransparency || increaseContrast)
    }

    /// Seconds a fade of the border lasts.
    ///
    /// @param reduceMotion - The system's "Reduce motion" display setting.
    /// @param hudHidden - The user has hidden the HUD with its shortcut: it goes and comes at once.
    /// @returns {@link BorderGlow.fade}, or 0 when the border must appear and go at once.
    static func fadeDuration(reduceMotion: Bool, hudHidden: Bool) -> Double {
        reduceMotion || hudHidden ? 0 : fade
    }

    /// The border's opacity one timer tick later.
    ///
    /// Why it exists: the fade is plain state that a timer steps, not an animation of the window
    /// server, so a change of the target turns it around from where it is and a check can read it.
    /// Called by {@link HUD.stepBorderFade} on the fast timer.
    ///
    /// @param current - The opacity now, 0 to 1.
    /// @param target - The opacity wanted, 0 or 1.
    /// @param dt - Seconds since the previous tick.
    /// @param duration - Seconds a whole fade lasts ({@link BorderGlow.fadeDuration}).
    /// @returns `current` moved toward `target` by `dt / duration`, never past it; `target` at
    ///   once when `duration` is 0.
    static func fadeStep(current: Double, target: Double, dt: Double, duration: Double) -> Double {
        guard duration > 0 else { return target }
        let step = max(0, dt) / duration
        let next = current < target ? min(target, current + step) : max(target, current - step)
        // A hair short of the target is the target: four steps of a quarter must end the fade
        return abs(next - target) < 1e-9 ? target : next
    }
}
