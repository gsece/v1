import Foundation
import SwiftUI

/// How a hold may be used within a route. Independent of start/finish flags —
/// a start hold is still a hand (or hand+foot) hold (DESIGN 2.3).
enum HoldUsage: String, Codable, CaseIterable, Identifiable {
    case hand
    case foot
    case handAndFoot

    var id: String { rawValue }

    var label: String {
        switch self {
        case .hand: "Hand"
        case .foot: "Foot"
        case .handAndFoot: "Hand + Foot"
        }
    }
}

enum FeetType: String, Codable, CaseIterable {
    case specific
    case anyFeet
}

enum HoldSizeCategory: String, Codable, CaseIterable {
    case small
    case medium
    case large
}

/// Detected dominant color of a hold. Display metadata only — lighting-dependent,
/// never a stable identity or matching key (DESIGN 2.2 note).
struct HoldColor: Codable, Hashable {
    var red: Double
    var green: Double
    var blue: Double
    var name: String

    var color: Color { Color(red: red, green: green, blue: blue) }

    static let unknown = HoldColor(red: 0.5, green: 0.5, blue: 0.5, name: "gray")
}

/// V-scale grades (DESIGN: grade is V-scale).
enum Grades {
    static let all: [String] = ["VB"] + (0...17).map { "V\($0)" }

    static func index(of grade: String) -> Int {
        all.firstIndex(of: grade) ?? 0
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
