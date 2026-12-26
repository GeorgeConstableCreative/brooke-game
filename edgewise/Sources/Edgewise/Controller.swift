import AppKit
import CMultitouch
import EdgeCore

@MainActor
final class ConfigStore: ObservableObject {
    @Published var config: Config { didSet { if config != oldValue { save(); onChange() } } }
    @Published var hasPermission = false
    @Published var trackpads = 0
    var onChange: () -> Void = {}

    private static let key = "config"
    private let persists: Bool

    init(persists: Bool = true) {
        self.persists = persists
        config = (persists ? UserDefaults.standard.data(forKey: Self.key) : nil)
            .flatMap { try? JSONDecoder().decode(Config.self, from: $0) } ?? Config()
    }

    private func save() {
        guard persists, let data = try? JSONEncoder().encode(config) else { return }
        UserDefaults.standard.set(data, forKey: Self.key)
    }
}

/// Joins the hold key, the trackpad, the gesture engine and the on-screen display.
@MainActor
final class Controller {
    static private(set) weak var current: Controller?

    let store: ConfigStore
    private let monitor = HoldMonitor()
    private let engine = GestureEngine()
    private let hud = HUDWindow()
    private var recognizer = ShapeRecognizer()
    private var aspect = 1.6
    private var isActive = false
    private var activeDevice: Int?
    private var trail: [Point] = []
    private var watchdog: Timer?
    private var permissionTimer: Timer?
    private var showHUD: DispatchWorkItem?
    /// Leftover movement for outputs that can only be stepped with media keys.
    private var carry: [PadEdge: Double] = [:]

    init(store: ConfigStore) {
        self.store = store
        Controller.current = self
        monitor.onPress = { [weak self] in self?.activate() }
        monitor.onRelease = { [weak self] in self?.deactivate() }
        monitor.onInterrupted = { [weak self] in self?.deactivate() }
        store.onChange = { [weak self] in self?.applyConfig() }
        applyConfig()
    }

    func start() {
        reconnect()
        checkPermission()
        // Permission can be granted or removed at any time in System Settings.
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkPermission() }
        }
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            // The trackpad takes a moment to come back after sleep.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                MainActor.assumeIsolated { Controller.current?.reconnect() }
            }
        }
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { Controller.current?.deactivate() }
            }
        }
    }

    func shutDown() {
        deactivate()
        monitor.stop()
        EWStop()
    }

    func reconnect() { store.trackpads = Int(EWStart(frameHandler)) }

    private func checkPermission() {
        let trusted = AXIsProcessTrusted()
        if trusted, !monitor.isRunning {
            store.hasPermission = monitor.start()
        } else if !trusted {
            if monitor.isRunning { deactivate(); monitor.stop() }
            if store.hasPermission { store.hasPermission = false }
        }
    }

    private func applyConfig() {
        if isActive { deactivate() }
        monitor.holdKey = store.config.holdKey
        engine.settings = store.config.engineSettings(aspect: aspect)
        recognizer = store.config.recognizer()
        hud.model.config = store.config
    }

    // MARK: - Holding the key

    private func activate() {
        // A click already in progress keeps working as usual.
        let clicking = CGEventSource.buttonState(.combinedSessionState, button: .left)
        guard store.config.enabled, !isActive, !clicking else { return }
        isActive = true
        activeDevice = nil
        trail = []
        carry = [:]
        engine.reset()
        monitor.beginCapture()
        EWSetActive(true)
        hud.model.reset(volume: Volume.level, brightness: Brightness.level, muted: Volume.isMuted ?? false)

        // A short wait stops the display flashing when the key is used for an ordinary shortcut.
        if store.config.showHUD {
            let work = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.isActive else { return }
                    self.hud.show()
                }
            }
            showHUD = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
        }
        watchdog = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.monitor.checkStillHeld() }
        }
    }

    private func deactivate() {
        guard isActive else { return }
        isActive = false
        EWSetActive(false)
        monitor.endCapture()
        watchdog?.invalidate()
        showHUD?.cancel()
        engine.reset()
        hud.hide()
    }

    // MARK: - Trackpad

    fileprivate func frame(device: Int, aspect: Double, touches: [Touch], time: Double) {
        guard isActive else { return }
        // With two trackpads, stay with whichever one was touched first.
        if let activeDevice, activeDevice != device { return }
        if touches.isEmpty { activeDevice = nil } else { activeDevice = device }

        if aspect != self.aspect {
            self.aspect = aspect
            engine.settings.aspect = aspect
        }
        let events = engine.update(touches, time: time)
        let model = hud.model
        model.touch = touches.first?.point
        model.activeEdge = engine.activeEdge
        if engine.isDrawing, let p = touches.first?.point {
            trail.append(p)
            model.trail = trail
        }
        events.forEach(handle)
    }

    private func handle(_ event: GestureEvent) {
        let config = store.config
        switch event {
        case .slide(let edge, let delta):
            let amount = delta * config.sensitivity
            if (edge == .right) != config.swapSides { changeVolume(amount) } else { changeBrightness(amount) }
        case .skip(let direction):
            let code: UInt16
            switch config.skipKeys {
            case .arrows: code = direction > 0 ? 124 : 123
            case .jAndL: code = direction > 0 ? 37 : 38
            }
            // Real arrow keys carry these two flags, and some players check for them.
            Keyboard.press(code, config.skipKeys == .arrows ? [.maskNumericPad, .maskSecondaryFn] : [])
            hud.model.say(direction > 0 ? "Forward" : "Back", direction > 0 ? "goforward" : "gobackward")
            tick()
        case .hover(let index):
            hud.model.hovered = index
            if index != nil { tick() }
        case .run(let index):
            guard config.buttons.indices.contains(index) else { return }
            perform(config.buttons[index])
        case .tapTop:
            perform(ActionSpec(.playPause))
        case .tapCorner:
            toggleMute()
            hud.model.muted = Volume.isMuted ?? false
            hud.model.say(hud.model.muted ? "Muted" : "Sound on", hud.model.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
            tick()
        case .drawing(let points):
            trail = []
            let match = recognizer.recognize(ShapeRecognizer.scaled(points, aspect: aspect))
            if let match, let shape = config.shapes.first(where: { $0.id == match.id }) {
                perform(shape.action, prefix: shape.name)
            } else {
                hud.model.say("No matching shape", "questionmark")
            }
            hud.model.trail = []
        }
    }

    private func perform(_ action: ActionSpec, prefix: String? = nil) {
        tick()
        if let problem = action.run() {
            hud.model.say(problem, "exclamationmark.triangle.fill")
        } else {
            hud.model.say([prefix, action.title].compactMap { $0 }.joined(separator: ": "), action.kind.symbol)
        }
    }

    private func changeVolume(_ amount: Double) {
        guard let now = Volume.level else { return step(.right, amount, up: .volumeUp, down: .volumeDown) }
        // Track the target here: some devices round the value, which would swallow slow movement.
        let base = hud.model.volume.flatMap { abs($0 - now) < 0.05 ? $0 : nil } ?? now
        let next = min(1, max(0, base + amount))
        if amount > 0, Volume.isMuted == true { Volume.isMuted = false; hud.model.muted = false }
        Volume.level = next
        limitTick(from: base, to: next)
        hud.model.volume = next
    }

    private func changeBrightness(_ amount: Double) {
        guard let now = Brightness.level else { return step(.left, amount, up: .brightnessUp, down: .brightnessDown) }
        let base = hud.model.brightness.flatMap { abs($0 - now) < 0.05 ? $0 : nil } ?? now
        let next = min(1, max(0, base + amount))
        Brightness.level = next
        limitTick(from: base, to: next)
        hud.model.brightness = next
    }

    private func step(_ edge: PadEdge, _ amount: Double, up: MediaKey, down: MediaKey) {
        var total = carry[edge, default: 0] + amount
        while abs(total) >= 1.0 / 16 {
            (total > 0 ? up : down).press()
            total -= total > 0 ? 1.0 / 16 : -1.0 / 16
        }
        carry[edge] = total
    }

    private func limitTick(from old: Double, to new: Double) {
        if old != new, new == 0 || new == 1 { tick() }
    }

    private func tick() {
        guard store.config.haptics else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }
}

/// Runs on the trackpad's own thread: copy the touches, then hand over to the main thread.
private func frameHandler(device: Int32, aspect: Float, touches: UnsafePointer<EWTouch>?, count: Int32, time: Double) {
    let copied = (0..<Int(count)).compactMap { i in
        touches.map { Touch(id: Int($0[i].id), x: Double($0[i].x), y: Double($0[i].y)) }
    }
    DispatchQueue.main.async {
        MainActor.assumeIsolated {
            Controller.current?.frame(device: Int(device), aspect: Double(aspect), touches: copied, time: time)
        }
    }
}
