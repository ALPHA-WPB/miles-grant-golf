import SwiftUI
import MGGKit

/// Four pages: Main, Scorecard, Map, Round. Every page is reached by tapping a labeled button (the Digital Crown and
/// vertical swipes still work, as shortcuts only), and every page opened from a button has a big Back button. Any page
/// but the main one returns to it after 6 seconds with no touch. Lightning shows over every page; the scoring card comes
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
            .fullScreenCover(isPresented: $model.holePickerOpen) {
                // A cover isn't inside the TabView, so it gets the grass as a plain full-screen background.
                NavigationStack { HolePicker() }
                    .background { GrassBackground() }
                    .simultaneousGesture(TapGesture().onEnded { model.touch() })
                    .simultaneousGesture(DragGesture(minimumDistance: 8).onChanged { _ in model.touch() })
            }
        }
        .overlay { LightningGlow(on: model.lightning.glowing).allowsHitTesting(false) }
        .overlay { ToastBanner() }
        .sheet(isPresented: Binding(get: { model.cardHole != nil }, set: { if !$0 { model.dismissCard() } })) {
            if let n = model.cardHole {
                HoleCardView(hole: n).grassPage()
                    .simultaneousGesture(TapGesture().onEnded { model.touch() })
                    .simultaneousGesture(DragGesture(minimumDistance: 8).onChanged { _ in model.touch() })
            }
        }
        .fullScreenCover(item: $model.permissionScreen) { p in
            PermissionExplainer(permission: p).background { GrassBackground() }.interactiveDismissDisabled()
        }
        .background { GrassBackground() }
        // Any tap or swipe restarts the 6-second return (the Crown is counted where it's used).
        .simultaneousGesture(TapGesture().onEnded { model.touch(); model.voice.noteInteraction() })
        .simultaneousGesture(DragGesture(minimumDistance: 8).onChanged { _ in model.touch() })
    }
}

extension View {
    /// Grass behind the page, edge to edge.
    func grassPage() -> some View { containerBackground(for: .tabView) { GrassBackground() } }
}

/// Top corners on every page: the hole on the left (or a page title), lightning on the right. On glass.
struct PageToolbar: ViewModifier {
    @Environment(WatchModel.self) private var model
    var leading: String?
    /// When set, the top-left label is a button (a small chevron shows it can be tapped).
    var onTapLeading: (() -> Void)?

    func body(content: Content) -> some View {
        content.toolbar {
            if let leading {
                ToolbarItem(placement: .topBarLeading) {
                    if let onTapLeading {
                        Button(action: onTapLeading) {
                            HStack(spacing: 3) {
                                label(leading)
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 10, weight: .heavy))
                                    .foregroundStyle(WatchTheme.gold)
                            }
                            .glassCapsule(h: 7, v: 2)
                            // 44 pt tall to the finger, without making the label itself bigger.
                            .frame(minHeight: WatchTheme.minTap)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(leading). Choose a hole")
                    } else {
                        label(leading).glassCapsule(h: 7, v: 2)
                    }
                }
            }
            if model.lightning.tier != .none {
                ToolbarItem(placement: .topBarTrailing) { LightningButton() }
            }
        }
    }
}

extension View {
    func pageToolbar(_ leading: String?, onTapLeading: (() -> Void)? = nil) -> some View {
        modifier(PageToolbar(leading: leading, onTapLeading: onTapLeading))
    }
}

private func label(_ text: String) -> some View {
    Text(text)
        .font(.system(.footnote, design: .rounded).weight(.bold))
        .foregroundStyle(WatchTheme.gold)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
}

/// All 18 holes, opened by tapping "Hole N · Par N" on the main screen: big rows ("Hole 7 · Par 4 · 385 yd" from the
/// golfer's tee), the current hole highlighted and scrolled into view. Scroll with a finger or the Digital Crown; a
/// tap jumps to that hole (and tells the iPhone) and closes. Back closes without changing; so does the 6-second return.
struct HolePicker: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        let current = model.hole.number
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 6) {
                    BackButton { model.holePickerOpen = false }
                    ForEach(model.course.holes) { h in
                        row(h, current: h.number == current).id(h.number)
                    }
                    BackButton { model.holePickerOpen = false }
                }
                .scenePadding(.horizontal)
            }
            .onAppear { proxy.scrollTo(current, anchor: .center) }
            // Scrolling (finger or Crown) counts as a touch for the 6-second return.
            .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.y }) { _, _ in model.touch() }
        }
        .containerBackground(for: .navigation) { GrassBackground() }
        .pageToolbar("Choose a hole")
    }

    private func row(_ h: Hole, current: Bool) -> some View {
        Button {
            model.chooseHole(h.number)
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text("Hole \(h.number) · Par \(h.par)")
                    .font(.system(.headline, design: .rounded).weight(.heavy))
                    .foregroundStyle(current ? Color.black : WatchTheme.gold)
                Text("\(h.tee(model.tee).yards) yd\(current ? " · now" : "")")
                    .font(.system(.footnote, design: .rounded).weight(.bold))
                    .foregroundStyle(current ? Color.black : Color.white)
            }
            .lineLimit(1).minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity, minHeight: WatchTheme.minTap, alignment: .leading)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(current ? AnyShapeStyle(WatchTheme.gold) : AnyShapeStyle(Color.black.opacity(WatchPalette.bubbleTint)),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(current ? Color.white : Color.white.opacity(WatchPalette.bubbleEdge), lineWidth: current ? 2 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Hole \(h.number), par \(h.par), \(h.tee(model.tee).yards) yards\(current ? ", current hole" : "")")
    }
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
            // The word when it fits, else just the arrow (never a cut-off "Un…").
            ViewThatFits(in: .horizontal) {
                Label("Undo", systemImage: "arrow.uturn.backward").fixedSize()
                Image(systemName: "arrow.uturn.backward")
            }
                .font(.system(.body, design: .rounded).weight(.bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity, minHeight: WatchTheme.minTap)
                .background(Color.white.opacity(0.22), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Undo")
    }
}

/// Pop-ups ("Shot 2: swing away", "Waiting for GPS", "Chip? ✓ / Undo", "Hole 7: 5 saved"): big words on a solid black
/// card with a gold edge, in the middle of the screen, with everything behind it dimmed so it can't be missed or
/// misread in the sun. Tapping the dimmed part closes an information pop-up early.
struct ToastBanner: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        ZStack {
            if let t = model.toast {
                Color.black.opacity(0.72)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { if case .info = t.kind { model.toast = nil } }
                    .accessibilityHidden(true)
                    .transition(.opacity)
                card(t)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: model.toast?.id)
    }

    private func card(_ t: WatchModel.Toast) -> some View {
        VStack(spacing: 8) {
            Text(t.text)
                .font(.system(.title3, design: .rounded).weight(.heavy))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .lineLimit(3).minimumScaleFactor(0.6)
                .fixedSize(horizontal: false, vertical: true)
            if let d = t.detail {
                Text(d)
                    .font(.system(.body, design: .rounded).weight(.semibold))
                    .foregroundStyle(WatchTheme.gold)
                    .multilineTextAlignment(.center)
                    .lineLimit(3).minimumScaleFactor(0.6)
                    .fixedSize(horizontal: false, vertical: true)
            }
            switch t.kind {
            case .shot(let id):
                UndoButton { model.undoShot(id) }
            case .pending(let id):
                HStack(spacing: 8) {
                    Button { model.confirmShot(id) } label: {
                        Image(systemName: "checkmark").font(.system(size: 18, weight: .bold)).foregroundStyle(.black)
                            .frame(maxWidth: .infinity, minHeight: WatchTheme.minTap)
                            .background(WatchTheme.gold, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Confirm")
                    UndoButton { model.undoShot(id) }
                }
            case .roundStarted:
                UndoButton { model.undoRoundStart() }
            case .info:
                EmptyView()
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 10).padding(.vertical, 12)
        .background(Color.black, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(WatchTheme.gold, lineWidth: 2))
        // Huge text sizes: the card scrolls nothing, it shrinks its words instead.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .scenePadding(.horizontal)
        .accessibilityElement(children: .contain)
    }
}

/// Before each of Apple's permission prompts, the first time a round starts (A12): large plain words and one button,
/// "Continue", that always goes straight on to Apple's prompt. No way to skip it; the golfer answers in Apple's
/// prompt. Exempt from the 6-second return.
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
