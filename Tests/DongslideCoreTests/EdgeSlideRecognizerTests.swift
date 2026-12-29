import XCTest
@testable import DongslideCore

final class EdgeSlideRecognizerTests: XCTestCase {
    private func t(_ x: Double, _ y: Double, id: Int32 = 1) -> Touch { Touch(id: id, x: x, y: y) }

    func testSlideOnLeftEdge() {
        var r = EdgeSlideRecognizer()
        XCTAssertEqual(r.process([t(0.02, 0.25)]), [.touchedEdge])
        XCTAssertEqual(r.process([t(0.02, 0.27)]), [])
        XCTAssertEqual(r.process([t(0.02, 0.5)]), [.began(.left)])
        XCTAssertEqual(r.process([t(0.02, 0.75)]), [.moved(.left, 0.25)])
        XCTAssertEqual(r.process([t(0.02, 0.5)]), [.moved(.left, -0.25)])
        XCTAssertEqual(r.process([]), [.ended(.left)])
    }

    func testRightEdge() {
        var r = EdgeSlideRecognizer()
        XCTAssertEqual(r.process([t(0.98, 0.5)]), [.touchedEdge])
        XCTAssertEqual(r.process([t(0.98, 0.25)]), [.began(.right)])
    }

    func testSlideStartingInTheMiddleIsIgnoredEvenIfItReachesTheEdge() {
        var r = EdgeSlideRecognizer()
        XCTAssertEqual(r.process([t(0.5, 0.2)]), [])
        XCTAssertEqual(r.process([t(0.01, 0.2)]), [])
        XCTAssertEqual(r.process([t(0.01, 0.9)]), [])
    }

    func testMovingInwardIsAPointerMove() {
        var r = EdgeSlideRecognizer()
        _ = r.process([t(0.02, 0.5)])
        XCTAssertEqual(r.process([t(0.3, 0.52)]), [])
        XCTAssertEqual(r.process([t(0.3, 0.9)]), [])
    }

    func testTwoFingersNeverStart() {
        var r = EdgeSlideRecognizer()
        XCTAssertEqual(r.process([t(0.99, 0.5), t(0.9, 0.5, id: 2)]), [])
        XCTAssertEqual(r.process([t(0.99, 0.9)]), [])
    }

    func testSecondFingerEndsSlideUntilAllLifted() {
        var r = EdgeSlideRecognizer()
        _ = r.process([t(0.02, 0.2)])
        _ = r.process([t(0.02, 0.4)])
        XCTAssertEqual(r.process([t(0.02, 0.5), t(0.5, 0.5, id: 2)]), [.ended(.left)])
        XCTAssertEqual(r.process([t(0.02, 0.8)]), [])
        XCTAssertEqual(r.process([]), [])
        XCTAssertEqual(r.process([t(0.02, 0.2)]), [.touchedEdge])
    }

    func testSlideMayDriftAwayFromTheEdgeOnceStarted() {
        var r = EdgeSlideRecognizer()
        _ = r.process([t(0.02, 0.25)])
        _ = r.process([t(0.03, 0.5)])
        XCTAssertEqual(r.process([t(0.2, 0.75)]), [.moved(.left, 0.25)])
    }

    func testTapDoesNothing() {
        var r = EdgeSlideRecognizer()
        _ = r.process([t(0.02, 0.5)])
        XCTAssertEqual(r.process([]), [])
    }

    func testCancelEndsSlide() {
        var r = EdgeSlideRecognizer()
        _ = r.process([t(0.02, 0.25)])
        _ = r.process([t(0.02, 0.5)])
        XCTAssertEqual(r.cancel(), [.ended(.left)])
        XCTAssertFalse(r.isSliding)
    }

    func testTopAndBottomEdgesSlideHorizontally() {
        var r = EdgeSlideRecognizer()
        XCTAssertEqual(r.process([t(0.25, 0.98)]), [.touchedEdge])
        XCTAssertEqual(r.process([t(0.5, 0.98)]), [.began(.top)])
        XCTAssertEqual(r.process([t(0.75, 0.9)]), [.moved(.top, 0.25)])
        XCTAssertEqual(r.process([]), [.ended(.top)])
        XCTAssertEqual(r.process([t(0.5, 0.02)]), [.touchedEdge])
        XCTAssertEqual(r.process([t(0.25, 0.02)]), [.began(.bottom)])
        XCTAssertEqual(r.process([t(0, 0.02)]), [.moved(.bottom, -0.25)])
    }

    func testPointerMovesFromBottomEdgeAreIgnored() {
        for end in [t(0.5, 0.4), t(0.6, 0.12)] {
            var r = EdgeSlideRecognizer()
            _ = r.process([t(0.5, 0.02)])
            XCTAssertEqual(r.process([end]), [])
            XCTAssertEqual(r.process([t(0.9, 0.12)]), [])
        }
    }

    func testDirectionChoosesTheEdgeInACorner() {
        var r = EdgeSlideRecognizer()
        _ = r.process([t(0.02, 0.02)])
        XCTAssertEqual(r.process([t(0.02, 0.2)]), [.began(.left)])
        _ = r.process([])
        _ = r.process([t(0.02, 0.02)])
        XCTAssertEqual(r.process([t(0.2, 0.02)]), [.began(.bottom)])
    }

    func testFollowingAnEdgeAllowsASmallDrift() {
        let r = EdgeSlideRecognizer(edgeWidth: 0.06)
        XCTAssertTrue(r.isFollowing(.bottom, t(0.5, 0.12)))
        XCTAssertFalse(r.isFollowing(.bottom, t(0.5, 0.2)))
        XCTAssertTrue(r.isFollowing(.top, t(0.5, 0.88)))
        XCTAssertFalse(r.isFollowing(.left, t(0.2, 0.5)))
        XCTAssertTrue(r.isFollowing(.right, t(0.95, 0.5)))
    }
}
