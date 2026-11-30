import AppKit
import XCTest
@testable import Search

/// A tab carried onto a space's button (#1881): which space takes it, from
/// where the buttons are drawn and where the hand is.
final class SpaceDropTests: XCTestCase {
    private let here = UUID()
    private let work = UUID()
    private let shop = UUID()

    private var buttons: [(space: UUID, frame: NSRect)] {
        [(here, NSRect(x: 10, y: 10, width: 26, height: 26)),
         (work, NSRect(x: 38, y: 10, width: 26, height: 26)),
         (shop, NSRect(x: 66, y: 10, width: 26, height: 26))]
    }

    func testAButtonUnderTheHandTakesTheTab() {
        XCTAssertEqual(SpaceDrop.space(at: NSPoint(x: 50, y: 20), among: buttons, current: here), work)
        XCTAssertEqual(SpaceDrop.space(at: NSPoint(x: 80, y: 20), among: buttons, current: here), shop)
    }

    /// The tab is in that space already: its button takes nothing.
    func testTheSpaceOnScreenTakesNothing() {
        XCTAssertNil(SpaceDrop.space(at: NSPoint(x: 20, y: 20), among: buttons, current: here))
    }

    func testBetweenAndBesideTheButtonsTakesNothing() {
        XCTAssertNil(SpaceDrop.space(at: NSPoint(x: 37, y: 20), among: buttons, current: here))
        XCTAssertNil(SpaceDrop.space(at: NSPoint(x: 50, y: 60), among: buttons, current: here))
        XCTAssertNil(SpaceDrop.space(at: NSPoint(x: 50, y: 20), among: [], current: here))
    }
}
