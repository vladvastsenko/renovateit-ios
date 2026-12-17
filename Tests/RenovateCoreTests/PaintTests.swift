import XCTest
@testable import RenovateCore

final class PaintTests: XCTestCase {
    func testWallsOpeningsAndCeiling() throws {
        XCTAssertEqual(try PaintEstimator.area(width: 4, length: 5, height: 2, openings: 3, includeCeiling: true), 53)
        XCTAssertEqual(try PaintEstimator.area(width: 4, length: 5, height: 2, openings: 3, includeCeiling: false), 33)
        XCTAssertThrowsError(try PaintEstimator.area(width: 4, length: 5, height: 2, openings: 37, includeCeiling: true))
    }

    func testCheapestCanMayLeaveMore() throws {
        let result = try PaintEstimator.estimate(area: 20, coats: 2, rate: 10, unit: .squareMetresPerLitre,
            reservePercent: 0, cans: [.init(millilitres: 2000, price: 12), .init(millilitres: 5000, price: 20)])
        XCTAssertEqual(result.requiredLitres, 4)
        XCTAssertEqual(result.cheapest.counts, [0, 1])
        XCTAssertEqual(result.cheapest.cost, 20)
        XCTAssertEqual(result.leastLeftover.counts, [2, 0])
        XCTAssertEqual(result.leastLeftover.millilitres, 4000)
    }

    func testReserveAppliedBeforeRoundingAtExactCanBoundary() throws {
        let result = try PaintEstimator.estimate(area: 10, coats: 1, rate: 3, unit: .squareMetresPerLitre,
            reservePercent: 20, cans: [.init(millilitres: 4000, price: 30)])
        XCTAssertEqual(result.baseLitres, Decimal(string: "3.333334"))
        XCTAssertEqual(result.requiredLitres, 4)
        XCTAssertEqual(result.cheapest.counts, [1])
    }

    func testLitresPerSquareMetreAndTieBreak() throws {
        let result = try PaintEstimator.estimate(area: 10, coats: 2, rate: Decimal(string: "0.15")!, unit: .litresPerSquareMetre,
            reservePercent: 0, cans: [.init(millilitres: 1000, price: 5), .init(millilitres: 3000, price: 15)])
        XCTAssertEqual(result.cheapest.counts, [0, 1])
    }

    func testDuplicateCanAndOversizedSearchRejected() throws {
        XCTAssertThrowsError(try PaintEstimator.estimate(area: 1, coats: 1, rate: 1, unit: .litresPerSquareMetre,
            reservePercent: 0, cans: [.init(millilitres: 500, price: 3), .init(millilitres: 500, price: 4)]))
        XCTAssertThrowsError(try PaintEstimator.estimate(area: 1_000_000, coats: 1, rate: 1, unit: .litresPerSquareMetre,
            reservePercent: 0, cans: [.init(millilitres: 1, price: 1)]))
    }
}
