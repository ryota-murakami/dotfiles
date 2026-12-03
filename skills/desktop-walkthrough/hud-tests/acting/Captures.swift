// The R assertions of the acting check: pixels of the HUD's own windows, captured by window number
// (`screencapture -x -o -l <number>`), so a capture holds that window alone and nothing of the
// screen behind it or over it. Left out with `--no-screen`; "not checked" (N1) when the window
// server gives this process no captures.
import AppKit

/// The R assertions and what each shows, in the order they are printed.
private let pixelTests: [(id: String, name: String)] = [
    ("R0", "a capture of the check's own magenta window is magenta: later assertions look at real captures"),
    ("R1", "on screen the border is an opaque blue line at the screen's edge"),
    ("R2", "on screen the border's glow is there 10 points in and gone 70 points in (no glow with Reduce transparency or Increase contrast)"),
    ("R3", "on screen the border's corner is rounded: nothing is drawn in the screen's own corner"),
    ("R4", "on screen the plate is opaque and dark, 145 points wide, and ends 8 points before the red stop button"),
    ("R6", "on screen the live label follows the clock: the band in the middle at 0.6 seconds, nothing lit at 1.7 seconds"),
    ("R5", "on screen the bar at rest holds no plate and no stop button"),
    ("R7", "on screen, while the agent prepares, the dark plate starts where the acting plate started, with no stop button and no border window"),
]

extension ActingCheck {
    // MARK: G, pixels

    /// R0 to R4 and R6, while the agent acts.
    ///
    /// @returns The reason when captures were asked for and the window server refuses them (N1); nil otherwise.
    func phasePixels() -> String? {
        guard wantsCaptures else { return nil }
        // N1: the one named condition for "not checked". A capture that fails for another reason is a failure of R0
        guard CGPreflightScreenCaptureAccess() else {
            for test in pixelTests { report.notChecked(test.id, test.name) }
            return "N1, the window server gives this process no captures: allow Screen Recording for the terminal it runs in "
                + "(System Settings, Privacy & Security, Screen & System Audio Recording), then run the check again. "
                + "W was checked, R was not"
        }
        capturesAllowed = true

        // R0. Arrange: a window of the check's own, in a colour nothing else on the HUD has
        var r0 = Expectation()
        let marker = NSWindow(contentRect: NSRect(x: home.minX, y: home.maxY + 24, width: 40, height: 40), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        marker.backgroundColor = NSColor(srgbRed: 1, green: 0, blue: 1, alpha: 1)
        marker.level = .statusBar
        marker.ignoresMouseEvents = true
        marker.orderFrontRegardless()
        spin(0.3)
        // Act
        let markerPicture = capture(marker, as: "marker")
        marker.orderOut(nil)
        // Assert
        if let picture = markerPicture {
            let centre = picture.colour(picture.width / 2, picture.height / 2)
            r0.isTrue(centre.red >= 200 && centre.blue >= 200 && centre.green <= 60, found: "centre of the marker's capture: \(centre)",
                      expected: "magenta: red and blue 200 or more, green 60 or less")
        } else {
            r0.isTrue(false, found: "no picture came back from screencapture (see acting.log)", expected: "a capture of the marker window")
        }
        report.record(pixelTests[0].id, pixelTests[0].name, r0)

        // R1 to R3. Act: the border window of the main screen
        var r1 = Expectation(), r2 = Expectation(), r3 = Expectation()
        let mainIndex = NSScreen.main.flatMap { NSScreen.screens.firstIndex(of: $0) } ?? 0
        if mainIndex < borders.count, let picture = capture(borders[mainIndex], as: "border") {
            let scale = Double(picture.width) / Double(max(1, borders[mainIndex].frame.width))
            let middle = picture.height / 2
            func column(_ points: Double) -> Int { Int(points * scale) }
            // Assert
            let line = picture.colour(column(1), middle)
            r1.equal(line.alpha, 255, "opacity 1 pt in")
            r1.isTrue(line.blue - line.red >= 100, found: "colour 1 pt in: \(line)", expected: "blue above red by 100 or more")
            let glow = picture.colour(column(10), middle), beyond = picture.colour(column(70), middle)
            if !glowExpected {
                r2.equal(glow.alpha, 0, "opacity 10 pt in with Reduce transparency or Increase contrast")
            } else {
                r2.isTrue((20...40).contains(glow.alpha) && glow.blue > glow.red, found: "colour 10 pt in: \(glow)", expected: "an opacity of 20 to 40 with blue above red")
            }
            r2.equal(beyond.alpha, 0, "opacity 70 pt in")
            let corner = picture.colour(column(1), picture.height - 1 - column(1))
            r3.equal(corner.alpha, 0, "opacity 1 pt from the left and 1 pt from the bottom")
        } else {
            for index in 0..<3 {
                var missing = Expectation()
                missing.isTrue(false, found: "no capture of the border's window", expected: "a picture of the border")
                if index == 0 { r1 = missing } else if index == 1 { r2 = missing } else { r3 = missing }
            }
        }
        report.record(pixelTests[1].id, pixelTests[1].name, r1)
        report.record(pixelTests[2].id, pixelTests[2].name, r2)
        report.record(pixelTests[3].id, pixelTests[3].name, r3)

        // R4 and R6. Arrange: the clock at a moment with the band in the middle of the label
        var r4 = Expectation(), r6 = Expectation()
        let lit = showLabel(atPhase: 0.6)
        let plate = pixelRect(of: hud.actingLabel), stop = pixelRect(of: hud.stopButton)
        if let lit {
            let scale = lit.scale, picture = lit.picture
            let middle = Int((plate.minY + plate.maxY) / 2)
            func isPlate(_ x: Double) -> Bool {
                let colour = picture.colour(Int(x), middle)
                return colour.alpha == 255 && abs(colour.red - 25) <= 12 && abs(colour.green - 31) <= 12 && abs(colour.blue - 47) <= 12
            }
            // Assert: the plate where the layout puts it, and nothing of its colour around it
            r4.near(Double(hud.actingLabel.frame.width), 145, within: 2, "plate width in the layout")
            r4.near(Double(hud.stopButton.frame.minX - hud.actingLabel.frame.maxX), 8, within: 2, "gap between the plate and the stop button in the layout")
            r4.isTrue(isPlate(plate.minX + 4 * scale), found: "4 pt inside the plate's left end: \(picture.colour(Int(plate.minX + 4 * scale), middle))",
                      expected: "opaque and within 12 per channel of 25, 31, 47")
            r4.isTrue(isPlate(plate.maxX - 4 * scale), found: "4 pt inside the plate's right end: \(picture.colour(Int(plate.maxX - 4 * scale), middle))",
                      expected: "opaque and within 12 per channel of 25, 31, 47")
            r4.isTrue(!isPlate(plate.minX - 3 * scale), found: "3 pt left of the plate: the plate's colour", expected: "the bar, not the plate")
            r4.isTrue(!isPlate(plate.maxX + 4 * scale), found: "in the gap right of the plate: the plate's colour", expected: "the bar, not the plate")
            let button = picture.colour(Int(stop.minX + 8 * scale), middle)
            r4.isTrue(button.red >= 150 && button.green <= 110 && button.blue <= 110, found: "8 pt inside the stop button: \(button)", expected: "red")
            // Assert: the band where the clock puts it
            let fifths = zones(of: picture, plate: plate, scale: scale)
            if increaseContrast {
                r6.isTrue(fifths.allSatisfy { $0 >= 235 }, found: "brightness of the five fifths with Increase contrast: \(fifths)", expected: "235 or more each (white letters)")
            } else if reduceMotion {
                r6.isTrue(fifths.allSatisfy { $0 <= 195 }, found: "brightness of the five fifths with Reduce motion: \(fifths)", expected: "195 or less each")
            } else {
                r6.isTrue(fifths[2] >= 235 && fifths[0] <= 195 && fifths[4] <= 195, found: "brightness of the five fifths at 0.6 s: \(fifths)",
                          expected: "235 or more in the middle, 195 or less in the first and the last")
            }
        } else {
            r4.isTrue(false, found: "no capture of the bar's window", expected: "a picture of the bar")
            r6.isTrue(false, found: "no capture of the bar's window", expected: "a picture of the bar")
        }
        // Act: a moment between two passes. With Increase contrast the letters are white at every
        // moment, and the frame above has said so
        if !increaseContrast {
            if let resting = showLabel(atPhase: 1.7) {
                let fifths = zones(of: resting.picture, plate: plate, scale: resting.scale)
                // Assert
                r6.isTrue(fifths.allSatisfy { $0 <= 195 }, found: "brightness of the five fifths at 1.7 s: \(fifths)", expected: "195 or less each")
            } else {
                // A capture that did not come back is a failure, never a frame that passed unseen
                r6.isTrue(false, found: "no capture of the bar's window at 1.7 s", expected: "a picture of the bar between two passes")
            }
        }
        report.record(pixelTests[4].id, pixelTests[4].name, r4)
        report.record(pixelTests[5].id, pixelTests[5].name, r6)
        return nil
    }

    /// R5, after the agent gave the Mac back.
    func waitingPixels() {
        guard capturesAllowed else { return }
        // Arrange: where the plate and the stop button were
        var r5 = Expectation()
        let plate = pixelRect(of: hud.actingLabel), stop = pixelRect(of: hud.stopButton)
        spin(0.3)
        // Act
        if let picture = capture(hud.panel, as: "bar-waiting") {
            let scale = Double(picture.width) / Double(max(1, hud.panel.frame.width))
            let middle = Int((plate.minY + plate.maxY) / 2)
            // Assert
            let wasPlate = picture.colour(Int(plate.minX + 4 * scale), middle)
            r5.isTrue(!(wasPlate.alpha == 255 && abs(wasPlate.red - 25) <= 12 && abs(wasPlate.green - 31) <= 12 && abs(wasPlate.blue - 47) <= 12),
                      found: "where the plate was: \(wasPlate)", expected: "the bar, not the plate's colour")
            let wasButton = picture.colour(Int(stop.minX + 8 * scale), middle)
            r5.isTrue(!(wasButton.red >= 150 && wasButton.green <= 110 && wasButton.blue <= 110), found: "where the stop button was: \(wasButton)", expected: "no red")
        } else {
            r5.isTrue(false, found: "no capture of the bar's window", expected: "a picture of the bar")
        }
        report.record(pixelTests[6].id, pixelTests[6].name, r5)
    }

    /// R7, while the agent prepares its next stretch (phase I, Preparing.swift).
    ///
    /// Value: protects=on screen the dark plate starts where the acting plate started, with no red stop button and no
    ///   border window; fails_when=no plate, a plate elsewhere, red where 停止 was, or a border window on screen;
    ///   no_claim=Retina scale (the VM is 1x and has no notch)
    func preparingPixels() {
        guard capturesAllowed else { return }
        // Arrange: where the preparing plate is, and where the acting plate and the stop button are
        // laid out (hidden, they keep their frames)
        var r7 = Expectation()
        let plate = pixelRect(of: hud.preparingLabel), acting = pixelRect(of: hud.actingLabel), stop = pixelRect(of: hud.stopButton)
        spin(0.3)
        // Act
        if let picture = capture(hud.panel, as: "bar-preparing") {
            let scale = Double(picture.width) / Double(max(1, hud.panel.frame.width))
            let middle = Int((plate.minY + plate.maxY) / 2)
            func isPlate(_ x: Double) -> Bool {
                let colour = picture.colour(Int(x), middle)
                return colour.alpha == 255 && abs(colour.red - 25) <= 12 && abs(colour.green - 31) <= 12 && abs(colour.blue - 47) <= 12
            }
            // Assert
            r7.near(plate.minX, acting.minX, within: scale / 2, "left end of the preparing plate against the acting plate's, in pixels")
            r7.isTrue(isPlate(plate.minX + 4 * scale), found: "4 pt inside the plate's left end: \(picture.colour(Int(plate.minX + 4 * scale), middle))",
                      expected: "opaque and within 12 per channel of 25, 31, 47")
            r7.isTrue(isPlate(plate.maxX - 4 * scale), found: "4 pt inside the plate's right end: \(picture.colour(Int(plate.maxX - 4 * scale), middle))",
                      expected: "opaque and within 12 per channel of 25, 31, 47")
            r7.isTrue(!isPlate(plate.minX - 3 * scale), found: "3 pt left of the plate: the plate's colour", expected: "the bar, not the plate")
            let wasButton = picture.colour(Int(stop.minX + 8 * scale), middle)
            r7.isTrue(!(wasButton.red >= 150 && wasButton.green <= 110 && wasButton.blue <= 110), found: "where the stop button is laid out: \(wasButton)",
                      expected: "no red")
        } else {
            r7.isTrue(false, found: "no capture of the bar's window", expected: "a picture of the bar")
        }
        r7.equal(bordersOnScreen, 0, "border windows on screen while preparing")
        report.record(pixelTests[7].id, pixelTests[7].name, r7)
    }

    // MARK: captures

    /// Capture one of the HUD's own windows by its window number.
    ///
    /// @param window - The window; nothing else of the screen is in the picture.
    /// @param name - File name of the picture in the scratch folder, without extension.
    /// @returns The picture's pixels in sRGB, or nil when no picture came back.
    func capture(_ window: NSWindow, as name: String) -> PixelGrid? {
        let path = "\(scratch)/\(name).png"
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        task.arguments = ["-x", "-o", "-l", "\(window.windowNumber)", path]
        do { try task.run() } catch { return nil }
        task.waitUntilExit()
        return PixelGrid.picture(at: path)
    }

    /// A view's rectangle in a capture of the bar's window, in points of that window from its top left.
    private func windowRect(of view: NSView) -> NSRect {
        let rect = view.convert(view.bounds, to: nil)
        return NSRect(x: rect.minX, y: hud.panel.frame.height - rect.maxY, width: rect.width, height: rect.height)
    }

    /// A view's rectangle in a capture of the bar's window, in pixels from the picture's top left.
    private func pixelRect(of view: NSView) -> (minX: Double, maxX: Double, minY: Double, maxY: Double) {
        let scale = Double(hud.panel.backingScaleFactor)
        let rect = windowRect(of: view)
        return (Double(rect.minX) * scale, Double(rect.maxX) * scale, Double(rect.minY) * scale, Double(rect.maxY) * scale)
    }

    /// Set the clock to the next moment at which the label is `phase` seconds into its period, wait
    /// until the live view has drawn that frame, and capture the bar.
    private func showLabel(atPhase phase: Double) -> (picture: PixelGrid, scale: Double)? {
        let appeared = hud.actingLabel.shownAt
        // The clock never goes back: the same phase, one or more periods later
        let periods = max(0, ((clock.now - appeared - phase) / ActingTiming.period).rounded(.up))
        clock.now = appeared + phase + periods * ActingTiming.period
        let elapsed = clock.now - appeared
        let dots = hud.actingLabel.animates ? ActingTiming.dotCount(elapsed: elapsed) : ActingTiming.dotLimit
        let centre = hud.actingLabel.animates ? ActingTiming.bandCentre(elapsed: elapsed) : nil
        reach(within: 1) { self.labelDrew(dots: dots, centre: centre) }
        // The window server shows the new frame a moment after it was drawn
        spin(0.3)
        guard let picture = capture(hud.panel, as: "bar-\(phase)") else { return nil }
        return (picture, Double(picture.width) / Double(max(1, hud.panel.frame.width)))
    }

    /// Brightness of the five fifths of the label's text in a capture of the bar: the largest
    /// channel of any pixel of each fifth, within the plate's rows.
    private func zones(of picture: PixelGrid, plate: (minX: Double, maxX: Double, minY: Double, maxY: Double), scale: Double) -> [Int] {
        let first = plate.minX + TrailingSlot.plateInset * scale
        let width = hud.actingLabel.textWidth * scale
        return (0..<5).map { index in
            var brightest = 0
            for x in Int(first + width * Double(index) / 5)..<Int(first + width * Double(index + 1) / 5) {
                for y in Int(plate.minY) + 2..<Int(plate.maxY) - 2 {
                    let pixel = picture.pixel(x, y)
                    brightest = max(brightest, Int(max(pixel.red, max(pixel.green, pixel.blue))))
                }
            }
            return brightest
        }
    }
}
