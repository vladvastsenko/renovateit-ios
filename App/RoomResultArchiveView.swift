import Foundation
import PDFKit
import RenovateCore
import SwiftUI

private let archive = RoomResultArchive(directory: URL.applicationSupportDirectory
    .appendingPathComponent("RenovateIt", isDirectory: true)
    .appendingPathComponent("RoomResults-v1", isDirectory: true))

struct ProjectResultSaveButton: View {
    let roomID: UUID
    let kind: RoomCalculationKind
    let pdf: () throws -> Data
    @State private var response: String?

    init(roomID: UUID, kind: RoomCalculationKind, pdf: @escaping () throws -> Data) {
        self.roomID = roomID
        self.kind = kind
        self.pdf = pdf
    }

    var body: some View {
        Button("Сохранить результат в проекте", systemImage: "archivebox") {
            do {
                try archive.save(pdf(), roomID: roomID, kind: kind)
                response = "PDF сохранён в разделе «Сохранённые PDF» этого помещения."
            } catch {
                response = "Не удалось сохранить PDF. Ранее сохранённые результаты не изменены."
            }
        }
        .accessibilityIdentifier("room.results.save")
        if let response { Text(response).font(.footnote).foregroundStyle(.secondary) }
    }
}

struct RoomResultArchiveView: View {
    let roomID: UUID
    @State private var entries: [RoomResultArchive.Entry] = []
    @State private var selectedForRemoval: RoomResultArchive.Entry?
    @State private var confirmingRemoval = false
    @State private var error: String?

    var body: some View {
        List {
            if entries.isEmpty { Text("Для этого помещения пока нет сохранённых результатов.") }
            ForEach(entries) { entry in
                NavigationLink {
                    RoomSavedPDFView(url: entry.url, title: title(entry.kind))
                } label: {
                    VStack(alignment: .leading) {
                        Text(title(entry.kind))
                        Text(entry.date.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .swipeActions {
                    Button(role: .destructive) {
                        selectedForRemoval = entry
                        confirmingRemoval = true
                    } label: { Label("Удалить", systemImage: "trash") }
                }
            }
        }
        .navigationTitle("Сохранённые PDF")
        .onAppear(perform: reload)
        .confirmationDialog("Удалить сохранённый PDF?", isPresented: $confirmingRemoval,
                            titleVisibility: .visible) {
            Button("Удалить", role: .destructive, action: remove)
        }
        .alert("Архив результатов", isPresented: Binding(get: { error != nil },
                set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
    }

    static func purge(_ roomIDs: [UUID]) -> Bool {
        var success = true
        for id in roomIDs {
            do { try archive.removeRoom(id) } catch { success = false }
        }
        return success
    }

    private func reload() {
        do { entries = try archive.entries(roomID: roomID) }
        catch { self.error = "Не удалось открыть список PDF." }
    }

    private func remove() {
        guard let entry = selectedForRemoval else { return }
        selectedForRemoval = nil
        do {
            try archive.remove(roomID: roomID, kind: entry.kind, id: entry.id)
            reload()
        } catch { self.error = "Не удалось удалить PDF." }
    }

    private func title(_ kind: RoomCalculationKind) -> String {
        switch kind {
        case .paint: return "Краска"
        case .flooring: return "Раскладка пола"
        case .tiles: return "Раскладка плитки"
        case .wallpaper: return "Раскрой обоев"
        }
    }
}

private struct RoomSavedPDFView: View {
    let url: URL
    let title: String
    @State private var document: PDFDocument?
    @State private var loaded = false

    var body: some View {
        Group {
            if let document {
                RoomPDFKitView(document: document)
            } else if loaded {
                ContentUnavailableView("Не удалось открыть PDF", systemImage: "doc.badge.ellipsis")
            } else {
                ProgressView()
            }
        }
        .navigationTitle(title)
        .task {
            document = PDFDocument(url: url)
            if document?.pageCount == 0 { document = nil }
            loaded = true
        }
        .toolbar {
            if document != nil {
                ShareLink(item: url) { Label("Поделиться PDF", systemImage: "square.and.arrow.up") }
            }
        }
    }
}

private struct RoomPDFKitView: UIViewRepresentable {
    let document: PDFDocument
    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        return view
    }
    func updateUIView(_ uiView: PDFView, context: Context) { uiView.document = document }
}
