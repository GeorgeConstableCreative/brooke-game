import Foundation

public enum BuiltInShape: String, Codable, CaseIterable {
    case circle, square, triangle, check, vee, caret, zed, ess, ell

    /// Corner points in real proportions, y up.
    public var outline: [Point] {
        switch self {
        case .circle:
            return (0...48).map { let a = Double($0) / 48 * 2 * .pi; return Point(cos(a), sin(a)) }
        case .square: return [Point(0, 0), Point(0, 1), Point(1, 1), Point(1, 0), Point(0, 0)]
        case .triangle: return [Point(0, 0), Point(0.5, 0.87), Point(1, 0), Point(0, 0)]
        case .check: return [Point(0, 0.4), Point(0.35, 0), Point(1, 1)]
        case .vee: return [Point(0, 1), Point(0.5, 0), Point(1, 1)]
        case .caret: return [Point(0, 0), Point(0.5, 1), Point(1, 0)]
        case .zed: return [Point(0, 1), Point(1, 1), Point(0, 0), Point(1, 0)]
        case .ess:
            let top = (0...20).map { i -> Point in
                let a = (30 + 240 * Double(i) / 20) * .pi / 180
                return Point(0.5 + 0.3 * cos(a), 0.75 + 0.25 * sin(a))
            }
            let bottom = (1...20).map { i -> Point in
                let a = (90 - 240 * Double(i) / 20) * .pi / 180
                return Point(0.5 + 0.3 * cos(a), 0.25 + 0.25 * sin(a))
            }
            return top + bottom
        case .ell: return [Point(0, 1), Point(0, 0), Point(0.7, 0)]
        }
    }

    var isClosed: Bool { self == .circle || self == .square || self == .triangle }
}

public struct ShapeMatch: Equatable {
    public var id: String
    public var score: Double
}

/// Matches one stroke against templates by comparing evenly spaced points.
/// Size and position do not matter. Direction does, so V and an upside-down V stay different.
public struct ShapeRecognizer {
    private struct Template { let id: String; let vector: [Double] }

    private static let count = 64
    private static let maxTurn = 15 * Double.pi / 180
    private var templates: [Template] = []
    public var threshold = 0.88

    public init() {}

    public mutating func add(_ shape: BuiltInShape, id: String) {
        guard shape.isClosed else { add(points: shape.outline, id: id); return }
        // A closed shape can be started anywhere and drawn either way around.
        let ring = Array(Self.resample(shape.outline, Self.count + 1).dropLast())
        for start in stride(from: 0, to: Self.count, by: 4) {
            let turned = Array(ring[start...] + ring[..<start]) + [ring[start]]
            add(points: turned, id: id)
            add(points: turned.reversed(), id: id)
        }
    }

    public mutating func add(points: [Point], id: String) {
        guard let v = Self.vector(points) else { return }
        templates.append(Template(id: id, vector: v))
    }

    /// `points` must be in real proportions. Use `scaled` for raw trackpad positions.
    public func recognize(_ points: [Point]) -> ShapeMatch? {
        guard Self.length(points) > 0.25, let v = Self.vector(points) else { return nil }
        let best = templates
            .map { ShapeMatch(id: $0.id, score: Self.similarity($0.vector, v)) }
            .max { $0.score < $1.score }
        guard let best, best.score >= threshold else { return nil }
        return best
    }

    public static func scaled(_ points: [Point], aspect: Double) -> [Point] {
        points.map { Point($0.x * aspect, $0.y) }
    }

    // MARK: - Math

    static func length(_ p: [Point]) -> Double {
        zip(p, p.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
    }

    static func resample(_ points: [Point], _ n: Int) -> [Point] {
        let total = length(points)
        guard points.count > 1, total > 0 else { return [] }
        let step = total / Double(n - 1)
        var out = [points[0]]
        var walked = 0.0
        for (a, b) in zip(points, points.dropFirst()) {
            let d = hypot(b.x - a.x, b.y - a.y)
            guard d > 0 else { continue }
            while out.count < n, Double(out.count) * step <= walked + d + 1e-9 {
                let t = (Double(out.count) * step - walked) / d
                out.append(Point(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t))
            }
            walked += d
        }
        while out.count < n { out.append(points[points.count - 1]) }
        return out
    }

    /// Centered and scaled to unit length.
    static func vector(_ points: [Point]) -> [Double]? {
        let r = resample(points, count)
        guard r.count == count else { return nil }
        let cx = r.reduce(0) { $0 + $1.x } / Double(count)
        let cy = r.reduce(0) { $0 + $1.y } / Double(count)
        let v = r.flatMap { [$0.x - cx, $0.y - cy] }
        let m = v.reduce(0) { $0 + $1 * $1 }.squareRoot()
        return m > 0 ? v.map { $0 / m } : nil
    }

    /// 1.0 is identical. Allows a small tilt.
    static func similarity(_ t: [Double], _ p: [Double]) -> Double {
        var a = 0.0, b = 0.0
        for i in stride(from: 0, to: t.count, by: 2) {
            a += t[i] * p[i] + t[i + 1] * p[i + 1]
            b += t[i] * p[i + 1] - t[i + 1] * p[i]
        }
        let turn = min(maxTurn, max(-maxTurn, atan2(b, a)))
        return a * cos(turn) + b * sin(turn)
    }
}
