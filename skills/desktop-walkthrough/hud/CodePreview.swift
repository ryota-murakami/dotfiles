// Code preview of the HUD: the code a link on an explainer page points at, in a panel of its own
// beside the explainer. It shows while the pointer rests on the link and stays once it is pinned.
// Which link, when, which rows, how large and where are plain functions in CodePreviewRules.swift;
// the panels here hold none of those rules.
import AppKit
import WebKit

/// The preview's page (from `explainer/code.html`), beside the explainer's `vendor/` libraries.
let codePagePath = "\(explainDir)/code.html"
/// What `dw explain` kept of the files its pages link to:
/// `{"v": 1, "files": {"<owner>/<repo>@<ref>:<path>": {"status": "ok", "file": "0007.txt", …}}}`.
let codeIndexPath = "\(explainDir)/code/index.json"
/// The kept files themselves, `NNNN.txt`.
let codeFilesDir = "\(explainDir)/code/files"
/// The largest file `dw explain` keeps, in bytes. A larger file under one of its names is not its work.
private let codeFileLimit = 1_048_576

/// What one preview shows: a file opened at its linked lines, or two rows that say why there is no code.
///
/// Why it exists: the panel's size and place follow from the rows it shows, and both are decided
/// before the page has drawn anything. Made by {@link CodePreviews.content} from the code index,
/// handed to {@link CodePreviewPanel.present}.
struct CodePreviewContent {
    let link: CodeLink
    /// Where the link was on screen when the preview was asked for: the preview sits level with it.
    let anchor: CGRect
    /// The file's text; empty for a notice.
    let text: String
    /// The rows in view when the preview opens.
    let open: ClosedRange<Int>
    /// The rows marked as linked; nil when none is.
    let marked: ClosedRange<Int>?
    /// The two rows shown in place of the code, when there is no code to show.
    let notice: [String]?
    /// One row over the code that stays in place: the linked lines are past the end of the file.
    let note: String?
    /// True for a notice whose code may still arrive in the index.
    let mayArrive: Bool

    /// Rows the panel is tall enough for.
    var rows: Int { (notice == nil ? open.count : 2) + (note == nil ? 0 : 1) }
    /// The fewest rows the panel is tall enough for.
    var minRows: Int { notice == nil ? CodePreviewLayout.minRows : 2 }
    /// Rows of the page above the first linked row when the preview opens: that row sits level with the link.
    var rowsAboveLinked: Int { (note == nil ? 0 : 1) + (marked.map { $0.lowerBound - open.lowerBound } ?? 0) }
}

/// A text in a preview's header that acts when it is clicked and moves the window when it is dragged.
///
/// Why it exists: the header is the preview's drag handle from edge to edge, and the path and the
/// lines in it are controls too. A view takes a mouse-down either as a drag ({@link DragHandle}) or
/// as a press, so this one waits: a pointer that moves 3 pt with the button down drags the window,
/// one that is released in place presses. Used by {@link CodePreviewPanel} for the path (opens the
/// link) and for the lines (returns to them).
final class CodeHeaderControl: HoverCursorView {
    /// Points the pointer moves with the button down before a press becomes a drag of the window.
    private static let dragDistance: CGFloat = 3

    /// Called for a press: a click, or VoiceOver's press.
    var onPress: (() -> Void)?
    /// What the control reads.
    var text = "" { didSet { if oldValue != text { render() } } }
    var colour: NSColor { didSet { render() } }
    /// What VoiceOver says the press does, after the text.
    var help = ""
    private let label = NSTextField(labelWithString: "")
    private let font: NSFont
    private let breakMode: NSLineBreakMode
    /// The mouse-down a press or a drag may come of; nil once it became a drag or the button was released.
    private var pressed: NSEvent?
    /// The text is underlined while the pointer is on it: it is a control, not a title.
    private var isHovered = false { didSet { if oldValue != isHovered { render() } } }

    /// - Parameters:
    ///   - breakMode: How a text too long for its room is cut.
    ///   - yields: True when the control gives way to its neighbours and is cut; false when it keeps its width.
    init(font: NSFont, colour: NSColor, breakMode: NSLineBreakMode, yields: Bool) {
        self.font = font
        self.colour = colour
        self.breakMode = breakMode
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        label.translatesAutoresizingMaskIntoConstraints = false
        label.lineBreakMode = breakMode
        // As wide as its text and no wider: the header beside it is the drag handle
        label.setContentHuggingPriority(.required, for: .horizontal)
        label.setContentCompressionResistancePriority(yields ? .defaultLow : .required, for: .horizontal)
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor),
            label.trailingAnchor.constraint(equalTo: trailingAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        render()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var hoverCursor: NSCursor { .pointingHand }
    /// One click must act even though the panel is never the key window.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    /// The whole control takes the mouse, its label included.
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        isHovered = true
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isHovered = false
    }

    override func mouseDown(with event: NSEvent) { pressed = event }

    override func mouseDragged(with event: NSEvent) {
        guard let down = pressed else { return }
        let moved = hypot(event.locationInWindow.x - down.locationInWindow.x, event.locationInWindow.y - down.locationInWindow.y)
        guard moved >= Self.dragDistance else { return }
        // A drag: the window follows the pointer from here, and the release presses nothing
        pressed = nil
        window?.performDrag(with: down)
    }

    override func mouseUp(with event: NSEvent) {
        super.mouseUp(with: event)
        guard pressed != nil else { return }
        pressed = nil
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onPress?() }
    }

    override func isAccessibilityElement() -> Bool { !text.isEmpty }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { help.isEmpty ? text : "\(text)、\(help)" }
    override func accessibilityPerformPress() -> Bool {
        onPress?()
        return true
    }

    private func render() {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = breakMode
        var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: colour, .paragraphStyle: paragraph]
        if isHovered { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        label.attributedStringValue = NSAttributedString(string: text, attributes: attributes)
    }
}

/// One code preview: a file's code in a small panel, opened at the lines its link names.
///
/// Why it exists: a page of the explainer names code by a link to its lines, and reading those lines
/// meant leaving the page for the browser. The panel shows them beside the page while the pointer
/// rests on the link. It is built like the note ({@link NotePopup}): a panel that never takes the
/// keyboard, a header to drag it by, a page in a web view. Created, placed and closed by
/// {@link CodePreviews}; it decides nothing about when or where it shows.
final class CodePreviewPanel: NSObject, WKNavigationDelegate, WKScriptMessageHandler, NSWindowDelegate {
    private static let pinLabel = "コードをピン留め"
    private static let unpinLabel = "ピン留めを外す"
    /// Background of the code (`#0d1117`) and of the header (`#161b22`): the page paints the same two.
    private static let pageColour = NSColor(srgbRed: 13 / 255, green: 17 / 255, blue: 23 / 255, alpha: 1)
    private static let headerColour = NSColor(srgbRed: 22 / 255, green: 27 / 255, blue: 34 / 255, alpha: 1)
    private static let pathColour = NSColor(srgbRed: 230 / 255, green: 237 / 255, blue: 243 / 255, alpha: 1)
    /// Side of the pin and close buttons' squares, in the 32 pt header.
    private static let buttonSide: CGFloat = 26
    /// Seconds a page is given to paint before its rows are shown anyway (its window is covered, the display sleeps).
    private static let paintWait = 0.25

    private enum PageState { case none, loading, ready }

    let panel = ReadingPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private let root = NSView()
    private let strip = NSView()
    private let rule = NSView()
    /// The header is a drag handle wherever it is not a control: left of the path, and right of the lines.
    private let leadGrip = DragHandle()
    private let grip = DragHandle()
    private let icon = NSImageView()
    private let pathControl = CodeHeaderControl(font: .monospacedSystemFont(ofSize: 12, weight: .regular), colour: CodePreviewPanel.pathColour,
                                                breakMode: .byTruncatingMiddle, yields: true)
    private let linesControl = CodeHeaderControl(font: .monospacedSystemFont(ofSize: 12, weight: .semibold), colour: explainAccent,
                                                 breakMode: .byClipping, yields: false)
    private lazy var pinButton = IconButton(symbol: "pin", label: Self.pinLabel, pointSize: 12, target: self, action: #selector(pinTapped))
    private lazy var closeButton = IconButton(symbol: "xmark", label: "コードを閉じる", pointSize: 12, target: self, action: #selector(closeTapped))
    private let webView: ReadingWebView
    /// The code's selection, for Command-C (see {@link PageSelection}).
    private(set) lazy var selection = PageSelection(panel: panel, webView: webView)

    /// What the panel shows; nil while it is spare.
    private(set) var content: CodePreviewContent?
    /// True once its page has drawn {@link CodePreviewPanel.content}: until then the panel shows its header over an empty page.
    private(set) var isDrawn = false
    private(set) var isPinned = false
    private var page = PageState.none
    /// Number of the content sent to the page last: the page answers with it, and an answer for an older one is dropped.
    private var requestID = 0
    /// The call that draws the content. Kept: a page that loads again (a reload, a new web process) draws it again.
    private var request: String?
    /// Origin the HUD last gave the panel: a different origin later means the reader dragged it.
    private var placedOrigin: NSPoint?

    /// The pin was pressed.
    var onPin: ((CodePreviewPanel) -> Void)?
    /// ✕ was pressed, or the page could not be loaded.
    var onClose: ((CodePreviewPanel) -> Void)?
    /// The reader dragged the panel.
    var onDragged: ((CodePreviewPanel) -> Void)?
    /// The path was pressed: the link to open.
    var onOpen: ((CodeLink) -> Void)?

    var link: CodeLink? { content?.link }
    /// The header's texts, as the reader sees them.
    var pathText: String { pathControl.text }
    var linesText: String { linesControl.text }

    override init() {
        let config = WKWebViewConfiguration()
        // The page is a local file that is handed its text: nothing is kept between launches
        config.websiteDataStore = .nonPersistent()
        webView = ReadingWebView(frame: .zero, configuration: config)
        super.init()
        build()
    }

    private func build() {
        panel.delegate = self
        // Like the note: above the app it lies beside, on that app's desktop only
        panel.level = .floating
        panel.collectionBehavior = stageCollectionBehavior
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false

        root.wantsLayer = true
        root.layer?.cornerRadius = surfaceCornerRadius
        root.layer?.masksToBounds = true
        // The colour the page paints: while the page draws, the panel already looks as it will
        root.layer?.backgroundColor = Self.pageColour.cgColor
        strip.wantsLayer = true
        strip.layer?.backgroundColor = Self.headerColour.cgColor
        rule.wantsLayer = true
        rule.layer?.backgroundColor = NSColor(srgbRed: 240 / 255, green: 246 / 255, blue: 252 / 255, alpha: 0.1).cgColor

        webView.navigationDelegate = self
        webView.configuration.userContentController.add(self, name: "dw")
        // Before the page loads: its script goes into the page loaded after this
        _ = selection
        // The page paints its own dark background; without this the view flashes white while loading
        if webView.responds(to: Selector(("_setDrawsBackground:"))) { webView.setValue(false, forKey: "drawsBackground") }
        webView.pageZoom = CGFloat(settings.value("explain.zoom"))

        icon.image = NSImage(systemSymbolName: "chevron.left.forwardslash.chevron.right", accessibilityDescription: nil)
        icon.symbolConfiguration = .init(pointSize: 11, weight: .semibold)
        leadGrip.toolTip = "ドラッグでコードを移動"
        grip.toolTip = "ドラッグでコードを移動"
        pathControl.help = "GitHub で開く"
        pathControl.onPress = { [weak self] in
            guard let self, let link = self.content?.link else { return }
            self.onOpen?(link)
        }
        linesControl.help = "リンクの行に戻る"
        linesControl.toolTip = "リンクの行に戻る"
        linesControl.onPress = { [weak self] in self?.evaluate("window.dwToLines && dwToLines()") }
        pinButton.activeSymbol = "pin.fill"
        // Both squares are the size their constraints say, whatever their symbol
        pinButton.hasExactFrame = true
        closeButton.hasExactFrame = true

        for view in [strip, leadGrip, grip, pathControl, linesControl, webView, pinButton, closeButton] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        rule.translatesAutoresizingMaskIntoConstraints = false
        strip.addSubview(rule)
        // The symbol sits inside the grip, so a drag that starts on it moves the panel too
        icon.translatesAutoresizingMaskIntoConstraints = false
        leadGrip.addSubview(icon)
        let header = CodePreviewLayout.header
        NSLayoutConstraint.activate([
            strip.topAnchor.constraint(equalTo: root.topAnchor),
            strip.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            strip.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            strip.heightAnchor.constraint(equalToConstant: header),
            rule.leadingAnchor.constraint(equalTo: strip.leadingAnchor),
            rule.trailingAnchor.constraint(equalTo: strip.trailingAnchor),
            rule.bottomAnchor.constraint(equalTo: strip.bottomAnchor),
            rule.heightAnchor.constraint(equalToConstant: 1),

            leadGrip.topAnchor.constraint(equalTo: root.topAnchor),
            leadGrip.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            leadGrip.heightAnchor.constraint(equalToConstant: header),
            icon.centerYAnchor.constraint(equalTo: leadGrip.centerYAnchor),
            icon.leadingAnchor.constraint(equalTo: leadGrip.leadingAnchor, constant: 12),
            icon.trailingAnchor.constraint(equalTo: leadGrip.trailingAnchor, constant: -7),

            pathControl.topAnchor.constraint(equalTo: root.topAnchor),
            pathControl.heightAnchor.constraint(equalToConstant: header),
            pathControl.leadingAnchor.constraint(equalTo: leadGrip.trailingAnchor),
            linesControl.topAnchor.constraint(equalTo: root.topAnchor),
            linesControl.heightAnchor.constraint(equalToConstant: header),
            linesControl.leadingAnchor.constraint(equalTo: pathControl.trailingAnchor, constant: 8),

            grip.topAnchor.constraint(equalTo: root.topAnchor),
            grip.heightAnchor.constraint(equalToConstant: header),
            grip.leadingAnchor.constraint(equalTo: linesControl.trailingAnchor),
            grip.trailingAnchor.constraint(equalTo: pinButton.leadingAnchor, constant: -2),
            // Never so narrow that a long path leaves nothing to drag the panel by
            grip.widthAnchor.constraint(greaterThanOrEqualToConstant: 12),

            // 26 pt squares, 3 pt inside the header's top and bottom and 4 pt inside the panel's
            // edge: clear of the outline, of its rounded corner and of the rule under the header
            pinButton.centerYAnchor.constraint(equalTo: strip.centerYAnchor),
            pinButton.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -2),
            pinButton.widthAnchor.constraint(equalToConstant: Self.buttonSide),
            pinButton.heightAnchor.constraint(equalToConstant: Self.buttonSide),
            closeButton.centerYAnchor.constraint(equalTo: strip.centerYAnchor),
            closeButton.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -4),
            closeButton.widthAnchor.constraint(equalToConstant: Self.buttonSide),
            closeButton.heightAnchor.constraint(equalToConstant: Self.buttonSide),

            // Edge to edge under the header: the rules count the page's height from there to the panel's bottom
            webView.topAnchor.constraint(equalTo: strip.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        panel.contentView = root
        applyLook()
    }

    /// Outline and accents of the panel: the explainer's green, since the preview belongs to its
    /// pages; stronger with "Increase contrast". Called when the panel is made and when a display
    /// setting changes.
    func applyLook() {
        root.layer?.borderColor = explainAccent.hudCG
        root.layer?.borderWidth = surfaceBorderWidth
        icon.contentTintColor = explainAccent
        linesControl.colour = explainAccent
        pinButton.activeTint = explainAccent
    }

    // MARK: showing

    /// Show `content` at `frame`: the header at once, the code as soon as the page has drawn it.
    ///
    /// The panel is on screen before its page has drawn: a page that is out of sight is not painted
    /// by WebKit and has no size to scroll in, so a panel that waited for its page would show the
    /// rows of the file it showed before for a moment. Until the page has painted, the code's place
    /// is the empty dark background the page paints itself.
    ///
    /// @param content - What to show.
    /// @param frame - Where, on screen.
    /// @param forward - True to come in front on the desktop the reader is looking at (a preview
    ///   that follows a link); false to stay where it is among the windows (a notice whose code arrived).
    func present(_ content: CodePreviewContent, at frame: NSRect, forward: Bool) {
        self.content = content
        selection.reset()
        pathControl.text = content.link.path
        pathControl.toolTip = "GitHub で開く：\(content.link.owner)/\(content.link.repo) @ \(content.link.ref.prefix(12))"
        linesControl.text = codeLinesLabel(content.link.lines)
        linesControl.isHidden = content.link.lines == nil
        isDrawn = false
        webView.alphaValue = 0
        place(frame)

        requestID += 1
        let lines: Any = content.marked.map { [$0.lowerBound, $0.upperBound] } ?? NSNull()
        let object: [String: Any] = [
            "id": requestID, "path": content.link.path, "text": content.text, "lines": lines,
            "open": [content.open.lowerBound, content.open.upperBound],
            "notice": content.notice ?? NSNull(), "note": content.note ?? NSNull(),
        ]
        request = (try? JSONSerialization.data(withJSONObject: object)).flatMap { String(data: $0, encoding: .utf8) }
            .map { "window.dwCode && dwCode(\($0))" }

        // Concealed before it is ordered in: a preview that opens while the HUD is hidden never shows
        panel.setConcealed(exists(mirrorSuspendPath))
        if forward || !panel.isVisible { panel.orderFrontOnActiveSpace() }
        send()
    }

    /// Move or resize the panel without that counting as a drag by the reader.
    func place(_ frame: NSRect) {
        placedOrigin = frame.origin
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
    }

    /// Hand the content to the page, loading the page first when it is not there.
    private func send() {
        guard let request else { return }
        switch page {
        case .ready:
            webView.evaluateJavaScript(request)
        case .loading:
            // Sent when the page has loaded
            break
        case .none:
            page = .loading
            // Read access to the whole folder: the page loads highlight.js from `vendor/`
            webView.loadFileURL(URL(fileURLWithPath: codePagePath), allowingReadAccessTo: URL(fileURLWithPath: explainDir, isDirectory: true))
        }
    }

    /// The page has the content in its document: show the code once the page has painted it.
    private func reveal(_ id: Int) {
        let lift = { [weak self] in
            guard let self, id == self.requestID, self.content != nil, !self.isDrawn else { return }
            self.isDrawn = true
            self.webView.alphaValue = 1
        }
        // Two animation frames of the page: the first paints the new rows, by the second they are on screen
        webView.callAsyncJavaScript("await new Promise(done => requestAnimationFrame(() => requestAnimationFrame(done)))",
                                    arguments: [:], in: nil, in: .page) { _ in lift() }
        // A page that paints nothing now (its window is covered, the display sleeps) is not waited for
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.paintWait) { lift() }
    }

    /// Take the panel off the screen and empty it; it is spare from here.
    func dismiss() {
        content = nil
        request = nil
        // An answer of the page that is still on its way belongs to nothing now
        requestID += 1
        isDrawn = false
        setPinned(false)
        selection.reset()
        panel.orderOut(nil)
        // The page lets go of the file: a spare panel holds no megabyte of text
        if page == .ready {
            webView.evaluateJavaScript("window.dwCode && dwCode({ id: 0, path: '', text: '', lines: null, open: [1, 1], notice: ['', ''], note: null })")
        }
    }

    func setPinned(_ pinned: Bool) {
        isPinned = pinned
        pinButton.isActive = pinned
        let label = pinned ? Self.unpinLabel : Self.pinLabel
        pinButton.toolTip = label
        pinButton.setAccessibilityLabel(label)
    }

    /// Out of the way while `dw click-xy` clicks, and while the reader has hidden the HUD. Called on every refresh tick.
    func refresh() {
        guard content != nil else { return }
        panel.setConcealed(exists(mirrorSuspendPath))
    }

    func applyZoom(_ zoom: CGFloat) { webView.pageZoom = zoom }

    /// Run a script in the preview's page.
    ///
    /// @param completion - Called with the script's value (nil when it failed).
    func evaluate(_ script: String, completion: ((Any?) -> Void)? = nil) {
        webView.evaluateJavaScript(script) { value, _ in completion?(value) }
    }

    @objc private func pinTapped() { onPin?(self) }
    @objc private func closeTapped() { onClose?(self) }

    // MARK: window and page

    /// A move the HUD did not make is the reader's drag: the preview stays where they put it.
    func windowDidMove(_ notification: Notification) {
        guard content != nil, let placed = placedOrigin else { return }
        guard abs(panel.frame.minX - placed.x) > 1 || abs(panel.frame.minY - placed.y) > 1 else { return }
        placedOrigin = panel.frame.origin
        onDragged?(self)
    }

    /// The preview's page is a local file and has no link to follow: nothing else is ever loaded.
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else { decisionHandler(.cancel); return }
        decisionHandler(url.scheme == "about" || (url.isFileURL && url.path.hasPrefix(explainDir)) ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        page = .ready
        send()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { pageFailed() }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { pageFailed() }

    /// The page's process ended: the page loads again and draws what the panel shows.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        page = .none
        if content != nil { send() }
    }

    /// Without its page a preview has nothing to show: it closes, and the link opens GitHub as before.
    private func pageFailed() {
        page = .none
        if content != nil { onClose?(self) }
    }

    /// The page reports that it has drawn a file (`{type: "shown", id}`) and what is selected in it.
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        switch type {
        case "selection":
            selection.update(text: body["text"] as? String ?? "")
        case "shown":
            guard content != nil, (body["id"] as? NSNumber)?.intValue == requestID else { return }
            reveal(requestID)
        default:
            break
        }
    }
}

/// The code previews of the HUD: at most one that follows the pointer and four that are pinned.
///
/// Why it exists: one place decides which panel shows which link. The rules are
/// {@link CodePreviewHover} (when) and {@link codePreviewFrame} (where); this class feeds them what
/// the explainer's page says about the pointer and applies their answers to the panels. Created and
/// owned by {@link HUD}, which calls {@link CodePreviews.tick} on its fast timer and
/// {@link CodePreviews.refresh} on every refresh tick.
final class CodePreviews {
    /// Where the pointer is on screen.
    ///
    /// Why it is a property: the preview check (hud-tests/preview) replaces it and {@link CodePreviews.clock},
    /// as the acting check replaces {@link HUD.actingClock}, so a rest of 0.3 s is stepped exactly
    /// instead of timed on a busy machine, and the user's own pointer plays no part.
    var pointer: () -> NSPoint = { NSEvent.mouseLocation }
    /// The clock of the previews, in seconds.
    var clock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    /// Opens a link in the browser. A property so that a check opens nothing.
    var open: (URL) -> Void = { NSWorkspace.shared.open($0) }
    /// False in the preview check, which presses the button itself ({@link CodePreviews.mouseDown}):
    /// a click the user makes in another app while the check runs then closes nothing.
    var hearsClicks = true
    /// A preview's selection changed what Command-C may copy (see {@link HUD.updateCopyHotKey}).
    var onSelectionChange: (() -> Void)?

    private weak var explainer: Explainer?
    /// Every panel made so far, in use or spare: five at most.
    private(set) var panels: [CodePreviewPanel] = []
    /// The preview that follows the pointer.
    private(set) var unpinned: CodePreviewPanel?
    /// The pinned previews, the one pinned first at the front.
    private(set) var pinned: [CodePreviewPanel] = []
    /// The code link the explainer's page last said is under the pointer, with its place on screen.
    private(set) var link: (CodeLink, CGRect)?
    private var hover = CodePreviewHover()
    /// Hears a mouse-down in any app while there is a preview that such a click closes.
    private let clickWatcher = OutsideClickWatcher()
    /// True while every surface is out of sight (`dw click-xy` clicks, or the reader hid the HUD).
    private var isConcealed = false
    /// The explainer's page and whether its panel was wanted, at the last change it reported.
    private var lastPage = 0
    private var wasWanted = false

    /// The selections of the previews, for Command-C.
    var selections: [PageSelection] { panels.map(\.selection) }

    /// Listen to the explainer: which link its page has under the pointer, and when its page or its panel changes.
    func attach(to explainer: Explainer) {
        self.explainer = explainer
        explainer.onCodeLink = { [weak self] href, rect in self?.linkChanged(href: href, rect: rect) }
        explainer.onChange = { [weak self] pageLoaded in self?.explainerChanged(pageLoaded: pageLoaded) }
    }

    /// The explainer's page said which link is under the pointer.
    ///
    /// What the page says is data: the `href` is read by {@link parseCodeLink}, which refuses
    /// everything but a file on github.com, and nothing else of the message is used but the place.
    ///
    /// @param href - The link's `href` as the page wrote it; nil when the pointer is on no link.
    /// @param rect - The link's box on screen.
    func linkChanged(href: String?, rect: CGRect) {
        guard settings.isOn("explain.codePreview"), let href, let parsed = parseCodeLink(href) else {
            link = nil
            return
        }
        link = (parsed, rect)
    }

    /// One step of the fast timer: show the code of the link the pointer rests on, close the preview it left.
    func tick() {
        guard settings.isOn("explain.codePreview") else { return }
        // While the surfaces are out of sight nothing shows and nothing closes; the waits start over afterwards
        guard !isConcealed else {
            _ = hover.step(now: clock(), point: pointer(), link: nil, unpinned: nil, pinned: [])
            return
        }
        let following = unpinned.flatMap { panel in panel.link.map { (panel.panel.frame, $0) } }
        switch hover.step(now: clock(), point: pointer(), link: link, unpinned: following, pinned: pinned.compactMap(\.link)) {
        case .none: break
        case let .show(link, anchor): show(link, anchor: anchor)
        case .closeUnpinned: closeUnpinned()
        }
    }

    /// Conceal the previews with the other surfaces, and give a notice its code once `dw` has read it.
    /// Called on every refresh tick.
    func refresh() {
        isConcealed = hudHidden || exists(mirrorSuspendPath)
        for panel in panels {
            guard let content = panel.content else { continue }
            panel.refresh()
            // `dw` may still have been reading when the reader came to the link: the index is read again
            guard content.mayArrive else { continue }
            let next = Self.content(for: content.link, anchor: content.anchor)
            if next.notice != content.notice { panel.present(next, at: frame(for: next, in: panel), forward: false) }
        }
    }

    /// The explainer loaded a page, or its panel was shown or put away.
    ///
    /// @param pageLoaded - True when a page was loaded (another one, or the same one written again).
    func explainerChanged(pageLoaded: Bool) {
        guard let explainer else { return }
        let page = explainer.shown
        let wanted = page > 0 && settings.isOn("explain.visible")
        if page == 0 {
            // The pages were cleared: nothing of them stays
            if lastPage != 0 { closeAll() }
            link = nil
        } else if pageLoaded || (wasWanted && !wanted) {
            // The link the pointer was on is gone with its page; what the reader pinned stays
            link = nil
            closeUnpinned()
        }
        lastPage = page
        wasWanted = wanted
    }

    /// The "explain.codePreview" setting changed: switched off, every preview closes.
    func settingChanged() {
        guard !settings.isOn("explain.codePreview") else { return }
        link = nil
        closeAll()
    }

    /// The zoom of the reading surfaces changed: each preview keeps its rows and its top-left corner.
    func applyZoom() {
        let zoom = CGFloat(settings.value("explain.zoom"))
        for panel in panels {
            panel.applyZoom(zoom)
            guard let content = panel.content else { continue }
            let visible = (panel.panel.screen ?? NSScreen.main)?.visibleFrame ?? panel.panel.frame
            let size = codePreviewSize(rows: content.rows, zoom: zoom, visible: visible, room: panel.panel.frame.width, minRows: content.minRows)
            panel.place(codePreviewResized(panel.panel.frame, to: size, visible: visible))
        }
    }

    func applyLook() { for panel in panels { panel.applyLook() } }

    /// A mouse button went down somewhere, in any app: outside the preview that follows the pointer, that closes it.
    func mouseDown() {
        guard let panel = unpinned, !panel.panel.frame.contains(pointer()) else { return }
        close(panel)
    }

    func closeUnpinned() {
        if let panel = unpinned { close(panel) }
    }

    func closeAll() {
        for panel in panels where panel.content != nil { close(panel) }
    }

    // MARK: showing and pinning

    /// Read what a link's preview shows from what `dw explain` kept: the file, or why there is none.
    ///
    /// The index and the file are read anew each time, both small. The file's name comes from the
    /// index and is taken only in the form `dw` gives it ({@link codeEntry}), so nothing outside
    /// `explain/code/files/` is read.
    ///
    /// @param link - The link the pointer rests on.
    /// @param anchor - Its box on screen.
    /// @returns The file opened at its linked lines, or the notice for its status.
    static func content(for link: CodeLink, anchor: CGRect) -> CodePreviewContent {
        func notice(_ status: String?) -> CodePreviewContent {
            CodePreviewContent(link: link, anchor: anchor, text: "", open: 1...2, marked: nil,
                               notice: [CodePreviewNotice.first(status: status), CodePreviewNotice.second], note: nil,
                               mayArrive: CodePreviewNotice.mayArrive(status: status))
        }
        switch codeEntry(key: link.key, index: FileManager.default.contents(atPath: codeIndexPath)) {
        case .absent:
            return notice(nil)
        case let .unreadable(status):
            return notice(status)
        case let .ok(file):
            // The index says the file was kept: one that is gone, too large or no text reads as not read
            guard let data = FileManager.default.contents(atPath: "\(codeFilesDir)/\(file)"), !data.isEmpty, data.count <= codeFileLimit,
                  let text = String(data: data, encoding: .utf8) else { return notice("unread") }
            let fileLines = codeLineCount(text)
            let isPastEnd = link.lines.map { $0.lowerBound > fileLines } ?? false
            return CodePreviewContent(link: link, anchor: anchor, text: text,
                                      open: codePreviewRows(lines: link.lines, fileLines: fileLines),
                                      marked: codePreviewMarked(lines: link.lines, fileLines: fileLines), notice: nil,
                                      note: isPastEnd ? CodePreviewNotice.pastEnd(fileLines: fileLines) : nil, mayArrive: false)
        }
    }

    /// Show a link's code in the preview that follows the pointer, in place of what it showed.
    private func show(_ link: CodeLink, anchor: CGRect) {
        // A state folder written by an older `dw` has no page for the preview: the link opens GitHub as before
        guard exists(codePagePath) else { return }
        let content = Self.content(for: link, anchor: anchor)
        let panel = unpinned ?? sparePanel()
        unpinned = panel
        panel.present(content, at: frame(for: content, in: panel), forward: true)
        hearClicks()
    }

    /// Hear every mouse-down from here on, in any app: one outside the preview that follows the pointer closes it.
    private func hearClicks() {
        guard hearsClicks else { return }
        clickWatcher.start(isInside: { _ in false }, onOutside: { [weak self] in self?.mouseDown() })
    }

    /// Where a preview goes: beside the explainer when it follows a link, where the reader has it when it is pinned.
    private func frame(for content: CodePreviewContent, in panel: CodePreviewPanel) -> NSRect {
        let zoom = CGFloat(settings.value("explain.zoom"))
        let current = panel.panel.frame
        guard !panel.isPinned, let explainer, let visible = (explainer.panel.screen ?? NSScreen.main)?.visibleFrame else {
            let visible = (panel.panel.screen ?? NSScreen.main)?.visibleFrame ?? current
            let size = codePreviewSize(rows: content.rows, zoom: zoom, visible: visible, room: current.width, minRows: content.minRows)
            return codePreviewResized(current, to: size, visible: visible)
        }
        let beside = explainer.panel.frame
        let size = codePreviewSize(rows: content.rows, zoom: zoom, visible: visible,
                                   room: codePreviewRoom(explainer: beside, visible: visible).room, minRows: content.minRows)
        return codePreviewFrame(size: size, link: content.anchor,
                                firstLinkedRowOffset: codePreviewRowOffset(rowsAbove: content.rowsAboveLinked, zoom: zoom),
                                explainer: beside, visible: visible, taken: pinned.map(\.panel.frame),
                                minHeight: codePreviewHeight(rows: content.minRows, zoom: zoom))
    }

    /// A panel that shows nothing: one made before, or a new one.
    private func sparePanel() -> CodePreviewPanel {
        if let spare = panels.first(where: { $0.content == nil }) { return spare }
        let panel = CodePreviewPanel()
        panel.onPin = { [weak self] in self?.pinPressed($0) }
        panel.onClose = { [weak self] in self?.close($0) }
        panel.onDragged = { [weak self] in self?.pin($0) }
        panel.onOpen = { [weak self] link in
            // Rebuilt from the link's parts: never the text the page handed over
            if let url = URL(string: link.url) { self?.open(url) }
        }
        panel.selection.onChange = { [weak self] in self?.onSelectionChange?() }
        panels.append(panel)
        return panel
    }

    /// The pin of a preview was pressed: an unpinned one stays, a pinned one follows the pointer again.
    private func pinPressed(_ panel: CodePreviewPanel) {
        guard panel.isPinned else { pin(panel); return }
        // The preview that followed the pointer goes: there is one such preview at most
        closeUnpinned()
        pinned.removeAll { $0 === panel }
        panel.setPinned(false)
        unpinned = panel
        hearClicks()
    }

    /// Keep the preview that follows the pointer: it stays until its ✕ is pressed.
    private func pin(_ panel: CodePreviewPanel) {
        guard unpinned === panel else { return }
        unpinned = nil
        clickWatcher.stop()
        panel.setPinned(true)
        pinned.append(panel)
        // One more than the limit: the one pinned first goes
        while pinned.count > CodePreviewTiming.pinLimit { close(pinned[0]) }
    }

    private func close(_ panel: CodePreviewPanel) {
        if unpinned === panel {
            unpinned = nil
            clickWatcher.stop()
        }
        pinned.removeAll { $0 === panel }
        panel.dismiss()
    }
}
