import XCTest

final class PageTests: XCTestCase {
    /// Lays out text like a printed line: 10 pt per character, 20 pt high.
    private func line(_ text: String, x: CGFloat, y: CGFloat) -> Line {
        var left = x
        return Line(words: text.components(separatedBy: " ").map { word in
            defer { left += CGFloat(word.count + 1) * 10 }
            return Word(text: word, rect: CGRect(x: left, y: y, width: CGFloat(word.count) * 10, height: 20))
        })
    }

    private func book() -> Page {
        Page(fragments: [
            line("Left column first line here", x: 0, y: 300),
            line("Within conductors such as copper, electrical cur-", x: 600, y: 300),
            line("Left column second line here", x: 0, y: 272),
            line("rent is made up of free electrons. Copper has", x: 600, y: 272),
            line("one free electron per copper atom.", x: 600, y: 244),
        ])
    }

    private func passage(_ page: Page, _ a: CGPoint, _ b: CGPoint) throws -> Passage {
        let anchor = try XCTUnwrap(page.word(at: a))
        return page.passage(from: anchor, to: page.word(near: b, inColumnOf: anchor))
    }

    func testSingleWordWithItsSentence() throws {
        let p = try passage(book(), CGPoint(x: 620, y: 254), CGPoint(x: 620, y: 254))
        XCTAssertEqual(p.text, "one")
        XCTAssertEqual(p.context, "Copper has one free electron per copper atom.")
        XCTAssertEqual(p.marks.count, 1)
    }

    func testBrokenWordIsTakenWholeFromEitherHalf() throws {
        for y in [310.0, 282.0] {
            let x = y == 310 ? 1070.0 : 610.0
            let p = try passage(book(), CGPoint(x: x, y: y), CGPoint(x: x, y: y))
            XCTAssertEqual(p.text, "current")
            XCTAssertEqual(p.marks.count, 2)
            XCTAssertTrue(p.context.contains("electrical current is made up of"), p.context)
        }
    }

    func testDragOverLinesStaysInItsColumn() throws {
        let p = try passage(book(), CGPoint(x: 1000, y: 310), CGPoint(x: 100, y: 254))
        XCTAssertTrue(p.text.hasPrefix("electrical current is made up"), p.text)
        XCTAssertFalse(p.text.contains("Left"))
    }

    func testDraggingBackwardsGivesTheSameText() throws {
        let (a, b) = (CGPoint(x: 700, y: 254), CGPoint(x: 900, y: 254))
        XCTAssertEqual(try passage(book(), a, b), try passage(book(), b, a))
    }

    func testEmptyPaperHasNoWord() {
        XCTAssertNil(book().word(at: CGPoint(x: 450, y: 310)))
    }

    func testJoinsPiecesOfOneLineButNotColumns() {
        let page = Page(fragments: [
            line("one two", x: 0, y: 0), line("three", x: 85, y: 1), line("other", x: 300, y: 0),
        ])
        XCTAssertEqual(page.lines.count, 2)
    }

    /// The words of a line without spaces, as the reader makes them. Each character is 20 pt wide.
    private func unspacedLine(_ text: String, y: CGFloat) -> Line {
        Line(words: BookText.words(in: text[...]).map { range in
            let start = text.distance(from: text.startIndex, to: range.lowerBound)
            let rect = CGRect(x: CGFloat(start) * 20, y: y, width: CGFloat(text[range].count) * 20, height: 20)
            return Word(text: String(text[range]), rect: rect, isJoined: start > 0)
        })
    }

    func testJapaneseWordAndSentenceHaveNoSpaces() throws {
        let page = Page(fragments: [unspacedLine("彼は本を閉じて窓の", y: 300), unspacedLine("外を見た。雪が降る。", y: 272)])
        let word = try passage(page, CGPoint(x: 50, y: 310), CGPoint(x: 50, y: 310))
        XCTAssertEqual(word.text, "本")
        XCTAssertEqual(word.context, "彼は本を閉じて窓の外を見た。")
        let both = try passage(page, CGPoint(x: 150, y: 310), CGPoint(x: 10, y: 282))
        XCTAssertEqual(both.text, "窓の外")
    }

    func testWordsWithoutSpacesCoverTheWholeText() {
        for text in ["彼は、本を閉じた。", "他合上书，望着窗外。", "เขาปิดหนังสือแล้วมอง", "plain"] {
            let words = BookText.words(in: text[...]).map { String(text[$0]) }
            XCTAssertEqual(words.joined(), text)
            XCTAssertEqual(words.count > 1, text != "plain")
        }
    }

    func testArabicPiecesJoinFromTheRight() throws {
        let page = Page(fragments: [
            Line(words: [Word(text: "الكتاب", rect: CGRect(x: 200, y: 100, width: 60, height: 20))]),
            Line(words: [Word(text: "أغلق", rect: CGRect(x: 270, y: 100, width: 50, height: 20))]),
        ])
        XCTAssertEqual(page.lines.count, 1)
        XCTAssertEqual(page.lines[0].words.map(\.text), ["أغلق", "الكتاب"])
    }
}

final class BookTextTests: XCTestCase {
    func testTrimsPunctuationFromShortSelectionsOnly() {
        XCTAssertEqual(BookText.trim("copper,"), "copper")
        XCTAssertEqual(BookText.trim("(The positive charge"), "The positive charge")
        XCTAssertEqual(BookText.trim("It is one more proton per atom."), "It is one more proton per atom.")
    }

    func testCleanJoinsBrokenWordsAndRemovesInvisibleCharacters() {
        XCTAssertEqual(BookText.clean("electrical cur-\nrent is\n made  up"), "electrical current is made up")
        XCTAssertEqual(BookText.clean("elec\u{AD}tron\u{FFFC}"), "electron")
        XCTAssertEqual(BookText.clean("well-known"), "well-known")
    }

    func testSentenceAroundASelection() throws {
        let text = "Copper is a metal. The current flows through it. It gets warm."
        let part = try XCTUnwrap(text.range(of: "current"))
        XCTAssertEqual(BookText.sentences(in: text, touching: part), "The current flows through it.")
    }
}

final class SerbianScriptTests: XCTestCase {
    func testLatin() {
        XCTAssertEqual(SerbianScript.latin("Љубав, њива и џеп: решетка јона бакра"), "Ljubav, njiva i džep: rešetka jona bakra")
        XCTAssertEqual(SerbianScript.latin("ЉУБАВ"), "LJUBAV")
        XCTAssertEqual(SerbianScript.latin("Ђ. Ћирић"), "Đ. Ćirić")
        XCTAssertEqual(SerbianScript.latin("već latinica 1 A"), "već latinica 1 A")
    }

    func testCyrillic() {
        XCTAssertEqual(SerbianScript.cyrillic("Ljubav, njiva i džep"), "Љубав, њива и џеп")
    }
}
