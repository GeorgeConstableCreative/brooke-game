import AppKit
import EdgeCore

extension ActionKind {
    var label: String {
        switch self {
        case .none: return "Do nothing"
        case .playPause: return "Play / Pause"
        case .mute: return "Mute"
        case .nextTrack: return "Next track"
        case .previousTrack: return "Previous track"
        case .screenshot: return "Screenshot"
        case .missionControl: return "Mission Control"
        case .lockScreen: return "Lock screen"
        case .openApp: return "Open an app"
        case .openURL: return "Open a website"
        case .runShortcut: return "Run a Shortcut"
        case .keystroke: return "Press keys"
        }
    }

    var symbol: String {
        switch self {
        case .none: return "circle.dashed"
        case .playPause: return "playpause.fill"
        case .mute: return "speaker.slash.fill"
        case .nextTrack: return "forward.end.fill"
        case .previousTrack: return "backward.end.fill"
        case .screenshot: return "camera.viewfinder"
        case .missionControl: return "rectangle.3.group"
        case .lockScreen: return "lock.fill"
        case .openApp: return "app.fill"
        case .openURL: return "globe"
        case .runShortcut: return "bolt.fill"
        case .keystroke: return "keyboard"
        }
    }
}

extension ActionSpec {
    /// What this action is called on screen, for example "Safari" rather than "Open an app".
    var title: String {
        guard !value.isEmpty else { return kind.label }
        switch kind {
        case .openApp: return URL(fileURLWithPath: value).deletingPathExtension().lastPathComponent
        case .openURL: return url?.host ?? value
        case .runShortcut, .keystroke: return value
        default: return kind.label
        }
    }

    var url: URL? {
        let text = value.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        return URL(string: text.contains("://") ? text : "https://" + text)
    }

    /// Returns what went wrong, or nil if the action was started.
    @MainActor func run() -> String? {
        switch kind {
        case .none: return nil
        case .playPause: MediaKey.play.press()
        case .nextTrack: MediaKey.next.press()
        case .previousTrack: MediaKey.previous.press()
        case .mute: toggleMute()
        case .screenshot: Keyboard.press(21, [.maskCommand, .maskShift])
        case .lockScreen: Keyboard.press(12, [.maskCommand, .maskControl])
        case .missionControl: return open(URL(fileURLWithPath: "/System/Applications/Mission Control.app"))
        case .openApp:
            guard !value.isEmpty else { return "No app chosen" }
            return open(URL(fileURLWithPath: value))
        case .openURL:
            guard let url, NSWorkspace.shared.open(url) else { return "Can't open that address" }
        case .runShortcut:
            guard !value.isEmpty else { return "No Shortcut chosen" }
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            process.arguments = ["run", value]
            do { try process.run() } catch { return "Can't run that Shortcut" }
        case .keystroke:
            guard !value.isEmpty else { return "No keys recorded" }
            Keyboard.press(keyCode, CGEventFlags(rawValue: modifiers))
        }
        return nil
    }

    @MainActor private func open(_ app: URL) -> String? {
        guard FileManager.default.fileExists(atPath: app.path) else { return "App not found" }
        NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
        return nil
    }
}

@MainActor func toggleMute() {
    if let muted = Volume.isMuted { Volume.isMuted = !muted } else { MediaKey.mute.press() }
}
