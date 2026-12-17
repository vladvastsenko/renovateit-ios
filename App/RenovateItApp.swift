import SwiftUI
import Foundation
import UniformTypeIdentifiers
import RenovateCore

@main
struct RenovateItApp: App {
    var body: some Scene {
        WindowGroup { RenovateHome() }
    }
}

struct PaintView: View {
    private struct CanDraft: Identifiable, Codable, Equatable {
        var id = UUID()
        var size = ""
        var price = ""
    }
    @Environment(\.locale) private var locale
    let sourceRoom: RenovationRoom?

    init(sourceRoom: RenovationRoom? = nil) { self.sourceRoom = sourceRoom }
    @State private var width = ""
    @State private var length = ""
    @State private var height = ""
    @State private var openings = "0"
    @State private var rate = ""
    @State private var reserve = "0"
    @State private var ceiling = false
    @State private var coats = 2
    @State private var directRate = false
    @State private var cans = [CanDraft()]
    @State private var showResult = false
    @State private var document: RenovateReport?
    @State private var exporting = false
    @State private var exportFailed = false
    @State private var restored = false
    @AppStorage("renovate.paint.draft.v1") private var savedDraft = Data()

    private struct Draft: Codable, Equatable {
        var width, length, height, openings, rate, reserve: String
        var ceiling, directRate: Bool
        var coats: Int
        var cans: [CanDraft]
    }

    private var draft: Draft {
        Draft(width: width, length: length, height: height, openings: openings, rate: rate, reserve: reserve,
              ceiling: ceiling, directRate: directRate, coats: coats, cans: cans)
    }

    private func applyDraft(_ prior: Draft, restoreGeometry: Bool) {
        guard (1...12).contains(prior.cans.count), (1...20).contains(prior.coats),
              Set(prior.cans.map(\.id)).count == prior.cans.count else { return }
        if restoreGeometry {
            width = prior.width; length = prior.length; height = prior.height; openings = prior.openings
        }
        rate = prior.rate; reserve = prior.reserve
        ceiling = prior.ceiling; directRate = prior.directRate; coats = prior.coats; cans = prior.cans
    }

    private func restoreDraft() {
        guard !restored else { return }
        if sourceRoom == nil, let prior = try? JSONDecoder().decode(Draft.self, from: savedDraft) {
            applyDraft(prior, restoreGeometry: true)
        }
        restored = true
    }

    private struct Result {
        let estimate: PaintEstimate
        let cans: [PaintCan]
    }

    private func decimal(_ value: String) throws -> Decimal {
        let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard normalized.count <= 24,
              normalized.range(of: #"^[0-9]+(\.[0-9]{1,6})?$"#, options: .regularExpression) != nil,
              let parsed = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX")) else {
            throw PaintError.invalidInput
        }
        return parsed
    }

    private func calculate() throws -> Result {
        let area: Decimal
        if let sourceRoom {
            let measures = try sourceRoom.plan.metrics()
            area = Decimal(measures.netWalls + (ceiling ? measures.grossFloor : 0))
        } else {
            area = try PaintEstimator.area(width: decimal(width), length: decimal(length),
                                           height: decimal(height), openings: decimal(openings),
                                           includeCeiling: ceiling)
        }
        let packages = try cans.map { row -> PaintCan in
            let ml = try decimal(row.size) * 1000
            guard ml >= 1, ml <= 100_000 else { throw PaintError.invalidInput }
            let integer = NSDecimalNumber(decimal: ml).intValue
            guard Decimal(integer) == ml else { throw PaintError.invalidInput }
            return try PaintCan(millilitres: integer, price: decimal(row.price))
        }
        let estimate = try PaintEstimator.estimate(area: area, coats: coats, rate: decimal(rate),
            unit: directRate ? .litresPerSquareMetre : .squareMetresPerLitre,
            reservePercent: decimal(reserve), cans: packages)
        return Result(estimate: estimate, cans: packages)
    }

    private func number(_ number: Decimal, digits: Int = 3) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = digits
        return formatter.string(from: NSDecimalNumber(decimal: number)) ?? number.description
    }

    private var form: some View {
        Form {
            Section("Помещение") {
                if let sourceRoom {
                    Text(sourceRoom.name)
                    Text("Площадь стен и проёмов берётся из плана.").font(.footnote).foregroundStyle(.secondary)
                } else {
                    TextField("Длина, м", text: $length).keyboardType(.decimalPad)
                    TextField("Ширина, м", text: $width).keyboardType(.decimalPad)
                    TextField("Высота, м", text: $height).keyboardType(.decimalPad)
                    TextField("Суммарная площадь проёмов, м²", text: $openings).keyboardType(.decimalPad)
                }
                Toggle("Включить потолок", isOn: $ceiling)
            }
            Section("Краска") {
                Stepper("Слоёв: \(coats)", value: $coats, in: 1...20)
                Picker("Единица расхода", selection: $directRate) {
                    Text("м²/л").tag(false)
                    Text("л/м²").tag(true)
                }
                TextField(directRate ? "Расход, л/м²" : "Укрывистость, м²/л", text: $rate).keyboardType(.decimalPad)
                TextField("Запас, %", text: $reserve).keyboardType(.decimalPad)
            }
            Section("Фасовки") {
                ForEach($cans) { $can in
                    VStack(alignment: .leading) {
                        TextField("Объём банки, л", text: $can.size).keyboardType(.decimalPad)
                        TextField("Цена банки", text: $can.price).keyboardType(.decimalPad)
                    }
                }
                .onDelete { offsets in
                    guard offsets.count < cans.count else { return }
                    cans.remove(atOffsets: offsets)
                }
                Button("Добавить фасовку") { cans.append(CanDraft()) }.disabled(cans.count >= 12)
            }
            if let sourceRoom {
                Section("Параметры проекта") {
                    ProjectDraftButtons(roomID: sourceRoom.id, kind: .paint, snapshot: { draft }) {
                        applyDraft($0, restoreGeometry: false)
                    }
                }
            }
            Button("Рассчитать") { showResult = true }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    var body: some View {
        form.navigationTitle("RenovateIt · Краска")
            .onAppear(perform: restoreDraft)
            .onChange(of: draft) { _, snapshot in
                if restored, sourceRoom == nil, let data = try? JSONEncoder().encode(snapshot) { savedDraft = data }
            }
            .navigationDestination(isPresented: $showResult) {
                switch Swift.Result(catching: calculate) {
                case let .success(result):
                    List {
                        Section("Расчёт") {
                            LabeledContent("Площадь", value: number(result.estimate.area) + " м²")
                            LabeledContent("С учётом запаса", value: number(result.estimate.requiredLitres, digits: 6) + " л")
                        }
                        purchase("Дешевле", result.estimate.cheapest, result)
                        purchase("Меньше остатка", result.estimate.leastLeftover, result)
                        if let sourceRoom {
                            ProjectResultSaveButton(roomID: sourceRoom.id, kind: .paint) { report(result).data }
                        }
                        Button("Сохранить PDF", systemImage: "square.and.arrow.up") {
                            document = report(result)
                            exporting = true
                        }
                    }
                    .navigationTitle("Сколько купить")
                    .fileExporter(isPresented: $exporting, document: document, contentType: .pdf,
                                  defaultFilename: "RenovateIt-Краска") { outcome in
                        if case .failure = outcome { exportFailed = true }
                        document = nil
                    }
                    .alert("Не удалось сохранить PDF", isPresented: $exportFailed) {
                        Button("OK", role: .cancel) {}
                    }
                case let .failure(error):
                    let reason: String = (error as? PaintError).map {
                        switch $0 {
                        case .invalidInput: return "Проверьте размеры, расход и фасовки. Объёмы банок должны различаться."
                        case .optimizationLimit: return "Слишком много комбинаций. Проверьте площадь и размеры фасовок."
                        }
                    } ?? "Проверьте введённые данные."
                    ContentUnavailableView("Не удалось рассчитать", systemImage: "exclamationmark.triangle",
                                           description: Text(reason))
                }
            }
    }

    private func report(_ result: Result) -> RenovateReport {
        let estimate = result.estimate
        func lines(_ option: PaintPurchase) -> [String] {
            var rows = result.cans.indices.compactMap { i -> String? in
                guard option.counts[i] > 0 else { return nil }
                return number(Decimal(result.cans[i].millilitres) / 1000) + " л × " + String(option.counts[i])
            }
            rows.append("Купить: " + number(option.litres) + " л")
            rows.append("Останется: " + number(option.litres - estimate.requiredLitres) + " л")
            rows.append("Стоимость: " + number(option.cost, digits: 2))
            return rows
        }
        return RenovateReport(title: "Расчёт краски", sections: [
            ("Параметры", (sourceRoom.map { ["Помещение: " + $0.name] }
                ?? ["Комната: " + length + " × " + width + " × " + height + " м",
                    "Площадь проёмов: " + openings + " м²"])
                + ["Слоёв: " + String(coats), "Запас: " + reserve + " %"]),
            ("Итого", ["Площадь: " + number(estimate.area) + " м²",
                       "Нужно с запасом: " + number(estimate.requiredLitres, digits: 6) + " л"]),
            ("Дешевле", lines(estimate.cheapest)),
            ("Меньше остатка", lines(estimate.leastLeftover))
        ])
    }

    private func purchase(_ label: String, _ option: PaintPurchase, _ result: Result) -> some View {
        Section {
            ForEach(result.cans.indices, id: \.self) { i in
                if option.counts[i] > 0 {
                    LabeledContent(number(Decimal(result.cans[i].millilitres) / 1000) + " л",
                                   value: String(option.counts[i]))
                }
            }
            LabeledContent("Купить", value: number(option.litres) + " л")
            LabeledContent("Останется", value: number(option.litres - result.estimate.requiredLitres) + " л")
            LabeledContent("Стоимость", value: number(option.cost, digits: 2))
        } header: { Text(label) }
    }
}
