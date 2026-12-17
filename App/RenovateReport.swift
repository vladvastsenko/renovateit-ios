import Foundation
import SwiftUI
import UniformTypeIdentifiers
import UIKit

/// A read-only PDF export. Never modifies the project or uploads it.
struct RenovateReport: FileDocument {
    static var readableContentTypes: [UTType] { [.pdf] }
    private let data: Data

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = data
    }

    init(title: String, sections: [(String, [String])]) {
        let bounds = CGRect(x: 0, y: 0, width: 595.28, height: 841.89)
        let margin: CGFloat = 38
        let textWidth = bounds.width - 2 * margin
        let footer = bounds.maxY - 43
        let blue = UIColor(red: 0.06, green: 0.23, blue: 0.36, alpha: 1)
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextTitle as String: title, kCGPDFContextCreator as String: "RenovateIt"]
        data = UIGraphicsPDFRenderer(bounds: bounds, format: format).pdfData { context in
            var page = 0
            var y: CGFloat = margin
            func attributes(_ font: UIFont, _ color: UIColor) -> [NSAttributedString.Key: Any] {
                let paragraph = NSMutableParagraphStyle()
                paragraph.lineBreakMode = .byCharWrapping
                return [.font: font, .foregroundColor: color, .paragraphStyle: paragraph]
            }
            func startPage() {
                context.beginPage()
                page += 1
                ("RenovateIt" as NSString).draw(at: CGPoint(x: margin, y: 22),
                    withAttributes: attributes(.systemFont(ofSize: 10, weight: .semibold), blue))
                ("\(page)" as NSString).draw(at: CGPoint(x: bounds.maxX - margin - 18, y: footer + 12),
                    withAttributes: attributes(.systemFont(ofSize: 10), blue))
                y = 52
            }
            func drawLine(_ text: String, font: UIFont, color: UIColor, padding: CGFloat) {
                let bounded = String(text.prefix(300))
                let value = NSString(string: bounded)
                let style = attributes(font, color)
                let height = ceil(value.boundingRect(with: CGSize(width: textWidth, height: 1000),
                    options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: style, context: nil).height)
                if y + height > footer { startPage() }
                value.draw(with: CGRect(x: margin, y: y, width: textWidth, height: height + 1),
                           options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: style, context: nil)
                y += height + padding
            }
            startPage()
            drawLine(title, font: .systemFont(ofSize: 25, weight: .bold), color: blue, padding: 18)
            for (heading, lines) in sections {
                if y + 44 > footer { startPage() }
                drawLine(heading, font: .systemFont(ofSize: 15, weight: .semibold), color: blue, padding: 6)
                for line in lines {
                    drawLine(line, font: .systemFont(ofSize: 12), color: .black, padding: 5)
                }
                y += 14
            }
        }
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
