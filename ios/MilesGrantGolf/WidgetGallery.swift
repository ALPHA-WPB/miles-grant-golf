#if DEBUG
import SwiftUI
import WidgetKit
import MGGKit

/// DEBUG only: every widget family in sample states at iPhone 13 Pro Max widget sizes, for screenshots without
/// adding widgets by hand. `-MGGWidgetGallery YES -MGGWidgetGalleryPage N`: 0 conditions (Home Screen),
/// 1 your round (Home Screen), 2 Lock Screen accessories.
struct WidgetGallery: View {
    private let page = UserDefaults.standard.integer(forKey: "MGGWidgetGalleryPage")
    private let now = Date.now

    private let small = CGSize(width: 170, height: 170)
    private let medium = CGSize(width: 364, height: 170)

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if page == 2 {
                LinearGradient(colors: [Color(red: 0.12, green: 0.22, blue: 0.35), Color(red: 0.05, green: 0.08, blue: 0.12)],
                               startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch page {
                    case 1: roundPage
                    case 2: lockPage
                    default: conditionsPage
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func label(_ s: String) -> some View {
        Text(s).font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
    }

    private func home<V: View>(_ size: CGSize, @ViewBuilder _ v: () -> V) -> some View {
        v()
            .padding(16)
            .frame(width: size.width, height: size.height)
            .background(WidgetPalette.background)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func conditions(_ c: WidgetConditions, round: WidgetRound? = nil, _ f: WidgetFamily) -> some View {
        ConditionsWidgetView(display: ConditionsDisplay(conditions: c, round: round, now: now), family: f)
    }

    private func roundView(_ content: RoundWidgetContent, _ f: WidgetFamily, signedIn: Bool = true) -> some View {
        RoundWidgetView(content: content, family: f, signedIn: signedIn, now: now)
    }

    @ViewBuilder private var conditionsPage: some View {
        label("Course conditions: clear · lightning (during a round, hole 7)")
        HStack(spacing: 24) {
            home(small) { conditions(WidgetSamples.clear(now: now), .systemSmall) }
            home(small) { conditions(WidgetSamples.lightning(now: now), round: WidgetSamples.round(now: now), .systemSmall) }
        }
        home(medium) { conditions(WidgetSamples.clear(now: now), .systemMedium) }
        home(medium) { conditions(WidgetSamples.lightning(now: now), round: WidgetSamples.round(now: now), .systemMedium) }
    }

    @ViewBuilder private var roundPage: some View {
        label("Your round: playing · last round · leaderboard · start")
        HStack(spacing: 24) {
            home(small) { roundView(.playing(WidgetSamples.round(now: now)), .systemSmall) }
            home(small) { roundView(.recap(last: WidgetSamples.last(now: now), spot: WidgetSamples.spot(now: now)), .systemSmall) }
        }
        HStack(spacing: 24) {
            home(small) { roundView(.recap(last: nil, spot: WidgetSamples.spot(now: now)), .systemSmall) }
            home(small) { roundView(.start(signedIn: false), .systemSmall, signedIn: false) }
        }
        home(medium) { roundView(.playing(WidgetSamples.round(now: now)), .systemMedium) }
        home(medium) { roundView(.recap(last: WidgetSamples.last(now: now), spot: WidgetSamples.spot(now: now)), .systemMedium) }
    }

    private func accessory<V: View>(_ f: WidgetFamily, @ViewBuilder _ v: () -> V) -> some View {
        let size: CGSize = switch f {
        case .accessoryCircular: CGSize(width: 76, height: 76)
        case .accessoryRectangular: CGSize(width: 172, height: 76)
        default: CGSize(width: 300, height: 26)
        }
        return v()
            .foregroundStyle(.white)
            .frame(width: size.width, height: size.height)
            .clipShape(f == .accessoryCircular ? AnyShape(Circle()) : AnyShape(Rectangle()))
            .overlay {
                if f != .accessoryCircular { Rectangle().stroke(.white.opacity(0.12), style: StrokeStyle(lineWidth: 0.5, dash: [3])) }
            }
    }

    @ViewBuilder private var lockPage: some View {
        let clear = WidgetSamples.clear(now: now), storm = WidgetSamples.lightning(now: now)
        let playing = RoundWidgetContent.playing(WidgetSamples.round(now: now))
        let recap = RoundWidgetContent.recap(last: WidgetSamples.last(now: now), spot: WidgetSamples.spot(now: now))
        label("Lock Screen: conditions")
        accessory(.accessoryInline) { conditions(clear, .accessoryInline) }
        accessory(.accessoryInline) { conditions(storm, .accessoryInline) }
        HStack(spacing: 14) {
            accessory(.accessoryCircular) { conditions(clear, .accessoryCircular) }
            accessory(.accessoryCircular) { conditions(storm, .accessoryCircular) }
        }
        HStack(spacing: 14) {
            accessory(.accessoryRectangular) { conditions(clear, round: WidgetSamples.round(now: now), .accessoryRectangular) }
            accessory(.accessoryRectangular) { conditions(storm, .accessoryRectangular) }
        }
        label("Lock Screen: your round")
        accessory(.accessoryInline) { roundView(playing, .accessoryInline) }
        accessory(.accessoryInline) { roundView(recap, .accessoryInline) }
        HStack(spacing: 14) {
            accessory(.accessoryCircular) { roundView(playing, .accessoryCircular) }
            accessory(.accessoryCircular) { roundView(recap, .accessoryCircular) }
            accessory(.accessoryCircular) { roundView(.start(signedIn: false), .accessoryCircular, signedIn: false) }
        }
        HStack(spacing: 14) {
            accessory(.accessoryRectangular) { roundView(playing, .accessoryRectangular) }
            accessory(.accessoryRectangular) { roundView(recap, .accessoryRectangular) }
        }
    }
}
#endif
