import Foundation

public enum TilePattern: String, CaseIterable, Identifiable, Sendable {
    case straight, half, third, herringbone
    public var id: String { rawValue }
}

public enum TileLayoutError: Error, Sendable { case invalidInput, tooManyCells, noLayout }

/// Sizes are integral micrometres, as in the Android calculator.
public struct TileSpec: Sendable {
    public var width, height, joint, kerf, narrow, perPack: Int
    public var reserve, packPrice: Decimal

    public init(width: Int, height: Int, joint: Int = 0, kerf: Int = 0,
                narrow: Int = 0, perPack: Int, reserve: Decimal = 0, packPrice: Decimal = 0) {
        self.width = width; self.height = height; self.joint = joint; self.kerf = kerf
        self.narrow = narrow; self.perPack = perPack; self.reserve = reserve; self.packPrice = packPrice
    }
}

public struct TilePlacement: Equatable, Sendable {
    public var pattern: TilePattern
    public var angle: Double
    public var shiftX, shiftY: Int
    public var centered, startAtFloor: Bool

    public init(pattern: TilePattern = .straight, angle: Double = 0, shiftX: Int = 0,
                shiftY: Int = 0, centered: Bool = false, startAtFloor: Bool = false) {
        self.pattern = pattern; self.angle = angle; self.shiftX = shiftX; self.shiftY = shiftY
        self.centered = centered; self.startAtFloor = startAtFloor
    }
}

public struct TilePoint: Sendable {
    public let x, y: Double
    fileprivate init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
}

/// Rectangular hole/obstacle measured from the surface's top-left corner, in micrometres.
public struct TileCutout: Sendable {
    public let x, y, width, height: Int
    public init(x: Int, y: Int, width: Int, height: Int) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }
}

public struct TilePiece: Identifiable, Sendable {
    public let id, width, height: Int
    /// Convex fragments of one connected piece, excluding openings and splitting at no area.
    public let polygons: [[TilePoint]]
    public let full, reusableRectangle, narrow, belowHalf: Bool
    public let areaM2: Double
}

public struct TileCut: Identifiable, Sendable {
    public let id, stock, x, y, width, height: Int
}

public struct TileLayout: Sendable {
    public let spec: TileSpec
    public let placement: TilePlacement
    public let pieces: [TilePiece]
    public let cuts: [TileCut]
    public let stock, packs, purchasedTiles: Int
    public let installedM2: Double
    public let surfaceWidth, surfaceHeight: Int
    public let cost: Decimal
    public var full: Int { pieces.filter(\.full).count }
    public var trimmed: Int { pieces.count - full }
    public var narrow: Int { pieces.filter(\.narrow).count }
    public var belowHalf: Int { pieces.filter(\.belowHalf).count }
    public var reviewPieces: Int { pieces.filter { !$0.reusableRectangle }.count }
    public var reused: Int { pieces.count - stock }
}

public enum TileEstimator {
    private static let eps = 0.00001
    private static let maxDimension = 1_000_000_000
    private static let areaDivisor = 1e12

    /// A finite comparison, ranked for usable edge cuts before packs/price, matching Android.
    public static func compare(width: Int, height: Int, spec: TileSpec, placement: TilePlacement,
                               cutouts: [TileCutout] = []) throws -> [TileLayout] {
        let baseline = try layout(width: width, height: height, spec: spec, placement: placement, cutouts: cutouts)
        if placement.startAtFloor { return [baseline] }
        let x = (spec.width + spec.joint) / 2, y = (spec.height + spec.joint) / 2
        let shifts = [(0, 0), (x, 0), (0, y), (x, y)]
        let alternate = shifts.map {
            TilePlacement(pattern: placement.pattern, angle: placement.angle, shiftX: $0.0, shiftY: $0.1, centered: true)
        } + [TilePlacement(pattern: placement.pattern, angle: (placement.angle + 90).truncatingRemainder(dividingBy: 360),
                           centered: true)]
        var visited = [placement]
        var results = [baseline]
        for candidate in alternate where !visited.contains(candidate) {
            visited.append(candidate)
            try Task.checkCancellation()
            if let result = try? layout(width: width, height: height, spec: spec, placement: candidate, cutouts: cutouts) {
                results.append(result)
            }
        }
        func priority(_ r: TileLayout) -> [Int] {
            let centered = r.placement.centered && r.placement.shiftX == 0 && r.placement.shiftY == 0
            return [r.narrow, r.belowHalf, centered ? 0 : 1, r.packs, r.stock, r.trimmed]
        }
        return results.enumerated().sorted {
            let a = priority($0.element), b = priority($1.element)
            return a == b ? $0.offset < $1.offset : a.lexicographicallyPrecedes(b)
        }.map(\.element)
    }

    /// One rectangular floor or wall elevation. The grid may be rotated; every cell
    /// is clipped against the surface polygon in grid space.
    public static func layout(width: Int, height: Int, spec: TileSpec, placement: TilePlacement,
                              cutouts: [TileCutout] = []) throws -> TileLayout {
        guard (1...(maxDimension * 3)).contains(width), (1...(maxDimension * 3)).contains(height),
              (1...maxDimension).contains(spec.width), (1...maxDimension).contains(spec.height),
              (0...min(spec.width, spec.height)).contains(spec.joint),
              (0...min(spec.width, spec.height)).contains(spec.kerf),
              (0...maxDimension).contains(spec.narrow), (1...100_000).contains(spec.perPack),
              !spec.reserve.isNaN, (0...1000).contains(spec.reserve), !spec.packPrice.isNaN,
              (0...1_000_000).contains(spec.packPrice), placement.angle.isFinite, (-360...360).contains(placement.angle),
              (-maxDimension...maxDimension).contains(placement.shiftX), (-maxDimension...maxDimension).contains(placement.shiftY),
              !placement.startAtFloor || (placement.angle == 0 && placement.centered && placement.shiftX == 0 && placement.shiftY == 0)
        else { throw TileLayoutError.invalidInput }
        guard cutouts.count <= 32, cutouts.allSatisfy({
            $0.x >= 0 && $0.x < width && $0.y >= 0 && $0.y < height &&
            $0.width > 0 && $0.width <= width-$0.x && $0.height > 0 && $0.height <= height-$0.y
        }) else { throw TileLayoutError.invalidInput }
        let angle = placement.angle * Double.pi / 180
        let c = cos(angle), s = sin(angle)
        let w = Double(width), h = Double(height)
        func toGrid(_ p: TilePoint) -> TilePoint { TilePoint(c*p.x+s*p.y, -s*p.x+c*p.y) }
        func toWorld(_ p: TilePoint) -> TilePoint { TilePoint(c*p.x-s*p.y, s*p.x+c*p.y) }
        let outline = [TilePoint(0,0), TilePoint(w,0), TilePoint(w,h), TilePoint(0,h)].map(toGrid)
        let b = bounds(outline)
        let voids = cutouts.map { hole -> (shape: [TilePoint], bounds: Bounds) in
            let x = Double(hole.x), y = Double(hole.y), xmax = Double(hole.x+hole.width), ymax = Double(hole.y+hole.height)
            let shape = [TilePoint(x,y), TilePoint(xmax,y), TilePoint(xmax,ymax), TilePoint(x,ymax)].map(toGrid)
            return (shape,bounds(shape))
        }
        let dw = Double(spec.width), dh = Double(spec.height)
        let px = spec.width + spec.joint, py = spec.height + spec.joint
        let pitchX = Double(px), pitchY = Double(py)
        let rowPeriod = placement.pattern == .half ? 2 : placement.pattern == .third ? 3 : 1

        func phase(_ span: Double, _ dimension: Double, _ pitch: Double) -> Double {
            placement.pattern == .straight ? balancedPhase(span, dimension, pitch) : (span-dimension)/2
        }
        let sx = b.minX + (placement.centered ? phase(b.width,dw,pitchX) : 0) + Double(mod(placement.shiftX,px))
        let sy = placement.startAtFloor ? h-dh :
            b.minY + (placement.centered ? phase(b.height,dh,pitchY) : 0) + Double(mod(placement.shiftY,py*rowPeriod))
        var pieces = [TilePiece]()
        func addCell(_ x: Double, _ y: Double, vertical: Bool = false) throws {
            let cw = vertical ? dh : dw, ch = vertical ? dw : dh
            guard x < b.maxX, x+cw > b.minX, y < b.maxY, y+ch > b.minY else { return }
            let p = clip(outline, x:x, y:y, width:cw, height:ch)
            guard p.count >= 3 else { return }
            guard polygonArea(p) > eps else { return }
            var fragments = [p]
            for hole in voids where x < hole.bounds.maxX && x+cw > hole.bounds.minX &&
                y < hole.bounds.maxY && y+ch > hole.bounds.minY {
                fragments = fragments.flatMap { subtract(hole.shape, from:$0) }
                if fragments.isEmpty { return }
                guard fragments.count <= 256 else { throw TileLayoutError.tooManyCells }
            }
            for group in connectedPieces(fragments) {
                let e = bounds(group.flatMap { $0 }), area = group.reduce(0) { $0 + polygonArea($1) }
                guard e.width > eps, e.height > eps, area > eps else { continue }
                let rectangle = abs(area - e.width * e.height) <= max(eps, area * 1e-12)
                let full = rectangle && abs(e.width-cw) < eps && abs(e.height-ch) < eps
                let pw = snapUp(vertical ? e.height : e.width, spec.width)
                let ph = snapUp(vertical ? e.width : e.height, spec.height)
                let half = !full && (placement.startAtFloor ? Double(vertical ? ph : pw)*2 < cw : pw*2 < spec.width || ph*2 < spec.height)
                let narrow = !full && (half || (placement.startAtFloor ? (vertical ? ph : pw) : min(pw,ph)) < spec.narrow)
                guard pieces.count < 100_000 else { throw TileLayoutError.tooManyCells }
                pieces.append(TilePiece(id: pieces.count+1, width: pw, height: ph, polygons: group.map { $0.map(toWorld) },
                                        full: full, reusableRectangle: rectangle, narrow: narrow, belowHalf: half,
                                        areaM2: area/areaDivisor))
            }
        }

        if placement.pattern == .herringbone {
            let l = max(pitchX,pitchY), sw = min(pitchX,pitchY)
            guard l > sw else { throw TileLayoutError.invalidInput }
            let period = 2*max(px,py)
            let ox = b.minX + (placement.centered ? (b.width-dw)/2 : 0) + Double(mod(placement.shiftX,period))
            let oy = placement.startAtFloor ? h-dh : b.minY + (placement.centered ? (b.height-dh)/2 : 0) + Double(mod(placement.shiftY,period))
            let loX = b.minX-ox, loY = b.minY-oy, hiX = b.maxX-ox, hiY = b.maxY-oy
            let first = Int(floor((loX+loY-2*l-sw)/(2*l))), last = Int(ceil((hiX+hiY)/(2*l)))
            guard last >= first, last-first+1 <= 100_000 else { throw TileLayoutError.tooManyCells }
            var visits = 0
            for m in first...last {
                try Task.checkCancellation()
                for vertical in [false,true] {
                    let bx = Double(m)*l + (vertical ? l : 0), by = Double(m)*l
                    let dx = vertical ? sw : l, dy = vertical ? l : sw
                    let k0 = Int(floor(max((loX-bx-dx)/sw,(by-hiY)/sw)))
                    let k1 = Int(ceil(min((hiX-bx)/sw,(by+dy-loY)/sw)))
                    if k1 < k0 { continue }
                    visits += k1-k0+1
                    guard visits <= 100_000 else { throw TileLayoutError.tooManyCells }
                    for k in k0...k1 {
                        let x = bx+Double(k)*sw, y = by-Double(k)*sw
                        if x < hiX && x+dx > loX && y < hiY && y+dy > loY {
                            try addCell(ox+x, oy+y, vertical: vertical != (spec.width < spec.height))
                        }
                    }
                }
            }
        } else {
            let first = Int(floor((b.minY-sy-dh)/pitchY)), last = Int(ceil((b.maxY-sy)/pitchY))
            let columns = Int(ceil(b.width/pitchX))+5
            guard last >= first, last-first+1 <= 20_000, columns <= 20_000,
                  (last-first+1)*columns <= 20_000 else { throw TileLayoutError.tooManyCells }
            for row in first...last {
                try Task.checkCancellation()
                let x0 = sx + Double(mod(row,rowPeriod))*pitchX/Double(rowPeriod)
                let y = sy + Double(row)*pitchY
                let low = Int(floor((b.minX-x0-dw)/pitchX)), high = Int(ceil((b.maxX-x0)/pitchX))
                for col in low...high { try addCell(x0+Double(col)*pitchX,y) }
            }
        }

        guard !pieces.isEmpty else { throw TileLayoutError.noLayout }
        let (cuts, stock) = try planCuts(pieces, spec)
        var rawPacks = Decimal(stock)*(1+spec.reserve/100)/Decimal(spec.perPack), rounded = Decimal()
        NSDecimalRound(&rounded,&rawPacks,0,.up)
        let packs = NSDecimalNumber(decimal: rounded).intValue
        return TileLayout(spec:spec, placement:placement, pieces:pieces, cuts:cuts, stock:stock, packs:packs,
                          purchasedTiles:packs*spec.perPack, installedM2:pieces.reduce(0){$0+$1.areaM2},
                          surfaceWidth:width, surfaceHeight:height,cost:Decimal(packs)*spec.packPrice)
    }

    private static func mod(_ a: Int, _ b: Int) -> Int { let r = a%b; return r < 0 ? r+b : r }
    private static func snapUp(_ x: Double, _ bound: Int) -> Int {
        let nearest = x.rounded()
        return min(bound,max(1, Int(abs(x-nearest) < eps ? nearest : ceil(x))))
    }
    private struct Bounds {
        let minX, minY, maxX, maxY: Double
        var width: Double { maxX-minX }
        var height: Double { maxY-minY }
    }
    private static func bounds(_ points: [TilePoint]) -> Bounds {
        Bounds(minX:points.map(\.x).min()!,minY:points.map(\.y).min()!,
               maxX:points.map(\.x).max()!,maxY:points.map(\.y).max()!)
    }

    private static func balancedPhase(_ span: Double, _ dimension: Double, _ pitch: Double) -> Double {
        let center = (span-dimension)/2
        if span <= dimension { return center }
        func score(_ phase: Double) -> (cut: Double, gap: Double) {
            let first = floor((-phase-dimension)/pitch)+1
            let last = ceil((span-phase)/pitch)-1
            if last < first { return (0,span) }
            let left = phase+first*pitch, right = phase+last*pitch
            func cut(_ x: Double) -> Double { max(0,min(span,x+dimension)-max(0,x)) }
            return (min(cut(left),cut(right)),max(0,left)+max(0,span-right-dimension))
        }
        let a = score(center), b = score(center+pitch/2)
        if (a.gap <= eps) != (b.gap <= eps) { return a.gap <= eps ? center : center+pitch/2 }
        if a.cut != b.cut { return a.cut > b.cut ? center : center+pitch/2 }
        return a.gap <= b.gap ? center : center+pitch/2
    }

    private static func halfPlane(_ input: [TilePoint], by value: (TilePoint)->Double) -> [TilePoint] {
        guard var prev = input.last else { return [] }
        var a = value(prev), output = [TilePoint]()
        for next in input {
            let b = value(next)
            if (a >= 0) != (b >= 0) {
                let t = a/(a-b)
                output.append(TilePoint(prev.x+t*(next.x-prev.x),prev.y+t*(next.y-prev.y)))
            }
            if b >= 0 { output.append(next) }
            a = b; prev = next
        }
        return output
    }

    private static func clip(_ points: [TilePoint], x: Double, y: Double, width: Double, height: Double) -> [TilePoint] {
        let left = halfPlane(points){ $0.x-x }, right = halfPlane(left){ x+width-$0.x }
        let top = halfPlane(right){ $0.y-y }
        return halfPlane(top){ y+height-$0.y }
    }

    /// The intersection left after all four half planes is the discarded void. Each
    /// rejected exterior part is disjoint by construction, including overlapping voids.
    private static func subtract(_ hole: [TilePoint], from origin: [TilePoint]) -> [[TilePoint]] {
        var inner = origin, exterior = [[TilePoint]]()
        for i in hole.indices {
            let p = hole[i], q = hole[(i+1)%hole.count]
            func side(_ v: TilePoint) -> Double { (q.x-p.x)*(v.y-p.y)-(q.y-p.y)*(v.x-p.x) }
            let outer = halfPlane(inner) { -side($0) }
            if outer.count >= 3, polygonArea(outer) > eps { exterior.append(outer) }
            inner = halfPlane(inner,by:side)
            // No intersection with this hole: preserve the unsplit source.
            if inner.count < 3 || polygonArea(inner) <= eps { return [origin] }
        }
        return exterior
    }

    private static func connectedPieces(_ fragments: [[TilePoint]]) -> [[[TilePoint]]] {
        if fragments.count <= 1 { return [fragments] }
        func sharedEdge(_ a: [TilePoint], _ b: [TilePoint]) -> Bool {
            for i in a.indices {
                let p = a[i], q = a[(i+1)%a.count]
                let dx = q.x-p.x, dy = q.y-p.y, length = hypot(dx,dy)
                if length <= eps { continue }
                func onLine(_ v: TilePoint) -> Bool { abs(dx*(v.y-p.y)-dy*(v.x-p.x)) <= eps*length }
                func projection(_ v: TilePoint) -> Double { ((v.x-p.x)*dx+(v.y-p.y)*dy)/length }
                for j in b.indices {
                    let r = b[j], s = b[(j+1)%b.count]
                    guard onLine(r), onLine(s) else { continue }
                    let f = projection(r), g = projection(s)
                    if min(length,max(f,g))-max(0,min(f,g)) > eps { return true }
                }
            }
            return false
        }
        var remaining = Set(fragments.indices), groups = [[[TilePoint]]]()
        while let seed = remaining.min() {
            remaining.remove(seed)
            var stack = [seed], group = [[TilePoint]]()
            while let next = stack.popLast() {
                group.append(fragments[next])
                let connected = remaining.sorted().filter { sharedEdge(fragments[next],fragments[$0]) }
                remaining.subtract(connected)
                stack.append(contentsOf:connected.reversed())
            }
            groups.append(group)
        }
        return groups
    }

    private static func polygonArea(_ p: [TilePoint]) -> Double {
        let o = p[0]
        return abs((1..<(p.count-1)).reduce(0.0) { sum,i in
            sum+(p[i].x-o.x)*(p[i+1].y-o.y)-(p[i].y-o.y)*(p[i+1].x-o.x)
        })/2
    }

    private struct Offcut {
        let stock, x, y, w, h: Int
    }

    /// Same no-rotation, best-fit guillotine strategy. Complex pieces get their own
    /// blank, and leftovers from them are not assumed usable.
    static func planCuts(_ pieces: [TilePiece], _ spec: TileSpec) throws -> ([TileCut],Int) {
        var free = [Offcut](), cuts = [TileCut](), count = 0
        let k = spec.kerf
        for p in pieces.sorted(by: {
            if $0.full != $1.full { return $0.full }
            let a = $0.width*$0.height, b = $1.width*$1.height
            return a == b ? $0.id < $1.id : a > b
        }) {
            try Task.checkCancellation()
            if p.full || !p.reusableRectangle {
                count += 1
                cuts.append(TileCut(id:p.id,stock:count,x:0,y:0,width:p.width,height:p.height))
                continue
            }
            let fitted = free.indices.filter {
                let f = free[$0], dx = f.w-p.width, dy = f.h-p.height
                return dx >= 0 && dy >= 0 && (dx == 0 || dx >= k) && (dy == 0 || dy >= k)
            }.min { free[$0].w * free[$0].h < free[$1].w * free[$1].h }
            let f: Offcut
            if let fitted { f = free.remove(at:fitted) }
            else { count += 1; f = Offcut(stock:count,x:0,y:0,w:spec.width,h:spec.height) }
            cuts.append(TileCut(id:p.id,stock:f.stock,x:f.x,y:f.y,width:p.width,height:p.height))
            let right = f.w-p.width-k, bottom = f.h-p.height-k
            if right > 0 { free.append(Offcut(stock:f.stock,x:f.x+p.width+k,y:f.y,w:right,h:f.h)) }
            if bottom > 0 { free.append(Offcut(stock:f.stock,x:f.x,y:f.y+p.height+k,w:p.width,h:bottom)) }
        }
        return (cuts.sorted{$0.id < $1.id},count)
    }
}
