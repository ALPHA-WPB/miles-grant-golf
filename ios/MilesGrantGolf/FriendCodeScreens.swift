import SwiftUI
import AVFoundation
import MultipeerConnectivity
import CoreImage.CIFilterBuiltins
import MGGKit

// Friends by code and playing together (owner, list 4 item 12): "My golf code" QR, scan a friend's code with the
// in-app camera, Add nearby (phones close together), Text an invite, and a round's code to play in one round.

/// A crisp QR code for `text`.
struct QRCodeImage: View {
    let text: String
    var body: some View {
        if let img = Self.make(text) {
            Image(uiImage: img).interpolation(.none).resizable().scaledToFit()
                .accessibilityLabel("QR code")
        } else {
            Color.white
        }
    }

    static func make(_ text: String) -> UIImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(text.utf8)
        f.correctionLevel = "M"
        guard let out = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 12, y: 12)),
              let cg = CIContext().createCGImage(out, from: out.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// What to do with a scanned or opened friend link; shared by the scanner, Add nearby and mggolf:// links.
@MainActor
enum FriendActions {
    /// Adds the friend (signed in only); returns a sentence for the screen.
    static func handle(_ target: FriendLinkTarget, model: AppModel) async -> String {
        guard model.user != nil else { return "Sign in on the Me tab first, so your friends can find you." }
        switch target {
        case .friend(let code):
            do {
                let r = try await model.api.addFriend(code: code)
                OpeningSound.play("cup_rattle", volume: 0.7)
                return "You and \(r.friend?.name ?? "your friend") are now friends."
            } catch { return (error as? APIError)?.message ?? NetworkProblem(error).message }
        case .joinRound(let code):
            return await model.joinRound(code: code)
        }
    }
}

/// My golf code: the QR (the invite link, so even the iPhone Camera can open it), then Scan, Add nearby, Text an invite.
struct MyGolfCodeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var inSheet = false
    /// As big as fits with Scan a friend's code still on screen below it (iPhone SE: about 250 pt; Pro Max: 360 pt).
    static var qrSide: CGFloat {
        let b = UIScreen.main.bounds
        // Everything (QR, Scan, Add nearby, Text an invite) fits without scrolling, iPhone SE included (owner, 2026-12-14).
        return max(170, min(b.width - 64, b.height - 480, 340))
    }
    /// Simulator checks only: shows this code without an account.
    var demo: FriendCode?
    @State private var savedBrightness: CGFloat?
    @State private var code: FriendCode?
    @State private var problem: String?
    @State private var scanning = false
    @State private var nearby = false
    @State private var note: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if model.user == nil && demo == nil {
                    Text("Sign in on the Me tab to get your golf code and add friends.")
                        .font(.title3.bold()).foregroundStyle(MG.cream).multilineTextAlignment(.center).padding(.top, 40)
                } else {
                    VStack(spacing: 10) {
                        Text(code?.name ?? demo?.name ?? model.user?.displayName ?? "").font(.title2.bold()).foregroundStyle(MG.cream)
                        ZStack {
                            RoundedRectangle(cornerRadius: 18).fill(.white)
                            if let code { QRCodeImage(text: code.url).padding(16) } else { ProgressView().tint(.black) }
                        }
                        // As big as the screen allows, so it scans from arm's length (owner, 2026-12-14).
                        .frame(width: Self.qrSide, height: Self.qrSide)
                        Text("A friend scans this with the app, or with their iPhone camera.")
                            .font(.subheadline).foregroundStyle(MG.mist).multilineTextAlignment(.center)
                    }
                    .padding(14)
                    .mgCard()
                    if let note { Text(note).font(.headline).foregroundStyle(MG.cream).multilineTextAlignment(.center).padding(.horizontal) }
                    if let problem { Text(problem).foregroundStyle(MG.red) }
                    BigActionButton(title: "Scan a friend's code", icon: "qrcode.viewfinder") { scanning = true }
                    BigActionButton(title: "Add nearby", icon: "wave.3.right.circle.fill") { nearby = true }
                    if let code, let url = URL(string: code.url) {
                        ShareLink(item: url, subject: Text("Golf with me on MG GOLF"),
                                  message: Text("Add me as a friend on MG GOLF (Miles Grant): ")) {
                            Label("Text an invite", systemImage: "message.fill").font(.headline).foregroundStyle(MG.gold)
                        }
                        .padding(.top, 4)
                    }
                }
            }
            .padding(16)
        }
        .background(GrassBackground(scrim: 0.6).ignoresSafeArea())
        .navigationTitle("My golf code")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if inSheet { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } } }
        // Full brightness while the code is up, so another phone reads it easily; back to normal after.
        .onAppear { savedBrightness = UIScreen.main.brightness; UIScreen.main.brightness = 1 }
        .onDisappear { if let b = savedBrightness { UIScreen.main.brightness = b } }
        .task(id: model.user?.id) {
            if let demo { code = demo; return }
            guard model.user != nil else { return }
            do { code = try await model.api.myFriendCode() } catch { problem = (error as? APIError)?.message ?? NetworkProblem(error).message }
        }
        .sheet(isPresented: $scanning) {
            CodeScannerSheet { target in
                scanning = false
                Task { note = await FriendActions.handle(target, model: model) }
            }
        }
        .sheet(isPresented: $nearby) {
            NearbyFriendSheet(myCode: code?.code)
        }
    }
}

/// Large, easy button with a white outline (owner: big, graphical, easy for older players).
struct BigActionButton: View {
    let title: String
    let icon: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 28, weight: .bold)).frame(width: 40)
                Text(title).font(.system(size: 20, weight: .heavy))
                Spacer()
                Image(systemName: "chevron.right").font(.headline)
            }
            .foregroundStyle(.black)
            .padding(.horizontal, 18).frame(height: 66)
            .background(MG.gold, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(.white.opacity(0.85), lineWidth: 1))
        }
        .tapSound(.click)
    }
}

// MARK: - Camera scanner

struct CodeScannerSheet: View {
    var onFound: (FriendLinkTarget) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var denied = AVCaptureDevice.authorizationStatus(for: .video) == .denied
    @State private var typed = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                if denied {
                    Text("Camera access is off for MG GOLF. Turn it on in Settings, or type the code below.")
                        .multilineTextAlignment(.center).padding()
                } else {
                    QRScannerView { text in
                        if let t = FriendLinkTarget.parse(text) { onFound(t) }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(.white, lineWidth: 2))
                    .frame(height: 360)
                    Text("Point the camera at a friend's golf code or a round's code.").font(.headline).multilineTextAlignment(.center)
                }
                HStack {
                    TextField("Or type a round code", text: $typed)
                        .textInputAutocapitalization(.characters).autocorrectionDisabled()
                        .padding(12).background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                    Button("Go") { if let t = FriendLinkTarget.parse(typed) { onFound(t) } }
                        .buttonStyle(.borderedProminent).tint(MG.gold).foregroundStyle(.black)
                        .disabled(FriendLinkTarget.parse(typed) == nil)
                }
                Spacer()
            }
            .padding(16)
            .foregroundStyle(MG.cream)
            .background(MG.deep.ignoresSafeArea())
            .navigationTitle("Scan a code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .task {
                if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
                    denied = !(await AVCaptureDevice.requestAccess(for: .video))
                }
            }
        }
    }
}

/// AVFoundation QR reader. Reports each code once.
struct QRScannerView: UIViewRepresentable {
    var onCode: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode) }

    func makeUIView(context: Context) -> PreviewView {
        let v = PreviewView()
        let s = context.coordinator.session
        v.previewLayer.session = s
        v.previewLayer.videoGravity = .resizeAspectFill
        if let cam = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: cam), s.canAddInput(input) {
            s.addInput(input)
            let out = AVCaptureMetadataOutput()
            if s.canAddOutput(out) {
                s.addOutput(out)
                out.setMetadataObjectsDelegate(context.coordinator, queue: .main)
                out.metadataObjectTypes = [.qr]
            }
            let session = UncheckedSession(s)
            DispatchQueue.global(qos: .userInitiated).async { session.value.startRunning() }
        }
        return v
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}

    static func dismantleUIView(_ uiView: PreviewView, coordinator: Coordinator) {
        let session = UncheckedSession(coordinator.session)
        DispatchQueue.global(qos: .userInitiated).async { session.value.stopRunning() }
    }

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    struct UncheckedSession: @unchecked Sendable {
        let value: AVCaptureSession
        init(_ v: AVCaptureSession) { value = v }
    }

    final class Coordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate {
        let session = AVCaptureSession()
        let onCode: (String) -> Void
        private var seen = Set<String>()
        init(onCode: @escaping (String) -> Void) { self.onCode = onCode }

        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
            for o in objects {
                guard let s = (o as? AVMetadataMachineReadableCodeObject)?.stringValue, !seen.contains(s) else { continue }
                seen.insert(s)
                onCode(s)
            }
        }
    }
}

// MARK: - Add nearby

/// Two phones with this screen open find each other (MultipeerConnectivity, Wi-Fi or Bluetooth) and swap golf codes;
/// each then adds the other as a friend.
struct NearbyFriendSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let myCode: String?
    @State private var finder = NearbyFinder()
    @State private var results: [String] = []

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Image(systemName: "wave.3.right.circle.fill").font(.system(size: 80)).foregroundStyle(MG.gold)
                    .symbolEffect(.variableColor.iterative, isActive: results.isEmpty)
                Text(results.isEmpty ? "Hold your phones close together. Your friend opens Add nearby too." : "Done")
                    .font(.title3.bold()).multilineTextAlignment(.center)
                ForEach(results, id: \.self) { Text($0).font(.headline).multilineTextAlignment(.center) }
                Spacer()
            }
            .padding(24)
            .foregroundStyle(MG.cream)
            .frame(maxWidth: .infinity)
            .background(MG.deep.ignoresSafeArea())
            .navigationTitle("Add nearby")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .onAppear {
                guard let myCode else { results = ["Sign in first to get your golf code."]; return }
                finder.start(code: myCode, name: model.user?.displayName ?? "Golfer") { code in
                    Task { results.append(await FriendActions.handle(.friend(code), model: model)) }
                }
            }
            .onDisappear { finder.stop() }
        }
    }
}

@MainActor
final class NearbyFinder: NSObject, MCSessionDelegate, MCNearbyServiceAdvertiserDelegate, MCNearbyServiceBrowserDelegate {
    private static let service = "mgg-friend"
    private var peer: MCPeerID?
    private var session: MCSession?
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?
    private var code = ""
    private var onCode: ((String) -> Void)?
    private var received = Set<String>()

    func start(code: String, name: String, onCode: @escaping (String) -> Void) {
        self.code = code; self.onCode = onCode
        let p = MCPeerID(displayName: String(name.prefix(40)))
        peer = p
        let s = MCSession(peer: p, securityIdentity: nil, encryptionPreference: .required)
        s.delegate = self
        session = s
        advertiser = MCNearbyServiceAdvertiser(peer: p, discoveryInfo: nil, serviceType: Self.service)
        advertiser?.delegate = self
        advertiser?.startAdvertisingPeer()
        browser = MCNearbyServiceBrowser(peer: p, serviceType: Self.service)
        browser?.delegate = self
        browser?.startBrowsingForPeers()
    }

    func stop() {
        advertiser?.stopAdvertisingPeer(); browser?.stopBrowsingForPeers(); session?.disconnect()
        advertiser = nil; browser = nil; session = nil
    }

    private func send(to peer: MCPeerID) {
        guard let s = session else { return }
        try? s.send(Data(code.utf8), toPeers: [peer], with: .reliable)
    }

    nonisolated func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        guard state == .connected else { return }
        let p = Unchecked(peerID)
        Task { @MainActor in self.send(to: p.value) }
    }

    nonisolated func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        guard let s = String(data: data, encoding: .utf8), case .friend(let c)? = FriendLinkTarget.parse(s) else { return }
        Task { @MainActor in
            guard !self.received.contains(c) else { return }
            self.received.insert(c)
            self.onCode?(c)
        }
    }

    nonisolated func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}
    nonisolated func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}
    nonisolated func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: (any Error)?) {}

    nonisolated func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID,
                                withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        let handler = UncheckedHandler(invitationHandler)
        Task { @MainActor in handler.value(true, self.session) }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        let peer = Unchecked(peerID), b = Unchecked(browser)
        Task { @MainActor in
            let peerID = peer.value, browser = b.value
            // Only one side invites (the one whose name sorts first), so the two don't cross invitations.
            guard let me = self.peer, let s = self.session, me.displayName < peerID.displayName || me.displayName == peerID.displayName && me.hash < peerID.hash
            else { return }
            browser.invitePeer(peerID, to: s, withContext: nil, timeout: 15)
        }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {}

    struct Unchecked<T>: @unchecked Sendable {
        let value: T
        init(_ v: T) { value = v }
    }

    struct UncheckedHandler: @unchecked Sendable {
        let value: (Bool, MCSession?) -> Void
        init(_ v: @escaping (Bool, MCSession?) -> Void) { value = v }
    }
}

// MARK: - Playing together

/// The round's code and QR, for friends to join this round (one live shared scorecard).
struct PlayTogetherSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var scanning = false
    @State private var note: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    if let code = model.round?.round.join_code {
                        VStack(spacing: 10) {
                            Text("Friends join this round").font(.title3.bold())
                            ZStack {
                                RoundedRectangle(cornerRadius: 18).fill(.white)
                                QRCodeImage(text: FriendLinkTarget.joinRound(code).url.absoluteString).padding(14)
                            }
                            .frame(width: 220, height: 220)
                            Text(code).font(.system(size: 44, weight: .black, design: .monospaced)).foregroundStyle(MG.gold).tracking(6)
                            Text("They tap Join a friend's round and scan this, or type the code. Up to 4 players; everyone sees one scorecard.")
                                .font(.subheadline).foregroundStyle(MG.mist).multilineTextAlignment(.center)
                        }
                        .padding(18).mgCard()
                    } else if model.user == nil {
                        Text("Sign in on the Me tab to play a round with friends.").font(.headline).multilineTextAlignment(.center)
                    } else {
                        Text("Start keeping score to get a code friends can join.").font(.headline).multilineTextAlignment(.center)
                    }
                    if let note { Text(note).font(.headline).multilineTextAlignment(.center) }
                    BigActionButton(title: "Join a friend's round", icon: "person.3.fill") { scanning = true }
                }
                .padding(16)
            }
            .foregroundStyle(MG.cream)
            .background(GrassBackground(scrim: 0.6).ignoresSafeArea())
            .navigationTitle("Play with friends")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .sheet(isPresented: $scanning) {
                CodeScannerSheet { t in
                    scanning = false
                    Task {
                        note = await FriendActions.handle(t, model: model)
                        if case .joinRound = t, model.playing { dismiss() }
                    }
                }
            }
        }
    }
}

/// The shared scorecard: every player's strokes per hole, refreshed every 15 s while the round is on.
struct SharedCardSection: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if let card = model.sharedCard, card.players.count > 1 {
            Section("Playing together") {
                ScrollView(.horizontal, showsIndicators: false) {
                    Grid(alignment: .center, horizontalSpacing: 10, verticalSpacing: 6) {
                        GridRow {
                            Text("").frame(width: 70)
                            ForEach(model.roundHoles, id: \.self) { Text("\($0)").font(.caption.bold()).foregroundStyle(MG.mist) }
                            Text("Tot").font(.caption.bold()).foregroundStyle(MG.gold)
                        }
                        ForEach(card.players) { p in
                            GridRow {
                                Text(p.me ? "You" : p.name).font(.subheadline.bold()).lineLimit(1).frame(width: 70, alignment: .leading)
                                ForEach(model.roundHoles, id: \.self) { h in
                                    Text(p.strokes(h).map(String.init) ?? "·").font(.subheadline.monospacedDigit())
                                }
                                Text("\(p.total)").font(.subheadline.bold()).foregroundStyle(MG.gold)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }
}

extension View {
    /// A card with the thin white outline used on Me, More and Admin (owner, list 4 item 10).
    func mgCard(radius: CGFloat = 18) -> some View {
        background(MG.deep.opacity(0.78), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(.white.opacity(0.85), lineWidth: 1))
    }
}

/// More > Friends and the Me page's Friends tile: the golf-code options as big tiles, then the friends list.
struct FriendsHome: View {
    @Environment(AppModel.self) private var model
    @State private var scanning = false
    @State private var nearby = false
    @State private var together = false
    @State private var showCode = false
    @State private var showFriends = false
    @State private var code: FriendCode?
    @State private var note: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if let note { Text(note).font(.headline).foregroundStyle(MG.cream).multilineTextAlignment(.center).padding(10).mgCard() }
                TileGrid {
                    // Opened over the screen with its own Done, so there is only one back control (owner, 2026-12-14).
                    Button { showCode = true } label: {
                        MGTile(title: "My golf code", subtitle: "Show your QR", icon: "qrcode", tint: MG.gold, photo: .top)
                    }
                    .tapSound(.click)
                    Button { scanning = true } label: {
                        MGTile(title: "Scan a code", subtitle: "Add a friend", icon: "qrcode.viewfinder", tint: .cyan, photo: .bottom)
                    }
                    .tapSound(.click)
                    Button { nearby = true } label: {
                        MGTile(title: "Add nearby", subtitle: "Phones close together", icon: "wave.3.right.circle.fill", tint: .mint, photo: .leading)
                    }
                    .tapSound(.click)
                    Button { together = true } label: {
                        MGTile(title: "Play together", subtitle: "One shared scorecard", icon: "person.3.fill", tint: .orange, photo: .trailing)
                    }
                    .tapSound(.click)
                }
                Button { showFriends = true } label: {
                    MGTile(title: "Your friends", subtitle: "Requests and their rounds", icon: "person.2.fill", tint: .green, photo: .center, height: 100)
                }
                .tapSound(.click)
                if let code, let url = URL(string: code.url) {
                    ShareLink(item: url, subject: Text("Golf with me on MG GOLF"), message: Text("Add me as a friend on MG GOLF (Miles Grant): ")) {
                        Label("Text an invite", systemImage: "message.fill").font(.headline).foregroundStyle(MG.gold)
                    }
                    .padding(.top, 6)
                }
            }
            .padding(14)
        }
        .background(GrassBackground(scrim: 0.6).ignoresSafeArea())
        .navigationTitle("Friends")
        .task(id: model.user?.id) { if model.user != nil { code = try? await model.api.myFriendCode() } }
        .sheet(isPresented: $scanning) {
            CodeScannerSheet { t in scanning = false; Task { note = await FriendActions.handle(t, model: model) } }
        }
        .sheet(isPresented: $nearby) { NearbyFriendSheet(myCode: code?.code) }
        .sheet(isPresented: $together) { PlayTogetherSheet() }
        .sheet(isPresented: $showCode) { NavigationStack { MyGolfCodeView(inSheet: true) } }
        .sheet(isPresented: $showFriends) {
            NavigationStack {
                FriendsView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showFriends = false } } }
            }
        }
    }
}
