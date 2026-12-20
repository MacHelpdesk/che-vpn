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

// spectra-scenario: mcp-tools / The dialog says what a name is and why one was refused
// spectra-scenario: mcp-tools / The dialog says what a name is and why one was refused / texts of the dialog about the name
// spec-example: mcp-tools / texts of the dialog about the name
@MainActor
@Test func theDialogSaysWhatANameIsAndWhyOneWasRefused() {
    for part in ["選填", "AI", "網址", "帳號", "密碼"] { #expect(AddDialog.nameNote.contains(part), "\(part)") }
    #expect(AddDialog.nameRefusal.contains(ProfileName.rules))
    #expect(AddDialog.nameRefusal.contains("網址也還沒有儲存"))
}

// spectra-scenario: mcp-tools / The dialog says what a name is and why one was refused / what the dialog shows when it asks again
// spec-example: mcp-tools / what the dialog shows when it asks again
@MainActor
@Test func theDialogShowsWhatWasTypedOnlyWhenItIsSafe() {
    let typed = (address: "https://user:secret@vpn.example.org/", name: "臺大")
    let afterAddress = AddDialog.shownNext(after: .invalid, address: typed.address, name: typed.name)
    #expect(afterAddress.address.isEmpty && afterAddress.name == "臺大")
    let afterName = AddDialog.shownNext(after: .invalidName, address: "https://vpn.example.org/portal", name: "vpn.example.org")
    #expect(afterName.address == "https://vpn.example.org/portal" && afterName.name == "vpn.example.org")
}

// spectra-scenario: mcp-tools / The dialog says what a name is and why one was refused / fields of the add dialog
// spec-example: mcp-tools / fields of the add dialog
@MainActor
@Test func theFieldsOfTheAddDialogShowWhatTheyAreGiven() {
    let fields = AddDialog.fields(address: "https://vpn.example.org/portal", name: "臺大")
    #expect(fields.address.stringValue == "https://vpn.example.org/portal")
    #expect(fields.address.placeholderString == "https://")
    #expect(fields.name.stringValue == "臺大")
    #expect(fields.name.placeholderString?.contains("選填") == true)
    // The tab key goes from the address to the name and back.
    #expect(fields.address.nextKeyView === fields.name && fields.name.nextKeyView === fields.address)
    #expect(fields.address.superview === fields.view && fields.name.superview === fields.view)
    // The address takes the keyboard when the window opens, and stands above the name.
    #expect(fields.first === fields.address)
    #expect(fields.address.frame.minY > fields.name.frame.minY)
}
