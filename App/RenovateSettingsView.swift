import Foundation
import SwiftUI
import RenovateCore

private struct RenovatePreferencesEnvironmentKey: EnvironmentKey {
    static let defaultValue = RenovatePreferences()
}

extension EnvironmentValues {
    var renovateSettings: RenovatePreferences {
        get { self[RenovatePreferencesEnvironmentKey.self] }
        set { self[RenovatePreferencesEnvironmentKey.self] = newValue }
    }
}

private struct StoredRenovatePreferences: DynamicProperty {
    @AppStorage(RenovatePreferences.Key.language) var language = "en"
    @AppStorage(RenovatePreferences.Key.units) var units = RenovateMeasureSystem.metric.rawValue
    @AppStorage(RenovatePreferences.Key.currency) var currency = "EUR"
    @AppStorage(RenovatePreferences.Key.storeCountry) var storeCountry = RenovatePreferences.defaultStoreCountry()
    @AppStorage(RenovatePreferences.Key.preferredName) var preferredName = ""

    var value: RenovatePreferences {
        .init(language: language, units: units, currency: currency,
              storeCountry: storeCountry, preferredName: preferredName)
    }
}

private struct RenovatePreferencesScope: ViewModifier {
    private var stored = StoredRenovatePreferences()
    func body(content: Content) -> some View {
        let settings = stored.value
        content
            .environment(\.renovateSettings, settings)
            .environment(\.locale, settings.locale)
    }
}

extension View {
    /// Apply to the root view. Existing calculators opt in to units and currency separately.
    func renovateSettingsEnvironment() -> some View { modifier(RenovatePreferencesScope()) }
}

struct RenovateSettingsView: View {
    private var stored = StoredRenovatePreferences()
    @State private var draftName = ""
    @FocusState private var nameFocused: Bool

    private enum Label: Int {
        case title, language, units, metric, imperial, save, currency, country, noCountry, name, invalidName

        func text(_ language: String) -> String {
            (Self.translations[language] ?? Self.translations["en"]!)[rawValue]
        }

        private static let translations: [String: [String]] = [
            "en": ["Settings", "Choose language", "Units", "Metric", "Imperial", "Save", "Default currency", "Country for store search", "Not selected", "Preferred name", "Enter up to 40 characters without line breaks."],
            "fi": ["Asetukset", "Valitse kieli", "Mittayksiköt", "Metrinen", "Brittiläinen", "Tallenna", "Oletusvaluutta", "Maa kauppahakua varten", "Ei valittu", "Kutsumanimi", "Kirjoita enintään 40 merkkiä ilman rivinvaihtoja."],
            "ru": ["Настройки", "Выберите язык", "Единицы измерения", "Метрические", "Имперские", "Сохранить", "Валюта по умолчанию", "Страна для поиска магазинов", "Не выбрана", "Имя для приветствия", "Введите не более 40 символов без переносов строк."],
            "et": ["Seaded", "Vali keel", "Mõõtühikud", "Meetermõõdustik", "Inglise mõõdustik", "Salvesta", "Vaikevaluuta", "Riik poodide otsinguks", "Valimata", "Kutsumisnimi", "Sisesta kuni 40 märki ilma reavahetusteta."],
            "sv": ["Inställningar", "Välj språk", "Måttenheter", "Metriska", "Brittiska", "Spara", "Standardvaluta", "Land för butikssökning", "Inte valt", "Tilltalsnamn", "Ange högst 40 tecken utan radbrytningar."],
            "nb": ["Innstillinger", "Velg språk", "Måleenheter", "Metrisk", "Britisk", "Lagre", "Standardvaluta", "Land for butikksøk", "Ikke valgt", "Foretrukket navn", "Skriv inn opptil 40 tegn uten linjeskift."],
            "da": ["Indstillinger", "Vælg sprog", "Måleenheder", "Metrisk", "Britisk", "Gem", "Standardvaluta", "Land til butikssøgning", "Ikke valgt", "Foretrukket navn", "Indtast højst 40 tegn uden linjeskift."],
            "de": ["Einstellungen", "Sprache wählen", "Maßeinheiten", "Metrisch", "Imperial", "Speichern", "Standardwährung", "Land für die Händlersuche", "Nicht ausgewählt", "Bevorzugter Name", "Gib bis zu 40 Zeichen ohne Zeilenumbrüche ein."],
            "fr": ["Paramètres", "Choisir la langue", "Unités", "Métrique", "Impérial", "Enregistrer", "Devise par défaut", "Pays pour la recherche de magasins", "Non sélectionné", "Prénom d’usage", "Saisissez au plus 40 caractères sans saut de ligne."],
            "es": ["Ajustes", "Elegir idioma", "Unidades", "Métrico", "Imperial", "Guardar", "Moneda predeterminada", "País para buscar tiendas", "Sin seleccionar", "Nombre preferido", "Introduce hasta 40 caracteres sin saltos de línea."],
            "it": ["Impostazioni", "Scegli lingua", "Unità di misura", "Metrico", "Imperiale", "Salva", "Valuta predefinita", "Paese per la ricerca dei negozi", "Non selezionato", "Nome preferito", "Inserisci fino a 40 caratteri senza andare a capo."],
            "pl": ["Ustawienia", "Wybierz język", "Jednostki", "Metryczne", "Imperialne", "Zapisz", "Domyślna waluta", "Kraj wyszukiwania sklepów", "Nie wybrano", "Preferowane imię", "Wpisz maksymalnie 40 znaków bez podziału wierszy."],
            "lt": ["Nustatymai", "Pasirinkite kalbą", "Matavimo vienetai", "Metriniai", "Imperiniai", "Išsaugoti", "Numatytoji valiuta", "Parduotuvių paieškos šalis", "Nepasirinkta", "Pageidaujamas vardas", "Įveskite iki 40 simbolių be eilučių lūžių."],
            "lv": ["Iestatījumi", "Izvēlieties valodu", "Mērvienības", "Metriskās", "Imperiālās", "Saglabāt", "Noklusējuma valūta", "Valsts veikalu meklēšanai", "Nav atlasīta", "Vēlamais vārds", "Ievadiet ne vairāk kā 40 rakstzīmes bez rindu pārtraukumiem."],
            "nl": ["Instellingen", "Taal kiezen", "Maateenheden", "Metrisch", "Imperiaal", "Opslaan", "Standaardvaluta", "Land voor het zoeken naar winkels", "Niet geselecteerd", "Voorkeursnaam", "Voer maximaal 40 tekens zonder regeleinden in."],
            "pt": ["Definições", "Escolher idioma", "Unidades", "Métricas", "Imperiais", "Guardar", "Moeda predefinida", "País para pesquisar lojas", "Não selecionado", "Nome preferido", "Introduza até 40 caracteres sem quebras de linha."],
            "cs": ["Nastavení", "Vyberte jazyk", "Jednotky", "Metrické", "Imperiální", "Uložit", "Výchozí měna", "Země pro hledání obchodů", "Nevybráno", "Preferované jméno", "Zadejte nejvýše 40 znaků bez zalomení řádku."],
            "sk": ["Nastavenia", "Vyberte jazyk", "Jednotky", "Metrické", "Imperiálne", "Uložiť", "Predvolená mena", "Krajina na vyhľadávanie obchodov", "Nevybrané", "Preferované meno", "Zadajte najviac 40 znakov bez zalomenia riadkov."],
            "hu": ["Beállítások", "Nyelv kiválasztása", "Mértékegységek", "Metrikus", "Angolszász", "Mentés", "Alapértelmezett pénznem", "Ország az üzletek kereséséhez", "Nincs kiválasztva", "Megszólítás", "Legfeljebb 40 karaktert írjon be sortörés nélkül."],
            "ro": ["Setări", "Alegeți limba", "Unități", "Metrice", "Imperiale", "Salvați", "Monedă implicită", "Țară pentru căutarea magazinelor", "Neselectată", "Nume preferat", "Introduceți cel mult 40 de caractere, fără rânduri noi."],
            "bg": ["Настройки", "Избор на език", "Мерни единици", "Метрични", "Имперски", "Запазване", "Валута по подразбиране", "Държава за търсене на магазини", "Не е избрана", "Предпочитано име", "Въведете до 40 знака без нови редове."],
            "hr": ["Postavke", "Odaberite jezik", "Mjerne jedinice", "Metričke", "Imperijalne", "Spremi", "Zadana valuta", "Država za pretraživanje trgovina", "Nije odabrano", "Željeno ime", "Unesite do 40 znakova bez prijeloma retka."],
            "sl": ["Nastavitve", "Izberite jezik", "Merske enote", "Metrične", "Imperialne", "Shrani", "Privzeta valuta", "Država za iskanje trgovin", "Ni izbrana", "Želeno ime", "Vnesite največ 40 znakov brez prelomov vrstic."],
            "el": ["Ρυθμίσεις", "Επιλογή γλώσσας", "Μονάδες", "Μετρικές", "Αγγλοσαξονικές", "Αποθήκευση", "Προεπιλεγμένο νόμισμα", "Χώρα αναζήτησης καταστημάτων", "Δεν έχει επιλεγεί", "Προτιμώμενο όνομα", "Πληκτρολογήστε έως 40 χαρακτήρες χωρίς αλλαγές γραμμής."],
            "uk": ["Налаштування", "Виберіть мову", "Одиниці вимірювання", "Метричні", "Імперські", "Зберегти", "Валюта за замовчуванням", "Країна для пошуку магазинів", "Не вибрано", "Ім’я для привітання", "Введіть до 40 символів без перенесень рядків."]
        ]
    }

    private func selection(get: @escaping () -> String, set: @escaping (String) -> Void) -> Binding<String> {
        Binding(get: get, set: set)
    }

    var body: some View {
        let value = stored.value
        let locale = value.locale
        let cleanName = RenovatePreferences.cleanName(draftName)
        let countryCodes = RenovatePreferences.storeCountries.sorted {
            let left = locale.localizedString(forRegionCode: $0) ?? $0
            let right = locale.localizedString(forRegionCode: $1) ?? $1
            return left.compare(right, options: [.caseInsensitive], locale: locale) == .orderedAscending
        }

        Form {
            Picker(Label.language.text(value.language), selection: selection(get: { stored.value.language }, set: { stored.language = $0 })) {
                ForEach(RenovatePreferences.languages) { language in
                    Text(verbatim: language.name).tag(language.tag)
                }
            }
            .accessibilityIdentifier("renovate.settings.language")

            Picker(Label.units.text(value.language), selection: selection(get: { stored.value.units.rawValue }, set: { stored.units = $0 })) {
                Text(verbatim: Label.metric.text(value.language)).tag(RenovateMeasureSystem.metric.rawValue)
                Text(verbatim: Label.imperial.text(value.language)).tag(RenovateMeasureSystem.imperial.rawValue)
            }
            .accessibilityIdentifier("renovate.settings.units")

            Picker(Label.currency.text(value.language), selection: selection(get: { stored.value.currency }, set: { stored.currency = $0 })) {
                ForEach(RenovatePreferences.currencies, id: \.self) { currency in
                    Text(verbatim: locale.localizedString(forCurrencyCode: currency).map { currency + " · " + $0 } ?? currency)
                        .tag(currency)
                }
            }
            .accessibilityIdentifier("renovate.settings.currency")

            Picker(Label.country.text(value.language), selection: selection(get: { stored.value.storeCountry }, set: { stored.storeCountry = $0 })) {
                Text(verbatim: Label.noCountry.text(value.language)).tag("")
                ForEach(countryCodes, id: \.self) { code in
                    Text(verbatim: locale.localizedString(forRegionCode: code) ?? code).tag(code)
                }
            }
            .accessibilityIdentifier("renovate.settings.store-country")

            Section {
                TextField(Label.name.text(value.language), text: $draftName)
                    .textContentType(.givenName)
                    .focused($nameFocused)
                    .accessibilityIdentifier("renovate.settings.preferred-name")
                Button {
                    if let cleanName {
                        stored.preferredName = cleanName
                        draftName = cleanName
                        nameFocused = false
                    }
                } label: {
                    Text(verbatim: Label.save.text(value.language))
                }
                .disabled(cleanName == nil || cleanName == value.preferredName)
                if cleanName == nil {
                    Text(verbatim: Label.invalidName.text(value.language))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text(verbatim: Label.name.text(value.language))
            }

            Section {
                if let website = URL(string: "https://vladi.fi/") {
                    Link(destination: website) {
                        Text(verbatim: "VLADI Mobile Tools & Vision · vladi.fi")
                            .font(.footnote)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityIdentifier("renovate.settings.brand-website")
                }
            }
        }
        .navigationTitle(Label.title.text(value.language))
        .onAppear { draftName = stored.value.preferredName }
    }
}
