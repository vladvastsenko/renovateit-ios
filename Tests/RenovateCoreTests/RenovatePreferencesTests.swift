import Foundation
import XCTest
@testable import RenovateCore

final class RenovatePreferencesTests: XCTestCase {
    func testSupportedLanguagesAndMarketsMatchAndroid() {
        XCTAssertEqual(RenovatePreferences.languages.map(\.tag), [
            "en", "fi", "ru", "et", "sv", "nb", "da", "de", "fr", "es", "it", "pl", "lt",
            "lv", "nl", "pt", "cs", "sk", "hu", "ro", "bg", "hr", "sl", "el", "uk"
        ])
        XCTAssertEqual(RenovatePreferences.currencies.count, 23)
        XCTAssertTrue(RenovatePreferences.storeCountries.contains("EE"))
        XCTAssertEqual(Set(RenovatePreferences.storeCountries).count, RenovatePreferences.storeCountries.count)
    }

    func testUnsupportedStoredValuesRecoverSafely() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("XX", forKey: RenovatePreferences.Key.language)
        defaults.set("NaN", forKey: RenovatePreferences.Key.units)
        defaults.set("INVALID", forKey: RenovatePreferences.Key.currency)
        defaults.set("ZZ", forKey: RenovatePreferences.Key.storeCountry)
        defaults.set("bad\nname", forKey: RenovatePreferences.Key.preferredName)
        XCTAssertEqual(RenovatePreferences.load(from: defaults), RenovatePreferences())
    }

    func testPreferencesPersistWithoutInferringCurrencyFromLanguageOrRegion() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertEqual(RenovatePreferences.load(from: defaults, systemLocale: Locale(identifier: "ru_EE")).storeCountry, "EE")
        let chosen = RenovatePreferences(language: "fi", units: "imperial", currency: "GBP",
                                         storeCountry: "", preferredName: "  Жан  ")
        chosen.save(to: defaults)
        let reopened = try XCTUnwrap(UserDefaults(suiteName: suite))
        XCTAssertEqual(RenovatePreferences.load(from: reopened, systemLocale: Locale(identifier: "fi_FI")), chosen)
        XCTAssertEqual(chosen.preferredName, "Жан")
        XCTAssertEqual(chosen.locale.identifier, "fi")
    }

    func testNameRejectsLineSeparatorsAndKeepsAccents() {
        XCTAssertNil(RenovatePreferences.cleanName("a\u{2028}b"))
        XCTAssertNil(RenovatePreferences.cleanName("a\u{0085}b"))
        XCTAssertNil(RenovatePreferences.cleanName(String(repeating: "a", count: 41)))
        XCTAssertEqual(RenovatePreferences.cleanName(" Maël "), "Maël")
        XCTAssertEqual(RenovatePreferences.cleanName("  "), "")
    }
}
