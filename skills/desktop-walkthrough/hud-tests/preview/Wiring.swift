// The W assertions of the preview check: when a code preview shows, where, with which rows, when it
// goes and what a pin changes, read from the HUD's own objects and from the previews' own pages.
// The check holds the previews' pointer and clock: where the pointer is, is what the check tells
// the explainer's page and the previews; every amount of time below is a step of the check's clock,
// taken by the HUD's own fast timer. No capture and no permission.
import AppKit
import WebKit

/// One run of the preview check: the HUD under test, the pointer and the clock the check holds for it.
///
/// Why it exists: every assertion needs the same few moves (bring the pointer to a link, let it
/// rest, take it away, read a preview's page), so they are methods of one object that holds the
/// pointer. Created once by hud-tests/preview/main.swift after the HUD has started.
final class PreviewCheck {
    let hud: HUD
    let report: TestReport
    /// The scratch state folder: the pictures of `--captures` are written into it.
    let scratch: String
    /// True with `--captures`: a picture of the previews' windows is saved at a few moments.
    let wantsCaptures: Bool
    /// The clock the previews read during the check.
    let clock = CheckClock()
    /// Where the held pointer is, on screen.
    private(set) var point = NSPoint.zero
    /// True while the held pointer keeps moving: each reading of it is 2 pt from the one before.
    private var wanders = false
    private var wanderedRight = false
    /// How often the previews read the pointer: once per tick of the HUD's fast timer.
    private var readings = 0
    /// Every link a preview opened in the browser, which the check does in its place.
    private(set) var opened: [URL] = []

    var previews: CodePreviews { hud.codePreviews }
    var explainer: Explainer { hud.explainer }
    /// The visible frame of the screen the explainer is on.
    var visible: NSRect { (explainer.panel.screen ?? NSScreen.main)?.visibleFrame ?? .zero }
    /// A point of the desktop on which no surface of the check lies: previews keep 10 pt from the screen's edge.
    var emptyDesktop: NSPoint { NSPoint(x: visible.minX + 2, y: visible.minY + 2) }
    /// The previews that show something, in the order they were made.
    var onScreen: [CodePreviewPanel] { previews.panels.filter { $0.content != nil } }

    init(hud: HUD, report: TestReport, scratch: String, wantsCaptures: Bool) {
        self.hud = hud
        self.report = report
        self.scratch = scratch
        self.wantsCaptures = wantsCaptures
    }

    /// Take the previews' pointer and clock, open no link, hear no click of the user's, and say nothing to VoiceOver.
    func hold() {
        point = emptyDesktop
        previews.pointer = { [unowned self] in self.readPointer() }
        previews.clock = { [unowned self] in self.clock.now }
        previews.open = { [unowned self] in self.opened.append($0) }
        previews.hearsClicks = false
        hud.speak = { _ in }
    }

    private func readPointer() -> NSPoint {
        readings += 1
        guard wanders else { return point }
        wanderedRight.toggle()
        return NSPoint(x: point.x + (wanderedRight ? 2 : 0), y: point.y)
    }

    /// Run the whole timeline.
    ///
    /// @returns Why assertions were not made, or nil when everything was checked.
    func run() -> String? {
        showsBesideTheExplainer()
        showsTheLinkedRows()
        staysAndGoes()
        closesOnAMouseDown()
        followsToASecondLink()
        saysWhyThereIsNoCode()
        liesOverAWideExplainer()
        goesWithItsPage()
        isConcealedWithTheHUD()
        staysAwayWhenSwitchedOff()
        showsCodeThatArrivesLater()
        staysWhenPinned()
        showsClearOfAPinnedOne()
        keepsFourPinned()
        isPinnedByADrag()
        opensNoSecondCopy()
        followsAgainWhenUnpinned()
        hasEvenHeaderButtons()
        opensOnTheEdgesOfAFile()
        resizesWithTheTextSize()
        refusesABoxNoPageCanHold()
        // Last: it clears the explainer's pages and writes them back
        closesWithTheClearedPages()
        return nil
    }

    // MARK: the pointer and the clock

    /// Let the HUD's fast timer tick twice at least: what the check just changed has been taken up.
    func letTicksRun() {
        // With the setting off a tick reads no pointer: there is nothing to count
        guard settings.isOn("explain.codePreview") else { spin(0.15); return }
        let before = readings
        reach(within: 2) { self.readings >= before + 2 }
    }

    /// Move the check's clock on and let the HUD's fast timer take the step.
    func advance(_ seconds: TimeInterval) {
        clock.now += seconds
        letTicksRun()
    }

    /// The script that tells the explainer's page the pointer is in the middle of a link.
    ///
    /// @param scroll - Script run first, with `link` the element: where the page scrolls to. Without
    ///   one the page scrolls only when the link is out of view.
    private func pointerScript(on link: FixtureLink, scroll: String?) -> String {
        let move = scroll ?? "if (!box || box.top < 0 || box.bottom > innerHeight) link.scrollIntoView({ block: 'center', behavior: 'instant' })"
        return """
        (() => {
          const link = [...document.querySelectorAll('a[href]')].find(a => a.getAttribute('href').endsWith('\(link.href)'));
          if (!link || !window.dwPointer) return;
          let box = link.getClientRects()[0];
          \(move);
          box = link.getClientRects()[0];
          if (box) dwPointer(box.left + box.width / 2, box.top + box.height / 2);
        })()
        """
    }

    /// Bring the held pointer to rest in the middle of a link of the explainer's page.
    ///
    /// The page is told where the pointer is, as the HUD tells it for the real one, and answers
    /// with the link and its box; the previews then read the pointer in the middle of that box.
    ///
    /// @param limit - Seconds to wait for the page's answer: a page that was just loaded is still drawing.
    /// @returns False when the page did not report that link.
    @discardableResult
    func rest(on link: FixtureLink, scroll: String? = nil, within limit: TimeInterval = 5) -> Bool {
        let script = pointerScript(on: link, scroll: scroll)
        let deadline = Date().addingTimeInterval(limit)
        repeat {
            explainer.evaluate(script)
            if reach(within: 0.5, { link.isThe(self.previews.link?.0) }) { break }
        } while Date() < deadline
        guard let told = previews.link, link.isThe(told.0) else { return false }
        wanders = false
        point = NSPoint(x: told.1.midX, y: told.1.midY)
        letTicksRun()
        return true
    }

    /// Take the held pointer off the explainer's page.
    ///
    /// @param place - Where it goes on screen; the empty desktop without one.
    func leave(to place: NSPoint? = nil) {
        explainer.evaluate("window.dwPointer && dwPointer()")
        reach { self.previews.link == nil }
        wanders = false
        point = place ?? emptyDesktop
        letTicksRun()
    }

    /// Rest the held pointer on a link for 0.3 s and wait until its preview has drawn the link's code.
    ///
    /// @returns The preview that follows the pointer, or nil when none showed that link.
    @discardableResult
    func hover(_ link: FixtureLink, scroll: String? = nil) -> CodePreviewPanel? {
        guard rest(on: link, scroll: scroll) else { return nil }
        advance(0.3)
        guard reach(within: 5, { link.isThe(self.previews.unpinned?.link) && self.previews.unpinned?.isDrawn == true }) else { return nil }
        return previews.unpinned
    }

    /// Arrange: no preview, and the pointer at rest on the empty desktop.
    func startOver() {
        leave()
        previews.closeAll()
        letTicksRun()
    }

    // MARK: reading and pressing

    /// What a script gives in a preview's page ("" when it gave nothing within 3 s).
    func text(_ panel: CodePreviewPanel, _ script: String) -> String {
        var value: Any?
        var answered = false
        panel.evaluate(script) { value = $0; answered = true }
        reach { answered }
        if let number = value as? NSNumber { return number.stringValue }
        return value as? String ?? ""
    }

    private func views<View: NSView>(_ type: View.Type, in view: NSView?) -> [View] {
        guard let view else { return [] }
        return view.subviews.flatMap { subview in ((subview as? View).map { [$0] } ?? []) + views(type, in: subview) }
    }

    /// Press a button of a preview's header, found by what its tooltip says.
    ///
    /// @returns False when the header has no such button.
    @discardableResult
    func press(_ label: String, in panel: CodePreviewPanel) -> Bool {
        guard let button = views(NSButton.self, in: panel.panel.contentView).first(where: { $0.toolTip == label }) else { return false }
        button.performClick(nil)
        return true
    }

    /// Where the pin and the close button of a preview's header are.
    ///
    /// @returns For the pin, then the close button: its distance from the panel's right edge and
    ///   from its top edge, then its width and height, in points. Empty when the header has neither.
    func headerButtons(of panel: CodePreviewPanel) -> [[CGFloat]] {
        panel.panel.contentView?.layoutSubtreeIfNeeded()
        let size = panel.panel.frame.size
        return [["コードをピン留め", "ピン留めを外す"], ["コードを閉じる"]].compactMap { labels in
            views(NSButton.self, in: panel.panel.contentView).first { labels.contains($0.toolTip ?? "") }
        }.map { button in
            // In the window's own coordinates, which start at its lower left corner
            let frame = button.convert(button.bounds, to: nil)
            return [size.width - frame.maxX, size.height - frame.maxY, frame.width, frame.height]
        }
    }

    /// Press a text of a preview's header (the path, the lines), found by what it reads.
    @discardableResult
    func pressText(_ text: String, in panel: CodePreviewPanel) -> Bool {
        guard let control = views(CodeHeaderControl.self, in: panel.panel.contentView).first(where: { $0.text == text }) else { return false }
        return control.accessibilityPerformPress()
    }

    /// Show page `n` as `dw explain` does: the index names it as the current page.
    @discardableResult
    func showPage(_ n: Int) -> Bool {
        guard let data = FileManager.default.contents(atPath: explainIndexPath),
              var index = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return false }
        index["current"] = n
        guard let next = try? JSONSerialization.data(withJSONObject: index) else { return false }
        try? next.write(to: URL(fileURLWithPath: explainIndexPath), options: .atomic)
        return reach(within: 5) { self.explainer.shown == n }
    }

    /// Replace the explainer's `index.json` as `dw explain` does: written whole, renamed into place.
    ///
    /// @param data - The index as JSON.
    /// @returns False when it could not be written.
    @discardableResult
    func writeIndex(_ data: Data) -> Bool {
        (try? data.write(to: URL(fileURLWithPath: explainIndexPath), options: .atomic)) != nil
    }

    /// Where the explainer's page itself draws the middle of a link, on screen.
    ///
    /// Why it exists: the box the HUD holds for a link is made from the page's message. This asks the
    /// page a second time, by another road (the link's own box in the page, laid on the web view's
    /// box on screen), so a wrong conversion in the HUD shows.
    ///
    /// @returns nil when the page has no such link or gave no answer within 3 s.
    func pageMiddle(of link: FixtureLink) -> NSPoint? {
        guard let web = views(WKWebView.self, in: explainer.panel.contentView).first, let window = web.window else { return nil }
        var answer: Any?
        var answered = false
        let script = """
        (() => {
          const link = [...document.querySelectorAll('a[href]')].find(a => a.getAttribute('href').endsWith('\(link.href)'));
          const box = link && link.getClientRects()[0];
          return box ? [box.left + box.width / 2, box.top + box.height / 2] : null;
        })()
        """
        web.evaluateJavaScript(script) { value, _ in answer = value; answered = true }
        reach { answered }
        guard let middle = answer as? [NSNumber], middle.count == 2 else { return nil }
        // The page counts CSS pixels from the web view's top-left corner; the zoom makes points of them
        let onScreen = window.convertToScreen(web.convert(web.bounds, to: nil))
        return NSPoint(x: onScreen.minX + CGFloat(middle[0].doubleValue) * web.pageZoom,
                       y: onScreen.maxY - CGFloat(middle[1].doubleValue) * web.pageZoom)
    }

    /// How far under a preview's top edge its own page draws the middle of a row, in points.
    ///
    /// Why it exists: the rules place a preview by where they say its first linked row is
    /// (codePreviewRowOffset). This asks the preview's page where it drew that row, so a page whose
    /// rows, padding or zoom differ from what the rules count with shows.
    ///
    /// @returns nil when the page has no such row or gave no answer within 3 s.
    func rowMiddle(_ line: Int, in panel: CodePreviewPanel) -> CGFloat? {
        guard let web = views(WKWebView.self, in: panel.panel.contentView).first else { return nil }
        let answer = text(panel, "(() => { const row = document.querySelector('.row[data-line=\"\(line)\"]'); if (!row) return ''; const box = row.getBoundingClientRect(); return String(box.top + box.height / 2); })()")
        guard let css = Double(answer) else { return nil }
        // The page counts CSS pixels from the web view's top edge; the zoom makes points of them
        return panel.panel.frame.height - web.convert(web.bounds, to: nil).maxY + CGFloat(css) * web.pageZoom
    }

    /// The rows of a preview's page that lie whole in its view, from the first to the last, as "9-15".
    ///
    /// Why it exists: which rows a reader sees is decided by the panel's size and the page's zoom and
    /// scroll position together. The page keeps its first 6 and last 6 CSS px empty (code.html) and a
    /// note row covers the 20 under the first, so this asks the page which rows lie whole between
    /// those bands. A preview that is too tall or too short for its rows, or a page at another zoom
    /// than its panel was sized for, shows as other rows.
    ///
    /// @param panel - The preview; nil when none showed.
    /// @returns The numbers of the first and the last row joined by "-"; "none" when no row lies
    ///   whole in view, "no preview" without a panel, "" when the page gave no answer within 3 s.
    func rowsInView(_ panel: CodePreviewPanel?) -> String {
        guard let panel else { return "no preview" }
        return text(panel, """
        (() => {
          const top = (document.getElementById('note') ? 20 : 0) + 6, bottom = innerHeight - 6;
          const whole = [...document.querySelectorAll('.row')].filter(row => {
            const box = row.getBoundingClientRect();
            return box.top >= top - 0.5 && box.bottom <= bottom + 0.5;
          });
          return whole.length ? whole[0].dataset.line + '-' + whole[whole.length - 1].dataset.line : 'none';
        })()
        """)
    }

    /// True when a preview shows its page: the panel covers the page until the code is drawn.
    func showsItsPage(_ panel: CodePreviewPanel?) -> Bool {
        views(WKWebView.self, in: panel?.panel.contentView).first?.alphaValue == 1
    }

    /// One line for preview.log: numbers a failed comparison is read with.
    func log(_ line: String) {
        FileHandle.standardError.write(Data((line + "\n").utf8))
    }

    /// Save a picture of a preview's own window, with `--captures`. No assertion reads it.
    func picture(_ panel: CodePreviewPanel?, _ name: String) {
        guard wantsCaptures, let panel else { return }
        // The window server shows a new frame a moment after it was drawn
        spin(0.3)
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        task.arguments = ["-x", "-o", "-l", "\(panel.panel.windowNumber)", "\(scratch)/\(name).png"]
        guard (try? task.run()) != nil else { return }
        task.waitUntilExit()
    }

    /// Whether a preview stands where its first linked row is level with its link.
    ///
    /// A preview opens with three rows over the first linked one, so that row's middle lies
    /// 32 + 6 + 3.5 × 20 = 108 pt under the preview's top edge (32 + 76 × 1.5 = 146 pt with the pages
    /// at 150 %: the header keeps its height).
    ///
    /// @param zoom - The pages' zoom: 1 or 1.5.
    /// @returns nil when the preview could not stand there (it would come within 10 pt of the screen's
    ///   edge: the rules then move it in).
    private func levelDifference(of frame: NSRect, beside link: NSRect, zoom: CGFloat = 1) -> CGFloat? {
        let offset: CGFloat = zoom == 1 ? 108 : 146
        let top = link.midY + offset
        guard frame.height > 0, top <= visible.maxY - 10, top - frame.height >= visible.minY + 10 else { return nil }
        return abs((frame.maxY - offset) - link.midY)
    }

    // MARK: one preview

    private func showsBesideTheExplainer() {
        // Value: protects=a reader whose pointer rests 0.3 s on a code link sees its code in a panel that
        //   leaves the explainer's page uncovered, is whole on the screen, and has its first linked row
        //   beside the link (B1);
        //   fails_when=nothing shows after 0.3 s, it shows before the pointer has rested, it covers the
        //   explainer, it is partly off the screen, it stands a row or more away from the link, the HUD
        //   takes the link to be elsewhere than the page draws it, or the preview's page draws its first
        //   linked row elsewhere than the rules count with (each at the usual size and enlarged);
        //   no_claim=the pointer is the check's (the real one: the recording of D2); on a screen too low
        //   for a preview beside the first paragraph the comparison of heights fails instead of passing unseen
        report.test("W1", "0.3 s after the pointer came to a code link its preview is on screen, clear of the explainer and level with the link") { expect in
            // Arrange: the pointer comes to the link to Board.tsx#L289-L307, in the first paragraph of page 1
            startOver()
            let rested = rest(on: Fixture.board)
            let link = previews.link?.1 ?? .zero
            let drawnAt = pageMiddle(of: Fixture.board) ?? .zero
            // Act
            advance(0.29)
            let early = previews.unpinned != nil
            advance(0.01)
            let shown = reach { self.previews.unpinned?.isDrawn == true }
            let panel = previews.unpinned
            let frame = panel?.panel.frame ?? .zero
            let onScreenAndOpaque = [panel?.panel.isVisible ?? false, panel?.panel.alphaValue == 1, showsItsPage(panel)]
            let rowUnderTop = panel.flatMap { rowMiddle(289, in: $0) }
            picture(panel, "w1-board")
            // Act: the same link anew, with the pages enlarged to 150 %
            startOver()
            settings.set("explain.zoom", 1.5)
            let enlarged = hover(Fixture.board)
            let enlargedLink = previews.link?.1 ?? .zero
            let enlargedDrawnAt = pageMiddle(of: Fixture.board) ?? .zero
            let enlargedFrame = enlarged?.panel.frame ?? .zero
            let enlargedRowUnderTop = enlarged.flatMap { rowMiddle(289, in: $0) }
            startOver()
            settings.set("explain.zoom", 1)
            log("W1: link \(link), drawn at \(drawnAt), preview \(frame), row 289 drawn \(rowUnderTop.map { "\($0)" } ?? "nowhere") pt under its top; "
                + "at 150 %: link \(enlargedLink), drawn at \(enlargedDrawnAt), preview \(enlargedFrame), row 289 drawn \(enlargedRowUnderTop.map { "\($0)" } ?? "nowhere") pt under its top")
            // Assert
            expect.isTrue(rested, found: "the page did not report the link", expected: "the link to Board.tsx#L289-L307 under the pointer")
            expect.isTrue(abs(link.midX - drawnAt.x) <= 1 && abs(link.midY - drawnAt.y) <= 1,
                          found: "the HUD holds the link at \(NSPoint(x: link.midX, y: link.midY)), the page draws its middle at \(drawnAt)",
                          expected: "the same place on screen, within 1 pt")
            expect.isTrue(enlarged != nil && abs(enlargedLink.midX - enlargedDrawnAt.x) <= 1 && abs(enlargedLink.midY - enlargedDrawnAt.y) <= 1,
                          found: "at 150 % the HUD holds the link at \(NSPoint(x: enlargedLink.midX, y: enlargedLink.midY)), the page draws its middle at \(enlargedDrawnAt) (a preview showed: \(enlarged != nil))",
                          expected: "the same place on screen, within 1 pt")
            expect.isTrue(!enlargedFrame.intersects(explainer.panel.frame) && visible.contains(enlargedFrame),
                          found: "at 150 % the preview \(enlargedFrame) meets the explainer \(explainer.panel.frame) or leaves the visible frame \(visible)",
                          expected: "a preview clear of the explainer and inside the visible frame")
            expect.equal(early, false, "a preview on screen 0.29 s after the pointer came to the link")
            expect.isTrue(shown, found: "no preview with its code drawn 0.3 s after the pointer came to the link", expected: "one preview, its code drawn")
            expect.equal(onScreenAndOpaque, [true, true, true], "the preview's window is on screen, opaque, and shows its page")
            expect.isTrue(!frame.intersects(explainer.panel.frame), found: "the preview \(frame) meets the explainer \(explainer.panel.frame)",
                          expected: "no point in common")
            expect.isTrue(visible.contains(frame), found: "the preview \(frame) leaves the visible frame \(visible)", expected: "the preview inside it")
            let difference = levelDifference(of: frame, beside: link)
            expect.isTrue((difference ?? .infinity) <= 20,
                          found: difference.map { "the first linked row is \($0) pt from the link's height (preview \(frame), link \(link))" }
                              ?? "this screen (\(visible)) is too low for a preview level with the link at \(link)",
                          expected: "20 pt (one row) at most")
            expect.isTrue(abs((rowUnderTop ?? .infinity) - 108) <= 1,
                          found: "the preview's page draws the middle of row 289 \(rowUnderTop.map { "\($0) pt" } ?? "nowhere") under the preview's top edge",
                          expected: "108 pt, within 1 pt (the header's 32, 6 of padding and three and a half rows of 20)")
            expect.isTrue(abs((enlargedRowUnderTop ?? .infinity) - 146) <= 1,
                          found: "at 150 % the preview's page draws the middle of row 289 \(enlargedRowUnderTop.map { "\($0) pt" } ?? "nowhere") under the preview's top edge",
                          expected: "146 pt, within 1 pt (the header's 32, then 6 of padding and three and a half rows of 20, all times 1.5)")
            let enlargedDifference = levelDifference(of: enlargedFrame, beside: enlargedLink, zoom: 1.5)
            expect.isTrue((enlargedDifference ?? .infinity) <= 30,
                          found: enlargedDifference.map { "at 150 % the first linked row is \($0) pt from the link's height (preview \(enlargedFrame), link \(enlargedLink))" }
                              ?? "this screen (\(visible)) is too low for a preview at 150 % level with the link at \(enlargedLink)",
                          expected: "30 pt (one row at 150 %) at most")
        }
    }

    private func showsTheLinkedRows() {
        // Value: protects=the preview of a link to rows 289 to 307 of a 581-row file names the file and the
        //   lines, numbers its rows, marks exactly rows 289 to 307, opens with row 286 at its top, lets the
        //   reader scroll to the first and the last row, returns to the linked rows from its header, and
        //   opens only the link rebuilt from its parts (B2);
        //   fails_when=another file's text or other rows show, the marks are off by one, it opens elsewhere,
        //   the file's ends cannot be reached, or the header opens what the page handed over;
        //   no_claim=the wheel is not turned (the page's scroll position is set and read: B10 is tried by
        //   hand); colours of the code are packages/codepreview's
        report.test("W2", "the preview of Board.tsx#L289-L307 names file and lines, marks rows 289 to 307, opens on row 286 and scrolls to both ends") { expect in
            // Arrange
            startOver()
            guard let panel = hover(Fixture.board) else {
                expect.isTrue(false, found: "no preview of the link showed", expected: "the preview of Board.tsx#L289-L307")
                return
            }
            // Act
            let rows = text(panel, "document.querySelectorAll('.row').length")
            let numbers = text(panel, "[...document.querySelectorAll('.row')].slice(285, 288).map(row => row.querySelector('.num').textContent).join(',')")
            let code = text(panel, "document.querySelector('.row[data-line=\"289\"] .code').textContent")
            let marked = text(panel, "[...document.querySelectorAll('.row.linked')].map(row => row.dataset.line).join(',')")
            let opensOn = text(panel, "document.scrollingElement.scrollTop")
            let firstRow = text(panel, "(() => { const page = document.scrollingElement; page.scrollTop = 0; return page.scrollTop + ',' + document.querySelector('.row[data-line=\"1\"]').getBoundingClientRect().top; })()")
            let lastRow = text(panel, "(() => { const page = document.scrollingElement; page.scrollTop = page.scrollHeight; return String(document.querySelector('.row[data-line=\"581\"]').getBoundingClientRect().bottom <= innerHeight); })()")
            let pressedLines = pressText("L289–307", in: panel)
            let backOn = text(panel, "document.scrollingElement.scrollTop")
            let pressedPath = pressText("src/board/Board.tsx", in: panel)
            // Assert
            expect.equal(panel.pathText, "src/board/Board.tsx", "the path in the header")
            expect.equal(panel.linesText, "L289–307", "the lines in the header")
            expect.equal(rows, "581", "rows of the file in the page")
            expect.equal(numbers, "286,287,288", "numbers of rows 286 to 288")
            expect.equal(code, "export const row289 = (card: Card): string => card.title.slice(0, 289)", "the code of row 289")
            expect.equal(marked, "289,290,291,292,293,294,295,296,297,298,299,300,301,302,303,304,305,306,307", "rows marked as linked")
            expect.equal(opensOn, "5700", "scroll position when it opens (row 286 at the top is 285 × 20)")
            expect.equal(firstRow, "0,6", "scroll position and top of row 1 after scrolling to the start")
            expect.equal(lastRow, "true", "row 581 is in view after scrolling to the end")
            expect.equal(pressedLines, true, "the header has the lines as a control")
            expect.equal(backOn, "5700", "scroll position after the lines in the header were pressed")
            expect.equal(pressedPath, true, "the header has the path as a control")
            expect.equal(opened.map(\.absoluteString), ["https://github.com/acme/shop/blob/\(Fixture.commit)/src/board/Board.tsx?plain=1#L289-L307"],
                         "links opened by pressing the path")
        }
    }

    private func staysAndGoes() {
        // Value: protects=a reader can move from the link into the preview and read there for as long as they
        //   like, a pointer passing over other things does not close it, and it goes 0.4 s after the pointer
        //   came to rest elsewhere (B4);
        //   fails_when=it closes under a pointer that is on the link or on it, closes while the pointer still
        //   moves, is still there 0.4 s after the pointer stopped, or goes before that;
        //   no_claim=the 10 s are 10 s of the check's clock, not of the wall; the real pointer's path from the
        //   link to the preview is in the recording of D2
        report.test("W3", "the preview stays while the pointer is on the link, on the preview or moving, and goes 0.4 s after the pointer came to rest elsewhere") { expect in
            // Arrange
            startOver()
            guard let panel = hover(Fixture.board) else {
                expect.isTrue(false, found: "no preview of the link showed", expected: "the preview of Board.tsx#L289-L307")
                return
            }
            // Act: 10 s on the link, 10 s on the preview, 10 s moving on the empty desktop, then at rest there
            advance(10)
            let onTheLink = previews.unpinned === panel
            leave(to: NSPoint(x: panel.panel.frame.midX, y: panel.panel.frame.midY))
            advance(10)
            let onThePreview = previews.unpinned === panel
            point = emptyDesktop
            wanders = true
            advance(10)
            let whileMoving = previews.unpinned === panel
            wanders = false
            letTicksRun()
            advance(0.39)
            let justBefore = previews.unpinned === panel
            advance(0.01)
            let gone = reach { self.previews.unpinned == nil }
            // Assert
            expect.equal(onTheLink, true, "the preview is there after 10 s on the link")
            expect.equal(onThePreview, true, "the preview is there after 10 s on the preview")
            expect.equal(whileMoving, true, "the preview is there after 10 s of a pointer that moves off both")
            expect.equal(justBefore, true, "the preview is there 0.39 s after the pointer came to rest off both")
            expect.equal(gone, true, "the preview is gone 0.40 s after the pointer came to rest off both")
            expect.equal(panel.panel.isVisible, false, "its window is on screen afterwards")
        }
    }

    private func closesOnAMouseDown() {
        // Value: protects=a click anywhere outside the preview puts it away at once, a click on the preview itself
        //   (to select code, to scroll) keeps it, and a preview closed by a click on its own link does not pop
        //   back under the pointer that is still there (B5);
        //   fails_when=the preview outlives a mouse-down outside it, goes at a mouse-down on itself, or shows
        //   again while the pointer never left the link;
        //   no_claim=the mouse-down is the check's call of the function the click watcher calls, not a click
        //   (the watcher is switched off so that the user's own clicks close nothing during the check); that
        //   the click on the link still opens its URL is the explainer's own, unchanged behaviour
        report.test("W4", "a mouse-down outside the preview closes it at once, one on the preview keeps it, and it does not come back under a pointer that stayed on the link") { expect in
            // Arrange: a preview, and the pointer on the preview itself
            startOver()
            let first = hover(Fixture.board)
            if let first { leave(to: NSPoint(x: first.panel.frame.midX, y: first.panel.frame.midY)) }
            // Act: the button goes down there
            previews.mouseDown()
            let afterInside = first != nil && previews.unpinned === first
            // Act: the pointer goes to the empty desktop and the button goes down there
            leave()
            previews.mouseDown()
            let afterOutside = previews.unpinned == nil
            // Arrange: a preview again, the pointer still on its link
            let second = hover(Fixture.board)
            let opensBefore = opened.count
            // Act: the button goes down on the link, and the pointer stays for 10 s
            previews.mouseDown()
            let afterOnLink = previews.unpinned == nil
            advance(10)
            let cameBack = previews.unpinned != nil
            // Assert
            expect.equal([first != nil, second != nil], [true, true], "a preview showed before each mouse-down")
            expect.equal(afterInside, true, "the preview is there after a mouse-down on the preview itself")
            expect.equal(afterOutside, true, "the preview is gone right after a mouse-down on the empty desktop")
            expect.equal(afterOnLink, true, "the preview is gone right after a mouse-down on its link")
            expect.equal(cameBack, false, "a preview shows again within 10 s under the pointer that stayed on the link")
            expect.equal(opened.count, opensBefore, "links the previews opened themselves")
        }
    }

    private func followsToASecondLink() {
        // Value: protects=moving on to another code link swaps the code in the one preview that follows the
        //   pointer, and moves it level with the new link (B6);
        //   fails_when=the first link's code stays, a second window opens, or the preview stays beside the
        //   first link;
        //   no_claim=as W1 for the place
        report.test("W5", "a rest of 0.3 s on a second link puts that link's code and place in the same preview") { expect in
            // Arrange: the preview of Board.tsx, then the pointer comes to the link to Card.tsx#L12
            startOver()
            let first = hover(Fixture.board)
            let rested = rest(on: Fixture.card)
            let link = previews.link?.1 ?? .zero
            // Act
            advance(0.29)
            let early = Fixture.card.isThe(previews.unpinned?.link)
            advance(0.01)
            let shown = reach { Fixture.card.isThe(self.previews.unpinned?.link) && self.previews.unpinned?.isDrawn == true }
            let panel = previews.unpinned
            let rows = panel.map { text($0, "document.querySelectorAll('.row').length") } ?? ""
            let marked = panel.map { text($0, "[...document.querySelectorAll('.row.linked')].map(row => row.dataset.line).join(',')") } ?? ""
            let opensOn = panel.map { text($0, "document.scrollingElement.scrollTop") } ?? ""
            picture(panel, "w5-card")
            // Assert
            expect.equal([first != nil, rested], [true, true], "the first preview showed and the page reported the second link")
            expect.equal(early, false, "the second link's code 0.29 s after the pointer came to it")
            expect.equal(shown, true, "the second link's code 0.3 s after the pointer came to it")
            expect.equal(panel === first, true, "the same preview shows it")
            expect.equal(onScreen.count, 1, "previews on screen")
            expect.equal([panel?.pathText ?? "", panel?.linesText ?? ""], ["src/board/Card.tsx", "L12"], "path and lines in the header")
            expect.equal([rows, marked, opensOn], ["40", "12", "160"], "rows of the file, the row marked, and the scroll position (row 9 at the top is 8 × 20)")
            let frame = panel?.panel.frame ?? .zero
            let difference = levelDifference(of: frame, beside: link)
            log("W5: link \(link), preview \(frame)")
            expect.isTrue((difference ?? .infinity) <= 20,
                          found: difference.map { "the linked row is \($0) pt from the second link's height (preview \(frame), link \(link))" }
                              ?? "this screen (\(visible)) is too low for a preview level with the link at \(link)",
                          expected: "20 pt (one row) at most")
        }
    }

    private func saysWhyThereIsNoCode() {
        // Written by the coverage audit of /gstack-ship (the four ok-file rows).
        // Value: protects=a link whose code dw did not keep still answers the pointer: two rows say why there
        //   is no code and that the link itself still works (B7); and so does a link whose entry says ok but
        //   whose file is gone, empty, over 1 MiB or not UTF-8, which never shows an empty panel;
        //   fails_when=such a link shows nothing, shows another file's code, or names the wrong reason; or an ok
        //   entry whose file cannot be read draws an empty panel or rows of what is there (the guard of
        //   CodePreviews.content(for:) dropped or loosened);
        //   why_new=the eight statuses are those dw writes for a file it did not keep; none of them is an ok
        //   entry, and U30 and U32 hold the rules for an entry, not the HUD's reading of the file it names;
        //   seam=none;
        //   no_claim=the entries and their files are written by the check's script, not by dw (dw-check holds
        //   how dw finds each status, and that dw keeps no file over 1 MiB); the rest on each link is the
        //   check's held pointer and clock, not the real ones
        report.test("W6", "a link whose code was not kept, or is kept in a file that cannot be read, shows two rows that say why, and no code") { expect in
            // Arrange: one link per status, one the index has no entry for, and four whose entry says ok
            startOver()
            let hint = "リンクをクリックすると GitHub で開きます"
            let cases: [(link: FixtureLink, says: String)] = [
                (Fixture.later, "このリンクのコードは、まだ取り込まれていません"),
                (Fixture.status("missing"), "このコミットに、このファイルはありません"),
                (Fixture.status("not-a-file"), "このリンクが指しているのはファイルではありません"),
                (Fixture.status("too-large"), "ファイルが大きいため表示しません（1 MB 超）"),
                (Fixture.status("empty"), "このファイルは空です"),
                (Fixture.status("binary"), "テキストとして読めないファイルのため表示しません"),
                (Fixture.status("not-utf8"), "テキストとして読めないファイルのため表示しません"),
                (Fixture.status("unread"), "コードを読み込めませんでした（手元のクローンにも GitHub にも見つかりません）"),
                // The index says the file was kept; the file it names is gone, has no bytes, has one byte over 1 MiB, or is Latin-1
                (Fixture.status("ok-file-gone"), "コードを読み込めませんでした（手元のクローンにも GitHub にも見つかりません）"),
                (Fixture.status("ok-file-empty"), "コードを読み込めませんでした（手元のクローンにも GitHub にも見つかりません）"),
                (Fixture.status("ok-file-over-limit"), "コードを読み込めませんでした（手元のクローンにも GitHub にも見つかりません）"),
                (Fixture.status("ok-file-not-utf8"), "コードを読み込めませんでした（手元のクローンにも GitHub にも見つかりません）"),
            ]
            for (link, says) in cases {
                // Act
                let panel = hover(link)
                let shows = panel.map { text($0, "[...document.querySelectorAll('.notice-row')].map(row => row.textContent).join('|') + ' / rows of code: ' + document.querySelectorAll('.row').length") } ?? "no preview"
                if link.path == "src/status/missing.ts" { picture(panel, "w6-missing") }
                // Assert
                expect.equal(shows, "\(says)|\(hint) / rows of code: 0", "what the preview of \(link.path) shows")
                expect.equal(panel?.panel.frame.height ?? 0, 84, "height of the preview of \(link.path) (the header's 32 and two rows of 20 with 12 around them)")
            }
        }
    }

    private func liesOverAWideExplainer() {
        // Value: protects=when the explainer leaves no room beside it, the preview lies over the page without
        //   covering the row the reader is on, and is no taller than the room on its side of that row (B8);
        //   fails_when=the preview covers the link, leaves the screen, or shows nowhere;
        //   no_claim=the page is scrolled by the check's script (the link's place then is the page's own
        //   answer); only an explainer exactly as large as the visible frame is tried
        report.test("W7", "over an explainer as wide as the screen the preview lies above or below the row of the link, never on it") { expect in
            // Arrange: the explainer over the whole visible frame, showing the long page
            startOver()
            let whole = visible
            try? "{\"explain\": [\(whole.minX), \(whole.minY), \(whole.width), \(whole.height)]}".write(toFile: placeRequestPath, atomically: true, encoding: .utf8)
            let placed = reach { self.explainer.panel.frame == whole }
            let paged = showPage(2)
            let places: [(name: String, link: FixtureLink, scroll: String)] = [
                ("at the top", Fixture.top, "document.querySelector('h1').scrollIntoView({ block: 'start', behavior: 'instant' })"),
                ("in the middle", Fixture.middle, "link.scrollIntoView({ block: 'center', behavior: 'instant' })"),
                ("at the bottom", Fixture.bottom, "link.scrollIntoView({ block: 'end', behavior: 'instant' })"),
            ]
            expect.equal([placed, paged], [true, true], "the explainer took the whole visible frame and shows page 2")
            for (name, link, scroll) in places {
                // Act
                leave()
                let panel = hover(link, scroll: scroll)
                let frame = panel?.panel.frame ?? .zero
                let row = previews.link?.1 ?? .zero
                if name == "in the middle" { picture(panel, "w7-middle") }
                // Assert
                expect.isTrue(panel != nil, found: "no preview for the link \(name)", expected: "its preview")
                expect.isTrue(frame.intersects(explainer.panel.frame), found: "the preview \(frame) for the link \(name) is clear of the explainer",
                              expected: "a preview over the explainer, which fills the screen")
                expect.isTrue(frame.minY >= row.maxY || frame.maxY <= row.minY, found: "the preview \(frame) covers the row of the link \(name) (\(row))",
                              expected: "a preview above or below that row")
                let room = frame.minY >= row.maxY ? whole.maxY - row.maxY : row.minY - whole.minY
                expect.isTrue(frame.height <= room + 0.5, found: "the preview for the link \(name) is \(frame.height) pt tall with \(room) pt on its side of the row",
                              expected: "no taller than the room")
                expect.isTrue(whole.contains(frame), found: "the preview \(frame) for the link \(name) leaves the visible frame \(whole)", expected: "the preview inside it")
            }
            // The explainer back in its default frame, on page 1: the next assertions start from there
            startOver()
            settings.perform("explain.reset")
            showPage(1)
        }
    }

    private func goesWithItsPage() {
        // Value: protects=the preview that follows the pointer never outlives the page its link is on: it
        //   goes when another page is shown and when the explainer is closed, and the link of the page that
        //   went shows nothing on the next one (B12, first half);
        //   fails_when=the preview stays over another page or over the place the explainer was, or a preview
        //   of the earlier page's link opens on the new page;
        //   no_claim=the page is changed by writing the index as dw explain does, the explainer is closed
        //   through its setting (the header's close button sets the same setting)
        report.test("W8", "showing another page or closing the explainer closes the preview that follows the pointer") { expect in
            // Arrange: a preview on page 1
            startOver()
            let first = hover(Fixture.board)
            // Act: page 2 is shown; the pointer has not moved, for 10 s
            let paged = showPage(2)
            let afterPage = reach { self.previews.unpinned == nil }
            advance(10)
            let onNextPage = previews.unpinned != nil
            // Arrange: back on page 1, a preview again
            showPage(1)
            let second = hover(Fixture.card)
            // Act: the explainer is closed
            settings.set("explain.visible", 0)
            let closed = reach { !self.explainer.panel.isVisible }
            let afterClose = reach { self.previews.unpinned == nil }
            settings.set("explain.visible", 1)
            reach { self.explainer.panel.isVisible }
            // Assert
            expect.equal([first != nil, second != nil, paged, closed], [true, true, true, true], "the previews showed, page 2 was shown and the explainer closed")
            expect.equal(afterPage, true, "the preview is gone once page 2 shows")
            expect.equal(onNextPage, false, "a preview opens on page 2 within 10 s for the link the pointer was on")
            expect.equal(afterClose, true, "the preview is gone once the explainer is closed")
        }
    }

    private func isConcealedWithTheHUD() {
        // Value: protects=while dw clicks on the screen and while the reader has hidden the HUD, no preview is
        //   in the way: none shows and none takes a click, pinned or not, and all are back afterwards as they
        //   were, although dw took the pointer elsewhere for its click (B12, second half);
        //   fails_when=a preview stays visible or keeps taking clicks, or the one that follows the pointer is
        //   closed because the pointer rested elsewhere while it could not be seen;
        //   no_claim=the hide shortcut itself is not pressed (a scratch HUD registers none): the function it
        //   calls is; what is on the display is not captured, the windows' own opacity and click-through are read
        report.test("W9", "while dw clicks and while the HUD is hidden every preview is out of sight and takes no click, and is back afterwards") { expect in
            // Arrange: one pinned preview and one that follows the pointer, which rests on its link
            startOver()
            let kept = hover(Fixture.board)
            if let kept { press("コードをピン留め", in: kept) }
            let follower = hover(Fixture.card)
            let both = [kept, follower].compactMap { $0 }
            func outOfSight() -> Bool { both.allSatisfy { $0.panel.alphaValue == 0 && $0.panel.ignoresMouseEvents } }
            func inSight() -> Bool { both.allSatisfy { $0.panel.alphaValue == 1 && !$0.panel.ignoresMouseEvents && $0.panel.isVisible } }
            // Act: dw click-xy takes the pointer to the empty desktop and clicks there, for 10 s
            FileManager.default.createFile(atPath: mirrorSuspendPath, contents: Data())
            let concealed = reach { outOfSight() }
            leave()
            advance(10)
            let stillTheSame = previews.unpinned === follower && previews.pinned.count == 1 && previews.pinned.first === kept
            try? FileManager.default.removeItem(atPath: mirrorSuspendPath)
            let back = reach { inSight() }
            // Act: the reader hides the HUD for 10 s and shows it again; the pointer rests where dw left it
            hud.toggleHidden()
            let hidden = reach { outOfSight() }
            advance(10)
            hud.toggleHidden()
            let shownAgain = reach { inSight() }
            // Assert
            expect.equal(both.count, 2, "previews on screen before")
            expect.equal(concealed, true, "both previews are transparent and click-through while mirror-suspend exists")
            expect.equal(back, true, "both are opaque and take clicks once mirror-suspend is gone")
            expect.equal(stillTheSame, true, "the same two previews are kept through the 10 s with the pointer at rest elsewhere, one pinned and one following the pointer")
            expect.equal(hidden, true, "both previews are transparent and click-through while the HUD is hidden")
            expect.equal(shownAgain, true, "both are back when the HUD is shown again after 10 s, the pointer at rest elsewhere all the while")
        }
    }

    private func staysAwayWhenSwitchedOff() {
        // Value: protects=a reader who switches the previews off in the settings gets links that behave as
        //   before: open previews close, pinned ones too, and resting on a link shows nothing; switching it
        //   on again brings them back (B13, and the rollback of the spec);
        //   fails_when=a preview survives the switch, one shows while it is off, or none shows after it is on again;
        //   no_claim=the setting is set through the store, as the settings card sets it; the card itself is not opened
        report.test("W10", "with the setting off no preview shows and the open ones close; switched on again, a rest on a link shows its code") { expect in
            // Arrange: one pinned preview and one that follows the pointer
            startOver()
            let kept = hover(Fixture.board)
            if let kept { press("コードをピン留め", in: kept) }
            let follower = hover(Fixture.card)
            // Act: the setting goes off
            settings.set("explain.codePreview", 0)
            let afterSwitch = onScreen.count
            // Act: the pointer leaves, comes to a link again and rests 10 s
            leave()
            explainer.evaluate(pointerScript(on: Fixture.board, scroll: nil))
            spin(0.3)
            clock.now += 10
            spin(0.3)
            let whileOff = onScreen.count
            // Act: the setting goes on, and the pointer comes to the link anew
            settings.set("explain.codePreview", 1)
            leave()
            let again = hover(Fixture.board)
            // Assert
            expect.equal([kept != nil, follower != nil], [true, true], "two previews showed before the switch")
            expect.equal(afterSwitch, 0, "previews on screen right after the setting went off")
            expect.equal(whileOff, 0, "previews on screen after 10 s on a link with the setting off")
            expect.equal(again != nil, true, "a preview shows for a rest on a link with the setting on again")
        }
    }

    private func showsCodeThatArrivesLater() {
        // Value: protects=a reader who came to a link while dw was still reading its file sees the code in the
        //   same preview once dw has it, without moving the pointer (B16);
        //   fails_when=the notice stays after the entry arrived, or another preview opens for it;
        //   no_claim=the entry is written by the check, not by dw; how soon the code shows is measured on the
        //   real clock and written to preview.log, not asserted (the HUD reads the index every 0.25 s)
        report.test("W11", "a preview that says the code was not read yet shows the code once it is in the index") { expect in
            // Arrange: the link the index has no entry for
            startOver()
            let panel = hover(Fixture.later)
            let before = panel.map { text($0, "document.querySelectorAll('.notice-row').length + ' notice rows, ' + document.querySelectorAll('.row').length + ' rows of code'") } ?? "no preview"
            // Act: dw has read the file: the file first, then its entry in the index
            let file = "\(explainDir)/code/files/0003.txt", indexPath = "\(explainDir)/code/index.json"
            try? "export const first = 1\nexport const second = 2\nexport const third = 3\nexport const fourth = 4\nexport const fifth = 5\n"
                .write(toFile: file, atomically: true, encoding: .utf8)
            if let data = FileManager.default.contents(atPath: indexPath), var index = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
               var files = index["files"] as? [String: Any] {
                files["acme/shop@\(Fixture.commit):src/status/later.ts"] = ["status": "ok", "file": "0003.txt", "lines": 5, "bytes": 117, "source": "gh"]
                index["files"] = files
                try? JSONSerialization.data(withJSONObject: index).write(to: URL(fileURLWithPath: indexPath), options: .atomic)
            }
            let written = Date()
            let arrived = reach(within: 5) { panel?.content?.notice == nil && panel?.isDrawn == true }
            FileHandle.standardError.write(Data("W11: the code showed \(String(format: "%.2f", Date().timeIntervalSince(written))) s after its entry was written\n".utf8))
            let after = panel.map { text($0, "document.querySelectorAll('.notice-row').length + ' notice rows, rows of code marked: ' + [...document.querySelectorAll('.row.linked')].map(row => row.dataset.line).join(',')") } ?? "no preview"
            // Assert
            expect.equal(before, "2 notice rows, 0 rows of code", "the preview before the entry arrived")
            expect.equal(arrived, true, "the preview has drawn code within 5 s of the entry")
            expect.equal(after, "0 notice rows, rows of code marked: 1,2,3,4,5", "the preview after the entry arrived")
            expect.equal(previews.unpinned === panel, true, "it is the same preview")
            expect.equal(panel?.panel.frame.height ?? 0, 144, "its height (the header's 32 and five rows of 20 with 12 around them)")
        }
    }

    // MARK: pins and several previews

    private func staysWhenPinned() {
        // Value: protects=a pinned preview is the reader's to keep: it stays when the pointer leaves, when
        //   another page is shown and when the explainer is closed, and goes when its ✕ is pressed (C1);
        //   fails_when=a pinned preview closes with any of those, the pin button does not pin, or ✕ does not close;
        //   no_claim=the buttons are pressed through AppKit's performClick, not by a click of the pointer (D2)
        report.test("W12", "a pinned preview stays when the pointer leaves, another page shows and the explainer closes; its ✕ closes it") { expect in
            // Arrange
            startOver()
            let panel = hover(Fixture.board)
            // Act: the pin is pressed, then the pointer rests 10 s on the empty desktop
            let pressed = panel.map { press("コードをピン留め", in: $0) } ?? false
            let pinned = panel?.isPinned == true && previews.pinned.count == 1 && previews.unpinned == nil
            picture(panel, "w12-pinned")
            leave()
            advance(10)
            let afterLeaving = panel?.panel.isVisible == true && panel?.content != nil
            // Act: page 2, then the explainer closed
            showPage(2)
            letTicksRun()
            let afterPage = panel?.panel.isVisible == true && panel?.content != nil
            settings.set("explain.visible", 0)
            reach { !self.explainer.panel.isVisible }
            letTicksRun()
            let afterClose = panel?.panel.isVisible == true && panel?.content != nil
            // Act: its ✕
            let closed = panel.map { press("コードを閉じる", in: $0) } ?? false
            let afterX = previews.pinned.isEmpty && panel?.panel.isVisible == false
            settings.set("explain.visible", 1)
            reach { self.explainer.panel.isVisible }
            showPage(1)
            // Assert
            expect.equal([pressed, closed], [true, true], "the header has a pin button and a close button")
            expect.equal(pinned, true, "the preview is pinned, and none follows the pointer")
            expect.equal(afterLeaving, true, "it is on screen after 10 s with the pointer at rest elsewhere")
            expect.equal(afterPage, true, "it is on screen after page 2 was shown")
            expect.equal(afterClose, true, "it is on screen after the explainer was closed")
            expect.equal(afterX, true, "it is gone after its ✕ was pressed")
        }
    }

    private func showsClearOfAPinnedOne() {
        // Value: protects=a reader comparing two pieces of code sees both whole: the second preview does not
        //   lie on the pinned one, nor on the explainer, and is on the screen (C2);
        //   fails_when=the second preview covers the pinned one, covers the page, or leaves the screen;
        //   no_claim=a screen too small for both beside the explainer is not this case (the rules then overlap
        //   them: U62)
        report.test("W13", "with one preview pinned, the preview of a second link shows clear of it") { expect in
            // Arrange: the preview of Board.tsx pinned where it opened
            startOver()
            let first = hover(Fixture.board)
            if let first { press("コードをピン留め", in: first) }
            // Act: the link in the next paragraph, whose preview would open on the same place
            let second = hover(Fixture.card)
            let one = first?.panel.frame ?? .zero, two = second?.panel.frame ?? .zero
            picture(second, "w13-second")
            // Assert
            expect.equal([first != nil, second != nil, first !== second], [true, true, true], "two previews, the first pinned")
            expect.isTrue(!two.intersects(one), found: "the second preview \(two) meets the pinned one \(one)", expected: "no point in common")
            expect.isTrue(!two.intersects(explainer.panel.frame), found: "the second preview \(two) meets the explainer \(explainer.panel.frame)", expected: "no point in common")
            expect.isTrue(visible.contains(two), found: "the second preview \(two) leaves the visible frame \(visible)", expected: "the preview inside it")
        }
    }

    private func keepsFourPinned() {
        // Value: protects=the screen never fills with previews: a fifth pin closes the one pinned first, and
        //   with one more that follows the pointer five are on screen at most (C3);
        //   fails_when=five stay pinned, the wrong one closes, or a sixth window is made;
        //   no_claim=where the five stand
        report.test("W14", "pinning a fifth preview closes the one pinned first: four pinned and one that follows the pointer at most") { expect in
            // Arrange and act: five links to rows 10, 50, 90, 130 and 170 of Board.tsx, each pinned in turn
            startOver()
            var pinnedCounts: [Int] = []
            for link in Fixture.pins.prefix(5) {
                if let panel = hover(link) { press("コードをピン留め", in: panel) }
                pinnedCounts.append(previews.pinned.count)
            }
            let kept = previews.pinned.map { $0.link?.lines?.lowerBound ?? 0 }
            // Act: a sixth link, to row 210
            let sixth = hover(Fixture.pins[5])
            // Assert
            expect.equal(pinnedCounts, [1, 2, 3, 4, 4], "pinned previews after each of the five pins")
            expect.equal(kept, [50, 90, 130, 170], "first rows of the links that stay pinned, oldest first")
            expect.equal(sixth?.link?.lines?.lowerBound ?? 0, 210, "first row of the link in the preview that follows the pointer")
            expect.equal(onScreen.count, 5, "previews on screen")
            expect.equal(previews.panels.count, 5, "preview windows made so far")
        }
    }

    private func isPinnedByADrag() {
        // Value: protects=a preview the reader moved is theirs: it stays where they put it and no longer
        //   follows the pointer (C4);
        //   fails_when=it jumps back, or closes when the pointer rests elsewhere;
        //   no_claim=the move is made by setting the window's origin, which reaches the same delegate call as
        //   a drag; that the header takes a drag of the pointer is in the recording of D2
        report.test("W15", "a preview that was moved stays where it was put, pinned") { expect in
            // Arrange
            startOver()
            let panel = hover(Fixture.board)
            let openedAt = panel?.panel.frame ?? .zero
            let put = NSPoint(x: openedAt.minX - 40, y: openedAt.minY - 30)
            // Act: the window moves, as a drag by its header moves it; then the pointer rests 10 s elsewhere
            panel?.panel.setFrameOrigin(put)
            let pinned = reach { panel?.isPinned == true }
            leave()
            advance(10)
            // Assert
            expect.equal(panel != nil, true, "a preview showed")
            expect.equal(pinned, true, "it is pinned after the move")
            expect.equal([previews.pinned.count, previews.unpinned == nil ? 0 : 1], [1, 0], "pinned previews, and previews that follow the pointer")
            expect.equal(panel?.panel.frame.origin ?? .zero, put, "its place after 10 s with the pointer at rest elsewhere")
            expect.equal(panel?.panel.isVisible ?? false, true, "it is on screen then")
        }
    }

    private func opensNoSecondCopy() {
        // Value: protects=a link whose lines are already on screen in a pinned preview opens no second
        //   preview of the same lines (C5);
        //   fails_when=a second window with the same file and lines opens;
        //   no_claim=another link to other lines of the same file is another preview (W14 has six of one file)
        report.test("W16", "a link whose lines a pinned preview already shows opens no second copy") { expect in
            // Arrange: the preview of Board.tsx#L289-L307, pinned; the pointer left its link
            startOver()
            let panel = hover(Fixture.board)
            if let panel { press("コードをピン留め", in: panel) }
            leave()
            // Act: the pointer comes to the same link and rests 10 s
            let rested = rest(on: Fixture.board)
            advance(10)
            // Assert
            expect.equal([panel?.isPinned ?? false, rested], [true, true], "the preview is pinned and the page reported the link again")
            expect.equal(previews.unpinned == nil, true, "no preview follows the pointer")
            expect.equal(onScreen.count, 1, "previews on screen")
        }
    }

    private func followsAgainWhenUnpinned() {
        // Written by the coverage audit of /gstack-ship (the second half).
        // Value: protects=the pin is a switch: pressed again, the preview follows the pointer again and goes
        //   as any such preview does (C6); and the preview that was following the pointer closes when it is
        //   pressed, so that one preview follows the pointer at most;
        //   fails_when=it stays pinned, closes at once, or never goes; or pressing the pin of a pinned preview
        //   leaves the earlier follower on screen, a second preview that follows nothing (closeUnpinned in
        //   pinPressed dropped);
        //   why_new=the first half unpins with no preview following the pointer, where there is nothing for
        //   closeUnpinned to close; W9, W10 and W13 pin and follow but never unpin;
        //   seam=none;
        //   no_claim=as W12 for the press (performClick, not the pointer's click: D2); the pointer and the
        //   clock are the check's held ones, not the real ones
        report.test("W17", "pressing the pin of a pinned preview makes it follow the pointer again and closes the preview that followed it: it goes 0.4 s after the pointer came to rest elsewhere") { expect in
            // Arrange: a pinned preview, the pointer still on its link
            startOver()
            let panel = hover(Fixture.board)
            if let panel { press("コードをピン留め", in: panel) }
            let wasPinned = panel?.isPinned == true
            // Act: its pin is pressed again
            let pressed = panel.map { press("ピン留めを外す", in: $0) } ?? false
            let follows = panel?.isPinned == false && previews.unpinned === panel && previews.pinned.isEmpty
            // Act: the pointer goes to the empty desktop and rests
            leave()
            advance(0.39)
            let justBefore = previews.unpinned === panel
            advance(0.01)
            let gone = reach { self.previews.unpinned == nil }
            // Arrange: a pinned preview again, and the pointer at rest on a second link, whose preview follows it
            startOver()
            let kept = hover(Fixture.board)
            if let kept { press("コードをピン留め", in: kept) }
            let follower = hover(Fixture.card)
            // Act: the pin of the pinned preview is pressed while the second one follows the pointer
            let unpinnedWhileFollowed = kept.map { press("ピン留めを外す", in: $0) } ?? false
            let followerClosed = follower?.content == nil && follower?.panel.isVisible == false
            let keptFollows = kept?.isPinned == false && previews.unpinned === kept && previews.pinned.isEmpty
            let shownAfterwards = onScreen.count
            startOver()
            // Assert
            expect.equal([wasPinned, pressed], [true, true], "the preview was pinned, and its pin button then says it unpins")
            expect.equal(follows, true, "it follows the pointer again, and nothing is pinned")
            expect.equal(justBefore, true, "it is there 0.39 s after the pointer came to rest on the empty desktop")
            expect.equal(gone, true, "it is gone 0.40 s after the pointer came to rest there")
            expect.equal([kept != nil, follower != nil, kept !== follower, unpinnedWhileFollowed], [true, true, true, true],
                         "two previews showed (the first pinned, the second following the pointer) and the pin of the first was pressed")
            expect.equal(followerClosed, true, "the preview that followed the pointer is closed once the pinned one is unpinned")
            expect.equal(keptFollows, true, "the preview that was pinned follows the pointer now, and nothing is pinned")
            expect.equal(shownAfterwards, 1, "previews on screen once the pinned one is unpinned")
        }
    }

    private func hasEvenHeaderButtons() {
        // Value: protects=the pin and the close button of a preview's header are filled squares of one
        //   size that stay inside the 32 pt header, whichever symbol they show (AppKit grows a borderless
        //   button by its symbol's alignment insets: left to it, the pin's square was 5 pt higher than
        //   the cross's and crossed the rule under the header);
        //   fails_when=the two differ in size, either is not a 26 pt square, or either stands elsewhere
        //   than 3 pt under the header's top edge with the close button 4 pt and the pin 32 pt from the
        //   panel's right edge, before or after the pin is pressed;
        //   no_claim=how the squares look on screen (--captures saves a picture)
        report.test("W18", "the pin and the close button are 26 pt squares inside the header, pinned or not") { expect in
            // Arrange
            startOver()
            let panel = hover(Fixture.board)
            // Act: where the two buttons are, then again once pinned (the pin shows another symbol)
            let following = panel.map { headerButtons(of: $0) } ?? []
            if let panel { press("コードをピン留め", in: panel) }
            letTicksRun()
            let pinned = panel.map { headerButtons(of: $0) } ?? []
            picture(panel, "w18-header")
            startOver()
            // Assert
            expect.equal(following, [[32, 3, 26, 26], [4, 3, 26, 26]], "pin, then close: from the right edge, from the top edge, width, height")
            expect.equal(pinned, [[32, 3, 26, 26], [4, 3, 26, 26]], "the same once pinned")
        }
    }

    // MARK: the edges of a file, the text size, cleared pages

    private func opensOnTheEdgesOfAFile() {
        // Written by the coverage audit of /gstack-ship.
        // Value: protects=a link whose lines start past the end of its file opens the file's last 7 rows under a
        //   note that says the lines are not there, with no row marked; a link that names no lines opens the
        //   first 20 rows, with no row marked and no note;
        //   fails_when=the HUD hands the rules another file length or other lines than the link names, drops the
        //   note, marks rows that are not there, or sizes the panel for other rows than the page opens on, so that
        //   a preview shows another part of the file or cuts a row;
        //   why_new=U47 to U49 hold the rules as plain functions and dwCode.spec the page's drawing of rows and
        //   note; no case hovers either link in the running HUD, where CodePreviews.content(for:) joins them;
        //   seam=none;
        //   no_claim=how the note row looks (dwCode.spec holds it); the rest on each link is the check's held
        //   pointer and clock, not the real ones; on a screen under 717 pt of visible height the 20-row preview
        //   is cut to 0.62 of it, and the rows in view then fall short of 20
        report.test("W19", "a link past the end of its file opens the file's last rows under a note and marks none; a link without lines opens the first 20 rows") { expect in
            // Arrange: the preview of the link to rows 600 to 620 of Board.tsx, which has 581
            startOver()
            let past = hover(Fixture.pastTheEnd)
            // Act
            let pastHeader = [past?.pathText ?? "", past?.linesText ?? ""]
            let pastRows = past.map { text($0, "document.querySelectorAll('.row').length") } ?? ""
            let pastMarked = past.map { text($0, "[...document.querySelectorAll('.row.linked')].map(row => row.dataset.line).join(',') || 'none'") } ?? ""
            let pastNote = past.map { text($0, "document.getElementById('note') ? document.getElementById('note').textContent : 'none'") } ?? ""
            let pastInView = rowsInView(past)
            picture(past, "w19-past-the-end")
            // Arrange: the preview of the link to Board.tsx that names no lines
            startOver()
            let bare = hover(Fixture.withoutLines)
            // Act
            let bareHeader = [bare?.pathText ?? "", bare?.linesText ?? ""]
            let bareRows = bare.map { text($0, "document.querySelectorAll('.row').length") } ?? ""
            let bareMarked = bare.map { text($0, "[...document.querySelectorAll('.row.linked')].map(row => row.dataset.line).join(',') || 'none'") } ?? ""
            let bareNote = bare.map { text($0, "document.getElementById('note') ? document.getElementById('note').textContent : 'none'") } ?? ""
            let bareInView = rowsInView(bare)
            picture(bare, "w19-no-lines")
            startOver()
            // Assert
            expect.equal([past != nil, bare != nil], [true, true], "a preview showed for each of the two links")
            expect.equal(pastHeader, ["src/board/Board.tsx", "L600–620"], "path and lines in the header of the link past the end")
            expect.equal([pastRows, pastMarked, pastNote], ["581", "none", "この行はファイルにありません（全 581 行）"],
                         "rows of the file, rows marked and the note row, for the link past the end")
            expect.equal(pastInView, "575-581", "rows in view under the note for the link past the end (the file's last 7)")
            expect.equal(bareHeader, ["src/board/Board.tsx", ""], "path and lines in the header of the link without lines")
            expect.equal([bareRows, bareMarked, bareNote], ["581", "none", "none"], "rows of the file, rows marked and the note row, for the link without lines")
            expect.equal(bareInView, "1-20", "rows in view for the link without lines")
        }
    }

    private func resizesWithTheTextSize() {
        // Written by the coverage audit of /gstack-ship.
        // Value: protects=a reader who changes the text size while a code preview is open finds it where they left
        //   it: its top-left corner on the same place, tall enough for the same rows at the new size, and the same
        //   rows in view, at 150 % and back at 100 %;
        //   fails_when=an open preview keeps the height of the old text size under the page's new zoom (rows cut off
        //   or empty space under them), jumps to another place, or its page keeps the old zoom (CodePreviews.applyZoom
        //   leaves the panels that show something alone, or resizes them from another corner);
        //   why_new=W1 changes the zoom with no preview open, where only the page of a spare panel takes it, and U64
        //   holds codePreviewResized alone, not that applyZoom hands it the panels that show something;
        //   seam=none;
        //   no_claim=the explainer header's + and − buttons and the settings card's slider (the check sets the
        //   setting they set); the check's held pointer and clock, which leave the pinned preview where it is; a
        //   screen with no room under the preview to grow into (it then moves up, and the corner comparison fails)
        report.test("W20", "a text size change resizes the open preview in place: the same top-left corner and the same rows in view, at 150 % and back at 100 %") { expect in
            // Arrange: the preview of Card.tsx#L12 (rows 9 to 15), pinned so that nothing but the text size moves it
            startOver()
            let panel = hover(Fixture.card)
            if let panel { press("コードをピン留め", in: panel) }
            let wasPinned = panel?.isPinned == true
            let atFirst = panel?.panel.frame ?? .zero
            let rowsAtFirst = rowsInView(panel)
            // Act: the text size goes to 150 %; the preview and its page take it
            settings.set("explain.zoom", 1.5)
            reach { panel?.panel.frame.height == 260 }
            reach { self.rowsInView(panel) == "9-15" }
            let enlarged = panel?.panel.frame ?? .zero
            let rowsEnlarged = rowsInView(panel)
            let pageEnlarged = panel.map { text($0, "String(innerHeight)") } ?? ""
            // Act: and back to 100 %
            settings.set("explain.zoom", 1)
            reach { panel?.panel.frame.height == 184 }
            reach { self.rowsInView(panel) == "9-15" }
            let restored = panel?.panel.frame ?? .zero
            let rowsRestored = rowsInView(panel)
            let pageRestored = panel.map { text($0, "String(innerHeight)") } ?? ""
            startOver()
            // Assert
            expect.equal([panel != nil, wasPinned], [true, true], "the preview of Card.tsx#L12 showed and was pinned")
            expect.equal(atFirst.height, 184, "height of the preview at 100 % (the header's 32 and seven rows of 20 with 12 around them)")
            expect.equal(rowsAtFirst, "9-15", "rows in view at 100 %")
            expect.equal(enlarged.height, 260, "height of the preview at 150 % (the header's 32 and seven rows of 30 with 18 around them)")
            expect.isTrue(abs(enlarged.minX - atFirst.minX) <= 1 && abs(enlarged.maxY - atFirst.maxY) <= 1 && abs(enlarged.width - atFirst.width) <= 1,
                          found: "at 150 % the preview's left edge is at \(enlarged.minX), its top edge at \(enlarged.maxY) and it is \(enlarged.width) wide",
                          expected: "\(atFirst.minX), \(atFirst.maxY) and \(atFirst.width) as at 100 %, within 1 pt")
            expect.equal(pageEnlarged, "152", "height of the preview's page in CSS px at 150 % (its 228 pt at a zoom of 1.5)")
            expect.equal(rowsEnlarged, "9-15", "rows in view at 150 %")
            expect.equal(restored.height, 184, "height of the preview back at 100 %")
            expect.isTrue(abs(restored.minX - atFirst.minX) <= 1 && abs(restored.maxY - atFirst.maxY) <= 1 && abs(restored.width - atFirst.width) <= 1,
                          found: "back at 100 % the preview's left edge is at \(restored.minX), its top edge at \(restored.maxY) and it is \(restored.width) wide",
                          expected: "\(atFirst.minX), \(atFirst.maxY) and \(atFirst.width) as at first, within 1 pt")
            expect.equal(pageRestored, "152", "height of the preview's page in CSS px back at 100 %")
            expect.equal(rowsRestored, "9-15", "rows in view back at 100 %")
        }
    }

    private func refusesABoxNoPageCanHold() {
        // Written for a finding of the review of /gstack-ship.
        // Value: protects=the HUD while a page's script posts a link of its own making: a link reaches the previews
        //   only with a box a page can hold, so no preview is placed by numbers that stop being numbers on their
        //   way to the screen, and the next rest on a real link shows its preview as before;
        //   fails_when=Explainer.screenRect takes four finite numbers as a box again: the previews hold the link,
        //   and 0.3 s later the place worked out for its preview is not a number, a window frame on which AppKit
        //   raises an exception;
        //   why_new=every other case tells the page where the pointer is and lets the page's own script answer;
        //   none sends the HUD a message of its own;
        //   seam=Explainer.onCodeLink, wrapped for this case to hear what the explainer hands the previews;
        //   no_claim=the rule itself (hud-unit U69 and U70); a script that posts a believable box for a link the
        //   pointer is not on (the preview of that link then shows beside the explainer, as for a rest on it)
        report.test("W22", "a link posted with a box that no page can hold reaches no preview, and the next rest on a link shows its preview as before") { expect in
            // Arrange: no preview; what the explainer hands the previews is heard on the way
            startOver()
            let wired = explainer.onCodeLink
            var handed: [String] = []
            explainer.onCodeLink = { href, box in
                handed.append("\(href ?? "no link") \(box)")
                wired?(href, box)
            }
            // Act: the page posts Board.tsx#L289-L307 with a top and a height at the end of the number range
            explainer.evaluate("""
            (() => {
              const link = [...document.querySelectorAll('a[href]')].find(a => a.getAttribute('href').endsWith('\(Fixture.board.href)'));
              window.webkit.messageHandlers.dw.postMessage({ type: 'codeLink', href: link.href, rect: [0, 9e307, 0, 9e307] });
            })()
            """)
            let arrived = reach(within: 5) { !handed.isEmpty }
            explainer.onCodeLink = wired
            let held = previews.link != nil
            // A link that was taken is not waited on, and is taken away again: the place worked out from its box is no window frame
            if held { previews.linkChanged(href: nil, rect: .zero) } else { advance(0.4) }
            let shown = onScreen.count
            // Act: the pointer comes to rest on that link itself
            let after = held ? nil : hover(Fixture.board)
            startOver()
            // Assert
            expect.equal(arrived, true, "the page's message reached the explainer")
            expect.equal(handed, ["no link (0.0, 0.0, 0.0, 0.0)"], "what the explainer handed the previews for it")
            expect.equal(held, false, "the previews hold a link")
            expect.equal(shown, 0, "previews on screen 0.4 s later")
            expect.equal(after != nil, true, "a preview shows for a rest on Board.tsx#L289-L307 afterwards")
        }
    }

    private func closesWithTheClearedPages() {
        // Written by the coverage audit of /gstack-ship.
        // Value: protects=a reader whose explainer pages were cleared (dw explain --clear, dw start) is left with no
        //   code preview of them: the one that follows the pointer and the pinned ones close with the pages, and
        //   pages written afterwards show previews again;
        //   fails_when=a pinned preview of a page that is gone stays on screen over an empty explainer (the page 0
        //   branch of CodePreviews.explainerChanged stops closing every preview), or no preview shows once the
        //   pages are back;
        //   why_new=W8 and W12 change the page or close the explainer, after which a pinned preview stays; no case
        //   empties the index, the one change after which nothing of the pages may stay;
        //   seam=none;
        //   no_claim=dw's own clearing, which also keeps the panel's pages aside and removes the folder of the
        //   code read for their links (scripts/dw-check holds that removal): the check writes only the empty index
        //   dw leaves, and writes the pages' index back as it was; the pointer and the clock are the check's held
        //   ones, and the explainer sees the new index on its own timer
        report.test("W21", "clearing the pages closes every code preview with them, pinned ones too; pages written again show previews again") { expect in
            // Arrange: two previews pinned, and a third that follows the pointer
            startOver()
            let first = hover(Fixture.board)
            if let first { press("コードをピン留め", in: first) }
            let second = hover(Fixture.card)
            if let second { press("コードをピン留め", in: second) }
            let third = hover(Fixture.pins[0])
            let shownBefore = onScreen.count
            // Act: the index is written as dw explain --clear leaves it: no current page and no pages
            let pages = FileManager.default.contents(atPath: explainIndexPath)
            let written = writeIndex(Data("{\"current\":0,\"pages\":[]}\n".utf8))
            let cleared = reach(within: 5) { self.explainer.shown == 0 }
            let shownAfter = onScreen.count
            let pinnedAfter = previews.pinned.count
            let followingAfter = previews.unpinned != nil
            // Act: the pages are written again, and the pointer comes to a link of the first one
            let restored = pages.map { writeIndex($0) } ?? false
            let back = reach(within: 5) { self.explainer.shown == 1 && self.explainer.panel.isVisible }
            leave()
            let again = hover(Fixture.board)
            startOver()
            // Assert
            expect.equal([first != nil, second != nil, third != nil], [true, true, true], "three previews showed (two pinned, one following the pointer)")
            expect.equal(shownBefore, 3, "previews on screen before the pages were cleared")
            expect.equal([written, cleared], [true, true], "the empty index was written and the explainer emptied")
            expect.equal(pinnedAfter, 0, "pinned previews once the pages were cleared")
            expect.equal(followingAfter, false, "a preview that follows the pointer once the pages were cleared")
            expect.equal(shownAfter, 0, "previews on screen once the pages were cleared")
            expect.equal([restored, back], [true, true], "the pages were written again and the explainer shows page 1")
            expect.equal(again != nil, true, "a preview shows for a rest on a link of the page that is back")
        }
    }
}
