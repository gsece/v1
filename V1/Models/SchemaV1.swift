import Foundation
import SwiftData
import CoreGraphics

/// Schema version 1 (DESIGN 2.3). Versioned from day one so the model can
/// evolve with a migration plan (DESIGN 5, Data migration).
enum SchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [Wall.self, Hold.self, Route.self, RouteHold.self]
    }

    /// A single scanned version of a spray wall. Re-scanning never mutates a
    /// wall in place: it archives this one and creates a new Wall with
    /// version + 1, so existing routes are never silently orphaned
    /// (DESIGN 2.1 Re-scan, 2.3).
    @Model
    final class Wall {
        var id: UUID = UUID()
        var name: String = ""
        var location: String?
        // File name of the perspective-corrected wall image in Application
        // Support (DESIGN 2.3 persistence note: image lives on disk, not
        // inline in the store). Stored as a name rather than an absolute URL
        // because the app container path changes between installs.
        var imageFileName: String = ""
        var version: Int = 1
        // Groups all versions of the same physical wall across re-scans so
        // archived versions can be listed together.
        var familyId: UUID = UUID()
        var isArchived: Bool = false
        var ownerId: UUID = LocalUser.id
        var createdAt: Date = Date()
        var updatedAt: Date = Date()

        @Relationship(deleteRule: .cascade, inverse: \Hold.wall)
        var holds: [Hold] = []

        @Relationship(deleteRule: .cascade, inverse: \Route.wall)
        var routes: [Route] = []

        init(
            name: String,
            location: String? = nil,
            imageFileName: String,
            version: Int = 1,
            familyId: UUID? = nil
        ) {
            let newId = UUID()
            self.id = newId
            self.name = name
            self.location = location
            self.imageFileName = imageFileName
            self.version = version
            self.familyId = familyId ?? newId
            self.isArchived = false
            self.ownerId = LocalUser.id
            self.createdAt = Date()
            self.updatedAt = Date()
        }
    }

    /// A detected hold on a wall. v1 stores the detection bounding box
    /// (segmentation/shape is deferred — DESIGN 2.3, `shape` not populated).
    @Model
    final class Hold {
        var id: UUID = UUID()
        var wall: Wall?
        // Normalized bounding box on the wall image (top-left origin, 0…1).
        var x: Double = 0
        var y: Double = 0
        var width: Double = 0
        var height: Double = 0
        // Dominant color — display only, never an identity key (DESIGN 2.2).
        var colorRed: Double = 0.5
        var colorGreen: Double = 0.5
        var colorBlue: Double = 0.5
        var colorName: String = "gray"
        var sizeRaw: String = HoldSizeCategory.medium.rawValue

        init(box: CGRect, color: HoldColor, size: HoldSizeCategory, id: UUID = UUID()) {
            self.id = id
            self.x = box.origin.x
            self.y = box.origin.y
            self.width = box.width
            self.height = box.height
            self.colorRed = color.red
            self.colorGreen = color.green
            self.colorBlue = color.blue
            self.colorName = color.name
            self.sizeRaw = size.rawValue
        }

        var boundingBox: CGRect { CGRect(x: x, y: y, width: width, height: height) }
        var position: CGPoint { CGPoint(x: x + width / 2, y: y + height / 2) }
        var color: HoldColor { HoldColor(red: colorRed, green: colorGreen, blue: colorBlue, name: colorName) }
        var size: HoldSizeCategory { HoldSizeCategory(rawValue: sizeRaw) ?? .medium }
    }

    @Model
    final class Route {
        var id: UUID = UUID()
        var name: String = ""
        var grade: String = "V0"
        var setter: String = ""
        var feetTypeRaw: String = FeetType.specific.rawValue
        var ownerId: UUID = LocalUser.id
        var createdAt: Date = Date()
        var updatedAt: Date = Date()
        var wall: Wall?

        @Relationship(deleteRule: .cascade, inverse: \RouteHold.route)
        var holds: [RouteHold] = []

        init(name: String, grade: String, setter: String, feetType: FeetType) {
            self.id = UUID()
            self.name = name
            self.grade = grade
            self.setter = setter
            self.feetTypeRaw = feetType.rawValue
            self.ownerId = LocalUser.id
            self.createdAt = Date()
            self.updatedAt = Date()
        }

        var feetType: FeetType {
            get { FeetType(rawValue: feetTypeRaw) ?? .specific }
            set { feetTypeRaw = newValue.rawValue }
        }

        var gradeIndex: Int { Grades.index(of: grade) }
    }

    /// usage and isStart/isFinish are independent dimensions (DESIGN 2.3):
    /// a hold can be hand+foot AND the start, and multiple holds may be
    /// flagged start/finish (matched-hand starts).
    @Model
    final class RouteHold {
        var holdId: UUID = UUID()
        var usageRaw: String = HoldUsage.hand.rawValue
        var isStart: Bool = false
        var isFinish: Bool = false
        var route: Route?

        init(holdId: UUID, usage: HoldUsage, isStart: Bool = false, isFinish: Bool = false) {
            self.holdId = holdId
            self.usageRaw = usage.rawValue
            self.isStart = isStart
            self.isFinish = isFinish
        }

        var usage: HoldUsage {
            get { HoldUsage(rawValue: usageRaw) ?? .hand }
            set { usageRaw = newValue.rawValue }
        }
    }
}

typealias Wall = SchemaV1.Wall
typealias Hold = SchemaV1.Hold
typealias Route = SchemaV1.Route
typealias RouteHold = SchemaV1.RouteHold

enum V1MigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}
