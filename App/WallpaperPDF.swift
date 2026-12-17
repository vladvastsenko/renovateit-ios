import Foundation
import UIKit
import UniformTypeIdentifiers
import SwiftUI
import RenovateCore

struct WallpaperPDFDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.pdf] }
    private let data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// Numbered A4 pages: quantities, wall schematics and cut schedule.
enum WallpaperPDF {
    static func render(_ result: WallpaperResult, walls: [WallpaperWall], rollWidth: Int) -> Data {
        let bounds = CGRect(x: 0, y: 0, width: 595, height: 842)
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextTitle as String: "RenovateIt — раскрой обоев"]
        return UIGraphicsPDFRenderer(bounds: bounds, format: format).pdfData { pdf in
            let pageLeft: CGFloat = 38
            let bottom: CGFloat = 787
            let ink = UIColor(red: 0.09, green: 0.19, blue: 0.25, alpha: 1)
            var cursor: CGFloat = 0
            var page = 0
            func label(_ text: String, _ x: CGFloat, _ y: CGFloat, size: CGFloat = 11, bold: Bool = false) {
                (text as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [
                    .font: UIFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular),
                    .foregroundColor: ink
                ])
            }
            func newPage(_ heading: String) {
                pdf.beginPage()
                page += 1
                label("RenovateIt · обои", pageLeft, 35, size: 12, bold: true)
                label(heading, pageLeft, 57, size: 20, bold: true)
                label(String(page), 540, 803)
                cursor = 95
            }
            newPage("Раскрой и материалы")
            let numbers = [
                "Чистая площадь: \(result.netArea.formatted()) м²",
                "Деталей: \(result.pieces.count) · новых рулонов в раскрое: \(result.newRolls)",
                "Использовано остатков: \(result.existingUsed) · купить с запасом: \(result.purchasedRolls)",
                "Потери на подгонку: \(result.patternWaste) мм · остаток после раскроя: \(result.remaining) мм",
                "Клей: \(result.glueKg.formatted()) кг · к покупке: \(result.gluePacks) упак."
            ]
            for line in numbers { label(line, pageLeft, cursor); cursor += 21 }
            cursor += 12
            if rollWidth > 0 {
                for (i, wall) in walls.enumerated() where wall.width > 0 && wall.height > 0 {
                    guard cursor + 194 <= bottom else {
                        newPage("Схемы стен")
                        drawWall(wall, index: i)
                        continue
                    }
                    drawWall(wall, index: i)
                }
            }
            func drawWall(_ wall: WallpaperWall, index: Int) {
                label("Стена \(index + 1) · \(wall.width) × \(wall.height) мм", pageLeft, cursor, bold: true)
                let scale = min(480 / CGFloat(wall.width), 130 / CGFloat(wall.height))
                let x = pageLeft, y = cursor + 22
                let box = CGRect(x: x, y: y, width: CGFloat(wall.width) * scale, height: CGFloat(wall.height) * scale)
                let ctx = pdf.cgContext
                ctx.saveGState()
                ctx.clip(to: box)
                let remainder = (result.shift % rollWidth + rollWidth) % rollWidth
                var start = remainder == 0 ? 0 : remainder - rollWidth
                var stripe = 0
                while start < wall.width {
                    ctx.setFillColor((stripe.isMultiple(of: 2)
                        ? UIColor(red: 0.87, green: 0.94, blue: 0.97, alpha: 1)
                        : UIColor(red: 0.77, green: 0.88, blue: 0.94, alpha: 1)).cgColor)
                    ctx.fill(CGRect(x: x + CGFloat(start) * scale, y: y, width: CGFloat(rollWidth) * scale, height: box.height))
                    ctx.setStrokeColor(ink.cgColor)
                    ctx.setLineWidth(0.35)
                    ctx.move(to: CGPoint(x: x + CGFloat(start) * scale, y: y))
                    ctx.addLine(to: CGPoint(x: x + CGFloat(start) * scale, y: box.maxY))
                    ctx.strokePath()
                    start += rollWidth
                    stripe += 1
                }
                for opening in wall.openings {
                    let rect = CGRect(x: x + CGFloat(opening.left) * scale, y: y + CGFloat(opening.top) * scale,
                                      width: CGFloat(opening.width) * scale, height: CGFloat(opening.height) * scale)
                    ctx.setFillColor(UIColor.white.cgColor)
                    ctx.fill(rect)
                }
                ctx.restoreGState()
                ctx.setStrokeColor(ink.cgColor)
                ctx.setLineWidth(0.6)
                ctx.stroke(box)
                label("Границы полос и проёмы · слева направо", x, box.maxY + 9, size: 9)
                cursor = box.maxY + 26
            }
            if !result.rolls.isEmpty { newPage("Ведомость раскроя") }
            for roll in result.rolls {
                func header(_ continuation: Bool) {
                    let caption = roll.existing ? "Остаток" : "Рулон"
                    let suffix = continuation ? " (продолжение)" : ""
                    label("\(caption) №\(roll.id) · остаток \(roll.remaining) мм" + suffix, pageLeft, cursor, bold: true)
                    cursor += 17
                    label("Стена / полоса", pageLeft, cursor, size: 9)
                    label("От – до, мм", 190, cursor, size: 9)
                    label("Длина, мм", 310, cursor, size: 9)
                    label("Пропуск, мм", 393, cursor, size: 9)
                    label("Разворот", 480, cursor, size: 9)
                    cursor += 16
                }
                if cursor + 65 > bottom { newPage("Ведомость раскроя") }
                header(false)
                for cut in roll.cuts {
                    if cursor + 17 > bottom { newPage("Ведомость раскроя"); header(true) }
                    let piece = result.pieces[cut.piece - 1]
                    label("\(piece.wall) / \(piece.strip) · №\(piece.id)", pageLeft, cursor)
                    label("\(cut.start) – \(cut.end)", 190, cursor)
                    label(String(cut.end - cut.start), 310, cursor)
                    label(String(cut.skipped), 393, cursor)
                    label(piece.reversed ? "Да" : "Нет", 480, cursor)
                    cursor += 17
                }
                cursor += 10
            }
        }
    }
}
