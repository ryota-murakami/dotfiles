// Rules of the code preview as plain functions: which link is a code link, what `dw` kept for it,
// when a preview shows and goes, which rows it opens on, how large it is and where it sits beside
// the explainer.
// Foundation only: scripts/hud-unit compiles this file without the rest of the HUD (hud-tests/unit).
import Foundation

// MARK: code links

/// A link to a file on GitHub at a commit, a tag or a branch, as a page of the explainer writes it:
/// `https://github.com/<owner>/<repo>/blob/<ref>/<path>[?<query>][#L<a>[-L<b>]]`.
///
/// Why it exists: `dw` (scripts/dw, `explain_code`), the page (explainer/page.html) and the HUD read
/// the same form, and what the page says about a link is data: the HUD takes nothing from it but
/// these parts. Made by {@link parseCodeLink}; fixtures/code-links/links.tsv holds the form for all
/// three readers.
struct CodeLink: Equatable {
    /// Owner and repository, in lower case: GitHub compares both without case.
    let owner: String
    let repo: String
    /// A 40-hex commit, a tag, or a branch name without a slash.
    let ref: String
    /// The file's path in the repository, percent-decoded.
    let path: String
    /// The linked lines, 1-based; nil when the link names none.
    let lines: ClosedRange<Int>?

    /// The file's key in `explain/code/index.json`: `<owner>/<repo>@<ref>:<path>`.
    var key: String { "\(owner)/\(repo)@\(ref):\(path)" }

    /// The link rebuilt from its parts, for the browser: the only URL a preview opens.
    ///
    /// Why it exists: a page can run any script, so the text it hands over is never opened as it is.
    /// Whatever that text held, this is a file page on github.com, at the linked lines when it names some.
    var url: String {
        let encoded = path.utf8.split(separator: UInt8(ascii: "/"), omittingEmptySubsequences: false)
            .map { segment in segment.map(percentEncoded).joined() }
            .joined(separator: "/")
        var url = "https://github.com/\(owner)/\(repo)/blob/\(ref)/\(encoded)"
        if let lines {
            // "?plain=1": GitHub shows a file it would render (Markdown, a notebook) as source, where lines can be marked
            url += "?plain=1" + (lines.lowerBound == lines.upperBound ? "#L\(lines.lowerBound)" : "#L\(lines.lowerBound)-L\(lines.upperBound)")
        }
        return url
    }
}

/// One byte of a path as a URL holds it: letters, digits and `-._~` as they are, the rest as `%XX`.
private func percentEncoded(_ byte: UInt8) -> String {
    switch byte {
    case UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "0")...UInt8(ascii: "9"),
         UInt8(ascii: "-"), UInt8(ascii: "."), UInt8(ascii: "_"), UInt8(ascii: "~"):
        return String(UnicodeScalar(byte))
    default:
        return "%" + (byte < 16 ? "0" : "") + String(byte, radix: 16, uppercase: true)
    }
}

private func isLetterOrDigit(_ byte: UInt8) -> Bool {
    (byte >= 48 && byte <= 57) || (byte >= 65 && byte <= 90) || (byte >= 97 && byte <= 122)
}

/// The value of a hex digit, or nil for any other byte.
private func hexValue(_ byte: UInt8) -> UInt8? {
    switch byte {
    case 48...57: return byte - 48
    case 65...70: return byte - 55
    case 97...102: return byte - 87
    default: return nil
    }
}

/// The lines a link's fragment names: `L12` is 12 to 12, `L10-L20` is 10 to 20 (swapped when the
/// second is smaller); a column (`L10C5`) is passed over.
///
/// @param fragment - The bytes after the link's `#`.
/// @returns The lines; nil for line 0, a number of more than 9 digits, or any other fragment.
private func codeLines(in fragment: ArraySlice<UInt8>) -> ClosedRange<Int>? {
    var rest = fragment
    // A run of digits: its value, 0 for more than 9 digits (no file has that many lines)
    func digits() -> Int? {
        let run = rest.prefix { $0 >= 48 && $0 <= 57 }
        guard !run.isEmpty else { return nil }
        rest = rest.dropFirst(run.count)
        return run.count > 9 ? 0 : run.reduce(0) { $0 * 10 + Int($1 - 48) }
    }
    // "L<digits>" with an optional "C<digits>": the line
    func position() -> Int? {
        guard rest.first == UInt8(ascii: "L") else { return nil }
        rest = rest.dropFirst()
        guard let line = digits() else { return nil }
        if rest.first == UInt8(ascii: "C") {
            rest = rest.dropFirst()
            guard digits() != nil else { return nil }
        }
        return line
    }
    guard let first = position() else { return nil }
    var last = first
    if rest.first == UInt8(ascii: "-") {
        rest = rest.dropFirst()
        guard let second = position() else { return nil }
        last = second
    }
    guard rest.isEmpty, first > 0, last > 0 else { return nil }
    return min(first, last)...max(first, last)
}

/// Read a link as a code link, or refuse it.
///
/// The link is read as text, never by a URL parser: one would resolve `..` or refuse `[`. Refused
/// (nil): another host, `http:`, anything but `/blob/` (a pull request, a commit, a tree), an owner,
/// repository or ref outside its characters, a path whose escapes do not decode as UTF-8, and a path
/// with an empty, `.` or `..` segment or a control character. Called by {@link CodePreviews} for
/// every link the page reports.
///
/// @param href - The link's `href` attribute as the page wrote it.
/// @returns The link's parts, or nil when it is not a code link.
///
/// @example
/// ```swift
/// parseCodeLink("https://github.com/Acme/Shop/blob/v5.9.0/lib/Parser.php#L41-L58")
/// // owner "acme", repo "shop", ref "v5.9.0", path "lib/Parser.php", lines 41...58
/// parseCodeLink("https://github.com/acme/shop/pull/12") // nil
/// ```
func parseCodeLink(_ href: String) -> CodeLink? {
    let bytes = Array(href.utf8)
    let prefix = Array("https://github.com/".utf8)
    guard bytes.starts(with: prefix) else { return nil }
    var rest = bytes[prefix.count...]
    // The fragment starts at the first "#"; a query starts at the first "?" before it and is dropped
    var fragment: ArraySlice<UInt8>?
    if let hash = rest.firstIndex(of: UInt8(ascii: "#")) {
        fragment = rest[(hash + 1)...]
        rest = rest[..<hash]
    }
    if let question = rest.firstIndex(of: UInt8(ascii: "?")) { rest = rest[..<question] }

    let parts = rest.split(separator: UInt8(ascii: "/"), maxSplits: 4, omittingEmptySubsequences: false)
    guard parts.count == 5, parts[2].elementsEqual("blob".utf8) else { return nil }
    let owner = parts[0], repo = parts[1], ref = parts[3]
    guard let ownerStart = owner.first, isLetterOrDigit(ownerStart),
          owner.allSatisfy({ isLetterOrDigit($0) || $0 == UInt8(ascii: "-") }) else { return nil }
    guard !repo.isEmpty, !repo.elementsEqual(".".utf8), !repo.elementsEqual("..".utf8),
          repo.allSatisfy({ isLetterOrDigit($0) || $0 == UInt8(ascii: "_") || $0 == UInt8(ascii: ".") || $0 == UInt8(ascii: "-") })
    else { return nil }
    guard let refStart = ref.first, isLetterOrDigit(refStart),
          ref.allSatisfy({ isLetterOrDigit($0) || $0 == UInt8(ascii: ".") || $0 == UInt8(ascii: "_") || $0 == UInt8(ascii: "-") })
    else { return nil }

    // The path, percent-decoded first: an escaped ".." or "/" is judged as what it stands for
    var decoded: [UInt8] = []
    var index = parts[4].startIndex
    while index < parts[4].endIndex {
        let byte = parts[4][index]
        if byte == UInt8(ascii: "%") {
            guard index + 2 < parts[4].endIndex, let high = hexValue(parts[4][index + 1]), let low = hexValue(parts[4][index + 2]) else { return nil }
            decoded.append(high << 4 | low)
            index += 3
        } else {
            decoded.append(byte)
            index += 1
        }
    }
    // No control character: a path with a line break or a NUL byte names no file a page would link
    guard !decoded.isEmpty, !decoded.contains(where: { $0 < 32 || $0 == 127 }),
          let path = String(bytes: decoded, encoding: .utf8) else { return nil }
    for segment in decoded.split(separator: UInt8(ascii: "/"), omittingEmptySubsequences: false) {
        if segment.isEmpty || segment.elementsEqual(".".utf8) || segment.elementsEqual("..".utf8) { return nil }
    }

    func text(_ slice: ArraySlice<UInt8>) -> String { String(decoding: slice, as: UTF8.self) }
    return CodeLink(owner: text(owner).lowercased(), repo: text(repo).lowercased(), ref: text(ref), path: path,
                    lines: fragment.flatMap(codeLines(in:)))
}

/// What a preview's header says about the linked lines: "L289–307", "L12", or nothing.
///
/// @param lines - The linked lines; nil when the link names none.
/// @returns The text beside the path.
func codeLinesLabel(_ lines: ClosedRange<Int>?) -> String {
    guard let lines else { return "" }
    return lines.lowerBound == lines.upperBound ? "L\(lines.lowerBound)" : "L\(lines.lowerBound)–\(lines.upperBound)"
}

/// The furthest a number of a link's box may be from zero, in CSS pixels of the page's view.
///
/// A link's box is where the page draws the link in its view, so its numbers are a few thousand at
/// most. A million is far beyond any page, and far inside what is still a number once the zoom and
/// the web view's place on screen are worked in.
let codeLinkBoxLimit: CGFloat = 1_000_000

/// The box of a link as a page's message gives it, when a page can hold such a box.
///
/// Why it exists: a page of the explainer holds what its author wrote, scripts included, so what a
/// message says about a link is data. Four finite numbers are not yet a box: near the end of
/// CGFloat's range they become infinite once the zoom and the web view's place on screen are
/// worked in, the place computed for the preview is then not a number, and AppKit raises an
/// exception on a window frame that is none. Called by Explainer.screenRect before any arithmetic
/// on the numbers.
///
/// @param value - What the message holds under `rect`: `[left, top, width, height]` in CSS pixels of the page's view.
/// @returns The four numbers; nil unless the value is four numbers no further from zero than
///   {@link codeLinkBoxLimit}, with a width and a height that are not negative.
func codeLinkPageBox(_ value: Any?) -> [CGFloat]? {
    guard let numbers = value as? [NSNumber], numbers.count == 4 else { return nil }
    let box = numbers.map { CGFloat($0.doubleValue) }
    // A value that is not a number fails the comparison too
    guard box.allSatisfy({ abs($0) <= codeLinkBoxLimit }), box[2] >= 0, box[3] >= 0 else { return nil }
    return box
}

// MARK: what dw kept

/// What `explain/code/index.json` holds for a file.
enum CodeEntry: Equatable {
    /// The file was read: its name under `explain/code/files/`.
    case ok(file: String)
    /// It was not: `missing`, `not-a-file`, `too-large`, `empty`, `binary`, `not-utf8` or `unread`.
    case unreadable(status: String)
    /// The index has no entry for the file (or there is no index yet).
    case absent
}

/// Look a file up in the index `dw explain` keeps.
///
/// Why it exists: the index is a file anyone who can write the state folder can change, and its
/// `file` becomes a path the HUD reads. Only a name of four digits and `.txt` is taken, so nothing
/// outside `explain/code/files/` is ever read. Called by {@link CodePreviews} each time a preview
/// shows, and again while a preview waits for its entry.
///
/// @param key - The file's key ({@link CodeLink.key}).
/// @param index - The bytes of `index.json`; nil when the file is not there.
/// @returns The entry. An `ok` entry whose file name is not of that form is `unreadable("unread")`.
///
/// @example
/// ```swift
/// codeEntry(key: link.key, index: FileManager.default.contents(atPath: codeIndexPath))
/// ```
func codeEntry(key: String, index: Data?) -> CodeEntry {
    guard let index, let object = try? JSONSerialization.jsonObject(with: index) as? [String: Any],
          let files = object["files"] as? [String: Any], let entry = files[key] as? [String: Any],
          let status = entry["status"] as? String else { return .absent }
    guard status == "ok" else { return .unreadable(status: status) }
    guard let file = entry["file"] as? String, isCodeFileName(file) else { return .unreadable(status: "unread") }
    return .ok(file: file)
}

/// True for the names `dw` gives the files it keeps: four digits and `.txt`.
func isCodeFileName(_ name: String) -> Bool {
    let bytes = Array(name.utf8)
    return bytes.count == 8 && bytes[0..<4].allSatisfy { $0 >= 48 && $0 <= 57 } && bytes[4...].elementsEqual(".txt".utf8)
}

/// The number of lines of a file, counted as the preview's page cuts rows: at every line feed, a last
/// line without one counts, and a file is never less than one line.
///
/// Why it exists: the rows a preview opens on and the rows its page draws must be counted the same
/// way. Bytes are counted: Swift takes a carriage return with its line feed as one character.
///
/// @param text - The file's text.
/// @returns Its number of lines, at least 1.
func codeLineCount(_ text: String) -> Int {
    var feeds = 0
    var last: UInt8 = 10
    for byte in text.utf8 {
        if byte == 10 { feeds += 1 }
        last = byte
    }
    return max(1, last == 10 ? feeds : feeds + 1)
}

/// The two rows a preview shows in place of code it cannot show, and the row over code whose linked
/// lines are not in the file.
enum CodePreviewNotice {
    /// The second row of every notice: the link itself still works.
    static let second = "リンクをクリックすると GitHub で開きます"

    /// The first row.
    ///
    /// @param status - The entry's status in the index; nil when the index has no entry for the file.
    /// @returns What is said about the file. A status this version does not know reads as `unread`.
    static func first(status: String?) -> String {
        switch status {
        case nil: return "このリンクのコードは、まだ取り込まれていません"
        case "missing": return "このコミットに、このファイルはありません"
        case "not-a-file": return "このリンクが指しているのはファイルではありません"
        case "too-large": return "ファイルが大きいため表示しません（1 MB 超）"
        case "empty": return "このファイルは空です"
        case "binary", "not-utf8": return "テキストとして読めないファイルのため表示しません"
        default: return "コードを読み込めませんでした（手元のクローンにも GitHub にも見つかりません）"
        }
    }

    /// True when the code may still arrive: `dw` was still reading when the reader came to the link,
    /// or a later `dw explain` reads the file after all.
    ///
    /// @param status - The entry's status; nil when there is no entry.
    static func mayArrive(status: String?) -> Bool { status == nil || status == "unread" }

    /// The row over the code when the linked lines are past the end of the file.
    ///
    /// @param fileLines - The file's number of lines.
    static func pastEnd(fileLines: Int) -> String { "この行はファイルにありません（全 \(fileLines) 行）" }
}

// MARK: when a preview shows and goes

/// The times and limits of the code preview.
enum CodePreviewTiming {
    /// Seconds on one link before its preview shows: a pointer that only crosses a link shows nothing.
    static let dwell = 0.3
    /// Seconds still, outside the link and the preview, before the preview closes.
    static let rest = 0.4
    /// Points between two ticks under which the pointer is still.
    static let stillDistance = 1.0
    /// The most previews that stay pinned: pinning one more closes the oldest.
    static let pinLimit = 4
}

/// What one tick of the pointer asks of the previews.
enum CodePreviewStep: Equatable {
    case none
    /// Show this link's code in the unpinned preview, in place of what it showed.
    case show(CodeLink, anchor: CGRect)
    /// Close the unpinned preview.
    case closeUnpinned
}

/// Decides, tick by tick, when the unpinned preview shows and when it closes.
///
/// Why it exists: the preview follows where the pointer rests, and that must be answerable without
/// a screen or a clock ("the pointer left 0.37 s ago: is it still there?"). A link's preview shows
/// once per stay on the link, so a preview the reader closed does not come back under a pointer
/// that never left. Owned by {@link CodePreviews}, which calls {@link CodePreviewHover.step} on the
/// HUD's fast timer; hud-tests/unit holds each row of the table in the spec.
struct CodePreviewHover {
    /// The code link the pointer is on, and since when (nil: it is on none).
    private var candidate: CodeLink?
    private var candidateSince: TimeInterval = 0
    /// True once the candidate's preview was asked for: not again until the pointer left the link.
    private var hasShown = false
    /// Where the pointer was at the previous tick.
    private var lastPoint: CGPoint?
    /// Since when the pointer has been still outside the link and the preview (nil: it is on one of them).
    private var stillSince: TimeInterval?

    /// Whole milliseconds between two readings of the clock.
    ///
    /// Why it exists: in floating point 100.3 − 100 is just under 0.3, so a rule written in seconds
    /// showed a preview one tick late. The rules count in these whole numbers.
    private static func milliseconds(from start: TimeInterval, to end: TimeInterval) -> Int {
        Int(((end - start) * 1000).rounded())
    }

    /// One tick.
    ///
    /// @param now - The clock, in seconds.
    /// @param point - Where the pointer is on screen.
    /// @param link - The code link the page last said is under the pointer, with its place on screen.
    /// @param unpinned - The frame and the link of the unpinned preview, when there is one. The frame
    ///   is null while that preview is not on screen yet.
    /// @param pinned - The links of the pinned previews.
    /// @returns What to do now.
    mutating func step(now: TimeInterval, point: CGPoint, link: (CodeLink, CGRect)?,
                       unpinned: (CGRect, CodeLink)?, pinned: [CodeLink]) -> CodePreviewStep {
        defer { lastPoint = point }
        if let (onLink, anchor) = link {
            // Another link (or the same one again after the pointer left it): its wait starts over
            if candidate != onLink {
                candidate = onLink
                candidateSince = now
                hasShown = false
            }
            // A preview that shows this file with these lines is there already: no second copy
            let isShown = unpinned?.1 == onLink || pinned.contains(onLink)
            if !hasShown, !isShown, Self.milliseconds(from: candidateSince, to: now) >= Int(CodePreviewTiming.dwell * 1000) {
                hasShown = true
                stillSince = nil
                return .show(onLink, anchor: anchor)
            }
        } else {
            candidate = nil
        }

        guard let (frame, shown) = unpinned else {
            stillSince = nil
            return .none
        }
        // On the link or on the preview: it stays
        if link?.0 == shown || frame.contains(point) {
            stillSince = nil
            return .none
        }
        // Off both: it stays while the pointer moves, and goes once the pointer has rested
        let moved = lastPoint.map { hypot(point.x - $0.x, point.y - $0.y) >= CodePreviewTiming.stillDistance } ?? true
        guard let since = stillSince, !moved else {
            stillSince = now
            return .none
        }
        guard Self.milliseconds(from: since, to: now) >= Int(CodePreviewTiming.rest * 1000) else { return .none }
        stillSince = nil
        return .closeUnpinned
    }
}

// MARK: rows, size and place

/// The measures of a preview: its header in points, its page in CSS pixels (explainer/code.html).
enum CodePreviewLayout {
    /// Height of the header, in points.
    static let header: CGFloat = 32
    /// Height of one row of code, in CSS pixels: `row × zoom` points.
    static let row: CGFloat = 20
    /// The space over the first row and under the last together, in CSS pixels.
    static let padding: CGFloat = 12
    /// Points between a preview and the explainer, another preview or the edge of the screen.
    static let gap: CGFloat = 10
    /// Points between a preview that lies over the explainer and the row of its link.
    static let rowGap: CGFloat = 6
    static let minWidth: CGFloat = 360
    static let maxWidth: CGFloat = 720
    /// The most of the screen's visible height a preview takes (the note's limit).
    static let heightShare: CGFloat = 0.62
    /// The fewest rows a preview of code is tall enough for.
    static let minRows = 3
    /// Rows before and after the linked lines.
    static let context = 3
    /// Rows a link without lines opens on.
    static let rowsWithoutLines = 20
    /// Rows shown when the linked lines are past the end of the file: the file's last ones.
    static let rowsPastEnd = 7
}

/// The rows a preview opens on: the linked lines with three before and after.
///
/// @param lines - The linked lines; nil when the link names none.
/// @param fileLines - The file's number of lines.
/// @returns The rows in view when the preview opens: the first 20 for a link without lines, the
///   file's last 7 when the linked lines start past its end.
///
/// @example
/// ```swift
/// codePreviewRows(lines: 289...307, fileLines: 581) // 286...310
/// ```
func codePreviewRows(lines: ClosedRange<Int>?, fileLines: Int) -> ClosedRange<Int> {
    let total = max(1, fileLines)
    guard let lines else { return 1...min(total, CodePreviewLayout.rowsWithoutLines) }
    if lines.lowerBound > total { return max(1, total - CodePreviewLayout.rowsPastEnd + 1)...total }
    return max(1, lines.lowerBound - CodePreviewLayout.context)...min(total, lines.upperBound + CodePreviewLayout.context)
}

/// The rows a preview marks as linked: the linked lines that are in the file.
///
/// @param lines - The linked lines; nil when the link names none.
/// @param fileLines - The file's number of lines.
/// @returns The rows to mark; nil when there are none (no lines, or they start past the end).
func codePreviewMarked(lines: ClosedRange<Int>?, fileLines: Int) -> ClosedRange<Int>? {
    guard let lines, lines.lowerBound <= fileLines else { return nil }
    return lines.lowerBound...min(lines.upperBound, fileLines)
}

/// Height of a preview that shows `rows` rows, in points.
///
/// @param rows - Rows of the page in view (a row over the code counts as one).
/// @param zoom - The page zoom of the reading surfaces (the "explain.zoom" setting).
func codePreviewHeight(rows: Int, zoom: CGFloat) -> CGFloat {
    CodePreviewLayout.header + (CGFloat(rows) * CodePreviewLayout.row + CodePreviewLayout.padding) * zoom
}

/// Distance from a preview's top edge to the middle of one of its rows, in points.
///
/// Why it exists: a preview sits where its first linked row is level with the link, so the eye
/// goes straight from the link to the lines it names. Called by {@link CodePreviews} for the
/// `firstLinkedRowOffset` of {@link codePreviewFrame}.
///
/// @param rowsAbove - Rows of the page above that row when the preview opens.
/// @param zoom - The page zoom of the reading surfaces.
func codePreviewRowOffset(rowsAbove: Int, zoom: CGFloat) -> CGFloat {
    CodePreviewLayout.header + (CodePreviewLayout.padding / 2 + (CGFloat(rowsAbove) + 0.5) * CodePreviewLayout.row) * zoom
}

/// Size of a preview.
///
/// @param rows - Rows it opens on.
/// @param zoom - The page zoom of the reading surfaces.
/// @param visible - The visible frame of the screen the explainer is on.
/// @param room - The width it may take ({@link codePreviewRoom}).
/// @param minRows - The fewest rows it is tall enough for: 3 for code, 2 for a notice.
/// @returns Its size in points: as tall as its rows, at most 0.62 of the visible height; as wide as
///   the room, at most 720 and never under 360. Longer ranges and longer rows scroll.
func codePreviewSize(rows: Int, zoom: CGFloat, visible: CGRect, room: CGFloat, minRows: Int = CodePreviewLayout.minRows) -> CGSize {
    let least = codePreviewHeight(rows: minRows, zoom: zoom)
    let wanted = codePreviewHeight(rows: rows, zoom: zoom)
    return CGSize(width: max(CodePreviewLayout.minWidth, min(CodePreviewLayout.maxWidth, room)),
                  height: max(least, min(wanted, CodePreviewLayout.heightShare * visible.height)))
}

/// A side of the explainer a preview can sit on.
enum CodePreviewSide { case left, right }

/// The side of the explainer a preview sits on, and the width it may take there.
///
/// "Outside the explainer as far as possible": the room on a side is the width between the
/// explainer's edge and the edge of the screen's visible frame, less 10 pt on either side of the
/// preview. The side with more room is taken when it has room for the narrowest preview; a tie goes
/// to the left.
///
/// @param explainer - The explainer's frame on screen.
/// @param visible - The visible frame of the screen the explainer is on.
/// @returns The side and its room; side nil when neither has room: the preview then lies over the
///   explainer, as wide as the explainer less 10 pt on either side.
func codePreviewRoom(explainer: CGRect, visible: CGRect) -> (side: CodePreviewSide?, room: CGFloat) {
    let left = explainer.minX - visible.minX - 2 * CodePreviewLayout.gap
    let right = visible.maxX - explainer.maxX - 2 * CodePreviewLayout.gap
    if max(left, right) >= CodePreviewLayout.minWidth { return left >= right ? (.left, left) : (.right, right) }
    return (nil, explainer.width - 2 * CodePreviewLayout.gap)
}

/// Where a preview sits on screen (bottom-left origin).
///
/// 1. Beside the explainer, on the side {@link codePreviewRoom} gives, 10 pt from its edge.
/// 2. At the height where its first linked row is level with the link, moved up or down to lie
///    inside the visible frame with 10 pt to spare.
/// 3. Clear of the other previews: straight down to 10 pt under the lowest it meets; when that
///    leaves the visible frame, straight up to 10 pt over the highest; when that leaves it too, one
///    column further from the explainer at the height of rule 2, if that column is on screen and
///    free; otherwise the frame of rule 2 stands and the new preview lies in front.
/// 4. No side has room: over the explainer, under the row of the link or over it ({@link popupFrame}),
///    so the row itself stays readable.
///
/// Called by {@link CodePreviews} each time the unpinned preview shows.
///
/// @param size - Its size ({@link codePreviewSize} for the room of {@link codePreviewRoom}).
/// @param link - The link's rectangle on screen.
/// @param firstLinkedRowOffset - Distance from the preview's top edge to the middle of its first linked row.
/// @param explainer - The explainer's frame on screen.
/// @param visible - The visible frame of the screen the explainer is on.
/// @param taken - The frames of the other previews on screen.
/// @param minHeight - The least height it is cut to when it lies over the explainer (3 rows).
/// @returns Its frame.
func codePreviewFrame(size: CGSize, link: CGRect, firstLinkedRowOffset: CGFloat, explainer: CGRect,
                      visible: CGRect, taken: [CGRect], minHeight: CGFloat) -> CGRect {
    let gap = CodePreviewLayout.gap
    guard let side = codePreviewRoom(explainer: explainer, visible: visible).side else {
        // The link's row, from 10 pt inside the explainer's left edge to 10 pt inside its right edge
        let row = CGRect(x: explainer.minX + gap, y: link.minY, width: max(0, explainer.width - 2 * gap), height: link.height)
        return popupFrame(size: size, anchor: row, visible: visible, sides: [.below, .above], gap: CodePreviewLayout.rowGap, minHeight: minHeight)
    }
    let area = visible.insetBy(dx: gap, dy: gap)
    var beside = CGRect(origin: .zero, size: size)
    beside.origin.x = side == .left ? explainer.minX - gap - size.width : explainer.maxX + gap
    beside.origin.y = link.midY + firstLinkedRowOffset - size.height
    beside.origin.y = min(max(beside.origin.y, area.minY), max(area.minY, area.maxY - size.height))

    func isInside(_ frame: CGRect) -> Bool {
        frame.minX >= area.minX && frame.maxX <= area.maxX && frame.minY >= area.minY && frame.maxY <= area.maxY
    }
    // Step past every preview in the way, one after the other; nil when that leaves the screen
    func cleared(_ start: CGRect, down: Bool) -> CGRect? {
        var frame = start
        for _ in 0...taken.count {
            let met = taken.filter { $0.intersects(frame) }
            if met.isEmpty { return frame }
            frame.origin.y = down ? (met.map(\.minY).min() ?? frame.minY) - gap - frame.height
                                  : (met.map(\.maxY).max() ?? frame.maxY) + gap
            if !isInside(frame) { return nil }
        }
        return nil
    }
    if let frame = cleared(beside, down: true) ?? cleared(beside, down: false) { return frame }
    var column = beside
    column.origin.x += (side == .left ? -1 : 1) * (size.width + gap)
    if isInside(column), !taken.contains(where: { $0.intersects(column) }) { return column }
    return beside
}

/// A preview's frame after its size changed: the same top-left corner, moved to lie on the screen.
///
/// Why it exists: a preview the reader pinned or dragged stays where they put it. When its rows
/// change height (the zoom changed, or a notice became code) it grows downwards from its header,
/// which is what the reader holds it by. Called by {@link CodePreviews} for those two changes.
///
/// @param frame - The frame it has (bottom-left origin).
/// @param size - Its new size.
/// @param visible - The visible frame of its screen.
/// @returns The new frame. One that would leave the visible frame is moved in; one larger than the
///   visible frame keeps its left and its bottom edge on it.
///
/// @example
/// ```swift
/// // A notice 84 pt high whose code arrived, 184 pt high: its top edge stays at 684
/// codePreviewResized(CGRect(x: 272, y: 600, width: 720, height: 84), to: CGSize(width: 720, height: 184),
///                    visible: CGRect(x: 0, y: 0, width: 1728, height: 1079))
/// // (272, 500, 720, 184)
/// ```
func codePreviewResized(_ frame: CGRect, to size: CGSize, visible: CGRect) -> CGRect {
    var next = CGRect(x: frame.minX, y: frame.maxY - size.height, width: size.width, height: size.height)
    next.origin.x = min(max(next.minX, visible.minX), max(visible.minX, visible.maxX - next.width))
    next.origin.y = min(max(next.minY, visible.minY), max(visible.minY, visible.maxY - next.height))
    return next
}
