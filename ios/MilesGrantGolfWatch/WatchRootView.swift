import SwiftUI
import MGGKit

/// Four pages: Main, Scorecard, Map, Round. Every page is reached by tapping a labeled button (the Digital Crown and
/// vertical swipes still work, as shortcuts only), and every page opened from a button has a big Back button. Any page
/// but the main one returns to it after 8 seconds with no touch. Lightning shows over every page; the scoring card comes
/// up over everything when a hole is finished; the permission explainers come up before Apple's prompts.
struct WatchRootView: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            TabView(selection: $model.page) {
                MainPage().grassPage().tag(WatchPage.main)
                ScorecardPage().grassPage().tag(WatchPage.scorecard)
                MapPage().grassPage().tag(WatchPage.map)
                RoundPage().grassPage().tag(WatchPage.round)
            }
            .tabViewStyle(.verticalPage)
        }
        .overlay { LightningGlow(on: model.lightning.glowing).allowsHitTesting(false) }
        .overlay(alignment: .top) { ToastBanner() }
        .sheet(isPresented: Binding(get: { model.cardHole != nil }, set: { if !$0 { model.dismissCard() } })) {
            if let n = model.cardHole {
                HoleCardView(hole: n).grassPage()
                    .simultaneousGesture(TapGesture().onEnded { model.touch() })
                    .simultaneousGesture(DragGesture(minimumDistance: 8).onChanged { _ in model.touch() })
            }
        }
        .fullScreenCover(item: $model.permissionScreen) { p in
            PermissionExplainer(permission: p).grassPage().interactiveDismissDisabled()
        }
        .background { GrassBackground() }
        // Any tap or swipe restarts the 8-second return (the Crown is counted where it's used).
        .simultaneousGesture(TapGesture().onEnded { model.touch(); model.voice.noteInteraction() })
        .simultaneousGesture(DragGesture(minimumDistance: 8).onChanged { _ in model.touch() })
    }
}

extension View {
    /// Grass behind the page, edge to edge.
    func grassPage() -> some View { containerBackground(for: .tabView) { GrassBackground() }.background { GrassBackground() } }
}

/// Top corners on every page: the hole on the left (or a page title), lightning on the right. On glass.
struct PageToolbar: ViewModifier {
    @Environment(WatchModel.self) private var model
    var leading: String?

    func body(content: Content) -> some View {
        content.toolbar {
            if let leading {
                ToolbarItem(placement: .topBarLeading) {
                    Text(leading)
                        .font(.system(.footnote, design: .rounded).weight(.bold))
                        .foregroundStyle(WatchTheme.gold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .glassCapsule(h: 7, v: 2)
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
            .font(.system(.caption2, design: .rounded).weight(.heavy))
            .foregroundStyle(model.lightning.tier == .within10 ? Color.black : WatchTheme.gold)
            .padding(.horizontal, 5).padding(.vertical, 2)
            .background(model.lightning.tier == .within10 ? AnyShapeStyle(WatchTheme.warn) : AnyShapeStyle(Color.black.opacity(WatchPalette.bubbleTint)),
                        in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(WatchPalette.bubbleEdge)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Lightning \(model.lightning.label ?? ""). \(model.lightning.glowing ? "Tap to dismiss the glow." : "")")
    }
}

/// Lightning within 10 mi: a red glow pulsing slowly (about 2 s) round the screen edge. Stronger than over a dark
/// background so it stands out over the green grass. Never takes touches and never covers the yardages (it only lives
/// at the very edge).
struct LightningGlow: View {
    let on: Bool
    @State private var phase = false

    var body: some View {
        GeometryReader { geo in
            let r = min(geo.size.width, geo.size.height) * 0.24
            ZStack {
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .strokeBorder(
                        RadialGradient(colors: [Color.clear, WatchTheme.warn],
                                       center: .center, startRadius: min(geo.size.width, geo.size.height) * 0.40,
                                       endRadius: max(geo.size.width, geo.size.height) * 0.60),
                        lineWidth: 20)
                    .blur(radius: 7)
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .strokeBorder(WatchTheme.warn, lineWidth: 5)
                    .blur(radius: 2)
            }
            .opacity(on ? (phase ? 1.0 : 0.45) : 0)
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

/// The toast's Undo (an arrow and the word).
private struct UndoButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Label("Undo", systemImage: "arrow.uturn.backward").labelStyle(.iconOnly)
                .font(.system(size: 16, weight: .bold))
                .frame(minWidth: WatchTheme.minTap, minHeight: 36)
                .background(Color.white.opacity(0.16), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Undo")
    }
}

/// "Shot 2 marked · Undo", "Chip? ✓ / Undo", "Round started · Hole 1 · Undo", "Hole 7: 5 saved".
struct ToastBanner: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        if let t = model.toast {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(t.text).font(.system(.footnote, design: .rounded).weight(.bold)).foregroundStyle(.white)
                        .lineLimit(2).minimumScaleFactor(0.7)
                        .fixedSize(horizontal: false, vertical: true)
                    if let d = t.detail {
                        Text(d).font(.caption2.weight(.semibold)).foregroundStyle(WatchTheme.dim).lineLimit(2).minimumScaleFactor(0.7)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
                switch t.kind {
                case .shot(let id):
                    UndoButton { model.undoShot(id) }
                case .pending(let id):
                    Button { model.confirmShot(id) } label: {
                        Image(systemName: "checkmark").font(.system(size: 16, weight: .bold)).foregroundStyle(.black)
                            .frame(minWidth: WatchTheme.minTap, minHeight: 36)
                            .background(WatchTheme.gold, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Confirm")
                    UndoButton { model.undoShot(id) }
                case .roundStarted:
                    UndoButton { model.undoRoundStart() }
                case .info:
                    EmptyView()
                }
            }
            // A banner over the main page: past this size it would cover the yardage (it still grows to 2 lines).
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .glassPanel(radius: 14, padding: 7)
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(WatchTheme.gold.opacity(0.6), lineWidth: 1))
            .padding(.horizontal, 6)
            .padding(.top, 26)
            .transition(.move(edge: .top).combined(with: .opacity))
            .animation(.snappy, value: t.id)
        }
    }
}

/// Before each of Apple's permission prompts, the first time a round starts (A12): large plain words and one button,
/// "Continue", that always goes straight on to Apple's prompt. No way to skip it; the golfer answers in Apple's
/// prompt. Exempt from the 8-second return.
struct PermissionExplainer: View {
    @Environment(WatchModel.self) private var model
    let permission: WatchPermission

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: permission.systemImage).foregroundStyle(WatchTheme.gold)
                    Text(permission.title).foregroundStyle(WatchTheme.gold)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.system(.headline, design: .rounded).weight(.heavy))
                Text(permission.what)
                    .font(.system(.body, design: .rounded).weight(.semibold))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                if let promise = permission.promise {
                    Text(promise)
                        .font(.system(.body, design: .rounded).weight(.semibold))
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(permission.ifNo)
                    .font(.system(.footnote, design: .rounded).weight(.semibold))
                    .foregroundStyle(WatchTheme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .glassPanel(radius: 16, padding: 9)
            BottomButton(title: WatchPermission.buttonTitle) { model.permissionContinue() }
                .padding(.top, 4)
        }
        .scenePadding(.horizontal)
        .toolbar(.hidden, for: .navigationBar)
    }
}
