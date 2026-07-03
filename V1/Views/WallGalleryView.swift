import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// DESIGN 4.3 screen 1 — grid of saved walls with thumbnails, plus the
/// archived versions kept by re-scans (read-only, DESIGN 2.1/2.3).
struct WallGalleryView: View {
    @Environment(\.modelContext) private var modelContext

    @Query(filter: #Predicate<Wall> { $0.isArchived == false }, sort: \Wall.createdAt, order: .reverse)
    private var walls: [Wall]

    @Query(filter: #Predicate<Wall> { $0.isArchived == true }, sort: \Wall.updatedAt, order: .reverse)
    private var archivedWalls: [Wall]

    @State private var showAddWall = false
    @State private var showImporter = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                if walls.isEmpty && archivedWalls.isEmpty {
                    emptyState
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], spacing: 12) {
                        ForEach(walls) { wall in
                            NavigationLink(value: wall) {
                                WallCard(wall: wall)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)

                    if !archivedWalls.isEmpty {
                        archivedSection
                    }
                }
            }
            .navigationTitle("Walls")
            .navigationDestination(for: Wall.self) { wall in
                WallDetailView(wall: wall)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button("Import Wall Bundle…", systemImage: "square.and.arrow.down") {
                            showImporter = true
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAddWall = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add wall")
                }
            }
            .sheet(isPresented: $showAddWall) {
                AddWallFlowView()
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
                importBundle(result)
            }
            .alert("Import", isPresented: Binding(
                get: { message != nil },
                set: { if !$0 { message = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(message ?? "")
            }
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No walls yet", systemImage: "square.grid.3x3.topleft.filled")
        } description: {
            Text("Photograph your spray wall and V1 will map its holds so you can start setting routes.")
        } actions: {
            Button("Scan a Wall") { showAddWall = true }
                .buttonStyle(.borderedProminent)
        }
        .padding(.top, 80)
    }

    private var archivedSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Archived versions")
                .font(.headline)
                .padding(.horizontal)
            ForEach(archivedWalls) { wall in
                NavigationLink(value: wall) {
                    HStack {
                        Image(systemName: "archivebox")
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading) {
                            Text("\(wall.name) · v\(wall.version)")
                            Text("\(wall.routes.count) routes")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 16)
    }

    private func importBundle(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            let wall = try ExportService.importWallBundle(data, context: modelContext)
            message = "Imported “\(wall.name)” with \(wall.holds.count) holds and \(wall.routes.count) routes."
        } catch {
            message = "Import failed: \(error.localizedDescription)"
        }
    }
}

private struct WallCard: View {
    let wall: Wall

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Group {
                if let image = ImageStore.load(wall.imageFileName) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Rectangle()
                        .fill(Color(uiColor: .secondarySystemBackground))
                        .overlay(Image(systemName: "photo").foregroundStyle(.secondary))
                }
            }
            .frame(height: 130)
            .clipShape(RoundedRectangle(cornerRadius: 10))

            Text(wall.name)
                .font(.headline)
                .lineLimit(1)
            Text("\(wall.holds.count) holds · \(wall.routes.count) routes")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let location = wall.location {
                Text(location)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
    }
}
