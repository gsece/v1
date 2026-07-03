import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// DESIGN 4.3 screen 4 — the wall image with its route list, filterable by
/// grade, setter, or name (DESIGN user stories, Route Browsing).
struct WallDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    let wall: Wall

    @State private var searchText = ""
    @State private var gradeFilter: String?
    @State private var setterFilter: String?
    @State private var showNewRoute = false
    @State private var showRescan = false
    @State private var confirmRescan = false
    @State private var confirmDelete = false
    @State private var exportDocument: JSONDocument?
    @State private var exportFileName = ""
    @State private var showRouteImporter = false
    @State private var message: String?

    private var filteredRoutes: [Route] {
        wall.routes
            .filter { searchText.isEmpty || $0.name.localizedCaseInsensitiveContains(searchText) }
            .filter { gradeFilter == nil || $0.grade == gradeFilter }
            .filter { setterFilter == nil || $0.setter == setterFilter }
            .sorted { ($0.gradeIndex, $0.name) < ($1.gradeIndex, $1.name) }
    }

    private var gradesPresent: [String] {
        Array(Set(wall.routes.map(\.grade))).sorted { Grades.index(of: $0) < Grades.index(of: $1) }
    }

    private var settersPresent: [String] {
        Array(Set(wall.routes.map(\.setter).filter { !$0.isEmpty })).sorted()
    }

    var body: some View {
        List {
            Section {
                headerImage
                if wall.isArchived {
                    Label("Archived version — read-only", systemImage: "archivebox")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
                LabeledContent("Version", value: "v\(wall.version)")
                if let location = wall.location {
                    LabeledContent("Location", value: location)
                }
                LabeledContent("Holds", value: "\(wall.holds.count)")
            }

            Section("Routes (\(filteredRoutes.count))") {
                if !wall.routes.isEmpty {
                    filterBar
                }
                ForEach(filteredRoutes) { route in
                    NavigationLink(value: route) {
                        RouteRow(route: route)
                    }
                }
                if wall.routes.isEmpty {
                    Text(wall.isArchived
                         ? "This version has no routes."
                         : "No routes yet — tap + to set the first one.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .searchable(text: $searchText, prompt: "Route name")
        .navigationTitle(wall.name)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: Route.self) { route in
            RouteDetailView(route: route)
        }
        .toolbar {
            if !wall.isArchived {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showNewRoute = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("New route")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if !wall.isArchived {
                        Button("Re-scan Wall…", systemImage: "camera.on.rectangle") {
                            confirmRescan = true
                        }
                        Button("Import Routes JSON…", systemImage: "square.and.arrow.down") {
                            showRouteImporter = true
                        }
                        Divider()
                    }
                    Button("Export Wall Bundle", systemImage: "shippingbox") {
                        export(named: "\(wall.name)-wall") { try ExportService.wallBundleJSON(for: wall) }
                    }
                    Button("Export Routes JSON", systemImage: "square.and.arrow.up") {
                        export(named: "\(wall.name)-routes") { try ExportService.routesJSON(for: wall) }
                    }
                    Divider()
                    Button("Delete Wall", systemImage: "trash", role: .destructive) {
                        confirmDelete = true
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .sheet(isPresented: $showNewRoute) {
            RouteEditorView(wall: wall)
        }
        .sheet(isPresented: $showRescan) {
            AddWallFlowView(rescanOf: wall)
        }
        .confirmationDialog("Re-scan this wall?", isPresented: $confirmRescan, titleVisibility: .visible) {
            Button("Continue") { showRescan = true }
        } message: {
            Text("Re-scanning creates a new wall version. This version (v\(wall.version)) and its \(wall.routes.count) routes will be archived — kept read-only, never deleted.")
        }
        .confirmationDialog("Delete this wall?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Wall", role: .destructive) { deleteWall() }
        } message: {
            Text("This permanently deletes the wall image, its \(wall.holds.count) holds, and its \(wall.routes.count) routes.")
        }
        .fileExporter(
            isPresented: Binding(
                get: { exportDocument != nil },
                set: { if !$0 { exportDocument = nil } }
            ),
            document: exportDocument,
            contentType: .json,
            defaultFilename: exportFileName
        ) { _ in }
        .fileImporter(isPresented: $showRouteImporter, allowedContentTypes: [.json]) { result in
            importRoutes(result)
        }
        .alert("V1", isPresented: Binding(
            get: { message != nil },
            set: { if !$0 { message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
    }

    private var headerImage: some View {
        Group {
            if let image = ImageStore.load(wall.imageFileName) {
                NavigationLink {
                    WallViewerView(wall: wall)
                } label: {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity)
                        .frame(maxHeight: 280)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            } else {
                Label("Wall image missing", systemImage: "photo.badge.exclamationmark")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var filterBar: some View {
        HStack {
            Menu {
                Button("All Grades") { gradeFilter = nil }
                ForEach(gradesPresent, id: \.self) { grade in
                    Button(grade) { gradeFilter = grade }
                }
            } label: {
                filterChip(gradeFilter ?? "Grade", active: gradeFilter != nil)
            }
            Menu {
                Button("All Setters") { setterFilter = nil }
                ForEach(settersPresent, id: \.self) { setter in
                    Button(setter) { setterFilter = setter }
                }
            } label: {
                filterChip(setterFilter ?? "Setter", active: setterFilter != nil)
            }
            Spacer()
        }
        .buttonStyle(.plain)
    }

    private func filterChip(_ label: String, active: Bool) -> some View {
        HStack(spacing: 4) {
            Text(label)
            Image(systemName: "chevron.down").font(.caption2)
        }
        .font(.subheadline)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule().fill(active ? Color.accentColor.opacity(0.2) : Color(uiColor: .secondarySystemBackground)))
    }

    private func export(named fileName: String, _ produce: () throws -> Data) {
        do {
            exportFileName = fileName
            exportDocument = JSONDocument(data: try produce())
        } catch {
            message = "Export failed: \(error.localizedDescription)"
        }
    }

    private func importRoutes(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            let outcome = try ExportService.importRoutes(data, into: wall, context: modelContext)
            if outcome.skipped > 0 {
                message = "Imported \(outcome.imported) routes. Skipped \(outcome.skipped) whose holds don't exist on this wall version."
            } else {
                message = "Imported \(outcome.imported) routes."
            }
        } catch {
            message = "Import failed: \(error.localizedDescription)"
        }
    }

    private func deleteWall() {
        do {
            try WallService(context: modelContext).delete(wall)
            dismiss()
        } catch {
            message = "Delete failed: \(error.localizedDescription)"
        }
    }
}

struct RouteRow: View {
    let route: Route

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(route.name)
                .font(.headline)
            HStack(spacing: 8) {
                GradeChip(grade: route.grade)
                if !route.setter.isEmpty {
                    Text(route.setter)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text("\(route.holds.count) holds")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                if route.feetType == .anyFeet {
                    FeetFreeBadge()
                }
            }
        }
        .padding(.vertical, 2)
    }
}

/// Full-screen zoomable wall image with all detected holds marked.
struct WallViewerView: View {
    let wall: Wall

    @State private var showHolds = true

    var body: some View {
        Group {
            if let image = ImageStore.load(wall.imageFileName) {
                ZoomableView {
                    WallCanvas(image: image) { size in
                        if showHolds {
                            HoldMarkersOverlay(holds: wall.holds, showUnmarkedHolds: true, canvasSize: size)
                        }
                    }
                }
                .clipped()
            } else {
                ContentUnavailableView("Wall image missing", systemImage: "photo.badge.exclamationmark")
            }
        }
        .navigationTitle(wall.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Toggle("Holds", isOn: $showHolds)
            }
        }
    }
}
