import AppKit
import EdgeCore
import SwiftUI

private struct IconView: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 185, style: .continuous).fill(Color(white: 0.1))
            RoundedRectangle(cornerRadius: 70, style: .continuous).strokeBorder(Color.white.opacity(0.25), lineWidth: 10)
                .frame(width: 600, height: 420)
            bar(.left, 34, 230).offset(x: -245)
            bar(.right, 34, 230).offset(x: 245)
            bar(.top, 340, 34).offset(y: -155)
            bar(.bottom, 340, 34).offset(y: 155)
        }
        .frame(width: 824, height: 824)
        .frame(width: 1024, height: 1024)
    }

    private func bar(_ edge: PadEdge, _ w: CGFloat, _ h: CGFloat) -> some View {
        Capsule().fill(edge.tint).frame(width: w, height: h).shadow(color: edge.tint, radius: 28)
    }
}

@MainActor
func renderImages(to folder: URL) {
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

    func write(_ rep: NSBitmapImageRep?, _ name: String) {
        guard let data = rep?.representation(using: .png, properties: [:]) else { fatalError("Could not render \(name)") }
        do { try data.write(to: folder.appendingPathComponent(name + ".png")) } catch { fatalError("\(error)") }
    }

    func render(_ view: some View, _ name: String, scale: CGFloat = 2) {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        write(renderer.cgImage.map { NSBitmapImageRep(cgImage: $0) }, name)
    }

    render(IconView(), "icon", scale: 1)

    func hud(_ name: String, _ change: (HUDModel) -> Void) {
        let model = HUDModel()
        model.reset(volume: 0.62, brightness: 0.8, muted: false)
        change(model)
        render(HUDView(model: model).padding(30).background(Color(white: 0.55)), name)
    }
    hud("hud-idle") { _ in }
    hud("hud-volume") { $0.activeEdge = .right; $0.touch = Point(0.95, 0.6) }
    hud("hud-buttons") { $0.activeEdge = .top; $0.hovered = 2; $0.touch = Point(0.62, 0.92) }
    hud("hud-shape") {
        $0.trail = BuiltInShape.circle.outline.dropLast(5).map { Point(0.5 + $0.x * 0.15, 0.5 + $0.y * 0.24) }
        $0.touch = $0.trail.last
    }
    hud("hud-result") { $0.say("Circle: Mission Control", "rectangle.3.group") }

    let store = ConfigStore(persists: false)
    store.hasPermission = true
    store.trackpads = 1
    for (look, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
        for tab in SettingsView.Tab.allCases {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(store: store, tab: tab)))
            window.appearance = NSAppearance(named: appearance)
            window.orderFrontRegardless()
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            guard let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
            view.cacheDisplay(in: view.bounds, to: rep)
            write(rep, "settings-\(tab.rawValue.lowercased())-\(look)")
            window.orderOut(nil)
        }
    }
}
