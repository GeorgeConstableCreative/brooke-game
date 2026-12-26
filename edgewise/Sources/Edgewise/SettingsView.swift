import AppKit
import EdgeCore
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    enum Tab: String, CaseIterable { case general = "General", edges = "Edges", buttons = "Buttons", shapes = "Shapes" }

    @ObservedObject var store: ConfigStore
    @State var tab = Tab.general

    var body: some View {
        VStack(spacing: 0) {
            Picker("Section", selection: $tab) {
                ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding([.horizontal, .top], 20)

            Form {
                if !store.hasPermission { PermissionNotice() }
                switch tab {
                case .general: GeneralSection(store: store)
                case .edges: EdgesSection(config: $store.config)
                case .buttons: ButtonsSection(config: $store.config)
                case .shapes: ShapesSection(config: $store.config)
                }
            }
            .formStyle(.grouped)
        }
        .frame(width: 560, height: 580)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

private struct FooterText<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct PermissionNotice: View {
    var body: some View {
        Section {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "hand.raised.fill").font(.title2).foregroundStyle(.orange).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Edgewise needs Accessibility access").font(.headline)
                    Text("It is used to notice your hold key and pause the pointer while you hold it. Turn on Edgewise in the list, and this message goes away.")
                        .foregroundStyle(.secondary)
                    Button("Open System Settings") { requestAccessibility() }
                }
            }
        }
    }
}

@MainActor func requestAccessibility() {
    // Asking first adds Edgewise to the list, so there is something to switch on.
    _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
        NSWorkspace.shared.open(url)
    }
}

private struct GeneralSection: View {
    @ObservedObject var store: ConfigStore
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginProblem: String?

    var body: some View {
        Section {
            Toggle("Turn on Edgewise", isOn: $store.config.enabled)
            Picker("Hold key", selection: $store.config.holdKey) {
                ForEach(HoldKey.allCases, id: \.self) { Text($0.label).tag($0) }
            }
        } footer: {
            FooterText {
                Text(store.config.holdKey == .globe
                     ? "If the emoji picker opens, set \u{201C}Press 🌐 key to\u{201D} to \u{201C}Do Nothing\u{201D} in Keyboard settings."
                     : "Hold this key to use the edges. Let go and the trackpad is back to normal.")
            }
        }
        Section {
            Toggle("Show the trackpad on screen while holding", isOn: $store.config.showHUD)
            Toggle("Haptic feedback", isOn: $store.config.haptics)
            Toggle("Open at login", isOn: Binding(get: { opensAtLogin }, set: setLogin))
            if let loginProblem { Text(loginProblem).foregroundStyle(.secondary) }
        }
        Section {
            LabeledContent("Trackpads found", value: "\(store.trackpads)")
        } footer: {
            FooterText {
                if store.trackpads == 0 {
                    Text("Connect a trackpad, then choose Reconnect Trackpad from the Edgewise menu.")
                }
            }
        }
    }

    private func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginProblem = nil
        } catch {
            loginProblem = "Couldn't change this. Move Edgewise to your Applications folder and try again."
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }
}

private struct EdgesSection: View {
    @Binding var config: Config

    var body: some View {
        Section("Use these edges") {
            toggle(.right, config.swapSides ? "Right: brightness" : "Right: volume")
            toggle(.left, config.swapSides ? "Left: volume" : "Left: brightness")
            toggle(.top, "Top: your buttons, tap to pause, tap the right corner to mute")
            toggle(.bottom, "Bottom: skip through a video")
        }
        Section {
            Toggle("Swap volume and brightness", isOn: $config.swapSides)
            LabeledContent("Slide speed") {
                Slider(value: $config.sensitivity, in: 0.5...2.5) { Text("Slide speed") } minimumValueLabel: {
                    Text("Slow")
                } maximumValueLabel: {
                    Text("Fast")
                }
                .labelsHidden()
            }
        }
        Section {
            Picker("Skip with", selection: $config.skipKeys) {
                Text("Arrow keys").tag(SkipKeys.arrows)
                Text("J and L").tag(SkipKeys.jAndL)
            }
        } footer: {
            FooterText {
                Text("Arrow keys work in most players. On YouTube they skip 5 seconds, and J and L skip 10. Click the video once first so it receives the keys.")
            }
        }
    }

    private func toggle(_ edge: PadEdge, _ title: String) -> some View {
        Toggle(title, isOn: Binding(
            get: { config.edges.contains(edge) },
            set: { if $0 { config.edges.insert(edge) } else { config.edges.remove(edge) } }))
    }
}

private struct ButtonsSection: View {
    @Binding var config: Config

    var body: some View {
        Section {
            ForEach(config.buttons.indices, id: \.self) { i in
                ActionEditor(title: "Button \(i + 1)", action: Binding(
                    get: { config.buttons.indices.contains(i) ? config.buttons[i] : ActionSpec(.none) },
                    set: { if config.buttons.indices.contains(i) { config.buttons[i] = $0 } }))
            }
            Stepper("Number of buttons: \(config.buttons.count)", value: Binding(
                get: { config.buttons.count },
                set: { n in
                    while config.buttons.count < n { config.buttons.append(ActionSpec(.none)) }
                    if config.buttons.count > n { config.buttons.removeLast(config.buttons.count - n) }
                }), in: 2...6)
        } footer: {
            FooterText {
                Text("Buttons run left to right along the top edge. Slide across, then lift to run one. Slide down to cancel.")
            }
        }
    }
}

private struct ShapesSection: View {
    @Binding var config: Config
    @State private var isDrawing = false

    var body: some View {
        Section {
            ForEach($config.shapes) { $shape in
                HStack(alignment: .top, spacing: 12) {
                    ShapeIcon(points: shape.outline).frame(width: 26, height: 26).accessibilityHidden(true)
                    ActionEditor(title: shape.name, action: $shape.action)
                    if shape.builtIn == nil {
                        Button { config.shapes.removeAll { $0.id == shape.id } } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Delete \(shape.name)")
                    }
                }
            }
            Button("Draw Your Own Shape…") { isDrawing = true }
        } footer: {
            FooterText {
                Text("Draw in the middle of the trackpad in one stroke. Shapes set to \u{201C}Do nothing\u{201D} are ignored.")
            }
        }
        .sheet(isPresented: $isDrawing) {
            NewShapeSheet { config.shapes.append($0) }
        }
    }
}

struct ShapeIcon: View {
    let points: [Point]

    var body: some View {
        Canvas { context, size in
            guard let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
                  let minY = points.map(\.y).min(), let maxY = points.map(\.y).max() else { return }
            let scale = (min(size.width, size.height) - 6) / max(maxX - minX, maxY - minY, 0.0001)
            let left = (size.width - (maxX - minX) * scale) / 2, top = (size.height - (maxY - minY) * scale) / 2
            var path = Path()
            path.addLines(points.map { CGPoint(x: left + ($0.x - minX) * scale, y: top + (maxY - $0.y) * scale) })
            context.stroke(path, with: .color(.primary), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
        }
    }
}

private struct NewShapeSheet: View {
    var onSave: (ShapeBinding) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var line: [CGPoint] = []

    private var isLongEnough: Bool {
        var length: CGFloat = 0
        for (a, b) in zip(line, line.dropFirst()) { length += hypot(b.x - a.x, b.y - a.y) }
        return length > 60
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Draw your shape").font(.headline)
            Text("Click and drag in one stroke. Start where you plan to start on the trackpad.").foregroundStyle(.secondary)
            Canvas { context, _ in
                var path = Path()
                path.addLines(line)
                context.stroke(path, with: .color(.accentColor), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            }
            .frame(width: 384, height: 240)
            .background(RoundedRectangle(cornerRadius: 14).fill(.quaternary))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                if drag.translation == .zero { line = [] }
                line.append(drag.location)
            })
            .accessibilityLabel("Drawing area")
            TextField("Name", text: $name)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Add Shape") {
                    let points = line.map { Point(Double($0.x) / 240, 1 - Double($0.y) / 240) }
                    onSave(ShapeBinding(id: UUID().uuidString, name: name.isEmpty ? "My shape" : name, points: points, action: ActionSpec(.none)))
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!isLongEnough)
            }
        }
        .padding(20)
        .frame(width: 424)
    }
}

// MARK: - Choosing an action

private struct ActionEditor: View {
    let title: String
    @Binding var action: ActionSpec

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker(title, selection: Binding(get: { action.kind }, set: { action = ActionSpec($0) })) {
                ForEach(ActionKind.allCases, id: \.self) { Label($0.label, systemImage: $0.symbol).tag($0) }
            }
            switch action.kind {
            case .openApp:
                HStack {
                    Text(action.value.isEmpty ? "No app chosen" : action.title).foregroundStyle(.secondary)
                    Spacer()
                    Button("Choose App…", action: chooseApp)
                }
            case .openURL: TextField("Web address", text: $action.value, prompt: Text("example.com"))
            case .runShortcut: TextField("Shortcut name", text: $action.value, prompt: Text("Exactly as it appears in Shortcuts"))
            case .keystroke: KeyRecorder(action: $action)
            default: EmptyView()
            }
        }
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        if panel.runModal() == .OK, let url = panel.url { action.value = url.path }
    }
}

private struct KeyRecorder: View {
    @Binding var action: ActionSpec
    @State private var monitor: Any?

    var body: some View {
        HStack {
            Text(action.value.isEmpty ? "No keys recorded" : action.value).foregroundStyle(.secondary)
            Spacer()
            Button(monitor == nil ? "Record Keys" : "Press keys now…") { monitor == nil ? record() : stop() }
        }
        .onDisappear(perform: stop)
    }

    private func record() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift, .function])
            action = ActionSpec(.keystroke, value: Self.describe(event, flags), keyCode: event.keyCode, modifiers: UInt64(flags.rawValue))
            stop()
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private static let named: [UInt16: String] = [
        36: "Return", 48: "Tab", 49: "Space", 51: "Delete", 53: "Esc", 123: "←", 124: "→", 125: "↓", 126: "↑",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
    ]

    private static func describe(_ event: NSEvent, _ flags: NSEvent.ModifierFlags) -> String {
        let symbols: [(NSEvent.ModifierFlags, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        let key = named[event.keyCode] ?? event.charactersIgnoringModifiers?.uppercased() ?? "Key \(event.keyCode)"
        return symbols.filter { flags.contains($0.0) }.map(\.1).joined() + key
    }
}
