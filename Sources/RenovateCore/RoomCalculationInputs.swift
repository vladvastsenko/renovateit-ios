import Foundation

/// Transfer only geometry the target calculator can represent without silently truncating the room.
public enum RoomCalculationInputs {
    public struct Rectangle: Equatable {
        public let width: Int64
        public let length: Int64
        public let minX: Int64
        public let minY: Int64
    }

    public static func rectangle(_ plan: RenovationRoomPlan, allowingObstacles: Bool) -> Rectangle? {
        guard (try? plan.metrics()) != nil, plan.vertices.count == 4,
              allowingObstacles || plan.obstacles.isEmpty,
              let loX = plan.vertices.map(\.x).min(), let hiX = plan.vertices.map(\.x).max(),
              let loY = plan.vertices.map(\.y).min(), let hiY = plan.vertices.map(\.y).max(),
              loX < hiX && loY < hiY else { return nil }
        let corners: Set<RoomPoint> = [.init(loX, loY), .init(hiX, loY), .init(hiX, hiY), .init(loX, hiY)]
        guard Set(plan.vertices) == corners else { return nil }
        return Rectangle(width: hiX - loX, length: hiY - loY, minX: loX, minY: loY)
    }

    public struct Wall: Equatable {
        public struct Hole: Equatable {
            public let x: Int
            public let y: Int
            public let width: Int
            public let height: Int
        }
        public let width: Int
        public let height: Int
        public let holes: [Hole]
    }

    /// The wallpaper engine's grid uses whole millimetres. Round a wall out and an opening in
    /// so conversion does not remove a strip of actual wall and understate wallpaper demand.
    public static func wallpaperWalls(_ plan: RenovationRoomPlan) -> [Wall]? {
        guard (try? plan.metrics()) != nil, plan.vertices.count <= 32 else { return nil }
        func ceilMM(_ um: Int64) -> Int { Int((um + 999) / 1000) }
        let height = ceilMM(plan.wallHeight)
        var walls: [Wall] = []
        for i in plan.vertices.indices {
            guard let length = plan.wallLength(i) else { return nil }
            let openings = plan.openings.filter { $0.wall == i }
            guard openings.count <= 32 else { return nil }
            let holes = openings.compactMap { opening -> Wall.Hole? in
                let top = plan.wallHeight - opening.sill - opening.height
                let x = ceilMM(opening.offset), y = ceilMM(top)
                let width = Int((opening.offset + opening.width) / 1000) - x
                let height = Int((top + opening.height) / 1000) - y
                guard width > 0, height > 0 else { return nil }
                return .init(x: x, y: y, width: width, height: height)
            }
            walls.append(.init(width: Int(ceil(length / 1000)), height: height, holes: holes))
        }
        return walls
    }
}
