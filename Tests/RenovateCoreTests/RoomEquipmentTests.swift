import Foundation
import RenovateCore
import XCTest

final class RoomEquipmentTests: XCTestCase {
    let m: Int64 = 1_000_000

    func testWallGeometryAndExplicitReattachmentAfterEdit() throws {
        var p = try RenovationRoomPlan.make(shape: .rectangle, width: 5*m, depth: 4*m, height: 3*m)
        let item = RoomSchematicItem(preset: .vanity, position: .wall(start: p.vertices[0], end: p.vertices[1], offset: m))
        XCTAssertEqual(item.footprint(in: p), [.init(m,0), .init(1_800_000,0), .init(1_800_000,450_000), .init(m,450_000)])
        p.vertices[1] = RoomPoint(6*m,0)
        XCTAssertNil(item.wallIndex(in: p))
        XCTAssertNil(item.footprint(in: p))
    }

    func testFreeFurnitureRotationAndRecessBlock() throws {
        let p = try RenovationRoomPlan.make(shape: .rectangle, width: 5*m, depth: 4*m, height: 3*m)
        let item = RoomSchematicItem(preset: .bed, position: .free(center: .init(2*m,2*m), quarterTurns: 1))
        let points = try XCTUnwrap(item.footprint(in: p))
        XCTAssertEqual((points.map(\.x).max() ?? 0)-(points.map(\.x).min() ?? 0), 2*m)
        XCTAssertEqual((points.map(\.y).max() ?? 0)-(points.map(\.y).min() ?? 0), 1_600_000)
        let u = try RenovationRoomPlan.make(shape: .uShape, width: 5*m, depth: 4*m, height: 3*m,
                                           recessWidth: m, recessDepth: 2*m)
        var bridge = RoomSchematicItem(preset: .table, position: .free(center: .init(2_500_000,3*m), quarterTurns: 0))
        bridge.width = 4*m
        XCTAssertNil(bridge.footprint(in: u))
    }

    func testSchematicLayerPersistsAndDoesNotAffectAreas() throws {
        let p = try RenovationRoomPlan.make(shape: .rectangle, width: 5*m, depth: 4*m, height: 3*m)
        let original = try p.metrics()
        let shelf = RoomSchematicItem(preset: .cabinet, position: .wall(start: p.vertices[0], end: p.vertices[1], offset: m))
        var invalidHeight = shelf; invalidHeight.bottom = 2*m
        XCTAssertNil(invalidHeight.footprint(in: p))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = RoomBookStore(url: directory.appendingPathComponent("rooms.json"))
        try store.save([RenovationProject(name: "Ремонт", rooms: [.init(name: "Спальня", plan: p, equipment: [shelf])])])
        let loaded = try XCTUnwrap(try store.load().first?.rooms.first)
        XCTAssertEqual(loaded.equipment, [shelf])
        XCTAssertEqual(try loaded.plan.metrics(), original)
    }
}
