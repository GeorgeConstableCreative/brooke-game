import XCTest
@testable import EdgeCore

final class GestureEngineTests: XCTestCase {
    /// Drags one finger through the points in small steps, then lifts.
    private func drag(_ path: [Point], engine: GestureEngine = GestureEngine(), lift: Bool = true) -> [GestureEvent] {
        var out: [GestureEvent] = [], t = 0.0
        for (a, b) in zip(path, path.dropFirst()) {
            for i in 0...40 {
                let f = Double(i) / 40
                out += engine.update([Touch(id: 1, x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f)], time: t)
                t += 0.008
            }
        }
        if lift { out += engine.update([], time: t) }
        return out
    }

    private func tap(_ x: Double, _ y: Double, held: Double = 0.1) -> [GestureEvent] {
        let e = GestureEngine()
        return e.update([Touch(id: 1, x: x, y: y)], time: 0) + e.update([], time: held)
    }

    private func total(_ events: [GestureEvent], _ edge: PadEdge) -> Double {
        events.reduce(0) { if case .slide(edge, let d) = $1 { return $0 + d } else { return $0 } }
    }

    func testRightEdgeSlides() {
        let up = drag([Point(0.95, 0.2), Point(0.95, 0.8)])
        XCTAssertEqual(total(up, .right), 0.6, accuracy: 0.06)
        XCTAssertEqual(total(up, .left), 0)
    }

    func testLeftEdgeSlidesDown() {
        XCTAssertEqual(total(drag([Point(0.05, 0.8), Point(0.05, 0.3)]), .left), -0.5, accuracy: 0.06)
    }

    func testBottomSkipsBothWays() {
        let forward = drag([Point(0.3, 0.05), Point(0.6, 0.05)])
        XCTAssertGreaterThanOrEqual(forward.count, 3)
        XCTAssertTrue(forward.allSatisfy { $0 == .skip(1) })
        let back = drag([Point(0.6, 0.05), Point(0.3, 0.05)])
        XCTAssertGreaterThanOrEqual(back.count, 3)
        XCTAssertTrue(back.allSatisfy { $0 == .skip(-1) })
    }

    func testTopRunsButtonOnLift() {
        let e = GestureEngine()
        let moving = drag([Point(0.1, 0.95), Point(0.6, 0.95)], engine: e, lift: false)
        XCTAssertEqual(moving.last, .hover(2))
        XCTAssertFalse(moving.contains { if case .run = $0 { return true } else { return false } })
        XCTAssertEqual(e.update([], time: 9), [.run(2), .hover(nil)])
    }

    func testSlidingDownOffTopRowCancels() {
        let events = drag([Point(0.1, 0.95), Point(0.6, 0.95), Point(0.6, 0.4)])
        XCTAssertEqual(events.last, .hover(nil))
        XCTAssertFalse(events.contains(.run(2)))
    }

    func testTaps() {
        XCTAssertEqual(tap(0.5, 0.95), [.tapTop])
        XCTAssertEqual(tap(0.97, 0.95), [.tapCorner])
        XCTAssertEqual(tap(0.5, 0.5), [])
        XCTAssertEqual(tap(0.5, 0.95, held: 1), [], "A resting finger is not a tap")
    }

    func testCornerDirectionPicksTheEdge() {
        XCTAssertLessThan(total(drag([Point(0.95, 0.95), Point(0.95, 0.4)]), .right), -0.4)
        XCTAssertTrue(drag([Point(0.95, 0.95), Point(0.4, 0.95)]).contains(.run(1)))
    }

    func testTwoFingersDoNothing() {
        let e = GestureEngine()
        XCTAssertEqual(e.update([Touch(id: 1, x: 0.95, y: 0.2), Touch(id: 2, x: 0.5, y: 0.5)], time: 0), [])
        XCTAssertEqual(e.update([Touch(id: 1, x: 0.95, y: 0.8)], time: 0.1), [])
        XCTAssertEqual(e.update([], time: 0.2), [])
        XCTAssertEqual(total(drag([Point(0.95, 0.2), Point(0.95, 0.8)], engine: e), .right), 0.6, accuracy: 0.06)
    }

    func testRestingPalmDoesNotInterruptASlide() {
        let e = GestureEngine()
        _ = e.update([Touch(id: 1, x: 0.95, y: 0.2)], time: 0)
        _ = e.update([Touch(id: 1, x: 0.95, y: 0.3)], time: 0.01)
        let events = e.update([Touch(id: 2, x: 0.5, y: 0.1), Touch(id: 1, x: 0.95, y: 0.4)], time: 0.02)
        XCTAssertEqual(total(events, .right), 0.1, accuracy: 0.001)
    }

    func testDisabledEdgeIsJustDrawing() {
        var s = EngineSettings(); s.enabled = [.left]
        let events = drag([Point(0.95, 0.2), Point(0.95, 0.8)], engine: GestureEngine(settings: s))
        guard events.count == 1, case .drawing = events[0] else { return XCTFail("\(events)") }
    }
}

final class ShapeRecognizerTests: XCTestCase {
    private struct Seeded: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state ^ (state >> 29)
        }
    }

    private var all: ShapeRecognizer {
        var r = ShapeRecognizer()
        for s in BuiltInShape.allCases { r.add(s, id: s.rawValue) }
        return r
    }

    /// A wobbly, tilted, stretched copy, the way a hand would draw it.
    private func sketch(_ shape: BuiltInShape, _ g: inout Seeded) -> [Point] {
        let tilt = Double.random(in: -0.14...0.14, using: &g)
        let sx = Double.random(in: 0.42...0.6, using: &g), sy = Double.random(in: 0.42...0.6, using: &g)
        return ShapeRecognizer.resample(shape.outline, 50).map { p in
            let x = p.x * sx, y = p.y * sy
            return Point(x * cos(tilt) - y * sin(tilt) + Double.random(in: -0.012...0.012, using: &g),
                         x * sin(tilt) + y * cos(tilt) + Double.random(in: -0.012...0.012, using: &g))
        }
    }

    func testHandDrawnShapes() {
        var g = Seeded(state: 7)
        let r = all
        for shape in BuiltInShape.allCases {
            var hits = 0
            for _ in 0..<50 where r.recognize(sketch(shape, &g))?.id == shape.rawValue { hits += 1 }
            XCTAssertGreaterThanOrEqual(hits, 47, "\(shape.rawValue) matched \(hits) of 50")
        }
    }

    func testClosedShapeDrawnBackwardsFromAnotherCorner() {
        let square = [Point(1, 1), Point(0, 1), Point(0, 0), Point(1, 0), Point(1, 1)]
        XCTAssertEqual(all.recognize(square)?.id, "square")
        XCTAssertEqual(all.recognize(square.reversed())?.id, "square")
    }

    func testLinesAndSpecksAreRejected() {
        XCTAssertNil(all.recognize([Point(0, 0), Point(1, 0)]))
        XCTAssertNil(all.recognize([Point(0, 0), Point(0, 1)]))
        XCTAssertNil(all.recognize([Point(0, 0), Point(0.01, 0.01)]))
        XCTAssertNil(all.recognize([]))
    }

    func testCustomShape() {
        var r = all
        let bolt = [Point(0.5, 1), Point(0.1, 0.45), Point(0.6, 0.55), Point(0.2, 0)]
        r.add(points: bolt, id: "bolt")
        XCTAssertEqual(r.recognize(bolt.map { Point($0.x * 0.5 + 0.2, $0.y * 0.5) })?.id, "bolt")
    }
}

final class ConfigTests: XCTestCase {
    func testRoundTrip() throws {
        var c = Config()
        c.shapes.append(ShapeBinding(id: "x", name: "Mine", points: [Point(0, 0), Point(1, 1)], action: ActionSpec(.openURL, value: "https://example.com")))
        XCTAssertEqual(try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(c)), c)
    }

    func testUnassignedShapesNeverMatch() {
        XCTAssertNotEqual(Config().recognizer().recognize(BuiltInShape.zed.outline)?.id, "zed")
    }
}
