import Foundation
import RenovateCore
import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct RoomPlanPDFDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.pdf]
    let data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

@MainActor enum RoomPlanPDF {
    private static let page = CGRect(x: 0, y: 0, width: 595, height: 842)
    private static let frame = CGRect(x: 40, y: 148, width: 515, height: 600)

    static func make(room: RenovationRoom) throws -> Data {
        let p = room.plan, metrics = try p.metrics()
        let equipment = (room.equipment ?? []).compactMap { item in item.footprint(in: p).map { (item, $0) } }
        let count = p.vertices.count+2
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextTitle as String: room.name+" · RenovateIt", kCGPDFContextCreator as String: "RenovateIt"]
        return UIGraphicsPDFRenderer(bounds: page, format: format).pdfData { pdf in
            pdf.beginPage()
            var cg = pdf.cgContext
            heading(room.name, "План сверху", index: 1, total: count)
            label("Пол: \(number(metrics.grossFloor)) м²   Без препятствий: \(number(metrics.netFloor)) м²", at: CGPoint(x: 40,y: 106))
            let area = Fit(points: p.vertices.map { CGPoint(x: CGFloat($0.x),y: CGFloat($0.y)) }, target: frame.insetBy(dx: 20,dy: 20))
            func point(_ p: RoomPoint) -> CGPoint { area.point(CGPoint(x: CGFloat(p.x),y: CGFloat(p.y))) }
            stroke(p.vertices.map(point), cg, closed: true, color: .black, fill: UIColor.systemTeal.withAlphaComponent(0.06))
            for o in p.obstacles {
                let x = o.origin.x, y = o.origin.y
                stroke([RoomPoint(x,y), RoomPoint(x+o.width,y), RoomPoint(x+o.width,y+o.depth), RoomPoint(x,y+o.depth)].map(point),
                       cg, closed: true, color: .darkGray, fill: UIColor.gray.withAlphaComponent(0.15))
            }
            for (_,points) in equipment {
                stroke(points.map(point), cg, closed: true, color: .systemTeal, fill: UIColor.systemTeal.withAlphaComponent(0.17))
            }
            for opening in p.openings {
                guard let length = p.wallLength(opening.wall) else { continue }
                let a = point(p.vertices[opening.wall]), b = point(p.vertices[(opening.wall+1)%p.vertices.count])
                func at(_ distance: Int64) -> CGPoint {
                    let f = CGFloat(Double(distance)/length)
                    return CGPoint(x: a.x+(b.x-a.x)*f,y: a.y+(b.y-a.y)*f)
                }
                stroke([at(opening.offset),at(opening.offset+opening.width)],cg,
                       color: opening.kind == .window ? .systemBlue : .systemOrange, width: 4)
            }
            for i in p.vertices.indices {
                let a = point(p.vertices[i]), b = point(p.vertices[(i+1)%p.vertices.count])
                if let length = p.wallLength(i) {
                    label("№\(i+1) · \(number(length/1e6)) м", at: CGPoint(x: (a.x+b.x)/2,y: (a.y+b.y)/2-12),
                          size: 9, background: true)
                }
            }

            pdf.beginPage(); cg = pdf.cgContext
            heading(room.name, "Аксонометрия", index: 2, total: count)
            label("Схема размещения, не монтажный чертёж", at: CGPoint(x: 40,y: 106))
            func projection(_ p: RoomPoint, _ height: Int64) -> CGPoint {
                CGPoint(x: (CGFloat(p.x)-CGFloat(p.y))*0.8660254037844386,
                        y: (CGFloat(p.x)+CGFloat(p.y))*0.5-CGFloat(height))
            }
            let fit = Fit(points: p.vertices.flatMap { [projection($0,0),projection($0,p.wallHeight)] }, target: frame.insetBy(dx: 20,dy: 20))
            func pos(_ v: RoomPoint, _ h: Int64) -> CGPoint { fit.point(projection(v,h)) }
            stroke(p.vertices.map { pos($0,0) },cg,closed: true,color: .black,fill: UIColor.systemTeal.withAlphaComponent(0.09))
            stroke(p.vertices.map { pos($0,p.wallHeight) },cg,closed: true,color: .gray)
            for vertex in p.vertices { stroke([pos(vertex,0),pos(vertex,p.wallHeight)],cg,color: .gray) }
            for (item,points) in equipment {
                let top = item.bottom+item.height
                stroke(points.map { pos($0,item.bottom) },cg,closed: true,color: .systemTeal)
                stroke(points.map { pos($0,top) },cg,closed: true,color: .systemTeal,fill: UIColor.systemTeal.withAlphaComponent(0.14))
                for v in points { stroke([pos(v,item.bottom),pos(v,top)],cg,color: .systemTeal) }
            }
            for o in p.openings {
                let a = p.vertices[o.wall], b = p.vertices[(o.wall+1)%p.vertices.count]
                guard let length = p.wallLength(o.wall), length > 0 else { continue }
                func edge(_ d: Int64) -> RoomPoint {
                    let f = Double(d)/length
                    return RoomPoint(a.x+Int64((Double(b.x-a.x)*f).rounded()),a.y+Int64((Double(b.y-a.y)*f).rounded()))
                }
                let x1 = edge(o.offset), x2 = edge(o.offset+o.width)
                stroke([pos(x1,o.sill),pos(x2,o.sill),pos(x2,o.sill+o.height),pos(x1,o.sill+o.height)], cg, closed: true,
                       color: o.kind == .door ? .systemOrange : .systemBlue, width: 2)
            }

            for i in p.vertices.indices {
                guard let length = p.wallLength(i) else { continue }
                pdf.beginPage(); cg = pdf.cgContext
                heading(room.name, "Развёртка стены №\(i+1)", index: i+3, total: count)
                label("Длина \(number(length/1e6)) м   Высота \(number(Double(p.wallHeight)/1e6)) м", at: CGPoint(x: 40,y: 106))
                let width = CGFloat(length), height = CGFloat(p.wallHeight)
                let fit = Fit(points: [.zero,CGPoint(x: width,y: height)], target: frame.insetBy(dx: 20,dy: 20))
                func rectangle(_ offset: CGFloat, _ bottom: CGFloat, _ w: CGFloat, _ h: CGFloat) -> [CGPoint] {
                    let y = height-bottom-h
                    return [CGPoint(x: offset,y: y),CGPoint(x: offset+w,y: y),CGPoint(x: offset+w,y: y+h),
                            CGPoint(x: offset,y: y+h)].map { fit.point($0) }
                }
                stroke(rectangle(0,0,width,height),cg,closed: true,color: .black)
                for o in p.openings where o.wall == i {
                    stroke(rectangle(CGFloat(o.offset),CGFloat(o.sill),CGFloat(o.width),CGFloat(o.height)),cg,closed: true,
                           color: o.kind == .window ? .systemBlue : .systemOrange)
                }
                for (item,_) in equipment where item.wallIndex(in: p) == i {
                    if case let .wall(_,_,d) = item.position {
                        stroke(rectangle(CGFloat(d),CGFloat(item.bottom),CGFloat(item.width),CGFloat(item.height)),cg,
                               closed: true,color: .systemTeal,fill: UIColor.systemTeal.withAlphaComponent(0.14))
                    }
                }
            }
        }
    }

    private struct Fit {
        let origin: CGPoint
        let scale: CGFloat
        let minX: CGFloat
        let minY: CGFloat
        init(points: [CGPoint], target: CGRect) {
            minX = points.map(\.x).min() ?? 0; minY = points.map(\.y).min() ?? 0
            let w = max(1,(points.map(\.x).max() ?? 0)-minX), h = max(1,(points.map(\.y).max() ?? 0)-minY)
            scale = min(target.width/w,target.height/h)
            origin = CGPoint(x: target.midX-w*scale/2,y: target.midY-h*scale/2)
        }
        func point(_ p: CGPoint) -> CGPoint { CGPoint(x: origin.x+(p.x-minX)*scale,y: origin.y+(p.y-minY)*scale) }
    }

    private static func stroke(_ points: [CGPoint], _ cg: CGContext, closed: Bool = false,
                               color: UIColor, fill: UIColor? = nil, width: CGFloat = 1.1) {
        guard let first = points.first else { return }
        cg.saveGState(); defer { cg.restoreGState() }
        cg.setStrokeColor(color.cgColor); cg.setLineWidth(width)
        cg.beginPath(); cg.move(to: first)
        for point in points.dropFirst() { cg.addLine(to: point) }
        if closed { cg.closePath() }
        if let fill { cg.setFillColor(fill.cgColor); cg.drawPath(using: .fillStroke) }
        else { cg.strokePath() }
    }

    private static func heading(_ title: String, _ detail: String, index: Int, total: Int) {
        label(title, at: CGPoint(x: 40,y: 38),size: 22)
        label(detail, at: CGPoint(x: 40,y: 75),size: 16)
        label("RenovateIt · \(index)/\(total)",at: CGPoint(x: 40,y: 793))
    }

    private static func label(_ text: String, at origin: CGPoint, size: CGFloat = 11, background: Bool = false) {
        let p = NSMutableParagraphStyle(); p.lineBreakMode = .byTruncatingTail
        let foreground: UIColor = .black
        let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: size), .foregroundColor: foreground, .paragraphStyle: p]
        let value = NSString(string: text)
        let maxWidth = max(1,555-origin.x)
        let width = min(maxWidth,ceil(value.size(withAttributes: attributes).width)+4)
        let bounds = CGRect(x: origin.x,y: origin.y,width: width,height: size+7)
        if background { UIColor.white.setFill(); UIRectFill(bounds) }
        value.draw(in: bounds,withAttributes: attributes)
    }

    private static func number(_ number: Double) -> String {
        number.formatted(.number.precision(.fractionLength(0...2)))
    }
}
