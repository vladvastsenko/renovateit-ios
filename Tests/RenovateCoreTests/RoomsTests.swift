import Foundation
import RenovateCore
import XCTest

final class RoomsTests: XCTestCase {
    let m: Int64 = 1_000_000

    func testAndroidShapeFormulas() throws {
        let rectangle = try RenovationRoomPlan.make(shape: .rectangle, width: 5*m, depth: 4*m, height: 3*m)
        XCTAssertEqual(try rectangle.metrics().grossFloor, 20, accuracy: 1e-10)
        XCTAssertEqual(try rectangle.metrics().grossWalls, 54, accuracy: 1e-10)
        let l = try RenovationRoomPlan.make(shape: .lShape, width: 5*m, depth: 4*m, height: 3*m,
                                            recessWidth: 2*m, recessDepth: m)
        XCTAssertEqual(try l.metrics().grossFloor, 18, accuracy: 1e-10)
        let u = try RenovationRoomPlan.make(shape: .uShape, width: 5*m, depth: 4*m, height: 3*m,
                                            recessWidth: m, recessDepth: 2*m)
        XCTAssertEqual(try u.metrics().grossFloor, 14, accuracy: 1e-10)
        XCTAssertEqual(try u.metrics().perimeter, 22, accuracy: 1e-10)
    }

    func testOverlapOnlyDeductedOnce() throws {
        var p = try RenovationRoomPlan.make(shape: .rectangle, width: 5*m, depth: 4*m, height: 3*m)
        p.openings = [
            .init(wall: 0, offset: 0, width: 2*m, sill: 0, height: 2*m, kind: .door),
            .init(wall: 0, offset: m, width: 2*m, sill: m, height: 2*m, kind: .window),
            .init(wall: 2, offset: 0, width: m, sill: 0, height: 2*m, kind: .door)
        ]
        p.obstacles = [
            .init(origin: .init(0,0), width: 2*m, depth: 2*m),
            .init(origin: .init(m,m), width: 2*m, depth: 2*m)
        ]
        XCTAssertEqual(try p.metrics().netWalls, 45, accuracy: 1e-10)
        XCTAssertEqual(try p.metrics().netFloor, 13, accuracy: 1e-10)
    }

    func testInvalidContourAndOutOfBoundsOpenings() throws {
        var p = try RenovationRoomPlan.make(shape: .rectangle, width: 5*m, depth: 4*m, height: 3*m)
        p.openings = [.init(wall: 0, offset: 4*m, width: 2*m, sill: 0, height: 2*m, kind: .door)]
        XCTAssertThrowsError(try p.metrics()) { XCTAssertEqual($0 as? RoomBookError,.opening) }
        p.openings = [.init(wall: 0, offset: 0, width: m, sill: 10, height: 2*m, kind: .door)]
        XCTAssertThrowsError(try p.metrics()) { XCTAssertEqual($0 as? RoomBookError,.opening) }
        p.openings = []
        p.vertices = [.init(0,0), .init(4*m,4*m), .init(4*m,0), .init(0,4*m)]
        XCTAssertThrowsError(try p.metrics()) { XCTAssertEqual($0 as? RoomBookError,.contour) }
    }

    func testObstacleCannotCrossConcaveRecessEvenWhenCornersAreInside() throws {
        var u = try RenovationRoomPlan.make(shape: .uShape, width: 5*m, depth: 4*m, height: 3*m,
                                            recessWidth: m, recessDepth: 2*m)
        u.obstacles = [.init(origin: .init(m/2,3*m), width: 4*m, depth: m/2)]
        XCTAssertThrowsError(try u.metrics()) { XCTAssertEqual($0 as? RoomBookError,.obstacle) }
    }

    func testSaveReopenAndRejectInvalidReplacement() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("rooms.json")
        let store = RoomBookStore(url: url)
        XCTAssertEqual(try store.load(), [])
        var p = try RenovationRoomPlan.make(shape: .rectangle, width: 5*m, depth: 4*m, height: 3*m)
        p.openings = [.init(wall: 1, offset: m, width: m, sill: 0, height: 2*m, kind: .door)]
        let project = RenovationProject(name: "Ремонт", rooms: [.init(name: "Кухня", plan: p)])
        try store.save([project])
        let persisted = try Data(contentsOf: url)
        XCTAssertEqual(try RoomBookStore(url: url).load(), [project])
        var invalid = project
        invalid.rooms[0].plan.wallHeight = m
        XCTAssertThrowsError(try store.save([invalid]))
        XCTAssertEqual(try Data(contentsOf: url), persisted)
    }

    func testUnsupportedVersionIsNotInterpretedAsEmpty() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try Data(#"{"version":2,"projects":[]}"#.utf8).write(to: url)
        XCTAssertThrowsError(try RoomBookStore(url: url).load()) { XCTAssertEqual($0 as? RoomBookError,.unsupportedVersion) }
    }
}
