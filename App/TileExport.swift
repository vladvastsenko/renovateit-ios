import SwiftUI
import UniformTypeIdentifiers
import UIKit
import RenovateCore

enum TileExportFormat: String, CaseIterable, Identifiable {
    case pdf = "PDF", png = "PNG", jpeg = "JPG"

    var id: String { rawValue }
    var contentType: UTType {
        switch self {
        case .pdf: return .pdf
        case .png: return .png
        case .jpeg: return .jpeg
        }
    }
}

struct TileExportFile: FileDocument {
    static var readableContentTypes: [UTType] { [.pdf,.png,.jpeg] }
    private let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents:data)
    }
}

enum TileExportError: Error { case tooManyCutRows, failedEncoding }

/// The PDF's first page shows the exact installed polygons; subsequent pages contain
/// stock blank numbers and cut sizes. PNG/JPG export the illustrated summary page.
@MainActor
enum TileExporter {
    private static let page = CGRect(x:0,y:0,width:841.89,height:595.28) // A4 landscape in points.

    static func make(_ result: TileLayout, format: TileExportFormat, locale: Locale) throws -> TileExportFile {
        switch format {
        case .pdf:
            guard result.cuts.count <= 6000 else { throw TileExportError.tooManyCutRows }
            let renderer = UIGraphicsPDFRenderer(bounds:page)
            let data = renderer.pdfData { context in
                context.beginPage()
                let summaries = summary(result,locale:locale)
                drawFirst(result,summary:summaries,context:context.cgContext)
                let rows = result.cuts
                let pageSize = 32
                for start in stride(from:0,to:rows.count,by:pageSize) {
                    context.beginPage()
                    let end = min(start+pageSize,rows.count)
                    drawCutList(rows[start..<end],index:start/pageSize+1,
                                pages:(rows.count+pageSize-1)/pageSize,locale:locale,
                                context:context.cgContext)
                }
            }
            return TileExportFile(data:data)
        case .png, .jpeg:
            let config = UIGraphicsImageRendererFormat()
            config.opaque = true
            config.scale = 2
            let renderer = UIGraphicsImageRenderer(size:page.size,format:config)
            let summaries = summary(result,locale:locale)
            let image = renderer.image { drawFirst(result,summary:summaries,context:$0.cgContext) }
            let data = format == .png ? image.pngData() : image.jpegData(compressionQuality:0.92)
            guard let data else { throw TileExportError.failedEncoding }
            return TileExportFile(data:data)
        }
    }

    private static func metric(_ value: Double, locale: Locale) -> String {
        value.formatted(.number.locale(locale).precision(.fractionLength(0...3)))
    }

    private static func summary(_ result: TileLayout, locale: Locale) -> [String] {
        let p = result.placement
        let spec = result.spec
        let pattern: String
        switch p.pattern {
        case .straight: pattern = "Прямая"
        case .half: pattern = "Смещение ½"
        case .third: pattern = "Смещение ⅓"
        case .herringbone: pattern = "Ёлочка"
        }
        func metres(_ v: Int) -> String { metric(Double(v)/1_000_000,locale:locale) }
        func mm(_ v: Int) -> String { metric(Double(v)/1000,locale:locale) }
        return [
            "Поверхность: \(metres(result.surfaceWidth)) × \(metres(result.surfaceHeight)) м",
            "Плитка: \(mm(spec.width)) × \(mm(spec.height)) мм",
            "Шов / пропил: \(mm(spec.joint)) / \(mm(spec.kerf)) мм",
            "Схема: \(pattern), \(metric(p.angle,locale:locale))°",
            "Уложено: \(metric(result.installedM2,locale:locale)) м²",
            "Целые / подрезка: \(result.full) / \(result.trimmed)",
            "Узкие / сложные: \(result.narrow) / \(result.reviewPieces)",
            "Из обрезков: \(result.reused)",
            "Плиток в раскрое: \(result.stock)",
            "К покупке: \(result.packs) упаковок, \(result.purchasedTiles) шт.",
            "Запас: \(metric(NSDecimalNumber(decimal:spec.reserve).doubleValue,locale:locale)) %",
            "Стоимость: \(metric(NSDecimalNumber(decimal:result.cost).doubleValue,locale:locale))"
        ]
    }

    private static let ink = UIColor(red:0.10,green:0.20,blue:0.25,alpha:1)
    private static let muted = UIColor(red:0.33,green:0.42,blue:0.45,alpha:1)
    private static let rule = UIColor(red:0.78,green:0.84,blue:0.84,alpha:1)
    private static let teal = UIColor(red:0.11,green:0.48,blue:0.49,alpha:1)
    private static let mint = UIColor(red:0.21,green:0.52,blue:0.43,alpha:1)
    private static let ochre = UIColor(red:0.69,green:0.31,blue:0.05,alpha:1)

    private static func text(_ s: String, x: CGFloat, y: CGFloat, width: CGFloat,
                             size: CGFloat = 12, height: CGFloat = 21,
                             bold: Bool = false, color: UIColor = ink) {
        (s as NSString).draw(with:CGRect(x:x,y:y,width:width,height:height),
            options:[.usesLineFragmentOrigin,.truncatesLastVisibleLine],
            attributes:[.font:bold ? UIFont.boldSystemFont(ofSize:size) : UIFont.systemFont(ofSize:size),
                        .foregroundColor:color],context:nil)
    }

    private static func prepare(_ ctx: CGContext, title: String, subtitle: String) {
        ctx.setFillColor(UIColor.white.cgColor)
        ctx.fill(page)
        text(title,x:32,y:26,width:page.width-64,size:24,height:32,bold:true)
        text(subtitle,x:32,y:61,width:page.width-64,size:13,color:muted)
        ctx.setStrokeColor(rule.cgColor)
        ctx.setLineWidth(0.7)
        ctx.move(to:CGPoint(x:32,y:84))
        ctx.addLine(to:CGPoint(x:page.width-32,y:84))
        ctx.strokePath()
    }

    private static func drawFirst(_ result: TileLayout, summary: [String], context ctx: CGContext) {
        prepare(ctx,title:"RenovateIt · Плитка",subtitle:"Раскладка и покупка")
        let plan = CGRect(x:32,y:108,width:488,height:400)
        let w = CGFloat(result.surfaceWidth), h = CGFloat(result.surfaceHeight)
        let scale = min(plan.width/w,plan.height/h)
        let drawing = CGRect(x:plan.midX-w*scale/2,y:plan.midY-h*scale/2,width:w*scale,height:h*scale)
        func point(_ p: TilePoint) -> CGPoint {
            CGPoint(x:drawing.minX+CGFloat(p.x)*scale,y:drawing.minY+CGFloat(p.y)*scale)
        }
        ctx.saveGState()
        ctx.clip(to:drawing.insetBy(dx:-1,dy:-1))
        ctx.setStrokeColor(rule.cgColor)
        ctx.setLineWidth(0.55)
        ctx.stroke(drawing)
        for piece in result.pieces {
            let path = CGMutablePath()
            for polygon in piece.polygons {
                guard let first = polygon.first else { continue }
                path.move(to:point(first))
                path.addLines(between:[point(first)]+polygon.dropFirst().map(point))
                path.closeSubpath()
            }
            let color = piece.narrow ? ochre : piece.full ? mint : teal
            ctx.setFillColor(color.withAlphaComponent(0.20).cgColor)
            ctx.addPath(path)
            ctx.fillPath()
            if piece.polygons.count == 1 {
                ctx.setStrokeColor(color.cgColor)
                ctx.setLineWidth(0.45)
                ctx.addPath(path)
                ctx.strokePath()
            }
        }
        ctx.restoreGState()
        text("Расчёт",x:546,y:106,width:260,size:16,bold:true)
        for (i,s) in summary.enumerated() {
            text(s,x:546,y:134+CGFloat(i)*25,width:263,size:12)
        }
        text("Узкие детали выделены оранжевым. Сложные вырезы проверьте перед резкой.",
             x:32,y:538,width:page.width-64,size:11,color:muted)
    }

    private static func drawCutList(_ cuts: ArraySlice<TileCut>, index: Int, pages: Int,
                                    locale: Locale, context ctx: CGContext) {
        prepare(ctx,title:"RenovateIt · Ведомость раскроя",subtitle:"\(index) / \(pages)")
        let columns: [(String,CGFloat,CGFloat)] = [
            ("Деталь",32,88), ("Плитка",128,92), ("Ширина, мм",227,130),
            ("Длина, мм",363,125), ("От левого края, мм",497,155), ("От верхнего края, мм",660,150)
        ]
        for (label,x,w) in columns { text(label,x:x,y:98,width:w,size:11,bold:true) }
        func mm(_ v: Int) -> String { metric(Double(v)/1000,locale:locale) }
        for (i,cut) in cuts.enumerated() {
            let y = 122+CGFloat(i)*13.6
            if i.isMultiple(of:2) {
                ctx.setFillColor(rule.withAlphaComponent(0.20).cgColor)
                ctx.fill(CGRect(x:29,y:y,width:page.width-58,height:13.6))
            }
            let values = [String(cut.id), String(cut.stock), mm(cut.width), mm(cut.height), mm(cut.x), mm(cut.y)]
            for (j, value) in values.enumerated() {
                text(value,x:columns[j].1,y:y+1,width:columns[j].2,size:10,height:13)
            }
        }
    }
}
