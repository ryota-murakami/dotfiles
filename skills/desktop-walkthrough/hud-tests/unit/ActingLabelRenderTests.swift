// Render tests of hud/ActingLabel.swift (V1 to V11; V9 to V11 for the preparing label): the plate and its label drawn off screen at
// scale 2, with the clock set by the test. The five zones are five equal parts of the text's
// width, and a zone's brightness is the largest channel value of any pixel in it.
import AppKit

/// Pixels per point of every drawing below.
private let scale = 2
/// Height of the bar's controls on a bar of the default height, in points.
private let controlHeight: CGFloat = 36
/// A channel value above which a pixel is ink: the plate's fill is at most 47, a letter's core 150 or more.
private let inkLevel = 100

/// A label with a clock the test sets: the label appeared at 0, and `clock.value` is now.
private final class Clock { var value = 0.0 }

/// Make a label as the HUD does, on a clock that stands at 0.
///
/// @param animates - False for the static form (the setting off, or Reduce motion).
/// @param increaseContrast - True for the Increase contrast form.
/// @param preparing - True for the preparing label ("Claude preparing"), false for the acting label.
/// @returns The label and the clock that drives it.
private func makeLabel(animates: Bool = true, increaseContrast: Bool = false, preparing: Bool = false) -> (label: ActingLabel, clock: Clock) {
    let clock = Clock()
    let label = preparing ? ActingLabel.preparing() : ActingLabel.acting()
    label.frame = NSRect(x: 0, y: 0, width: label.plateWidth, height: controlHeight)
    label.animates = animates
    label.increaseContrast = increaseContrast
    label.now = { clock.value }
    label.restart()
    return (label, clock)
}

/// Draw the label at a moment of its clock.
private func draw(_ made: (label: ActingLabel, clock: Clock), at moment: Double) -> PixelGrid? {
    made.clock.value = moment
    return PixelGrid.drawing(of: made.label, scale: scale)
}

/// Width of the acting label's words with all their dots, in points.
private let actingTextWidth = ActingLabel.acting().textWidth

/// Columns of one of the five zones of the text, 1 to 5.
///
/// @param textWidth - Width of the label's words with all their dots, in points: the acting label's unless given.
private func zone(_ number: Int, textWidth: Double = actingTextWidth) -> Range<Int> {
    let first = TrailingSlot.plateInset * Double(scale)
    let width = textWidth * Double(scale)
    return Int(first + width * Double(number - 1) / 5)..<Int(first + width * Double(number) / 5)
}

/// Brightness of each of the five zones.
private func zones(_ grid: PixelGrid, textWidth: Double = actingTextWidth) -> [Int] {
    (1...5).map { grid.brightness(columns: zone($0, textWidth: textWidth)) }
}

/// V1 to V8: what the acting label draws.
func actingLabelRenderTests(_ report: TestReport) {
    report.test("V1", "the light is in the middle of the label halfway through a pass") { expect in
        // Arrange
        let label = makeLabel()
        // Act
        let grid = draw(label, at: 0.6)
        // Assert
        guard let grid else { return expect.isTrue(false, found: "no drawing", expected: "a bitmap of the label") }
        let brightness = zones(grid)
        expect.isTrue(brightness[2] >= 235, found: "middle zone at 0.6 s: \(brightness[2])", expected: "235 or more")
        expect.isTrue(brightness[0] <= 180 && brightness[4] <= 180, found: "first and last zone at 0.6 s: \(brightness[0]), \(brightness[4])",
                      expected: "180 or less each")
    }

    report.test("V2", "nothing is lit between two passes") { expect in
        // Arrange
        let label = makeLabel()
        // Act
        let grid = draw(label, at: 1.7)
        // Assert
        guard let grid else { return expect.isTrue(false, found: "no drawing", expected: "a bitmap of the label") }
        let brightest = zones(grid).max() ?? 0
        expect.isTrue(brightest <= 180, found: "brightest zone at 1.7 s: \(brightest)", expected: "180 or less")
    }

    report.test("V3", "the dots come one by one and the words do not move") { expect in
        // Arrange
        let label = makeLabel()
        // Act
        let inked = [0.0, 0.4, 0.8, 1.2].map { draw(label, at: $0)?.inkedColumns(above: inkLevel) }
        // Assert
        guard inked.allSatisfy({ $0 != nil }) else { return expect.isTrue(false, found: "a drawing without ink", expected: "four drawings of the text") }
        let firsts = inked.map { $0!.first }, lasts = inked.map { $0!.last }
        expect.isTrue(Set(firsts).count == 1, found: "first inked column at 0, 0.4, 0.8 and 1.2 s: \(firsts)", expected: "the same column each time")
        expect.isTrue(lasts[0] < lasts[1] && lasts[1] < lasts[2] && lasts[2] < lasts[3],
                      found: "last inked column at 0, 0.4, 0.8 and 1.2 s: \(lasts)", expected: "a wider text at every step")
    }

    report.test("V4", "the label stands still when it does not animate") { expect in
        // Arrange
        let still = makeLabel(animates: false)
        let animated = makeLabel()
        // Act
        let atStart = draw(still, at: 0)
        let later = draw(still, at: 0.6)
        let threeDots = draw(animated, at: 1.2)
        // Assert
        guard let atStart, let later, let threeDots else { return expect.isTrue(false, found: "no drawing", expected: "bitmaps of the label") }
        expect.isTrue(atStart == later, found: "the drawings at 0 and 0.6 s differ", expected: "the same drawing")
        expect.equal(later.inkedColumns(above: inkLevel)?.last ?? -1, threeDots.inkedColumns(above: inkLevel)?.last ?? -2, "last inked column (as wide as three dots)")
        let brightest = zones(later).max() ?? 0
        expect.isTrue(brightest <= 180, found: "brightest zone of the static form: \(brightest)", expected: "180 or less")
    }

    report.test("V5", "with Increase contrast the label is white at rest and the plate's rim is strong; without it the rim is faint") { expect in
        // Arrange
        let contrast = makeLabel(increaseContrast: true)
        let plain = makeLabel()
        // Act
        let grid = draw(contrast, at: 1.7)
        let plainGrid = draw(plain, at: 1.7)
        // Assert
        guard let grid, let plainGrid else { return expect.isTrue(false, found: "no drawing", expected: "bitmaps of the label") }
        expect.equal(zones(grid), [255, 255, 255, 255, 255], "brightness of the five zones at rest")
        let edge = grid.pixel(1, grid.height / 2), plainEdge = plainGrid.pixel(1, plainGrid.height / 2)
        expect.isTrue(edge.red >= 120, found: "red of the plate's left edge with Increase contrast: \(edge.red)", expected: "120 or more (a strong rim)")
        expect.isTrue((45...75).contains(Int(plainEdge.red)), found: "red of the plate's left edge without it: \(plainEdge.red)",
                      expected: "45 to 75 (a faint rim of white at 14% over the plate's 25)")
    }

    report.test("V6", "the plate is a dark, opaque capsule around the text") { expect in
        // Arrange
        let label = makeLabel()
        // Act
        let grid = draw(label, at: 1.7)
        // Assert
        guard let grid else { return expect.isTrue(false, found: "no drawing", expected: "a bitmap of the label") }
        expect.near(Double(label.label.plateWidth), 145, within: 2, "plate width in points")
        expect.equal(grid.height, 72, "height of the drawing in pixels (36 pt)")
        let fourPointsIn = grid.pixel(4 * scale, grid.height / 2)
        expect.equal([fourPointsIn.red, fourPointsIn.green, fourPointsIn.blue, fourPointsIn.alpha], [25, 31, 47, 255], "pixel 4 pt in at half height")
        let farEnd = grid.pixel(grid.width - 1 - 4 * scale, grid.height / 2)
        expect.equal([farEnd.red, farEnd.green, farEnd.blue, farEnd.alpha], [25, 31, 47, 255], "pixel 4 pt before the right end")
        let top = grid.pixel(grid.width / 2, 0), bottom = grid.pixel(grid.width / 2, grid.height - 1)
        expect.equal([top.alpha, bottom.alpha], [255, 255], "opacity at the top and the bottom of the middle column")
        let corners = [grid.pixel(0, 0), grid.pixel(grid.width - 1, 0), grid.pixel(0, grid.height - 1), grid.pixel(grid.width - 1, grid.height - 1)]
        expect.equal(corners.map { $0.alpha }, [0, 0, 0, 0], "opacity of the four corner pixels")
    }

    report.test("V7", "the resting letters can be read on the plate") { expect in
        // Arrange
        let label = makeLabel()
        /// Relative luminance of an sRGB colour, as WCAG defines it.
        func luminance(_ red: UInt8, _ green: UInt8, _ blue: UInt8) -> Double {
            func linear(_ channel: UInt8) -> Double {
                let value = Double(channel) / 255
                return value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
        }
        // Act
        let grid = draw(label, at: 1.7)
        // Assert
        guard let grid else { return expect.isTrue(false, found: "no drawing", expected: "a bitmap of the label") }
        var brightest = 0.0
        for y in 0..<grid.height {
            for x in zone(1).lowerBound..<zone(5).upperBound {
                let pixel = grid.pixel(x, y)
                brightest = max(brightest, luminance(pixel.red, pixel.green, pixel.blue))
            }
        }
        let contrast = (brightest + 0.05) / (luminance(25, 31, 47) + 0.05)
        expect.isTrue(contrast >= 4.5, found: "contrast of the brightest resting letter against the plate: \(String(format: "%.2f", contrast)):1",
                      expected: "4.5:1 or more")
    }

    // Written by the coverage audit of /gstack-ship.
    // Value: protects=the acting label starts over each time it shows again: no dots and nothing lit at the moment
    //   it reappears, whatever its clock says;
    //   fails_when=the label's isHidden override stops calling restart() on showing, so the label reappears mid-pass
    //   with dots and the band lit;
    //   why_new=V1 to V7 restart the label by hand, and W5, W6, W8 and R6 read every moment from shownAt, so a label
    //   that never starts over passes them;
    //   seam=none;
    //   no_claim=when the HUD hides and shows the plate (W2, W7, W15 read that); one label drawn off screen on a test clock
    report.test("V8", "the label starts over each time it shows again: no dots and nothing lit at the moment it reappears") { expect in
        // Arrange: a label that appeared at 0 s and was then hidden; at 1.0 s, where it shows again, a label
        // that had run on would draw two dots and the band at its far end
        let made = makeLabel()
        made.label.isHidden = true
        made.clock.value = 1.0
        let newlyShown = draw(makeLabel(), at: 0)
        // Act
        made.label.isHidden = false
        let grid = draw(made, at: 1.0)
        // Assert
        guard let grid, let newlyShown else { return expect.isTrue(false, found: "no drawing", expected: "bitmaps of the label") }
        expect.equal(made.label.drawn?.dots ?? -1, 0, "dots drawn the moment it showed again")
        expect.near(made.label.drawn?.centre ?? .nan, -0.21, within: 1e-9, "band centre drawn the moment it showed again")
        let brightest = zones(grid).max() ?? 0
        expect.isTrue(brightest <= 180, found: "brightest zone the moment it showed again: \(brightest)", expected: "180 or less")
        expect.equal(grid.inkedColumns(above: inkLevel)?.last ?? -1, newlyShown.inkedColumns(above: inkLevel)?.last ?? -2,
                     "last inked column (as wide as a newly shown label's, without dots)")
    }

    // Value: protects=between two stretches of a walkthrough the bar reads "Claude preparing" on the acting label's
    //   own dark plate, in its resting colour, still with three dots when motion is off, and VoiceOver names it;
    //   fails_when=the preparing label draws other words, another plate or letter colour, no dots at rest, or is read
    //   as the acting label;
    //   no_claim=where the HUD puts it and when it shows (W29 to W31, R7); one label drawn off screen on a test clock
    report.test("V9", "the preparing label reads Claude preparing on the acting label's dark plate, with three dots when it stands still") { expect in
        // Arrange
        let preparing = makeLabel(animates: false, preparing: true)
        let textWidth = preparing.label.textWidth
        // Act
        let grid = draw(preparing, at: 1.7)
        // Assert
        guard let grid else { return expect.isTrue(false, found: "no drawing", expected: "a bitmap of the preparing label") }
        expect.equal(preparing.label.words, "Claude preparing", "the label's words")
        expect.equal(preparing.label.accessibilityLabel() ?? "", "状態：Claude が次の操作を準備中", "what VoiceOver reads")
        expect.equal(preparing.label.drawn?.dots ?? -1, 3, "dots drawn while it stands still")
        let fourPointsIn = grid.pixel(4 * scale, grid.height / 2)
        expect.equal([fourPointsIn.red, fourPointsIn.green, fourPointsIn.blue, fourPointsIn.alpha], [25, 31, 47, 255], "pixel 4 pt in at half height")
        let brightest = zones(grid, textWidth: textWidth).max() ?? 0
        expect.isTrue((150...180).contains(brightest), found: "brightest zone of the still preparing label: \(brightest)",
                      expected: "150 to 180 (the resting colour 150, 159, 180, nothing lit)")
    }

    // Value: protects=the preparing plate fits in the end of any bar wide enough for the acting label, so it never
    //   lies over the divider or the buttons;
    //   fails_when=the preparing words grow past the slot of 241 pt;
    //   no_claim=the width with another system font than this Mac's
    report.test("V10", "the preparing plate fits in the end of a bar wide enough for the acting label") { expect in
        // Arrange
        let preparing = ActingLabel.preparing(), acting = ActingLabel.acting()
        // Act
        let slot = TrailingSlot.width(plateWidth: Double(acting.plateWidth), labelFits: true)
        // Assert
        expect.near(Double(preparing.plateWidth), 142, within: 2, "preparing plate width in points")
        expect.near(slot, 241, within: 2, "slot width on a bar with room for the acting label")
        expect.isTrue(Double(preparing.plateWidth) <= slot, found: "preparing plate \(preparing.plateWidth) pt in a slot of \(slot) pt",
                      expected: "the plate no wider than the slot")
    }

    // Written by the coverage audit of /gstack-ship.
    // Value: protects=the preparing plate is drawn with the words Claude preparing and the acting plate with Claude
    //   using Mac, so the plate that says preparing never shows the acting words;
    //   fails_when=draw() takes its words from ActingTiming.words instead of the label's own, so the preparing plate
    //   draws the acting label's text (its ink ends as far right as the acting label's);
    //   why_new=V9 reads the words property and the plate's pixels, W33 the dots, R7 the plate's colour: a plate that
    //   draws the wrong words passes all of them;
    //   seam=none;
    //   no_claim=which letters are drawn, only where the ink ends; another system font moves the columns by a pixel or two
    report.test("V11", "the preparing plate shows Claude preparing: its text ends before the acting label's text does") { expect in
        // Arrange: both labels in the form that stands still, so each draws its words with all three dots
        let preparing = makeLabel(animates: false, preparing: true)
        let acting = makeLabel(animates: false)
        // Act
        let preparingGrid = draw(preparing, at: 1.7)
        let actingGrid = draw(acting, at: 1.7)
        // Assert
        guard let preparingGrid, let actingGrid else { return expect.isTrue(false, found: "no drawing", expected: "bitmaps of both labels") }
        let preparingEnd = preparingGrid.inkedColumns(above: inkLevel)?.last ?? -1
        let actingEnd = actingGrid.inkedColumns(above: inkLevel)?.last ?? -1
        expect.near(Double(preparingEnd), 259, within: 3, "last inked column of the preparing plate, in pixels at scale 2")
        expect.near(Double(actingEnd), 265, within: 3, "last inked column of the acting plate, in pixels at scale 2")
        expect.isTrue(preparingEnd + 4 <= actingEnd, found: "preparing ends at \(preparingEnd), acting at \(actingEnd)",
                      expected: "the preparing text ends 4 pixels or more before the acting text")
    }
}
