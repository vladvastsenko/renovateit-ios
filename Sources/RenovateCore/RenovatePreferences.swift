import Foundation

/// These are presentation preferences. Calculation engines retain their canonical units.
public enum RenovateMeasureSystem: String, CaseIterable, Sendable {
    case metric, imperial
}

public struct RenovateLanguage: Equatable, Sendable, Identifiable {
    public let tag: String
    public let name: String
    public var id: String { tag }
}

public struct RenovatePreferences: Equatable, Sendable {
    public enum Key {
        public static let language = "renovate.settings.language"
        public static let units = "renovate.settings.units"
        public static let currency = "renovate.settings.default-currency"
        public static let storeCountry = "renovate.settings.store-country"
        public static let preferredName = "renovate.settings.preferred-name"
    }

    public static let languages: [RenovateLanguage] = [
        .init(tag: "en", name: "English"),
        .init(tag: "fi", name: "Suomi"),
        .init(tag: "ru", name: "Русский"),
        .init(tag: "et", name: "Eesti"),
        .init(tag: "sv", name: "Svenska"),
        .init(tag: "nb", name: "Norsk"),
        .init(tag: "da", name: "Dansk"),
        .init(tag: "de", name: "Deutsch"),
        .init(tag: "fr", name: "Français"),
        .init(tag: "es", name: "Español"),
        .init(tag: "it", name: "Italiano"),
        .init(tag: "pl", name: "Polski"),
        .init(tag: "lt", name: "Lietuvių"),
        .init(tag: "lv", name: "Latviešu"),
        .init(tag: "nl", name: "Nederlands"),
        .init(tag: "pt", name: "Português"),
        .init(tag: "cs", name: "Čeština"),
        .init(tag: "sk", name: "Slovenčina"),
        .init(tag: "hu", name: "Magyar"),
        .init(tag: "ro", name: "Română"),
        .init(tag: "bg", name: "Български"),
        .init(tag: "hr", name: "Hrvatski"),
        .init(tag: "sl", name: "Slovenščina"),
        .init(tag: "el", name: "Ελληνικά"),
        .init(tag: "uk", name: "Українська")
    ]
    public static let currencies = ["EUR", "GBP", "SEK", "NOK", "DKK", "PLN", "CZK", "CHF", "HUF",
        "RON", "BGN", "ISK", "RSD", "ALL", "BAM", "MKD", "MDL", "UAH", "TRY", "GEL", "RUB", "BYN", "USD"]
    public static let storeCountries = [
        "AL", "AT", "AU", "BA", "BE", "BG", "CA", "CH", "CL", "CY", "CZ", "DE", "DK", "EE", "ES", "FI", "FR", "GB", "GR", "HR", "HU", "IE", "IS",
        "IT", "LT", "LU", "LV", "MD", "ME", "MK", "MT", "MX", "NL", "NO", "NZ", "PL", "PT", "RO", "RS", "SE", "SI", "SK", "TR", "UA", "US", "XK"
    ]
    public static let maxNameLength = 40

    public let language: String
    public let units: RenovateMeasureSystem
    /// Default for new work. Changing it neither converts prices nor rewrites saved projects.
    public let currency: String
    /// A manually selected retailer region, independent of language and currency.
    public let storeCountry: String
    public let preferredName: String
    public var locale: Locale { Locale(identifier: language) }

    public init(language: String = "en", units: String = RenovateMeasureSystem.metric.rawValue,
                currency: String = "EUR", storeCountry: String = "", preferredName: String = "") {
        self.language = Self.languages.contains { $0.tag == language } ? language : "en"
        self.units = RenovateMeasureSystem(rawValue: units) ?? .metric
        self.currency = Self.currencies.contains(currency) ? currency : "EUR"
        self.storeCountry = Self.storeCountries.contains(storeCountry) ? storeCountry : ""
        self.preferredName = Self.cleanName(preferredName) ?? ""
    }

    /// Allow scripts and diacritics without accepting control characters or multiline text.
    public static func cleanName(_ raw: String) -> String? {
        guard !raw.unicodeScalars.contains(where: {
            (0...31).contains($0.value) || (127...159).contains($0.value) ||
                $0.value == 0x2028 || $0.value == 0x2029
        }) else { return nil }
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.utf16.count <= maxNameLength ? name : nil
    }

    public static func defaultStoreCountry(locale: Locale = .current) -> String {
        guard let local = locale.region?.identifier, storeCountries.contains(local) else { return "" }
        return local
    }

    public static func load(from defaults: UserDefaults, systemLocale: Locale = .current) -> Self {
        Self(language: defaults.string(forKey: Key.language) ?? "en",
             units: defaults.string(forKey: Key.units) ?? RenovateMeasureSystem.metric.rawValue,
             currency: defaults.string(forKey: Key.currency) ?? "EUR",
             storeCountry: defaults.string(forKey: Key.storeCountry) ?? defaultStoreCountry(locale: systemLocale),
             preferredName: defaults.string(forKey: Key.preferredName) ?? "")
    }

    public func save(to defaults: UserDefaults) {
        defaults.set(language, forKey: Key.language)
        defaults.set(units.rawValue, forKey: Key.units)
        defaults.set(currency, forKey: Key.currency)
        defaults.set(storeCountry, forKey: Key.storeCountry)
        defaults.set(preferredName, forKey: Key.preferredName)
    }
}
