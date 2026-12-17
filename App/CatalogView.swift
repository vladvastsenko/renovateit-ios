import SwiftUI
import Foundation
import RenovateCore
import VisionKit
import AVFoundation

struct CatalogView: View {
    private enum Sheet: Identifiable {
        case editor(CatalogMaterial), scanner, importPage
        var id: String {
            switch self {
            case .editor(let item): return item.id.uuidString
            case .scanner: return "scan"
            case .importPage: return "import"
            }
        }
    }

    var category: MaterialCategory? = nil
    var useMaterial: ((CatalogMaterial) -> Void)? = nil

    @State private var catalog: MaterialCatalog?
    @State private var query = ""
    @State private var sheet: Sheet?
    @State private var toEditAfterDismissal: CatalogMaterial?
    @State private var deleteCandidate: CatalogMaterial?
    @State private var issue: String?
    @State private var showIssue = false

    var body: some View {
        Group {
            if let catalog {
                let rows = catalog.search(query, category: category)
                List {
                    if rows.isEmpty {
                        Text(query.isEmpty ? "Материалов пока нет" : "Ничего не найдено")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(rows) { item in
                        Button {
                            if let useMaterial { useMaterial(item) }
                            else { sheet = .editor(item) }
                        } label: {
                            VStack(alignment: .leading) {
                                Text(item.name).foregroundStyle(.primary)
                                Text(item.category.title + (item.barcode.isEmpty ? "" : " · \(item.barcode)"))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .swipeActions(allowsFullSwipe: false) {
                            Button("Удалить", role: .destructive) { deleteCandidate = item }
                            if useMaterial != nil {
                                Button("Изменить") { sheet = .editor(item) }
                            }
                        }
                    }
                }
                .searchable(text: $query, prompt: "Название или штрихкод")
            } else {
                ContentUnavailableView("Каталог недоступен", systemImage: "externaldrive.badge.exclamationmark",
                                       description: Text("Данные не перезаписывались."))
            }
        }
        .navigationTitle("Мои материалы")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("Добавить вручную", systemImage: "plus") {
                        sheet = .editor(.init(category: category ?? .other))
                    }
                    Button("Импорт из магазина", systemImage: "link") { sheet = .importPage }
                    Button("Штрихкод", systemImage: "barcode.viewfinder") { startScanning() }
                } label: { Label("Действия с материалами", systemImage: "plus.circle") }
                .disabled(catalog == nil)
            }
        }
        .task {
            do {
                let folder = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                         appropriateFor: nil, create: true)
                catalog = try MaterialCatalog(file: folder.appendingPathComponent("RenovateIt/Materials-v1.json"))
            } catch { failure("Не удалось открыть сохранённые материалы.") }
        }
        .sheet(item: $sheet, onDismiss: {
            if let item = toEditAfterDismissal {
                toEditAfterDismissal = nil
                sheet = .editor(item)
            }
        }) { value in
            switch value {
            case .editor(let item):
                MaterialEditor(item: item) { draft in
                    guard var copy = catalog else { throw CatalogError.missingRecord }
                    try copy.save(draft)
                    catalog = copy
                    sheet = nil
                } cancel: { sheet = nil }
            case .scanner:
                NavigationStack {
                    MaterialBarcodeScanner(found: matchingCode, failed: {
                        sheet = nil
                        failure("Не удалось запустить камеру. Код можно ввести вручную.")
                    })
                    .ignoresSafeArea(edges: .bottom)
                    .navigationTitle("Поиск по штрихкоду")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("Закрыть") { sheet = nil } }
                }
            case .importPage:
                MaterialImport(category: category ?? .other) { item in
                    toEditAfterDismissal = item
                    sheet = nil
                } cancel: { sheet = nil }
            }
        }
        .alert("Материалы", isPresented: $showIssue) { Button("OK", role: .cancel) {} }
        message: { Text(issue ?? "") }
        .confirmationDialog("Удалить материал?", isPresented: Binding(
            get: { deleteCandidate != nil },
            set: { if !$0 { deleteCandidate = nil } }
        ), titleVisibility: .visible, presenting: deleteCandidate) { item in
            Button("Удалить", role: .destructive) {
                do {
                    guard var copy = catalog else { return }
                    try copy.remove(id: item.id)
                    catalog = copy
                } catch { failure("Не удалось удалить материал.") }
            }
            Button("Отмена", role: .cancel) {}
        } message: { item in Text(item.name) }
    }

    private func failure(_ text: String) {
        issue = text
        showIssue = true
    }

    private func matchingCode(_ raw: String) {
        guard let catalog, CatalogGTIN.key(raw) != nil else { return }
        if let match = catalog.find(barcode: raw), category == nil || match.category == category {
            if let useMaterial { sheet = nil; useMaterial(match); return }
            toEditAfterDismissal = match
        } else if catalog.find(barcode: raw) != nil {
            sheet = nil
            failure("Этот материал сохранён в другой категории.")
            return
        } else {
            // No network lookup: the barcode is only a local key for later use.
            toEditAfterDismissal = .init(category: category ?? .other, barcode: raw)
        }
        sheet = nil
    }

    private func startScanning() {
        guard Bundle.main.object(forInfoDictionaryKey: "NSCameraUsageDescription") as? String != nil,
              DataScannerViewController.isSupported else {
            failure("Сканер недоступен. Код можно ввести вручную.")
            return
        }
        Task { @MainActor in
            let granted: Bool
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized: granted = true
            case .notDetermined: granted = await AVCaptureDevice.requestAccess(for: .video)
            default: granted = false
            }
            if granted && DataScannerViewController.isAvailable { sheet = .scanner }
            else { failure("Нет доступа к камере. Код можно ввести вручную.") }
        }
    }
}

private extension MaterialCategory {
    var title: String {
        switch self {
        case .tile: "Плитка"
        case .parquet: "Паркет"
        case .laminate: "Ламинат"
        case .vinyl: "Винил"
        case .wallpaper: "Обои"
        case .paint: "Краска"
        case .primer: "Грунтовка"
        case .waterproofing: "Гидроизоляция"
        case .other: "Другое"
        }
    }

    var isBoard: Bool { [.parquet, .laminate, .vinyl].contains(self) }
}

private struct MaterialEditor: View {
    @State private var item: CatalogMaterial
    @State private var length: String
    @State private var width: String
    @State private var perPack: String
    @State private var area: String
    @State private var minimum: String
    @State private var price: String
    @State private var issue: String?
    var save: (CatalogMaterial) throws -> Void
    var cancel: () -> Void

    init(item: CatalogMaterial, save: @escaping (CatalogMaterial) throws -> Void, cancel: @escaping () -> Void) {
        _item = State(initialValue: item)
        let text: (Decimal?) -> String = { $0.map { NSDecimalNumber(decimal: $0).stringValue } ?? "" }
        _length = State(initialValue: text(item.lengthMM)); _width = State(initialValue: text(item.widthMM))
        _perPack = State(initialValue: item.unitsPerPack.map { String($0) } ?? "")
        _area = State(initialValue: text(item.areaPerPack))
        _minimum = State(initialValue: text(item.minimumJointMM)); _price = State(initialValue: text(item.price))
        self.save = save
        self.cancel = cancel
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Материал") {
                    TextField("Название", text: $item.name)
                    Picker("Категория", selection: $item.category) {
                        ForEach(MaterialCategory.allCases) { Text($0.title).tag($0) }
                    }
                    TextField("Штрихкод (EAN / UPC)", text: $item.barcode).keyboardType(.numberPad)
                }
                Section("Характеристики") {
                    TextField("Длина, мм", text: $length).keyboardType(.decimalPad)
                    TextField("Ширина, мм", text: $width).keyboardType(.decimalPad)
                    TextField("Штук в упаковке", text: $perPack).keyboardType(.numberPad)
                    TextField("Площадь упаковки, м²", text: $area).keyboardType(.decimalPad)
                    if item.category.isBoard {
                        TextField("Минимальное смещение стыков, мм", text: $minimum).keyboardType(.decimalPad)
                    }
                    TextField("Цена", text: $price).keyboardType(.decimalPad)
                    TextField("Валюта (например EUR)", text: $item.currency).textInputAutocapitalization(.characters)
                }
                Section("Примечание") {
                    TextField("Примечание", text: $item.notes, axis: .vertical)
                    if let source = item.source { Text(source.absoluteString).font(.caption).textSelection(.enabled) }
                }
                if let issue { Text(issue).foregroundStyle(.red) }
            }
            .navigationTitle("Материал")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена", action: cancel) }
                ToolbarItem(placement: .confirmationAction) { Button("Сохранить", action: commit) }
            }
        }
    }

    private func number(_ input: String) throws -> Decimal? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        if text.isEmpty { return nil }
        guard text.count <= 24, text.range(of: #"^[0-9]+(?:\.[0-9]{1,6})?$"#, options: .regularExpression) != nil,
              let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")) else {
            throw CatalogError.invalidRecord
        }
        return value
    }

    private func commit() {
        do {
            var draft = item
            draft.lengthMM = try number(length); draft.widthMM = try number(width)
            draft.areaPerPack = try number(area); draft.price = try number(price)
            draft.minimumJointMM = item.category.isBoard ? try number(minimum) : nil
            let count = perPack.trimmingCharacters(in: .whitespacesAndNewlines)
            draft.unitsPerPack = Int(count)
            guard count.isEmpty || draft.unitsPerPack != nil else { throw CatalogError.invalidRecord }
            try save(draft)
        } catch CatalogError.duplicateCode { issue = "Этот штрихкод уже есть в каталоге." }
        catch CatalogError.invalidRecord { issue = "Проверьте название, штрихкод и размеры." }
        catch { issue = "Не удалось сохранить материал." }
    }
}

private struct MaterialBarcodeScanner: UIViewControllerRepresentable {
    let found: (String) -> Void
    let failed: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(found: found) }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let controller = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.ean8, .ean13, .itf14])],
            qualityLevel: .balanced, recognizesMultipleItems: false, isHighFrameRateTrackingEnabled: false,
            isPinchToZoomEnabled: true, isGuidanceEnabled: true, isHighlightingEnabled: true
        )
        controller.delegate = context.coordinator
        Task { @MainActor [weak controller] in
            guard let controller, controller.viewIfLoaded?.window != nil || !controller.isBeingDismissed else { return }
            do { try controller.startScanning() }
            catch { failed() }
        }
        return controller
    }

    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {}
    static func dismantleUIViewController(_ controller: DataScannerViewController, coordinator: Coordinator) {
        controller.stopScanning()
    }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var once = false
        let found: (String) -> Void
        init(found: @escaping (String) -> Void) { self.found = found }
        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            for item in addedItems {
                if !once, case .barcode(let code) = item, let payload = code.payloadStringValue, CatalogGTIN.key(payload) != nil {
                    once = true
                    dataScanner.stopScanning()
                    found(payload)
                    return
                }
            }
        }
    }
}

private enum MaterialPageLoader {
    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    static func read(_ raw: String, category: MaterialCategory) async throws -> CatalogMaterial {
        let url = try PublicCatalogPage.allowedURL(raw)
        let settings = URLSessionConfiguration.ephemeral
        settings.httpShouldSetCookies = false
        settings.httpCookieStorage = nil
        settings.urlCredentialStorage = nil
        settings.urlCache = nil
        settings.timeoutIntervalForRequest = 15
        settings.timeoutIntervalForResource = 20
        let session = URLSession(configuration: settings, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.setValue("text/html, application/xhtml+xml", forHTTPHeaderField: "Accept")
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let final = http.url, PublicCatalogPage.isSamePage(url, final),
              ["text/html", "application/xhtml+xml"].contains(http.mimeType ?? ""),
              http.expectedContentLength <= 2_000_000 else { throw CatalogError.missingProduct }
        var html = Data()
        for try await byte in bytes {
            guard html.count < 2_000_000 else { throw CatalogError.missingProduct }
            html.append(byte)
        }
        guard let page = String(data: html, encoding: .utf8) else { throw CatalogError.missingProduct }
        return try PublicCatalogPage.material(html: page, source: final, category: category)
    }
}

private struct MaterialImport: View {
    let category: MaterialCategory
    let loaded: (CatalogMaterial) -> Void
    let cancel: () -> Void
    @State private var input = ""
    @State private var busy = false
    @State private var issue: String?
    @State private var running: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            Form {
                Text("Вставьте ссылку на товар поддерживаемого магазина. Приложение прочитает только открытые данные. Проверьте и дополните карточку перед сохранением.")
                TextField("Ссылка HTTPS", text: $input).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                if busy { ProgressView() }
                if let issue { Text(issue).foregroundStyle(.red) }
                Button("Проверить страницу", action: importPage).disabled(busy || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .navigationTitle("Импорт материала")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Отмена", action: cancel) }
            .onDisappear { running?.cancel() }
        }
    }

    private func importPage() {
        busy = true
        issue = nil
        let raw = input
        running = Task { @MainActor in
            defer { busy = false }
            do {
                let item = try await MaterialPageLoader.read(raw, category: category)
                if !Task.isCancelled { loaded(item) }
            } catch CatalogError.invalidURL {
                issue = "Нужна прямая ссылка HTTPS на товар поддерживаемого магазина."
            } catch {
                if !Task.isCancelled { issue = "На странице не удалось прочитать данные одного товара. Добавьте материал вручную." }
            }
        }
    }
}
