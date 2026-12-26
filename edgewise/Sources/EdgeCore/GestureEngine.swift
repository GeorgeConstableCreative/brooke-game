import Foundation

/// A point on the trackpad. (0,0) is bottom left and (1,1) is top right.
public struct Point: Codable, Equatable, Hashable {
    public var x: Double
    public var y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
}

public struct Touch: Equatable {
    public var id: Int
    public var point: Point
    public init(id: Int, x: Double, y: Double) { self.id = id; self.point = Point(x, y) }
}

public enum PadEdge: String, Codable, CaseIterable { case left, right, top, bottom }

public enum GestureEvent: Equatable {
    /// Finger moved along the left or right edge. Positive is up, 1.0 is the full trackpad height.
    case slide(PadEdge, delta: Double)
    /// One step along the bottom edge: -1 is back, +1 is forward.
    case skip(Int)
    /// Finger is over a top button, or has left the row (nil).
    case hover(Int?)
    /// Finger lifted on a top button.
    case run(Int)
    case tapTop
    case tapCorner
    /// A finished drawing from the middle of the trackpad.
    case drawing([Point])
}

public struct EngineSettings: Equatable {
    public var sideWidth = 0.12
    public var topHeight = 0.18
    public var bottomHeight = 0.18
    public var buttonCount = 4
    /// Trackpad width divided by height, so distances are measured evenly in both directions.
    public var aspect = 1.6
    public var skipStep = 0.07
    public var enabled: Set<PadEdge> = Set(PadEdge.allCases)
    public init() {}
}

/// Turns raw finger positions into edge, button and drawing events.
/// The first finger down owns the gesture until it lifts.
public final class GestureEngine {
    private enum State {
        case idle
        case pending(id: Int, start: Point, time: TimeInterval)
        case sliding(id: Int, edge: PadEdge, last: Double)
        case skipping(id: Int, anchor: Double)
        case buttons(id: Int, index: Int?)
        case drawing(id: Int, points: [Point])
        /// Ignore everything until all fingers lift.
        case blocked
    }

    public var settings: EngineSettings
    private var state: State = .idle

    private let slop = 0.03
    private let tapTime: TimeInterval = 0.35

    public init(settings: EngineSettings = EngineSettings()) { self.settings = settings }

    public func reset() { state = .idle }

    /// The edge currently in use, for highlighting.
    public var activeEdge: PadEdge? {
        switch state {
        case .sliding(_, let edge, _): return edge
        case .skipping: return .bottom
        case .buttons: return .top
        default: return nil
        }
    }

    public var isDrawing: Bool {
        if case .drawing = state { return true }
        return false
    }

    public func update(_ touches: [Touch], time: TimeInterval) -> [GestureEvent] {
        switch state {
        case .idle:
            if touches.count == 1 {
                state = .pending(id: touches[0].id, start: touches[0].point, time: time)
            } else if touches.count > 1 {
                state = .blocked
            }
            return []

        case .blocked:
            if touches.isEmpty { state = .idle }
            return []

        case .pending(let id, let start, let began):
            if touches.count > 1 { state = .blocked; return [] }
            guard let p = point(id, touches) else {
                finish(touches)
                return time - began <= tapTime ? tap(at: start) : []
            }
            return begin(id: id, start: start, now: p)

        case .sliding(let id, let edge, let last):
            guard let p = point(id, touches) else { finish(touches); return [] }
            let delta = p.y - last
            guard abs(delta) > 0.0005 else { return [] }
            state = .sliding(id: id, edge: edge, last: p.y)
            return [.slide(edge, delta: delta)]

        case .skipping(let id, let anchor):
            guard let p = point(id, touches) else { finish(touches); return [] }
            let steps = Int((p.x - anchor) / settings.skipStep)
            guard steps != 0 else { return [] }
            state = .skipping(id: id, anchor: anchor + Double(steps) * settings.skipStep)
            return Array(repeating: .skip(steps > 0 ? 1 : -1), count: abs(steps))

        case .buttons(let id, let index):
            guard let p = point(id, touches) else {
                finish(touches)
                return index.map { [.run($0), .hover(nil)] } ?? []
            }
            let next = buttonIndex(p)
            guard next != index else { return [] }
            state = .buttons(id: id, index: next)
            return [.hover(next)]

        case .drawing(let id, var points):
            guard let p = point(id, touches) else { finish(touches); return [.drawing(points)] }
            points.append(p)
            state = .drawing(id: id, points: points)
            return []
        }
    }

    // MARK: - Helpers

    private func point(_ id: Int, _ touches: [Touch]) -> Point? {
        touches.first { $0.id == id }?.point
    }

    private func finish(_ touches: [Touch]) { state = touches.isEmpty ? .idle : .blocked }

    private func inZone(_ edge: PadEdge, _ p: Point) -> Bool {
        guard settings.enabled.contains(edge) else { return false }
        switch edge {
        case .left: return p.x <= settings.sideWidth
        case .right: return p.x >= 1 - settings.sideWidth
        case .top: return p.y >= 1 - settings.topHeight
        case .bottom: return p.y <= settings.bottomHeight
        }
    }

    private func begin(id: Int, start: Point, now: Point) -> [GestureEvent] {
        let dx = (now.x - start.x) * settings.aspect
        let dy = now.y - start.y
        guard (dx * dx + dy * dy).squareRoot() > slop else { return [] }

        // Direction settles corners: vertical means a side edge, horizontal means top or bottom.
        if abs(dy) >= abs(dx) {
            for edge in [PadEdge.left, .right] where inZone(edge, start) {
                state = .sliding(id: id, edge: edge, last: now.y)
                return []
            }
        } else if inZone(.top, start) {
            let index = buttonIndex(now)
            state = .buttons(id: id, index: index)
            return [.hover(index)]
        } else if inZone(.bottom, start) {
            state = .skipping(id: id, anchor: now.x)
            return []
        }
        state = .drawing(id: id, points: [start, now])
        return []
    }

    private func tap(at p: Point) -> [GestureEvent] {
        guard inZone(.top, p) else { return [] }
        return p.x >= 1 - settings.sideWidth ? [.tapCorner] : [.tapTop]
    }

    /// Sliding well below the row cancels, so a change of mind is always possible.
    private func buttonIndex(_ p: Point) -> Int? {
        guard p.y >= 1 - settings.topHeight * 2, settings.buttonCount > 0 else { return nil }
        return min(settings.buttonCount - 1, max(0, Int(p.x * Double(settings.buttonCount))))
    }
}
