import Vision
import XCTest

final class BookLanguageTests: XCTestCase {
    func testTheSystemCanReadEveryLanguage() throws {
        let accurate = Set(RecognizeTextRequest().supportedRecognitionLanguages.map(\.minimalIdentifier))
        for language in BookLanguage.all {
            let id = Locale.Language(identifier: language.id).minimalIdentifier
            XCTAssertTrue(accurate.contains(id), "\(language.name): \(id) is not in \(accurate.sorted())")
        }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .fast
        let fast = try request.supportedRecognitionLanguages()
        for language in BookLanguage.all {
            XCTAssertEqual(language.hasFastRecognition, fast.contains(language.id), language.name)
        }
    }

    func testTheBookLanguageComesFirst() {
        XCTAssertEqual(BookLanguage.with(id: "de-DE").recognized.first, "de-DE")
        XCTAssertEqual(BookLanguage.with(id: "ja-JP").recognized, ["ja-JP", "en-US"])
        XCTAssertEqual(BookLanguage.english.recognized.count, 6)
        XCTAssertEqual(BookLanguage.with(id: "unknown"), .english)
    }
}
