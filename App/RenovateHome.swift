import SwiftUI

struct RenovateHome: View {
    @AppStorage("renovate.welcome.seen.v1") private var welcomed = false

    var body: some View {
        NavigationStack {
            if welcomed {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        NavigationLink { PaintView() } label: {
                            module("Краска", subtitle: "Расход, запас и фасовки", icon: "paintbrush.pointed")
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
                    Button("Продолжить") { welcomed = true }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .padding()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(uiColor: .systemBackground))
            }
        }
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
