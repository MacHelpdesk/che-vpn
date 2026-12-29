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
    // What the timer of the window asks each second.
    #expect(!AddDialog.isOver(end, now: end - .milliseconds(1)) && AddDialog.isOver(end, now: end) && AddDialog.isOver(end, now: end + .seconds(1)))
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
    #expect(AddDialog.nameNote == "名稱是選填的，會顯示給 AI，方便分辨是哪一組連線；請勿在名稱裡放網址、帳號或密碼。")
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
@Test func theFieldsOfTheAddDialogShowWhatTheyAreGiven() throws {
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
    // Each has a label that stays when something is typed: above its field, and what VoiceOver reads.
    for (field, title) in [(fields.address, "登入網址"), (fields.name, "名稱（選填，會顯示給 AI）")] {
        let label = try #require(field.accessibilityTitleUIElement() as? NSTextField)
        #expect(label.stringValue == title && !label.isEditable && label.superview === fields.view)
        #expect(label.frame.minY >= field.frame.maxY && fields.view.bounds.contains(label.frame))
        #expect(label.frame.width >= label.intrinsicContentSize.width)
    }
    let frames = fields.view.subviews.map(\.frame)
    for (index, frame) in frames.enumerated() { #expect(!frames[..<index].contains { $0.intersects(frame) }) }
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

// spectra-scenario: mcp-tools / The dialog says what a name is and why one was refused / what the program shows after each answer
// spec-example: mcp-tools / what the program shows after each answer
@MainActor
@Test func theProgramShowsTheRightRefusalAndFieldsAfterEachAnswer() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("che-vpn-ask-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = Store(directory: folder)
    // What the person types at each showing, and what the showing before it must have led to.
    let typed = [("https://vpn.example.org/portal", "vpn.example.org"), ("http://vpn.example.org/", "Lab")]
    var seen: [(text: String, address: String, name: String)] = []
    let status = AddDialog.ask(store, until: ContinuousClock.now + .seconds(600)) { made in
        seen.append((made.alert.informativeText, made.address.stringValue, made.name.stringValue))
        guard seen.count <= typed.count else { return .alertSecondButtonReturn }
        (made.address.stringValue, made.name.stringValue) = typed[seen.count - 1]
        return .alertFirstButtonReturn
    }
    #expect(status == .cancelled)
    try #require(seen.count == 3)
    // The first showing has no refusal and empty fields.
    #expect(seen[0].text.hasPrefix("請貼上") && seen[0].address.isEmpty && seen[0].name.isEmpty)
    // After a refused name: the rules of a name, the accepted address still there, the name as typed.
    #expect(seen[1].text.hasPrefix(AddDialog.nameRefusal))
    #expect(seen[1].address == "https://vpn.example.org/portal" && seen[1].name == "vpn.example.org")
    // After a refused address: the rules of an address, the address field empty, the name as typed.
    #expect(seen[2].text.hasPrefix(AddDialog.refusal) && seen[2].address.isEmpty && seen[2].name == "Lab")
    #expect(try store.read().endpoints.isEmpty)
    // The time is over before the dialog is shown: nothing is shown.
    var shown = 0
    #expect(AddDialog.ask(store, until: ContinuousClock.now) { _ in shown += 1; return .alertFirstButtonReturn } == .timedOut)
    #expect(shown == 0)
}
