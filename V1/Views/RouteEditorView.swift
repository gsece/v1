import SwiftUI
import SwiftData

/// DESIGN 4.3 screen 5 — tap holds to build a route; set each hold's usage
/// (hand / foot / hand+foot) and start/finish flags; name, grade, setter,
/// and feet-free toggle. Zoom disambiguates dense holds (DESIGN 5).
struct RouteEditorView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    let wall: Wall
    var existing: Route? = nil

    private struct Draft {
        var usage: HoldUsage
        var isStart = false
        var isFinish = false
    }

    @State private var drafts: [UUID: Draft] = [:]
    @State private var tool: HoldUsage = .hand
    @State private var selectedId: UUID?
    @State private var name = ""
    @State private var grade = "V2"
    @State private var setter = ""
    @State private var anyFeet = false
    @State private var errorMessage: String?
    @State private var didLoad = false

    private var availableTools: [HoldUsage] {
        anyFeet ? [.hand, .handAndFoot] : HoldUsage.allCases
    }

    private var marks: [UUID: RouteHoldMark] {
        drafts.mapValues { RouteHoldMark(usage: $0.usage, isStart: $0.isStart, isFinish: $0.isFinish) }
    }

    private var startCount: Int { drafts.values.filter(\.isStart).count }
    private var finishCount: Int { drafts.values.filter(\.isFinish).count }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                canvas
                controls
            }
            .navigationTitle(existing == nil ? "New Route" : "Edit Route")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(name.trimmed.isEmpty || drafts.isEmpty)
                }
            }
            .alert("Could not save", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
            .onAppear(perform: load)
        }
        .interactiveDismissDisabled(!drafts.isEmpty)
    }

    private var canvas: some View {
        Group {
            if let image = ImageStore.load(wall.imageFileName) {
                ZoomableView(doubleTapToReset: false) {
                    WallCanvas(image: image, onTap: tapped) { size in
                        HoldMarkersOverlay(
                            holds: wall.holds,
                            marks: marks,
                            showUnmarkedHolds: true,
                            highlightedId: selectedId,
                            canvasSize: size
                        )
                    }
                }
                .clipped()
            } else {
                ContentUnavailableView("Wall image missing", systemImage: "photo.badge.exclamationmark")
            }
        }
    }

    private var controls: some View {
        VStack(spacing: 10) {
            Picker("Tool", selection: $tool) {
                ForEach(availableTools) { usage in
                    Text(usage.label).tag(usage)
                }
            }
            .pickerStyle(.segmented)

            if let selectedId, drafts[selectedId] != nil {
                selectedHoldControls(selectedId)
            } else {
                Text("Tap a hold to add it as \(tool.label.lowercased()). Tap an added hold to edit it.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Toggle("Feet free (any feet allowed)", isOn: $anyFeet)
                .font(.subheadline)
                .onChange(of: anyFeet) { _, isOn in
                    if isOn, tool == .foot { tool = .hand }
                }

            TextField("Route name", text: $name)
                .textFieldStyle(.roundedBorder)

            HStack {
                Picker("Grade", selection: $grade) {
                    ForEach(Grades.all, id: \.self) { Text($0) }
                }
                TextField("Setter", text: $setter)
                    .textFieldStyle(.roundedBorder)
            }

            HStack {
                Text("\(drafts.count) holds · \(startCount) start · \(finishCount) finish")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if !drafts.isEmpty, startCount == 0 || finishCount == 0 {
                    Text("Tip: mark start and finish holds")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
            }
        }
        .padding()
        .background(.bar)
    }

    private func selectedHoldControls(_ id: UUID) -> some View {
        VStack(spacing: 8) {
            HStack {
                Text("Selected hold")
                    .font(.caption.bold())
                Spacer()
                Button("Remove from route", role: .destructive) {
                    drafts[id] = nil
                    selectedId = nil
                }
                .font(.caption)
            }
            Picker("Usage", selection: usageBinding(id)) {
                ForEach(availableTools) { usage in
                    Text(usage.label).tag(usage)
                }
            }
            .pickerStyle(.segmented)
            HStack(spacing: 20) {
                Toggle("Start", isOn: draftBinding(id, \.isStart))
                Toggle("Finish", isOn: draftBinding(id, \.isFinish))
            }
            .font(.subheadline)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(uiColor: .secondarySystemBackground)))
    }

    // MARK: - Interaction

    private func tapped(_ point: CGPoint) {
        guard let hold = nearestHold(at: point, in: wall.holds) else {
            selectedId = nil
            return
        }
        if drafts[hold.id] == nil {
            drafts[hold.id] = Draft(usage: tool)
        }
        selectedId = hold.id
    }

    private func draftBinding(_ id: UUID, _ keyPath: WritableKeyPath<Draft, Bool>) -> Binding<Bool> {
        Binding(
            get: { drafts[id]?[keyPath: keyPath] ?? false },
            set: { drafts[id]?[keyPath: keyPath] = $0 }
        )
    }

    private func usageBinding(_ id: UUID) -> Binding<HoldUsage> {
        Binding(
            get: { drafts[id]?.usage ?? .hand },
            set: { drafts[id]?.usage = $0 }
        )
    }

    // MARK: - Load / save

    private func load() {
        guard !didLoad else { return }
        didLoad = true
        setter = LocalUser.defaultSetterName
        if let existing {
            name = existing.name
            grade = existing.grade
            setter = existing.setter
            anyFeet = existing.feetType == .anyFeet
            for routeHold in existing.holds {
                drafts[routeHold.holdId] = Draft(
                    usage: routeHold.usage,
                    isStart: routeHold.isStart,
                    isFinish: routeHold.isFinish
                )
            }
        }
    }

    private func save() {
        do {
            let route: Route
            if let existing {
                route = existing
                for routeHold in existing.holds {
                    modelContext.delete(routeHold)
                }
                route.holds = []
            } else {
                route = Route(name: "", grade: grade, setter: "", feetType: .specific)
                modelContext.insert(route)
                route.wall = wall
            }
            route.name = name.trimmed
            route.grade = grade
            route.setter = setter.trimmed
            route.feetType = anyFeet ? .anyFeet : .specific
            route.updatedAt = Date()
            route.holds = drafts.map { id, draft in
                RouteHold(holdId: id, usage: draft.usage, isStart: draft.isStart, isFinish: draft.isFinish)
            }
            if !setter.trimmed.isEmpty {
                LocalUser.defaultSetterName = setter.trimmed
            }
            try modelContext.save()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
