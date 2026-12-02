import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// A single route: the wall image with the route's holds ringed (see
/// `HoldRings`), plus grade, setter, and legend.
struct RouteDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    let route: Route

    @State private var showEditor = false
    @State private var confirmDelete = false
    @State private var exportDocument: JSONDocument?
    @State private var message: String?

    private var marks: [UUID: RouteHoldMark] {
        Dictionary(
            route.holds.map { ($0.holdId, RouteHoldMark(usage: $0.usage, isStart: $0.isStart, isFinish: $0.isFinish)) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            if let wall = route.wall, let image = ImageStore.load(wall.imageFileName) {
                ZoomableView {
                    WallCanvas(image: image) { size in
                        HoldMarkersOverlay(holds: wall.holds, marks: marks, canvasSize: size)
                    }
                }
                .clipped()
            } else {
                ContentUnavailableView("Wall image missing", systemImage: "photo.badge.exclamationmark")
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    GradeChip(grade: route.grade)
                    if !route.setter.isEmpty {
                        Text("Set by \(route.setter)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("\(route.holds.count) holds")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                RouteLegend(feetType: route.feetType, usagesPresent: Set(route.holds.map(\.usage)))
            }
            .padding()
            .background(.bar)
        }
        .navigationTitle(route.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if route.wall?.isArchived != true {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Edit") { showEditor = true }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Export Route JSON", systemImage: "square.and.arrow.up") {
                        exportRoute()
                    }
                    Divider()
                    Button("Delete Route", systemImage: "trash", role: .destructive) {
                        confirmDelete = true
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .sheet(isPresented: $showEditor) {
            if let wall = route.wall {
                RouteEditorView(wall: wall, existing: route)
            }
        }
        .confirmationDialog("Delete this route?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Route", role: .destructive) {
                deleteRoute()
            }
        }
        .fileExporter(
            isPresented: Binding(
                get: { exportDocument != nil },
                set: { if !$0 { exportDocument = nil } }
            ),
            document: exportDocument,
            contentType: .json,
            defaultFilename: "\(route.name)-route"
        ) { _ in }
        .alert("V1", isPresented: Binding(
            get: { message != nil },
            set: { if !$0 { message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
    }

    private func exportRoute() {
        do {
            exportDocument = JSONDocument(data: try ExportService.routeJSON(for: route))
        } catch {
            message = "Export failed: \(error.localizedDescription)"
        }
    }

    private func deleteRoute() {
        modelContext.delete(route)
        try? modelContext.save()
        dismiss()
    }
}
