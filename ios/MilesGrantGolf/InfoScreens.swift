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

struct PrivacyTermsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var contact = false
    static let sections: [(String, String)] = [
        ("Unofficial app", "MG GOLF is a free, unofficial app made by a Miles Grant member. It is not affiliated with, endorsed by, or operated by Miles Grant Country Club."),
        ("Your location", "The app uses your phone's location to show distances on the course. Distances are worked out on your phone. Your live position is never tracked or stored by us. If you have an account and mark shots, the start and end points of those shots are saved with your round so you can see them in your history. During a round, location may keep running in the background so the Lock Screen distances stay current; it stops when the round ends."),
        ("What we save", "Guests: no name, email or location is saved. The app sends an anonymous play count (a random number for this install, the hole and the app version) so the creator knows how many people play. Guests don't appear on the leaderboard.\n\nOn your phone only: your shot log and longest shots, sound and display choices, and similar settings.\n\nAccount holders: your name, email address, rounds, scores, putts, marked shots (and the club, if you turn club tracking on), your notification choices and your friends list are saved so you can see your history and compare with friends. If you sign in with Google or Apple, they share only your name and email with us.\n\nNotifications: if you allow them, the app stores a device token so it can send weather and lightning alerts.\n\nApple Watch: if you allow it, the Watch app can save your golf workouts to Apple Health on your devices. Health data is never sent to us.\n\nMessages you send with Contact the creator, and pin requests, are saved so they can be read and acted on."),
        ("Who sees your information", "Other players see only your name on the leaderboard, never your email. Friends you accept see your name and round averages. Only the app's creator can see account holders, usage counts and messages, to run the app."),
        ("No selling or sharing", "We never sell, rent, or share your personal information with anyone. There are no ads and no tracking."),
        ("Services that run the app", "The app's server is hosted by Cloudflare, which also stores account data. Weather comes from Open-Meteo, rain radar from RainViewer and lightning data from public sources; these requests use the course's position, never yours. Maps are Apple Maps. Like any internet service, these providers see basic technical details such as your IP address, but not your GPS location or account."),
        ("Deleting your data", "Delete your account in the app (Me > Delete account), or send a request with Contact the creator and we will delete your account and scores."),
        ("Distances are estimates", "GPS distances can be off by several yards. They are for casual play only, not for official or tournament use."),
        ("Weather and lightning alerts", "Weather, rain and lightning information comes from third-party sources and may be late, incomplete or wrong. Alerts are advisory only. Never rely on the app for your safety: leave the course and seek shelter at the first sound of thunder or sight of lightning, whatever the app shows."),
        ("Play safely", "Don't use the app while driving a golf cart. Stay aware of other players, carts, and errant golf balls."),
        ("Provided \"as is\"", "The app is free and provided \"as is\" without warranties of any kind. By using it, you agree that its creator is not liable for any loss, damage, or injury related to its use."),
        ("Age 13 and up", "The app is not intended for children under 13, and we do not knowingly collect their information. By using it you confirm you are 13 or older."),
        ("Changes", "These terms may be updated from time to time. Continuing to use the app means you accept the current version."),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    Text("Updated December 2026").font(.system(size: 14)).foregroundStyle(MG.mist)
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
                Text("Miles Grant may have its own local rules; check the scorecard or the pro shop.").font(.footnote).foregroundStyle(MG.muted)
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
}
