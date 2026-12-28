import XCTest

final class DragTests: XCTestCase {
    /// Down and to the left over several lines, as in a column of a book.
    private let drag = Drag(start: CGPoint(x: 400, y: 600), end: CGPoint(x: 250, y: 500))

    func testAreaReachesFromTheFirstLineToTheLast() {
        XCTAssertEqual(drag.area, CGRect(x: 250, y: 488, width: 150, height: 124))
    }

    func testDoubleClickHasTheHeightOfALine() {
        let click = Drag(start: CGPoint(x: 100, y: 100), end: CGPoint(x: 100, y: 100))
        XCTAssertEqual(click.area.height, 24)
        XCTAssertTrue(click.isNear(CGRect(x: 80, y: 90, width: 50, height: 20)))
    }

    func testAPlaceOnAnotherPageIsNotNear() {
        XCTAssertTrue(drag.isNear(CGRect(x: 100, y: 490, width: 360, height: 120)))
        XCTAssertFalse(drag.isNear(CGRect(x: 980, y: 490, width: 360, height: 120)))
    }
}
