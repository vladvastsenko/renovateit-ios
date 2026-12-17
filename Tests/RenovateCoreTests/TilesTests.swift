import XCTest
@testable import RenovateCore

final class TilesTests: XCTestCase {
    let square = TileSpec(width:600_000,height:600_000,kerf:3000,narrow:100_000,perPack:5,packPrice:20)

    func testExactFitAndGroutAreIndependentOfKerf() throws {
        let fit = try TileEstimator.layout(width:1_200_000,height:1_200_000,spec:square,placement:.init())
        XCTAssertEqual(fit.full,4)
        XCTAssertEqual(fit.stock,4)
        XCTAssertEqual(fit.packs,1)
        XCTAssertEqual(fit.cost,20)
        var spec = square
        spec.joint = 3000
        let grouted = try TileEstimator.layout(width:1_203_000,height:600_000,spec:spec,placement:.init())
        XCTAssertEqual(grouted.full,2)
        XCTAssertEqual(grouted.installedM2,0.72,accuracy:1e-8)
    }

    func testCenteredPlanMatchesAndroidEdgeCuts() throws {
        let fit = try TileEstimator.layout(width:1_000_000,height:600_000,spec:square,placement:.init(centered:true))
        XCTAssertEqual(fit.pieces.map(\.width),[500_000,500_000])
        XCTAssertEqual(fit.belowHalf,0)
        var spec = square
        spec.joint = 3000
        let exact = try TileEstimator.layout(width:1_203_000,height:1_203_000,spec:spec,placement:.init(centered:true))
        XCTAssertEqual(exact.full,4)
    }

    func testFloorDatumRetainsWholeBottomAndSymmetricEnds() throws {
        var spec = square
        spec.joint = 3000
        let pos = TilePlacement(centered:true,startAtFloor:true)
        let r = try TileEstimator.layout(width:1_900_000,height:2_500_000,spec:spec,placement:pos)
        let bottom = r.pieces.filter { abs(($0.polygons.flatMap{$0}.map(\.y).max() ?? 0)-2_500_000)<0.001 }
        XCTAssertFalse(bottom.isEmpty)
        XCTAssertTrue(bottom.allSatisfy{ $0.height == spec.height })
        XCTAssertEqual(bottom.first?.width,bottom.last?.width)
        XCTAssertEqual(r.narrow,0)
        XCTAssertEqual(try TileEstimator.compare(width:1_900_000,height:2_500_000,spec:spec,placement:pos).count,1)
    }

    func testAngledAndHerringbonePatternsCoverWithoutJoint() throws {
        var spec = square
        spec.height = 200_000
        for pattern in TilePattern.allCases {
            for angle in [0.0,45.0] {
                let r = try TileEstimator.layout(width:2_000_000,height:2_000_000,spec:spec,
                                                 placement:.init(pattern:pattern,angle:angle))
                XCTAssertEqual(r.installedM2,4,accuracy:1e-7)
                XCTAssertTrue(r.pieces.allSatisfy{ $0.width <= spec.width && $0.height <= spec.height })
                if angle == 45 { XCTAssertGreaterThan(r.reviewPieces,0) }
            }
        }
        XCTAssertThrowsError(try TileEstimator.layout(width:2_000_000,height:2_000_000,spec:square,
                                                       placement:.init(pattern:.herringbone)))
    }

    func testObstacleMatchesAndroidAtZeroAndDiagonalAngles() throws {
        for angle in [0.0,45.0] {
            let r = try TileEstimator.layout(width:2_000_000,height:2_000_000,spec:square,placement:.init(angle:angle),
                cutouts:[TileCutout(x:500_000,y:500_000,width:1_000_000,height:1_000_000)])
            XCTAssertEqual(r.installedM2,3,accuracy:1e-8)
            XCTAssertGreaterThan(r.reviewPieces,0)
        }
    }

    func testDoorKeepsGlobalFloorDatum() throws {
        let r = try TileEstimator.layout(width:2_000_000,height:2_500_000,spec:square,
            placement:.init(centered:true,startAtFloor:true),
            cutouts:[TileCutout(x:0,y:1_500_000,width:2_000_000,height:1_000_000)])
        XCTAssertEqual(r.installedM2,3,accuracy:1e-8)
        XCTAssertEqual(r.pieces.flatMap{ $0.polygons }.flatMap{ $0 }.map(\.y).max() ?? 0,1_500_000,accuracy:0.001)
        XCTAssertTrue(r.pieces.contains{ $0.height == 200_000 })
    }

    func testVoidCanSplitOneCellIntoDistinctReusablePieces() throws {
        let r = try TileEstimator.layout(width:600_000,height:600_000,spec:square,placement:.init(),
            cutouts:[TileCutout(x:250_000,y:0,width:100_000,height:600_000)])
        XCTAssertEqual(r.pieces.count,2)
        XCTAssertEqual(r.pieces.map(\.width),[250_000,250_000])
        XCTAssertEqual(r.reviewPieces,0)
        XCTAssertEqual(r.stock,1)
    }

    func testHalfPatternUsesFullTwoRowPeriod() throws {
        let r0 = try TileEstimator.layout(width:2_000_000,height:2_000_000,spec:square,placement:.init(pattern:.half))
        let r1 = try TileEstimator.layout(width:2_000_000,height:2_000_000,spec:square,placement:.init(pattern:.half,shiftY:600_000))
        let r2 = try TileEstimator.layout(width:2_000_000,height:2_000_000,spec:square,placement:.init(pattern:.half,shiftY:1_200_000))
        XCTAssertNotEqual(r0.pieces.first?.width,r1.pieces.first?.width)
        XCTAssertEqual(r0.pieces.map(\.width),r2.pieces.map(\.width))
    }

    func testGuillotineNeverReusesAFalseOffcutOrComplexPiece() throws {
        func cut(_ id: Int, _ w: Int, _ rectangle: Bool = true) -> TilePiece {
            TilePiece(id:id,width:w,height:600_000,polygons:[],full:false,reusableRectangle:rectangle,
                      narrow:false,belowHalf:false,areaM2:Double(w)*600_000/1e12)
        }
        let (eligible, stock) = try TileEstimator.planCuts([cut(1,350_000),cut(2,247_000)],square)
        XCTAssertEqual(stock,1)
        XCTAssertEqual(eligible[1].x,353_000)
        XCTAssertEqual(try TileEstimator.planCuts([cut(1,350_000),cut(2,250_000)],square).1,2)
        XCTAssertEqual(try TileEstimator.planCuts([cut(1,350_000,false),cut(2,247_000)],square).1,2)
        var noKerf = square
        noKerf.kerf = 0
        XCTAssertEqual(try TileEstimator.planCuts([cut(1,350_000),cut(2,250_000)],noKerf).1,1)
    }

    func testStockCutsDoNotOverlapAndReserveRoundsWholePacks() throws {
        var spec = square
        spec.joint = 3000
        spec.reserve = 10
        let options = try TileEstimator.compare(width:2_000_000,height:2_000_000,spec:spec,placement:.init())
        XCTAssertGreaterThanOrEqual(options.count,4)
        XCTAssertTrue(zip(options,options.dropFirst()).allSatisfy { $0.0.narrow <= $0.1.narrow })
        for r in options {
            XCTAssertTrue(Decimal(r.purchasedTiles) >= Decimal(r.stock)*Decimal(string:"1.1")!)
            for cuts in Dictionary(grouping:r.cuts,by:\.stock).values {
                for a in cuts {
                    XCTAssertGreaterThanOrEqual(a.x,0)
                    XCTAssertGreaterThanOrEqual(a.y,0)
                    XCTAssertLessThanOrEqual(a.x+a.width,spec.width)
                    XCTAssertLessThanOrEqual(a.y+a.height,spec.height)
                    for b in cuts where a.id < b.id {
                        XCTAssertTrue(a.x+a.width+spec.kerf <= b.x || b.x+b.width+spec.kerf <= a.x ||
                                      a.y+a.height+spec.kerf <= b.y || b.y+b.height+spec.kerf <= a.y)
                    }
                }
            }
        }
    }

    func testOversizedLayoutIsRejectedBeforeAllocation() {
        let tiny = TileSpec(width:1000,height:1000,perPack:5)
        XCTAssertThrowsError(try TileEstimator.layout(width:100_000_000,height:100_000_000,spec:tiny,placement:.init()))
    }
}
