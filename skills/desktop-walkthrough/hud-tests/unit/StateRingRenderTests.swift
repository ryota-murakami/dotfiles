// Render tests of hud/StateRing.swift (V5 to V7, V9 to V17): the state ring and its words drawn off
// screen at scale 2 with the clock set by the test, and what the two views tell assistive tools and
// the pointer. A ring of 28 points is 56 pixels across; its centre is pixel (28, 28), and the middle
// of Claude's arc runs 25.25 pixels from it. V1 to V4 and V8 held the acting label's band of light
// and dots; they went with the label.
import AppKit

/// Pixels per point of every drawing below.
private let scale = 2
/// Diameter of the ring on a bar of 34 points or more, in points.
private let ringSize: CGFloat = 28
/// Height of the words' plate on a bar of 34 points or more, in points.
private let wordsHeight: CGFloat = 26

/// A clock the test sets.
private final class Clock { var value = 0.0 }

/// Make a ring as the HUD does, on a clock that stands at 0, showing a look.
///
/// @param look - What the ring shows; an acting look with its arc starts the arc at 0.
/// @param increaseContrast - True for the Increase contrast form.
/// @returns The ring and the clock that drives it.
private func makeRing(_ look: StateRing.Look, increaseContrast: Bool = false) -> (ring: StateRing, clock: Clock) {
    let clock = Clock()
    let ring = StateRing(frame: NSRect(x: 0, y: 0, width: ringSize, height: ringSize))
    ring.now = { clock.value }
    ring.increaseContrast = increaseContrast
    ring.look = look
    return (ring, clock)
}

/// Draw the ring at a moment of its clock.
private func draw(_ made: (ring: StateRing, clock: Clock), at moment: Double) -> PixelGrid? {
    made.clock.value = moment
    return PixelGrid.drawing(of: made.ring, scale: scale)
}

/// The pixel in the middle of Claude's arc at an angle, in degrees clockwise from the top.
private func onTheArc(_ grid: PixelGrid, degrees: Double) -> (red: Int, green: Int, blue: Int, alpha: Int) {
    let radians = degrees * .pi / 180
    let x = Int((28 + 25.25 * sin(radians)).rounded()), y = Int((28 - 25.25 * cos(radians)).rounded())
    return grid.colour(x, y)
}

/// True for a pixel of Claude's orange arc: opaque enough, red well above blue, green above the stop's red.
private func isOrange(_ pixel: (red: Int, green: Int, blue: Int, alpha: Int)) -> Bool {
    pixel.alpha >= 200 && pixel.red >= 200 && pixel.green >= 110 && pixel.red - pixel.blue >= 50
}

/// Make the words as the HUD does, all the way out at once (no growing), on a clock at 0.
private func makeWords(_ words: String, increaseContrast: Bool = false, animates: Bool = false) -> (words: RingWords, clock: Clock) {
    let clock = Clock()
    let view = RingWords(frame: .zero)
    view.now = { clock.value }
    view.animates = animates
    view.increaseContrast = increaseContrast
    view.words = words
    view.frame = NSRect(x: 0, y: 0, width: view.plateWidth, height: wordsHeight)
    view.setWanted(true)
    return (view, clock)
}

/// Relative luminance of an sRGB colour, as WCAG defines it.
private func luminance(_ red: Int, _ green: Int, _ blue: Int) -> Double {
    func linear(_ channel: Int) -> Double {
        let value = Double(channel) / 255
        return value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
}

/// V9 to V14 and V17: what the state ring draws, and what it is to assistive tools.
func stateRingRenderTests(_ report: TestReport) {
    report.test("V9", "while the agent acts the ring is a red stop with a white square, and Claude's orange arc runs behind its head at the top") { expect in
        // Arrange
        let made = makeRing(.acting(arc: true))
        // Act
        let grid = draw(made, at: 0)
        // Assert
        guard let grid else { return expect.isTrue(false, found: "no drawing", expected: "a bitmap of the ring") }
        let centre = grid.colour(28, 28), core = grid.colour(42, 28)
        expect.equal([centre.red, centre.green, centre.blue, centre.alpha], [255, 255, 255, 255], "the stop's square at the centre")
        expect.isTrue(abs(core.red - 255) <= 6 && abs(core.green - 69) <= 6 && abs(core.blue - 58) <= 6 && core.alpha == 255,
                      found: "7 pt right of the centre: \(core)", expected: "the stop's red, 255, 69, 58")
        expect.isTrue(isOrange(onTheArc(grid, degrees: -10)), found: "10° before the arc's head: \(onTheArc(grid, degrees: -10))", expected: "orange")
        expect.equal(onTheArc(grid, degrees: 90).alpha, 0, "opacity a quarter turn ahead of the head (no arc there)")
    }

    report.test("V10", "Claude's arc turns with the clock: half a turn later its head is at the bottom") { expect in
        // Arrange
        let made = makeRing(.acting(arc: true))
        // Act
        let atTheStart = draw(made, at: 0)
        let halfATurn = draw(made, at: 0.55)
        // Assert
        guard let atTheStart, let halfATurn else { return expect.isTrue(false, found: "no drawing", expected: "bitmaps of the ring") }
        expect.isTrue(isOrange(onTheArc(atTheStart, degrees: 270)) && !isOrange(onTheArc(atTheStart, degrees: 90)),
                      found: "at 0 s, left \(onTheArc(atTheStart, degrees: 270)), right \(onTheArc(atTheStart, degrees: 90))",
                      expected: "orange on the left (behind the head), nothing on the right")
        expect.isTrue(isOrange(onTheArc(halfATurn, degrees: 90)) && !isOrange(onTheArc(halfATurn, degrees: 270)),
                      found: "at 0.55 s, right \(onTheArc(halfATurn, degrees: 90)), left \(onTheArc(halfATurn, degrees: 270))",
                      expected: "orange on the right (behind the head), nothing on the left")
        expect.equal(made.ring.drawn?.angle ?? -1, 180, "the arc's angle in the last drawing")
    }

    report.test("V11", "while the user types the stop stays red and the arc is gone; a ring that stands still keeps its arc at the top") { expect in
        // Arrange
        let typing = makeRing(.acting(arc: false))
        let still = makeRing(.acting(arc: true))
        still.ring.spins = false
        // Act
        let typingGrid = draw(typing, at: 0.3)
        let stillGrid = draw(still, at: 0.55)
        // Assert
        guard let typingGrid, let stillGrid else { return expect.isTrue(false, found: "no drawing", expected: "bitmaps of the ring") }
        let core = typingGrid.colour(42, 28)
        expect.isTrue(core.red >= 240 && core.green <= 80, found: "7 pt right of the centre while typing: \(core)", expected: "the stop's red")
        let rim = [0.0, 90, 180, 270].map { onTheArc(typingGrid, degrees: $0).alpha }
        expect.equal(rim, [0, 0, 0, 0], "opacity on the arc's circle at the top, right, bottom and left while typing")
        expect.isTrue(isOrange(onTheArc(stillGrid, degrees: -10)) && !isOrange(onTheArc(stillGrid, degrees: 90)),
                      found: "a still ring at 0.55 s: before the top \(onTheArc(stillGrid, degrees: -10)), right \(onTheArc(stillGrid, degrees: 90))",
                      expected: "the head still at the top")
    }

    report.test("V12", "stopped, the ring is an outlined light circle with no red, lighter under the pointer") { expect in
        // Arrange
        let made = makeRing(.stopped)
        // Act
        let grid = draw(made, at: 0)
        made.ring.isHovered = true
        let hovered = draw(made, at: 0)
        // Assert
        guard let grid, let hovered else { return expect.isTrue(false, found: "no drawing", expected: "bitmaps of the ring") }
        let edge = grid.colour(1, 28)
        expect.isTrue(edge.alpha >= 190 && edge.red >= 240, found: "half a point inside the left edge: \(edge)", expected: "the white outline")
        var red = 0
        for y in 0..<grid.height { for x in 0..<grid.width where grid.colour(x, y).red - grid.colour(x, y).green >= 60 { red += 1 } }
        expect.equal(red, 0, "pixels with red well above green")
        let inside = grid.colour(16, 28).alpha, insideHovered = hovered.colour(16, 28).alpha
        expect.isTrue(insideHovered > inside, found: "opacity inside the circle: \(inside), under the pointer \(insideHovered)", expected: "more under the pointer")
    }

    report.test("V13", "waiting and other work show a grey symbol in a faint circle, skill work a purple one") { expect in
        // Arrange
        let waiting = makeRing(.state(.waiting)), skill = makeRing(.state(.skill))
        // Act
        let waitingGrid = draw(waiting, at: 0), skillGrid = draw(skill, at: 0)
        // Assert
        guard let waitingGrid, let skillGrid else { return expect.isTrue(false, found: "no drawing", expected: "bitmaps of the ring") }
        var coloured = 0, purple = 0, symbol = 0
        for y in 0..<waitingGrid.height {
            for x in 0..<waitingGrid.width {
                let pixel = waitingGrid.colour(x, y)
                if pixel.alpha >= 40, max(pixel.red, pixel.green, pixel.blue) - min(pixel.red, pixel.green, pixel.blue) > 12 { coloured += 1 }
                if pixel.alpha >= 100 { symbol += 1 }
                let other = skillGrid.colour(x, y)
                if other.alpha >= 100, other.blue >= 180, other.red >= 140, other.green <= 140 { purple += 1 }
            }
        }
        expect.equal(coloured, 0, "coloured pixels of the waiting ring")
        expect.isTrue(symbol >= 60, found: "pixels of the waiting symbol: \(symbol)", expected: "60 or more")
        expect.isTrue(purple >= 60, found: "purple pixels of the skill ring: \(purple)", expected: "60 or more")
        let edge = waitingGrid.colour(1, 28).alpha
        expect.isTrue((15...40).contains(edge), found: "opacity of the faint circle's edge: \(edge)", expected: "15 to 40 (white at 10%)")
    }

    report.test("V14", "with Increase contrast the ring gets a white outline") { expect in
        // Arrange
        let contrast = makeRing(.state(.waiting), increaseContrast: true)
        let actingContrast = makeRing(.acting(arc: true), increaseContrast: true)
        // Act
        let grid = draw(contrast, at: 0), actingGrid = draw(actingContrast, at: 0)
        // Assert
        guard let grid, let actingGrid else { return expect.isTrue(false, found: "no drawing", expected: "bitmaps of the ring") }
        let edge = grid.colour(1, 28)
        expect.isTrue(edge.alpha >= 150, found: "half a point inside the left edge with Increase contrast: \(edge)", expected: "an opacity of 150 or more")
        // The stop's disc starts 4 pt in: its outline is its outermost point
        let discEdge = actingGrid.colour(9, 28)
        expect.isTrue(discEdge.green >= 150, found: "the stop's edge with Increase contrast: \(discEdge)", expected: "light (a white outline over the red)")
    }

    report.test("V17", "the ring is a button for assistive tools while a click stops or clears, and static text naming the state otherwise") { expect in
        // Arrange
        var pressed = 0
        let acting = makeRing(.acting(arc: true)), typing = makeRing(.acting(arc: false))
        let stopped = makeRing(.stopped), waiting = makeRing(.state(.waiting))
        for ring in [acting.ring, typing.ring, stopped.ring, waiting.ring] { ring.onPress = { pressed += 1 } }
        // Act
        let names = [acting, typing, stopped, waiting].map { $0.ring.accessibilityLabel() ?? "" }
        let roles = [acting, stopped, waiting].map { $0.ring.accessibilityRole() }
        let presses = [acting, stopped, waiting].map { $0.ring.accessibilityPerformPress() }
        // Assert
        expect.equal(names, ["エージェントを停止（いま Claude が Mac を操作中）", "エージェントを停止", "停止を解除", "状態：待機中"],
                     "names while acting, while the user types, stopped, waiting")
        expect.equal(roles, [.button, .button, .staticText], "roles while acting, stopped, waiting")
        expect.equal(presses, [true, true, false], "a press by assistive tools acts while acting, stopped, waiting")
        expect.equal(pressed, 2, "presses that reached the HUD's stop")
    }
}

/// V5 to V7, V15 and V16: what the ring's words draw, and that they take no click.
func ringWordsRenderTests(_ report: TestReport) {
    report.test("V5", "with Increase contrast the words are white and the plate's rim is strong; without it the rim is faint") { expect in
        // Arrange
        let contrast = makeWords("その他作業中", increaseContrast: true)
        let plain = makeWords("その他作業中")
        // Act
        let grid = PixelGrid.drawing(of: contrast.words, scale: scale)
        let plainGrid = PixelGrid.drawing(of: plain.words, scale: scale)
        // Assert
        guard let grid, let plainGrid else { return expect.isTrue(false, found: "no drawing", expected: "bitmaps of the words") }
        let brightest = grid.brightness(columns: 12 * scale..<(grid.width - 12 * scale))
        expect.equal(brightest, 255, "the brightest letter with Increase contrast")
        let edge = grid.pixel(1, grid.height / 2), plainEdge = plainGrid.pixel(1, plainGrid.height / 2)
        expect.isTrue(edge.red >= 120, found: "red of the plate's left edge with Increase contrast: \(edge.red)", expected: "120 or more (a strong rim)")
        expect.isTrue((45...75).contains(Int(plainEdge.red)), found: "red of the plate's left edge without it: \(plainEdge.red)",
                      expected: "45 to 75 (a faint rim of white at 14% over the plate's 25)")
    }

    report.test("V6", "the words sit on a dark, opaque capsule as high as the buttons") { expect in
        // Arrange
        let made = makeWords("Claude が Mac を操作中")
        // Act
        let grid = PixelGrid.drawing(of: made.words, scale: scale)
        // Assert
        guard let grid else { return expect.isTrue(false, found: "no drawing", expected: "a bitmap of the words") }
        expect.equal(grid.height, 52, "height of the drawing in pixels (26 pt)")
        let fourPointsIn = grid.pixel(4 * scale, grid.height / 2)
        expect.equal([fourPointsIn.red, fourPointsIn.green, fourPointsIn.blue, fourPointsIn.alpha], [25, 31, 47, 255], "pixel 4 pt in at half height")
        let farEnd = grid.pixel(grid.width - 1 - 4 * scale, grid.height / 2)
        expect.equal([farEnd.red, farEnd.green, farEnd.blue, farEnd.alpha], [25, 31, 47, 255], "pixel 4 pt before the right end")
        let corners = [grid.pixel(0, 0), grid.pixel(grid.width - 1, 0), grid.pixel(0, grid.height - 1), grid.pixel(grid.width - 1, grid.height - 1)]
        expect.equal(corners.map { $0.alpha }, [0, 0, 0, 0], "opacity of the four corner pixels")
    }

    report.test("V7", "the words can be read on their plate") { expect in
        // Arrange
        let made = makeWords("待機中 — Mac はあなたの番です")
        // Act
        let grid = PixelGrid.drawing(of: made.words, scale: scale)
        // Assert
        guard let grid else { return expect.isTrue(false, found: "no drawing", expected: "a bitmap of the words") }
        var brightest = 0.0
        for y in 0..<grid.height {
            for x in (12 * scale)..<(grid.width - 12 * scale) {
                let pixel = grid.pixel(x, y)
                brightest = max(brightest, luminance(Int(pixel.red), Int(pixel.green), Int(pixel.blue)))
            }
        }
        let contrast = (brightest + 0.05) / (luminance(25, 31, 47) + 0.05)
        expect.isTrue(contrast >= 4.5, found: "contrast of the brightest letter against the plate: \(String(format: "%.2f", contrast)):1",
                      expected: "4.5:1 or more")
    }

    report.test("V15", "the words grow out of the ring: halfway through, only the plate's right part is drawn, still fading in") { expect in
        // Arrange
        let made = makeWords("Claude が Mac を操作中", animates: true)
        // Act
        made.clock.value = 0.15
        let grid = PixelGrid.drawing(of: made.words, scale: scale)
        // Assert
        guard let grid else { return expect.isTrue(false, found: "no drawing", expected: "a bitmap of the words") }
        let nearTheLeft = grid.pixel(grid.width / 20, grid.height / 2), middle = grid.pixel(grid.width / 2, 4 * scale)
        expect.equal(nearTheLeft.alpha, 0, "opacity a twentieth of the way in from the left (not drawn yet)")
        expect.isTrue((176...206).contains(Int(middle.alpha)), found: "opacity of the plate in the middle: \(middle.alpha)",
                      expected: "176 to 206 (three quarters faded in)")
        expect.near(made.words.drawn?.progress ?? -1, 0.5, within: 1e-9, "how far out in the drawing")
    }

    report.test("V16", "a click on the words goes to what lies beneath them, and assistive tools skip them") { expect in
        // Arrange
        let made = makeWords("Claude が Mac を操作中")
        let centre = NSPoint(x: made.words.frame.midX, y: made.words.frame.midY)
        // Act
        let hit = made.words.hitTest(centre)
        // Assert
        expect.isTrue(hit == nil, found: "the words answered the click at their centre", expected: "no view: the click goes through")
        expect.equal(made.words.isAccessibilityElement(), false, "the words are an accessibility element")
    }
}
