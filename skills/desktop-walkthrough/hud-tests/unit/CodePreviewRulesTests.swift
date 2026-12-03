// Unit tests of hud/CodePreviewRules.swift: which link is a code link and what it opens (U26 to U29),
// what dw kept for it (U30 to U33), when a preview shows and goes (U34 to U45), which rows it opens on
// (U46 to U49), its size (U50 to U54), its place beside the explainer (U55 to U64), the rarer cases of a
// pointer at rest (U65 to U68) and which box of a link is taken from a page's message (U69 and U70).
// Each test is named by what the reader sees and compares with hard-coded values.
import Foundation

/// The commit of the fixture links.
private let commit = "0123456789abcdef0123456789abcdef01234567"
private let base = "https://github.com/acme/shop/blob/0123456789abcdef0123456789abcdef01234567"

/// A link to lines 289 to 307 of a 581-line file, and where that link is on screen.
private let boardLink = CodeLink(owner: "acme", repo: "shop", ref: commit, path: "src/board/Board.tsx", lines: 289...307)
private let boardAnchor = CGRect(x: 1100, y: 600, width: 180, height: 18)
/// A second link, lower on the page.
private let parserLink = CodeLink(owner: "acme", repo: "parser", ref: "v5.9.0", path: "lib/Parser.php", lines: 41...58)
private let parserAnchor = CGRect(x: 1100, y: 400, width: 160, height: 18)

/// A 1728 × 1117 screen under its menu bar, and the explainer in its default frame: the right 42%.
private let screen = CGRect(x: 0, y: 0, width: 1728, height: 1079)
private let explainer = CGRect(x: 1002, y: 0, width: 726, height: 1079)
/// Where the preview of `boardLink` sits beside that explainer (U55).
private let boardFrame = CGRect(x: 272, y: 173, width: 720, height: 544)

/// One row of fixtures/code-links/links.tsv.
private struct LinkRow {
    let url: String
    /// What the link should be read as; nil when it is not a code link.
    let expected: CodeLink?
}

/// The rows of the list the three readers of a code link share.
private func linkRows() -> [LinkRow] {
    guard let text = try? String(contentsOfFile: "fixtures/code-links/links.tsv", encoding: .utf8) else { return [] }
    return text.split(separator: "\n").compactMap { line in
        // A comment
        if line.hasPrefix("#") { return nil }
        let cells = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        guard cells.count == 8 else { return nil }
        guard cells[1] == "code" else { return LinkRow(url: cells[0], expected: nil) }
        var lines: ClosedRange<Int>?
        if let first = Int(cells[6]), let last = Int(cells[7]) { lines = first...last }
        return LinkRow(url: cells[0], expected: CodeLink(owner: cells[2], repo: cells[3], ref: cells[4], path: cells[5], lines: lines))
    }
}

/// U26 to U29: which link is a code link, and what a preview opens and says for it.
func codeLinkTests(_ report: TestReport) {
    // Value: protects=the HUD reads every link of the shared list as the list says: 27 code links with their
    //   repository, ref, decoded path and lines (no lines for a line number of ten digits or more, a column
    //   without digits, or text after the lines), and 22 links that are none (a pull request, another host, a
    //   path with "..", ".", an escaped "..", a NUL, DEL or line-break byte, no path at all, an owner,
    //   repository or ref with a character GitHub does not allow);
    //   fails_when=parseCodeLink takes a link the list refuses (a preview for a path outside the repository) or
    //   reads other parts than dw does (the preview then finds no entry for a file dw kept);
    //   no_claim=that dw and the page read the list the same way (scripts/dw-check and packages/codepreview read
    //   the same file); what GitHub itself accepts as a link
    report.test("U26", "every link of the shared list is read as the list says: a code link with its repository, commit, path and lines, or no code link") { expect in
        // Arrange
        let rows = linkRows()
        // Act
        let wrong = rows.compactMap { row -> String? in
            let found = parseCodeLink(row.url)
            return found == row.expected ? nil : "\(row.url) read as \(String(describing: found))"
        }
        // Assert
        expect.equal(rows.count, 49, "rows in fixtures/code-links/links.tsv")
        expect.equal(rows.filter { $0.expected != nil }.count, 27, "rows that are code links")
        expect.equal(wrong, [], "links read otherwise than the list says")
    }

    // Value: protects=the browser opens a github.com file page built from the parts that were read: the path
    //   percent-encoded again, the lines in order, the page's own query and fragment gone, and "?plain=1" before the
    //   lines so that a Markdown file opens on them;
    //   fails_when=the header opens the text the page handed over (a page can run any script), or a path with
    //   brackets or non-ASCII letters is written unencoded;
    //   no_claim=that GitHub serves the page; the link itself, clicked in the explainer, still opens as written
    report.test("U27", "the link a preview opens in the browser is rebuilt from the parts that were read, with the path encoded and the lines in order") { expect in
        // Arrange
        let hrefs = [
            "\(base)/src/board/Board.tsx#L289-L307",
            "\(base)/src/a.ts#L12",
            "\(base)/pages/[id].tsx#L3",
            "\(base)/docs/%E8%A8%AD%E8%A8%88.md#L2",
            "\(base)/README.md?plain=1&x=<script>#L5-L9",
            "\(base)/src/a.ts#usage",
            "https://github.com/Acme/Shop/blob/v5.9.0/lib/Parser.php#L58-L41",
            "\(base)/src/v2/~lib_a-1.ts#L7",
        ]
        // Act
        let urls = hrefs.map { parseCodeLink($0)?.url ?? "not a code link" }
        // Assert
        expect.equal(urls, [
            "https://github.com/acme/shop/blob/0123456789abcdef0123456789abcdef01234567/src/board/Board.tsx?plain=1#L289-L307",
            "https://github.com/acme/shop/blob/0123456789abcdef0123456789abcdef01234567/src/a.ts?plain=1#L12",
            "https://github.com/acme/shop/blob/0123456789abcdef0123456789abcdef01234567/pages/%5Bid%5D.tsx?plain=1#L3",
            "https://github.com/acme/shop/blob/0123456789abcdef0123456789abcdef01234567/docs/%E8%A8%AD%E8%A8%88.md?plain=1#L2",
            "https://github.com/acme/shop/blob/0123456789abcdef0123456789abcdef01234567/README.md?plain=1#L5-L9",
            "https://github.com/acme/shop/blob/0123456789abcdef0123456789abcdef01234567/src/a.ts",
            "https://github.com/acme/shop/blob/v5.9.0/lib/Parser.php?plain=1#L41-L58",
            "https://github.com/acme/shop/blob/0123456789abcdef0123456789abcdef01234567/src/v2/~lib_a-1.ts?plain=1#L7",
        ], "rebuilt links")
    }

    // Value: protects=a link finds the file dw kept: the key is the repository in lower case, the ref and the
    //   decoded path, as scripts/dw writes it in explain/code/index.json;
    //   fails_when=the key keeps the link's case or its percent-escapes, so a kept file shows "not read yet";
    //   no_claim=that dw writes this key (dw-check A1 and A9 read the index dw wrote)
    report.test("U28", "a file is looked up by its repository in lower case, its commit and its decoded path") { expect in
        // Arrange
        let hrefs = ["\(base)/pages/%5Bid%5D.tsx#L1-L3", "https://github.com/Acme/Shop/blob/v5.9.0/lib/Parser.php#L41-L58"]
        // Act
        let keys = hrefs.map { parseCodeLink($0)?.key ?? "not a code link" }
        // Assert
        expect.equal(keys, ["acme/shop@0123456789abcdef0123456789abcdef01234567:pages/[id].tsx", "acme/shop@v5.9.0:lib/Parser.php"], "keys")
    }

    // Value: protects=the header names the linked lines the way GitHub does, with an en dash for a range;
    //   fails_when=a one-line link reads "L12–12", or a link without lines shows an empty "L";
    //   no_claim=how the header draws the text
    report.test("U29", "the header reads L289–307 for a range, L12 for one line and nothing for a link without lines") { expect in
        // Arrange
        let range: ClosedRange<Int>? = 289...307, one: ClosedRange<Int>? = 12...12, none: ClosedRange<Int>? = nil
        // Act
        let labels = [codeLinesLabel(range), codeLinesLabel(one), codeLinesLabel(none)]
        // Assert
        expect.equal(labels, ["L289–307", "L12", ""], "labels")
    }
}

/// U30 to U33: what dw kept for a link, and what is said when it kept no code.
func codeEntryTests(_ report: TestReport) {
    let index = Data("""
    { "v": 1, "files": {
      "acme/shop@0123456789abcdef0123456789abcdef01234567:src/board/Board.tsx": { "status": "ok", "file": "0007.txt", "lines": 581, "bytes": 18887, "source": "clone" },
      "acme/shop@0123456789abcdef0123456789abcdef01234567:src/board/Gone.tsx": { "status": "missing", "reason": "the path is not in that commit" },
      "acme/shop@0123456789abcdef0123456789abcdef01234567:src/outside.ts": { "status": "ok", "file": "../../settings.json" },
      "acme/shop@0123456789abcdef0123456789abcdef01234567:src/folder.ts": { "status": "ok", "file": "0007.txt/../../x" },
      "acme/shop@0123456789abcdef0123456789abcdef01234567:src/long.ts": { "status": "ok", "file": "00071.txt" },
      "acme/shop@0123456789abcdef0123456789abcdef01234567:src/nofile.ts": { "status": "ok" }
    } }
    """.utf8)

    // Value: protects=a link whose file dw read shows that file; one dw could not show comes with its status;
    //   one dw has not read (no entry, no index, an index cut short) reads as "not read yet";
    //   fails_when=codeEntry reads another key's file, or takes a broken index for an entry;
    //   no_claim=that the file named is on disk (CodePreviews reads it and shows the notice when it is not)
    report.test("U30", "a link finds the code dw kept for it, the reason dw kept none, or nothing yet") { expect in
        // Arrange
        let board = "acme/shop@0123456789abcdef0123456789abcdef01234567:src/board/Board.tsx"
        let gone = "acme/shop@0123456789abcdef0123456789abcdef01234567:src/board/Gone.tsx"
        let cutShort = Data("{ \"v\": 1, \"files\": { \"acme/shop@0123456789abcdef0123456789abcdef01234567:src/board/Board.tsx\": { \"status\": \"ok\", \"fi".utf8)
        // Act
        let kept = codeEntry(key: board, index: index)
        let unreadable = codeEntry(key: gone, index: index)
        let unknown = codeEntry(key: "acme/shop@v5.9.0:lib/Parser.php", index: index)
        let noIndex = codeEntry(key: board, index: nil)
        let broken = codeEntry(key: board, index: cutShort)
        // Assert
        expect.equal(kept, .ok(file: "0007.txt"), "a file dw read")
        expect.equal(unreadable, .unreadable(status: "missing"), "a file that is not in the commit")
        expect.equal(unknown, CodeEntry.absent, "a link without an entry")
        expect.equal(noIndex, CodeEntry.absent, "no index yet")
        expect.equal(broken, CodeEntry.absent, "an index cut short")
    }

    // Value: protects=the HUD reads nothing outside explain/code/files/: an index whose "file" is anything but
    //   four digits and ".txt" shows the "could not be read" notice;
    //   fails_when=the name from the index is joined to the folder as it is, so an index edited by whoever can
    //   write the state folder makes a preview show settings.json or any other file;
    //   no_claim=who can write the state folder (it is mode 0700, checked by dw-check A10)
    report.test("U31", "a kept file's name that is not four digits and .txt is never read") { expect in
        // Arrange
        let prefix = "acme/shop@0123456789abcdef0123456789abcdef01234567:src/"
        // Act
        let entries = ["outside.ts", "folder.ts", "long.ts", "nofile.ts"].map { codeEntry(key: prefix + $0, index: index) }
        let names = ["0007.txt", "9999.txt", "0007.TXT", "7.txt", "0007.txt ", "٠٠٠٧.txt", "0007/txt", "../x.txt", "abcd.txt", "0a07.txt"].map(isCodeFileName)
        // Assert
        expect.equal(entries, [CodeEntry](repeating: .unreadable(status: "unread"), count: 4), "entries whose file name is not of the form")
        expect.equal(names, [true, true, false, false, false, false, false, false, false, false], "names taken as a kept file's")
    }

    // Value: protects=each reason a file shows no code has its own first row, in the reader's language, and
    //   every notice ends with the row that says the link still works; only "not read yet" and "could not be
    //   read" wait for the code to arrive;
    //   fails_when=a status falls through to the wrong row (an empty file reported as unreadable), or a preview
    //   keeps re-reading the index for a file that will never have code;
    //   no_claim=how the rows are drawn (packages/codepreview tests the page)
    report.test("U32", "a link whose code cannot be shown says why in two rows, and only a link that may still get its code waits for it") { expect in
        // Arrange
        let statuses: [String?] = ["missing", "not-a-file", "unread", "too-large", "empty", "binary", "not-utf8", nil, "a-status-of-a-later-dw"]
        // Act
        let rows = statuses.map { CodePreviewNotice.first(status: $0) }
        let waits = statuses.map { CodePreviewNotice.mayArrive(status: $0) }
        // Assert
        expect.equal(rows, [
            "このコミットに、このファイルはありません",
            "このリンクが指しているのはファイルではありません",
            "コードを読み込めませんでした（手元のクローンにも GitHub にも見つかりません）",
            "ファイルが大きいため表示しません（1 MB 超）",
            "このファイルは空です",
            "テキストとして読めないファイルのため表示しません",
            "テキストとして読めないファイルのため表示しません",
            "このリンクのコードは、まだ取り込まれていません",
            "コードを読み込めませんでした（手元のクローンにも GitHub にも見つかりません）",
        ], "first rows")
        expect.equal(CodePreviewNotice.second, "リンクをクリックすると GitHub で開きます", "second row")
        expect.equal(CodePreviewNotice.pastEnd(fileLines: 581), "この行はファイルにありません（全 581 行）", "row over code whose linked lines are past the end")
        expect.equal(waits, [false, false, true, false, false, false, false, true, false], "notices that wait for the code")
    }

    // Value: protects=the rows a preview opens on are counted as its page cuts them: at each line feed, a last
    //   line without one counts, Windows line ends count once;
    //   fails_when=lines are counted as Swift characters or by components(separatedBy:), so a file with a final
    //   line break has one row too many and the last linked rows are off by one;
    //   no_claim=that the page cuts rows the same way (packages/codepreview tests rowsHtml with the same texts)
    report.test("U33", "a file's rows are counted at its line feeds, and a last line without one counts") { expect in
        // Arrange
        let texts = ["a\nb\n", "a\nb", "a\r\nb\r\n", "a\n\n", "\n", "a", ""]
        // Act
        let counts = texts.map(codeLineCount)
        // Assert
        expect.equal(counts, [2, 2, 2, 2, 1, 1, 1], "rows")
    }
}

/// U34 to U45: when the unpinned preview shows and when it closes.
func codePreviewHoverTests(_ report: TestReport) {
    let onBoardLink = CGPoint(x: 1190, y: 609)
    let onParserLink = CGPoint(x: 1180, y: 409)
    let onThePreview = CGPoint(x: 600, y: 400)
    let onEmptyDesktop = CGPoint(x: 120, y: 60)

    // Value: protects=B1's time: the preview is asked for 0.30 s after the pointer came to a code link, with the
    //   link's place on screen, and not at 0.27 s;
    //   fails_when=the dwell is compared in floating point (100.3 − 100 is just under 0.3: one tick late) or is
    //   counted from another moment than the arrival;
    //   no_claim=when the preview is on screen (its page must draw first: hud-preview-check W, and D2 on video)
    report.test("U34", "a code preview shows once the pointer has been on a code link for 0.3 seconds, and not a tick earlier") { expect in
        // Arrange
        var hover = CodePreviewHover()
        // Act
        let atArrival = hover.step(now: 100.0, point: onBoardLink, link: (boardLink, boardAnchor), unpinned: nil, pinned: [])
        let justBefore = hover.step(now: 100.27, point: onBoardLink, link: (boardLink, boardAnchor), unpinned: nil, pinned: [])
        let atDwell = hover.step(now: 100.3, point: onBoardLink, link: (boardLink, boardAnchor), unpinned: nil, pinned: [])
        // Assert
        expect.equal(atArrival, .none, "at arrival")
        expect.equal(justBefore, .none, "0.27 s after arrival")
        expect.equal(atDwell, .show(boardLink, anchor: CGRect(x: 1100, y: 600, width: 180, height: 18)), "0.30 s after arrival")
    }

    // Value: protects=a pointer that only crosses a code link on its way shows nothing, however long it then
    //   rests elsewhere;
    //   fails_when=the wait is not dropped when the pointer leaves the link, so a preview pops up 0.3 s after a
    //   link was crossed;
    //   no_claim=how fast the page reports that the pointer left (the page's own test, packages/codepreview)
    report.test("U35", "a pointer that only crosses a code link shows no preview") { expect in
        // Arrange
        var hover = CodePreviewHover()
        let pastTheLink = CGPoint(x: 1400, y: 609)
        // Act
        let steps = [
            hover.step(now: 100.0, point: onBoardLink, link: (boardLink, boardAnchor), unpinned: nil, pinned: []),
            hover.step(now: 100.2, point: CGPoint(x: 1260, y: 609), link: (boardLink, boardAnchor), unpinned: nil, pinned: []),
            hover.step(now: 100.23, point: pastTheLink, link: nil, unpinned: nil, pinned: []),
            hover.step(now: 100.3, point: pastTheLink, link: nil, unpinned: nil, pinned: []),
            hover.step(now: 101.0, point: pastTheLink, link: nil, unpinned: nil, pinned: []),
        ]
        // Assert
        expect.equal(steps, [.none, .none, .none, .none, .none], "what each tick asked for")
    }

    // Value: protects=moving from one code link to the next starts the 0.3 s over: the second link's preview shows
    //   0.3 s after the pointer came to it;
    //   fails_when=the wait is kept across links, so the second link's code flashes up the moment it is touched;
    //   no_claim=the place the preview takes (U55 to U63)
    report.test("U36", "the wait starts over when the pointer moves to another code link") { expect in
        // Arrange
        var hover = CodePreviewHover()
        // Act
        let steps = [
            hover.step(now: 100.0, point: onBoardLink, link: (boardLink, boardAnchor), unpinned: nil, pinned: []),
            hover.step(now: 100.2, point: onBoardLink, link: (boardLink, boardAnchor), unpinned: nil, pinned: []),
            hover.step(now: 100.21, point: onParserLink, link: (parserLink, parserAnchor), unpinned: nil, pinned: []),
            hover.step(now: 100.3, point: onParserLink, link: (parserLink, parserAnchor), unpinned: nil, pinned: []),
            hover.step(now: 100.5, point: onParserLink, link: (parserLink, parserAnchor), unpinned: nil, pinned: []),
            hover.step(now: 100.51, point: onParserLink, link: (parserLink, parserAnchor), unpinned: nil, pinned: []),
        ]
        // Assert
        expect.equal(steps, [.none, .none, .none, .none, .none, .show(parserLink, anchor: CGRect(x: 1100, y: 400, width: 160, height: 18))],
                     "what each tick asked for")
    }

    // Value: protects=C5: a rest on a link whose file and lines a preview already shows, pinned or not, opens no
    //   second copy;
    //   fails_when=only the unpinned preview is compared, so a pinned file is shown twice, or the unpinned
    //   preview is drawn again every 0.3 s while the pointer rests on its link;
    //   no_claim=that the previews hand over what they show (hud-preview-check W for C5)
    report.test("U37", "resting on a link whose code a preview already shows opens no second copy") { expect in
        // Arrange
        var overTheUnpinned = CodePreviewHover(), overAPinned = CodePreviewHover()
        // Act
        let unpinnedShowsIt = [100.0, 100.3, 101.0].map {
            overTheUnpinned.step(now: $0, point: onBoardLink, link: (boardLink, boardAnchor), unpinned: (boardFrame, boardLink), pinned: [])
        }
        let pinnedShowsIt = [100.0, 100.3, 101.0].map {
            overAPinned.step(now: $0, point: onBoardLink, link: (boardLink, boardAnchor), unpinned: nil, pinned: [parserLink, boardLink])
        }
        // Assert
        expect.equal(unpinnedShowsIt, [.none, .none, .none], "the unpinned preview shows the link")
        expect.equal(pinnedShowsIt, [.none, .none, .none], "a pinned preview shows the link")
    }

    // Value: protects=the same file with other lines is another preview: with lines 289 to 307 pinned, a rest on
    //   a link to lines 12 to 20 of that file shows them;
    //   fails_when=previews are compared by file only, so the second link of a table of links to one file never
    //   shows its lines;
    //   no_claim=which rows the new preview opens on (U46)
    report.test("U38", "a link to other lines of a file that is already pinned shows its own preview") { expect in
        // Arrange
        var hover = CodePreviewHover()
        let otherLines = CodeLink(owner: "acme", repo: "shop", ref: commit, path: "src/board/Board.tsx", lines: 12...20)
        // Act
        _ = hover.step(now: 100.0, point: onBoardLink, link: (otherLines, boardAnchor), unpinned: nil, pinned: [boardLink])
        let atDwell = hover.step(now: 100.3, point: onBoardLink, link: (otherLines, boardAnchor), unpinned: nil, pinned: [boardLink])
        // Assert
        expect.equal(atDwell, .show(otherLines, anchor: CGRect(x: 1100, y: 600, width: 180, height: 18)), "0.30 s after arrival")
    }

    // Value: protects=B4, first half: for 10 s with the pointer resting on the link, and for 10 s with it resting
    //   on the preview, a tick every 0.03 s never closes the preview;
    //   fails_when=the rest is counted while the pointer is on the link or on the preview, so the code goes away
    //   while it is being read;
    //   no_claim=that the preview's frame handed over is where its window is (hud-preview-check W)
    report.test("U39", "the preview stays for as long as the pointer rests on its link or on the preview itself") { expect in
        // Arrange
        var onTheLink = CodePreviewHover(), onThePanel = CodePreviewHover()
        var asked: [CodePreviewStep] = []
        // Act: 334 ticks, 0.03 s apart, are 10 s
        for tick in 0...334 {
            let now = 100.0 + Double(tick) * 0.03
            asked.append(onTheLink.step(now: now, point: onBoardLink, link: (boardLink, boardAnchor), unpinned: (boardFrame, boardLink), pinned: []))
            asked.append(onThePanel.step(now: now, point: onThePreview, link: nil, unpinned: (boardFrame, boardLink), pinned: []))
        }
        // Assert
        expect.equal(asked.filter { $0 != .none }, [], "what the ticks asked for other than nothing")
    }

    // Value: protects=B4, second half: off the link and off the preview, a pointer that keeps moving (3 pt a tick
    //   for 3 s, on its way to the preview or anywhere) closes nothing;
    //   fails_when=the preview closes 0.4 s after the pointer left the link, whether or not it rests: the reader
    //   could then never reach a preview that is further than 0.4 s away;
    //   no_claim=a pointer that drifts under 1 pt a tick, which counts as resting (stillDistance)
    report.test("U40", "the preview stays while the pointer is on its way, off the link and off the preview") { expect in
        // Arrange
        var hover = CodePreviewHover()
        var asked: [CodePreviewStep] = []
        // Act: over the explainer, from x 1100 to x 1400, never inside the preview (x 272 to 992)
        for tick in 0...100 {
            let point = CGPoint(x: 1100 + Double(tick) * 3, y: 900)
            asked.append(hover.step(now: 100.0 + Double(tick) * 0.03, point: point, link: nil, unpinned: (boardFrame, boardLink), pinned: []))
        }
        // Assert
        expect.equal(asked.filter { $0 != .none }, [], "what the ticks asked for other than nothing")
    }

    // Value: protects=B4, third part: the preview closes 0.40 s after the pointer came to rest off the link and
    //   off the preview, not at 0.37 s, and a tremble of half a point does not start the rest over;
    //   fails_when=the rest is counted from when the pointer left the link (it closes too early after a long
    //   move), or any sub-point jitter of a hand on a trackpad keeps the preview open for ever;
    //   no_claim=the time on the real clock, which adds up to one tick (0.03 s): D2 reads it from video
    report.test("U41", "the preview closes 0.4 seconds after the pointer came to rest away from the link and the preview") { expect in
        // Arrange
        var hover = CodePreviewHover()
        _ = hover.step(now: 99.97, point: onBoardLink, link: (boardLink, boardAnchor), unpinned: (boardFrame, boardLink), pinned: [])
        // Act
        let steps = [
            hover.step(now: 100.0, point: onEmptyDesktop, link: nil, unpinned: (boardFrame, boardLink), pinned: []),
            hover.step(now: 100.2, point: CGPoint(x: 120.5, y: 60), link: nil, unpinned: (boardFrame, boardLink), pinned: []),
            hover.step(now: 100.37, point: CGPoint(x: 120.5, y: 60), link: nil, unpinned: (boardFrame, boardLink), pinned: []),
            hover.step(now: 100.4, point: CGPoint(x: 120.5, y: 60), link: nil, unpinned: (boardFrame, boardLink), pinned: []),
        ]
        // Assert
        expect.equal(steps, [.none, .none, .none, .closeUnpinned], "what each tick asked for")
    }

    // Value: protects=a move starts the rest over: after 0.3 s at one place and a move, the preview closes 0.4 s
    //   after the pointer stopped at the new place;
    //   fails_when=the rest keeps counting across a move, so a reader who pauses on the way to the preview loses it;
    //   no_claim=moves of under 1 pt (U41)
    report.test("U42", "moving the pointer starts the 0.4 seconds over") { expect in
        // Arrange
        var hover = CodePreviewHover()
        let further = CGPoint(x: 220, y: 160)
        // Act
        let steps = [
            hover.step(now: 100.0, point: onEmptyDesktop, link: nil, unpinned: (boardFrame, boardLink), pinned: []),
            hover.step(now: 100.3, point: onEmptyDesktop, link: nil, unpinned: (boardFrame, boardLink), pinned: []),
            hover.step(now: 100.33, point: further, link: nil, unpinned: (boardFrame, boardLink), pinned: []),
            hover.step(now: 100.7, point: further, link: nil, unpinned: (boardFrame, boardLink), pinned: []),
            hover.step(now: 100.73, point: further, link: nil, unpinned: (boardFrame, boardLink), pinned: []),
        ]
        // Assert
        expect.equal(steps, [.none, .none, .none, .none, .closeUnpinned], "what each tick asked for")
    }

    // Value: protects=B5's other half: a preview the reader closed (a click on the link, ✕) does not come back
    //   under a pointer that never left the link; leaving and coming back shows it again after 0.3 s;
    //   fails_when=the dwell fires again at the next tick, so a click on a link opens GitHub and the preview
    //   pops up again over the browser that came forward;
    //   no_claim=that a mouse-down closes the preview (the OutsideClickWatcher: hud-preview-check W for B5)
    report.test("U43", "a preview the reader closed does not come back until the pointer has left its link and returned") { expect in
        // Arrange
        var hover = CodePreviewHover()
        let offTheLink = CGPoint(x: 1400, y: 609)
        _ = hover.step(now: 100.0, point: onBoardLink, link: (boardLink, boardAnchor), unpinned: nil, pinned: [])
        let shown = hover.step(now: 100.3, point: onBoardLink, link: (boardLink, boardAnchor), unpinned: nil, pinned: [])
        _ = hover.step(now: 100.6, point: onBoardLink, link: (boardLink, boardAnchor), unpinned: (boardFrame, boardLink), pinned: [])
        // Act: the reader closes it at 100.8 and the pointer stays on the link; later it leaves and comes back
        let afterClosing = [100.9, 101.5, 103.0].map {
            hover.step(now: $0, point: onBoardLink, link: (boardLink, boardAnchor), unpinned: nil, pinned: [])
        }
        _ = hover.step(now: 104.0, point: offTheLink, link: nil, unpinned: nil, pinned: [])
        let back = hover.step(now: 104.5, point: onBoardLink, link: (boardLink, boardAnchor), unpinned: nil, pinned: [])
        let backAndWaited = hover.step(now: 104.8, point: onBoardLink, link: (boardLink, boardAnchor), unpinned: nil, pinned: [])
        // Assert
        expect.equal(shown, .show(boardLink, anchor: CGRect(x: 1100, y: 600, width: 180, height: 18)), "first rest")
        expect.equal(afterClosing, [.none, .none, .none], "after the reader closed it, the pointer still on the link")
        expect.equal(back, .none, "back on the link")
        expect.equal(backAndWaited, .show(boardLink, anchor: CGRect(x: 1100, y: 600, width: 180, height: 18)), "0.30 s after coming back")
    }

    // Value: protects=B6: with one preview open, 0.3 s on a second code link asks for that link in the same
    //   preview, before the first one would have closed (0.4 s);
    //   fails_when=the open preview is closed first and a new one opens, or the second link waits for the first
    //   preview to go;
    //   no_claim=that the panel is reused and moved (hud-preview-check W for B6)
    report.test("U44", "resting on a second code link shows that link in place of the first") { expect in
        // Arrange
        var hover = CodePreviewHover()
        _ = hover.step(now: 99.97, point: onBoardLink, link: (boardLink, boardAnchor), unpinned: (boardFrame, boardLink), pinned: [])
        // Act
        let steps = [100.0, 100.15, 100.27, 100.3].map {
            hover.step(now: $0, point: onParserLink, link: (parserLink, parserAnchor), unpinned: (boardFrame, boardLink), pinned: [])
        }
        // Assert
        expect.equal(steps, [.none, .none, .none, .show(parserLink, anchor: CGRect(x: 1100, y: 400, width: 160, height: 18))], "what each tick asked for")
    }

    // Value: protects=a preview that was asked for and is not on screen yet (its page is still drawing) is not
    //   closed while the pointer rests on its link, and no second request is made for it;
    //   fails_when=a preview without a frame on screen counts as "the pointer is on neither", so slow pages
    //   close before they show;
    //   no_claim=how long a page takes to draw (measured on the scratch HUD)
    report.test("U45", "a preview that is still drawing is neither asked for twice nor closed while the pointer rests on its link") { expect in
        // Arrange
        var hover = CodePreviewHover()
        _ = hover.step(now: 100.0, point: onBoardLink, link: (boardLink, boardAnchor), unpinned: nil, pinned: [])
        _ = hover.step(now: 100.3, point: onBoardLink, link: (boardLink, boardAnchor), unpinned: nil, pinned: [])
        // Act: its frame is not known yet
        let steps = [100.33, 100.6, 101.2].map {
            hover.step(now: $0, point: onBoardLink, link: (boardLink, boardAnchor), unpinned: (CGRect.null, boardLink), pinned: [])
        }
        // Assert
        expect.equal(steps, [.none, .none, .none], "what each tick asked for")
    }
}

/// U46 to U49: the rows a preview opens on and the rows it marks.
func codePreviewRowTests(_ report: TestReport) {
    // Value: protects=B2: a link to lines 289 to 307 of a 581-line file opens on rows 286 to 310 with rows 289 to
    //   307 marked;
    //   fails_when=the context is not three rows on either side, or the marked rows include the context;
    //   no_claim=that the page puts row 286 at the top (hud-preview-check W for B2)
    report.test("U46", "a preview opens on the linked lines with three rows before and after, and marks the linked lines") { expect in
        // Arrange
        let lines: ClosedRange<Int>? = 289...307
        // Act
        let rows = codePreviewRows(lines: lines, fileLines: 581)
        let marked = codePreviewMarked(lines: lines, fileLines: 581)
        // Assert
        expect.equal(rows, 286...310, "rows it opens on")
        expect.equal(marked, 289...307, "rows marked")
    }

    // Value: protects=at the start and at the end of a file the rows stop at the file's first and last row, and
    //   a link to the very last row opens on it with its three rows before, marked;
    //   fails_when=row 0 or a row past the end is asked of the page (an empty band under the last line), or the
    //   last row of a file is taken for a line past its end (the note "この行はファイルにありません" on a line that is there);
    //   no_claim=files of more than Int.max lines
    report.test("U47", "near the start or the end of a file the preview stops at the file's first and last row") { expect in
        // Arrange
        let atTheStart: ClosedRange<Int>? = 2...3, atTheEnd: ClosedRange<Int>? = 579...581, oneLineFile: ClosedRange<Int>? = 1...1
        let theLastRow: ClosedRange<Int>? = 581...581
        // Act
        let rows = [codePreviewRows(lines: atTheStart, fileLines: 581), codePreviewRows(lines: atTheEnd, fileLines: 581),
                    codePreviewRows(lines: oneLineFile, fileLines: 1), codePreviewRows(lines: theLastRow, fileLines: 581)]
        let markedLastRow = codePreviewMarked(lines: theLastRow, fileLines: 581)
        // Assert
        expect.equal(rows, [1...6, 576...581, 1...1, 578...581], "rows it opens on")
        expect.equal(markedLastRow, 581...581, "rows marked for a link to the last row")
    }

    // Value: protects=a link without lines opens on the file's first 20 rows (all of a shorter file) and marks none;
    //   fails_when=a link without lines shows nothing, or a 2-line file gets a preview 20 rows tall;
    //   no_claim=the preview's height (U50)
    report.test("U48", "a link that names no lines opens on the first 20 rows of the file, or on all of a shorter file") { expect in
        // Arrange
        let none: ClosedRange<Int>? = nil
        // Act
        let rows = [codePreviewRows(lines: none, fileLines: 581), codePreviewRows(lines: none, fileLines: 2)]
        let marked = codePreviewMarked(lines: none, fileLines: 581)
        // Assert
        expect.equal(rows, [1...20, 1...2], "rows it opens on")
        expect.equal(marked, nil, "rows marked")
    }

    // Value: protects=lines past the end of the file open on the file's last 7 rows with nothing marked, and a
    //   range that starts inside the file marks only the rows that exist;
    //   fails_when=a stale link (the file got shorter) opens an empty preview or marks rows that are not there;
    //   no_claim=the row that says so over the code (U32 for its text, the panel for showing it)
    report.test("U49", "lines past the end of a file open on its last rows and mark nothing that is not there") { expect in
        // Arrange
        let pastTheEnd: ClosedRange<Int>? = 600...620, overTheEnd: ClosedRange<Int>? = 580...600, inATwoLineFile: ClosedRange<Int>? = 10...10
        // Act
        let rows = [codePreviewRows(lines: pastTheEnd, fileLines: 581), codePreviewRows(lines: overTheEnd, fileLines: 581),
                    codePreviewRows(lines: inATwoLineFile, fileLines: 2)]
        let marked = [codePreviewMarked(lines: pastTheEnd, fileLines: 581), codePreviewMarked(lines: overTheEnd, fileLines: 581),
                      codePreviewMarked(lines: inATwoLineFile, fileLines: 2)]
        // Assert
        expect.equal(rows, [575...581, 577...581, 1...2], "rows it opens on")
        expect.equal(marked, [nil, 580...581, nil], "rows marked")
    }
}

/// U50 to U54: how large a preview is and which side of the explainer it takes.
func codePreviewSizeTests(_ report: TestReport) {
    // Value: protects=a preview is as tall as its rows: 32 pt of header, 20 pt a row and 12 pt around them
    //   (25 rows: 544 pt, 7 rows: 184 pt), and 720 pt wide where there is room;
    //   fails_when=the header or the page's paddings are left out, so the last row is cut or a band is left under it;
    //   no_claim=that the page's rows are 20 px (packages/codepreview and hud-preview-check W for B2)
    report.test("U50", "a preview is as tall as the rows it opens on") { expect in
        // Arrange
        let room: CGFloat = 982
        // Act
        let sizes = [codePreviewSize(rows: 25, zoom: 1, visible: screen, room: room), codePreviewSize(rows: 7, zoom: 1, visible: screen, room: room)]
        // Assert
        expect.equal(sizes, [CGSize(width: 720, height: 544), CGSize(width: 720, height: 184)], "sizes")
    }

    // Value: protects=a long range takes at most 0.62 of the screen's visible height (668.98 pt of 1079) and
    //   scrolls for the rest;
    //   fails_when=a link to 200 lines opens a preview taller than the screen;
    //   no_claim=that the page scrolls (hud-preview-check W for B2)
    report.test("U51", "a preview of many lines is at most 0.62 of the screen's height") { expect in
        // Arrange
        let rows = 200
        // Act
        let size = codePreviewSize(rows: rows, zoom: 1, visible: screen, room: 982)
        // Assert
        expect.near(Double(size.height), 668.98, within: 0.001, "height")
        expect.equal(size.width, 720, "width")
    }

    // Value: protects=the width follows the room beside the explainer between 360 and 720 pt;
    //   fails_when=a preview is wider than its room (it runs under the explainer) or narrower than 360 pt
    //   (code lines are unreadable);
    //   no_claim=the place (U55 to U63)
    report.test("U52", "a preview is as wide as the room beside the explainer, at most 720 points and never under 360") { expect in
        // Arrange
        let rooms: [CGFloat] = [300, 500, 2000]
        // Act
        let widths = rooms.map { codePreviewSize(rows: 7, zoom: 1, visible: screen, room: $0).width }
        // Assert
        expect.equal(widths, [360, 500, 720], "widths")
    }

    // Value: protects=a one-line link is still 3 rows tall (104 pt), a notice is exactly its 2 rows (84 pt), and
    //   with the reading surfaces zoomed to 150% rows and paddings grow with the page (7 rows: 260 pt) while the
    //   header stays 32 pt;
    //   fails_when=the paddings are not zoomed (a band of 6 pt is cut from the last row at 150%), or a notice
    //   gets an empty third row;
    //   no_claim=the zoom the web view applies (hud-preview-check W reads the page's own geometry)
    report.test("U53", "a preview is at least 3 rows tall, a notice is its 2 rows, and both grow with the text size") { expect in
        // Arrange
        let room: CGFloat = 982
        // Act
        let oneLine = codePreviewSize(rows: 1, zoom: 1, visible: screen, room: room)
        let notice = codePreviewSize(rows: 2, zoom: 1, visible: screen, room: room, minRows: 2)
        let zoomed = codePreviewSize(rows: 7, zoom: 1.5, visible: screen, room: room)
        let firstLinkedRow = [codePreviewRowOffset(rowsAbove: 3, zoom: 1), codePreviewRowOffset(rowsAbove: 3, zoom: 1.5), codePreviewRowOffset(rowsAbove: 0, zoom: 1)]
        // Assert
        expect.equal(oneLine.height, 104, "height for one linked line")
        expect.equal(notice.height, 84, "height of a notice")
        expect.equal(zoomed.height, 260, "height of 7 rows at 150%")
        expect.equal(firstLinkedRow, [108, 146, 48], "distance from the preview's top to the middle of its fourth row, the same at 150%, and of its first row")
    }

    // Value: protects="outside the explainer as far as possible": the side with more room is taken when it holds
    //   the narrowest preview (360 pt and 10 pt on either side of it: 380 pt is enough, to the point), a tie goes
    //   to the left, and with no such side the preview may be as wide as the explainer less 20 pt;
    //   fails_when=the preview takes the narrower side, or lies over the explainer although a side has room;
    //   no_claim=the visible frame of a second screen (the panel hands over the explainer's own screen)
    report.test("U54", "a preview takes the side of the explainer with more room, the left one when both are equal, and neither when both are too narrow") { expect in
        // Arrange
        let onTheRight = explainer
        let onTheLeft = CGRect(x: 0, y: 0, width: 726, height: 1079)
        let inTheMiddle = CGRect(x: 501, y: 0, width: 726, height: 1079)
        let wide = CGRect(x: 300, y: 0, width: 1128, height: 1079)
        let wholeScreen = screen
        let leavingJust380 = CGRect(x: 380, y: 0, width: 1248, height: 1079)
        // Act
        let found = [onTheRight, onTheLeft, inTheMiddle, wide, wholeScreen, leavingJust380].map { codePreviewRoom(explainer: $0, visible: screen) }
        // Assert
        expect.equal(found.map(\.side), [.left, .right, .left, nil, nil, .left], "sides")
        expect.equal(found.map(\.room), [982, 982, 481, 1108, 1708, 360], "room")
    }
}

/// U55 to U63: where a preview sits.
func codePreviewFrameTests(_ report: TestReport) {
    /// 7 rows: a link to one line.
    let small = CGSize(width: 720, height: 184)
    /// 25 rows: `boardLink`.
    let large = CGSize(width: 720, height: 544)
    /// The middle of the fourth row from the top: the first linked row, three rows of context above it.
    let offset: CGFloat = 108
    let threeRows: CGFloat = 104

    // Value: protects=B1: with the explainer in its default frame the preview lies left of it, 10 pt from its
    //   edge, wholly outside it and inside the screen, its first linked row level with the link;
    //   fails_when=the preview covers the page being read, or opens at a fixed height so the eye must search for
    //   the linked lines;
    //   no_claim=that the window is put at this frame (hud-preview-check W for B1)
    report.test("U55", "beside an explainer on the right of the screen, the preview sits on its left with the first linked row level with the link") { expect in
        // Arrange
        let link = boardAnchor
        // Act
        let frame = codePreviewFrame(size: large, link: link, firstLinkedRowOffset: offset, explainer: explainer, visible: screen, taken: [], minHeight: threeRows)
        // Assert
        expect.equal(frame, CGRect(x: 272, y: 173, width: 720, height: 544), "frame")
        expect.equal(frame.maxY - offset, 609, "height of the first linked row's middle on screen (the link's middle is 609)")
        expect.isTrue(!frame.intersects(explainer), found: "a frame that meets the explainer: \(frame)", expected: "none of it over the explainer")
    }

    // Value: protects=an explainer the reader moved to the left of the screen gets its previews on the right, 10 pt
    //   from its edge;
    //   fails_when=the side is fixed to the left, so the preview covers the explainer or leaves the screen;
    //   no_claim=an explainer in the middle (U54 and U63)
    report.test("U56", "beside an explainer on the left of the screen, the preview sits on its right") { expect in
        // Arrange
        let onTheLeft = CGRect(x: 0, y: 0, width: 726, height: 1079)
        let link = CGRect(x: 100, y: 600, width: 180, height: 18)
        // Act
        let frame = codePreviewFrame(size: large, link: link, firstLinkedRowOffset: offset, explainer: onTheLeft, visible: screen, taken: [], minHeight: threeRows)
        // Assert
        expect.equal(frame, CGRect(x: 736, y: 173, width: 720, height: 544), "frame")
    }

    // Value: protects=a link near the top or the bottom of the screen keeps its preview on screen, 10 pt from the edge;
    //   fails_when=the preview follows the link past the menu bar or the bottom edge, where its header or its
    //   last rows cannot be reached;
    //   no_claim=the Dock's place (the visible frame handed over leaves it out)
    report.test("U57", "a preview for a link near the top or the bottom of the screen stays on the screen") { expect in
        // Arrange
        let nearTheTop = CGRect(x: 1100, y: 1040, width: 180, height: 18)
        let nearTheBottom = CGRect(x: 1100, y: 100, width: 180, height: 18)
        // Act
        let frames = [nearTheTop, nearTheBottom].map {
            codePreviewFrame(size: large, link: $0, firstLinkedRowOffset: offset, explainer: explainer, visible: screen, taken: [], minHeight: threeRows)
        }
        // Assert
        expect.equal(frames, [CGRect(x: 272, y: 525, width: 720, height: 544), CGRect(x: 272, y: 10, width: 720, height: 544)], "frames")
    }

    // Value: protects=C2: with one preview pinned where the new one would open, the new one opens 10 pt under it
    //   and meets it nowhere, also when the space over the pinned one is free too;
    //   fails_when=the second preview opens on top of the pinned one, hiding the code that was pinned to compare,
    //   or goes over it one time and under it the next;
    //   no_claim=previews the reader dragged over each other afterwards
    report.test("U58", "a second preview opens under a pinned one that is in its way") { expect in
        // Arrange
        let pinned = CGRect(x: 272, y: 500, width: 720, height: 400)
        let lowPinned = CGRect(x: 272, y: 500, width: 720, height: 150)
        // Act
        let frame = codePreviewFrame(size: small, link: boardAnchor, firstLinkedRowOffset: offset, explainer: explainer, visible: screen, taken: [pinned], minHeight: threeRows)
        let withRoomOverIt = codePreviewFrame(size: small, link: boardAnchor, firstLinkedRowOffset: offset, explainer: explainer, visible: screen, taken: [lowPinned], minHeight: threeRows)
        // Assert
        expect.equal(frame, CGRect(x: 272, y: 306, width: 720, height: 184), "frame")
        expect.isTrue(!frame.intersects(pinned), found: "a frame that meets the pinned preview: \(frame)", expected: "clear of it")
        expect.equal(withRoomOverIt, CGRect(x: 272, y: 306, width: 720, height: 184), "frame when the space over the pinned preview is free too")
    }

    // Value: protects=with no room under the pinned preview, the new one opens 10 pt over it;
    //   fails_when=the new preview is pushed off the bottom of the screen, or gives up and covers the pinned one
    //   although the space over it is free;
    //   no_claim=a screen too low for both (U60)
    report.test("U59", "a second preview opens over a pinned one when there is no room under it") { expect in
        // Arrange
        let pinned = boardFrame
        // Act
        let frame = codePreviewFrame(size: small, link: boardAnchor, firstLinkedRowOffset: offset, explainer: explainer, visible: screen, taken: [pinned], minHeight: threeRows)
        // Assert
        expect.equal(frame, CGRect(x: 272, y: 727, width: 720, height: 184), "frame")
        expect.isTrue(!frame.intersects(pinned), found: "a frame that meets the pinned preview: \(frame)", expected: "clear of it")
    }

    // Value: protects=with three pinned previews filling the side from top to bottom and no second column on a
    //   1728 pt screen, the new preview opens where it would have opened alone, in front of them;
    //   fails_when=the search for a free place loops, or puts the preview off the screen;
    //   no_claim=which preview is in front (the window server's order: the panel is ordered front when shown)
    report.test("U60", "with pinned previews filling the side of the explainer, a new one opens in front of them, level with its link") { expect in
        // Arrange
        let pinned = [CGRect(x: 272, y: 500, width: 720, height: 400), CGRect(x: 272, y: 300, width: 720, height: 190),
                      CGRect(x: 272, y: 100, width: 720, height: 190)]
        // Act
        let frame = codePreviewFrame(size: small, link: boardAnchor, firstLinkedRowOffset: offset, explainer: explainer, visible: screen, taken: pinned, minHeight: threeRows)
        // Assert
        expect.equal(frame, CGRect(x: 272, y: 533, width: 720, height: 184), "frame")
    }

    // Value: protects=on a wide screen (2560 pt) with the column beside the explainer filled, the new preview
    //   takes the next column, 10 pt further from the explainer than the first, level with its link;
    //   fails_when=the next column is never tried, so wide screens stack previews on top of each other, or it is
    //   taken although a pinned preview stands there;
    //   no_claim=a third column (not tried: five previews at most are on screen)
    report.test("U61", "on a wide screen a new preview takes the next column when the first is full") { expect in
        // Arrange
        let wideScreen = CGRect(x: 0, y: 0, width: 2560, height: 1400)
        let wideExplainer = CGRect(x: 1800, y: 0, width: 760, height: 1400)
        let link = CGRect(x: 1900, y: 700, width: 180, height: 18)
        let pinned = [CGRect(x: 1070, y: 10, width: 720, height: 680), CGRect(x: 1070, y: 700, width: 720, height: 690)]
        // Act
        let frame = codePreviewFrame(size: small, link: link, firstLinkedRowOffset: offset, explainer: wideExplainer, visible: wideScreen, taken: pinned, minHeight: threeRows)
        let inTheNextColumn = CGRect(x: 340, y: 600, width: 720, height: 300)
        let withBothTaken = codePreviewFrame(size: small, link: link, firstLinkedRowOffset: offset, explainer: wideExplainer, visible: wideScreen,
                                             taken: pinned + [inTheNextColumn], minHeight: threeRows)
        // Assert
        expect.equal(frame, CGRect(x: 340, y: 633, width: 720, height: 184), "frame")
        expect.equal(withBothTaken, CGRect(x: 1070, y: 633, width: 720, height: 184), "frame when a pinned preview stands in the next column too: in front of the first column")
    }

    // Value: protects=B8: with the explainer as wide as the screen the preview lies over it, under the row of the
    //   link when all of it fits there (a link at the top), over the row when it fits there (a link at the
    //   bottom), and cut to the roomier side when it fits on neither (a link in the middle): never over the row
    //   of the link itself;
    //   fails_when=the preview covers the link the pointer rests on (the pointer is then on the preview and
    //   the link can no longer be clicked), is taller than the room on its side of the row, or a preview that
    //   fits on both sides goes over the row (it then hides the lines the reader has just read);
    //   no_claim=an explainer that is not on the screen's left edge (popupFrame lines the preview up with the
    //   explainer's left edge plus 10 pt)
    report.test("U62", "when no side of the explainer has room, the preview lies over it, under or over the row of the link and never on it") { expect in
        // Arrange
        let atTheTop = CGRect(x: 700, y: 1000, width: 180, height: 18)
        let inTheMiddle = CGRect(x: 700, y: 540, width: 180, height: 18)
        let atTheBottom = CGRect(x: 700, y: 60, width: 180, height: 18)
        // Act
        let frames = [atTheTop, inTheMiddle, atTheBottom].map {
            codePreviewFrame(size: large, link: $0, firstLinkedRowOffset: offset, explainer: screen, visible: screen, taken: [], minHeight: threeRows)
        }
        let rows = [atTheTop, inTheMiddle, atTheBottom].map { CGRect(x: 0, y: $0.minY, width: 1728, height: $0.height) }
        let smallInTheMiddle = codePreviewFrame(size: small, link: inTheMiddle, firstLinkedRowOffset: offset, explainer: screen, visible: screen, taken: [], minHeight: threeRows)
        // Assert
        expect.equal(smallInTheMiddle, CGRect(x: 10, y: 350, width: 720, height: 184), "frame of a preview that fits on both sides of the row: under it")
        expect.equal(frames, [CGRect(x: 10, y: 450, width: 720, height: 544), CGRect(x: 10, y: 8, width: 720, height: 526),
                              CGRect(x: 10, y: 84, width: 720, height: 544)], "frames")
        expect.equal(zip(frames, rows).map { $0.intersects($1) }, [false, false, false], "frames that meet the row of their link")
    }

    // Value: protects=an explainer in the middle of the screen with 481 pt on either side gets its preview on the
    //   left, 481 pt wide at most and 10 pt from the explainer and from the screen's edge;
    //   fails_when=the preview is sized for one side and placed on the other, or the 10 pt on either side of it
    //   are counted once;
    //   no_claim=sides narrower than 360 pt (U54 and U62)
    report.test("U63", "beside an explainer in the middle of the screen, the preview fits between the explainer and the screen's edge") { expect in
        // Arrange
        let inTheMiddle = CGRect(x: 501, y: 0, width: 726, height: 1079)
        let link = CGRect(x: 600, y: 600, width: 180, height: 18)
        // Act
        let found = codePreviewRoom(explainer: inTheMiddle, visible: screen)
        let size = codePreviewSize(rows: 7, zoom: 1, visible: screen, room: found.room)
        let frame = codePreviewFrame(size: size, link: link, firstLinkedRowOffset: offset, explainer: inTheMiddle, visible: screen, taken: [], minHeight: threeRows)
        // Assert
        expect.equal(frame, CGRect(x: 10, y: 533, width: 481, height: 184), "frame")
    }

    // Value: protects=a preview the reader pinned keeps its header where they put it when its rows change height
    //   (a notice 84 pt high whose code arrived, the zoom changed), and stays on the screen;
    //   fails_when=it grows upwards from its bottom edge, jumps back beside the explainer, or ends partly off the
    //   screen;
    //   no_claim=which previews are resized and when (CodePreviews, checked on a real HUD by hud-preview-check)
    report.test("U64", "a pinned preview whose height changes keeps its top-left corner and stays on the screen") { expect in
        // Arrange
        let notice = CGRect(x: 272, y: 600, width: 720, height: 84)
        let lowOnTheScreen = CGRect(x: 272, y: 173, width: 720, height: 84)
        let nearTheRightEdge = CGRect(x: 1200, y: 600, width: 360, height: 84)
        // Act
        let grown = codePreviewResized(notice, to: CGSize(width: 720, height: 184), visible: screen)
        let movedUp = codePreviewResized(lowOnTheScreen, to: CGSize(width: 720, height: 544), visible: screen)
        let movedLeft = codePreviewResized(nearTheRightEdge, to: CGSize(width: 720, height: 184), visible: screen)
        let tallerThanTheScreen = codePreviewResized(notice, to: CGSize(width: 720, height: 1200), visible: screen)
        // Assert
        expect.equal(grown, CGRect(x: 272, y: 500, width: 720, height: 184), "a notice whose code arrived")
        expect.equal(movedUp, CGRect(x: 272, y: 0, width: 720, height: 544), "one that would leave the bottom of the screen")
        expect.equal(movedLeft, CGRect(x: 1008, y: 500, width: 720, height: 184), "one that would leave the right edge")
        expect.equal(tallerThanTheScreen, CGRect(x: 272, y: 0, width: 720, height: 1200), "one taller than the screen")
    }
}

/// U65 to U68: when the wait for a pointer at rest starts, in the cases a reader meets less often.
func codePreviewRestTests(_ report: TestReport) {
    let onBoardLink = CGPoint(x: 1190, y: 609)
    let onParserLink = CGPoint(x: 1180, y: 409)
    let onEmptyDesktop = CGPoint(x: 120, y: 60)

    // Value: protects=a pointer on its way moves: 2 pt between two ticks is a move, so the preview stays;
    //   fails_when=the distance that counts as rest grows (to 3 pt, say), so a slow hand on its way to the
    //   preview loses it;
    //   no_claim=a tremble of under 1 pt, which is rest (U41)
    report.test("U65", "a pointer that moves two points between ticks is on its way: the preview stays") { expect in
        // Arrange
        var hover = CodePreviewHover()
        // Act: 2 pt to the right and back, every 0.03 s, for 0.6 s
        let steps = (0...20).map { tick in
            hover.step(now: 100.0 + Double(tick) * 0.03, point: CGPoint(x: 120 + (tick % 2 == 0 ? 0 : 2), y: 60), link: nil,
                       unpinned: (boardFrame, boardLink), pinned: [])
        }
        // Assert
        expect.equal(steps, [CodePreviewStep](repeating: .none, count: 21), "what each tick asked for")
    }

    // Value: protects=B11's time: a preview that has just taken a second link stays 0.40 s after that link was
    //   scrolled away from under the resting pointer, counted from the scroll;
    //   fails_when=the rest is still counted from when the pointer came to the second link, so the preview
    //   closes 0.1 s after the scroll;
    //   no_claim=that the page reports the scroll (the page waits 0.35 s after the last scroll: packages/codepreview)
    report.test("U66", "a preview that has just taken a second link stays 0.4 seconds after that link was scrolled away") { expect in
        // Arrange: the preview of one link is open; the pointer comes to a second link at 100.0
        var hover = CodePreviewHover()
        _ = hover.step(now: 99.97, point: onBoardLink, link: (boardLink, boardAnchor), unpinned: (boardFrame, boardLink), pinned: [])
        let arrival = hover.step(now: 100.0, point: onParserLink, link: (parserLink, parserAnchor), unpinned: (boardFrame, boardLink), pinned: [])
        // Act: the second link's code is asked for at 100.3; then the page scrolls and the link is gone from under the pointer
        let swapped = hover.step(now: 100.3, point: onParserLink, link: (parserLink, parserAnchor), unpinned: (boardFrame, boardLink), pinned: [])
        let afterTheScroll = [100.33, 100.4, 100.7, 100.73].map {
            hover.step(now: $0, point: onParserLink, link: nil, unpinned: (boardFrame, parserLink), pinned: [])
        }
        // Assert
        expect.equal(arrival, .none, "at arrival on the second link")
        expect.equal(swapped, .show(parserLink, anchor: CGRect(x: 1100, y: 400, width: 160, height: 18)), "0.30 s after arrival")
        expect.equal(afterTheScroll, [.none, .none, .none, .closeUnpinned], "0.03 s, 0.10 s, 0.40 s and 0.43 s after the swap, the link gone at the first")
    }

    // Value: protects=a preview that grew over the resting pointer and shrank again (a notice that became code,
    //   a change of the text size) stays 0.40 s after it left the pointer;
    //   fails_when=the rest from before the preview covered the pointer still counts, so the preview closes the
    //   moment it shrinks;
    //   no_claim=how a preview changes its size (codePreviewResized: U64)
    report.test("U67", "a preview that shrinks away from under a resting pointer stays 0.4 seconds more") { expect in
        // Arrange: the pointer rests just under the preview; the taller preview covers that place
        var hover = CodePreviewHover()
        let underThePreview = CGPoint(x: 600, y: 150)
        let taller = CGRect(x: 272, y: 100, width: 720, height: 617)
        // Act
        let steps = [
            hover.step(now: 100.0, point: underThePreview, link: nil, unpinned: (boardFrame, boardLink), pinned: []),
            hover.step(now: 100.2, point: underThePreview, link: nil, unpinned: (boardFrame, boardLink), pinned: []),
            hover.step(now: 100.23, point: underThePreview, link: nil, unpinned: (taller, boardLink), pinned: []),
            hover.step(now: 110.0, point: underThePreview, link: nil, unpinned: (taller, boardLink), pinned: []),
            hover.step(now: 110.03, point: underThePreview, link: nil, unpinned: (boardFrame, boardLink), pinned: []),
            hover.step(now: 110.4, point: underThePreview, link: nil, unpinned: (boardFrame, boardLink), pinned: []),
            hover.step(now: 110.43, point: underThePreview, link: nil, unpinned: (boardFrame, boardLink), pinned: []),
        ]
        // Assert
        expect.equal(steps, [.none, .none, .none, .none, .none, .none, .closeUnpinned], "what each tick asked for")
    }

    // Value: protects=C6: a preview that starts to follow the pointer again (its pin was taken off without moving
    //   the pointer) stays 0.40 s from that moment, however long the pointer had rested before;
    //   fails_when=a rest counted for an earlier preview is kept after that preview closed, so the unpinned one
    //   closes at once;
    //   no_claim=who takes the pin off (the pin button: hud-preview-check W17)
    report.test("U68", "a preview that starts to follow the pointer again stays 0.4 seconds, however long the pointer had rested") { expect in
        // Arrange
        var hover = CodePreviewHover()
        // Act: a preview is open and the pointer rests elsewhere; a click closes the preview at 100.23; at 105.0 a
        // pinned preview is unpinned and follows the pointer, which has not moved
        let steps = [
            hover.step(now: 100.0, point: onEmptyDesktop, link: nil, unpinned: (boardFrame, boardLink), pinned: []),
            hover.step(now: 100.2, point: onEmptyDesktop, link: nil, unpinned: (boardFrame, boardLink), pinned: []),
            hover.step(now: 100.23, point: onEmptyDesktop, link: nil, unpinned: nil, pinned: [boardLink]),
            hover.step(now: 105.0, point: onEmptyDesktop, link: nil, unpinned: (boardFrame, boardLink), pinned: []),
            hover.step(now: 105.37, point: onEmptyDesktop, link: nil, unpinned: (boardFrame, boardLink), pinned: []),
            hover.step(now: 105.4, point: onEmptyDesktop, link: nil, unpinned: (boardFrame, boardLink), pinned: []),
        ]
        // Assert
        expect.equal(steps, [.none, .none, .none, .none, .none, .closeUnpinned], "what each tick asked for")
    }
}

/// U69 and U70: which box of a link the HUD takes from a page's message.
func codeLinkBoxTests(_ report: TestReport) {
    // Value: protects=a real link's box reaches the rules as the page sent it: four numbers in CSS pixels of the
    //   page's view, an edge above or left of the view (a link partly scrolled out) included;
    //   fails_when=the check refuses a negative edge, or changes a number on the way;
    //   no_claim=how the box becomes screen points (Explainer.screenRect, read against the page's own answer by
    //   hud-preview-check W1)
    report.test("U69", "the box of a link in view, or partly scrolled out of it, is taken as the page sent it") { expect in
        // Arrange
        let inView: [NSNumber] = [318.5, 412, 164.25, 18]
        let partlyAboveTheView: [NSNumber] = [24, -7.5, 96, 18]
        // Act
        let taken = [codeLinkPageBox(inView), codeLinkPageBox(partlyAboveTheView)]
        // Assert
        expect.equal(taken, [[318.5, 412, 164.25, 18], [24, -7.5, 96, 18]], "the boxes taken")
    }

    // Value: protects=the HUD while a page's script posts a box of its own making: numbers that no page can hold
    //   are no box, so no preview is placed by them;
    //   fails_when=four finite numbers are a box again ([0, 9e307, 0, 9e307] is taken: its top and its height add
    //   up to more than a CGFloat holds once the web view's box is laid on the screen, and the place worked out
    //   for the preview is not a number), or the limit of a million CSS pixels is dropped;
    //   no_claim=that Explainer.screenRect asks this function before its arithmetic (hud-preview-check W22); what
    //   AppKit does with a window frame that is not a number (an exception, seen by the review in a process of its own)
    report.test("U70", "numbers that no page can hold are no box of a link: beyond a million pixels, infinite, not a number, a negative size, three numbers or text") { expect in
        // Arrange
        let values: [(String, Any?)] = [
            ("a top and a height at the end of the number range", [0, 9e307, 0, 9e307] as [NSNumber]),
            ("a left edge one pixel beyond the limit", [1_000_001, 0, 10, 10] as [NSNumber]),
            ("a top edge one pixel beyond the limit, above the view", [0, -1_000_001, 10, 10] as [NSNumber]),
            ("an infinite width", [0, 0, NSNumber(value: Double.infinity), 10]),
            ("a height that is not a number", [0, 0, 10, NSNumber(value: Double.nan)]),
            ("a negative width", [0, 0, -1, 10] as [NSNumber]),
            ("a negative height", [0, 0, 10, -1] as [NSNumber]),
            ("three numbers", [0, 0, 10] as [NSNumber]),
            ("text", "0,0,10,10"),
            ("nothing", nil),
        ]
        // Act
        let taken = values.filter { codeLinkPageBox($0.1) != nil }.map { $0.0 }
        let atTheLimit = codeLinkPageBox([1_000_000, -1_000_000, 1_000_000, 0] as [NSNumber])
        // Assert
        expect.equal(taken, [], "values taken as a box")
        expect.equal(atTheLimit, [1_000_000, -1_000_000, 1_000_000, 0], "a box exactly at the limit")
    }
}
