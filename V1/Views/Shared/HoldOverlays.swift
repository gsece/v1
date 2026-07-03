import SwiftUI

/// How a hold participates in the route being displayed/edited.
struct RouteHoldMark {
    var usage: HoldUsage
    var isStart: Bool
    var isFinish: Bool
}

/// Draws hold highlights over the wall image. Marked holds get rings per the
/// DESIGN 2.4 visualization rules; unmarked holds can optionally show a faint
/// outline as a tap affordance.
struct HoldMarkersOverlay: View {
    let holds: [Hold]
    var marks: [UUID: RouteHoldMark] = [:]
    var showUnmarkedHolds = false
    var highlightedId: UUID?
    let canvasSize: CGSize

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(holds) { hold in
                let rect = hold.boundingBox.scaled(to: canvasSize)
                if let mark = marks[hold.id] {
                    HoldRings(mark: mark, rect: rect)
                } else if showUnmarkedHolds {
                    Ellipse()
                        .stroke(Color.white.opacity(0.35), lineWidth: 1)
                        .frame(width: rect.width + 6, height: rect.height + 6)
                        .position(x: rect.midX, y: rect.midY)
                }
                if highlightedId == hold.id {
                    Ellipse()
                        .stroke(Color.white, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                        .frame(width: rect.width + 26, height: rect.height + 26)
                        .position(x: rect.midX, y: rect.midY)
                }
            }
        }
    }
}

/// DESIGN 2.4: semi-transparent rings drawn just outside the hold's edge —
/// outline only, never a tint or fill, so the hold's real color and shape
/// stay fully visible. Start/finish rings stack outside the usage ring.
struct HoldRings: View {
    let mark: RouteHoldMark
    let rect: CGRect

    static let handColor = Color.cyan
    static let footColor = Color.yellow
    static let startColor = Color.green
    static let finishColor = Color.red

    var body: some View {
        ZStack {
            usageRings
            if mark.isStart {
                ring(color: Self.startColor, padding: 12)
            }
            if mark.isFinish {
                ring(color: Self.finishColor, padding: mark.isStart ? 19 : 12)
            }
        }
    }

    @ViewBuilder
    private var usageRings: some View {
        switch mark.usage {
        case .hand:
            ring(color: Self.handColor, padding: 4)
        case .foot:
            dashedRing(color: Self.footColor, padding: 4)
        case .handAndFoot:
            // Hand accent plus a dashed foot sub-indicator.
            ring(color: Self.handColor, padding: 4)
            dashedRing(color: Self.footColor, padding: 8)
        }
    }

    private func ring(color: Color, padding: CGFloat) -> some View {
        Ellipse()
            .stroke(color.opacity(0.85), lineWidth: 3)
            .frame(width: rect.width + padding * 2, height: rect.height + padding * 2)
            .position(x: rect.midX, y: rect.midY)
    }

    private func dashedRing(color: Color, padding: CGFloat) -> some View {
        Ellipse()
            .stroke(color.opacity(0.9), style: StrokeStyle(lineWidth: 2.5, dash: [6, 5]))
            .frame(width: rect.width + padding * 2, height: rect.height + padding * 2)
            .position(x: rect.midX, y: rect.midY)
    }
}

/// Badge shown when a route allows any feet (DESIGN 2.4).
struct FeetFreeBadge: View {
    var body: some View {
        Text("FEET FREE")
            .font(.caption2.bold())
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color.orange.opacity(0.2)))
            .foregroundStyle(.orange)
    }
}

struct RouteLegend: View {
    let feetType: FeetType
    var usagesPresent: Set<HoldUsage> = []

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                legendItem(color: HoldRings.startColor, label: "Start")
                legendItem(color: HoldRings.finishColor, label: "Finish")
                legendItem(color: HoldRings.handColor, label: "Hand")
                if feetType == .specific {
                    legendItem(color: HoldRings.footColor, label: "Foot", dashed: true)
                }
                if usagesPresent.contains(.handAndFoot) {
                    HStack(spacing: 4) {
                        ZStack {
                            Circle().stroke(HoldRings.handColor, lineWidth: 2).frame(width: 14, height: 14)
                            Circle()
                                .stroke(HoldRings.footColor, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
                                .frame(width: 20, height: 20)
                        }
                        Text("Hand + Foot")
                    }
                }
                if feetType == .anyFeet {
                    FeetFreeBadge()
                }
            }
            .font(.caption)
            .padding(.vertical, 2)
        }
    }

    private func legendItem(color: Color, label: String, dashed: Bool = false) -> some View {
        HStack(spacing: 4) {
            if dashed {
                Circle()
                    .stroke(color, style: StrokeStyle(lineWidth: 2, dash: [3, 2]))
                    .frame(width: 14, height: 14)
            } else {
                Circle()
                    .stroke(color, lineWidth: 2)
                    .frame(width: 14, height: 14)
            }
            Text(label)
        }
    }
}

struct GradeChip: View {
    let grade: String

    var body: some View {
        Text(grade)
            .font(.subheadline.bold())
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(0.15)))
            .foregroundStyle(Color.accentColor)
    }
}
