import SwiftUI
import Foundation
import UniformTypeIdentifiers
import RenovateCore

struct WallpaperView: View {
    let roomName: String?
    let roomID: UUID?
    init(roomName: String? = nil, roomID: UUID? = nil, sourceWalls: [RoomCalculationInputs.Wall]? = nil) {
        self.roomName = roomName
        self.roomID = roomID
        _walls = State(initialValue: sourceWalls?.map { wall in
            WallInput(width: String(wall.width), height: String(wall.height), openings: wall.holes.map { h in
                OpeningInput(left: String(h.x), top: String(h.y), width: String(h.width), height: String(h.height))
            })
        } ?? [WallInput()])
    }

    private struct OpeningInput: Identifiable {
        let id = UUID()
        var left = "0", top = "0", width = "", height = ""
    }
    private struct WallInput: Identifiable {
        let id = UUID()
        var width = "", height = "", openings: [OpeningInput] = []
    }
    private struct RemnantInput: Identifiable, Codable {
        var id = UUID()
        var length = "", phase = "0"
    }
    @State private var walls = [WallInput()]
    @State private var remnants: [RemnantInput] = []
    @State private var width = "530"
    @State private var length = "10050"
    @State private var repeatLength = ""
    @State private var drop = ""
    @State private var shift = "0"
    @State private var topTrim = "50"
    @State private var bottomTrim = "50"
    @State private var firstPhase = "0"
    @State private var rollPhase = "0"
    @State private var reserve = "10"
    @State private var rollPrice = "0"
    @State private var glueGrams = "0"
    @State private var gluePack = "0"
    @State private var gluePrice = "0"
    @State private var match = WallpaperMatch.free
    @State private var reverse = false
    @State private var results: [WallpaperResult] = []
    @State private var selected = 0
    @State private var showResults = false
    @State private var error: String?
    @State private var exportError = false
    @State private var exporting = false
    @State private var pdf: WallpaperPDFDocument?
    @State private var calculatedWalls: [WallpaperWall] = []
    @State private var calculatedWidth = 0

    private struct SavedInputs: Codable {
        let fields: [String: String]
        let match: String
        let reverse: Bool
        let remnants: [RemnantInput]
    }

    private var savedInputs: SavedInputs {
        SavedInputs(fields: [
            "width": width,
            "length": length,
            "repeatLength": repeatLength,
            "drop": drop,
            "shift": shift,
            "topTrim": topTrim,
            "bottomTrim": bottomTrim,
            "firstPhase": firstPhase,
            "rollPhase": rollPhase,
            "reserve": reserve,
            "rollPrice": rollPrice,
            "glueGrams": glueGrams,
            "gluePack": gluePack,
            "gluePrice": gluePrice
        ], match: match.rawValue, reverse: reverse, remnants: remnants)
    }

    private func applySavedInputs(_ value: SavedInputs) {
        guard let next = WallpaperMatch(rawValue: value.match),
              value.fields.values.allSatisfy({ $0.count <= 30 }),
              value.remnants.count <= 64,
              Set(value.remnants.map(\.id)).count == value.remnants.count else { return }
        match = next; reverse = value.reverse; remnants = value.remnants
        width = value.fields["width"] ?? width
        length = value.fields["length"] ?? length
        repeatLength = value.fields["repeatLength"] ?? repeatLength
        drop = value.fields["drop"] ?? drop
        shift = value.fields["shift"] ?? shift
        topTrim = value.fields["topTrim"] ?? topTrim
        bottomTrim = value.fields["bottomTrim"] ?? bottomTrim
        firstPhase = value.fields["firstPhase"] ?? firstPhase
        rollPhase = value.fields["rollPhase"] ?? rollPhase
        reserve = value.fields["reserve"] ?? reserve
        rollPrice = value.fields["rollPrice"] ?? rollPrice
        glueGrams = value.fields["glueGrams"] ?? glueGrams
        gluePack = value.fields["gluePack"] ?? gluePack
        gluePrice = value.fields["gluePrice"] ?? gluePrice
    }

    private func decimal(_ raw: String) throws -> Decimal {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard text.count < 17, text.range(of: #"^-?[0-9]+(\.[0-9]{1,6})?$"#, options: .regularExpression) != nil,
              let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")) else {
            throw WallpaperError.invalidInput
        }
        return value
    }
    private func int(_ raw: String) throws -> Int {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count < 12, let value = Int(text) else { throw WallpaperError.invalidInput }
        return value
    }

    private func calculate(compare: Bool) {
        do {
            let inputWalls = try walls.map { item in
                let openings = try item.openings.map { input in
                    WallpaperOpening(left: try int(input.left), top: try int(input.top),
                                     width: try int(input.width), height: try int(input.height))
                }
                return WallpaperWall(width: try int(item.width), height: try int(item.height), openings: openings)
            }
            let stock = try remnants.map { item in
                WallpaperRemnant(length: try int(item.length), phase: match == .free ? 0 : try int(item.phase))
            }
            let spec = try WallpaperSpec(width: int(width), length: int(length), match: match,
                repeatLength: match == .free ? 0 : int(repeatLength), offset: match == .offset ? int(drop) : 0,
                firstPhase: match == .free ? 0 : int(firstPhase), rollPhase: match == .free ? 0 : int(rollPhase),
                topTrim: int(topTrim), bottomTrim: int(bottomTrim), shift: int(shift), reverse: match == .free && reverse,
                reserve: decimal(reserve), rollPrice: decimal(rollPrice), glueGramsPerSquareMetre: decimal(glueGrams),
                gluePackKg: decimal(gluePack), gluePrice: decimal(gluePrice), remnants: stock)
            results = compare
                ? try WallpaperPlanner.compare(walls: inputWalls, spec: spec)
                : [try WallpaperPlanner.calculate(walls: inputWalls, spec: spec)]
            calculatedWalls = inputWalls
            calculatedWidth = spec.width
            selected = 0
            error = nil
            showResults = true
        } catch WallpaperError.cannotFit {
            self.error = "Полоса с припусками и подгонкой рисунка не помещается в рулон."
        } catch WallpaperError.layoutTooLarge {
            self.error = "Слишком много деталей или упаковок для одного расчёта."
        } catch {
            self.error = "Проверьте размеры, положение проёмов, раппорт и остатки."
        }
    }

    var body: some View {
        Form {
            Section("Стены · размеры в мм") {
                if let roomName { Text(roomName).font(.headline) }
                ForEach($walls) { $wall in
                    DisclosureGroup("Стена \((walls.firstIndex(where: { $0.id == wall.id }) ?? 0) + 1)") {
                        TextField("Ширина стены", text: $wall.width).keyboardType(.numberPad)
                        TextField("Высота стены", text: $wall.height).keyboardType(.numberPad)
                        ForEach($wall.openings) { $opening in
                            DisclosureGroup("Проём") {
                                TextField("От левого края", text: $opening.left).keyboardType(.numberPad)
                                TextField("От верхнего края", text: $opening.top).keyboardType(.numberPad)
                                TextField("Ширина проёма", text: $opening.width).keyboardType(.numberPad)
                                TextField("Высота проёма", text: $opening.height).keyboardType(.numberPad)
                            }
                        }.onDelete { wall.openings.remove(atOffsets: $0) }
                        Button("Добавить проём") { wall.openings.append(OpeningInput()) }.disabled(wall.openings.count >= 32)
                    }
                }.onDelete { if $0.count < walls.count { walls.remove(atOffsets: $0) } }
                Button("Добавить стену") { walls.append(WallInput()) }.disabled(walls.count >= 32)
            }
            Section("Рулон и рисунок · мм") {
                TextField("Ширина рулона", text: $width).keyboardType(.numberPad)
                TextField("Длина рулона", text: $length).keyboardType(.numberPad)
                Picker("Стыковка рисунка", selection: $match) {
                    Text("Свободная").tag(WallpaperMatch.free)
                    Text("Прямая").tag(WallpaperMatch.straight)
                    Text("Со смещением").tag(WallpaperMatch.offset)
                }
                if match == .free { Toggle("Разворачивать каждую вторую полосу", isOn: $reverse) }
                if match != .free {
                    TextField("Раппорт", text: $repeatLength).keyboardType(.numberPad)
                    if match == .offset { TextField("Смещение рисунка", text: $drop).keyboardType(.numberPad) }
                    TextField("Фаза рисунка у потолка", text: $firstPhase).keyboardType(.numberPad)
                    TextField("Фаза рисунка в начале рулона", text: $rollPhase).keyboardType(.numberPad)
                }
                TextField("Верхний припуск", text: $topTrim).keyboardType(.numberPad)
                TextField("Нижний припуск", text: $bottomTrim).keyboardType(.numberPad)
                TextField("Начало раскладки от края", text: $shift).keyboardType(.numbersAndPunctuation)
            }
            Section("Имеющиеся остатки · мм") {
                ForEach($remnants) { $stock in
                    VStack(alignment: .leading) {
                        TextField("Длина остатка", text: $stock.length).keyboardType(.numberPad)
                        if match != .free { TextField("Фаза рисунка", text: $stock.phase).keyboardType(.numberPad) }
                    }
                }.onDelete { remnants.remove(atOffsets: $0) }
                Button("Добавить остаток") { remnants.append(RemnantInput()) }.disabled(remnants.count >= 128)
            }
            Section("Запас, цена и клей") {
                TextField("Запас, %", text: $reserve).keyboardType(.decimalPad)
                TextField("Цена рулона", text: $rollPrice).keyboardType(.decimalPad)
                TextField("Расход клея, г/м²", text: $glueGrams).keyboardType(.decimalPad)
                TextField("Масса упаковки, кг", text: $gluePack).keyboardType(.decimalPad)
                TextField("Цена упаковки клея", text: $gluePrice).keyboardType(.decimalPad)
            }
            if let error { Text(error).foregroundStyle(.red) }
            if let roomID {
                Section("Параметры проекта") {
                    ProjectDraftButtons(roomID: roomID, kind: .wallpaper, snapshot: { savedInputs }, apply: applySavedInputs)
                }
            }
            Button("Рассчитать") { calculate(compare: false) }
            Button("Сравнить раскладки") { calculate(compare: true) }
        }.navigationTitle("Обои").scrollDismissesKeyboard(.interactively)
            .navigationDestination(isPresented: $showResults) { resultView }
    }
    private func localized(_ value: Decimal) -> String {
        value.formatted(.number.precision(.fractionLength(0...3)))
    }
    @ViewBuilder private var resultView: some View {
        if results.indices.contains(selected) {
            let result = results[selected]
            List {
                if results.count > 1 {
                    Picker("Начало раскладки", selection: $selected) {
                        ForEach(results.indices, id: \.self) { i in Text("\(results[i].shift) мм").tag(i) }
                    }
                }
                Section("Расчёт") {
                    LabeledContent("Чистая площадь", value: localized(result.netArea) + " м²")
                    LabeledContent("Детали раскроя", value: String(result.pieces.count))
                    LabeledContent("Рулоны в раскрое", value: String(result.rolls.count))
                    LabeledContent("Из них новые", value: String(result.newRolls))
                    LabeledContent("Использовано остатков", value: String(result.existingUsed))
                    LabeledContent("Купить с запасом", value: String(result.purchasedRolls))
                    LabeledContent("Потери на подгонку", value: "\(result.patternWaste) мм")
                    LabeledContent("Сумма остатков после раскроя", value: "\(result.remaining) мм")
                    LabeledContent("Клей до запаса", value: localized(result.glueKg) + " кг")
                    LabeledContent("Упаковок клея к покупке", value: String(result.gluePacks))
                    LabeledContent("Стоимость", value: localized(result.total))
                }
                ForEach(result.rolls) { roll in
                    DisclosureGroup {
                        ForEach(roll.cuts) { cut in
                            let piece = result.pieces[cut.piece - 1]
                            VStack(alignment: .leading) {
                                Text("Стена \(piece.wall), полоса \(piece.strip)")
                                Text("\(cut.start)–\(cut.end) мм · пропуск \(cut.skipped) мм")
                                    .foregroundStyle(.secondary)
                                if piece.reversed { Text("Перевернуть полосу").foregroundStyle(.secondary) }
                            }
                        }
                    } label: {
                        Text("\(roll.existing ? "Остаток" : "Рулон") №\(roll.id) · осталось \(roll.remaining) мм")
                    }
                }
                if let roomID {
                    ProjectResultSaveButton(roomID: roomID, kind: .wallpaper) {
                        WallpaperPDF.render(result, walls: calculatedWalls, rollWidth: calculatedWidth)
                    }
                }
            }.navigationTitle("Раскрой обоев")
                .toolbar {
                    Button {
                        pdf = WallpaperPDFDocument(data: WallpaperPDF.render(
                            result, walls: calculatedWalls, rollWidth: calculatedWidth))
                        exporting = true
                    } label: { Label("Сохранить PDF", systemImage: "square.and.arrow.up") }
                }
                .fileExporter(isPresented: $exporting, document: pdf, contentType: .pdf,
                              defaultFilename: "RenovateIt-обои") { outcome in
                    if case .failure = outcome { exportError = true }
                    pdf = nil
                }
                .alert("Не удалось сохранить PDF", isPresented: $exportError) {
                    Button("OK", role: .cancel) {}
                }
        }
    }
}
