import AppKit
import Testing
@testable import ConstellaApp

@MainActor
struct MainMenuTests {
    @Test func routesEditingShortcutsToTheFocusedResponder() throws {
        let menu = AppDelegate.makeMainMenu()
        let edit = try #require(menu.items.compactMap(\.submenu).first { $0.title == "Edit" })
        let actions = [
            "x": #selector(NSText.cut(_:)),
            "c": #selector(NSText.copy(_:)),
            "v": #selector(NSText.paste(_:)),
            "a": #selector(NSText.selectAll(_:))
        ]
        for (key, action) in actions {
            let item = try #require(edit.items.first { $0.keyEquivalent == key })
            #expect(item.action == action)
            #expect(item.keyEquivalentModifierMask == .command)
            #expect(item.target == nil)
        }
    }
}
