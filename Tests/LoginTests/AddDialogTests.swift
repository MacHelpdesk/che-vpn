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

// spectra-scenario: mcp-tools / The dialog says what a name is and why one was refused / the dialog as it is put together
// spec-example: mcp-tools / the dialog as it is put together
@MainActor
@Test func theDialogIsPutTogetherFromWhatItIsGiven() {
    let made = AddDialog.dialog(
        refused: AddDialog.nameRefusal, address: "https://vpn.example.org/portal", name: "vpn.example.org")
    #expect(made.alert.informativeText.hasPrefix(AddDialog.nameRefusal))
    #expect(made.alert.informativeText.contains(AddDialog.nameNote))
    #expect(made.address.stringValue == "https://vpn.example.org/portal" && made.name.stringValue == "vpn.example.org")
    // The two fields are what the dialog shows below its text, and the address takes the keyboard first.
    #expect(made.address.superview === made.alert.accessoryView && made.name.superview === made.alert.accessoryView)
    #expect(made.alert.window.initialFirstResponder === made.address)
    #expect(made.alert.buttons.map(\.title) == ["新增", "取消"])
    // Without a refusal the text begins with what the dialog asks for.
    let plain = AddDialog.dialog(refused: "", address: "", name: "")
    #expect(plain.alert.informativeText.hasPrefix("請貼上") && plain.address.stringValue.isEmpty)
}
