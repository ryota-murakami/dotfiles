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
    ("R4", "on screen the ring is the red stop with Claude's orange arc, and its words lie on an opaque dark plate that ends 6 points before it"),
    ("R6", "on screen Claude's arc follows the clock: behind its head on the left with the head at the top, on the right half a turn later (still with Reduce motion)"),
    ("R5", "on screen the bar at rest holds no red and no orange in the ring, and the words have folded away"),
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

        // R4 and R6. Arrange: the words all the way out, and the clock at a moment with the arc's head at the top
        var r4 = Expectation(), r6 = Expectation()
        hud.showRingWords()
        clock.now += RingTiming.reveal
        reach(within: 1) { self.hud.ringWords.drawn?.progress == 1 }
        let top = showRing(arcAt: 0, as: "bar-arc-top")
        let ring = pixelRect(of: hud.ring), words = pixelRect(of: hud.ringWords)
        if let top {
            let picture = top.picture, scale = top.scale
            let middle = Int((words.minY + words.maxY) / 2)
            func isPlate(_ x: Double) -> Bool {
                let colour = picture.colour(Int(x), middle)
                return colour.alpha == 255 && abs(colour.red - 25) <= 12 && abs(colour.green - 31) <= 12 && abs(colour.blue - 47) <= 12
            }
            // Assert: the words' plate where the layout puts it, and nothing of its colour beside it
            r4.near(Double(hud.ring.frame.minX - hud.ringWords.frame.maxX), 6, within: 0.5, "gap between the words and the ring in the layout")
            r4.isTrue(isPlate(words.minX + 4 * scale), found: "4 pt inside the words' left end: \(picture.colour(Int(words.minX + 4 * scale), middle))",
                      expected: "opaque and within 12 per channel of 25, 31, 47")
            r4.isTrue(isPlate(words.maxX - 4 * scale), found: "4 pt inside the words' right end: \(picture.colour(Int(words.maxX - 4 * scale), middle))",
                      expected: "opaque and within 12 per channel of 25, 31, 47")
            r4.isTrue(!isPlate(words.minX - 3 * scale), found: "3 pt left of the words: the plate's colour", expected: "the bar, not the plate")
            // Assert: the stop's red 7 pt right of the ring's centre, and the arc behind its head
            let centreX = (ring.minX + ring.maxX) / 2, centreY = (ring.minY + ring.maxY) / 2
            let core = picture.colour(Int(centreX + 7 * scale), Int(centreY))
            r4.isTrue(core.red >= 200 && core.green <= 110 && core.blue <= 110, found: "7 pt right of the ring's centre: \(core)", expected: "the stop's red")
            let left = arcPixel(picture, ring: ring, scale: scale, degrees: 270), right = arcPixel(picture, ring: ring, scale: scale, degrees: 90)
            r4.isTrue(isOrange(left), found: "on the arc's circle at the left: \(left)", expected: "Claude's orange")
            r6.isTrue(isOrange(left) && !isOrange(right), found: "head at the top: left \(left), right \(right)", expected: "orange on the left, none on the right")
        } else {
            r4.isTrue(false, found: "no capture of the bar's window", expected: "a picture of the bar")
            r6.isTrue(false, found: "no capture of the bar's window", expected: "a picture of the bar")
        }
        // Act: half a turn later. With Reduce motion the arc stands at the top, and the frame above has said so
        if !reduceMotion {
            if let bottom = showRing(arcAt: 180, as: "bar-arc-bottom") {
                let left = arcPixel(bottom.picture, ring: ring, scale: bottom.scale, degrees: 270)
                let right = arcPixel(bottom.picture, ring: ring, scale: bottom.scale, degrees: 90)
                // Assert
                r6.isTrue(isOrange(right) && !isOrange(left), found: "head at the bottom: right \(right), left \(left)", expected: "orange on the right, none on the left")
            } else {
                // A capture that did not come back is a failure, never a frame that passed unseen
                r6.isTrue(false, found: "no capture of the bar's window half a turn later", expected: "a picture of the bar")
            }
        }
        report.record(pixelTests[4].id, pixelTests[4].name, r4)
        report.record(pixelTests[5].id, pixelTests[5].name, r6)
        return nil
    }

    /// R5, after the agent gave the Mac back and the words had their five seconds.
    func waitingPixels() {
        guard capturesAllowed else { return }
        // Arrange: the words fold away, and the ring shows the waiting symbol
        var r5 = Expectation()
        clock.now += RingTiming.wordsShown
        reach(within: 1) { !self.hud.ringWords.wanted }
        // They fold on the check's clock too, in 0.3 s (at once with Reduce motion)
        clock.now += RingTiming.reveal
        reach(within: 1) { self.hud.ringWords.isHidden }
        let ring = pixelRect(of: hud.ring), words = pixelRect(of: hud.ringWords)
        spin(0.3)
        // Act
        if let picture = capture(hud.panel, as: "bar-waiting") {
            let scale = Double(picture.width) / Double(max(1, hud.panel.frame.width))
            let middle = Int((words.minY + words.maxY) / 2)
            // Assert
            let wereWords = picture.colour(Int(words.maxX - 4 * scale), middle)
            r5.isTrue(!(wereWords.alpha == 255 && abs(wereWords.red - 25) <= 12 && abs(wereWords.green - 31) <= 12 && abs(wereWords.blue - 47) <= 12),
                      found: "where the words were: \(wereWords)", expected: "the bar, not the plate's colour")
            var warm = 0
            for y in Int(ring.minY)..<Int(ring.maxY) {
                for x in Int(ring.minX)..<Int(ring.maxX) where isWarm(picture.colour(x, y)) { warm += 1 }
            }
            r5.equal(warm, 0, "red or orange pixels in the ring")
        } else {
            r5.isTrue(false, found: "no capture of the bar's window", expected: "a picture of the bar")
        }
        report.record(pixelTests[6].id, pixelTests[6].name, r5)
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

    /// Set the clock to the next moment at which the arc's head is at `degrees`, wait until the live
    /// view has drawn that frame, and capture the bar.
    private func showRing(arcAt degrees: Double, as name: String) -> (picture: PixelGrid, scale: Double)? {
        clock.now = nextMoment(arcAt: degrees)
        let angle = hud.ring.spins ? degrees : 0
        reach(within: 1) { self.ringDrew(angle: angle) }
        // The window server shows the new frame a moment after it was drawn
        spin(0.3)
        guard let picture = capture(hud.panel, as: name) else { return nil }
        return (picture, Double(picture.width) / Double(max(1, hud.panel.frame.width)))
    }

    /// The pixel in the middle of Claude's arc at an angle, in degrees clockwise from the top, in a
    /// capture of the bar: 12.625 points from the ring's centre (the arc is its outer 2.75 points).
    private func arcPixel(_ picture: PixelGrid, ring: (minX: Double, maxX: Double, minY: Double, maxY: Double), scale: Double,
                          degrees: Double) -> (red: Int, green: Int, blue: Int, alpha: Int) {
        let radians = degrees * .pi / 180, radius = 12.625 * scale
        let x = (ring.minX + ring.maxX) / 2 + radius * sin(radians), y = (ring.minY + ring.maxY) / 2 - radius * cos(radians)
        return picture.colour(Int(x.rounded()), Int(y.rounded()))
    }

    /// True for a pixel of Claude's arc over the bar: red well above blue, and green above the stop's red.
    private func isOrange(_ pixel: (red: Int, green: Int, blue: Int, alpha: Int)) -> Bool {
        pixel.red >= 150 && pixel.green >= 80 && pixel.red - pixel.blue >= 60
    }

    /// True for a pixel of the stop's red or of the arc's orange.
    private func isWarm(_ pixel: (red: Int, green: Int, blue: Int, alpha: Int)) -> Bool {
        pixel.red >= 150 && pixel.red - pixel.blue >= 60
    }
}
