import Foundation

public enum FlooringMaterial: String, CaseIterable, Identifiable {
    case parquet, laminate, vinyl
    public var id: String { rawValue }
}

public enum FlooringInstallation: String, CaseIterable { case click, glue }
public enum FlooringPattern: String, CaseIterable { case rows, herringbone }

public enum FlooringError: Error { case invalidInput, missingManufacturerMinimum, layoutLimit, coverageMismatch }

/// All linear dimensions are integer micrometres.
public struct FlooringSpec: Equatable {
    public var length: Int64
    public var width: Int64
    public var gap: Int64 = 10_000
    public var kerf: Int64 = 3_000
    public var minimumEnd: Int64 = 0
    public var minimumWidth: Int64 = 0
    public var minimumJoint: Int64?
    public var stagger: Int64
    public var alongShift: Int64 = 0
    public var acrossShift: Int64 = 0
    public var angle: Double = 0
    public var material: FlooringMaterial
    public var installation: FlooringInstallation = .click
    public var pattern: FlooringPattern = .rows
    public var packBoards: Int?
    public var packArea: Decimal?
    public var reserve: Decimal = 10
    public var packPrice: Decimal = 0
    public var underlayPackArea: Decimal?
    public var underlayPackPrice: Decimal = 0

    public init(length: Int64, width: Int64, material: FlooringMaterial,
                minimumJoint: Int64?, stagger: Int64, packBoards: Int? = nil, packArea: Decimal? = nil) {
        self.length = length
        self.width = width
        self.material = material
        self.minimumJoint = minimumJoint
        self.stagger = stagger
        self.packBoards = packBoards
        self.packArea = packArea
    }
}

public struct FlooringPoint {
    public let x: Double
    public let y: Double
}

public struct FlooringPiece: Identifiable {
    public let id: Int
    public let row: Int
    public let outline: [FlooringPoint]
    public let length: Int64
    public let width: Int64
    public let area: Double
    public let startLock: Bool
    public let endLock: Bool
    public let fullWidth: Bool
    public let rectangular: Bool
    public let vertical: Bool
    public let short: Bool
    public let narrow: Bool
    let originalFrom: Int64
    let originalAcross: Int64
}

public struct FlooringCut: Identifiable {
    public let id: Int
    public let stock: Int
    public let from: Int64
    public let across: Int64
    public let reused: Bool
    public let retainedStart: Bool
    public let retainedEnd: Bool
}

public struct FlooringResult {
    public let spec: FlooringSpec
    public let pieces: [FlooringPiece]
    public let cuts: [FlooringCut]
    public let area: Decimal
    public let underlayArea: Decimal
    public let boards: Int
    public let packs: Int
    public let purchasedBoards: Int?
    public let underlayPacks: Int
    public let cost: Decimal
    public let jointViolations: Int
    public var reused: Int { cuts.filter(\.reused).count }
    public var shortPieces: Int { pieces.filter(\.short).count }
    public var narrowPieces: Int { pieces.filter(\.narrow).count }
    public var irregularPieces: Int { pieces.filter { !$0.rectangular }.count }
    public var isValid: Bool { shortPieces + narrowPieces + jointViolations == 0 }
}

public enum FlooringCalculator {
    private static let maxDimension: Int64 = 1_000_000_000
    private static let eps = 0.001

    private struct Bounds {
        let x0: Double, y0: Double, x1: Double, y1: Double
        var width: Double { x1-x0 }
        var height: Double { y1-y0 }
        init(_ p: [FlooringPoint]) {
            x0=p.map(\.x).min()!; x1=p.map(\.x).max()!
            y0=p.map(\.y).min()!; y1=p.map(\.y).max()!
        }
        init(x: Double, y: Double, width: Double, height: Double) {
            x0=x; y0=y; x1=x+width; y1=y+height
        }
    }

    private static func mod(_ a: Int64, _ b: Int64) -> Int64 {
        let r = a % b
        return r < 0 ? r + b : r
    }

    private static func cutPolygon(_ subject: [FlooringPoint], at box: Bounds) -> [FlooringPoint] {
        func half(_ p: [FlooringPoint], axis: (FlooringPoint) -> Double,
                  bound: Double, greater: Bool) -> [FlooringPoint] {
            guard var last = p.last else { return [] }
            var output: [FlooringPoint] = []
            for next in p {
                let v0=axis(last), v1=axis(next)
                let old=greater ? v0 >= bound : v0 <= bound
                let new=greater ? v1 >= bound : v1 <= bound
                if old != new {
                    let t=(bound-v0)/(v1-v0)
                    output.append(FlooringPoint(x:last.x+t*(next.x-last.x), y:last.y+t*(next.y-last.y)))
                }
                if new { output.append(next) }
                last=next
            }
            return output
        }
        let left=half(subject,axis: { $0.x },bound:box.x0,greater:true)
        let right=half(left,axis: { $0.x },bound:box.x1,greater:false)
        let bottom=half(right,axis: { $0.y },bound:box.y0,greater:true)
        return half(bottom,axis: { $0.y },bound:box.y1,greater:false)
    }

    private static func area(_ p: [FlooringPoint]) -> Double {
        guard p.count >= 3, let first=p.first else { return 0 }
        var sum=0.0
        for i in 1..<(p.count-1) {
            let a=p[i], b=p[i+1]
            sum += (a.x-first.x)*(b.y-first.y) - (a.y-first.y)*(b.x-first.x)
        }
        return abs(sum/2)
    }

    private static func validate(_ s: FlooringSpec, _ a: Int64, _ b: Int64) throws {
        guard (1...maxDimension).contains(a), (1...maxDimension).contains(b),
              (1...maxDimension).contains(s.length), (1...s.length).contains(s.width),
              (0...maxDimension).contains(s.gap), 2*s.gap < min(a,b),
              (0...s.length).contains(s.kerf), (0...s.length).contains(s.minimumEnd),
              (0...s.width).contains(s.minimumWidth), (0..<s.length).contains(s.stagger),
              (-maxDimension...maxDimension).contains(s.alongShift),
              (-maxDimension...maxDimension).contains(s.acrossShift),
              s.angle.isFinite, (-360...360).contains(s.angle),
              s.packBoards.map({ (1...100_000).contains($0) }) ?? true,
              s.packArea.map({ !$0.isNaN && $0 >= Decimal(string: "0.000001")! && $0 <= 10_000 }) ?? true,
              s.packBoards != nil || s.packArea != nil,
              s.underlayPackArea.map({ !$0.isNaN && $0 >= Decimal(string: "0.000001")! && $0 <= 10_000 }) ?? true,
              !s.reserve.isNaN, (0...1000).contains(s.reserve), !s.packPrice.isNaN,
              (0...1_000_000).contains(s.packPrice), !s.underlayPackPrice.isNaN,
              (0...1_000_000).contains(s.underlayPackPrice) else { throw FlooringError.invalidInput }
        if s.pattern == .herringbone {
            guard s.installation == .glue, s.length > s.width else { throw FlooringError.invalidInput }
        } else {
            if s.material != .vinyl && s.minimumJoint == nil { throw FlooringError.missingManufacturerMinimum }
            guard (0...s.length).contains(s.minimumJoint ?? 0) else { throw FlooringError.invalidInput }
        }
    }

    public static func layout(roomLength: Int64, roomWidth: Int64, spec s: FlooringSpec) throws -> FlooringResult {
        try validate(s,roomLength,roomWidth)
        let radians=s.angle * .pi / 180
        let cosine=cos(radians), sine=sin(radians)
        let cx=abs(cosine)<1e-12 ? 0 : cosine, sy=abs(sine)<1e-12 ? 0 : sine
        func local(_ p: FlooringPoint) -> FlooringPoint { FlooringPoint(x:cx*p.x+sy*p.y,y:-sy*p.x+cx*p.y) }
        func world(_ p: FlooringPoint) -> FlooringPoint { FlooringPoint(x:cx*p.x-sy*p.y,y:sy*p.x+cx*p.y) }
        let gap=Double(s.gap), right=Double(roomLength-s.gap), top=Double(roomWidth-s.gap)
        let corners=[FlooringPoint(x:gap,y:gap),FlooringPoint(x:right,y:gap),
                     FlooringPoint(x:right,y:top),FlooringPoint(x:gap,y:top)].map(local)
        let bounds=Bounds(corners)
        let length=Double(s.length), width=Double(s.width)
        var tiles=[FlooringPiece](), seams=[Int:[Double]]()
        func add(_ x: Double, _ y: Double, _ row: Int, _ vertical: Bool) {
            let box=Bounds(x:x,y:y,width:vertical ? width : length,height:vertical ? length : width)
            guard box.x1>bounds.x0, box.x0<bounds.x1, box.y1>bounds.y0, box.y0<bounds.y1 else { return }
            let p=cutPolygon(corners,at:box), surface=Self.area(p)
            guard surface>eps else { return }
            let b=Bounds(p)
            let localLength=vertical ? b.height : b.width, localWidth=vertical ? b.width : b.height
            let l=min(s.length,max(1,Int64(ceil(localLength-eps))))
            let w=min(s.width,max(1,Int64(ceil(localWidth-eps))))
            let from=vertical ? b.y0-box.y0 : b.x0-box.x0
            let across=vertical ? b.x0-box.x0 : b.y0-box.y0
            let hasStart=abs(from)<eps
            let hasEnd=abs(vertical ? b.y1-box.y1 : b.x1-box.x1)<eps
            if s.pattern == .rows && hasEnd {
                let mid=(b.y0+b.y1)/2
                let a=world(FlooringPoint(x:box.x1-1,y:mid)), z=world(FlooringPoint(x:box.x1+1,y:mid))
                func inside(_ q: FlooringPoint) -> Bool { q.x>=gap && q.x<=right && q.y>=gap && q.y<=top }
                if inside(a) && inside(z) { seams[row,default:[]].append(box.x1) }
            }
            let rectangle=abs(surface-b.width*b.height) <= max(eps,surface*1e-10)
            tiles.append(FlooringPiece(id:tiles.count+1,row:row,outline:p.map(world),length:l,width:w,
                area:surface/1e12,startLock:hasStart,endLock:hasEnd,fullWidth:abs(localWidth-width)<eps,
                rectangular:rectangle,vertical:vertical,short:l<s.minimumEnd,narrow:w<s.minimumWidth,
                originalFrom:min(s.length-l,max(0,Int64(floor(from+eps)))),
                originalAcross:min(s.width-w,max(0,Int64(floor(across+eps))))))
        }
        switch s.pattern {
        case .rows:
            let origin=bounds.y0+Double(mod(s.acrossShift,s.width))
            let first=Int(floor((bounds.y0-origin)/width)), last=Int(ceil((bounds.y1-origin)/width))
            let columns=Int(ceil(bounds.width/length))+4
            guard (last-first+1)*columns<=20_000 else { throw FlooringError.layoutLimit }
            for row in first...last {
                let start=bounds.x0+Double(mod(Int64(row)*s.stagger+mod(s.alongShift,s.length),s.length))
                let c0=Int(floor((bounds.x0-start)/length)), c1=Int(ceil((bounds.x1-start)/length))
                for col in c0...c1 { add(start+Double(col)*length,origin+Double(row)*width,row,false) }
            }
        case .herringbone:
            let ox=bounds.x0+Double(mod(s.alongShift,2*s.length))
            let oy=bounds.y0+Double(mod(s.acrossShift,2*s.length))
            let loX=bounds.x0-ox, hiX=bounds.x1-ox, loY=bounds.y0-oy, hiY=bounds.y1-oy
            let first=Int(floor((loX+loY-2*length-width)/(2*length)))
            let last=Int(ceil((hiX+hiY)/(2*length)))
            guard last-first+1<=20_000 else { throw FlooringError.layoutLimit }
            var visits=0
            for m in first...last {
                for vertical in [false,true] {
                    let bx=Double(m)*length+(vertical ? length : 0), by=Double(m)*length
                    let dx=vertical ? width : length, dy=vertical ? length : width
                    let k0=Int(floor(max((loX-bx-dx)/width,(by-hiY)/width)))
                    let k1=Int(ceil(min((hiX-bx)/width,(by+dy-loY)/width)))
                    guard k1>=k0 else { continue }
                    visits+=k1-k0+1
                    guard visits<=50_000 else { throw FlooringError.layoutLimit }
                    for k in k0...k1 { add(ox+bx+Double(k)*width,oy+by-Double(k)*width,-k,vertical) }
                }
            }
        }
        let area=Decimal(roomLength-2*s.gap)*Decimal(roomWidth-2*s.gap)/1_000_000_000_000
        let rawArea=Decimal(roomLength)*Decimal(roomWidth)/1_000_000_000_000
        let expected=NSDecimalNumber(decimal:area).doubleValue
        guard !tiles.isEmpty, abs(tiles.reduce(0){$0+$1.area}-expected)<=max(0.000001,expected*1e-8) else {
            throw FlooringError.coverageMismatch
        }
        let lowRow=tiles.map(\.row).min()!
        let pieces=tiles.map { p in
            FlooringPiece(id:p.id,row:p.row-lowRow+1,outline:p.outline,length:p.length,width:p.width,area:p.area,
                startLock:p.startLock,endLock:p.endLock,fullWidth:p.fullWidth,rectangular:p.rectangular,vertical:p.vertical,
                short:p.short,narrow:p.narrow,originalFrom:p.originalFrom,originalAcross:p.originalAcross)
        }
        let cut=planCuts(pieces,spec:s), boardCount=cut.map(\.stock).max() ?? 0
        let demand=s.packBoards == nil ? Decimal(boardCount)*Decimal(s.length)*Decimal(s.width)/1_000_000_000_000 : Decimal(boardCount)
        let package=s.packBoards.map { Decimal($0) } ?? s.packArea!
        let packs=try purchasePacks(demand,package:package,reserve:s.reserve)
        let underlay=try s.underlayPackArea.map { try purchasePacks(rawArea,package:$0,reserve:s.reserve) } ?? 0
        let minimum=Double(s.pattern == .rows ? s.minimumJoint ?? 0 : 0)
        var violations=0
        if minimum>0 {
            for (row, entries) in seams {
                guard let next=seams[row+1]?.sorted() else { continue }
                var i=0
                for x in Set(entries).sorted() {
                    while i<next.count && next[i]<x { i+=1 }
                    if (i<next.count && abs(next[i]-x)+eps<minimum) ||
                       (i>0 && abs(next[i-1]-x)+eps<minimum) { violations+=1 }
                }
            }
        }
        let purchased: Int?
        if let n=s.packBoards {
            let product=packs.multipliedReportingOverflow(by:n)
            guard !product.overflow else { throw FlooringError.layoutLimit }
            purchased=product.partialValue
        } else { purchased=nil }
        return FlooringResult(spec:s,pieces:pieces,cuts:cut,area:area,underlayArea:rawArea,boards:boardCount,packs:packs,
            purchasedBoards:purchased,underlayPacks:underlay,cost:Decimal(packs)*s.packPrice+Decimal(underlay)*s.underlayPackPrice,
            jointViolations:violations)
    }

    private static func purchasePacks(_ demand: Decimal,package: Decimal,reserve: Decimal) throws -> Int {
        var value=demand*(1+reserve/100)/package, rounded=Decimal()
        NSDecimalRound(&rounded,&value,0,.up)
        guard (0...Decimal(Int.max/2)).contains(rounded) else { throw FlooringError.layoutLimit }
        return NSDecimalNumber(decimal:rounded).intValue
    }

    static func planCuts(_ pieces: [FlooringPiece], spec s: FlooringSpec) -> [FlooringCut] {
        struct Free { let stock: Int; let start: Int64; let end: Int64 }
        var next=0, intervals=[Free](), cuts=[FlooringCut]()
        let order=pieces.sorted {
            let f=$0.startLock && $0.endLock, g=$1.startLock && $1.endLock
            if f != g { return f }
            return $0.length==$1.length ? $0.id<$1.id : $0.length>$1.length
        }
        for p in order {
            if !p.rectangular || !p.fullWidth || s.pattern == .herringbone {
                next+=1
                let x=p.startLock ? 0 : p.endLock ? s.length-p.length : p.originalFrom
                cuts.append(FlooringCut(id:p.id,stock:next,from:x,across:p.originalAcross,reused:false,
                    retainedStart:x==0,retainedEnd:x+p.length==s.length))
                continue
            }
            let left=s.installation == .click && p.startLock, right=s.installation == .click && p.endLock
            func position(_ f: Free) -> Int64? {
                let x=right ? s.length-p.length : f.start, end=x+p.length
                guard (!left || x==0), x>=f.start, end<=f.end,
                      (x==f.start || x-f.start>=s.kerf), (end==f.end || f.end-end>=s.kerf) else { return nil }
                return x
            }
            var best: Int?
            for i in intervals.indices where position(intervals[i]) != nil {
                if let b=best, intervals[b].end-intervals[b].start<=intervals[i].end-intervals[i].start { continue }
                best=i
            }
            let f: Free
            if let best { f=intervals.remove(at:best) } else { next+=1; f=Free(stock:next,start:0,end:s.length) }
            let x=position(f) ?? (right ? s.length-p.length : 0)
            cuts.append(FlooringCut(id:p.id,stock:f.stock,from:x,across:0,reused:best != nil,
                                    retainedStart:x==0,retainedEnd:x+p.length==s.length))
            if x-s.kerf>f.start { intervals.append(Free(stock:f.stock,start:f.start,end:x-s.kerf)) }
            if x+p.length+s.kerf<f.end { intervals.append(Free(stock:f.stock,start:x+p.length+s.kerf,end:f.end)) }
        }
        return cuts.sorted {$0.id<$1.id}
    }

    public static func compare(roomLength: Int64, roomWidth: Int64, spec: FlooringSpec) throws -> [FlooringResult] {
        try validate(spec,roomLength,roomWidth)
        var options=[spec]
        func add(_ s: FlooringSpec) { if !options.contains(s) { options.append(s) } }
        var a=spec; a.alongShift=spec.length/4; add(a)
        a.alongShift=spec.length/2; add(a)
        a=spec; a.acrossShift=spec.width/2; add(a)
        a.alongShift=spec.length/2; add(a)
        a=spec; a.angle=(spec.angle+90).truncatingRemainder(dividingBy:360); add(a)
        func evaluate(_ specs: [FlooringSpec]) -> [FlooringResult] {
            specs.compactMap { try? layout(roomLength:roomLength,roomWidth:roomWidth,spec:$0) }
        }
        let originals=options
        var result=evaluate(originals)
        if spec.pattern == .rows, let low=spec.minimumJoint, low>0,
           low<=spec.length-low, !result.contains(where:\.isValid) {
            let high=spec.length-low
            for step in [max(low,min(high,spec.stagger)),spec.length/2] {
                for var alternative in originals { alternative.stagger=step; add(alternative) }
            }
            result+=evaluate(Array(options.dropFirst(originals.count)))
        }
        guard !result.isEmpty else { throw FlooringError.layoutLimit }
        return result.enumerated().sorted {
            let a=$0.element,b=$1.element
            let va=a.shortPieces+a.narrowPieces+a.jointViolations, vb=b.shortPieces+b.narrowPieces+b.jointViolations
            if va != vb { return va<vb }
            if a.cost != b.cost { return a.cost<b.cost }
            if a.boards != b.boards { return a.boards<b.boards }
            return $0.offset<$1.offset
        }.map(\.element)
    }
}
