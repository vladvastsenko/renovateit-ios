import SwiftUI
import UIKit
import RenovateCore

struct FlooringExportView: View {
    let result: FlooringResult
    let roomID: UUID?
    @Environment(\.locale) private var locale
    @State private var document: URL?
    @State private var generating = false
    @State private var failed = false

    var body: some View {
        List {
            Section("Состав файла") {
                Text("План укладки, параметры покрытия, количество упаковок и ведомость раскроя.")
                if !result.isValid {
                    Label("Выбранная раскладка не соответствует ограничениям. Предупреждение будет в PDF.",
                          systemImage:"exclamationmark.triangle").foregroundStyle(.red)
                }
            }
            if let document {
                if let roomID {
                    ProjectResultSaveButton(roomID: roomID, kind: .flooring) {
                        try Data(contentsOf: document, options: .mappedIfSafe)
                    }
                }
                ShareLink(item:document) { Label("Поделиться PDF или сохранить в «Файлы»", systemImage:"square.and.arrow.up") }
            } else {
                Button("Подготовить PDF") { generate() }.disabled(generating)
                if generating { ProgressView() }
            }
            if failed { Text("Не удалось создать PDF. Попробуйте ещё раз.").foregroundStyle(.red) }
        }.navigationTitle("Экспорт раскладки")
    }

    private func generate() {
        failed=false; generating=true
        let result=result, locale=locale
        Task {
            let url=await Task.detached(priority:.userInitiated) { try? FlooringPDF.write(result,locale:locale) }.value
            document=url; failed=url == nil; generating=false
        }
    }
}

private enum FlooringPDF {
    static func write(_ result: FlooringResult, locale: Locale) throws -> URL {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent("renovateit-floor",isDirectory:true)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        // Avoid keeping old generated copies indefinitely. Never remove a fresh hand-off.
        let cutoff=Date(timeIntervalSinceNow:-86_400)
        for url in (try? FileManager.default.contentsOfDirectory(at:dir,includingPropertiesForKeys:[.contentModificationDateKey])) ?? [] {
            if let modified=try? url.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate, modified<cutoff {
                try? FileManager.default.removeItem(at:url)
            }
        }
        let url=dir.appendingPathComponent("RenovateIt-пол-\(UUID().uuidString.prefix(8)).pdf")
        let page=CGRect(x:0,y:0,width:595,height:842)
        let small=UIFont.systemFont(ofSize:8)
        let header=UIFont.boldSystemFont(ofSize:20)
        let bold=UIFont.boldSystemFont(ofSize:11)
        let renderer=UIGraphicsPDFRenderer(bounds:page)
        let number=NumberFormatter()
        number.locale=locale
        number.numberStyle = .decimal
        number.maximumFractionDigits=3
        func decimal(_ value: Decimal) -> String {
            number.string(from:NSDecimalNumber(decimal:value)) ?? value.description
        }
        func mm(_ value: Int64) -> String { decimal(Decimal(value)/1000) }
        func text(_ value: String, _ x: CGFloat, _ y: CGFloat, _ style: UIFont=UIFont.systemFont(ofSize:10), _ color: UIColor = .black) {
            (value as NSString).draw(at:CGPoint(x:x,y:y),withAttributes:[.font:style,.foregroundColor:color])
        }
        let material: String
        switch result.spec.material {
        case .parquet: material="Паркет"
        case .laminate: material="Ламинат"
        case .vinyl: material="Винил"
        }
        let pieces=result.pieces
        let perPage=35
        let cutPages=(pieces.count+perPage-1)/perPage
        func footer(_ index: Int) { text("RenovateIt · \(index)/\(1+cutPages)",36,801,small,.darkGray) }
        do {
            try renderer.writePDF(to:url) { ctx in
                ctx.beginPage()
                text("RenovateIt · Раскладка пола",36,35,header)
                text("\(material) · \(result.spec.pattern == .rows ? "рядами" : "ёлочка") · \(result.spec.angle.formatted(.number.locale(locale)))°",36,66,bold)
                text("Доска: \(mm(result.spec.length)) × \(mm(result.spec.width)) мм · пропил \(mm(result.spec.kerf)) мм",36,88)
                text("Покрытие: \(decimal(result.area)) м² · подложка: \(decimal(result.underlayArea)) м²",36,106)
                text("Досок на раскрой: \(result.boards) · обрезков повторно: \(result.reused)",36,124)
                text("К покупке: \(result.packs) упаковок · запас \(decimal(result.spec.reserve)) % · стоимость \(decimal(result.cost))",36,142)
                if result.spec.pattern == .rows {
                    text("Шаг: \(mm(result.spec.stagger)) мм · минимум: \(mm(result.spec.minimumJoint ?? 0)) мм",36,160)
                }
                if !result.isValid {
                    text("Внимание: раскладка не соответствует заданным ограничениям",36,181,bold,.systemRed)
                }
                text("Нарушения стыков: \(result.jointViolations) · короткие: \(result.shortPieces) · узкие: \(result.narrowPieces) · фигурные: \(result.irregularPieces)",36,201)
                let all=pieces.flatMap(\.outline)
                if let minX=all.map(\.x).min(), let minY=all.map(\.y).min(),
                   let maxX=all.map(\.x).max(), let maxY=all.map(\.y).max(),
                   maxX>minX,maxY>minY {
                    let scale=min(510/(maxX-minX),500/(maxY-minY))
                    let g=ctx.cgContext
                    func point(_ p: FlooringPoint) -> CGPoint {
                        CGPoint(x:36+(p.x-minX)*scale,y:236+(p.y-minY)*scale)
                    }
                    g.setLineWidth(0.35)
                    for p in pieces {
                        guard let first=p.outline.first else { continue }
                        g.beginPath(); g.move(to:point(first))
                        for v in p.outline.dropFirst() { g.addLine(to:point(v)) }
                        g.closePath()
                        g.setStrokeColor(UIColor.darkGray.cgColor)
                        g.setFillColor((p.short || p.narrow ? UIColor.systemRed.withAlphaComponent(0.22) :
                           UIColor.systemGreen.withAlphaComponent(p.row.isMultiple(of:2) ? 0.1 : 0.18)).cgColor)
                        g.drawPath(using:.fillStroke)
                    }
                }
                text("Схема для прямоугольного помещения; перед резкой проверьте размеры и замки.",36,770,small,.darkGray)
                footer(1)
                for pageIndex in 0..<cutPages {
                    ctx.beginPage()
                    text("Ведомость раскроя",36,35,header)
                    let start=pageIndex*perPage
                    let end=min(start+perPage,result.cuts.count)
                    let labels:[(String,CGFloat)]=[("Ряд",36),("Деталь",75),("Доска",123),
                        ("Длина × ширина, мм",165),("Отступы, мм¹",307),("Примечание",445)]
                    for (label,x) in labels { text(label,x,70,bold) }
                    for i in start..<end {
                        let cut=result.cuts[i], p=pieces[cut.id-1], y=93+CGFloat(i-start)*19
                        text(String(p.row),36,y); text(String(cut.id),75,y); text(String(cut.stock),123,y)
                        text("\(mm(p.length)) × \(mm(p.width))",165,y)
                        text("\(mm(cut.from)) / \(mm(cut.across))",307,y)
                        var notes=[String]()
                        if cut.reused { notes.append("остаток") }
                        if p.vertical { notes.append("поворот") }
                        if !p.rectangular { notes.append("фигурная") }
                        text(notes.joined(separator:", "),445,y,small)
                    }
                    text("¹ Вдоль доски от начала / поперёк от края заготовки.",36,772,small,.darkGray)
                    footer(pageIndex+2)
                }
            }
        } catch { try? FileManager.default.removeItem(at:url); throw error }
        return url
    }
}
