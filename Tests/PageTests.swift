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
