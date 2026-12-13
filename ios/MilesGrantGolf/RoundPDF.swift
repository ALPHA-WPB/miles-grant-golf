import SwiftUI
import MapKit
import MessageUI
import MGGKit

/// List 4 item 9: "Email round". Page 1 is the score summary (RoundReportPage); then one page per hole with the
/// satellite view from above, every recorded shot drawn as a line with its yards, and the hole's score.
enum RoundPDF {
    @MainActor
    static func make(for r: RoundReport, course: Course) async -> URL? {
        var holePages: [(RoundReport.Row, Hole, AerialPhoto?, [Coordinate])] = []
        for row in r.rows {
            guard let hole = course.hole(row.hole) else { continue }
            let spots = (r.round.shots?[row.hole] ?? []).map(\.location)
            let tee = hole.tee(r.round.tee).coordinate
            let box = LocalFrame.box(around: [tee, hole.green, hole.greenFront, hole.greenBack] + spots, marginMeters: 35)
            // JPEG keeps the PDF small enough to email (a raw picture per hole made it ~1 MB a page).
            let photo = await AerialPhoto.fetch(box, maxPixels: 800).map { p in
                AerialPhoto(image: p.image.jpegData(compressionQuality: 0.6).flatMap(UIImage.init(data:)) ?? p.image,
                            northWest: p.northWest, southEast: p.southEast)
            }
            holePages.append((row, hole, photo, spots))
        }
        let day = r.round.finishedAt.formatted(.iso8601.year().month().day())
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Miles Grant round \(day).pdf")
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else { return nil }
        func page(_ v: some View) {
            ImageRenderer(content: v.frame(width: 612, height: 792)).render { _, draw in
                ctx.beginPDFPage(nil); draw(ctx); ctx.endPDFPage()
            }
        }
        page(RoundReportPage(r: r))
        for (row, hole, photo, spots) in holePages {
            page(HoleReportPage(row: row, hole: hole, tee: hole.tee(r.round.tee).coordinate, photo: photo, spots: spots))
        }
        ctx.closePDF()
        return url
    }
}

/// One hole: header with the score, the picture with the shots, and the shots listed.
struct HoleReportPage: View {
    let row: RoundReport.Row
    let hole: Hole
    let tee: Coordinate
    let photo: AerialPhoto?
    let spots: [Coordinate]
    private let ink = Color(red: 0.06, green: 0.18, blue: 0.11)
    /// Yards of each shot, from one recorded spot to the next (the stored yards when there are no spots).
    private var legs: [Int] {
        spots.count > 1 ? spots.indices.dropFirst().map { Int(Geo.yards(spots[$0 - 1], spots[$0]).rounded()) } : row.shots
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("HOLE \(row.hole)").font(.system(size: 30, weight: .black)).foregroundStyle(ink)
                    Text("Par \(row.par) · \(row.yards) yards").font(.system(size: 13, weight: .semibold)).foregroundStyle(.gray)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    Text(row.strokes.map(String.init) ?? "–").font(.system(size: 44, weight: .black, design: .rounded)).foregroundStyle(ink)
                    Text(row.strokes.map { RoundReport.name($0 - row.par) } ?? "Not scored").font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.gray)
                }
            }
            map.frame(maxWidth: .infinity)
                .aspectRatio(photo.map { $0.image.size.width / max(1, $0.image.size.height) } ?? 1.4, contentMode: .fit)
                .frame(maxHeight: 520).clipShape(RoundedRectangle(cornerRadius: 10))
            Text(legs.isEmpty ? "No shots recorded on this hole."
                 : "Shots: " + legs.enumerated().map { "\($0.offset + 1)) \(Dist.text($0.element))" }.joined(separator: "   "))
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(ink)
            if let p = row.putts { Text("Putts: \(p)").font(.system(size: 12)).foregroundStyle(ink) }
            Spacer(minLength: 0)
            Text("MG GOLF · Miles Grant").font(.system(size: 8)).foregroundStyle(.gray)
        }
        .padding(36)
        .background(Color.white)
    }

    @ViewBuilder private var map: some View {
        if let photo {
            GeometryReader { geo in
                let size = geo.size
                // Fit the picture inside the space, keeping its shape.
                let k = min(size.width / photo.image.size.width, size.height / photo.image.size.height)
                let w = photo.image.size.width * k, h = photo.image.size.height * k
                let ox = (size.width - w) / 2, oy = (size.height - h) / 2
                let pt: (Coordinate) -> CGPoint = { c in
                    CGPoint(x: ox + (c.lng - photo.northWest.lng) / (photo.southEast.lng - photo.northWest.lng) * w,
                            y: oy + (c.lat - photo.northWest.lat) / (photo.southEast.lat - photo.northWest.lat) * h)
                }
                ZStack {
                    Color.black
                    Image(uiImage: photo.image).resizable().frame(width: w, height: h).position(x: size.width / 2, y: size.height / 2)
                    Canvas { g, _ in
                        // Tee to green, dashed.
                        var line = Path(); line.move(to: pt(tee)); line.addLine(to: pt(hole.green))
                        g.stroke(line, with: .color(.white.opacity(0.7)), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                        // The shots: tee (or the first spot) to each recorded spot.
                        let path = spots
                        for i in path.indices.dropFirst() {
                            var p = Path(); p.move(to: pt(path[i - 1])); p.addLine(to: pt(path[i]))
                            g.stroke(p, with: .color(.yellow), lineWidth: 3)
                        }
                        for (i, c) in path.enumerated() {
                            let q = pt(c)
                            g.fill(Path(ellipseIn: CGRect(x: q.x - 6, y: q.y - 6, width: 12, height: 12)), with: .color(.white))
                            g.fill(Path(ellipseIn: CGRect(x: q.x - 4, y: q.y - 4, width: 8, height: 8)), with: .color(.orange))
                            if i > 0 {
                                let y = Int(Geo.yards(path[i - 1], c).rounded())
                                let mid = CGPoint(x: (pt(path[i - 1]).x + q.x) / 2, y: (pt(path[i - 1]).y + q.y) / 2 - 12)
                                g.draw(Text(Dist.text(y)).font(.system(size: 12, weight: .heavy)).foregroundColor(.white), at: mid)
                            }
                        }
                        // Flag.
                        let f = pt(hole.green)
                        g.fill(Path(ellipseIn: CGRect(x: f.x - 7, y: f.y - 7, width: 14, height: 14)), with: .color(.red))
                        g.stroke(Path(ellipseIn: CGRect(x: f.x - 7, y: f.y - 7, width: 14, height: 14)), with: .color(.white), lineWidth: 2)
                    }
                }
            }
        } else {
            ZStack {
                Color(white: 0.92)
                Text("Map not available (offline when the report was made).").font(.system(size: 12)).foregroundStyle(.gray)
            }
        }
    }
}

/// The Mail compose sheet with the PDF attached.
struct MailComposer: UIViewControllerRepresentable {
    let subject: String
    let body: String
    let attachment: URL
    var onDone: () -> Void

    static var canSend: Bool { MFMailComposeViewController.canSendMail() }

    func makeCoordinator() -> Coordinator { Coordinator(onDone: onDone) }
    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let vc = MFMailComposeViewController()
        vc.mailComposeDelegate = context.coordinator
        vc.setSubject(subject)
        vc.setMessageBody(body, isHTML: false)
        if let data = try? Data(contentsOf: attachment) {
            vc.addAttachmentData(data, mimeType: "application/pdf", fileName: attachment.lastPathComponent)
        }
        return vc
    }
    func updateUIViewController(_ vc: MFMailComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        let onDone: () -> Void
        init(onDone: @escaping () -> Void) { self.onDone = onDone }
        func mailComposeController(_ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: Error?) {
            onDone()
        }
    }
}
