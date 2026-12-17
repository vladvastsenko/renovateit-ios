import Foundation

public enum WallpaperError: Error { case invalidInput, layoutTooLarge, cannotFit }
public enum WallpaperMatch: String, CaseIterable, Identifiable {
    case free, straight, offset
    public var id: String { rawValue }
}
public struct WallpaperOpening {
    public let left, top, width, height: Int
    public init(left: Int, top: Int, width: Int, height: Int) {
        self.left = left; self.top = top; self.width = width; self.height = height
    }
}
public struct WallpaperWall {
    public let width, height: Int
    public let openings: [WallpaperOpening]
    public init(width: Int, height: Int, openings: [WallpaperOpening] = []) {
        self.width = width; self.height = height; self.openings = openings
    }
}
public struct WallpaperRemnant {
    public let length, phase: Int
    public init(length: Int, phase: Int = 0) { self.length = length; self.phase = phase }
}
/// All lengths in whole millimetres. Phases are measured from the top of the motif.
public struct WallpaperSpec {
    public var width, length, repeatLength, offset, firstPhase, rollPhase, topTrim, bottomTrim, shift: Int
    public var match: WallpaperMatch
    public var reverse: Bool
    public var reserve, rollPrice, glueGramsPerSquareMetre, gluePackKg, gluePrice: Decimal
    public var remnants: [WallpaperRemnant]
    public init(width: Int, length: Int, match: WallpaperMatch = .free, repeatLength: Int = 0,
                offset: Int = 0, firstPhase: Int = 0, rollPhase: Int = 0, topTrim: Int = 0,
                bottomTrim: Int = 0, shift: Int = 0, reverse: Bool = false, reserve: Decimal = 0,
                rollPrice: Decimal = 0, glueGramsPerSquareMetre: Decimal = 0,
                gluePackKg: Decimal = 0, gluePrice: Decimal = 0, remnants: [WallpaperRemnant] = []) {
        self.width = width; self.length = length; self.match = match; self.repeatLength = repeatLength
        self.offset = offset; self.firstPhase = firstPhase; self.rollPhase = rollPhase
        self.topTrim = topTrim; self.bottomTrim = bottomTrim; self.shift = shift; self.reverse = reverse
        self.reserve = reserve; self.rollPrice = rollPrice; self.glueGramsPerSquareMetre = glueGramsPerSquareMetre
        self.gluePackKg = gluePackKg; self.gluePrice = gluePrice; self.remnants = remnants
    }
    fileprivate var period: Int { match == .free ? 1 : repeatLength }
    fileprivate func validate() throws {
        guard (1...1_000_000).contains(width), (1...1_000_000).contains(length),
              (0...length).contains(repeatLength), (0...length).contains(topTrim),
              (0...length).contains(bottomTrim), (-1_000_000...1_000_000).contains(shift),
              (!reverse || match == .free), (0...1_000_000).contains(firstPhase),
              (0...1_000_000).contains(rollPhase), (0...1_000_000).contains(offset),
              [reserve, rollPrice, glueGramsPerSquareMetre, gluePackKg, gluePrice].allSatisfy({
                  !$0.isNaN && $0 >= 0 && $0 <= 1_000_000
              }), reserve <= 1000, glueGramsPerSquareMetre == 0 || gluePackKg >= Decimal(string: "0.001")!,
              remnants.count <= 128 else { throw WallpaperError.invalidInput }
        if match != .free {
            guard repeatLength > 0, firstPhase < period, rollPhase < period,
                  match == .offset ? offset > 0 && offset < period : offset == 0 else {
                throw WallpaperError.invalidInput
            }
        }
        guard remnants.allSatisfy({ (1...length).contains($0.length) && $0.phase >= 0 && $0.phase < period })
        else { throw WallpaperError.invalidInput }
    }
}
public struct WallpaperPiece: Identifiable {
    public let id, wall, strip, top, bottom, cutLength, phase: Int
    public let reversed: Bool
}
public struct WallpaperCut: Identifiable {
    public var id: Int { piece }
    public let piece, start, end, skipped: Int
}
public struct WallpaperRoll: Identifiable {
    public let id, capacity: Int
    public let existing: Bool
    public fileprivate(set) var cuts: [WallpaperCut] = []
    public var remaining: Int { capacity - (cuts.last?.end ?? 0) }
}
public struct WallpaperResult {
    public let pieces: [WallpaperPiece]
    public let rolls: [WallpaperRoll]
    public let purchasedRolls, gluePacks, shift: Int
    public let netArea, glueKg, total: Decimal
    public var newRolls: Int { rolls.filter { !$0.existing }.count }
    public var existingUsed: Int { rolls.filter(\.existing).count }
    public var remaining: Int { rolls.reduce(0) { $0 + $1.remaining } }
    public var patternWaste: Int { rolls.flatMap(\.cuts).reduce(0) { $0 + $1.skipped } }
    public var cutLength: Int { pieces.reduce(0) { $0 + $1.cutLength } }
}
public enum WallpaperPlanner {
    private static func mod(_ a: Int, _ b: Int) -> Int { (a % b + b) % b }
    private static func roundup(_ amount: Decimal) throws -> Int {
        var input = amount, result = Decimal()
        NSDecimalRound(&result, &input, 0, .up)
        guard !result.isNaN, (0...Decimal(1_000_000_000)).contains(result) else {
            throw WallpaperError.layoutTooLarge
        }
        return NSDecimalNumber(decimal: result).intValue
    }

    /// Intersects each strip with the usable wall. Splits a strip only where an opening
    /// spans every horizontal point in it. The horizontal interval union prevents
    /// double-subtracting overlapping windows/doors.
    public static func calculate(walls: [WallpaperWall], spec: WallpaperSpec) throws -> WallpaperResult {
        try spec.validate()
        guard (1...32).contains(walls.count) else { throw WallpaperError.invalidInput }
        var pieces: [WallpaperPiece] = []
        var net = 0
        var strips = 0
        for (wallIndex, wall) in walls.enumerated() {
            guard (1...1_000_000).contains(wall.width), (1...1_000_000).contains(wall.height),
                  wall.openings.count <= 32,
                  wall.openings.allSatisfy({ $0.left >= 0 && $0.left < wall.width &&
                     $0.top >= 0 && $0.top < wall.height && $0.width > 0 &&
                     $0.width <= wall.width - $0.left && $0.height > 0 &&
                     $0.height <= wall.height - $0.top }) else { throw WallpaperError.invalidInput }
            let origin = mod(spec.shift, spec.width)
            var x = origin == 0 ? 0 : origin - spec.width
            var strip = 0
            let y = Set([0, wall.height] + wall.openings.flatMap { [$0.top, $0.top + $0.height] }).sorted()
            let slabOpenings = y.dropLast().map { a in
                wall.openings.filter { $0.top <= a && a < $0.top + $0.height }.sorted { $0.left < $1.left }
            }
            while x < wall.width {
                strip += 1; strips += 1
                guard strips <= 4000, pieces.count <= 4000 else { throw WallpaperError.layoutTooLarge }
                let left = max(0, x), right = min(wall.width, x + spec.width)
                var start: Int?
                func emit(_ end: Int) throws {
                    guard let top = start else { return }
                    let cut = end - top + spec.topTrim + spec.bottomTrim
                    guard cut <= spec.length else { throw WallpaperError.cannotFit }
                    let drop = spec.match == .offset ? (strip - 1) * spec.offset : 0
                    let phase = mod(spec.firstPhase + drop + top - spec.topTrim, spec.period)
                    pieces.append(.init(id: pieces.count + 1, wall: wallIndex + 1, strip: strip, top: top,
                        bottom: end, cutLength: cut, phase: phase, reversed: spec.reverse && strip.isMultiple(of: 2)))
                    start = nil
                }
                for j in slabOpenings.indices {
                    var coveredEnd = left, coveredWidth = 0
                    for opening in slabOpenings[j] {
                        let a = max(left, opening.left), b = min(right, opening.left + opening.width)
                        if b > a {
                            coveredWidth += max(0, b - max(a, coveredEnd))
                            coveredEnd = max(b, coveredEnd)
                        }
                    }
                    let visible = right - left - coveredWidth
                    if visible > 0 {
                        if start == nil { start = y[j] }
                        net += visible * (y[j + 1] - y[j])
                    } else { try emit(y[j]) }
                }
                try emit(wall.height)
                x += spec.width
            }
        }
        guard pieces.count <= 4000 else { throw WallpaperError.layoutTooLarge }
        let orders = [pieces,
            pieces.sorted { ($0.cutLength, -$0.id) > ($1.cutLength, -$1.id) },
            pieces.sorted { ($0.phase, -$0.cutLength, $0.id) < ($1.phase, -$1.cutLength, $1.id) }]
        let candidates = orders.compactMap { allocate($0, spec) }
        func score(_ rolls: [WallpaperRoll]) -> (Int, Int, Int) {
            (rolls.filter { !$0.existing }.count,
             rolls.flatMap(\.cuts).reduce(0) { $0 + $1.skipped }, rolls.count)
        }
        guard let rolls = candidates.min(by: { score($0) < score($1) }) else { throw WallpaperError.cannotFit }
        let need = Decimal(rolls.filter { !$0.existing }.count)
        let factor = 1 + spec.reserve / 100
        let purchase = try roundup(need * factor)
        let area = Decimal(net) / 1_000_000
        let glue = area * spec.glueGramsPerSquareMetre / 1000
        let gluePacks = spec.gluePackKg > 0 ? try roundup(glue * factor / spec.gluePackKg) : 0
        return WallpaperResult(pieces: pieces, rolls: rolls, purchasedRolls: purchase, gluePacks: gluePacks,
            shift: spec.shift, netArea: area, glueKg: glue,
            total: Decimal(purchase) * spec.rollPrice + Decimal(gluePacks) * spec.gluePrice)
    }
    private static func allocate(_ pieces: [WallpaperPiece], _ spec: WallpaperSpec) -> [WallpaperRoll]? {
        var rolls = spec.remnants.enumerated().map { index, r in
            WallpaperRoll(id: index + 1, capacity: r.length, existing: true)
        }
        for piece in pieces {
            var best: (Bool, Int, Int, Int)?
            var bestIndex = 0, skipped = 0
            for i in rolls.indices {
                let r = rolls[i], end = r.cuts.last?.end ?? 0
                let phase = r.existing ? spec.remnants[i].phase : spec.rollPhase
                let skip = mod(piece.phase - phase - end, spec.period)
                let left = r.capacity - end - skip - piece.cutLength
                guard left >= 0 else { continue }
                let key = (!r.existing, left, skip, i)
                if let b = best,
                   (key.0 ? 1 : 0, key.1, key.2, key.3) >= (b.0 ? 1 : 0, b.1, b.2, b.3) { continue }
                best = key; bestIndex = i; skipped = skip
            }
            if best == nil {
                bestIndex = rolls.count
                skipped = mod(piece.phase - spec.rollPhase, spec.period)
                guard skipped + piece.cutLength <= spec.length else { return nil }
                rolls.append(.init(id: bestIndex + 1, capacity: spec.length, existing: false))
            }
            let start = (rolls[bestIndex].cuts.last?.end ?? 0) + skipped
            rolls[bestIndex].cuts.append(.init(piece: piece.id, start: start, end: start + piece.cutLength, skipped: skipped))
        }
        return rolls.filter { !$0.cuts.isEmpty }
    }
    public static func compare(walls: [WallpaperWall], spec: WallpaperSpec) throws -> [WallpaperResult] {
        try spec.validate()
        var shifts = Set<Int>()
        var results: [WallpaperResult] = []
        for shift in [spec.shift, 0, spec.width / 2, spec.width / 4, spec.width * 3 / 4] where shifts.insert(shift).inserted {
            var choice = spec
            choice.shift = shift
            if let result = try? calculate(walls: walls, spec: choice) { results.append(result) }
        }
        guard !results.isEmpty else { throw WallpaperError.cannotFit }
        return results.sorted {
            ($0.purchasedRolls, $0.newRolls, $0.patternWaste, $0.cutLength) <
            ($1.purchasedRolls, $1.newRolls, $1.patternWaste, $1.cutLength)
        }
    }
}
