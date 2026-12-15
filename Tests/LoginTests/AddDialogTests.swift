import AppKit
import Testing

@testable import CheVPNLogin

// spec-example: mcp-tools / fixed limits of adding
@MainActor
@Test func theAddDialogClosesAfterTwoMinutesAndItsMenuOffersPaste() {
    #expect(AddDialog.lifetime == 120)
    let items = MainMenu.make().items.compactMap(\.submenu).flatMap(\.items)
    let paste = items.first { $0.action == Selector(("paste:")) }
    #expect(paste?.keyEquivalent == "v" && paste?.keyEquivalentModifierMask == .command)
}
