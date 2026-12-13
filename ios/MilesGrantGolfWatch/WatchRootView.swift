import SwiftUI
import MGGKit

/// Four vertical pages (Digital Crown or a vertical swipe moves between them): Main, Scorecard, Map, Round.
/// Lightning shows over every page; the scoring card comes up over everything when a hole is finished.
struct WatchRootView: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            TabView(selection: $model.page) {
                MainPage().tag(WatchPage.main)
                ScorecardPage().tag(WatchPage.scorecard)
                MapPage().tag(WatchPage.map)
                RoundPage().tag(WatchPage.round)
            }
            .tabViewStyle(.verticalPage)
        }
        .overlay { LightningGlow(on: model.lightning.glowing).allowsHitTesting(false) }
        .overlay(alignment: .top) { ToastBanner() }
        .sheet(isPresented: Binding(get: { model.cardHole != nil }, set: { if !$0 { model.dismissCard() } })) {
            if let n = model.cardHole { HoleCardView(hole: n) }
        }
        .background(WatchTheme.background)
        .simultaneousGesture(TapGesture().onEnded { model.voice.noteInteraction() })
    }
}

/// Top corners on every page: the hole on the left (or a page title), lightning (or wind) on the right.
struct PageToolbar: ViewModifier {
    @Environment(WatchModel.self) private var model
    var leading: String?

    func body(content: Content) -> some View {
        content.toolbar {
            if let leading {
                ToolbarItem(placement: .topBarLeading) {
                    Text(leading)
                        .font(.system(.footnote, design: .rounded).weight(.semibold))
                        .foregroundStyle(WatchTheme.gold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            }
            if model.lightning.tier != .none {
                ToolbarItem(placement: .topBarTrailing) { LightningButton() }
            }
        }
    }
}

extension View {
    func pageToolbar(_ leading: String?) -> some View { modifier(PageToolbar(leading: leading)) }
}

/// Small bolt with miles and direction. Within 10 mi it's the button that dismisses the red glow.
struct LightningButton: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        Button {
            model.dismissLightningGlow()
        } label: {
            HStack(spacing: 2) {
                Image(systemName: "bolt.fill")
                Text(model.lightning.label ?? "")
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            .font(.system(.caption2, design: .rounded).weight(.bold))
            .foregroundStyle(model.lightning.tier == .within10 ? Color.black : WatchTheme.gold)
            .padding(.horizontal, 4)
            .background(model.lightning.tier == .within10 ? WatchTheme.warn : Color.clear, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Lightning \(model.lightning.label ?? ""). \(model.lightning.glowing ? "Tap to dismiss the glow." : "")")
    }
}

/// Lightning within 10 mi: a soft red glow pulsing slowly (about 2 s) round the screen edge, at low opacity.
/// Never takes touches and never covers the yardages (it only lives at the very edge).
struct LightningGlow: View {
    let on: Bool
    @State private var phase = false

    var body: some View {
        GeometryReader { geo in
            let r = min(geo.size.width, geo.size.height) * 0.24
            RoundedRectangle(cornerRadius: r, style: .continuous)
                .strokeBorder(
                    RadialGradient(colors: [Color.clear, WatchTheme.warn.opacity(0.85)],
                                   center: .center, startRadius: min(geo.size.width, geo.size.height) * 0.42,
                                   endRadius: max(geo.size.width, geo.size.height) * 0.62),
                    lineWidth: 14)
                .blur(radius: 6)
                .opacity(on ? (phase ? 0.55 : 0.18) : 0)
        }
        .ignoresSafeArea()
        .onAppear { animate() }
        .onChange(of: on) { _, _ in animate() }
        .accessibilityHidden(true)
    }

    private func animate() {
        phase = false
        guard on else { return }
        withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) { phase = true }
    }
}

/// The toast's compact Undo (an arrow, so the message keeps the room on small watches).
private struct UndoButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) { Image(systemName: "arrow.uturn.backward") }
            .buttonStyle(.bordered).controlSize(.mini).fixedSize()
            .accessibilityLabel("Undo")
    }
}

/// "Shot 2 marked · Undo", "Chip? ✓ / Undo", "Round started · Hole 1 · Undo".
struct ToastBanner: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        if let t = model.toast {
            VStack(spacing: 4) {
                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(t.text).font(.system(.footnote, design: .rounded).weight(.semibold))
                            .lineLimit(2).minimumScaleFactor(0.7)
                            .fixedSize(horizontal: false, vertical: true)
                        if let d = t.detail {
                            Text(d).font(.caption2).foregroundStyle(WatchTheme.dim).lineLimit(2).minimumScaleFactor(0.7)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                    switch t.kind {
                    case .shot(let id):
                        UndoButton { model.undoShot(id) }
                    case .pending(let id):
                        Button { model.confirmShot(id) } label: { Image(systemName: "checkmark") }
                            .buttonStyle(.bordered).controlSize(.mini).tint(WatchTheme.gold).fixedSize()
                            .accessibilityLabel("Confirm")
                        UndoButton { model.undoShot(id) }
                    case .roundStarted:
                        UndoButton { model.undoRoundStart() }
                    case .info:
                        EmptyView()
                    }
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            // A banner over the main page: past this size it would cover the yardage (it still grows to 2 lines).
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(WatchTheme.gold.opacity(0.5), lineWidth: 1))
            .padding(.horizontal, 6)
            .padding(.top, 26)
            .transition(.move(edge: .top).combined(with: .opacity))
            .animation(.snappy, value: t.id)
        }
    }
}
