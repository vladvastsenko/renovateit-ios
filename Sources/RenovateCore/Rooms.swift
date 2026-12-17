import Foundation

/// Coordinates and distances are measured in integer micrometres, as on Android.
public struct RoomPoint: Codable, Equatable, Hashable {
    public var x: Int64
    public var y: Int64
    public init(_ x: Int64, _ y: Int64) { self.x = x; self.y = y }
}

public enum RoomOpeningKind: String, Codable, CaseIterable, Identifiable {
    case door, window
    public var id: String { rawValue }
}

public struct RoomOpening: Codable, Equatable, Identifiable {
    public var id = UUID()
    public var wall: Int
    public var offset: Int64
    public var width: Int64
    public var sill: Int64
    public var height: Int64
    public var kind: RoomOpeningKind
    public init(wall: Int, offset: Int64, width: Int64, sill: Int64, height: Int64, kind: RoomOpeningKind) {
        self.wall = wall; self.offset = offset; self.width = width; self.sill = sill; self.height = height; self.kind = kind
    }
}

public struct RoomObstacle: Codable, Equatable, Identifiable {
    public var id = UUID()
    public var origin: RoomPoint
    public var width: Int64
    public var depth: Int64
    public init(origin: RoomPoint, width: Int64, depth: Int64) {
        self.origin = origin; self.width = width; self.depth = depth
    }
}

public enum RoomShape: String, CaseIterable, Identifiable {
    case rectangle, lShape, uShape
    public var id: String { rawValue }
}

public enum RoomBookError: Error, Equatable {
    case dimensions, contour, opening, obstacle, invalidCollection, unsupportedVersion
}

public struct RenovationRoomPlan: Codable, Equatable {
    public static let limit: Int64 = 1_000_000_000
    public var vertices: [RoomPoint]
    public var wallHeight: Int64
    public var openings: [RoomOpening]
    public var obstacles: [RoomObstacle]
    public init(vertices: [RoomPoint], wallHeight: Int64, openings: [RoomOpening] = [], obstacles: [RoomObstacle] = []) {
        self.vertices = vertices; self.wallHeight = wallHeight; self.openings = openings; self.obstacles = obstacles
    }

    /// Main dimensions and recess dimensions are entered as lengths, not coordinates.
    public static func make(shape: RoomShape, width w: Int64, depth d: Int64, height h: Int64,
                            recessWidth a: Int64 = 0, recessDepth b: Int64 = 0) throws -> Self {
        guard [w, d, h].allSatisfy({ (1...limit).contains($0) }) else { throw RoomBookError.dimensions }
        let points: [RoomPoint]
        switch shape {
        case .rectangle:
            points = [.init(0, 0), .init(w, 0), .init(w, d), .init(0, d)]
        case .lShape:
            guard a > 0, a < w, b > 0, b < d else { throw RoomBookError.dimensions }
            points = [.init(0, 0), .init(w, 0), .init(w, d-b), .init(w-a, d-b), .init(w-a, d), .init(0, d)]
        case .uShape:
            guard a > 0, a < w-a, b > 0, b < d else { throw RoomBookError.dimensions }
            points = [.init(0, 0), .init(w, 0), .init(w, d), .init(w-a, d), .init(w-a, d-b),
                      .init(a, d-b), .init(a, d), .init(0, d)]
        }
        let p = Self(vertices: points, wallHeight: h)
        _ = try p.metrics()
        return p
    }

    public func wallLength(_ wall: Int) -> Double? {
        guard vertices.indices.contains(wall) else { return nil }
        let p = vertices[wall], q = vertices[(wall+1)%vertices.count]
        return hypot(Double(q.x)-Double(p.x), Double(q.y)-Double(p.y))
    }

    public func metrics() throws -> RenovationRoomMetrics {
        let limit = Self.limit
        func pointInRange(_ p: RoomPoint) -> Bool { (-limit...limit).contains(p.x) && (-limit...limit).contains(p.y) }
        guard (3...128).contains(vertices.count), vertices.allSatisfy(pointInRange), Set(vertices).count == vertices.count,
              (1...limit).contains(wallHeight), openings.count <= 128, obstacles.count <= 128 else {
            throw RoomBookError.contour
        }
        var twiceArea: Decimal = 0
        var perimeter = 0.0
        for i in vertices.indices {
            let j = (i+1)%vertices.count
            let a = vertices[i], b = vertices[j], c = vertices[(j+1)%vertices.count]
            if orientation(a,b,c) == 0 && ((a.x-b.x)*(c.x-b.x) + (a.y-b.y)*(c.y-b.y)) > 0 {
                throw RoomBookError.contour
            }
            twiceArea += Decimal(a.x)*Decimal(b.y) - Decimal(b.x)*Decimal(a.y)
            perimeter += wallLength(i) ?? 0
            for k in vertices.indices where k > i && k != j && (k+1)%vertices.count != i {
                if intersects(a,b,vertices[k],vertices[(k+1)%vertices.count]) { throw RoomBookError.contour }
            }
        }
        let gross = NSDecimalNumber(decimal: twiceArea < 0 ? -twiceArea : twiceArea).doubleValue/2
        guard gross > 0 else { throw RoomBookError.contour }
        var obstacleRects: [RoomRect] = []
        guard Set(obstacles.map(\.id)).count == obstacles.count, Set(openings.map(\.id)).count == openings.count else {
            throw RoomBookError.invalidCollection
        }
        for item in obstacles {
            guard pointInRange(item.origin), (1...limit).contains(item.width), (1...limit).contains(item.depth) else {
                throw RoomBookError.obstacle
            }
            let a = item.origin, c = RoomPoint(a.x+item.width, a.y+item.depth)
            let rect = RoomRect(a.x, a.y, c.x, c.y)
            guard pointInRange(c),
                  [a, RoomPoint(c.x,a.y), c, RoomPoint(a.x,c.y)].allSatisfy({ covers($0) }),
                  !vertices.indices.contains(where: {
                      rect.interiorCrossed(by: vertices[$0], vertices[($0+1)%vertices.count])
                  }) else { throw RoomBookError.obstacle }
            obstacleRects.append(rect)
        }
        var byWall: [Int: [RoomRect]] = [:]
        for item in openings {
            guard let length = wallLength(item.wall),
                  (0...limit).contains(item.offset), (1...limit).contains(item.width),
                  (0...limit).contains(item.sill), (1...limit).contains(item.height),
                  Double(item.offset+item.width) <= length,
                  item.sill+item.height <= wallHeight, item.kind != .door || item.sill == 0 else {
                throw RoomBookError.opening
            }
            byWall[item.wall, default: []].append(RoomRect(item.offset, item.sill, item.offset+item.width, item.sill+item.height))
        }
        let wall = perimeter * Double(wallHeight)
        let openingArea = byWall.values.reduce(0.0) { $0 + unionArea($1) }
        return RenovationRoomMetrics(grossFloor: gross/1e12, netFloor: max(0, gross-unionArea(obstacleRects))/1e12,
                                     perimeter: perimeter/1e6, grossWalls: wall/1e12,
                                     netWalls: max(0, wall-openingArea)/1e12)
    }

    /// Check all edge spans, not just vertices: a furniture edge may pass through a recess.
    func coversFootprint(_ outline: [RoomPoint]) -> Bool {
        guard outline.allSatisfy({ covers($0,tolerance: 2) }) else { return false }
        for i in outline.indices {
            let a = outline[i], b = outline[(i+1)%outline.count]
            let dx = Double(b.x-a.x), dy = Double(b.y-a.y)
            func projection(_ p: RoomPoint) -> Double {
                abs(dx) >= abs(dy) ? Double(p.x-a.x)/dx : Double(p.y-a.y)/dy
            }
            var cuts = [0.0,1.0]
            for j in vertices.indices {
                let c = vertices[j], d = vertices[(j+1)%vertices.count]
                let ex = Double(d.x-c.x), ey = Double(d.y-c.y)
                let ax = Double(c.x-a.x), ay = Double(c.y-a.y)
                let cross = dx*ey-dy*ex
                if cross != 0 {
                    let t = (ax*ey-ay*ex)/cross, u = (ax*dy-ay*dx)/cross
                    if t > 0, t < 1, u >= 0, u <= 1 { cuts.append(t) }
                } else if orientation(a,b,c) == 0 {
                    for p in [c,d] { let t = projection(p); if t > 0 && t < 1 { cuts.append(t) } }
                }
            }
            cuts.sort()
            for (p,q) in zip(cuts,cuts.dropFirst()) where q > p {
                let f = (p+q)/2
                let test = RoomPoint(Int64((Double(a.x)+dx*f).rounded()),Int64((Double(a.y)+dy*f).rounded()))
                guard covers(test,tolerance: 2) else { return false }
            }
        }
        return true
    }

    private func covers(_ p: RoomPoint, tolerance: Double = 0) -> Bool {
        var inside = false
        for i in vertices.indices {
            let a = vertices[i], b = vertices[(i+1)%vertices.count]
            if onSegment(p, a, b) { return true }
            if tolerance > 0 {
                let dx = Double(b.x-a.x), dy = Double(b.y-a.y)
                let norm = dx*dx+dy*dy
                if norm > 0 {
                    let x = Double(p.x-a.x), y = Double(p.y-a.y)
                    let f = max(0,min(1,(x*dx+y*dy)/norm))
                    if hypot(x-f*dx,y-f*dy) <= tolerance { return true }
                }
            }
            if (a.y > p.y) != (b.y > p.y),
               Double(p.x) < Double(a.x) + Double(b.x-a.x)*Double(p.y-a.y)/Double(b.y-a.y) {
                inside.toggle()
            }
        }
        return inside
    }
}

public struct RenovationRoomMetrics: Equatable {
    public let grossFloor: Double
    public let netFloor: Double
    public let perimeter: Double
    public let grossWalls: Double
    public let netWalls: Double
}

private func orientation(_ a: RoomPoint, _ b: RoomPoint, _ c: RoomPoint) -> Int64 {
    (b.x-a.x)*(c.y-a.y) - (b.y-a.y)*(c.x-a.x)
}
private func onSegment(_ p: RoomPoint, _ a: RoomPoint, _ b: RoomPoint) -> Bool {
    orientation(a,b,p) == 0 && (min(a.x,b.x)...max(a.x,b.x)).contains(p.x) &&
        (min(a.y,b.y)...max(a.y,b.y)).contains(p.y)
}
private func intersects(_ a: RoomPoint, _ b: RoomPoint, _ c: RoomPoint, _ d: RoomPoint) -> Bool {
    let p = orientation(a,b,c), q = orientation(a,b,d), r = orientation(c,d,a), s = orientation(c,d,b)
    if p == 0 && onSegment(c,a,b) || q == 0 && onSegment(d,a,b) || r == 0 && onSegment(a,c,d) || s == 0 && onSegment(b,c,d) {
        return true
    }
    return ((p < 0 && q > 0) || (p > 0 && q < 0)) && ((r < 0 && s > 0) || (r > 0 && s < 0))
}

private struct RoomRect {
    let x1: Int64, y1: Int64, x2: Int64, y2: Int64
    init(_ x1: Int64, _ y1: Int64, _ x2: Int64, _ y2: Int64) {
        self.x1 = x1; self.y1 = y1; self.x2 = x2; self.y2 = y2
    }
    func interiorCrossed(by a: RoomPoint, _ b: RoomPoint) -> Bool {
        var lower = 0.0, upper = 1.0
        for (start, end, minValue, maxValue) in [(a.x,b.x,x1,x2),(a.y,b.y,y1,y2)] {
            if start == end {
                if start <= minValue || start >= maxValue { return false }
                continue
            }
            let d = Double(end-start)
            let t1 = Double(minValue-start)/d, t2 = Double(maxValue-start)/d
            lower = max(lower,min(t1,t2))
            upper = min(upper,max(t1,t2))
            if lower >= upper { return false }
        }
        return lower < upper
    }
}

/// Rectangle union by x-slab; overlapping openings and obstacles are deducted only once.
private func unionArea(_ rects: [RoomRect]) -> Double {
    let xs = Set(rects.flatMap { [$0.x1,$0.x2] }).sorted()
    var total = 0.0
    for (x1,x2) in zip(xs,xs.dropFirst()) {
        let spans = rects.filter { $0.x1 <= x1 && $0.x2 >= x2 }.sorted { $0.y1 < $1.y1 }
        var last: Int64?, covered: Int64 = 0
        for interval in spans {
            let from = max(interval.y1,last ?? interval.y1)
            covered += max(0,interval.y2-from)
            last = max(last ?? interval.y2,interval.y2)
        }
        total += Double(covered)*Double(x2-x1)
    }
    return total
}

public struct RenovationRoom: Codable, Equatable, Identifiable {
    public let id: UUID
    public var name: String
    public var plan: RenovationRoomPlan
    // Optional on disk so books saved before the equipment editor still reopen.
    public var equipment: [RoomSchematicItem]?
    public init(name: String, plan: RenovationRoomPlan, id: UUID = UUID(), equipment: [RoomSchematicItem]? = nil) {
        self.id = id; self.name = name; self.plan = plan; self.equipment = equipment
    }
}

public struct RenovationProject: Codable, Equatable, Identifiable {
    public let id: UUID
    public var name: String
    public var rooms: [RenovationRoom]
    public init(name: String, rooms: [RenovationRoom] = [], id: UUID = UUID()) {
        self.id = id; self.name = name; self.rooms = rooms
    }
}

public struct RoomBookStore {
    private struct Book: Codable {
        let version: Int
        let projects: [RenovationProject]
    }
    private static let maxBytes = 16_000_000
    public let url: URL
    public init(url: URL) { self.url = url }

    public func load() throws -> [RenovationProject] {
        let read: FileHandle
        do { read = try FileHandle(forReadingFrom: url) }
        catch let e as NSError where e.domain == NSCocoaErrorDomain && (e.code == NSFileNoSuchFileError || e.code == NSFileReadNoSuchFileError) { return [] }
        defer { try? read.close() }
        guard let data = try read.read(upToCount: Self.maxBytes+1), data.count <= Self.maxBytes else { throw RoomBookError.invalidCollection }
        let book = try JSONDecoder().decode(Book.self, from: data)
        guard book.version == 1 else { throw RoomBookError.unsupportedVersion }
        try validate(book.projects)
        return book.projects
    }

    /// A failed validation or write never replaces the previous book.
    public func save(_ projects: [RenovationProject]) throws {
        try validate(projects)
        let data = try JSONEncoder().encode(Book(version: 1, projects: projects))
        guard data.count <= Self.maxBytes else { throw RoomBookError.invalidCollection }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    private func validate(_ projects: [RenovationProject]) throws {
        let rooms = projects.flatMap(\.rooms)
        func validName(_ s: String) -> Bool { s.count <= 120 && !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard projects.count <= 1024, rooms.count <= 4096,
              Set(projects.map(\.id)).count == projects.count, Set(rooms.map(\.id)).count == rooms.count,
              projects.allSatisfy({ validName($0.name) }), rooms.allSatisfy({ validName($0.name) }) else {
            throw RoomBookError.invalidCollection
        }
        for room in rooms {
            _ = try room.plan.metrics()
            let equipment = room.equipment ?? []
            guard equipment.count <= 128, Set(equipment.map(\.id)).count == equipment.count,
                  equipment.allSatisfy(\.structurallyValid) else { throw RoomBookError.invalidCollection }
        }
    }
}
