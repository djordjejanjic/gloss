import Foundation
import XCTest

final class ThemeTests: XCTestCase {
    /// WCAG contrast. 7 is the strictest level for normal text.
    func testTextIsEasyToReadOnEveryTheme() {
        func luminance(_ c: Theme.RGB) -> Double {
            let l = [c.red, c.green, c.blue].map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
            return 0.2126 * l[0] + 0.7152 * l[1] + 0.0722 * l[2]
        }
        for theme in Theme.allCases {
            let (a, b) = (luminance(theme.background), luminance(theme.text))
            let contrast = (max(a, b) + 0.05) / (min(a, b) + 0.05)
            print("CONTRAST \(theme.name) \((contrast * 10).rounded() / 10)")
            XCTAssertGreaterThanOrEqual(contrast, 7, theme.name)
        }
    }
}
