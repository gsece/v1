import UIKit
import SwiftData

@MainActor
struct WallService {
    let context: ModelContext

    @discardableResult
    func createWall(name: String, location: String?, image: UIImage, holds: [DetectedHold]) throws -> Wall {
        let fileName = try ImageStore.save(image)
        let wall = Wall(name: name, location: location, imageFileName: fileName)
        context.insert(wall)
        wall.holds = holds.map { Hold(box: $0.box, color: $0.color, size: $0.size, id: $0.id) }
        try context.save()
        return wall
    }

    /// Re-scan (decision D6): new holds get new UUIDs and are not matched to
    /// old ones, so instead of mutating in place this archives the existing
    /// wall version — image, holds, and routes intact — and creates a new
    /// Wall with version + 1. Routes are never silently orphaned.
    @discardableResult
    func rescan(of oldWall: Wall, name: String, location: String?, image: UIImage, holds: [DetectedHold]) throws -> Wall {
        let fileName = try ImageStore.save(image)
        let newWall = Wall(
            name: name,
            location: location,
            imageFileName: fileName,
            version: oldWall.version + 1,
            familyId: oldWall.familyId
        )
        context.insert(newWall)
        newWall.holds = holds.map { Hold(box: $0.box, color: $0.color, size: $0.size, id: $0.id) }
        oldWall.isArchived = true
        oldWall.updatedAt = Date()
        try context.save()
        return newWall
    }

    func delete(_ wall: Wall) throws {
        ImageStore.delete(wall.imageFileName)
        context.delete(wall)
        try context.save()
    }
}
