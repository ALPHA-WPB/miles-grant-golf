import SwiftUI

/// Big picture tiles for More, Me and Admin (owner, list 4 items 10 and 11): a course photo tinted per tile, a large
/// symbol and label, and a thin white outline so each one stands apart from the green background.
struct MGTile: View {
    let title: String
    var subtitle: String? = nil
    let icon: String
    var tint: Color = MG.gold
    /// Which part of the course photo shows, so tiles side by side don't look the same.
    var photo: UnitPoint = .center
    var height: CGFloat = 128

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color.clear.overlay {
                Image("CourseBackground").resizable().scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: Alignment(horizontal: photo.x < 0.5 ? .leading : photo.x > 0.5 ? .trailing : .center,
                                                                                         vertical: photo.y < 0.5 ? .top : photo.y > 0.5 ? .bottom : .center))
            }
            .clipped()
            LinearGradient(colors: [tint.opacity(0.35), .black.opacity(0.78)], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: icon).font(.system(size: 34, weight: .bold)).foregroundStyle(tint)
                    .shadow(color: .black.opacity(0.5), radius: 3)
                Spacer(minLength: 0)
                Text(title).font(.system(size: 19, weight: .heavy)).foregroundStyle(.white)
                    .lineLimit(2).minimumScaleFactor(0.75)
                if let subtitle {
                    Text(subtitle).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
                }
            }
            .padding(14)
        }
        .frame(maxWidth: .infinity).frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(.white.opacity(0.9), lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// Two tiles per row.
struct TileGrid<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) { content }
    }
}

/// A big "‹ More" style back bar for screens opened from tiles (easier to hit than the small system back button).
struct TileBackBar: View {
    let title: String
    let back: String
    let action: () -> Void
    var body: some View {
        HStack(spacing: 10) {
            Button(action: action) {
                Label(back, systemImage: "chevron.left").font(.system(size: 17, weight: .bold)).foregroundStyle(MG.gold)
                    .padding(.horizontal, 12).frame(height: 40)
                    .overlay(Capsule().stroke(.white.opacity(0.7), lineWidth: 1))
            }
            .tapSound(.click)
            Text(title).font(.system(size: 20, weight: .heavy)).foregroundStyle(MG.cream).lineLimit(1)
            Spacer()
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }
}
