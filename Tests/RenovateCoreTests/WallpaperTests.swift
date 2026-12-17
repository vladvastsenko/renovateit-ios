import XCTest
@testable import RenovateCore

final class WallpaperTests: XCTestCase {
    func testReserveDoesNotCreateStockInCutList() throws {
        let result = try WallpaperPlanner.calculate(
            walls: [.init(width: 16960, height: 2600)],
            spec: .init(width: 530, length: 10_050, topTrim: 50, bottomTrim: 50, reserve: 10))
        XCTAssertEqual(result.pieces.count, 32)
        XCTAssertEqual(result.newRolls, 11)
        XCTAssertEqual(result.purchasedRolls, 13)
        XCTAssertEqual(result.remaining, 24_150)
        XCTAssertEqual(result.patternWaste, 0)
    }
    func testWindowSplitsOnlyFullyOccludedBandsAndSubtractsOverlapOnce() throws {
        let wall = WallpaperWall(width: 1000, height: 2000, openings: [
            .init(left: 0, top: 500, width: 500, height: 1000),
            .init(left: 250, top: 750, width: 500, height: 500)
        ])
        let result = try WallpaperPlanner.calculate(walls: [wall], spec: .init(width: 500, length: 5000))
        XCTAssertEqual(result.netArea, Decimal(string: "1.375")!)
        XCTAssertEqual(result.pieces.map(\.cutLength), [500, 500, 2000])
        XCTAssertEqual(result.pieces.map(\.strip), [1, 1, 2])
    }
    func testExistingRemnantsAreUsedBeforeNewRollsAndPhaseSkipIsSeparate() throws {
        let result = try WallpaperPlanner.calculate(walls: [.init(width: 1000, height: 2000)],
            spec: .init(width: 500, length: 5000, match: .offset, repeatLength: 500, offset: 250,
                        reserve: 10, remnants: [.init(length: 2200)]))
        XCTAssertEqual(result.pieces.map(\.phase), [0, 250])
        XCTAssertEqual(result.existingUsed, 1)
        XCTAssertEqual(result.newRolls, 1)
        XCTAssertEqual(result.purchasedRolls, 2)
        XCTAssertEqual(result.patternWaste, 250)
        XCTAssertEqual(result.remaining, 2950)
    }
    func testNoSplicingAndNoReverseHangingForPatternedPaper() {
        let walls = [WallpaperWall(width: 500, height: 2500)]
        XCTAssertThrowsError(try WallpaperPlanner.calculate(walls: walls, spec:
            .init(width: 500, length: 2499, remnants: [.init(length: 2499), .init(length: 2499)])))
        XCTAssertThrowsError(try WallpaperPlanner.calculate(walls: walls, spec:
            .init(width: 500, length: 5000, match: .straight, repeatLength: 500, reverse: true)))
    }
    func testGlueAndShiftComparison() throws {
        let result = try WallpaperPlanner.compare(walls: [.init(width: 1000, height: 3000)], spec:
            .init(width: 500, length: 5000, shift: 250, reserve: 10, rollPrice: 10,
                  glueGramsPerSquareMetre: 300, gluePackKg: 1, gluePrice: 5))
        XCTAssertEqual(result.first?.shift, 0)
        XCTAssertEqual(result.first?.glueKg, Decimal(string: "0.9")!)
        XCTAssertEqual(result.first?.gluePacks, 1)
        XCTAssertEqual(result.first?.total, Decimal(35))
    }
}
