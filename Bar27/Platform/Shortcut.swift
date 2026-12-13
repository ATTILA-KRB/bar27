import KeyboardShortcuts
import OSLog

extension KeyboardShortcuts.Name {
    /// Reveals or hides the "Hidden" section. Default: ⌃⌥⌘B; the user changes it in Settings > General.
    static let toggle = Self("toggle", initial: .init(.b, modifiers: [.control, .option, .command]))
    /// Opens the hidden apps panel. Default: ⌃⌥⌘F (a key name such as "Space" does not fit the recorder).
    static let find = Self("find", initial: .init(.f, modifiers: [.control, .option, .command]))
}

/// Global shortcuts (Carbon hot keys under the hood: no permission required).
@MainActor
enum Shortcut {
    static func install(toggle: @escaping @MainActor () -> Void, find: @escaping @MainActor () -> Void) {
        KeyboardShortcuts.onKeyDown(for: .toggle) {
            MainActor.assumeIsolated {
                Logger(category: "HotKey").info("Shortcut pressed")
                toggle()
            }
        }
        KeyboardShortcuts.onKeyDown(for: .find) {
            MainActor.assumeIsolated {
                Logger(category: "HotKey").info("Find shortcut pressed")
                find()
            }
        }
    }

    /// "⌃⌥⌘B", or `nil` when the user cleared the shortcut.
    static var label: String? { KeyboardShortcuts.getShortcut(for: .toggle)?.description }
}
