import SwiftUI
import UIKit
import MGGKit

/// Settings > Apple Watch: everything the Watch does, set here and synced to it (the Watch itself only has the voice
/// mute and auto swing quick toggles).
struct WatchSettingsView: View {
    @State private var bridge = WatchBridge.shared

    var body: some View {
        Form {
            Section {
                Picker("Ticker speed", selection: binding(\.tickerSpeed)) {
                    ForEach(TickerSpeed.allCases) { Text($0.label).tag($0) }
                }
                Toggle("Green view on the green", isOn: binding(\.autoGreenView))
            } header: {
                Text("Main screen")
            } footer: {
                Text("The ticker under your distance scrolls right to left: hole, shot and score, wind, front and back. Touch and hold it to pause. Medium keeps each item readable for about a second and a half (Slow: 2 seconds, Fast: 1); Off shows them standing still.")
            }

            Section {
                Toggle("Flash when you stop", isOn: binding(\.flashWhenStopped))
                Toggle("Auto-mark on next swing", isOn: binding(\.autoMarkOnNextSwing))
                Toggle("Flash only once per shot", isOn: binding(\.flashOncePerShot))
            } header: {
                Text("Shot button reminders")
            } footer: {
                Text("Flash: the golf ball button pulses with one tap on your wrist when you stop near your ball. Auto-mark: if you never tap it at your ball, your next swing's spot ends the last shot.")
            }

            Section {
                Toggle("Auto swing detection", isOn: binding(\.autoSwingDetection))
                Toggle("Sound check (beta)", isOn: binding(\.microphone))
            } header: {
                Text("Shots")
            } footer: {
                Text("Sound check listens for the club striking the ball on full swings, to tell real shots from practice swings and grade the strike. \(WatchPermission.microphone.promise ?? "")")
            }

            WatchPrivacySection(states: bridge.state.permissions)

            Section {
                Toggle("Voice", isOn: binding(\.voiceOn))
                if bridge.settings.voiceOn {
                    HStack {
                        Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                        Slider(value: binding(\.voiceVolume), in: 0.1...1)
                        Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Voice volume")
                    Toggle("Mute when wrist down", isOn: binding(\.muteWhenWristDown))
                }
            } header: {
                Text("Voice")
            } footer: {
                Text("Speaks through your AirPods when they're connected, otherwise the Watch speaker. Mute when wrist down: it only talks with your wrist raised or right after you tap, never during someone else's swing.")
            }

            Section {
                NavigationLink("Club distances") { ClubDistancesView() }
            } footer: {
                Text("Used for the club suggestion at your ball.")
            }
        }
        .navigationTitle("Apple Watch")
    }

    private func binding<T>(_ key: WritableKeyPath<WatchSettings, T>) -> Binding<T> {
        Binding(get: { bridge.settings[keyPath: key] }, set: { v in bridge.updateSettings { $0[keyPath: key] = v } })
    }
}

/// Privacy: the same plain words as the Watch's explainer screens, and what the golfer answered in each of Apple's
/// prompts on the Watch. A no shows as "Declined", with a button to the Settings app (the Watch's own settings for
/// these live in the Watch app on the iPhone and in Settings on the Watch).
struct WatchPrivacySection: View {
    let states: [String: PermissionState]

    var body: some View {
        Section {
            ForEach(WatchPermission.order) { p in
                let state = states[p.rawValue] ?? .notAsked
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Label(p.title, systemImage: p.systemImage).font(.body.weight(.semibold))
                        Spacer(minLength: 6)
                        Text(state.label)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(state == .declined ? .red : .secondary)
                    }
                    Text(p.what).font(.footnote).foregroundStyle(.secondary)
                    if let promise = p.promise { Text(promise).font(.footnote).foregroundStyle(.secondary) }
                    Text(p.ifNo).font(.footnote).foregroundStyle(.secondary)
                    if state == .declined {
                        Text("You said no on your watch. To turn it on, open Settings on your watch, then Privacy & Security.")
                            .font(.footnote.weight(.semibold))
                        Button("Open Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        }
                    }
                }
                .padding(.vertical, 2)
                .accessibilityElement(children: .combine)
            }
        } header: {
            Text("Privacy")
        } footer: {
            Text("Sound is checked on the watch and erased at once; it is never recorded, saved or sent, so it is not \"collected\" data. See the privacy policy on milesgrant.golf.")
        }
    }
}

/// Club distances: an editable table; turn off clubs you don't carry. Your average tracked distance shows as a hint
/// next to each club (it never changes the table by itself).
struct ClubDistancesView: View {
    @State private var bridge = WatchBridge.shared
    @Environment(AppModel.self) private var model
    @State private var confirmReset = false

    var body: some View {
        let averages = ClubDistances.averages(from: model.roundShots.values.flatMap { $0 } + bridge.state.shots.holes.values.flatMap { $0 })
        List {
            Section {
                ForEach(bridge.clubs.entries) { e in
                    HStack(spacing: 12) {
                        Toggle("", isOn: Binding(get: { e.enabled }, set: { on in bridge.updateClubs { $0.set(e.club, enabled: on) } }))
                            .labelsHidden()
                            .accessibilityLabel("\(e.club.spokenName) in the bag")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(e.club.label).font(.body.weight(.semibold))
                                .foregroundStyle(e.enabled ? .primary : .secondary)
                            if let a = averages[e.club] {
                                Text("You average \(a.yards) (\(a.count) shot\(a.count == 1 ? "" : "s"))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 4)
                        Stepper(value: Binding(get: { e.yards }, set: { y in bridge.updateClubs { $0.set(e.club, yards: y) } }),
                                in: 10...ClubDistances.maxYards, step: 5) {
                            Text("\(e.yards) yd").monospacedDigit()
                                .foregroundStyle(e.enabled ? .primary : .secondary)
                        }
                        .fixedSize()
                        .accessibilityLabel("\(e.club.spokenName), \(e.yards) yards")
                    }
                    .accessibilityElement(children: .contain)
                }
            } footer: {
                if !averages.isEmpty {
                    Text("Averages come from shots tracked with a club picked. They're a hint only.")
                }
            }
            Section {
                Button("Reset to starting distances", role: .destructive) { confirmReset = true }
            }
        }
        .navigationTitle("Club distances")
        .confirmationDialog("Reset all club distances?", isPresented: $confirmReset) {
            Button("Reset", role: .destructive) { bridge.resetClubs() }
        }
    }
}
