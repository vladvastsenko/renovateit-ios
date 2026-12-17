import SwiftUI
import Foundation
import RenovateCore

@main
struct RenovateItApp: App {
    var body: some Scene {
        WindowGroup { NavigationStack { PaintView() } }
    }
}

private struct PaintView: View {
    private struct CanDraft: Identifiable {
        let id = UUID()
        var size = ""
        var price = ""
    }
    @Environment(\.locale) private var locale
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
        let area = try PaintEstimator.area(width: decimal(width), length: decimal(length),
                                           height: decimal(height), openings: decimal(openings),
                                           includeCeiling: ceiling)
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
                TextField("Длина, м", text: $length).keyboardType(.decimalPad)
                TextField("Ширина, м", text: $width).keyboardType(.decimalPad)
                TextField("Высота, м", text: $height).keyboardType(.decimalPad)
                TextField("Суммарная площадь проёмов, м²", text: $openings).keyboardType(.decimalPad)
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
            Button("Рассчитать") { showResult = true }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    var body: some View {
        form.navigationTitle("RenovateIt · Краска")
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
                    }.navigationTitle("Сколько купить")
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
