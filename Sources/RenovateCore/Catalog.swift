import Foundation
import CoreFoundation

public enum CatalogError: Error, Equatable {
    case invalidRecord, duplicateCode, missingRecord, invalidURL, missingProduct, ambiguousProduct
}

public enum MaterialCategory: String, Codable, CaseIterable, Identifiable {
    case tile, parquet, laminate, vinyl, wallpaper, paint, primer, waterproofing, other
    public var id: String { rawValue }
}

public struct CatalogMaterial: Codable, Identifiable, Equatable {
    public var id: UUID
    public var name: String
    public var category: MaterialCategory
    public var barcode: String
    public var lengthMM: Decimal?
    public var widthMM: Decimal?
    public var unitsPerPack: Int?
    public var areaPerPack: Decimal?
    public var minimumJointMM: Decimal?
    public var price: Decimal?
    public var currency: String
    public var source: URL?
    public var notes: String

    public init(id: UUID = UUID(), name: String = "", category: MaterialCategory = .other,
                barcode: String = "", lengthMM: Decimal? = nil, widthMM: Decimal? = nil,
                unitsPerPack: Int? = nil, areaPerPack: Decimal? = nil, minimumJointMM: Decimal? = nil,
                price: Decimal? = nil, currency: String = "", source: URL? = nil, notes: String = "") {
        self.id = id
        self.name = name
        self.category = category
        self.barcode = barcode
        self.lengthMM = lengthMM
        self.widthMM = widthMM
        self.unitsPerPack = unitsPerPack
        self.areaPerPack = areaPerPack
        self.minimumJointMM = minimumJointMM
        self.price = price
        self.currency = currency
        self.source = source
        self.notes = notes
    }
}

public enum CatalogGTIN {
    /// Returns GTIN-14 for matching UPC-A/EAN-13 representations of the same barcode.
    public static func key(_ raw: String) -> String? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = Array(s.utf8)
        guard [8, 12, 13, 14].contains(digits.count),
              digits.allSatisfy({ (48...57).contains($0) }),
              digits.contains(where: { $0 != 48 }) else { return nil }
        let sum = digits.dropLast().reversed().enumerated().reduce(0) { total, pair in
            total + Int(pair.element - 48) * (pair.offset.isMultiple(of: 2) ? 3 : 1)
        }
        guard Int(digits.last! - 48) == (10 - sum % 10) % 10 else { return nil }
        return String(repeating: "0", count: 14 - s.count) + s
    }
}

public struct MaterialCatalog {
    private struct Envelope: Codable {
        let version: Int
        let materials: [CatalogMaterial]
    }
    public private(set) var materials: [CatalogMaterial]
    private let file: URL

    public init(file: URL) throws {
        self.file = file
        do {
            let data = try Data(contentsOf: file)
            let saved = try JSONDecoder().decode(Envelope.self, from: data)
            guard saved.version == 1, saved.materials.count <= 5_000,
                  Set(saved.materials.map(\.id)).count == saved.materials.count else { throw CatalogError.invalidRecord }
            materials = saved.materials
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            materials = []
        }
    }

    public func find(barcode: String) -> CatalogMaterial? {
        guard let key = CatalogGTIN.key(barcode) else { return nil }
        return materials.first { CatalogGTIN.key($0.barcode) == key }
    }

    public func search(_ input: String, category: MaterialCategory? = nil) -> [CatalogMaterial] {
        let query = input.trimmingCharacters(in: .whitespacesAndNewlines)
        return materials.filter {
            (category == nil || $0.category == category) &&
            (query.isEmpty || $0.name.localizedStandardContains(query) ||
             $0.barcode.contains(query) || $0.notes.localizedStandardContains(query))
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public mutating func save(_ original: CatalogMaterial) throws {
        var item = original
        item.name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
        item.barcode = item.barcode.trimmingCharacters(in: .whitespacesAndNewlines)
        item.currency = item.currency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let positive = [item.lengthMM, item.widthMM, item.areaPerPack].compactMap { $0 }
        let nonnegative = [item.price, item.minimumJointMM].compactMap { $0 }
        guard !item.name.isEmpty, item.name.count <= 200, item.notes.count <= 4_000,
              item.barcode.isEmpty || CatalogGTIN.key(item.barcode) != nil,
              item.currency.isEmpty || (item.currency.utf8.count == 3 && item.currency.utf8.allSatisfy({ (65...90).contains($0) })),
              positive.allSatisfy({ !$0.isNaN && $0 > 0 && $0 <= 1_000_000 }),
              nonnegative.allSatisfy({ !$0.isNaN && $0 >= 0 && $0 <= 1_000_000 }),
              item.unitsPerPack.map({ (1...100_000).contains($0) }) ?? true,
              !(item.minimumJointMM.flatMap { m in item.lengthMM.map { m > $0 } } ?? false) else {
            throw CatalogError.invalidRecord
        }
        if let source = item.source { _ = try PublicCatalogPage.allowedURL(source.absoluteString) }
        if let same = find(barcode: item.barcode), same.id != item.id { throw CatalogError.duplicateCode }
        var copy = materials
        if let index = copy.firstIndex(where: { $0.id == item.id }) { copy[index] = item }
        else { copy.append(item) }
        guard copy.count <= 5_000 else { throw CatalogError.invalidRecord }
        try persist(copy)
    }

    public mutating func remove(id: UUID) throws {
        guard materials.contains(where: { $0.id == id }) else { throw CatalogError.missingRecord }
        try persist(materials.filter { $0.id != id })
    }

    private mutating func persist(_ copy: [CatalogMaterial]) throws {
        let output = try JSONEncoder().encode(Envelope(version: 1, materials: copy))
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(iOS)
        try output.write(to: file, options: [.atomic, .completeFileProtectionUnlessOpen])
        #else
        try output.write(to: file, options: [.atomic])
        #endif
        materials = copy
    }
}

public enum PublicCatalogPage {
    private static let routes = [
        "k-rauta.fi": "/tuote/[A-Za-z0-9_/-]+",
        "stark-suomi.fi": "/tuote/[A-Za-z0-9_/-]+",
        "bauhaus.fi": "/[A-Za-z0-9]+(?:-[A-Za-z0-9]+){2,}/?",
        "bauhof.ee": "/et/p/[0-9]{5,12}/[A-Za-z0-9-]+/?",
        "espak.ee": "/epood/toode/[A-Za-z0-9-]+/?",
        "hornbach.de": "/p/[A-Za-z0-9-]+/[0-9]+/?",
        "obi.de": "/p/[0-9]{5,12}/[A-Za-z0-9-]+/?",
        "leroymerlin.fr": #"/produits/[A-Za-z0-9-]+-[0-9]{6,12}\.html"#,
        "leroymerlin.es": #"/productos/[A-Za-z0-9-]+-[0-9]{6,12}\.html"#,
        "leroymerlin.pl": #"/produkty/[A-Za-z0-9-]+-[0-9]{6,12}\.html"#
    ]

    public static func allowedURL(_ raw: String) throws -> URL {
        let input = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard input.utf8.count <= 2_048, var value = URLComponents(string: input),
              value.scheme?.lowercased() == "https", value.user == nil, value.password == nil, value.port == nil,
              let host = value.host?.lowercased(), let pattern = routes[canonicalHost(host)],
              !value.percentEncodedPath.contains("%"), !value.path.contains("//"),
              value.path.range(of: "^" + pattern + "$", options: .regularExpression) == value.path.startIndex..<value.path.endIndex
        else { throw CatalogError.invalidURL }
        value.query = nil
        value.fragment = nil
        guard let url = value.url else { throw CatalogError.invalidURL }
        return url
    }

    public static func isSamePage(_ first: URL, _ second: URL) -> Bool {
        guard let a = try? allowedURL(first.absoluteString), let b = try? allowedURL(second.absoluteString),
              let ah = a.host?.lowercased(), let bh = b.host?.lowercased() else { return false }
        return canonicalHost(ah) == canonicalHost(bh) && a.path == b.path
    }

    private static func canonicalHost(_ host: String) -> String {
        host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    public static func material(html: String, source: URL, category: MaterialCategory) throws -> CatalogMaterial {
        let url = try allowedURL(source.absoluteString)
        guard html.utf8.count <= 2_000_000 else { throw CatalogError.missingProduct }
        let expression = try NSRegularExpression(
            pattern: #"<script\b[^>]*\btype\s*=\s*['"]application/ld\+json['"][^>]*>([\s\S]*?)</script\s*>"#,
            options: .caseInsensitive
        )
        var products: [[String: Any]] = []
        func visit(_ data: Any) {
            if let nodes = data as? [Any] { nodes.forEach(visit); return }
            guard let node = data as? [String: Any] else { return }
            let types = node["@type"] as? [String] ?? [node["@type"] as? String ?? ""]
            if types.contains(where: { $0 == "Product" || $0 == "https://schema.org/Product" }) { products.append(node) }
            if let graph = node["@graph"] { visit(graph) }
        }
        for match in expression.matches(in: html, range: NSRange(html.startIndex..., in: html)).prefix(30) {
            guard let range = Range(match.range(at: 1), in: html),
                  let data = String(html[range]).data(using: .utf8),
                  let body = try? JSONSerialization.jsonObject(with: data) else { continue }
            visit(body)
        }
        guard let node = products.first else { throw CatalogError.missingProduct }
        guard products.count == 1 else { throw CatalogError.ambiguousProduct }
        guard let name = string(node["name"]), !name.isEmpty else { throw CatalogError.missingProduct }
        let codes = ["gtin", "gtin8", "gtin12", "gtin13", "gtin14"].compactMap { string(node[$0]) }
            .compactMap { value in CatalogGTIN.key(value).map { (value, $0) } }
        let barcode = Set(codes.map { $0.1 }).count == 1 ? codes.first?.0 ?? "" : ""

        let offers = node["offers"] as? [String: Any] ?? (node["offers"] as? [[String: Any]]).flatMap { $0.count == 1 ? $0.first : nil }
        let currency = string(offers?["priceCurrency"])?.uppercased() ?? ""
        let validCurrency = currency.utf8.count == 3 && currency.utf8.allSatisfy { (65...90).contains($0) }
        let price = decimal(offers?["price"]).flatMap { (0...1_000_000).contains($0) && validCurrency ? $0 : nil }
        let length = dimension(node["depth"])
        let width = dimension(node["width"])
        return CatalogMaterial(name: String(name.prefix(200)), category: category, barcode: barcode,
                               lengthMM: length, widthMM: width, price: price,
                               currency: price == nil ? "" : currency, source: url)
    }

    private static func string(_ value: Any?) -> String? {
        if let s = value as? String { return s.trimmingCharacters(in: .whitespacesAndNewlines) }
        // Booleans can bridge as numbers when the source is JSON. They are never product data.
        if let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() { return n.stringValue }
        return nil
    }

    private static func decimal(_ value: Any?) -> Decimal? {
        guard let s = string(value), s.utf8.count <= 24,
              s.range(of: #"^[0-9]+(?:\.[0-9]{1,6})?$"#, options: .regularExpression) != nil else { return nil }
        return Decimal(string: s, locale: Locale(identifier: "en_US_POSIX"))
    }

    private static func dimension(_ value: Any?) -> Decimal? {
        guard let field = value as? [String: Any], let scalar = decimal(field["value"]),
              let unit = field["unitCode"] as? String else { return nil }
        let factors: [String: Decimal] = ["MMT": 1, "CMT": 10, "MTR": 1000, "INH": Decimal(string: "25.4")!]
        guard let factor = factors[unit.uppercased()], scalar > 0, scalar * factor <= 1_000_000 else { return nil }
        return scalar * factor
    }
}
