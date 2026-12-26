import AppKit
import EdgeCore
import SwiftUI

@MainActor
final class HUDModel: ObservableObject {
    @Published var config = Config()
    @Published var touch: Point?
    @Published var trail: [Point] = []
    @Published var activeEdge: PadEdge?
    @Published var hovered: Int?
    @Published var volume: Double?
    @Published var brightness: Double?
    @Published var muted = false
    @Published var message: String?
    @Published var symbol = ""

    func reset(volume: Double?, brightness: Double?, muted: Bool) {
        touch = nil; trail = []; activeEdge = nil; hovered = nil; message = nil
        self.volume = volume; self.brightness = brightness; self.muted = muted
    }

    func say(_ text: String, _ symbol: String) { message = text; self.symbol = symbol }
}

/// Every edge has its own icon and position, so color is never the only cue.
/// Blue, amber, violet and green stay apart in the common types of color blindness.
extension PadEdge {
    var tint: Color {
        switch self {
        case .right: return Color(red: 0.34, green: 0.71, blue: 0.95)
        case .left: return Color(red: 0.96, green: 0.72, blue: 0.20)
        case .top: return Color(red: 0.80, green: 0.62, blue: 0.96)
        case .bottom: return Color(red: 0.25, green: 0.80, blue: 0.62)
        }
    }
}

struct HUDView: View {
    @ObservedObject var model: HUDModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let size = CGSize(width: 440, height: 275)
    private let side: CGFloat = 46
    private let row: CGFloat = 50

    private var volumeEdge: PadEdge { model.config.swapSides ? .left : .right }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(Color(white: 0.09).opacity(0.94))
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
            if model.config.edges.contains(.left) { slider(.left).frame(maxWidth: .infinity, alignment: .leading) }
            if model.config.edges.contains(.right) { slider(.right).frame(maxWidth: .infinity, alignment: .trailing) }
            if model.config.edges.contains(.top) { buttons.frame(maxHeight: .infinity, alignment: .top) }
            if model.config.edges.contains(.bottom) { skipBar.frame(maxHeight: .infinity, alignment: .bottom) }
            center
            drawing
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .foregroundStyle(.white)
        .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.85), value: model.activeEdge)
        .animation(reduceMotion ? nil : .spring(response: 0.2, dampingFraction: 0.85), value: model.hovered)
        .environment(\.colorScheme, .dark)
    }

    private func glow(_ edge: PadEdge) -> Double { model.activeEdge == edge ? 1 : 0.45 }

    private func slider(_ edge: PadEdge) -> some View {
        let isVolume = edge == volumeEdge
        let value = isVolume ? model.volume : model.brightness
        let silent = isVolume && model.muted
        let icon = isVolume ? (silent ? "speaker.slash.fill" : "speaker.wave.2.fill") : "sun.max.fill"
        return VStack(spacing: 7) {
            Image(systemName: icon).font(.system(size: 13, weight: .semibold)).frame(height: 16)
            GeometryReader { g in
                ZStack(alignment: .bottom) {
                    Capsule().fill(edge.tint.opacity(0.22))
                    Capsule().fill(edge.tint.opacity(silent ? 0.3 : 1))
                        .frame(height: max(6, g.size.height * (value ?? 0)))
                }
            }
            .frame(width: model.activeEdge == edge ? 12 : 6)
            Text(value.map { "\(Int(($0 * 100).rounded()))" } ?? "–")
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
        }
        .frame(width: side)
        .padding(.vertical, row + 6)
        .shadow(color: edge.tint.opacity(glow(edge)), radius: model.activeEdge == edge ? 14 : 6)
    }

    private var buttons: some View {
        HStack(spacing: 6) {
            ForEach(Array(model.config.buttons.enumerated()), id: \.offset) { index, action in
                let on = model.hovered == index
                Image(systemName: action.kind.symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(on ? Color.black : .white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(on ? PadEdge.top.tint : PadEdge.top.tint.opacity(0.2)))
            }
        }
        .padding(10)
        .frame(height: row + 6)
        .shadow(color: PadEdge.top.tint.opacity(glow(.top) * 0.6), radius: 6)
    }

    private var skipBar: some View {
        HStack(spacing: 12) {
            Image(systemName: "gobackward")
            Capsule().fill(PadEdge.bottom.tint).frame(height: model.activeEdge == .bottom ? 10 : 5)
            Image(systemName: "goforward")
        }
        .font(.system(size: 14, weight: .semibold))
        .padding(.horizontal, side + 14)
        .frame(height: row)
        .shadow(color: PadEdge.bottom.tint.opacity(glow(.bottom)), radius: 8)
    }

    private var caption: (text: String, symbol: String?) {
        if let i = model.hovered, model.config.buttons.indices.contains(i) {
            return ("Lift for \(model.config.buttons[i].title)", nil)
        }
        if let message = model.message { return (message, model.symbol) }
        return ("Slide an edge or draw a shape", nil)
    }

    @ViewBuilder private var center: some View {
        if model.trail.isEmpty {
            VStack(spacing: 8) {
                if let symbol = caption.symbol { Image(systemName: symbol).font(.system(size: 28, weight: .medium)) }
                Text(caption.text)
                    .font(.system(size: 14, weight: .medium))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            .frame(width: Self.size.width - side * 2 - 40)
        }
    }

    private var drawing: some View {
        Canvas { context, size in
            func place(_ p: Point) -> CGPoint { CGPoint(x: p.x * size.width, y: (1 - p.y) * size.height) }
            if model.trail.count > 1 {
                var path = Path()
                path.addLines(model.trail.map(place))
                context.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            }
            if let touch = model.touch {
                let c = place(touch)
                let dot = Path(ellipseIn: CGRect(x: c.x - 11, y: c.y - 11, width: 22, height: 22))
                context.fill(dot, with: .color(.white.opacity(0.35)))
                context.stroke(dot, with: .color(.white), lineWidth: 2)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}

/// A floating panel that never takes focus or clicks.
@MainActor
final class HUDWindow {
    let model = HUDModel()
    private lazy var panel: NSPanel = {
        let margin: CGFloat = 30
        let size = CGSize(width: HUDView.size.width + margin * 2, height: HUDView.size.height + margin * 2)
        let p = NSPanel(contentRect: CGRect(origin: .zero, size: size),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .screenSaver
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        p.contentView = NSHostingView(rootView: HUDView(model: model).padding(margin))
        return p
    }()

    func show() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let area = screen?.visibleFrame else { return }
        panel.setFrameOrigin(CGPoint(x: area.midX - panel.frame.width / 2, y: area.minY + 30))
        fade(to: 1)
        panel.orderFrontRegardless()
    }

    func hide() {
        guard panel.isVisible else { return }
        fade(to: 0)
    }

    private func fade(to alpha: CGFloat) {
        if alpha == 1, !panel.isVisible { panel.alphaValue = 0 }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : (alpha == 1 ? 0.12 : 0.25)
            panel.animator().alphaValue = alpha
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, alpha == 0, self.panel.alphaValue == 0 else { return }
                self.panel.orderOut(nil)
            }
        })
    }
}
