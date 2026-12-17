import Foundation

public enum RoomCalculationKind: String, Codable, CaseIterable {
    case paint, flooring, tiles, wallpaper
}

/// Schema-versioned store for native project calculation input. This is not a cross-OS backup.
public struct RoomCalculationDraftStore {
    public enum Failure: Error, Equatable { case unsupportedVersion, invalidData, fileTooLarge }
    public let url: URL

    private struct Key: Hashable {
        let roomID: UUID
        let kind: RoomCalculationKind
    }

    private struct Record: Codable {
        let roomID: UUID
        let kind: RoomCalculationKind
        let input: Data
        var key: Key { Key(roomID: roomID, kind: kind) }
    }

    private struct Container: Codable {
        let version: Int
        let records: [Record]
    }

    public init(url: URL) { self.url = url }

    public func read<Input: Decodable>(_ type: Input.Type, roomID: UUID, kind: RoomCalculationKind) throws -> Input? {
        let record = try readRecords().first { $0.key == Key(roomID: roomID, kind: kind) }
        guard let record else { return nil }
        return try JSONDecoder().decode(type, from: record.input)
    }

    public func save<Input: Encodable>(_ value: Input, roomID: UUID, kind: RoomCalculationKind) throws {
        let input = try JSONEncoder().encode(value)
        guard !input.isEmpty, input.count <= Self.maximumInput else { throw Failure.invalidData }
        let entry = Record(roomID: roomID, kind: kind, input: input)
        var records = try readRecords()
        if let index = records.firstIndex(where: { $0.key == entry.key }) { records[index] = entry }
        else { records.append(entry) }
        try write(records)
    }

    public func remove(roomID: UUID) throws {
        let records = try readRecords()
        let remaining = records.filter { $0.roomID != roomID }
        if remaining.count != records.count { try write(remaining) }
    }

    private static let maximumInput = 256 * 1024
    private static let maximumFile = 12 * 1024 * 1024
    private static let maximumCount = 4096

    private func readRecords() throws -> [Record] {
        let attributes: [FileAttributeKey: Any]
        do { attributes = try FileManager.default.attributesOfItem(atPath: url.path) }
        catch let err as CocoaError where err.code == .fileNoSuchFile || err.code == .fileReadNoSuchFile { return [] }
        guard let bytes = attributes[.size] as? NSNumber, bytes.int64Value <= Int64(Self.maximumFile) else {
            throw Failure.fileTooLarge
        }
        let data = try Data(contentsOf: url)
        guard data.count <= Self.maximumFile else { throw Failure.fileTooLarge }
        let file = try JSONDecoder().decode(Container.self, from: data)
        guard file.version == 1 else { throw Failure.unsupportedVersion }
        guard file.records.count <= Self.maximumCount,
              Set(file.records.map(\.key)).count == file.records.count,
              file.records.allSatisfy({ !$0.input.isEmpty && $0.input.count <= Self.maximumInput }) else { throw Failure.invalidData }
        return file.records
    }

    private func write(_ records: [Record]) throws {
        guard records.count <= Self.maximumCount else { throw Failure.invalidData }
        let out = try JSONEncoder().encode(Container(version: 1, records: records))
        guard out.count <= Self.maximumFile else { throw Failure.fileTooLarge }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try out.write(to: url, options: .atomic)
    }
}
