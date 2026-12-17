import Foundation

public enum PaintError: Error { case invalidInput, optimizationLimit }

public struct PaintCan: Equatable {
    public let millilitres: Int
    public let price: Decimal
    public init(millilitres: Int, price: Decimal) {
        self.millilitres = millilitres
        self.price = price
    }
}

public struct PaintPurchase {
    public let millilitres: Int
    public let cost: Decimal
    /// Same order as the supplied cans.
    public let counts: [Int]
    public var litres: Decimal { Decimal(millilitres) / 1000 }
}

public struct PaintEstimate {
    public let area: Decimal
    public let baseLitres: Decimal
    public let requiredLitres: Decimal
    public let cheapest: PaintPurchase
    public let leastLeftover: PaintPurchase
}

public enum PaintEstimator {
    public enum RateUnit { case squareMetresPerLitre, litresPerSquareMetre }

    /// Rectangular room only. Opening area is the sum of non-overlapping wall openings.
    public static func area(width: Decimal, length: Decimal, height: Decimal,
                            openings: Decimal, includeCeiling: Bool) throws -> Decimal {
        guard [width, length, height].allSatisfy({ !$0.isNaN && $0 > 0 && $0 <= 1000 }),
              !openings.isNaN, openings >= 0 else { throw PaintError.invalidInput }
        let walls = (width + length) * 2 * height
        guard openings <= walls else { throw PaintError.invalidInput }
        return walls - openings + (includeCeiling ? width * length : 0)
    }

    /// Mirrors Android PaintEngine: reserve before division; round upwards to microlitres.
    public static func estimate(area: Decimal, coats: Int, rate: Decimal,
                                unit: RateUnit, reservePercent: Decimal,
                                cans: [PaintCan]) throws -> PaintEstimate {
        guard !area.isNaN, area >= 0, area <= 5_000_000, (1...20).contains(coats),
              !rate.isNaN, rate >= Decimal(string: "0.000001")!, rate <= 10_000,
              !reservePercent.isNaN, reservePercent >= 0, reservePercent <= 1000 else {
            throw PaintError.invalidInput
        }
        let multilayer = area * Decimal(coats)
        let reserveFactor = 1 + reservePercent / 100
        func litres(_ area: Decimal) -> Decimal {
            roundUp(unit == .squareMetresPerLitre ? area / rate : area * rate, scale: 6)
        }
        let base = litres(multilayer)
        let required = litres(multilayer * reserveFactor)
        let (cheapest, leastLeftover) = try optimize(litres: required, cans: cans)
        return PaintEstimate(area: area, baseLitres: base, requiredLitres: required,
                             cheapest: cheapest, leastLeftover: leastLeftover)
    }

    private static func roundUp(_ decimal: Decimal, scale: Int) -> Decimal {
        var input = decimal, output = Decimal()
        NSDecimalRound(&output, &input, scale, .up)
        return output
    }

    private static func gcd(_ a: Int, _ b: Int) -> Int { b == 0 ? a : gcd(b, a % b) }

    private struct State {
        let cost: Decimal
        let count: Int
        let previousCan: Int
    }

    private static func optimize(litres: Decimal, cans: [PaintCan]) throws -> (PaintPurchase, PaintPurchase) {
        guard (1...12).contains(cans.count), Set(cans.map(\.millilitres)).count == cans.count,
              cans.allSatisfy({ (1...100_000).contains($0.millilitres) && !$0.price.isNaN &&
                  $0.price >= 0 && $0.price <= 1_000_000 }) else { throw PaintError.invalidInput }
        if litres == 0 {
            let empty = PaintPurchase(millilitres: 0, cost: 0, counts: Array(repeating: 0, count: cans.count))
            return (empty, empty)
        }
        let step = cans.map(\.millilitres).reduce(0, gcd)
        let rawTarget = roundUp(litres * 1000 / Decimal(step), scale: 0)
        let sizes = cans.map { $0.millilitres / step }
        guard let largest = sizes.max(), rawTarget >= 1, rawTarget <= Decimal(200_001 - largest) else {
            throw PaintError.optimizationLimit
        }
        let target = NSDecimalNumber(decimal: rawTarget).intValue
        let limit = target + largest - 1
        var states = [State?](repeating: nil, count: limit + 1)
        states[0] = State(cost: 0, count: 0, previousCan: -1)
        for volume in 1...limit {
            for i in cans.indices where volume >= sizes[i] {
                guard let prev = states[volume - sizes[i]] else { continue }
                let candidate = State(cost: prev.cost + cans[i].price, count: prev.count + 1, previousCan: i)
                if let current = states[volume],
                   current.cost < candidate.cost || (current.cost == candidate.cost && current.count <= candidate.count) {
                    continue
                }
                states[volume] = candidate
            }
        }
        var least: Int?, cheap: Int?
        for volume in target...limit {
            guard let state = states[volume] else { continue }
            if least == nil { least = volume }
            if cheap.flatMap({ states[$0] }).map({ state.cost < $0.cost }) ?? true { cheap = volume }
        }
        guard let cheapest = cheap, let smallest = least else { throw PaintError.invalidInput }
        func purchase(_ target: Int) -> PaintPurchase {
            var amounts = Array(repeating: 0, count: cans.count)
            var cursor = target
            while cursor > 0 {
                guard let state = states[cursor], state.previousCan >= 0 else { preconditionFailure("Unreachable volume") }
                amounts[state.previousCan] += 1
                cursor -= sizes[state.previousCan]
            }
            return PaintPurchase(millilitres: target * step, cost: states[target]!.cost, counts: amounts)
        }
        return (purchase(cheapest), purchase(smallest))
    }
}
