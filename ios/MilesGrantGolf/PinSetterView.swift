import SwiftUI
import MapKit
import MGGKit

/// Admin: record where the cup is today (website PinSetter). Stand next to the cup while the phone averages GPS,
/// then drag the map under the flag to fine-tune, and save for everyone. Pins more than 45 yds from the green
/// are refused, as on the website.
struct PinSetterView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var samples: [Coordinate] = []
    @State private var camera: MapCameraPosition = .automatic
    @State private var center: Coordinate?
    @State private var saving = false
    @State private var problem: String?

    private var averaged: Coordinate? {
        guard samples.count >= 3 else { return nil }
        let n = Double(samples.count)
        return Coordinate(lat: samples.map(\.lat).reduce(0, +) / n, lng: samples.map(\.lng).reduce(0, +) / n)
    }

    var body: some View {
        let hole = model.hole
        NavigationStack {
            VStack(spacing: 12) {
                if averaged == nil {
                    Spacer()
                    ProgressView(value: Double(samples.count), total: 8).tint(MG.gold).padding(.horizontal, 40)
                    Text("Stand right next to the cup and hold still").font(.title3.bold()).foregroundStyle(MG.cream)
                        .multilineTextAlignment(.center)
                    Text("Averaging GPS… \(samples.count) of 8").foregroundStyle(MG.mist)
                    Spacer()
                } else {
                    ZStack {
                        Map(position: $camera)
                            .mapStyle(.imagery(elevation: .flat))
                            .onMapCameraChange(frequency: .continuous) { ctx in
                                center = Coordinate(lat: ctx.region.center.latitude, lng: ctx.region.center.longitude)
                            }
                        Image(systemName: "flag.fill").font(.system(size: 30)).foregroundStyle(.red)
                            .offset(x: 9, y: -15).allowsHitTesting(false)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    Text("Drag the map so the flag sits on the cup, then save.").foregroundStyle(MG.mist)
                    if let c = center, Geo.yards(c, hole.greenCenter ?? hole.green) > Course.maxPinOffsetYards {
                        Text("That's off the green — the app ignores pins more than 45 yds from it.").foregroundStyle(MG.red)
                            .multilineTextAlignment(.center)
                    }
                    if let problem { Text(problem).foregroundStyle(MG.red) }
                    Button(saving ? "Saving…" : "Save pin for Hole \(hole.number)") { save() }
                        .buttonStyle(MGGoldButtonStyle(size: 19))
                        .disabled(saving || center == nil)
                    Button("Measure again") { samples = []; center = nil }.buttonStyle(MGOutlineButtonStyle())
                }
            }
            .padding()
            .background(GrassBackground(scrim: 0.6).ignoresSafeArea())
            .navigationTitle("Set pin · Hole \(hole.number)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .task {
            while samples.count < 8 && !Task.isCancelled {
                if let c = model.location.coordinate, (model.location.accuracyMeters ?? 99) < 30 { samples.append(c) }
                try? await Task.sleep(for: .seconds(1))
            }
            if let a = averaged {
                center = a
                camera = .camera(MapCamera(centerCoordinate: a.cl, distance: 90,
                                           heading: Geo.bearing(model.hole.tee(model.tee).coordinate, model.hole.green), pitch: 0))
            }
        }
    }

    private func save() {
        guard let c = center else { return }
        saving = true
        problem = nil
        Task {
            do {
                let pins = try await model.api.setPin(hole: model.currentHole, at: c, accuracyMeters: model.location.accuracyMeters)
                model.course.apply(pins: pins)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                model.message = "Hole \(model.currentHole) pin saved for everyone"
                dismiss()
            } catch {
                problem = NetworkProblem(error).message
            }
            saving = false
        }
    }
}
