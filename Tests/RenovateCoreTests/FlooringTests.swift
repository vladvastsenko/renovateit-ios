import XCTest
@testable import RenovateCore

final class FlooringTests: XCTestCase {
    let m: Int64 = 1_000_000

    func standard(_ minimum: Int64? = 300_000, step: Int64 = 500_000,
                  material: FlooringMaterial = .laminate) -> FlooringSpec {
        var s=FlooringSpec(length:m,width:200_000,material:material,minimumJoint:minimum,stagger:step,packBoards:5)
        s.gap=0; s.reserve=0; s.packPrice=20
        return s
    }

    func testManufacturerMinimumRequiredAndZeroExplicit() throws {
        for material in [FlooringMaterial.parquet,.laminate] {
            XCTAssertThrowsError(try FlooringCalculator.layout(roomLength:3*m,roomWidth:2*m,
                spec:standard(nil,material:material))) { error in
                guard case FlooringError.missingManufacturerMinimum=error else { return XCTFail("\(error)") }
            }
        }
        let zero=try FlooringCalculator.layout(roomLength:3*m,roomWidth:2*m,spec:standard(0,step:0))
        XCTAssertEqual(zero.jointViolations,0)
        XCTAssertNoThrow(try FlooringCalculator.layout(roomLength:3*m,roomWidth:2*m,spec:standard(nil,material:.vinyl)))
    }

    func testAndroidCandidateSearchRejectsStepAndComplement() throws {
        for material in [FlooringMaterial.parquet,.laminate] {
            for step in [0,200_000,800_000] as [Int64] {
                let spec=standard(350_000,step:step,material:material)
                let requested=try FlooringCalculator.layout(roomLength:3*m,roomWidth:2*m,spec:spec)
                XCTAssertGreaterThan(requested.jointViolations,0)
                let choices=try FlooringCalculator.compare(roomLength:3*m,roomWidth:2*m,spec:spec)
                let best=try XCTUnwrap(choices.first)
                XCTAssertTrue(best.isValid)
                XCTAssertTrue((350_000...650_000).contains(best.spec.stagger))
                XCTAssertEqual(best.spec.minimumJoint,350_000)
                XCTAssertTrue(choices.contains {$0.spec==spec && !$0.isValid})
            }
        }
    }

    func testAndroidImpossiblePeriodicOffsetHasNoRecommendedOption() throws {
        let choices=try FlooringCalculator.compare(roomLength:3*m,roomWidth:2*m,spec:standard(550_000))
        XCTAssertTrue(choices.allSatisfy{ !$0.isValid })
        XCTAssertTrue(choices.allSatisfy{ $0.spec.minimumJoint==550_000 })
    }

    func testAndroidKerfAndOppositeFactoryLocks() {
        let s=standard()
        func p(_ id: Int,_ l: Int64,_ left: Bool,_ right: Bool) -> FlooringPiece {
            FlooringPiece(id:id,row:1,outline:[],length:l,width:s.width,area:0,startLock:left,endLock:right,
                fullWidth:true,rectangular:true,vertical:false,short:false,narrow:false,originalFrom:0,originalAcross:0)
        }
        let reuse=FlooringCalculator.planCuts([p(1,600_000,true,false),p(2,397_000,false,true)],spec:s)
        XCTAssertEqual(reuse.map(\.stock),[1,1]); XCTAssertEqual(reuse[1].from,603_000)
        XCTAssertTrue(reuse[1].reused && reuse[1].retainedEnd)
        let noKerf=FlooringCalculator.planCuts([p(1,600_000,true,false),p(2,400_000,false,true)],spec:s)
        XCTAssertEqual(noKerf.map(\.stock),[1,2])
        let sameEdge=FlooringCalculator.planCuts([p(1,400_000,true,false),p(2,400_000,true,false)],spec:s)
        XCTAssertEqual(sameEdge.map(\.stock),[1,2])
    }

    func testAreaOnlyCartonsAndUnderlayBeforeExpansionGap() throws {
        var s=standard(0,step:0); s.packBoards=nil; s.packArea=Decimal(string:"2.22")
        let r=try FlooringCalculator.layout(roomLength:3*m,roomWidth:3*m,spec:s)
        XCTAssertEqual(r.packs,5); XCTAssertNil(r.purchasedBoards); XCTAssertEqual(r.cost,100)
        s.gap=10_000; s.underlayPackArea=4; s.underlayPackPrice=5
        let r2=try FlooringCalculator.layout(roomLength:3*m,roomWidth:3*m,spec:s)
        XCTAssertEqual(r2.area,Decimal(string:"8.8804")); XCTAssertEqual(r2.underlayArea,9)
        XCTAssertEqual(r2.underlayPacks,3)
    }

    func testDiagonalAndHerringboneCoverageAndClickRejection() throws {
        var s=standard(); s.angle=45; s.gap=10_000
        for pattern in [FlooringPattern.rows,.herringbone] {
            s.pattern=pattern; s.installation = .glue
            let r=try FlooringCalculator.layout(roomLength:4*m,roomWidth:3*m,spec:s)
            XCTAssertEqual(r.pieces.reduce(0){$0+$1.area},3.98*2.98,accuracy:1e-7)
            XCTAssertEqual(r.pieces.contains(where:\.vertical),pattern == .herringbone)
            XCTAssertGreaterThan(r.irregularPieces,0)
        }
        s.installation = .click
        XCTAssertThrowsError(try FlooringCalculator.layout(roomLength:4*m,roomWidth:3*m,spec:s))
    }
}
