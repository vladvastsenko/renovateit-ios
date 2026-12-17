import Foundation

/// Furniture and fittings are drawn independently of measured/finished surfaces.
public enum RoomEquipmentPreset: String, Codable, CaseIterable, Identifiable {
    case vanity, toilet, shower, washer, dryer, cabinet, mirror, radiator, saunaBench, saunaHeater
    case socket, lightSwitch, custom, sofa, armchair, bed, table, chair, desk, fridge, stove, dishwasher, bathtub, wardrobe
    public var id: String { rawValue }
    public var size: (width: Int64, depth: Int64, height: Int64, bottom: Int64) {
        let mm: (Int64,Int64,Int64,Int64)
        switch self {
        case .vanity: mm = (800,450,600,250)
        case .toilet: mm = (400,650,800,0)
        case .shower: mm = (900,900,2000,0)
        case .washer: mm = (600,600,850,0)
        case .dryer: mm = (600,600,850,850)
        case .cabinet: mm = (350,350,1800,0)
        case .mirror: mm = (800,50,700,1100)
        case .radiator: mm = (600,100,600,150)
        case .saunaBench: mm = (1000,550,100,1050)
        case .saunaHeater: mm = (450,450,700,0)
        case .socket, .lightSwitch: mm = (80,30,80,1000)
        case .custom: mm = (500,500,500,0)
        case .sofa: mm = (2000,850,850,0)
        case .armchair: mm = (850,850,850,0)
        case .bed: mm = (1600,2000,550,0)
        case .table: mm = (1200,750,750,0)
        case .chair: mm = (450,500,850,0)
        case .desk: mm = (1200,600,750,0)
        case .fridge: mm = (600,650,1800,0)
        case .stove: mm = (600,600,900,0)
        case .dishwasher: mm = (600,600,850,0)
        case .bathtub: mm = (1700,750,550,0)
        case .wardrobe: mm = (1200,600,2000,0)
        }
        return (mm.0*1000,mm.1*1000,mm.2*1000,mm.3*1000)
    }
}

public enum RoomEquipmentPosition: Codable, Equatable {
    case wall(start: RoomPoint, end: RoomPoint, offset: Int64)
    case free(center: RoomPoint, quarterTurns: Int)
}

public struct RoomSchematicItem: Identifiable, Codable, Equatable {
    public var id: UUID
    public var preset: RoomEquipmentPreset
    public var position: RoomEquipmentPosition
    public var width: Int64
    public var depth: Int64
    public var height: Int64
    public var bottom: Int64

    public init(preset: RoomEquipmentPreset, position: RoomEquipmentPosition, id: UUID = UUID()) {
        self.id = id; self.preset = preset; self.position = position
        let size = preset.size
        width = size.width; depth = size.depth; height = size.height; bottom = size.bottom
    }

    /// The original wall endpoints must still exist: editing the perimeter cannot silently move an item.
    public func wallIndex(in plan: RenovationRoomPlan) -> Int? {
        guard case let .wall(start,end,_) = position else { return nil }
        return plan.vertices.indices.first { plan.vertices[$0] == start && plan.vertices[($0+1)%plan.vertices.count] == end }
    }

    public var structurallyValid: Bool {
        let limit = RenovationRoomPlan.limit
        func valid(_ p: RoomPoint) -> Bool { (-limit...limit).contains(p.x) && (-limit...limit).contains(p.y) }
        guard [width,depth,height].allSatisfy({ (1...limit).contains($0) }), (0...limit).contains(bottom) else { return false }
        switch position {
        case let .wall(start,end,offset): return valid(start) && valid(end) && start != end && (0...limit).contains(offset)
        case let .free(center,turns): return valid(center) && (0...3).contains(turns)
        }
    }

    public func footprint(in plan: RenovationRoomPlan) -> [RoomPoint]? {
        let bound = RenovationRoomPlan.limit
        guard structurallyValid, bottom+height <= plan.wallHeight, (3...128).contains(plan.vertices.count),
              plan.vertices.allSatisfy({ (-bound...bound).contains($0.x) && (-bound...bound).contains($0.y) }) else { return nil }
        let points: [(Double,Double)]
        switch position {
        case let .free(center,turns):
            let a = Double(width)/2, b = Double(depth)/2
            points = [(-a,-b),(a,-b),(a,b),(-a,b)].map { x,y in
                let v: (Double,Double)
                switch turns {
                case 0: v = (x,y)
                case 1: v = (-y,x)
                case 2: v = (-x,-y)
                default: v = (y,-x)
                }
                return (Double(center.x)+v.0,Double(center.y)+v.1)
            }
        case let .wall(start,end,offset):
            guard let index = wallIndex(in: plan), let length = plan.wallLength(index), length > 0,
                  Double(offset+width) <= length else { return nil }
            let ux = Double(end.x-start.x)/length, uy = Double(end.y-start.y)/length
            let sum = plan.vertices.indices.reduce(Decimal.zero) { total,i in
                let a = plan.vertices[i], b = plan.vertices[(i+1)%plan.vertices.count]
                return total + Decimal(a.x)*Decimal(b.y) - Decimal(b.x)*Decimal(a.y)
            }
            let sign: Double = sum > 0 ? 1 : -1
            let originX = Double(start.x)
            let originY = Double(start.y)
            let inwardX = -sign * uy
            let inwardY = sign * ux
            let offsets: [(Int64, Int64)] = [(offset, 0), (offset + width, 0),
                                             (offset + width, depth), (offset, depth)]
            points = offsets.map { pair -> (Double, Double) in
                let along = Double(pair.0)
                let inward = Double(pair.1)
                let x = originX + ux * along + inwardX * inward
                let y = originY + uy * along + inwardY * inward
                return (x, y)
            }
        }
        let limit = Double(RenovationRoomPlan.limit)
        guard points.allSatisfy({ abs($0.0) <= limit && abs($0.1) <= limit }) else { return nil }
        let p = points.map { RoomPoint(Int64($0.0.rounded()),Int64($0.1.rounded())) }
        guard Set(p).count == 4, plan.coversFootprint(p) else { return nil }
        return p
    }
}
