import Foundation
import RenovateCore

@MainActor
enum ProjectCalculationDrafts {
    static func store() throws -> RoomCalculationDraftStore {
        let root = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                appropriateFor: nil, create: true)
        return RoomCalculationDraftStore(url: root.appendingPathComponent("RenovateIt/CalculationDrafts-v1.json"))
    }
}

import SwiftUI

struct ProjectDraftButtons<Input: Codable>: View {
    let roomID: UUID
    let kind: RoomCalculationKind
    let snapshot: () -> Input
    let apply: (Input) -> Void
    @State private var response: String?

    init(roomID: UUID, kind: RoomCalculationKind, snapshot: @escaping () -> Input, apply: @escaping (Input) -> Void) {
        self.roomID = roomID; self.kind = kind; self.snapshot = snapshot; self.apply = apply
    }

    var body: some View {
        Button("Сохранить параметры в проекте", systemImage: "square.and.arrow.down") {
            do {
                try ProjectCalculationDrafts.store().save(snapshot(), roomID: roomID, kind: kind)
                response = "Параметры сохранены для этого помещения."
            } catch { response = "Не удалось сохранить параметры. Старые данные не заменены." }
        }
        Button("Восстановить параметры", systemImage: "arrow.counterclockwise") {
            do {
                if let input = try ProjectCalculationDrafts.store().read(Input.self, roomID: roomID, kind: kind) {
                    apply(input)
                    response = "Параметры восстановлены. Расчёт будет выполнен по текущему плану."
                } else { response = "Для этого помещения пока нет сохранённых параметров." }
            } catch { response = "Сохранённые параметры не удалось открыть." }
        }
        if let response { Text(response).font(.footnote).foregroundStyle(.secondary) }
    }
}
