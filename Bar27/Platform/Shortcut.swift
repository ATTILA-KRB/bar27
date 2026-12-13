import KeyboardShortcuts
import OSLog

extension KeyboardShortcuts.Name {
    /// Reveals or hides the "Hidden" section. Default: ⌃⌥⌘B; the user changes it in Settings > General.
    static let toggle = Self("toggle", initial: .init(.b, modifiers: [.control, .option, .command]))
}

/// Global shortcut (Carbon hot key under the hood: no permission required).
@MainActor
enum Shortcut {
    static func install(action: @escaping @MainActor () -> Void) {
        KeyboardShortcuts.onKeyDown(for: .toggle) {
            MainActor.assumeIsolated {
                Logger(category: "HotKey").info("Shortcut pressed")
                action()
            }
        }
    }

    /// "⌃⌥⌘B", or `nil` when the user cleared the shortcut.
    static var label: String? { KeyboardShortcuts.getShortcut(for: .toggle)?.description }
}
