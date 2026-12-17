import SwiftUI
import RenovateCore

struct RenovateHome: View {
    @AppStorage("renovate.welcome.seen.v1") private var welcomed = false
    @AppStorage(RenovatePreferences.Key.language) private var language = "en"

    var body: some View {
        NavigationStack {
            if welcomed {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        NavigationLink { PaintView() } label: {
                            module("Краска", subtitle: "Расход, запас и фасовки", icon: "paintbrush.pointed")
                        }.accessibilityIdentifier("home.paint")
                        NavigationLink { RoomsView() } label: {
                            module("Проекты", subtitle: "Помещения, проёмы и планы", icon: "square.dashed")
                        }.accessibilityIdentifier("home.rooms")
                        NavigationLink { FlooringView() } label: {
                            module("Напольные покрытия", subtitle: "Паркет, ламинат и винил", icon: "rectangle.split.3x1")
                        }.accessibilityIdentifier("home.floor")
                        NavigationLink { TilesView() } label: {
                            module("Плитка", subtitle: "Раскладка и ведомость раскроя", icon: "square.grid.3x3")
                        }.accessibilityIdentifier("home.tiles")
                        NavigationLink { WallpaperView() } label: {
                            module("Обои", subtitle: "Рулоны, остатки и раппорт", icon: "rectangle.portrait")
                        }.accessibilityIdentifier("home.wallpaper")
                        NavigationLink { CatalogView() } label: {
                            module("Мои материалы", subtitle: "Свой каталог и штрихкоды", icon: "barcode")
                        }.accessibilityIdentifier("home.catalog")
                        NavigationLink { RenovateSettingsView() } label: {
                            module("Настройки", subtitle: "Язык, валюта и единицы", icon: "gearshape")
                        }
                        NavigationLink { RenovateGuide() } label: {
                            module("Справка", subtitle: "Расчёт и работа с материалами", icon: "book.closed")
                        }
                    }
                    .buttonStyle(.plain)
                    .padding(18)
                    .frame(maxWidth: 620)
                    .frame(maxWidth: .infinity)
                }
                .background {
                    Image("Blueprint").resizable().scaledToFill().ignoresSafeArea().accessibilityHidden(true)
                }
                .navigationTitle("RenovateIt")
            } else {
                VStack(spacing: 0) {
                    GeometryReader { proxy in
                        Image("Welcome").resizable().scaledToFit()
                            .frame(width: proxy.size.width, height: proxy.size.height)
                            .accessibilityLabel("RenovateIt")
                    }
                    Picker("Язык", selection: $language) {
                        ForEach(RenovatePreferences.languages) { option in
                            Text(verbatim: option.name).tag(option.tag)
                        }
                    }
                    .pickerStyle(.menu)
                    Button("Продолжить") { welcomed = true }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .padding()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(uiColor: .systemBackground))
            }
        }
        .renovateSettingsEnvironment()
        .tint(Color(red: 0.06, green: 0.32, blue: 0.52))
    }

    private func module(_ title: LocalizedStringKey, subtitle: LocalizedStringKey, icon: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(Color(red: 0.06, green: 0.32, blue: 0.52))
                .frame(width: 42, height: 42)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(.secondary).accessibilityHidden(true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 65, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }
}
