import Foundation

public enum HoldKey: String, Codable, CaseIterable {
    case rightOption, rightCommand, leftControl, globe
}

public enum ActionKind: String, Codable, CaseIterable {
    case none, playPause, mute, nextTrack, previousTrack
    case screenshot, missionControl, lockScreen
    case openApp, openURL, runShortcut, keystroke
}

public struct ActionSpec: Codable, Equatable {
    public var kind: ActionKind
    /// App path, web address, Shortcut name, or the label of a keystroke.
    public var value: String
    public var keyCode: UInt16
    public var modifiers: UInt64

    public init(_ kind: ActionKind, value: String = "", keyCode: UInt16 = 0, modifiers: UInt64 = 0) {
        self.kind = kind; self.value = value; self.keyCode = keyCode; self.modifiers = modifiers
    }
}

public struct ShapeBinding: Codable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var builtIn: BuiltInShape?
    /// Points of a shape the user drew, in real proportions.
    public var points: [Point]
    public var action: ActionSpec

    public init(id: String, name: String, builtIn: BuiltInShape? = nil, points: [Point] = [], action: ActionSpec) {
        self.id = id; self.name = name; self.builtIn = builtIn; self.points = points; self.action = action
    }

    public var outline: [Point] { builtIn?.outline ?? points }
}

public enum SkipKeys: String, Codable, CaseIterable { case arrows, jAndL }

public struct Config: Codable, Equatable {
    public var enabled = true
    public var holdKey = HoldKey.rightOption
    public var edges: Set<PadEdge> = Set(PadEdge.allCases)
    public var swapSides = false
    public var sensitivity = 1.2
    public var skipKeys = SkipKeys.arrows
    public var showHUD = true
    public var haptics = true
    public var buttons: [ActionSpec] = [
        ActionSpec(.previousTrack), ActionSpec(.missionControl),
        ActionSpec(.screenshot), ActionSpec(.nextTrack),
    ]
    public var shapes: [ShapeBinding] = [
        ShapeBinding(id: "circle", name: "Circle", builtIn: .circle, action: ActionSpec(.missionControl)),
        ShapeBinding(id: "square", name: "Square", builtIn: .square, action: ActionSpec(.screenshot)),
        ShapeBinding(id: "triangle", name: "Triangle", builtIn: .triangle, action: ActionSpec(.playPause)),
        ShapeBinding(id: "check", name: "Check mark", builtIn: .check, action: ActionSpec(.none)),
        ShapeBinding(id: "vee", name: "V", builtIn: .vee, action: ActionSpec(.none)),
        ShapeBinding(id: "caret", name: "Upside-down V", builtIn: .caret, action: ActionSpec(.none)),
        ShapeBinding(id: "zed", name: "Z", builtIn: .zed, action: ActionSpec(.none)),
        ShapeBinding(id: "ess", name: "S", builtIn: .ess, action: ActionSpec(.none)),
        ShapeBinding(id: "ell", name: "L", builtIn: .ell, action: ActionSpec(.lockScreen)),
    ]

    public init() {}

    public func engineSettings(aspect: Double) -> EngineSettings {
        var s = EngineSettings()
        s.buttonCount = buttons.count
        s.enabled = edges
        s.aspect = aspect
        return s
    }

    /// Shapes with no action are left out, so they can never be matched by mistake.
    public func recognizer() -> ShapeRecognizer {
        var r = ShapeRecognizer()
        for shape in shapes where shape.action.kind != .none {
            if let builtIn = shape.builtIn { r.add(builtIn, id: shape.id) } else { r.add(points: shape.points, id: shape.id) }
        }
        return r
    }
}
