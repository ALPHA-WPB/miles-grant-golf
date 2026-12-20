import SwiftUI
import MGGKit

/// A hole's shots tracked by the Watch, as a row of small chips ("1 Driver 245"). On the scorecard each
/// chip opens a club menu; in the round summary the row is read-only.
struct ShotStripView: View {
    let shots: [TrackedShot]
    /// Nil for a read-only row.
    var onPick: ((TrackedShot, Club?) -> Void)?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Array(shots.enumerated()), id: \.element.id) { i, shot in
                    if let onPick {
                        Menu {
                            Picker("Club for shot \(i + 1)", selection: Binding(get: { shot.club }, set: { onPick(shot, $0) })) {
                                Text("No club").tag(Club?.none)
                                ForEach(Club.allCases) { c in Text(c.label).tag(Club?.some(c)) }
                            }
                        } label: {
                            chip(i + 1, shot, editable: true)
                        }
                        .tint(.primary)   // keep the chip's own colours (gold only for "Club" not picked)
                        .accessibilityHint("Pick a club")
                    } else {
                        chip(i + 1, shot, editable: false)
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func chip(_ n: Int, _ shot: TrackedShot, editable: Bool) -> some View {
        HStack(spacing: 4) {
            Text("\(n)").font(.caption2.bold()).foregroundStyle(.secondary)
            if shot.kind == .putt, shot.club == nil || shot.club == .putter {
                Image(systemName: "flag.fill").font(.caption2).foregroundStyle(.secondary)
            }
            Text(shot.club?.label ?? (editable ? "Club" : shot.kind == .putt ? "Putt" : "Shot"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(shot.club == nil && editable ? Color.mgGold : Color.primary)
            if let y = shot.yards { Text("\(y)").font(.caption).monospacedDigit().foregroundStyle(.secondary) }
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(Color.secondary.opacity(0.15), in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label(n, shot))
    }

    private func label(_ n: Int, _ shot: TrackedShot) -> String {
        var parts = ["Shot \(n)"]
        if shot.kind == .putt { parts.append("putt") }
        parts.append(shot.club.map(\.spokenName) ?? "no club")
        if let y = shot.yards { parts.append(DistanceText.spoken(y)) }
        return parts.joined(separator: ", ")
    }
}
