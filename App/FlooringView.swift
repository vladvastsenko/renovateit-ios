import SwiftUI
import Foundation
import RenovateCore

struct FlooringView: View {
    let roomName: String?
    let roomID: UUID?
    init(roomName: String? = nil, roomID: UUID? = nil, rectangle: RoomCalculationInputs.Rectangle? = nil) {
        self.roomName = roomName
        self.roomID = roomID
        _roomLength = State(initialValue: rectangle.map { NSDecimalNumber(decimal: Decimal($0.length) / 1_000_000).stringValue } ?? "")
        _roomWidth = State(initialValue: rectangle.map { NSDecimalNumber(decimal: Decimal($0.width) / 1_000_000).stringValue } ?? "")
    }

    @State private var material: FlooringMaterial = .laminate
    @State private var connection: FlooringInstallation = .click
    @State private var pattern: FlooringPattern = .rows
    @State private var roomLength = ""
    @State private var roomWidth = ""
    @State private var length = ""
    @State private var width = ""
    @State private var minimumJoint = ""
    @State private var stagger = ""
    @State private var gap = "10"
    @State private var kerf = "3"
    @State private var minimumEnd = "0"
    @State private var minimumWidth = "0"
    @State private var alongShift = "0"
    @State private var acrossShift = "0"
    @State private var reserve = "10"
    @State private var packInput = ""
    @State private var packPrice = "0"
    @State private var packByArea = false
    @State private var underlayArea = ""
    @State private var underlayPrice = "0"
    @State private var angle = 0
    @State private var results: [FlooringResult] = []
    @State private var resultIndex = 0
    @State private var presenting = false
    @State private var busy = false
    @State private var reportError: String?
    @Environment(\.locale) private var locale
    @State private var catalogOpen = false
    @State private var catalogTitle = ""

    private var category: MaterialCategory {
        switch material {
        case .laminate: return .laminate
        case .parquet: return .parquet
        case .vinyl: return .vinyl
        }
    }

    private func useMaterial(_ item: CatalogMaterial) {
        catalogTitle = item.name
        length = item.lengthMM.map { NSDecimalNumber(decimal: $0).stringValue } ?? ""
        width = item.widthMM.map { NSDecimalNumber(decimal: $0).stringValue } ?? ""
        minimumJoint = item.minimumJointMM.map { NSDecimalNumber(decimal: $0).stringValue } ?? ""
        stagger = ""
        if let n = item.unitsPerPack { packByArea = false; packInput = String(n) }
        else { packByArea = true; packInput = item.areaPerPack.map { NSDecimalNumber(decimal: $0).stringValue } ?? "" }
        // A store price can be per metre, board or carton. Ask for the carton price separately.
        packPrice = "0"
        catalogOpen = false
    }

    private struct SavedInputs: Codable {
        let fields: [String: String]
        let material, connection, pattern: String
        let packByArea: Bool
        let angle: Int
    }

    private var savedInputs: SavedInputs {
        SavedInputs(fields: [
            "length": length,
            "width": width,
            "minimumJoint": minimumJoint,
            "stagger": stagger,
            "gap": gap,
            "kerf": kerf,
            "minimumEnd": minimumEnd,
            "minimumWidth": minimumWidth,
            "alongShift": alongShift,
            "acrossShift": acrossShift,
            "reserve": reserve,
            "packInput": packInput,
            "packPrice": packPrice,
            "underlayArea": underlayArea,
            "underlayPrice": underlayPrice,
            "catalogTitle": catalogTitle
        ], material: material.rawValue, connection: connection.rawValue, pattern: pattern.rawValue,
        packByArea: packByArea, angle: angle)
    }

    private func applySavedInputs(_ value: SavedInputs) {
        guard let nextMaterial = FlooringMaterial(rawValue: value.material),
              let nextConnection = FlooringInstallation(rawValue: value.connection),
              let nextPattern = FlooringPattern(rawValue: value.pattern),
              [0,45,90,135,180,225,270,315].contains(value.angle),
              value.fields.values.allSatisfy({ $0.count <= 200 }) else { return }
        restoredMaterial = nextMaterial == material ? nil : nextMaterial
        material = nextMaterial
        connection = nextConnection
        pattern = nextConnection == .click ? .rows : nextPattern
        packByArea = value.packByArea
        angle = value.angle
        length = value.fields["length"] ?? length
        width = value.fields["width"] ?? width
        minimumJoint = value.fields["minimumJoint"] ?? minimumJoint
        stagger = value.fields["stagger"] ?? stagger
        gap = value.fields["gap"] ?? gap
        kerf = value.fields["kerf"] ?? kerf
        minimumEnd = value.fields["minimumEnd"] ?? minimumEnd
        minimumWidth = value.fields["minimumWidth"] ?? minimumWidth
        alongShift = value.fields["alongShift"] ?? alongShift
        acrossShift = value.fields["acrossShift"] ?? acrossShift
        reserve = value.fields["reserve"] ?? reserve
        packInput = value.fields["packInput"] ?? packInput
        packPrice = value.fields["packPrice"] ?? packPrice
        underlayArea = value.fields["underlayArea"] ?? underlayArea
        underlayPrice = value.fields["underlayPrice"] ?? underlayPrice
        catalogTitle = value.fields["catalogTitle"] ?? catalogTitle
    }

    @State private var restoredMaterial: FlooringMaterial?

    private func title(_ material: FlooringMaterial) -> LocalizedStringKey {
        switch material {
        case .parquet: return "Паркет"
        case .laminate: return "Ламинат"
        case .vinyl: return "Винил"
        }
    }

    private func field(_ label: LocalizedStringKey, _ binding: Binding<String>, signed: Bool = false) -> some View {
        TextField(label,text:binding).keyboardType(signed ? .numbersAndPunctuation : .decimalPad)
    }

    private func parse(_ raw: String, signed: Bool = false) throws -> Decimal {
        let s=raw.trimmingCharacters(in:.whitespacesAndNewlines).replacingOccurrences(of:",",with:".")
        let regex=signed ? #"^-?[0-9]+(\.[0-9]{1,6})?$"# : #"^[0-9]+(\.[0-9]{1,6})?$"#
        guard s.count<=24, s.range(of:regex,options:.regularExpression) != nil,
              let value=Decimal(string:s,locale:Locale(identifier:"en_US_POSIX")) else { throw FlooringError.invalidInput }
        return value
    }

    private func dimension(_ raw: String, factor: Int=1000, signed: Bool=false) throws -> Int64 {
        let n=try parse(raw,signed:signed)*Decimal(factor)
        var input=n, rounded=Decimal()
        NSDecimalRound(&rounded,&input,0,.plain)
        guard (-1_000_000_000...1_000_000_000).contains(rounded) else { throw FlooringError.invalidInput }
        return NSDecimalNumber(decimal:rounded).int64Value
    }

    private func optionalDecimal(_ raw: String) throws -> Decimal? { raw.isEmpty ? nil : try parse(raw) }

    private func readSpec() throws -> FlooringSpec {
        let boardLength=try dimension(length)
        let boardWidth=try dimension(width)
        let minimum=pattern == .rows && !minimumJoint.isEmpty ? try dimension(minimumJoint) : nil
        let actualStep=pattern == .rows && !stagger.isEmpty ? try dimension(stagger) : boardLength/2
        let count: Int?
        if packByArea { count=nil }
        else {
            guard let n=Int(packInput) else { throw FlooringError.invalidInput }
            count=n
        }
        var result=try FlooringSpec(length:boardLength,width:boardWidth,material:material,minimumJoint:minimum,
            stagger:actualStep,packBoards:count,packArea:packByArea ? parse(packInput) : nil)
        result.gap=try dimension(gap)
        result.kerf=try dimension(kerf)
        result.minimumEnd=try dimension(minimumEnd)
        result.minimumWidth=try dimension(minimumWidth)
        result.alongShift=try dimension(alongShift,signed:true)
        result.acrossShift=try dimension(acrossShift,signed:true)
        result.reserve=try parse(reserve)
        result.packPrice=try parse(packPrice)
        result.underlayPackArea=try optionalDecimal(underlayArea)
        result.underlayPackPrice=try parse(underlayPrice)
        result.angle=Double(angle)
        result.installation=connection
        result.pattern=pattern
        return result
    }

    private func calculate(compare: Bool) {
        do {
            let spec=try readSpec()
            let a=try dimension(roomLength,factor:1_000_000), b=try dimension(roomWidth,factor:1_000_000)
            busy=true
            Task {
                let report=await Task.detached(priority:.userInitiated) { Result { () throws -> [FlooringResult] in
                    if compare { return try FlooringCalculator.compare(roomLength:a,roomWidth:b,spec:spec) }
                    return [try FlooringCalculator.layout(roomLength:a,roomWidth:b,spec:spec)]
                } }.value
                busy=false
                switch report {
                case let .success(value): results=value; resultIndex=0; presenting=true
                case let .failure(error): show(error)
                }
            }
        } catch { show(error) }
    }

    private func show(_ error: Error) {
        switch error as? FlooringError {
        case .missingManufacturerMinimum: reportError="Укажите минимум из инструкции к выбранному покрытию."
        case .layoutLimit: reportError="Раскладка слишком велика для точного расчёта. Разбейте площадь на части."
        case .coverageMismatch: reportError="Не удалось проверить покрытие всей площади. Попробуйте другое направление укладки."
        default: reportError="Проверьте размеры, смещение и параметры упаковки."
        }
    }

    var body: some View {
        Form {
            Section("Помещение") {
                if let roomName { Text(roomName) }
                field("Длина помещения, м",$roomLength).disabled(roomName != nil)
                field("Ширина помещения, м",$roomWidth).disabled(roomName != nil)
                Text("Расчёт для прямоугольного помещения. Вычеты и сложные контуры пока не поддерживаются.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("Покрытие") {
                Picker("Материал",selection:$material) {
                    ForEach(FlooringMaterial.allCases) { Text(title($0)).tag($0) }
                }
                Button("Выбрать из «Моих материалов»", systemImage: "books.vertical") {
                    catalogOpen = true
                }
                if !catalogTitle.isEmpty {
                    Text(catalogTitle).foregroundStyle(.secondary)
                    Text("Проверьте параметры покрытия и введите цену именно за упаковку.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                field("Длина доски, мм",$length)
                field("Ширина доски, мм",$width)
                Picker("Соединение",selection:$connection) {
                    Text("Замок").tag(FlooringInstallation.click)
                    Text("Клей").tag(FlooringInstallation.glue)
                }
                if connection == .glue {
                    Picker("Рисунок",selection:$pattern) {
                        Text("Рядами").tag(FlooringPattern.rows)
                        Text("Ёлочка").tag(FlooringPattern.herringbone)
                    }
                }
                if pattern == .rows {
                    field("Мин. смещение стыков по инструкции, мм",$minimumJoint)
                        .accessibilityIdentifier("floor.minimumJoint")
                    Text(material == .vinyl
                         ? "Введите минимум для выбранного покрытия, если он указан производителем."
                         : "Для паркета и ламината поле обязательно. Введите 0 только если инструкция не задаёт минимум.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Toggle("Площадь на упаковке вместо числа досок",isOn:$packByArea)
                field(packByArea ? "Площадь упаковки, м²" : "Штук в упаковке",$packInput)
                field("Цена упаковки",$packPrice)
                field("Запас, %",$reserve)
            }
            Section("Раскладка и раскрой") {
                if pattern == .rows {
                    field("Шаг смещения, мм (пусто = ½ доски)",$stagger)
                }
                field("Зазор у стены, мм",$gap)
                field("Ширина пропила, мм",$kerf)
                field("Мин. длина крайнего отрезка, мм",$minimumEnd)
                field("Мин. ширина полосы, мм",$minimumWidth)
                field("Сдвиг вдоль доски, мм",$alongShift,signed:true)
                field("Сдвиг поперёк доски, мм",$acrossShift,signed:true)
                Picker("Направление",selection:$angle) {
                    ForEach([0,45,90,135,180,225,270,315],id:\.self) { Text("\($0)°").tag($0) }
                }
            }
            Section("Подложка") {
                field("Площадь упаковки подложки, м²",$underlayArea)
                field("Цена упаковки подложки",$underlayPrice)
            }
            if let roomID {
                Section("Параметры проекта") {
                    ProjectDraftButtons(roomID: roomID, kind: .flooring, snapshot: { savedInputs }, apply: applySavedInputs)
                }
            }
            Button("Рассчитать") { calculate(compare:false) }.accessibilityIdentifier("floor.calculate")
            Button("Сравнить варианты") { calculate(compare:true) }
            if busy { ProgressView() }
        }
        .disabled(busy)
        .sheet(isPresented: $catalogOpen) {
            NavigationStack {
                CatalogView(category: category, useMaterial: useMaterial)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { catalogOpen = false } } }
            }
        }
        .onChange(of:material) { _, value in
            if restoredMaterial == value { restoredMaterial = nil; return }
            minimumJoint = ""; catalogTitle = ""; length = ""; width = ""; packInput = ""; packPrice = "0"; stagger = ""
        }
        .onChange(of:connection) { _,value in if value == .click { pattern = .rows } }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Напольные покрытия")
        .navigationDestination(isPresented:$presenting) { destination }
        .alert("Не удалось рассчитать",isPresented:Binding(get:{reportError != nil},set:{if !$0 { reportError=nil }})) {
            Button("OK",role:.cancel) { reportError=nil }
        } message: { Text(reportError ?? "") }
    }

    private func number(_ number: Decimal, digits:Int=3) -> String {
        let formatter=NumberFormatter()
        formatter.locale=locale
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits=digits
        return formatter.string(from:NSDecimalNumber(decimal:number)) ?? number.description
    }

    @ViewBuilder private var destination: some View {
        if results.indices.contains(resultIndex) {
            let r=results[resultIndex]
            List {
                if results.count>1 {
                    Picker("Вариант",selection:$resultIndex) {
                        ForEach(results.indices,id:\.self) { i in
                            Text(results[i].isValid ? "№\(i+1) · подходит" : "№\(i+1) · проверьте ограничения").tag(i)
                        }
                    }
                }
                Section("Результат") {
                    if !r.isValid { Text("Этот вариант не соответствует заданным ограничениям.").foregroundStyle(.red) }
                    LabeledContent("Площадь покрытия",value:number(r.area)+" м²")
                    LabeledContent("Досок на раскрой",value:String(r.boards))
                    LabeledContent("Применённые обрезки",value:String(r.reused))
                    LabeledContent("Упаковок с запасом",value:String(r.packs))
                    if let purchased=r.purchasedBoards { LabeledContent("Досок к покупке",value:String(purchased)) }
                    LabeledContent("Площадь подложки",value:number(r.underlayArea)+" м²")
                    if r.underlayPacks>0 { LabeledContent("Упаковок подложки",value:String(r.underlayPacks)) }
                    LabeledContent("Стоимость",value:number(r.cost,digits:2))
                }
                Section("Ограничения раскладки") {
                    if r.spec.pattern == .rows {
                        LabeledContent("Выбранный шаг",value:number(Decimal(r.spec.stagger)/1000)+" мм")
                        LabeledContent("Нарушения мин. смещения",value:String(r.jointViolations))
                    }
                    LabeledContent("Короткие отрезки",value:String(r.shortPieces))
                    LabeledContent("Узкие полосы",value:String(r.narrowPieces))
                    if r.irregularPieces>0 { LabeledContent("Фигурные отрезки, проверить",value:String(r.irregularPieces)) }
                }
                Section("План") { preview(r).frame(height:230).accessibilityLabel("План раскладки досок") }
                Section("Ведомость раскроя") {
                    NavigationLink("Открыть раскрой") { cutList(r) }
                    NavigationLink("Экспорт PDF") { FlooringExportView(result:r, roomID: roomID) }
                }
            }.navigationTitle("Раскладка пола")
        }
    }

    private func preview(_ r: FlooringResult) -> some View {
        Canvas { context,size in
            let all=r.pieces.flatMap(\.outline)
            guard !all.isEmpty, let minX=all.map(\.x).min(), let minY=all.map(\.y).min(),
                  let maxX=all.map(\.x).max(), let maxY=all.map(\.y).max(),
                  maxX>minX,maxY>minY,size.width>16,size.height>16 else { return }
            let scale=min(Double(size.width-16)/(maxX-minX),Double(size.height-16)/(maxY-minY))
            func p(_ value: FlooringPoint) -> CGPoint {
                CGPoint(x:8+(value.x-minX)*scale,y:8+(value.y-minY)*scale)
            }
            for piece in r.pieces {
                guard let first=piece.outline.first else { continue }
                var path=Path()
                path.move(to:p(first))
                for point in piece.outline.dropFirst() { path.addLine(to:p(point)) }
                path.closeSubpath()
                context.fill(path,with:.color(piece.short || piece.narrow ? .red.opacity(0.35) : .green.opacity(piece.row.isMultiple(of:2) ? 0.18 : 0.28)))
                context.stroke(path,with:.color(.secondary),lineWidth:0.6)
            }
        }
    }

    private func cutList(_ r: FlooringResult) -> some View {
        List(r.cuts) { cut in
            let p=r.pieces[cut.id-1]
            VStack(alignment:.leading,spacing:4) {
                Text("Ряд \(p.row) · деталь \(p.id) · доска \(cut.stock)")
                Text(number(Decimal(p.length)/1000)+" × "+number(Decimal(p.width)/1000)+" мм")
                Text("От начала доски: "+number(Decimal(cut.from)/1000)+" мм")
                if cut.across>0 { Text("Поперечный отступ: "+number(Decimal(cut.across)/1000)+" мм") }
                if cut.reused { Text("Из остатка").foregroundStyle(.secondary) }
            }
        }.navigationTitle("Ведомость раскроя")
    }
}
