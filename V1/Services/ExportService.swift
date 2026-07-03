import UIKit
import SwiftData

// Codable DTOs so route and wall data are exportable/importable as JSON from
// day one (DESIGN 2.5, 5 Export).

struct HoldDTO: Codable {
    var id: UUID
    var x: Double
    var y: Double
    var width: Double
    var height: Double
    var color: HoldColor
    var size: String
}

struct RouteHoldDTO: Codable {
    var holdId: UUID
    var usage: String
    var isStart: Bool
    var isFinish: Bool
}

struct RouteDTO: Codable {
    var id: UUID
    var wallId: UUID
    var name: String
    var grade: String
    var setter: String
    var feetType: String
    var holds: [RouteHoldDTO]
    var createdAt: Date
    var updatedAt: Date
}

struct WallDTO: Codable {
    var id: UUID
    var name: String
    var location: String?
    var version: Int
    var isArchived: Bool
    var createdAt: Date
    var updatedAt: Date
    var holds: [HoldDTO]
    var routes: [RouteDTO]
}

/// Wall + routes + image, self-contained for backup/sharing (DESIGN 5 Export).
struct WallBundleDTO: Codable {
    var formatVersion: Int
    var wall: WallDTO
    var imageJPEGBase64: String?
}

enum ExportError: LocalizedError {
    case invalidBundle

    var errorDescription: String? {
        switch self {
        case .invalidBundle: "The file is not a valid wall bundle."
        }
    }
}

enum ExportService {
    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    // MARK: - Export

    static func routeDTO(_ route: Route) -> RouteDTO {
        RouteDTO(
            id: route.id,
            wallId: route.wall?.id ?? UUID(),
            name: route.name,
            grade: route.grade,
            setter: route.setter,
            feetType: route.feetTypeRaw,
            holds: route.holds.map {
                RouteHoldDTO(holdId: $0.holdId, usage: $0.usageRaw, isStart: $0.isStart, isFinish: $0.isFinish)
            },
            createdAt: route.createdAt,
            updatedAt: route.updatedAt
        )
    }

    static func holdDTO(_ hold: Hold) -> HoldDTO {
        HoldDTO(id: hold.id, x: hold.x, y: hold.y, width: hold.width, height: hold.height, color: hold.color, size: hold.sizeRaw)
    }

    static func wallDTO(_ wall: Wall) -> WallDTO {
        WallDTO(
            id: wall.id,
            name: wall.name,
            location: wall.location,
            version: wall.version,
            isArchived: wall.isArchived,
            createdAt: wall.createdAt,
            updatedAt: wall.updatedAt,
            holds: wall.holds.map(holdDTO),
            routes: wall.routes.map(routeDTO)
        )
    }

    static func routesJSON(for wall: Wall) throws -> Data {
        try encoder.encode(wall.routes.map(routeDTO))
    }

    static func routeJSON(for route: Route) throws -> Data {
        try encoder.encode([routeDTO(route)])
    }

    static func wallBundleJSON(for wall: Wall) throws -> Data {
        let bundle = WallBundleDTO(
            formatVersion: 1,
            wall: wallDTO(wall),
            imageJPEGBase64: ImageStore.imageData(wall.imageFileName)?.base64EncodedString()
        )
        return try encoder.encode(bundle)
    }

    // MARK: - Import

    /// Imports a wall bundle as a new wall. All UUIDs are remapped so an
    /// import can never collide with existing local data.
    @MainActor
    @discardableResult
    static func importWallBundle(_ data: Data, context: ModelContext) throws -> Wall {
        let bundle = try decoder.decode(WallBundleDTO.self, from: data)
        guard let base64 = bundle.imageJPEGBase64,
              let imageData = Data(base64Encoded: base64),
              let image = UIImage(data: imageData) else {
            throw ExportError.invalidBundle
        }

        let fileName = try ImageStore.save(image)
        let dto = bundle.wall
        let wall = Wall(name: dto.name, location: dto.location, imageFileName: fileName, version: dto.version)
        context.insert(wall)

        var holdIdMap: [UUID: UUID] = [:]
        for holdDTO in dto.holds {
            let hold = Hold(
                box: CGRect(x: holdDTO.x, y: holdDTO.y, width: holdDTO.width, height: holdDTO.height),
                color: holdDTO.color,
                size: HoldSizeCategory(rawValue: holdDTO.size) ?? .medium
            )
            holdIdMap[holdDTO.id] = hold.id
            wall.holds.append(hold)
        }

        for routeDTO in dto.routes {
            guard routeDTO.holds.allSatisfy({ holdIdMap[$0.holdId] != nil }) else { continue }
            let route = Route(
                name: routeDTO.name,
                grade: routeDTO.grade,
                setter: routeDTO.setter,
                feetType: FeetType(rawValue: routeDTO.feetType) ?? .specific
            )
            route.createdAt = routeDTO.createdAt
            route.updatedAt = routeDTO.updatedAt
            wall.routes.append(route)
            route.holds = routeDTO.holds.map {
                RouteHold(
                    holdId: holdIdMap[$0.holdId]!,
                    usage: HoldUsage(rawValue: $0.usage) ?? .hand,
                    isStart: $0.isStart,
                    isFinish: $0.isFinish
                )
            }
        }

        try context.save()
        return wall
    }

    /// Imports routes JSON into an existing wall. Routes referencing holds
    /// that don't exist on this wall version are skipped, not guessed.
    @MainActor
    static func importRoutes(_ data: Data, into wall: Wall, context: ModelContext) throws -> (imported: Int, skipped: Int) {
        let dtos = try decoder.decode([RouteDTO].self, from: data)
        let holdIds = Set(wall.holds.map(\.id))
        var imported = 0
        var skipped = 0

        for dto in dtos {
            guard dto.holds.allSatisfy({ holdIds.contains($0.holdId) }) else {
                skipped += 1
                continue
            }
            let route = Route(
                name: dto.name,
                grade: dto.grade,
                setter: dto.setter,
                feetType: FeetType(rawValue: dto.feetType) ?? .specific
            )
            wall.routes.append(route)
            route.holds = dto.holds.map {
                RouteHold(
                    holdId: $0.holdId,
                    usage: HoldUsage(rawValue: $0.usage) ?? .hand,
                    isStart: $0.isStart,
                    isFinish: $0.isFinish
                )
            }
            imported += 1
        }

        try context.save()
        return (imported, skipped)
    }
}
