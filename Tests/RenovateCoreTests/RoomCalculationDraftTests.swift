import Foundation
import XCTest
@testable import RenovateCore

final class RoomCalculationDraftTests: XCTestCase {
    func testKeepsRoomAndCalculatorInputsSeparate() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = RoomCalculationDraftStore(url: folder.appendingPathComponent("drafts.json"))
        let a = UUID(), b = UUID()
        XCTAssertNil(try store.read(String.self, roomID: a, kind: .paint))
        try store.save("first", roomID: a, kind: .paint)
        try store.save("second", roomID: a, kind: .wallpaper)
        try store.save("third", roomID: b, kind: .paint)
        try store.save("updated", roomID: a, kind: .paint)
        XCTAssertEqual(try store.read(String.self, roomID: a, kind: .paint), "updated")
        XCTAssertEqual(try store.read(String.self, roomID: a, kind: .wallpaper), "second")
        try store.remove(roomID: a)
        XCTAssertNil(try store.read(String.self, roomID: a, kind: .paint))
        XCTAssertEqual(try store.read(String.self, roomID: b, kind: .paint), "third")
    }

    func testUnsupportedVersionIsNotOverwritten() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let source = Data(#"{"version":99,"records":[]}"#.utf8)
        try source.write(to: url)
        let store = RoomCalculationDraftStore(url: url)
        XCTAssertThrowsError(try store.save("wrong", roomID: UUID(), kind: .paint))
        XCTAssertEqual(try Data(contentsOf: url), source)
    }
}
