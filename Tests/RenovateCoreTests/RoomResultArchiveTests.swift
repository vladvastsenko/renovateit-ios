import Foundation
import XCTest
@testable import RenovateCore

final class RoomResultArchiveTests: XCTestCase {
    // Foundation-level fixture tests only signature/bytes. PDF rendering is separate.
    private let first = Data("%PDF-1.4\nolder result".utf8)
    private let second = Data("%PDF-1.4\nnew result".utf8)

    func testKeepsIndependentImmutableResultsAndDeletesOnlyTheChosenResult() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let archive = RoomResultArchive(directory: directory)
        let a = UUID(), b = UUID()
        XCTAssertTrue(try archive.entries(roomID: a).isEmpty)
        let old = try archive.save(first, roomID: a, kind: .wallpaper)
        let new = try archive.save(second, roomID: a, kind: .wallpaper)
        _ = try archive.save(second, roomID: b, kind: .paint)
        XCTAssertNotEqual(old, new)
        XCTAssertEqual(try Data(contentsOf: old), first)
        XCTAssertEqual(try Data(contentsOf: new), second)
        let reopened = RoomResultArchive(directory: directory)
        let entries = try reopened.entries(roomID: a)
        XCTAssertEqual(entries.count, 2)
        let chosen = try XCTUnwrap(entries.first { $0.url.lastPathComponent == new.lastPathComponent })
        try reopened.remove(roomID: a, kind: chosen.kind, id: chosen.id)
        XCTAssertEqual(try reopened.entries(roomID: a).map(\.url.lastPathComponent), [old.lastPathComponent])
        try reopened.removeRoom(a)
        try reopened.removeRoom(a)
        XCTAssertTrue(try reopened.entries(roomID: a).isEmpty)
        XCTAssertEqual(try reopened.entries(roomID: b).count, 1)
    }

    func testRejectsWrongSignatureWithoutCreatingAResult() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let archive = RoomResultArchive(directory: directory), id = UUID()
        _ = try archive.save(first, roomID: id, kind: .tiles)
        XCTAssertThrowsError(try archive.save(Data("not a PDF".utf8), roomID: id, kind: .tiles))
        XCTAssertEqual(try archive.entries(roomID: id).count, 1)
    }
}
