import SwiftUI
import Foundation
import RenovateCore

struct TilesView: View {
    let roomName: String?
    let roomID: UUID?
    init(room: RenovationRoom? = nil) {
        roomName = room?.name
        roomID = room?.id
        guard let room, let rect = RoomCalculationInputs.rectangle(room.plan, allowingObstacles: true) else { return }
        func metres(_ value: Int64) -> String { NSDecimalNumber(decimal: Decimal(value) / 1_000_000).stringValue }
        _surfaceWidth = State(initialValue: metres(rect.width))
        _surfaceHeight = State(initialValue: metres(rect.length))
        _holes = State(initialValue: room.plan.obstacles.map { item in
            HoleDraft(x: metres(item.origin.x - rect.minX), y: metres(item.origin.y - rect.minY),
                      width: metres(item.width), height: metres(item.depth))
        })
    }

    @Environment(\.locale) private var locale
    @State private var surfaceWidth = ""
    @State private var surfaceHeight = ""
    @State private var width = ""
    @State private var height = ""
    @State private var joint = "3"
    @State private var kerf = "3"
    @State private var narrow = "100"
    @State private var quantity = "5"
    @State private var reserve = "0"
    @State private var price = "0"
    @State private var pattern = TilePattern.straight
    @State private var centered = false
    @State private var floorStart = false
    @State private var angle = "0"
    @State private var shiftX = "0"
    @State private var shiftY = "0"
    @State private var pending: Task<Void, Never>?
    @State private var output: [TileLayout] = []
    @State private var activeIndex = 0
    @State private var showOutput = false
    @State private var exportFormat = TileExportFormat.pdf
    @State private var document: TileExportFile?
    @State private var showExporter = false
    @State private var exportError: String?
    @State private var holes: [HoleDraft] = []

    private struct HoleDraft: Identifiable {
        let id = UUID()
        var x = "0", y = "0", width = "", height = ""
    }
    @State private var errorText: String?

    private struct SavedInputs: Codable {
        let fields: [String: String]
        let pattern: String
        let centered, floorStart: Bool
    }

    private var savedInputs: SavedInputs {
        SavedInputs(fields: [
            "width": width,
            "height": height,
            "joint": joint,
            "kerf": kerf,
            "narrow": narrow,
            "quantity": quantity,
            "reserve": reserve,
            "price": price,
            "angle": angle,
            "shiftX": shiftX,
            "shiftY": shiftY
        ], pattern: pattern.rawValue, centered: centered, floorStart: floorStart)
    }

    private func applySavedInputs(_ value: SavedInputs) {
        guard let nextPattern = TilePattern(rawValue: value.pattern),
              value.fields.values.allSatisfy({ $0.count <= 30 }) else { return }
        pattern = nextPattern; centered = value.centered; floorStart = value.floorStart
        width = value.fields["width"] ?? width
        height = value.fields["height"] ?? height
        joint = value.fields["joint"] ?? joint
        kerf = value.fields["kerf"] ?? kerf
        narrow = value.fields["narrow"] ?? narrow
        quantity = value.fields["quantity"] ?? quantity
        reserve = value.fields["reserve"] ?? reserve
        price = value.fields["price"] ?? price
        angle = value.fields["angle"] ?? angle
        shiftX = value.fields["shiftX"] ?? shiftX
        shiftY = value.fields["shiftY"] ?? shiftY
    }

    private struct Input: Sendable {
        let w, h: Int
        let spec: TileSpec
        let place: TilePlacement
        let cutouts: [TileCutout]
    }

    var body: some View {
        Form {
            Section {
                if let roomName { Text(roomName).font(.headline) }
                decimalField("Ширина поверхности, м", $surfaceWidth)
                decimalField("Длина или высота, м", $surfaceHeight)
            } header: { Text("Прямоугольная поверхность") }
            Section {
                ForEach($holes) { $hole in
                    VStack(alignment:.leading,spacing:9) {
                        decimalField("От левого края, м", $hole.x)
                        decimalField("От верхнего края, м", $hole.y)
                        decimalField("Ширина, м", $hole.width)
                        decimalField("Высота, м", $hole.height)
                    }
                }.onDelete { holes.remove(atOffsets:$0) }
                Button("Добавить проём или препятствие") { holes.append(HoleDraft()) }.disabled(holes.count >= 32)
            } header: { Text("Проёмы и препятствия") }
            Section("Плитка и упаковка") {
                decimalField("Ширина плитки, мм", $width)
                decimalField("Длина плитки, мм", $height)
                decimalField("Шов, мм", $joint)
                decimalField("Ширина пропила, мм", $kerf)
                decimalField("Минимальная ширина обрезка, мм", $narrow)
                TextField("Плиток в упаковке", text: $quantity).keyboardType(.numberPad)
                decimalField("Запас, %", $reserve)
                decimalField("Цена упаковки", $price)
            }
            Section("Раскладка") {
                Picker("Рисунок", selection: $pattern) {
                    ForEach(TilePattern.allCases) { x in Text(patternName(x)).tag(x) }
                }
                Toggle("Начать от пола", isOn: $floorStart)
                if !floorStart {
                    Toggle("По центру", isOn: $centered)
                    decimalField("Поворот, °", $angle, signed: true)
                    decimalField("Сдвиг по горизонтали, мм", $shiftX, signed: true)
                    decimalField("Сдвиг по вертикали, мм", $shiftY, signed: true)
                }
            }
            if let errorText { Text(errorText).foregroundStyle(.red) }
            if pending != nil { ProgressView() }
            if let roomID {
                Section("Параметры проекта") {
                    ProjectDraftButtons(roomID: roomID, kind: .tiles, snapshot: { savedInputs }, apply: applySavedInputs)
                }
            }
            Button("Рассчитать") { calculate(compare: false) }.disabled(pending != nil)
            Button("Сравнить варианты") { calculate(compare: true) }.disabled(pending != nil || floorStart)
        }
        .navigationTitle("Плитка")
        .scrollDismissesKeyboard(.interactively)
        .navigationDestination(isPresented: $showOutput) {
            if !output.isEmpty {
                resultView(output[activeIndex])
            }
        }
        .fileExporter(isPresented:$showExporter,document:document,contentType:exportFormat.contentType,
                      defaultFilename:"RenovateIt-плитка") { outcome in
            if case .failure = outcome { exportError = "Не удалось сохранить файл." }
            document = nil
        }
        .alert("Экспорт раскладки",isPresented:Binding(get:{exportError != nil},set:{ if !$0 { exportError = nil } })) {
            Button("OK") { exportError = nil }
        } message: { Text(exportError ?? "") }
        .onDisappear {
            if let pending {
                pending.cancel()
                self.pending = nil
            }
        }
    }

    private func decimalField(_ title: String, _ value: Binding<String>, signed: Bool = false) -> some View {
        TextField(title, text:value).keyboardType(signed ? .numbersAndPunctuation : .decimalPad)
    }

    private func patternName(_ p: TilePattern) -> String {
        switch p {
        case .straight: return "Прямая"
        case .half: return "Смещение ½"
        case .third: return "Смещение ⅓"
        case .herringbone: return "Ёлочка"
        }
    }

    private func decimal(_ raw: String) throws -> Decimal {
        let s = raw.trimmingCharacters(in:.whitespacesAndNewlines).replacingOccurrences(of:",",with:".")
        guard s.count <= 24, s.range(of:#"^-?[0-9]+(\.[0-9]{1,6})?$"#,options:.regularExpression) != nil,
              let value = Decimal(string:s,locale:Locale(identifier:"en_US_POSIX")) else {
            throw TileLayoutError.invalidInput
        }
        return value
    }

    private func number(_ s: String, scale: Int) throws -> Int {
        var input = try decimal(s)*Decimal(scale), output = Decimal()
        guard abs(NSDecimalNumber(decimal:input).doubleValue) <= 3_000_000_000 else { throw TileLayoutError.invalidInput }
        NSDecimalRound(&output,&input,0,.plain)
        return NSDecimalNumber(decimal:output).intValue
    }

    private func readInput() throws -> Input {
        let spec = try TileSpec(width:number(width,scale:1000),height:number(height,scale:1000),
                                joint:number(joint,scale:1000),kerf:number(kerf,scale:1000),
                                narrow:number(narrow,scale:1000),perPack:number(quantity,scale:1),
                                reserve:decimal(reserve),packPrice:decimal(price))
        guard let q = Int(quantity.trimmingCharacters(in:.whitespacesAndNewlines)), q == spec.perPack else {
            throw TileLayoutError.invalidInput
        }
        let place: TilePlacement
        if floorStart { place = .init(pattern:pattern,centered:true,startAtFloor:true) }
        else {
            place = try TilePlacement(pattern:pattern,angle:NSDecimalNumber(decimal:decimal(angle)).doubleValue,
                                      shiftX:number(shiftX,scale:1000),shiftY:number(shiftY,scale:1000),centered:centered)
        }
        let cutouts = try holes.map {
            try TileCutout(x:number($0.x,scale:1_000_000),y:number($0.y,scale:1_000_000),
                           width:number($0.width,scale:1_000_000),height:number($0.height,scale:1_000_000))
        }
        return try Input(w:number(surfaceWidth,scale:1_000_000),h:number(surfaceHeight,scale:1_000_000),
                         spec:spec,place:place,cutouts:cutouts)
    }

    private func calculate(compare: Bool) {
        do {
            let input = try readInput()
            errorText = nil
            pending = Task { @MainActor in
                let worker = Task.detached(priority:.userInitiated) {
                    if compare {
                        return try TileEstimator.compare(width:input.w,height:input.h,spec:input.spec,placement:input.place,cutouts:input.cutouts)
                    }
                    return [try TileEstimator.layout(width:input.w,height:input.h,spec:input.spec,placement:input.place,cutouts:input.cutouts)]
                }
                defer { if !Task.isCancelled { pending = nil } }
                do {
                    let result = try await withTaskCancellationHandler(operation:{ try await worker.value },onCancel:{ worker.cancel() })
                    guard !Task.isCancelled else { return }
                    output = result
                    activeIndex = 0
                    showOutput = true
                } catch {
                    guard !Task.isCancelled else { return }
                    errorText = tileError(error)
                }
            }
        } catch { errorText = tileError(error) }
    }

    private func tileError(_ error: Error) -> String {
        switch error as? TileLayoutError {
        case .tooManyCells: return "Слишком много деталей. Проверьте размеры поверхности и плитки."
        case .noLayout: return "При таких параметрах раскладка не покрывает поверхность."
        default: return "Проверьте размеры, швы и упаковку. Проёмы должны быть внутри поверхности. Для ёлочки нужны плитки с разными сторонами."
        }
    }

    private func formatted(_ number: Double) -> String {
        number.formatted(.number.locale(locale).precision(.fractionLength(0...3)))
    }

    private func resultView(_ result: TileLayout) -> some View {
        List {
            if output.count > 1 {
                Picker("Вариант", selection:$activeIndex) {
                    ForEach(output.indices,id:\.self) { i in
                        Text("\(i+1) · \(output[i].stock) плиток").tag(i)
                    }
                }
            }
            Section("Схема раскладки") {
                TilePlanPreview(result:result).frame(height:230)
                LabeledContent("Поворот",value:formatted(result.placement.angle)+"°")
                LabeledContent("Уложено без швов",value:formatted(result.installedM2)+" м²")
                LabeledContent("Целые / подрезка",value:"\(result.full) / \(result.trimmed)")
                if result.narrow > 0 { Label("Узких деталей: \(result.narrow)",systemImage:"exclamationmark.triangle") }
                if result.reviewPieces > 0 { Label("Сложных деталей: \(result.reviewPieces). Проверьте раскрой вручную.",systemImage:"scissors") }
            }
            Section("Количество и покупка") {
                LabeledContent("Плиток в раскрое",value:String(result.stock))
                LabeledContent("Детали из обрезков",value:String(result.reused))
                LabeledContent("Упаковок к покупке",value:String(result.packs))
                LabeledContent("Плиток к покупке",value:String(result.purchasedTiles))
                LabeledContent("Стоимость",value:formatted(NSDecimalNumber(decimal:result.cost).doubleValue))
            }
            Section {
                NavigationLink("Ведомость раскроя") {
                    List(result.cuts) { cut in
                        VStack(alignment:.leading) {
                            Text("Деталь \(cut.id) · плитка \(cut.stock)")
                            Text("\(formatted(Double(cut.width)/1000)) × \(formatted(Double(cut.height)/1000)) мм")
                                .font(.subheadline)
                            Text("От края: \(formatted(Double(cut.x)/1000)), \(formatted(Double(cut.y)/1000)) мм")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }.navigationTitle("Ведомость раскроя")
                }
            }
            if let roomID {
                ProjectResultSaveButton(roomID: roomID, kind: .tiles) {
                    try TileExporter.make(result, format: .pdf, locale: locale).data
                }
            }
        }.navigationTitle("Раскладка плитки")
            .toolbar {
                ToolbarItem(placement:.topBarTrailing) {
                    Menu {
                        ForEach(TileExportFormat.allCases) { format in
                            Button(format.rawValue) { export(result,format:format) }
                        }
                    } label: { Label("Экспорт",systemImage:"square.and.arrow.up") }
                }
            }
    }

    private func export(_ result: TileLayout, format: TileExportFormat) {
        do {
            document = try TileExporter.make(result,format:format,locale:locale)
            exportFormat = format
            showExporter = true
        } catch TileExportError.tooManyCutRows {
            exportError = "В ведомости больше 6 000 деталей. Разбейте поверхность на части или сохраните схему как PNG/JPG."
        } catch {
            exportError = "Не удалось подготовить файл."
        }
    }
}

private struct TilePlanPreview: View {
    let result: TileLayout

    var body: some View {
        Canvas { context,size in
            let maxX = CGFloat(result.surfaceWidth), maxY = CGFloat(result.surfaceHeight)
            guard maxX > 0, maxY > 0, size.width > 8, size.height > 8 else { return }
            let scale = min((size.width-8)/CGFloat(maxX),(size.height-8)/CGFloat(maxY))
            let left = (size.width-CGFloat(maxX)*scale)/2
            let top = (size.height-CGFloat(maxY)*scale)/2
            func point(_ p: TilePoint) -> CGPoint { CGPoint(x:left+CGFloat(p.x)*scale,y:top+CGFloat(p.y)*scale) }
            context.stroke(Path(CGRect(x:left,y:top,width:maxX*scale,height:maxY*scale)),with:.color(.secondary),lineWidth:0.5)
            for piece in result.pieces {
                var path = Path()
                for polygon in piece.polygons {
                    guard let first = polygon.first else { continue }
                    path.move(to:point(first))
                    for p in polygon.dropFirst() { path.addLine(to:point(p)) }
                    path.closeSubpath()
                }
                let tint: Color = piece.narrow ? .orange : piece.full ? .mint : .teal
                context.fill(path,with:.color(tint.opacity(0.35)))
                // Fragment boundaries are an internal representation, not extra cut lines.
                if piece.polygons.count == 1 { context.stroke(path,with:.color(tint),lineWidth:0.65) }
            }
        }.accessibilityLabel("План раскладки плитки")
    }
}
