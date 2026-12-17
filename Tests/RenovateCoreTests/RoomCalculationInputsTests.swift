import XCTest
@testable import RenovateCore

final class RoomCalculationInputsTests: XCTestCase {
    func testFloorRejectsIrregularRoomAndCannotDropObstaclesSilently() throws {
        let room = try RenovationRoomPlan.make(shape: .rectangle, width: 4_000_000, depth: 3_000_000, height: 2_500_000)
        XCTAssertEqual(RoomCalculationInputs.rectangle(room, allowingObstacles: false)?.width, 4_000_000)
        var floor = room
        floor.obstacles = [.init(origin: .init(500_000, 500_000), width: 400_000, depth: 300_000)]
        XCTAssertNotNil(RoomCalculationInputs.rectangle(floor, allowingObstacles: true))
        XCTAssertNil(RoomCalculationInputs.rectangle(floor, allowingObstacles: false))
        let recess = try RenovationRoomPlan.make(shape: .lShape, width: 4_000_000, depth: 3_000_000,
            height: 2_500_000, recessWidth: 800_000, recessDepth: 600_000)
        XCTAssertNil(RoomCalculationInputs.rectangle(recess, allowingObstacles: true))
    }

    func testWallpaperMapsOpeningFromSillToTopAndRoundsConservatively() throws {
        var room = try RenovationRoomPlan.make(shape: .rectangle, width: 4_000_500, depth: 3_000_000, height: 2_500_500)
        room.openings = [.init(wall: 0, offset: 330_200, width: 800_600, sill: 900_200, height: 950_000, kind: .window)]
        let walls = try XCTUnwrap(RoomCalculationInputs.wallpaperWalls(room))
        XCTAssertEqual(walls.count, 4)
        XCTAssertEqual(walls[0].width, 4001)
        XCTAssertEqual(walls[0].height, 2501)
        XCTAssertEqual(walls[0].holes[0].x, 331)
        XCTAssertEqual(walls[0].holes[0].y, 651)
        XCTAssertEqual(walls[0].holes[0].width, 799)
        XCTAssertEqual(walls[0].holes[0].height, 949)
    }
}
