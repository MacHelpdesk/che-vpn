import AppKit
import Testing

@testable import CheVPNLogin
@testable import VPNCore

// spec-example: mcp-tools / fixed limits of adding
@MainActor
@Test func theAddDialogClosesAfterTwoMinutesAndItsMenuOffersPaste() {
    // The type is a part of the check: this clock does not change when the time of the computer is set.
    let opened = ContinuousClock.now
    let end: ContinuousClock.Instant = AddDialog.deadline(from: opened)
    #expect(end - opened == .seconds(120))
    let items = MainMenu.make().items.compactMap(\.submenu).flatMap(\.items)
    let paste = items.first { $0.action == Selector(("paste:")) }
    #expect(paste?.keyEquivalent == "v" && paste?.keyEquivalentModifierMask == .command)
}

// spec-example: mcp-tools / reasons an address is not accepted
@MainActor
@Test func theDialogShowsEveryRuleWhenItAsksAgain() {
    #expect(AddDialog.refusal.contains(Endpoint.rules))
}
