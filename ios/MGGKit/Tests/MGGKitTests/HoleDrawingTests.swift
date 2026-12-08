import Testing
import Foundation
@testable import MGGKit

private func r(_ x: Double, _ places: Double = 1000) -> Double { (x * places).rounded() / places }

@Test func drawingPutsTeeAtBottomAndGreenAtTop() {
    let course = Course.bundled()
    for hole in course.holes {
        for tee in TeeKind.allCases {
            let d = HoleDrawing(hole: hole, tee: tee)
            let t = d.pixel(hole.tee(tee).coordinate), g = d.pixel(hole.greenCenter ?? hole.green)
            // Tee and green on the centre line, tee below, both inside the picture with the end margin to spare.
            #expect(abs(t.x - Double(d.pixelWidth) / 2) < 1, "hole \(hole.number) tee x")
            #expect(abs(g.x - Double(d.pixelWidth) / 2) < 1, "hole \(hole.number) green x")
            #expect(t.y > g.y)
            let length = (t.y - g.y) / d.pixelsPerMeter
            #expect(abs(Double(d.pixelHeight) - t.y - (HoleDrawing.endMargin + HoleDrawing.belowTee * length) * d.pixelsPerMeter) < 1.5)
            #expect(abs(g.y - (HoleDrawing.endMargin + HoleDrawing.aboveGreen * length) * d.pixelsPerMeter) < 1.5)
            #expect(d.pixelWidth <= Int(HoleDrawing.maxPixels) && d.pixelHeight <= Int(HoleDrawing.maxPixels))
        }
    }
}

@Test func drawingTurnsLikeTheMap() {
    // A hole playing due east: north is to the left of the picture, south to the right.
    let tee = Coordinate(lat: 27.145, lng: -80.185)
    let green = Coordinate(lat: 27.145, lng: -80.182)
    let d = HoleDrawing(tee: tee, green: green)
    #expect(r(d.heading, 10) == 90)
    let mid = d.frame.origin
    let north = d.frame.coordinate(x: 0, y: 20), south = d.frame.coordinate(x: 0, y: -20)
    let c = d.pixel(mid)
    #expect(d.pixel(north).x < c.x)
    #expect(d.pixel(south).x > c.x)
    #expect(abs(d.pixel(north).y - c.y) < 0.01)
    // 20 m is 20 * pixelsPerMeter pixels.
    #expect(r(c.x - d.pixel(north).x) == r(20 * d.pixelsPerMeter))
}

@Test func drawingPixelRoundTripsAndMatchesAffine() {
    let hole = Course.bundled().hole(4)!
    let d = HoleDrawing(hole: hole, tee: .mens)
    let m = d.metersToPixels
    for (x, y) in [(0.0, 0.0), (35.5, -120), (-80, 44), (150, 150)] {
        let c = d.frame.coordinate(x: x, y: y)
        let p = d.pixel(c)
        // Same answer from the affine coefficients the painter uses.
        #expect(abs(m.a * x + m.c * y + m.tx - p.x) < 1e-6)
        #expect(abs(m.b * x + m.d * y + m.ty - p.y) < 1e-6)
        let back = d.coordinate(pixelX: p.x, pixelY: p.y)
        #expect(abs(back.lat - c.lat) < 1e-9 && abs(back.lng - c.lng) < 1e-9)
    }
    #expect(d.contains(hole.tee(.mens).coordinate))
    #expect(!d.contains(Coordinate(lat: 27.2, lng: -80.18)))
}

@Test func drawingBoundsHoldEveryCorner() {
    let d = HoleDrawing(hole: Course.bundled().hole(7)!, tee: .champ)
    let box = d.boundsBox
    for (px, py) in [(0.0, 0.0), (Double(d.pixelWidth), 0), (0, Double(d.pixelHeight)), (Double(d.pixelWidth), Double(d.pixelHeight))] {
        let c = d.coordinate(pixelX: px, pixelY: py)
        // Allow a hair for rounding the pixel size.
        let pad = 1e-6
        #expect(c.lat >= box.south - pad && c.lat <= box.north + pad && c.lng >= box.west - pad && c.lng <= box.east + pad)
    }
}

@Test func drawingPlacementKeepsTheHoleOnScreen() {
    // The Play screen's clear map area on a 6.1" phone: 393 x 490 points, with about 90 points of header above and
    // 270 of cards below that the ground should still cover.
    for hole in Course.bundled().holes {
        for tee in TeeKind.allCases {
            let d = HoleDrawing(hole: hole, tee: tee)
            let p = d.placement(width: 393, height: 490)
            let teeY = p.originY + d.pixel(d.tee).y * p.scale, greenY = p.originY + d.pixel(d.green).y * p.scale
            #expect(teeY <= 490 && teeY > 380 && greenY >= 0 && greenY < 110, "hole \(hole.number) tee/green on screen")
            #expect(abs(p.originX + d.pixel(d.tee).x * p.scale - 196.5) < 0.5)   // centred
            // The picture covers the whole screen: full width, from under the header to under the cards.
            #expect(p.originX <= 0 && p.originX + Double(d.pixelWidth) * p.scale >= 393, "hole \(hole.number) width")
            #expect(p.originY <= -90 && p.originY + Double(d.pixelHeight) * p.scale >= 490 + 270, "hole \(hole.number) height")
        }
    }
}

@Test func drawingCacheKeys() {
    let tag = HoleDrawing.dataTag(Data("course".utf8))
    #expect(tag == HoleDrawing.dataTag(Data("course".utf8)))      // stable
    #expect(tag != HoleDrawing.dataTag(Data("course!".utf8)))
    #expect(HoleDrawing.dataTag(Data()) == "cbf29ce484222325")    // FNV-1a offset basis
    let key = HoleDrawing.cacheKey(hole: 4, tee: .mens, dataTag: tag)
    #expect(key.hasSuffix("h04-mens.jpg"))
    #expect(key != HoleDrawing.cacheKey(hole: 4, tee: .champ, dataTag: tag))
    #expect(!HoleDrawing.isStale(fileName: key, dataTag: tag))
    #expect(HoleDrawing.isStale(fileName: key, dataTag: "deadbeef"))
    #expect(HoleDrawing.isStale(fileName: "v0-\(tag)-250-h04-mens.jpg", dataTag: tag))
}

@Test func mapSourceFallsBackOffline() {
    #expect(MapSource.decide(style: .satellite, online: true, tiles: .ok) == (false, false))
    #expect(MapSource.decide(style: .satellite, online: true, tiles: .unknown) == (false, false))
    #expect(MapSource.decide(style: .satellite, online: false, tiles: .ok) == (true, true))
    #expect(MapSource.decide(style: .satellite, online: true, tiles: .failed) == (true, true))
    #expect(MapSource.decide(style: .drawing, online: true, tiles: .ok) == (true, false))
    #expect(MapSource.decide(style: .drawing, online: false, tiles: .failed) == (true, false))
}
