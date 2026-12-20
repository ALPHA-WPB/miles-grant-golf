import SwiftUI
import AuthenticationServices
import MGGKit

/// The opening screen (owner's design, 2026-12-12): the living course scene behind a stacked "MG / GOLF" logo,
/// Continue with Google / Apple / email, a Sound pill, a driver "ping" on open, the fountain and birds, and a ball
/// rattling into the cup on a sign-in tap (owner, list 4 item 2).
struct AuthScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.webAuthenticationSession) private var webAuth
    @AppStorage("soundOn") private var soundOn = true
    @State private var showTerms = false
    @State private var showContact = false
    @State private var showEmail = false
    @State private var appeared = false
    @State private var askSignIn = false
    var onHelp: () -> Void

    var body: some View {
        ZStack {
            Color.clear.overlay { OpeningSceneView() }.clipped().ignoresSafeArea()
            // Shade top and bottom so the logo and buttons read clearly over the photo.
            LinearGradient(stops: [.init(color: .black.opacity(0.45), location: 0), .init(color: .clear, location: 0.3),
                                   .init(color: .clear, location: 0.5), .init(color: .black.opacity(0.7), location: 1)],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea().allowsHitTesting(false)
            VStack(spacing: 14) {
                HStack(alignment: .top) {
                    // Top left: the QR code (owner, 2026-12-14). Signed out it explains that the code comes with an account.
                    GolfCodeButton { askSignIn = true }
                    Spacer(minLength: 8)
                    OpeningWeather()
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 8) {
                        pill("Help", icon: "questionmark.circle.fill", action: onHelp)
                        pill(soundOn ? "Sound on" : "Sound off", icon: soundOn ? "speaker.wave.2.fill" : "speaker.slash.fill") {
                            soundOn.toggle()
                            if soundOn { OpeningSound.play("ping"); OpeningSound.ambience(true) } else { OpeningSound.ambience(false) }
                        }
                        .accessibilityLabel(soundOn ? "Sound on. Tap to turn off" : "Sound off. Tap to turn on")
                    }
                }
                VStack(spacing: -8) {
                    Text("MG").font(.system(size: 84, weight: .black, design: .serif)).foregroundStyle(.white)
                    Text("GOLF").font(.system(size: 40, weight: .heavy, design: .serif)).tracking(14).foregroundStyle(MG.gold)
                        .offset(x: 7)   // tracking adds space after the last letter
                }
                .shadow(color: .black.opacity(0.55), radius: 8, y: 3)
                .padding(.top, 10)
                .opacity(appeared ? 1 : 0).offset(y: appeared ? 0 : -12)
                .accessibilityElement(children: .ignore).accessibilityLabel("MG Golf")
                Spacer()
                // Kept compact and low so the pond's fountain shows above it.
                VStack(spacing: 9) {
                    Button { signIn("google") } label: { Label("Continue with Google", systemImage: "g.circle.fill") }
                        .buttonStyle(OpeningButtonStyle(gold: true))
                    Button { signIn("apple") } label: { Label("Continue with Apple", systemImage: "apple.logo") }
                        .buttonStyle(OpeningButtonStyle(gold: true))
                    // No guest button from 1.0 (owner, change list 11): Apple, Google or email.
                    Button { OpeningSound.play("cup_rattle"); showEmail = true } label: { Label("Continue with email", systemImage: "envelope.fill") }
                        .buttonStyle(OpeningButtonStyle(gold: false))
                    if let bio = PasswordVault.biometryName, PasswordVault.savedEmail != nil {
                        Button { Task { await faceID() } } label: {
                            Label("Sign in with \(bio)", systemImage: bio == "Touch ID" ? "touchid" : "faceid")
                                .font(.system(size: 15, weight: .bold)).foregroundStyle(MG.gold)
                        }
                    }
                    (Text("By continuing you confirm you're 13 or older and agree to the ") + Text("Terms").underline().foregroundStyle(MG.gold) + Text("."))
                        .font(.system(size: 13)).foregroundStyle(MG.cream).multilineTextAlignment(.center)
                        .onTapGesture { showTerms = true }
                        .accessibilityAddTraits(.isButton).accessibilityHint("Opens Privacy and Terms")
                }
                .padding(14)
                .mgPanel(radius: 22, fill: MG.deep.opacity(0.72))
                VStack(spacing: 4) {
                    Text("Independent app. No affiliation with Miles Grant Country Club.").font(.system(size: 12)).foregroundStyle(MG.cream.opacity(0.85))
                    Button("Contact the creator") { showContact = true }.font(.system(size: 13, weight: .bold)).foregroundStyle(MG.gold)
                }
                .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 20).padding(.vertical, 8)
        }
        .sheet(isPresented: $showTerms) { PrivacyTermsView() }
        .alert("Your golf code", isPresented: $askSignIn) {
            Button("Sign in with Apple") { signIn("apple") }
            Button("Sign in with Google") { signIn("google") }
            Button("Email") { showEmail = true }
            Button("Not now", role: .cancel) {}
        } message: {
            Text("Your QR golf code comes with your account. Sign in, then tap the QR to show your code or scan a friend's.")
        }
        .sheet(isPresented: $showContact) { ContactView() }
        .sheet(isPresented: $showEmail) { EmailSignInView { showEmail = false } }
        .onAppear {
            withAnimation(.easeOut(duration: 0.9)) { appeared = true }
            OpeningSound.play("ping")
            OpeningSound.ambience(true)
        }
        .onDisappear { OpeningSound.ambience(false) }
        .task { await OpeningSound.birds() }
    }

    private func pill(_ text: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(text, systemImage: icon).font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                .padding(.horizontal, 12).frame(height: 36)
                .background(.black.opacity(0.35), in: Capsule())
                .overlay(Capsule().stroke(.white.opacity(0.3), lineWidth: 0.5))
        }
        .buttonStyle(.plain)
    }

    private func faceID() async {
        guard let c = await PasswordVault.read() else { return }
        OpeningSound.play("cup_rattle")
        do {
            _ = try await model.api.passwordLogin(email: c.email, password: c.password)
            await model.passwordSignedIn(email: c.email, password: c.password)
        } catch {
            model.message = (error as? APIError)?.message ?? NetworkProblem(error).message
        }
    }

    private func signIn(_ provider: String) {
        OpeningSound.play("cup_rattle")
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

/// Opening screen buttons: 48 pt tall, gold or glass.
struct OpeningButtonStyle: ButtonStyle {
    var gold: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: gold ? .heavy : .bold))
            .foregroundStyle(gold ? .black : MG.cream)
            .frame(maxWidth: .infinity).frame(height: 48)
            .background(gold ? AnyShapeStyle(MG.gold.opacity(configuration.isPressed ? 0.75 : 1)) : AnyShapeStyle(Color.black.opacity(0.35)),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(gold ? 0.35 : 0.4), lineWidth: 0.75))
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
        ("📋 Score & your tee", "Tap Keep score to track a round. Pick Blue, White or Red tees on the Me tab. Your free account saves your rounds and puts you on the leaderboard."),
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
                Text("Tap ? Help at the top right to see this again. Unofficial app, not affiliated with Miles Grant Country Club. Created by a member's son. Free for all members and guests.")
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

/// The first open each day, even when signed in (owner, list 4 item 1): the opening picture with who is signed in,
/// Continue, Sign out, and "Continue your last round" when one was paused or left part-played.
struct DailyOpeningScreen: View {
    @Environment(AppModel.self) private var model
    @AppStorage("soundOn") private var soundOn = true
    @AppStorage("guest") private var guest = false
    @State private var appeared = false
    @State private var showCode = false
    var onContinue: () -> Void

    var body: some View {
        ZStack {
            Color.clear.overlay { OpeningSceneView() }.clipped().ignoresSafeArea()
            LinearGradient(stops: [.init(color: .black.opacity(0.45), location: 0), .init(color: .clear, location: 0.3),
                                   .init(color: .clear, location: 0.5), .init(color: .black.opacity(0.7), location: 1)],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea().allowsHitTesting(false)
            VStack(spacing: 14) {
                HStack(alignment: .top) {
                    // Top left: the QR code (owner, 2026-12-14). It opens the big golf code with Scan a friend's code.
                    GolfCodeButton { showCode = true }
                    Spacer(minLength: 8)
                    OpeningWeather()
                    Spacer(minLength: 8)
                    Button {
                        soundOn.toggle()
                        if soundOn { OpeningSound.play("ping"); OpeningSound.ambience(true) } else { OpeningSound.ambience(false) }
                    } label: {
                        Label(soundOn ? "Sound on" : "Sound off", systemImage: soundOn ? "speaker.wave.2.fill" : "speaker.slash.fill")
                            .font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                            .padding(.horizontal, 12).frame(height: 36)
                            .background(.black.opacity(0.35), in: Capsule())
                            .overlay(Capsule().stroke(.white.opacity(0.3), lineWidth: 0.5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(soundOn ? "Sound on. Tap to turn off" : "Sound off. Tap to turn on")
                }
                VStack(spacing: -8) {
                    Text("MG").font(.system(size: 84, weight: .black, design: .serif)).foregroundStyle(.white)
                    Text("GOLF").font(.system(size: 40, weight: .heavy, design: .serif)).tracking(14).foregroundStyle(MG.gold).offset(x: 7)
                }
                .shadow(color: .black.opacity(0.55), radius: 8, y: 3)
                .padding(.top, 10)
                .opacity(appeared ? 1 : 0).offset(y: appeared ? 0 : -12)
                .accessibilityElement(children: .ignore).accessibilityLabel("MG Golf")
                Spacer()
                VStack(spacing: 10) {
                    VStack(spacing: 2) {
                        Text(signedInLine).font(.system(size: 17, weight: .bold)).foregroundStyle(MG.cream)
                        if let u = model.user, u.full_name?.isEmpty == false, !Self.isRelay(u.email) {
                            Text(u.email).font(.system(size: 14)).foregroundStyle(MG.cream.opacity(0.75))
                        }
                    }
                    .multilineTextAlignment(.center)
                    if let r = model.resumableRound {
                        Button {
                            OpeningSound.play("cup_rattle")
                            model.continueLastRound()
                            onContinue()
                        } label: {
                            VStack(spacing: 1) {
                                Label("Continue your last round", systemImage: "arrow.uturn.forward.circle.fill")
                                Text("\(r.holesScored) \(r.holesScored == 1 ? "hole" : "holes") scored · next is hole \(r.nextHole)")
                                    .font(.system(size: 13, weight: .semibold))
                            }
                        }
                        .buttonStyle(OpeningButtonStyle(gold: true))
                    }
                    Button { OpeningSound.play("cup_rattle"); onContinue() } label: { Label(model.resumableRound == nil ? "Continue" : "Continue to the app", systemImage: "arrow.right.circle.fill") }
                        .buttonStyle(OpeningButtonStyle(gold: model.resumableRound == nil))
                    Button {
                        Task { await model.signOut() }
                        guest = false
                        onContinue()
                    } label: { Text("Sign out") }
                        .font(.system(size: 15, weight: .bold)).foregroundStyle(MG.gold)
                }
                .padding(14)
                .mgPanel(radius: 22, fill: MG.deep.opacity(0.72))
                .padding(.bottom, 8)
            }
            .padding(.horizontal, 20).padding(.vertical, 8)
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.9)) { appeared = true }
            OpeningSound.play("ping")
            OpeningSound.ambience(true)
        }
        .onDisappear { OpeningSound.ambience(false) }
        .sheet(isPresented: $showCode) { NavigationStack { MyGolfCodeView(inSheet: true) } }
        .task { await OpeningSound.birds() }
    }

    private var signedInLine: String {
        if let u = model.user {
            let name = u.full_name?.trimmingCharacters(in: .whitespaces)
            return "Signed in as \(name?.isEmpty == false ? name! : u.email)"
        }
        return "Signed in"
    }

    /// Apple's Hide My Email addresses mean nothing to the golfer.
    static func isRelay(_ email: String) -> Bool { email.hasSuffix("privaterelay.appleid.com") }
}

/// The QR code button at the top left of the opening screens.
struct GolfCodeButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "qrcode").font(.system(size: 26, weight: .bold)).foregroundStyle(.black)
                .frame(width: 52, height: 52)
                .background(.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(MG.gold, lineWidth: 2))
                .shadow(color: .black.opacity(0.4), radius: 4, y: 2)
        }
        .tapSound(.click)
        .accessibilityLabel("My golf code")
        .accessibilityHint("Shows your QR code big, with Scan a friend's code underneath")
    }
}

/// Weather at the top of the opening screens, between the QR code and Help (owner, change list 11; the website's
/// opening screen shows the same): temperature and conditions, hours until the next rain and since the last.
/// Open-Meteo (free, no key, the Weather tab's source): the last 7 days and the next 3, hour by hour. Rain = 0.01 in
/// or more in an hour; rain is "expected" in an hour with that much forecast or a 50%+ chance.
struct OpeningWeather: View {
    struct Now: Equatable {
        var tempF: Int, code: Int, isDay: Bool
        var raining: Bool, next: Int?, last: Int?, pastHours: Int, aheadHours: Int
    }
    @State private var now: Now?

    static let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=27.147&longitude=-80.179"
        + "&current=temperature_2m,weather_code,is_day,precipitation&hourly=precipitation,precipitation_probability"
        + "&temperature_unit=fahrenheit&precipitation_unit=inch&timezone=America%2FNew_York&past_days=7&forecast_days=3")!

    static func decode(_ data: Data) -> Now? {
        struct Raw: Decodable {
            struct C: Decodable { var time: String; var temperature_2m: Double; var weather_code: Int?; var is_day: Int?; var precipitation: Double? }
            struct H: Decodable { var time: [String]; var precipitation: [Double?]; var precipitation_probability: [Int?] }
            var current: C; var hourly: H
        }
        guard let r = try? JSONDecoder().decode(Raw.self, from: data) else { return nil }
        let key = String(r.current.time.prefix(13)), h = r.hourly
        guard let i0 = h.time.firstIndex(where: { $0.prefix(13) == key }) else { return nil }
        var next: Int?, last: Int?
        for i in (i0 + 1)..<h.time.count where (h.precipitation[i] ?? 0) >= 0.01 || (h.precipitation_probability[i] ?? 0) >= 50 {
            next = i - i0; break
        }
        for i in stride(from: i0 - 1, through: 0, by: -1) where (h.precipitation[i] ?? 0) >= 0.01 {
            last = i0 - i; break
        }
        return Now(tempF: Int(r.current.temperature_2m.rounded()), code: r.current.weather_code ?? 3, isDay: (r.current.is_day ?? 1) == 1,
                   raining: (r.current.precipitation ?? 0) >= 0.01, next: next, last: last, pastHours: i0, aheadHours: h.time.count - 1 - i0)
    }

    private static func hrs(_ n: Int) -> String { "\(n) hr\(n == 1 ? "" : "s")" }
    static func nextText(_ n: Now) -> String {
        n.raining ? "Raining now" : n.next.map { "Rain in \(hrs($0))" } ?? "No rain next \(n.aheadHours) hrs"
    }
    static func lastText(_ n: Now) -> String? {
        n.raining ? nil : n.last.map { "Last rain \(hrs($0)) ago" } ?? "No rain last \(n.pastHours)+ hrs"
    }

    var body: some View {
        Group {
            if let n = now {
                HStack(spacing: 7) {
                    Image(systemName: CourseWeather.icon(code: n.code, day: n.isDay)).symbolRenderingMode(.multicolor)
                        .font(.system(size: 20))
                    VStack(alignment: .leading, spacing: 0) {
                        Text("\(n.tempF)° \(CourseWeather.words(code: n.code))").font(.system(size: 13, weight: .heavy))
                        Text(Self.nextText(n)).font(.system(size: 11, weight: .semibold)).foregroundStyle(MG.cream)
                        if let l = Self.lastText(n) {
                            Text(l).font(.system(size: 11, weight: .semibold)).foregroundStyle(MG.cream)
                        }
                    }
                    .lineLimit(1).minimumScaleFactor(0.75)
                }
                .foregroundStyle(.white)
                .padding(.leading, 9).padding(.trailing, 12).padding(.vertical, 5)
                .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(.white.opacity(0.3), lineWidth: 0.5))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(n.tempF) degrees, \(CourseWeather.words(code: n.code)). \(Self.nextText(n)). \(Self.lastText(n) ?? "")")
                .transition(.opacity)
            } else {
                Color.clear.frame(width: 1, height: 1)
            }
        }
        .task {
            guard now == nil, let (data, _) = try? await URLSession.shared.data(from: Self.url) else { return }
            withAnimation(.easeOut(duration: 0.4)) { now = Self.decode(data) }
        }
    }
}
