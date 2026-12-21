import XCTest

@testable import RailCore

final class RailValidityTests: XCTestCase {
    private typealias Validity = RouteGraph.RailValidity

    // MARK: - (a) isValid truth table

    func testUndatedRideUsesOnlyEdgesWithoutValidTo() {
        XCTAssertTrue(Validity.isValid(validFrom: nil, validTo: nil, on: nil))
        XCTAssertTrue(Validity.isValid(validFrom: "2000-01-01", validTo: nil, on: nil))
        XCTAssertFalse(Validity.isValid(validFrom: nil, validTo: "2020-01-01", on: nil))
        XCTAssertFalse(Validity.isValid(validFrom: "2000-01-01", validTo: "2020-01-01", on: nil))
    }

    func testDatedRideUsesHalfOpenInterval() {
        let from = "2000-01-01"
        let to = "2020-01-01"
        XCTAssertFalse(Validity.isValid(validFrom: from, validTo: to, on: "1999-12-31"))
        XCTAssertTrue(Validity.isValid(validFrom: from, validTo: to, on: "2000-01-01"),
                      "day == validFrom is valid")
        XCTAssertTrue(Validity.isValid(validFrom: from, validTo: to, on: "2019-12-31"))
        XCTAssertFalse(Validity.isValid(validFrom: from, validTo: to, on: "2020-01-01"),
                       "day == validTo is invalid")
        XCTAssertTrue(Validity.isValid(validFrom: nil, validTo: nil, on: "2020-01-01"))
        XCTAssertTrue(Validity.isValid(validFrom: nil, validTo: to, on: "1900-01-01"))
        XCTAssertFalse(Validity.isValid(validFrom: from, validTo: nil, on: "1999-12-31"))
    }

    func testGarbageRideDateBehavesAsUndated() {
        for garbage in ["", "garbage", "abc", "2019/12/31", " 2019-12-31", "31/12/2019"] {
            XCTAssertEqual(
                Validity.isValid(validFrom: nil, validTo: "2020-01-01", on: garbage),
                Validity.isValid(validFrom: nil, validTo: "2020-01-01", on: nil), garbage)
            XCTAssertEqual(
                Validity.isValid(validFrom: "2000-01-01", validTo: nil, on: garbage),
                Validity.isValid(validFrom: "2000-01-01", validTo: nil, on: nil), garbage)
        }
    }

    /// Shape-only rule (JS parity): "2019-13-45" is plain ISO shape, so it is
    /// dated and compares as a string.
    func testShapeValidRideDateIsDatedEvenIfNotACalendarDay() {
        XCTAssertTrue(Validity.isValid(validFrom: nil, validTo: "2020-01-01", on: "2019-13-45"))
        XCTAssertFalse(Validity.isValid(validFrom: nil, validTo: "2019-12-31", on: "2019-13-45"))
        XCTAssertFalse(Validity.isValid(validFrom: "2020-01-01", validTo: nil, on: "2019-13-45"))
    }

    func testEmptyStringBoundsBehaveAsNil() {
        XCTAssertTrue(Validity.isValid(validFrom: "", validTo: "", on: nil))
        XCTAssertTrue(Validity.isValid(validFrom: "", validTo: "", on: "2019-12-31"))
        XCTAssertTrue(Validity.isValid(validFrom: nil, validTo: "", on: nil))
        XCTAssertFalse(Validity.isValid(validFrom: "", validTo: "2020-01-01", on: nil))
    }

}
