import SwiftUI
import MGGKit

// MARK: Contact the creator

/// "Contact the creator": a message and an optional reply email, sent to the app's server (POST /api/contact),
/// which forwards it to the creator. No email address is in the app.
struct ContactView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var message = ""
    @State private var reply = ""
    @State private var sending = false
    @State private var sent = false
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                if sent {
                    Section {
                        Label("Thanks! Your message was sent.", systemImage: "checkmark.circle.fill").foregroundStyle(MG.player)
                            .font(.system(size: 18, weight: .bold))
                    }
                } else {
                    Section {
                        TextField("Your message", text: $message, axis: .vertical).lineLimit(5...12).listRowBackground(MG.panel.opacity(0.9))
                    } header: { Text("Message") } footer: { Text("Ideas, problems, a wrong pin or anything else. Up to 2000 characters.") }
                    Section {
                        TextField("Email (optional)", text: $reply).keyboardType(.emailAddress).textContentType(.emailAddress)
                            .textInputAutocapitalization(.never).autocorrectionDisabled().listRowBackground(MG.panel.opacity(0.9))
                    } header: { Text("Want a reply?") } footer: { Text("Only used to answer you.") }
                    if let problem { Section { Text(problem).foregroundStyle(MG.red) } }
                    Section {
                        Button { Task { await send() } } label: {
                            HStack { Spacer(); if sending { ProgressView() } else { Text("Send").bold() }; Spacer() }
                        }
                        .disabled(message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || sending)
                        .listRowBackground(MG.gold.opacity(message.isEmpty ? 0.25 : 0.9))
                        .foregroundStyle(.black)
                    }
                }
            }
            .mgList()
            .navigationTitle("Contact the creator").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(sent ? "Done" : "Cancel") { dismiss() } } }
        }
    }

    private func send() async {
        sending = true; problem = nil
        defer { sending = false }
        do {
            try await model.api.contact(message: message.trimmingCharacters(in: .whitespacesAndNewlines),
                                        replyTo: reply.trimmingCharacters(in: .whitespaces))
            sent = true
        } catch {
            problem = NetworkProblem(error).message
        }
    }
}

// MARK: Privacy & Terms

/// The website's Privacy Policy and Terms, word for word (src/components/PrivacyTerms.jsx SECTIONS).
struct PrivacyTermsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var contact = false
    static let sections: [(String, String)] = [
        ("Who we are and your agreement", "MG GOLF (the website at milesgrant.golf, the iPhone app and the Apple Watch app, together \"the app\") is a free, unofficial golf companion created by a club member's son (\"the creator\", \"we\", \"us\"). It is not affiliated with, endorsed by, sponsored by, or operated by Miles Grant Country Club, its owners, management or homeowners' associations.\n\nBy opening, signing in to, or using the app you agree to this Privacy Policy and these Terms. If you do not agree, do not use the app."),
        ("Your location", "The app uses your device's precise location to show distances on the course, measure shots, follow your round from hole to hole and show the weather where you are. In the iPhone app, location may keep running in the background while a round is on, so Lock Screen and Watch distances stay current; it stops when the round ends.\n\nIf you have an account and mark shots, the start and end points of those shots are saved with your round so you can see them in your history.\n\nUsage map: while a round is on, the app may send occasional GPS points from on the course (not from your home or anywhere else) so the creator can see which holes and spots are busiest. These points are stored without your name or email and are only ever shown combined with everyone else's, as an anonymous heat map. They are never used to follow or identify any person.\n\nYou can turn off location for the app at any time in your device's settings; distance features will then stop working."),
        ("What we collect", "Account holders: your name, email address, whether you are a club member or a guest (you choose this when you sign up and can change it), sign-in method, rounds, scores, putts, marked shots (and the club, if you turn club tracking on), handicap and statistics worked out from them, your notification choices, your friends list and your settings. Passwords are stored only as a secure one-way hash; we can never see your password. If you sign in with Google or Apple, they share only your name and email with us (Apple may give a private relay address).\n\nGuests: no name or email. The app sends anonymous play counts (a random number for the install, the hole, the time and the app version) so the creator knows how the app is used.\n\nUsage and device information: when you play and for how long, which holes and screens you use, which features you turn on, your app version, iPhone or Watch model and iOS version, and crash or error reports.\n\nPerformance and diagnostics (iPhone app): how smoothly the 3D course runs (frame rate), how much memory the app uses, how warm the phone gets (Apple's thermal level), crashes and freezes, how much battery a round uses, how accurate the GPS signal is on each hole, whether Low Power Mode is on during a round, your text size setting and whether you use Simple or Pro mode. None of this needs an extra permission and none of it includes your location history, contacts, photos or other apps. If you are signed in, it is linked to your account so the creator can fix problems on your phone, and it is deleted with your account; for guests it is stored without anything that identifies you. This helps us fix problems and improve the app.\n\nNotifications: if you allow them, the app stores a device token so it can send the alerts you choose (for example weather and lightning while you're playing).\n\nApple Health (Watch): if you allow it, a round can be saved as a golf workout in Apple Health on your own devices. Health data stays with Apple Health; we never receive, store, sell or use it for anything else.\n\nMessages and requests: messages you send with Contact the creator, and pin position requests (with the GPS reading taken at the cup), are saved so they can be read and acted on.\n\nOn your device only: your longest shots, sound and display choices, and similar settings."),
        ("How we use it", "Only to run the app: to show distances, scores, history, leaderboards and statistics; to let you compare with friends; to send the alerts you've asked for; to set pin positions; to answer your messages; to keep the app secure and prevent abuse; to understand how the app is used (busiest holes, busy times, sign-ups, the usage map) so it can be improved; and to meet legal obligations. We do not use your information for advertising or profiling, and we do not track you across other companies' apps or websites."),
        ("Who sees your information", "Other players see only your name and scores on the leaderboard, never your email. Friends you accept see your name and round statistics. The creator, as the app's administrator, can see account details, rounds, usage statistics, the anonymous usage map and messages, only to run, support and improve the app. We may disclose information if required by law, court order or to protect someone's safety, or to a successor if the app is ever transferred (this policy would continue to apply).\n\nIf ownership of the app is ever passed on to Miles Grant Country Club, whether as a gift or otherwise, your account information, including whether you are a member or a guest, may go with it so the club can keep running the app for its golfers. This policy would continue to apply, and we would tell you before it happened."),
        ("No selling, no ads", "We never sell, rent or trade your personal information, and we do not \"share\" it for cross-context behavioral advertising. There are no ads in the app."),
        ("Services that run the app", "These providers process data only to deliver their service to the app: Cloudflare (hosting, database, and privacy-first, cookie-free page-view counts); Apple (Sign in with Apple, push notifications, TestFlight and App Store, Apple Health on your device); Google (Sign in with Google, web fonts); Esri (map and satellite images); Open-Meteo, Tomorrow.io, RainViewer and NOAA (weather, radar and lightning). Like any internet service, they see basic technical details such as your IP address, but we do not send them your account details or your GPS track. Your information may be stored and processed in the United States or wherever these providers operate."),
        ("Cookies and storage", "The website uses one essential sign-in cookie and your browser's local storage to keep you signed in and remember your settings. We do not use advertising or tracking cookies. Browser \"Do Not Track\" signals are not needed because we do not track you."),
        ("How long we keep it", "Account data is kept while your account is open. When you delete your account, your personal information, rounds and shots are deleted within 30 days, except where we must keep something by law. Anonymous play counts and usage-map points contain nothing that identifies you and may be kept to show long-term trends. Sign-in sessions on a device stay active until you sign out or delete your account."),
        ("Security", "Data is sent over encrypted connections (HTTPS) and stored with access limited to the creator. Passwords are hashed. No system is perfectly secure, so we cannot guarantee absolute security; if a breach affecting your personal information occurs, we will notify you as the law requires."),
        ("Your choices and rights", "You can see your rounds and history in the app, change your notification and feature settings, turn off location or notifications in your device settings, and delete your account in the app (Me > Delete account) or by asking through Contact the creator. Depending on where you live (for example California, other U.S. states, the UK or the EU), you may have the right to access, correct, delete or get a copy of your personal information, to object to or restrict some uses, and not to be treated differently for using these rights. Ask through Contact the creator and we will respond within the time the law requires. Where EU or UK law applies, we rely on providing the service you asked for, our legitimate interest in running and improving a free app, and your consent (for location, notifications and Health), which you can withdraw at any time."),
        ("Children", "The app is not intended for children under 13, and we do not knowingly collect their information. If you believe a child under 13 has given us information, tell us through Contact the creator and we will delete it."),
        ("Distances, scores and pins are estimates", "GPS distances, plays-like numbers, slopes, pin positions, handicaps and statistics are estimates and can be off by several yards or more. They are for casual, recreational play only, not for official, handicap-posting or tournament use, and are not a substitute for the course's own markings and rules."),
        ("Weather and lightning alerts", "Weather, rain and lightning information comes from third-party sources and may be late, incomplete or wrong, and alerts may not arrive. Alerts are advisory only. Never rely on the app for your safety: leave the course and seek shelter at the first sound of thunder or sight of lightning, whatever the app shows."),
        ("Play safely and at your own risk", "Golf involves risks including flying balls, swinging clubs, carts, heat, sun, water hazards, wildlife and weather. You use the app and play at your own risk. Don't use the app while driving a golf cart, stay aware of other players, and follow the course's rules and staff."),
        ("Your account and acceptable use", "Keep your sign-in details private; you are responsible for activity on your account. Don't misuse the app: no false pin requests, abusive messages, impersonation, scraping, interfering with the service, or using it for anything unlawful. We may suspend or delete accounts that break these Terms, and we may change, pause or end the app or any feature at any time, without notice."),
        ("Content and ownership", "The app, its design, 3D course, code and content belong to the creator. You may use the app for your personal, non-commercial use. By sending messages, pin requests or other content, you allow us to use it to operate and improve the app. Course names and marks belong to their owners and are used only to identify the course."),
        ("Provided \"as is\"", "The app is free and provided \"as is\" and \"as available\", without warranties of any kind, express or implied, including accuracy, fitness for a particular purpose, availability and non-infringement."),
        ("Limitation of liability", "To the fullest extent the law allows, the creator is not liable for any indirect, incidental, special, consequential or punitive damages, or any loss, damage, or injury (including personal injury or property damage) related to your use of or reliance on the app. Our total liability for any claim is limited to US $10. Some places don't allow these limits, so they apply only as far as the law permits."),
        ("Indemnity", "You agree to defend and hold harmless the creator from claims, losses and costs (including reasonable legal fees) arising from your misuse of the app or your breach of these Terms."),
        ("Apple App Store terms", "If you got the app from Apple: these Terms are between you and the creator, not Apple. Apple is not responsible for the app, its content, maintenance, support, warranty, product claims or any third-party intellectual property claims. If the app fails any applicable warranty you may notify Apple, which may refund the purchase price (the app is free), and Apple has no other warranty obligation. You confirm you are not in a U.S.-embargoed country or on a U.S. restricted-party list. Apple and its subsidiaries are third-party beneficiaries of these Terms and may enforce them. Apple's standard licensed application end user license agreement also applies where these Terms are silent."),
        ("Law and disputes", "These Terms are governed by the laws of the State of Florida and the United States, without regard to conflict-of-law rules. Any dispute will be heard only in the state or federal courts serving Martin County, Florida, unless the law where you live gives you the right to bring it there. If any part of these Terms can't be enforced, the rest still applies. Not enforcing a part of these Terms is not a waiver of it."),
        ("Changes and contact", "We may update this Privacy Policy and these Terms from time to time; the date above shows the latest version, and important changes will be shown in the app. Continuing to use the app means you accept the current version. Questions, requests or privacy concerns: use Contact the creator below."),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    Text("MG GOLF · The unofficial golf companion app · Updated December 2026")
                        .font(.system(size: 14)).foregroundStyle(MG.mist).multilineTextAlignment(.center)
                    ForEach(Self.sections, id: \.0) { s in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(s.0).font(.system(size: 19, weight: .heavy)).foregroundStyle(MG.gold)
                            Text(s.1).font(.system(size: 16)).foregroundStyle(MG.cream)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14).mgPanel(radius: 14)
                    }
                    Button("Contact the creator") { contact = true }.font(.system(size: 17, weight: .bold)).foregroundStyle(MG.gold).padding(.top, 6)
                }
                .padding(14)
            }
            .background(GrassBackground(scrim: 0.65).ignoresSafeArea())
            .navigationTitle("Privacy & Terms").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.tint(MG.gold) } }
            .sheet(isPresented: $contact) { ContactView() }
        }
    }
}

// MARK: Glossary

struct GlossaryView: View {
    @State private var search = ""
    static let terms: [(String, String)] = [
        ("Ace", "A hole in one."),
        ("Address", "Your stance and club position just before you swing."),
        ("Albatross", "Three under par on a hole (a 2 on a par 5). Also called a double eagle."),
        ("Approach", "A shot hit toward the green, usually from the fairway."),
        ("Apron", "The short grass just around the green. Also called the fringe or collar."),
        ("Back nine", "Holes 10 to 18."),
        ("Birdie", "One under par on a hole."),
        ("Bogey", "One over par on a hole. Double bogey is two over, triple bogey three over."),
        ("Break", "How much a putt curves because of the slope of the green."),
        ("Bunker", "A hollow filled with sand. Also called a sand trap."),
        ("Carry", "How far the ball flies in the air before it lands."),
        ("Chip", "A short, low shot near the green that rolls most of the way."),
        ("Dogleg", "A hole that bends left or right."),
        ("Divot", "The piece of turf cut out by a swing. Replace it or fill it with sand."),
        ("Draw", "A shot that curves gently from right to left (for a right-handed golfer)."),
        ("Drive", "The first shot on a par 4 or par 5, usually with a driver."),
        ("Drop", "Letting a ball fall from knee height to put it back in play after relief or a penalty."),
        ("Eagle", "Two under par on a hole."),
        ("Fade", "A shot that curves gently from left to right (for a right-handed golfer)."),
        ("Fairway", "The short-mown grass between the tee and the green."),
        ("Flagstick", "The pole with the flag that marks the hole. Also called the pin."),
        ("Fore!", "The warning shout when your ball might hit someone."),
        ("Front nine", "Holes 1 to 9."),
        ("Gimme", "A short putt your playing partners agree you'd make, so you pick it up (casual play only)."),
        ("Green", "The very short grass around the hole where you putt."),
        ("Gross score", "Your actual number of strokes, before handicap."),
        ("Handicap index", "A number that shows a golfer's ability, used to make matches fair between players of different skill."),
        ("Hazard", "Old name for a penalty area, such as water."),
        ("Hole in one", "Getting the ball in the hole with your first shot."),
        ("Hook", "A shot that curves sharply right to left (for a right-handed golfer)."),
        ("Lie", "Where your ball is resting and how it sits."),
        ("Links", "A seaside course on sandy ground. Often used for any golf course."),
        ("Loft", "The angle of the club face; more loft sends the ball higher."),
        ("Mulligan", "A do-over shot in casual play. Not allowed by the Rules."),
        ("Net score", "Your gross score minus your handicap strokes."),
        ("Out of bounds (OB)", "Outside the course's boundary, usually marked by white stakes. Stroke and distance penalty."),
        ("Par", "The number of strokes a good golfer is expected to take on a hole or course."),
        ("Penalty area", "Water or other areas marked with red or yellow stakes or lines."),
        ("Pin high", "A ball level with the flagstick, neither short nor long."),
        ("Pitch", "A short, high shot that lands softly near the green."),
        ("Provisional ball", "A second ball played when your first might be lost or out of bounds, to save walking back."),
        ("Putt", "A stroke on the green, rolling the ball toward the hole."),
        ("Rough", "Longer grass beside the fairway and around the green."),
        ("Scramble", "A team format where everyone plays from the best shot each time."),
        ("Shank", "A miss hit off the club's hosel that shoots sharply sideways."),
        ("Slice", "A shot that curves sharply left to right (for a right-handed golfer)."),
        ("Stableford", "A scoring system that gives points per hole based on your score against par."),
        ("Stroke index", "The hole's handicap rank, 1 being the hardest; shows where handicap strokes are given."),
        ("Tee", "The peg the ball sits on, and the area where each hole starts."),
        ("Tee box", "The area with markers where you play your first shot on a hole."),
        ("Up and down", "Getting the ball in the hole in two shots from off the green."),
        ("Yardage", "The distance to a target, usually to the pin."),
    ]

    var body: some View {
        let list = search.isEmpty ? Self.terms : Self.terms.filter { $0.0.localizedCaseInsensitiveContains(search) || $0.1.localizedCaseInsensitiveContains(search) }
        List {
            ForEach(list, id: \.0) { t in
                VStack(alignment: .leading, spacing: 3) {
                    Text(t.0).font(.system(size: 17, weight: .heavy)).foregroundStyle(MG.gold)
                    Text(t.1).font(.system(size: 15)).foregroundStyle(MG.cream)
                }
                .listRowBackground(MG.panel.opacity(0.85))
            }
        }
        .searchable(text: $search, prompt: "Search golf words")
        .mgList()
        .navigationTitle("Golf glossary")
    }
}

// MARK: Rules

struct RulesView: View {
    static let rules: [(String, String)] = [
        ("Play the ball as it lies", "Hit the ball from where it stopped, and play the course as you find it. Don't improve your lie, stance or line by moving, bending or pressing things that are growing or fixed."),
        ("Loose things and movable obstructions", "You may remove loose natural things (leaves, twigs, stones) anywhere, but if your ball moves, put it back with a one-stroke penalty (no penalty on the green). Man-made movable things like rakes and cans can be moved anywhere."),
        ("Lost ball", "You have 3 minutes to look for your ball. If it isn't found, go back to where you last played and play again, adding one penalty stroke (stroke and distance). Hit a provisional ball first if you think it may be lost."),
        ("Out of bounds", "If your ball is outside the white stakes or boundary line, it's stroke and distance: one penalty stroke and play again from where you last played. Many local rules allow a drop near where it went out for two strokes in casual play."),
        ("Penalty areas (red and yellow)", "Play it as it lies with no penalty, or take relief for one stroke: go back on the line from the flag through where the ball crossed, or replay from where you last played. Red areas also let you drop within two club-lengths of where it crossed."),
        ("Unplayable ball", "Anywhere except a penalty area, you may call your ball unplayable for one stroke: drop within two club-lengths, back on the line from the flag, or replay from where you last played. In a bunker, the drops must stay in the bunker (or two strokes to drop back outside it)."),
        ("Free relief", "Take relief without penalty from abnormal course conditions (casual water, ground under repair, animal holes, cart paths and other immovable obstructions): drop within one club-length of the nearest point of complete relief, no nearer the hole."),
        ("Bunkers", "Don't touch the sand with your club right in front of or behind the ball, or on your practice swing. You may remove loose things, but if the ball moves it's a penalty. Rake the bunker when you leave."),
        ("On the green", "Mark and lift your ball, clean it and put it back. Fix ball marks and spike marks. You may leave the flagstick in when you putt. If a putt hits the flagstick, there's no penalty."),
        ("Wrong ball", "Playing a ball that isn't yours is a two-stroke penalty (loss of hole in match play). Mark your ball so you can tell it apart."),
        ("Dropping", "Drop from knee height inside the relief area. If it rolls out, drop again; if that rolls out too, place it where it first touched the ground."),
        ("Ready golf and pace", "In casual stroke play, play when you're ready and safe. Aim to play each stroke in 40 seconds or less, and keep up with the group ahead."),
        ("Etiquette", "Don't talk or move during someone's swing. Shout \"Fore!\" if your ball might hit someone. Replace divots, fix ball marks, rake bunkers, and keep carts off tees and greens."),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("A plain-English summary of the main rules. The Rules of Golf are written and kept by the R&A and the USGA together; this summary follows the current edition (2023, updated every four years). For the full rules, use the official site.")
                    .font(.system(size: 15)).foregroundStyle(MG.mist)
                Link(destination: URL(string: "https://www.usga.org/rules")!) {
                    Label("Official Rules of Golf (USGA)", systemImage: "arrow.up.right.square").font(.system(size: 16, weight: .bold))
                }
                .tint(MG.gold)
                ForEach(Self.rules, id: \.0) { r in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(r.0).font(.system(size: 18, weight: .heavy)).foregroundStyle(MG.gold)
                        Text(r.1).font(.system(size: 16)).foregroundStyle(MG.cream)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14).mgPanel(radius: 14)
                }
                Text("The club may have its own local rules; check the scorecard or the pro shop.").font(.footnote).foregroundStyle(MG.muted)
            }
            .padding(14)
        }
        .background(GrassBackground(scrim: 0.65).ignoresSafeArea())
        .navigationTitle("Rules of golf")
    }
}

/// More > Learn: glossary, rules, privacy and contact.
struct LearnList: View {
    @State private var privacy = false
    @State private var contact = false
    var body: some View {
        List {
            Section {
                NavigationLink { GlossaryView() } label: { Label("Golf glossary", systemImage: "character.book.closed.fill") }
                NavigationLink { RulesView() } label: { Label("Rules of golf", systemImage: "book.fill") }
            }
            .listRowBackground(MG.panel.opacity(0.85))
            Section {
                Button { privacy = true } label: { Label("Privacy & Terms", systemImage: "hand.raised.fill") }
                Button { contact = true } label: { Label("Contact the creator", systemImage: "envelope.fill") }
                Button { UserDefaults.standard.removeObject(forKey: "tourNever"); UserDefaults.standard.removeObject(forKey: "tourAskedDay")
                    NotificationCenter.default.post(name: .mggStartTour, object: nil)
                } label: { Label("Take the tour", systemImage: "sparkles") }
            }
            .listRowBackground(MG.panel.opacity(0.85))
        }
        .foregroundStyle(MG.cream)
        .mgList()
        .sheet(isPresented: $privacy) { PrivacyTermsView() }
        .sheet(isPresented: $contact) { ContactView() }
    }
}

extension Notification.Name {
    static let mggStartTour = Notification.Name("mggStartTour")
    /// A sign-in finished (any method): RootView opens Play (owner, change list 9).
    static let mggSignedIn = Notification.Name("mggSignedIn")
    /// More or Me: show the opening screen, staying signed in (change list 10).
    static let mggShowOpening = Notification.Name("mggShowOpening")
}
