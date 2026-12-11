import SwiftUI
import AuthenticationServices
import MGGKit

/// First screen (website sign-in page): sign in with Google or Apple, or continue as a guest.
struct AuthScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.webAuthenticationSession) private var webAuth
    var onGuest: () -> Void
    var onHelp: () -> Void

    var body: some View {
        ZStack {
            // Fill behind everything without widening the layout (a bare scaledToFill image would push the
            // buttons and the Help pill off the screen edges).
            Color.clear
                .overlay { Image("CourseBackground").resizable().scaledToFill().opacity(0.35) }
                .clipped()
                .ignoresSafeArea()
            LinearGradient(colors: [MG.deep.opacity(0.6), MG.deep], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack(spacing: 16) {
                HStack {
                    Spacer()
                    Button(action: onHelp) { Text("? Help").font(.system(size: 15, weight: .bold)).foregroundStyle(MG.gold)
                        .padding(.horizontal, 14).padding(.vertical, 8).mgPanel(radius: 20, border: MG.gold) }
                        .buttonStyle(.plain)
                }
                Spacer()
                Text("Miles Grant").font(MG.title(46)).foregroundStyle(MG.cream)
                Text("Golf").font(MG.title(46)).foregroundStyle(MG.gold).padding(.top, -14)
                Text("THE UNOFFICIAL GOLF COMPANION APP").font(.system(size: 13, weight: .bold)).tracking(1.4).foregroundStyle(MG.gold)
                Spacer()
                VStack(spacing: 12) {
                    Text("Sign in or create a free account").font(.system(size: 18, weight: .bold)).foregroundStyle(MG.cream)
                    Button { signIn("google") } label: { Label("Google", systemImage: "g.circle.fill") }
                        .buttonStyle(MGGoldButtonStyle(size: 19))
                    Button { signIn("apple") } label: { Label("Apple", systemImage: "apple.logo") }
                        .buttonStyle(MGGoldButtonStyle(size: 19))
                    Button(action: onGuest) { Text("⛳ Continue as Guest") }.buttonStyle(MGOutlineButtonStyle(color: MG.cream))
                    (Text("Guest: ").bold() + Text("play free — nothing is saved.")).font(.system(size: 14)).foregroundStyle(MG.mist)
                    (Text("Free account: ").bold() + Text("saves your rounds and puts you on the club leaderboard."))
                        .font(.system(size: 14)).foregroundStyle(MG.mist).multilineTextAlignment(.center)
                }
                .padding(18)
                .mgPanel(radius: 22)
                Text("Unofficial app. Not affiliated with Miles Grant Country Club.").font(.system(size: 12)).foregroundStyle(MG.muted)
                    .multilineTextAlignment(.center)
            }
            .padding(20)
        }
    }

    private func signIn(_ provider: String) {
        Task {
            do {
                let url = try await webAuth.authenticate(using: model.api.signInURL(provider: provider),
                                                         callback: .customScheme(APIClient.callbackScheme),
                                                         preferredBrowserSession: .shared, additionalHeaderFields: [:])
                await model.signedIn(callback: url)
            } catch let e as ASWebAuthenticationSessionError where e.code == .canceledLogin {
            } catch {
                model.message = NetworkProblem(error).message
            }
        }
    }
}

/// "How it works" (website guide), shown once on first launch and from every Help button.
struct HelpScreen: View {
    var onClose: () -> Void
    private let sections: [(String, String)] = [
        ("⛳ Yards to the pin", "The To pin box shows how far you are from today's pin, with the front (F) and back (B) of the green. It updates as you walk."),
        ("🎬 3D fly-over", "Each hole opens in 3D with a fly-over. Slide the bar on the left to fly along the hole, use the arrow pad to look around, and tap FLY to replay. SAT shows the satellite photo."),
        ("📏 Rangefinder", "Press and hold anywhere on the hole to see how far it is from you, and from there to the pin."),
        ("🏌️ Measure a shot", "Tap the gold ball before you swing, then again at your ball. You'll see and hear how far it went and what's left."),
        ("🧭 Next hole", "Walk onto the next tee and the app asks \"Moving to Hole 6?\" Tap Yes. Or tap Change under the hole number."),
        ("⚡ Weather & lightning", "Tap Temp, Wind or Rain for the forecast; Radar shows rain on the map. If lightning strikes within 20 miles, a yellow banner warns you and shows when it's all clear."),
        ("📋 Score & your tee", "Tap Keep score to track a round. Pick Blue, White or Red tees on the Me tab. A free account saves your rounds and puts you on the leaderboard; guests' rounds stay on the phone."),
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                HStack {
                    Text("How it works").font(MG.title(30)).foregroundStyle(MG.gold)
                    Spacer()
                    Button("Skip ›", action: onClose).font(.system(size: 15, weight: .heavy)).foregroundStyle(MG.gold)
                        .padding(.horizontal, 16).padding(.vertical, 9)
                        .background(MG.gold.opacity(0.12), in: Capsule()).overlay(Capsule().stroke(MG.gold))
                }
                .padding(.bottom, 6)
                ForEach(sections, id: \.0) { s in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(s.0).font(.system(size: 19, weight: .heavy)).foregroundStyle(MG.gold)
                        Text(s.1).font(.system(size: 17)).foregroundStyle(MG.cream)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(MG.gold.opacity(0.3)))
                }
                Text("Tap ? Help at the top right to see this again. Unofficial app, not affiliated with Miles Grant Country Club. Made free by a member, for members.")
                    .font(.system(size: 13)).foregroundStyle(MG.mist).multilineTextAlignment(.center).padding(.top, 8)
                Button("Got it", action: onClose).buttonStyle(MGGoldButtonStyle(size: 24)).padding(.top, 8)
            }
            .padding(18)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .background(Color(red: 0.024, green: 0.078, blue: 0.047).ignoresSafeArea())
    }
}
