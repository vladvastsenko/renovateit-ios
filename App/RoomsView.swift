import Foundation
import RenovateCore
import SwiftUI

@MainActor private final class RoomBookModel: ObservableObject {
    @Published private(set) var projects: [RenovationProject] = []
    @Published private(set) var readable = false
    private let store = RoomBookStore(url: URL.applicationSupportDirectory
        .appendingPathComponent("RenovateIt", isDirectory: true).appendingPathComponent("room-book.json"))

    func reload() throws {
        projects = try store.load()
        readable = true
    }

    func change(_ update: (inout [RenovationProject]) throws -> Void) throws {
        guard readable else { throw RoomBookError.invalidCollection }
        var copy = projects
        try update(&copy)
        try store.save(copy)
        projects = copy
    }
}

struct RoomsView: View {
    @StateObject private var model = RoomBookModel()
    @State private var newName = ""
    @State private var adding = false
    @State private var error = ""

    var body: some View {
        List {
            if model.readable {
                if model.projects.isEmpty {
                    ContentUnavailableView("Нет проектов", systemImage: "square.stack",
                        description: Text("Создайте проект и добавьте в него помещения."))
                }
                ForEach(model.projects) { project in
                    NavigationLink { RoomProjectView(model: model, projectID: project.id) } label: {
                        VStack(alignment: .leading) {
                            Text(project.name)
                            Text("Помещений: \(project.rooms.count)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                Button("Повторить загрузку", action: load)
            }
        }
        .navigationTitle("Проекты")
        .toolbar { Button { newName = ""; adding = true } label: { Label("Добавить проект", systemImage: "plus") }.disabled(!model.readable) }
        .task { if !model.readable { load() } }
        .alert("Новый проект", isPresented: $adding) {
            TextField("Название", text: $newName)
            Button("Отмена", role: .cancel) {}
            Button("Создать") {
                do { let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                    try model.change { $0.append(RenovationProject(name: name)) }
                } catch { self.error = "Не удалось создать проект. Проверьте название и свободное место." }
            }.disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .roomError($error)
    }

    private func load() {
        do { try model.reload() }
        catch { self.error = "Не удалось открыть список проектов. Сохранённые данные не изменены." }
    }
}

private struct RoomProjectView: View {
    @ObservedObject var model: RoomBookModel
    let projectID: UUID
    @Environment(\.dismiss) private var dismiss
    @State private var newRoom = false
    @State private var rename = false
    @State private var name = ""
    @State private var confirmingProject = false
    @State private var pendingRoomID: UUID?
    @State private var confirmingRoom = false
    @State private var error = ""

    private var project: RenovationProject? { model.projects.first { $0.id == projectID } }

    var body: some View {
        List {
            if let project {
                if project.rooms.isEmpty { Text("Добавьте первое помещение").foregroundStyle(.secondary) }
                ForEach(project.rooms) { room in
                    NavigationLink { RoomPlanView(room: room, save: save) } label: {
                        VStack(alignment: .leading) {
                            Text(room.name)
                            if let metrics = try? room.plan.metrics() {
                                Text("\(metrics.netFloor.formatted(.number.precision(.fractionLength(0...2)))) м²")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            pendingRoomID = room.id; confirmingRoom = true
                        } label: { Label("Удалить", systemImage: "trash") }
                    }
                }
            }
        }
        .navigationTitle(project?.name ?? "Проект")
        .toolbar {
            Button { newRoom = true } label: { Label("Добавить помещение", systemImage: "plus") }
            Menu {
                Button("Переименовать") { name = project?.name ?? ""; rename = true }
                Button("Удалить проект", role: .destructive) { confirmingProject = true }
            } label: { Label("Действия проекта", systemImage: "ellipsis.circle") }
        }
        .sheet(isPresented: $newRoom) { RoomCreationSheet(save: save) }
        .alert("Название проекта", isPresented: $rename) {
            TextField("Название", text: $name)
            Button("Отмена", role: .cancel) {}
            Button("Сохранить") {
                do { try model.change { projects in
                    guard let i = projects.firstIndex(where: { $0.id == projectID }) else { throw RoomBookError.invalidCollection }
                    projects[i].name = name.trimmingCharacters(in: .whitespacesAndNewlines)
                } } catch { self.error = "Не удалось сохранить название." }
            }
        }
        .confirmationDialog("Удалить проект и все его помещения?", isPresented: $confirmingProject, titleVisibility: .visible) {
            Button("Удалить", role: .destructive) {
                let roomIDs = project?.rooms.map(\.id) ?? []
                do { try model.change { $0.removeAll { $0.id == projectID } } }
                catch { self.error = "Не удалось удалить проект."; return }
                if RoomResultArchiveView.purge(roomIDs) { dismiss() }
                else { self.error = "Проект удалён, но локальные PDF не удалось очистить." }
            }
        }
        .confirmationDialog("Удалить помещение?", isPresented: $confirmingRoom, titleVisibility: .visible) {
            Button("Удалить", role: .destructive) {
                if let id = pendingRoomID {
                    do { try model.change { projects in
                        guard let i = projects.firstIndex(where: { $0.id == projectID }) else { throw RoomBookError.invalidCollection }
                        projects[i].rooms.removeAll { $0.id == id }
                    } } catch { self.error = "Не удалось удалить помещение."; return }
                    if !RoomResultArchiveView.purge([id]) {
                        self.error = "Помещение удалено, но локальные PDF не удалось очистить."
                    }
                }
            }
        }
        .roomError($error)
    }

    private func save(_ room: RenovationRoom) throws {
        try model.change { projects in
            guard let index = projects.firstIndex(where: { $0.id == projectID }) else { throw RoomBookError.invalidCollection }
            if let existing = projects[index].rooms.firstIndex(where: { $0.id == room.id }) {
                projects[index].rooms[existing] = room
            } else {
                projects[index].rooms.append(room)
            }
        }
    }
}

private struct RoomCreationSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var shape: RoomShape = .rectangle
    @State private var width = ""
    @State private var depth = ""
    @State private var height = ""
    @State private var recessW = ""
    @State private var recessD = ""
    @State private var error = ""
    let save: (RenovationRoom) throws -> Void

    var body: some View {
        NavigationStack {
            Form {
                TextField("Название помещения", text: $name)
                Picker("Форма", selection: $shape) {
                    Text("Прямоугольник").tag(RoomShape.rectangle)
                    Text("Г-образная").tag(RoomShape.lShape)
                    Text("П-образная").tag(RoomShape.uShape)
                }
                metreField("Ширина, м", $width)
                metreField("Длина, м", $depth)
                metreField("Высота стен, м", $height)
                if shape != .rectangle {
                    metreField(shape == .uShape ? "Ширина боковой части, м" : "Ширина выреза, м", $recessW)
                    metreField("Глубина выреза, м", $recessD)
                }
            }
            .navigationTitle("Новое помещение")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Создать") {
                        do {
                            let plan = try RenovationRoomPlan.make(shape: shape, width: metres(width), depth: metres(depth),
                                height: metres(height), recessWidth: shape == .rectangle ? 0 : metres(recessW),
                                recessDepth: shape == .rectangle ? 0 : metres(recessD))
                            try save(RenovationRoom(name: name.trimmingCharacters(in: .whitespacesAndNewlines), plan: plan))
                            dismiss()
                        } catch { self.error = "Проверьте название, размеры помещения и выреза." }
                    }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }.roomError($error)
        }
    }
}

private struct RoomPlanView: View {
    @State private var room: RenovationRoom
    @State private var draft: RenovationRoomPlan
    @State private var equipment: [RoomSchematicItem]
    @State private var itemEditor: RoomSchematicItem?
    @State private var exporting = false
    @State private var exportDocument: RoomPlanPDFDocument?
    @State private var selectedWall = 0
    @State private var undo: [RenovationRoomPlan] = []
    @State private var redo: [RenovationRoomPlan] = []
    @State private var openingEditor: RoomOpening?
    @State private var obstacleEditor: RoomObstacle?
    @State private var editingVertices = false
    @State private var editingDetails = false
    @State private var title = ""
    @State private var height = ""
    @State private var error = ""
    let save: (RenovationRoom) throws -> Void

    init(room: RenovationRoom, save: @escaping (RenovationRoom) throws -> Void) {
        _room = State(initialValue: room)
        _draft = State(initialValue: room.plan)
        _equipment = State(initialValue: room.equipment ?? [])
        self.save = save
    }

    var body: some View {
        List {
            Section("План") {
                RoomPlanCanvas(plan: draft, equipment: equipment, activeWall: selectedWall, edit: editingVertices) { i, point in
                    update { $0.vertices[i] = point }
                }.frame(height: 275)
                Picker("Стена", selection: $selectedWall) {
                    ForEach(draft.vertices.indices, id: \.self) { Text("Стена \($0+1)").tag($0) }
                }
                if let length = draft.wallLength(selectedWall) {
                    LabeledContent("Длина стены", value: (length/1e6).formatted(.number.precision(.fractionLength(0...3))) + " м")
                }
                Toggle("Перемещение углов", isOn: $editingVertices)
                if editingVertices {
                    Text("Перетащите угол плана. Шаг привязки: 1 см.").font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    Button { if let p = undo.popLast() { redo.append(draft); draft = p } } label: { Label("Отменить", systemImage: "arrow.uturn.backward") }
                        .disabled(undo.isEmpty)
                    Spacer()
                    Button { if let p = redo.popLast() { undo.append(draft); draft = p } } label: { Label("Повторить", systemImage: "arrow.uturn.forward") }
                        .disabled(redo.isEmpty)
                }.buttonStyle(.borderless)
            }
            if let m = try? draft.metrics() {
                Section("Площади") {
                    square("Пол целиком", m.grossFloor)
                    square("Пол без препятствий", m.netFloor)
                    square("Стены без проёмов", m.netWalls)
                }
            }
            Section("Результаты расчётов") {
                NavigationLink("Сохранённые PDF") { RoomResultArchiveView(roomID: room.id) }
            }
            Section("Расчёты по плану") {
                let current = RenovationRoom(name: room.name, plan: draft, id: room.id)
                if (try? draft.metrics()) != nil {
                    NavigationLink("Краска") { PaintView(sourceRoom: current) }
                }
                if let walls = RoomCalculationInputs.wallpaperWalls(draft) {
                    NavigationLink("Обои") { WallpaperView(roomName: room.name, roomID: room.id, sourceWalls: walls) }
                }
                if let rectangle = RoomCalculationInputs.rectangle(draft, allowingObstacles: false) {
                    NavigationLink("Напольные покрытия") { FlooringView(roomName: room.name, roomID: room.id, rectangle: rectangle) }
                }
                if RoomCalculationInputs.rectangle(draft, allowingObstacles: true) != nil, draft.obstacles.count <= 32 {
                    NavigationLink("Плитка на пол") { TilesView(room: current) }
                }
            }
            Section("Двери и окна") {
                ForEach(draft.openings) { o in
                    Button { openingEditor = o } label: {
                        LabeledContent(o.kind == .door ? "Дверь" : "Окно", value: "Стена \(o.wall+1)")
                    }
                    .swipeActions { Button("Удалить", role: .destructive) { update { $0.openings.removeAll { $0.id == o.id } } } }
                }
                Button("Добавить проём") {
                    openingEditor = RoomOpening(wall: selectedWall, offset: 0, width: 900_000,
                                                sill: 0, height: 2_000_000, kind: .door)
                }
            }
            Section("Препятствия на полу") {
                ForEach(draft.obstacles) { item in
                    Button { obstacleEditor = item } label: {
                        LabeledContent("Препятствие", value: "\(formatMetres(item.width)) × \(formatMetres(item.depth)) м")
                    }
                    .swipeActions { Button("Удалить", role: .destructive) { update { $0.obstacles.removeAll { $0.id == item.id } } } }
                }
                Button("Добавить препятствие") {
                    obstacleEditor = .init(origin: .init(draft.vertices.map(\.x).min() ?? 0,
                                                        draft.vertices.map(\.y).min() ?? 0),
                                           width: 500_000, depth: 500_000)
                }
            }
            Section("Документы") {
                Button { preparePDF() } label: { Label("Сохранить чертёж PDF", systemImage: "square.and.arrow.up") }
            }
            Section("Мебель и оборудование") {
                Text("Схема размещения. Предметы не вычитаются из площади материалов.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(equipment) { item in
                    Button { itemEditor = item } label: {
                        LabeledContent(equipmentName(item.preset), value: item.footprint(in: draft) == nil ? "Уточнить положение" : "")
                    }
                    .swipeActions { Button("Удалить", role: .destructive) { equipment.removeAll { $0.id == item.id } } }
                }
                Button("Добавить предмет") {
                    let p = draft.vertices
                    itemEditor = RoomSchematicItem(preset: .custom,
                        position: .wall(start: p[selectedWall], end: p[(selectedWall+1)%p.count], offset: 0))
                }.disabled(equipment.count >= 128)
            }
        }
        .navigationTitle(room.name)
        .fileExporter(isPresented: $exporting, document: exportDocument, contentType: .pdf,
                      defaultFilename: "RenovateIt-план-\(room.name.replacingOccurrences(of: "/", with: "-"))") { result in
            if case .failure = result { error = "Не удалось сохранить PDF." }
            exportDocument = nil
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Сохранить") { persist() }.disabled(draft == room.plan && equipment == (room.equipment ?? []))
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { title = room.name; height = formatMetres(draft.wallHeight); editingDetails = true } label: {
                    Label("Название и высота стен", systemImage: "pencil")
                }
            }
        }
        .alert("Параметры помещения", isPresented: $editingDetails) {
            TextField("Название", text: $title)
            TextField("Высота стен, м", text: $height).keyboardType(.decimalPad)
            Button("Отмена", role: .cancel) {}
            Button("Применить") {
                do {
                    var p = draft; p.wallHeight = try metres(height)
                    _ = try p.metrics()
                    var candidate = room
                    candidate.name = title.trimmingCharacters(in: .whitespacesAndNewlines)
                    candidate.plan = p
                    candidate.equipment = equipment
                    try save(candidate)
                    room = candidate; draft = p; undo = []; redo = []
                } catch { self.error = "Проверьте название и высоту стен с учётом проёмов." }
            }
        }
        .sheet(item: $itemEditor) { item in
            RoomEquipmentSheet(value: item, plan: draft, selectedWall: selectedWall) { next in
                guard next.footprint(in: draft) != nil else { throw RoomBookError.dimensions }
                if let index = equipment.firstIndex(where: { $0.id == next.id }) { equipment[index] = next }
                else { equipment.append(next) }
            }
        }
        .sheet(item: $openingEditor) { item in
            RoomOpeningSheet(value: item, walls: draft.vertices.count) { next in
                var p = draft
                if let i = p.openings.firstIndex(where: { $0.id == next.id }) { p.openings[i] = next }
                else { p.openings.append(next) }
                try apply(p)
            }
        }
        .sheet(item: $obstacleEditor) { item in
            RoomObstacleSheet(value: item, minX: draft.vertices.map(\.x).min() ?? 0, minY: draft.vertices.map(\.y).min() ?? 0) { next in
                var p = draft
                if let i = p.obstacles.firstIndex(where: { $0.id == next.id }) { p.obstacles[i] = next }
                else { p.obstacles.append(next) }
                try apply(p)
            }
        }
        .roomError($error)
    }

    private func square(_ title: String, _ area: Double) -> some View {
        LabeledContent(title, value: area.formatted(.number.precision(.fractionLength(0...2))) + " м²")
    }
    private func apply(_ value: RenovationRoomPlan) throws {
        guard value != draft else { return }
        _ = try value.metrics()
        undo.append(draft)
        if undo.count > 40 { undo.removeFirst() }
        redo = []; draft = value
    }
    private func update(_ change: (inout RenovationRoomPlan) -> Void) {
        var p = draft; change(&p)
        do { try apply(p) }
        catch { self.error = "Эту правку нельзя применить: проверьте контур, проёмы и препятствия." }
    }
    private func preparePDF() {
        var current = room
        current.plan = draft; current.equipment = equipment
        do {
            exportDocument = try RoomPlanPDFDocument(data: RoomPlanPDF.make(room: current))
            exporting = true
        } catch { self.error = "Не удалось подготовить чертёж PDF." }
    }
    private func persist() {
        var edited = room
        edited.plan = draft
        edited.equipment = equipment
        do { try save(edited); room = edited }
        catch { self.error = "Не удалось сохранить план. Предыдущий план не изменён." }
    }
}

private struct RoomOpeningSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var value: RoomOpening
    @State private var offset: String
    @State private var width: String
    @State private var sill: String
    @State private var height: String
    @State private var error = ""
    let walls: Int
    let apply: (RoomOpening) throws -> Void
    init(value: RoomOpening, walls: Int, apply: @escaping (RoomOpening) throws -> Void) {
        _value = State(initialValue: value)
        _offset = State(initialValue: formatMetres(value.offset))
        _width = State(initialValue: formatMetres(value.width))
        _sill = State(initialValue: formatMetres(value.sill))
        _height = State(initialValue: formatMetres(value.height))
        self.walls = walls; self.apply = apply
    }
    var body: some View {
        NavigationStack {
            Form {
                Picker("Тип", selection: $value.kind) { Text("Дверь").tag(RoomOpeningKind.door); Text("Окно").tag(RoomOpeningKind.window) }
                Picker("Стена", selection: $value.wall) {
                    ForEach(0..<walls, id: \.self) { Text("Стена \($0+1)").tag($0) }
                }
                metreField("От начала стены, м", $offset)
                metreField("Ширина, м", $width)
                if value.kind == .window { metreField("От пола, м", $sill) }
                metreField("Высота, м", $height)
            }
            .navigationTitle("Проём")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Применить") {
                        do {
                            var v = value
                            v.offset = try metres(offset); v.width = try metres(width)
                            v.sill = v.kind == .door ? 0 : try metres(sill)
                            v.height = try metres(height)
                            try apply(v); dismiss()
                        } catch { self.error = "Проём должен целиком помещаться в выбранной стене." }
                    }
                }
            }.roomError($error)
        }
    }
}

private struct RoomObstacleSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var x: String
    @State private var y: String
    @State private var width: String
    @State private var depth: String
    @State private var error = ""
    let value: RoomObstacle
    let minX: Int64
    let minY: Int64
    let apply: (RoomObstacle) throws -> Void

    init(value: RoomObstacle, minX: Int64, minY: Int64, apply: @escaping (RoomObstacle) throws -> Void) {
        _x = State(initialValue: formatMetres(value.origin.x-minX)); _y = State(initialValue: formatMetres(value.origin.y-minY))
        _width = State(initialValue: formatMetres(value.width)); _depth = State(initialValue: formatMetres(value.depth))
        self.value = value; self.minX = minX; self.minY = minY; self.apply = apply
    }
    var body: some View {
        NavigationStack {
            Form {
                metreField("От левого края плана, м", $x)
                metreField("От верхнего края плана, м", $y)
                metreField("Ширина, м", $width)
                metreField("Глубина, м", $depth)
            }
            .navigationTitle("Препятствие")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Применить") {
                        do {
                            var v = value
                            v.origin = try RoomPoint(minX+metres(x),minY+metres(y))
                            v.width = try metres(width); v.depth = try metres(depth)
                            try apply(v); dismiss()
                        } catch { self.error = "Препятствие должно целиком помещаться внутри контура." }
                    }
                }
            }.roomError($error)
        }
    }
}

private struct RoomCanvasTransform {
    let center: CGPoint
    let minX: Int64
    let minY: Int64
    let scale: CGFloat
    init(points: [RoomPoint], size: CGSize) {
        minX = points.map(\.x).min() ?? 0; minY = points.map(\.y).min() ?? 0
        let w = CGFloat(max(1,(points.map(\.x).max() ?? 0)-minX))
        let h = CGFloat(max(1,(points.map(\.y).max() ?? 0)-minY))
        scale = max(0.000000001,min(max(1,size.width-52)/w,max(1,size.height-52)/h))
        center = CGPoint(x: (size.width-w*scale)/2, y: (size.height-h*scale)/2)
    }
    func project(_ p: RoomPoint) -> CGPoint {
        CGPoint(x: center.x+CGFloat(p.x-minX)*scale, y: center.y+CGFloat(p.y-minY)*scale)
    }
    func snapped(_ point: CGPoint) -> RoomPoint {
        func snap(_ value: CGFloat) -> Int64 {
            let limit = CGFloat(RenovationRoomPlan.limit)
            return Int64(min(limit,max(-limit,(value/10_000).rounded()*10_000)))
        }
        return RoomPoint(snap((point.x-center.x)/scale+CGFloat(minX)),snap((point.y-center.y)/scale+CGFloat(minY)))
    }
}

private struct RoomPlanCanvas: View {
    let plan: RenovationRoomPlan
    let equipment: [RoomSchematicItem]
    let activeWall: Int
    let edit: Bool
    let move: (Int, RoomPoint) -> Void
    @State private var dragTarget: Int?
    @State private var dragPoint: RoomPoint?

    var body: some View {
        GeometryReader { proxy in
            let t = RoomCanvasTransform(points: plan.vertices, size: proxy.size)
            let contour = plan.vertices.enumerated().map { entry in
                t.project(entry.offset == dragTarget ? dragPoint ?? entry.element : entry.element)
            }
            Canvas { context, _ in
                guard let first = contour.first else { return }
                let outline = Path { p in
                    p.move(to: first)
                    for point in contour.dropFirst() { p.addLine(to: point) }
                    p.closeSubpath()
                }
                context.fill(outline, with: .color(Color.accentColor.opacity(0.12)))
                context.stroke(outline, with: .color(.primary), lineWidth: 2)
                for i in contour.indices {
                    let a = contour[i], b = contour[(i+1)%contour.count]
                    if i == activeWall {
                        context.stroke(Path { $0.move(to: a); $0.addLine(to: b) }, with: .color(.accentColor), lineWidth: 4)
                    }
                    context.draw(Text(String(i+1)).font(.caption2).foregroundColor(.secondary),
                                 at: CGPoint(x: (a.x+b.x)/2, y: (a.y+b.y)/2-10))
                }
                for item in plan.obstacles {
                    let a = t.project(item.origin)
                    let rect = CGRect(x: a.x, y: a.y, width: CGFloat(item.width)*t.scale, height: CGFloat(item.depth)*t.scale)
                    context.fill(Path(rect), with: .color(.secondary.opacity(0.30)))
                    context.stroke(Path(rect), with: .color(.secondary), lineWidth: 1)
                }
                for item in plan.openings {
                    guard contour.indices.contains(item.wall), let length = plan.wallLength(item.wall), length > 0 else { continue }
                    let a = contour[item.wall], b = contour[(item.wall+1)%contour.count]
                    func point(_ distance: Int64) -> CGPoint {
                        let f = CGFloat(Double(distance)/length)
                        return CGPoint(x: a.x+(b.x-a.x)*f, y: a.y+(b.y-a.y)*f)
                    }
                    context.stroke(Path { $0.move(to: point(item.offset)); $0.addLine(to: point(item.offset+item.width)) },
                                   with: .color(item.kind == .window ? .blue : .orange), lineWidth: 6)
                }
                for item in equipment {
                    guard let footprint = item.footprint(in: plan), let first = footprint.first else { continue }
                    let shape = Path { p in
                        p.move(to: t.project(first))
                        for point in footprint.dropFirst() { p.addLine(to: t.project(point)) }
                        p.closeSubpath()
                    }
                    context.fill(shape, with: .color(.teal.opacity(0.25)))
                    context.stroke(shape, with: .color(.teal), lineWidth: 1.6)
                }
                if edit {
                    for point in contour {
                        context.fill(Path(ellipseIn: CGRect(x: point.x-7, y: point.y-7, width: 14, height: 14)), with: .color(.accentColor))
                    }
                }
            }
            .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 1)
                .onChanged { value in
                    if dragTarget == nil {
                        dragTarget = plan.vertices.indices.min(by: {
                            distance(t.project(plan.vertices[$0]), value.startLocation) <
                            distance(t.project(plan.vertices[$1]), value.startLocation)
                        }).flatMap { distance(t.project(plan.vertices[$0]),value.startLocation) <= 27 ? $0 : nil }
                    }
                    if let i = dragTarget {
                        let p = t.project(plan.vertices[i])
                        dragPoint = t.snapped(CGPoint(x: p.x+value.translation.width, y: p.y+value.translation.height))
                    }
                }
                .onEnded { _ in
                    if let i = dragTarget, let p = dragPoint { move(i,p) }
                    dragTarget = nil; dragPoint = nil
                }, including: edit ? .all : .none)
            .accessibilityLabel("План помещения, стен: \(plan.vertices.count)")
        }
    }
    private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x-b.x,a.y-b.y) }
}

private func formatMetres(_ um: Int64) -> String {
    NSDecimalNumber(decimal: Decimal(um)/1_000_000).stringValue
}

private func metres(_ input: String) throws -> Int64 {
    let clean = input.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
    guard clean.count <= 14, clean.range(of: #"^[0-9]+(\.[0-9]{1,6})?$"#, options: .regularExpression) != nil,
          let d = Decimal(string: clean, locale: Locale(identifier: "en_US_POSIX")),
          d >= 0, d <= 2000 else { throw RoomBookError.dimensions }
    return NSDecimalNumber(decimal: d*1_000_000).int64Value
}

private func metreField(_ label: String, _ value: Binding<String>) -> some View {
    TextField(label, text: value).keyboardType(.decimalPad)
}

private extension View {
    func roomError(_ error: Binding<String>) -> some View {
        alert("Не удалось выполнить действие", isPresented: Binding(
            get: { !error.wrappedValue.isEmpty }, set: { if !$0 { error.wrappedValue = "" } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(error.wrappedValue) }
    }
}

private func equipmentName(_ item: RoomEquipmentPreset) -> String {
    switch item {
    case .vanity: return "Тумба с раковиной"
    case .toilet: return "Унитаз"
    case .shower: return "Душ"
    case .washer: return "Стиральная машина"
    case .dryer: return "Сушильная машина"
    case .cabinet: return "Шкафчик"
    case .mirror: return "Зеркало"
    case .radiator: return "Радиатор"
    case .saunaBench: return "Полок сауны"
    case .saunaHeater: return "Каменка"
    case .socket: return "Розетка"
    case .lightSwitch: return "Выключатель"
    case .custom: return "Произвольный предмет"
    case .sofa: return "Диван"
    case .armchair: return "Кресло"
    case .bed: return "Кровать"
    case .table: return "Стол"
    case .chair: return "Стул"
    case .desk: return "Письменный стол"
    case .fridge: return "Холодильник"
    case .stove: return "Плита"
    case .dishwasher: return "Посудомоечная машина"
    case .bathtub: return "Ванна"
    case .wardrobe: return "Шкаф"
    }
}

private struct RoomEquipmentSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var preset: RoomEquipmentPreset
    @State private var free: Bool
    @State private var wall: Int
    @State private var offset: String
    @State private var left: String
    @State private var top: String
    @State private var turns: Int
    @State private var width: String
    @State private var depth: String
    @State private var height: String
    @State private var bottom: String
    @State private var error = ""
    let value: RoomSchematicItem
    let plan: RenovationRoomPlan
    let apply: (RoomSchematicItem) throws -> Void
    private var minX: Int64 { plan.vertices.map(\.x).min() ?? 0 }
    private var minY: Int64 { plan.vertices.map(\.y).min() ?? 0 }

    init(value: RoomSchematicItem, plan: RenovationRoomPlan, selectedWall: Int, apply: @escaping (RoomSchematicItem) throws -> Void) {
        self.value = value; self.plan = plan; self.apply = apply
        _preset = State(initialValue: value.preset)
        _width = State(initialValue: formatMetres(value.width))
        _depth = State(initialValue: formatMetres(value.depth))
        _height = State(initialValue: formatMetres(value.height))
        _bottom = State(initialValue: formatMetres(value.bottom))
        let x1 = plan.vertices.map(\.x).min() ?? 0, x2 = plan.vertices.map(\.x).max() ?? 0
        let y1 = plan.vertices.map(\.y).min() ?? 0, y2 = plan.vertices.map(\.y).max() ?? 0
        switch value.position {
        case let .wall(_,_,d):
            _free = State(initialValue: false); _wall = State(initialValue: value.wallIndex(in: plan) ?? selectedWall)
            _offset = State(initialValue: formatMetres(d)); _turns = State(initialValue: 0)
            _left = State(initialValue: formatMetres((x2-x1)/2)); _top = State(initialValue: formatMetres((y2-y1)/2))
        case let .free(center,t):
            _free = State(initialValue: true); _wall = State(initialValue: selectedWall)
            _offset = State(initialValue: "0"); _turns = State(initialValue: t)
            _left = State(initialValue: formatMetres(center.x-x1)); _top = State(initialValue: formatMetres(center.y-y1))
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Предмет", selection: $preset) {
                    ForEach(RoomEquipmentPreset.allCases) { Text(equipmentName($0)).tag($0) }
                }
                Picker("Размещение", selection: $free) { Text("У стены").tag(false); Text("Свободное").tag(true) }
                if free {
                    metreField("До центра от левого края, м", $left); metreField("До центра от верхнего края, м", $top)
                    Picker("Поворот", selection: $turns) {
                        ForEach(0..<4) { Text("\($0*90)°").tag($0) }
                    }
                } else {
                    Picker("Стена", selection: $wall) {
                        ForEach(plan.vertices.indices, id: \.self) { Text("Стена \($0+1)").tag($0) }
                    }
                    metreField("От начала стены, м", $offset)
                }
                metreField("Ширина, м", $width); metreField("Глубина, м", $depth)
                metreField("Высота, м", $height); metreField("Нижняя грань от пола, м", $bottom)
            }
            .onChange(of: preset) { _, resolved in
                let s = resolved.size
                width = formatMetres(s.width); depth = formatMetres(s.depth)
                height = formatMetres(s.height); bottom = formatMetres(s.bottom)
            }
            .navigationTitle("Мебель и оборудование")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Применить") {
                        do {
                            var v = value; v.preset = preset
                            v.width = try metres(width); v.depth = try metres(depth)
                            v.height = try metres(height); v.bottom = try metres(bottom)
                            if free {
                                v.position = try .free(center: RoomPoint(minX+metres(left),minY+metres(top)), quarterTurns: turns)
                            } else {
                                v.position = try .wall(start: plan.vertices[wall], end: plan.vertices[(wall+1)%plan.vertices.count],
                                                       offset: metres(offset))
                            }
                            try apply(v); dismiss()
                        } catch { self.error = "Предмет должен помещаться внутри контура и по высоте. Проверьте стену, отступ и размеры." }
                    }
                }
            }.roomError($error)
        }
    }
}
