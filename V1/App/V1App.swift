import SwiftUI
import SwiftData

@main
struct V1App: App {
    let container: ModelContainer

    init() {
        do {
            // Versioned schema + migration plan from day one (DESIGN 5, Data migration).
            let schema = Schema(versionedSchema: SchemaV1.self)
            let configuration = ModelConfiguration(schema: schema)
            container = try ModelContainer(
                for: schema,
                migrationPlan: V1MigrationPlan.self,
                configurations: [configuration]
            )
        } catch {
            fatalError("Failed to create model container: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            WallGalleryView()
        }
        .modelContainer(container)
    }
}
