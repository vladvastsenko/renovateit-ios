import Foundation

/// Immutable PDF snapshots. Paths contain only typed IDs and calculation kinds.
public struct RoomResultArchive {
    public struct Entry: Identifiable {
        public let id: UUID
        public let kind: RoomCalculationKind
        public let date: Date
        public let url: URL
    }

    public enum ArchiveError: Error { case invalidPDF, tooLarge }

    private static let maximumSize = 32 * 1024 * 1024
    private static let pdfMagic = Data("%PDF-".utf8)
    private let directory: URL
    public init(directory: URL) { self.directory = directory }

    @discardableResult
    public func save(_ data: Data, roomID: UUID, kind: RoomCalculationKind) throws -> URL {
        guard data.starts(with: Self.pdfMagic) else { throw ArchiveError.invalidPDF }
        guard data.count <= Self.maximumSize else { throw ArchiveError.tooLarge }
        let folder = roomDirectory(roomID)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = fileURL(roomID: roomID, kind: kind, id: UUID())
        try data.write(to: url, options: .atomic)
        return url
    }

    public func entries(roomID: UUID) throws -> [Entry] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey]
        let urls: [URL]
        do {
            urls = try FileManager.default.contentsOfDirectory(at: roomDirectory(roomID),
                         includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return []
        }
        let entries: [Entry] = urls.compactMap { url in
            guard url.pathExtension == "pdf", let values = try? url.resourceValues(forKeys: Set(keys)),
                  values.isRegularFile == true, values.isSymbolicLink != true
            else { return nil }
            let parts = url.deletingPathExtension().lastPathComponent.split(separator: "_")
            guard parts.count == 2, let kind = RoomCalculationKind(rawValue: String(parts[0])),
                  let id = UUID(uuidString: String(parts[1])) else { return nil }
            return Entry(id: id, kind: kind, date: values.contentModificationDate ?? .distantPast, url: url)
        }
        return entries.sorted { $0.date == $1.date ? $0.id.uuidString < $1.id.uuidString : $0.date > $1.date }
    }

    public func remove(roomID: UUID, kind: RoomCalculationKind, id: UUID) throws {
        try removeIfPresent(fileURL(roomID: roomID, kind: kind, id: id))
    }

    public func removeRoom(_ roomID: UUID) throws { try removeIfPresent(roomDirectory(roomID)) }

    private func roomDirectory(_ roomID: UUID) -> URL {
        directory.appendingPathComponent(roomID.uuidString, isDirectory: true)
    }

    private func fileURL(roomID: UUID, kind: RoomCalculationKind, id: UUID) -> URL {
        roomDirectory(roomID).appendingPathComponent("\(kind.rawValue)_\(id.uuidString).pdf")
    }

    private func removeIfPresent(_ url: URL) throws {
        do { try FileManager.default.removeItem(at: url) }
        catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile { }
    }
}
