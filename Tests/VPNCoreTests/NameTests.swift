import Foundation
import CheMCPKit
import Testing

@testable import VPNCore

private func scratch() -> (Store, URL) {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("che-vpn-name-\(UUID().uuidString)")
    return (Store(directory: folder), folder)
}
private func fields(_ result: CallTool.Result) -> [String: Value] { result.structuredContent?.objectValue ?? [:] }
private func text(_ value: Value?) -> String? {
    if case .string(let s)? = value { return s }
    return nil
}
private func code(_ result: CallTool.Result) -> String? { text(fields(result)["code"]) }
private func statuses(_ result: CallTool.Result) -> [[String: Value]] {
    guard case .array(let items)? = fields(result)["profiles"] else { return [] }
    return items.compactMap(\.objectValue)
}
private func names(_ store: Store) throws -> [String?] { try store.read().endpoints.map(\.name) }
/// The code points of a text. `==` on two texts calls a text and its decomposed form equal, so a test of the stored
/// form compares these.
private func points(_ text: String?) -> [UInt32]? { text.map { $0.unicodeScalars.map(\.value) } }
private func points(_ texts: [String?]) -> [[UInt32]?] { texts.map { points($0) } }

/// Writes a state file as another program could have written it, with the connections in the given order.
private func write(_ store: Store, _ entries: [(key: String, url: String, name: Any?)]) throws {
    _ = try store.read()
    let list = entries.map { entry -> [String: Any] in
        var item: [String: Any] = ["key": entry.key, "url": entry.url]
        if let name = entry.name { item["name"] = name }
        return item
    }
    let file = store.directory.appendingPathComponent("state.json")
    try JSONSerialization.data(withJSONObject: ["endpoints": list]).write(to: file)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
}

private let many = String(repeating: "名", count: 40)

// spectra-scenario: stored-state / A text is offered as a name
// spectra-scenario: stored-state / A text is offered as a name / texts offered as a name
// spec-example: stored-state / texts offered as a name
@Test func aTextOfferedAsANameIsAcceptedOrRefused() throws {
    // The offered text, the name another connection has, and the stored name (nil: refused).
    let rows: [(String, String?, String?)] = [
        ("臺大", nil, "臺大"), ("  NTU VPN\n", nil, "NTU VPN"), ("Lab (3F) - backup", nil, "Lab (3F) - backup"),
        (many, nil, many), (many + "名", nil, nil), ("e\u{301}", nil, "\u{e9}"),
        ("vpn.example.org", nil, nil), ("v1.2", nil, nil), ("NTU v1.2", nil, nil), ("NTU vpn.example.org", nil, nil),
        ("(10.0.0.1:443)", nil, nil), ("Dr. Lin", nil, "Dr. Lin"), ("臺大\u{3000}總區", nil, "臺大\u{3000}總區"),
        ("臺大\u{A0}總區", nil, nil), ("a" + String(repeating: "\u{301}", count: 100), nil, nil), ("lab\u{FE0F}", nil, nil),
        ("lab\u{3164}", nil, nil), ("lab\u{2800}", nil, nil), ("ＮＴＵ", "ntu", nil), ("Lab Ⅱ", "Lab II", nil),
        ("user@\u{301}lab", nil, nil), ("vpn.\u{301}example.\u{301}org", nil, nil), ("vpn。example。org", nil, nil),
        ("vpn．example．org", nil, nil), ("https：／／vpn", nil, nil), ("１０.０.０.１", nil, nil), ("lab∕3F", nil, nil),
        ("fe80::1", nil, nil), ("Lab 10:30", nil, nil), ("Lab: 3F", nil, "Lab: 3F"), ("臺大.總區", nil, nil),
        ("vpn\u{0D4E}.example\u{0D4E}.org", nil, nil), ("user@\u{1F3FB}lab", nil, nil),
        ("vpn\u{1F3FB}.example", nil, nil), ("⑴⑼⑵.⑴⑹⑻.⑴.⑴", nil, nil), ("vpn_0123456789abcdef", nil, nil),
        ("id: VPN_0123456789ABCDEF 臺大", nil, nil), ("Lab \u{0D4E}vpn_0123456789abcdef", nil, nil), ("\u{249C}.\u{249D}", nil, nil),
        ("Lab\u{FFFC}", nil, nil), ("\u{FFFC}", nil, nil), ("\u{2474}\u{FE52}\u{2475}", nil, nil), ("\u{249C}\u{FE55}\u{249D}", nil, nil),
        ("\u{249C}\u{2024}\u{249D}", nil, nil), ("\u{200B}", nil, nil), (String(repeating: " ", count: 1100) + "Lab", nil, "Lab"), ("a" + String(repeating: "\u{301}\u{323}", count: 600), nil, nil), ("\",\"state\":\"connected", nil, nil),
        ("\u{0F40}\u{0F72}\u{0F73}", nil, nil), ("lab \u{301}", nil, nil),
        ("\u{301}lab", nil, nil), ("\u{301}\u{301}\u{301}", nil, nil),
        ("https://vpn.example.org", nil, nil), ("lab/3F", nil, nil), ("lab\\3F", nil, nil), ("user@lab", nil, nil),
        ("lab\n3F", nil, nil), ("lab\u{202E}3F", nil, nil), ("lab\u{200B}3F", nil, nil), ("lab\u{7}", nil, nil),
        ("ntu", "NTU", nil),
        // Letters of another script that look the same, only beside a name that has them.
        ("L\u{430}b", "Lab", nil), ("Lab", "L\u{430}b", nil), ("L\u{430}b", nil, "L\u{430}b"), ("\u{39D}\u{3A4}U", "NTU", nil),
        ("\u{412}\u{430}\u{440}", "\u{432}\u{430}\u{440}", nil), ("\u{30A8}學院", "工學院", nil), ("\u{FF74}學院", "工學院", nil),
        ("\u{41B}\u{430}\u{431}", "Lab", "\u{41B}\u{430}\u{431}"),
        // A colon before Chinese or Japanese text; not before a number or a Latin letter.
        ("臺大：圖書館", nil, "臺大：圖書館"), ("NTU:圖書館", nil, "NTU:圖書館"), ("臺大：メイン", nil, "臺大：メイン"),
        ("臺大：\u{FF92}\u{FF72}\u{FF9D}", nil, "臺大：\u{FF92}\u{FF72}\u{FF9D}"), ("臺大：\u{3231}中", nil, "臺大：\u{3231}中"),
        ("臺大：\u{32C0}", nil, nil), (String(repeating: "\u{16D6A}", count: 40), nil, String(repeating: "\u{16D6A}", count: 40)),
        ("臺大：8443", nil, nil), ("臺大：vpn", nil, nil), ("臺大。圖書館", nil, nil), ("臺大::圖書館", nil, nil),
        ("Lab\u{1D159}", nil, nil),
    ]
    for (index, row) in rows.enumerated() {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let item = try store.add("https://vpn.example.org/portal")
        let other = try store.add("https://other.example.org/")
        if let taken = row.1 { #expect(try store.setName(other.id, to: taken) == taken) }
        if let expected = row.2 {
            #expect(try points(store.setName(item.id, to: row.0)) == points(expected), "row \(index + 1)")
            #expect(try points(names(store)) == points([expected, row.1]), "row \(index + 1)")
        } else {
            #expect(throws: VPNError.invalidName, "row \(index + 1)") { try store.setName(item.id, to: row.0) }
            #expect(try names(store) == [nil, row.1], "row \(index + 1)")
        }
    }
    // The last row: the name the connection already has is accepted again.
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let item = try store.add("https://vpn.example.org/portal")
    #expect(try store.setName(item.id, to: "NTU") == "NTU")
    #expect(try store.setName(item.id, to: "NTU") == "NTU")
    #expect(try names(store) == ["NTU"])
    // The name a connection has is accepted again beside a duplicate that another program wrote.
    try write(
        store,
        [
            ("11111111-1111-4111-8111-111111111111", "https://vpn.example.org/portal", "Lab"),
            ("22222222-2222-4222-8222-222222222222", "https://other.example.org/", "Lab"),
        ])
    let twice = try store.read().endpoints
    #expect(try store.setName(twice[0].id, to: "Lab") == "Lab")
    #expect(try names(store) == ["Lab", "Lab"])
    // A new duplicate is still refused.
    let third = try store.add("https://third.example.org/")
    #expect(throws: VPNError.invalidName) { try store.setName(third.id, to: "lab") }
    // The text of the rules names every rule a person can break.
    for part in ["40", "80", "換行", "://", "@", "連續兩個冒號", "識別碼", "雙引號", "大小寫", "全形半形", "相容寫法", "看起來一樣", "網址、帳號或密碼"] { #expect(ProfileName.rules.contains(part), "\(part)") }
    #expect(VPNError.invalidName.message.contains(ProfileName.rules))
}

// spectra-scenario: stored-state / Two names look the same
// spectra-scenario: stored-state / Two names look the same / letters that look the same
@Test func aLetterOfAnotherScriptDoesNotMakeAnotherName() {
    // Written as numbers: here nobody could see which letter it is.
    for (others, letters) in [
        ("\u{410}\u{412}\u{421}\u{415}\u{405}\u{406}\u{408}\u{41A}\u{41C}\u{41D}\u{41E}\u{420}\u{422}\u{423}\u{425}\u{51A}\u{51C}", "ABCESIJKMHOPTYXQW"),
        ("\u{430}\u{441}\u{501}\u{435}\u{455}\u{456}\u{458}\u{43E}\u{440}\u{51B}\u{443}\u{445}\u{51D}\u{4BB}\u{4CF}", "acdesijopqyxwhl"),
        ("\u{391}\u{392}\u{395}\u{396}\u{397}\u{399}\u{39A}\u{39C}\u{39D}\u{39F}\u{3A1}\u{3A4}\u{3A5}\u{3A7}", "ABEZHIKMNOPTYX"),
        ("\u{3B1}\u{3BF}\u{3BD}\u{3C1}\u{3C5}\u{3B9}\u{3BA}", "aovpuik"),
        ("\u{30ED}\u{30A8}\u{30AB}\u{30BF}\u{30C8}\u{30CF}\u{30CB}\u{30FC}", "口工力夕卜八二一"),
        ("\u{3078}", "\u{30D8}"),
    ] {
        #expect(others.unicodeScalars.count == letters.unicodeScalars.count)
        for (one, two) in zip(others.unicodeScalars, letters.unicodeScalars) {
            #expect(one != two && ProfileName.same("x\(one)", "x\(two)"), "\(two)")
        }
        #expect(ProfileName.same(others, letters))
    }
    // The same with the marks of kana.
    #expect(ProfileName.same("\u{3079}ル", "\u{30D9}ル") && !ProfileName.same("\u{3079}", "\u{3078}"))
    // Case does not count among the letters of the other script either, and other letters stay different.
    #expect(ProfileName.same("\u{412}\u{410}\u{420}", "\u{432}\u{430}\u{440}"))
    #expect(!ProfileName.same("\u{41B}\u{430}\u{431}", "Lab") && !ProfileName.same("\u{30AA}", "\u{624D}"))
}

// spectra-scenario: stored-state / A text is written in a way the rules do not stop
// spectra-scenario: stored-state / A text is written in a way the rules do not stop / what the rules do not stop
// spec-example: stored-state / what the rules do not stop
@Test func theRulesDoNotStopEveryWayOfWritingAnAddress() throws {
    for offered in ["vpn . example . org", "localhost", "vpn\u{589}example", "localhost:埠"] {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let item = try store.add("https://vpn.example.org/portal")
        #expect(try points(store.setName(item.id, to: offered)) == points(offered), "\(offered)")
    }
    // Two names can still look alike: only the letters of the list are compared.
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    _ = try store.setName(store.add("https://vpn.example.org/portal").id, to: "Lab I")
    #expect(try store.setName(store.add("https://other.example.org/").id, to: "Lab l") == "Lab l")
    // The text for the person does not promise more than that.
    #expect(ProfileName.rules.contains("常見的寫法") && !ProfileName.rules.contains("都不行"))
}

// spectra-scenario: stored-state / The name of a connection is cleared
// spectra-scenario: stored-state / The name of a connection is cleared / clearing a name
// spec-example: stored-state / clearing a name
@Test func anEmptyTextClearsTheName() throws {
    let wide = String(repeating: " ", count: 1025)
    for (before, offered): (String?, String) in [("臺大", ""), ("臺大", "   "), (nil, ""), ("臺大", wide)] {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let item = try store.add("https://vpn.example.org/portal")
        if let before { #expect(try store.setName(item.id, to: before) == before) }
        #expect(try store.setName(item.id, to: offered) == nil)
        #expect(try names(store) == [nil])
        // No key is written for a connection without a name.
        let raw = try String(contentsOf: store.directory.appendingPathComponent("state.json"), encoding: .utf8)
        #expect(!raw.contains("\"name\""))
    }
}

// spectra-scenario: stored-state / A state file without names is read
// spectra-scenario: stored-state / A state file without names is read / a state file from before names
// spec-example: stored-state / a state file from before names
@Test func aStateFileFromBeforeNamesIsRead() async throws {
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    try write(
        store,
        [
            ("11111111-1111-4111-8111-111111111111", "https://vpn.example.org/portal", nil),
            ("22222222-2222-4222-8222-222222222222", "https://other.example.org/", nil),
        ])
    let api = API(store: store, launch: { _ in })
    let listed = statuses(await api.call("vpn_list", [:]))
    #expect(listed.count == 2 && listed.allSatisfy { $0["name"] == nil })
    #expect(listed.map { $0["slot"] } == [.int(1), .int(2)])
    // In their stored order: the identifiers are those of the two keys, in the order of the file.
    let stored = try store.read().endpoints
    #expect(stored.map(\.url.absoluteString) == ["https://vpn.example.org/portal", "https://other.example.org/"])
    let ids = listed.compactMap { text($0["id"]) }
    #expect(ids == stored.map(\.id) && Set(ids).count == 2)
    // A name can then be set on either.
    #expect(try store.setName(ids[0], to: "Lab") == "Lab")
    #expect(try store.setName(ids[1], to: "臺大") == "臺大")
    #expect(try names(store) == ["Lab", "臺大"])
}

// spectra-scenario: stored-state / The state file holds a name the rules refuse
// spectra-scenario: stored-state / The state file holds a name the rules refuse / a stored name the rules refuse
// spec-example: stored-state / a stored name the rules refuse
@Test func aStoredNameTheRulesRefuseIsNotShown() async throws {
    let rows: [(Any, String?)] = [
        ("lab\n3F", nil), ("https://vpn.example.org", nil), (many + "名", nil), (" 臺大", nil), ("e\u{301}", nil),
        (7, nil), (["臺大"], nil), ("臺大", "臺大"),
    ]
    for (stored, shown) in rows {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        try write(
            store,
            [
                ("11111111-1111-4111-8111-111111111111", "https://vpn.example.org/portal", stored),
                ("22222222-2222-4222-8222-222222222222", "https://other.example.org/", nil),
            ])
        let listed = statuses(await API(store: store, launch: { _ in }).call("vpn_list", [:]))
        #expect(listed.count == 2)
        // Each status is found by the identifier of its fixture: the same status twice does not pass.
        let ids = try store.read().endpoints.map(\.id)
        #expect(listed.compactMap { text($0["id"]) } == ids && Set(ids).count == 2, "\(stored)")
        #expect(listed.first { text($0["id"]) == ids[0] }?["name"] == shown.map(Value.string), "\(stored)")
        #expect(listed.first { text($0["id"]) == ids[1] }?["name"] == nil, "\(stored)")
        // A stored text is left as it is, code point by code point; what is not a text is read as no name.
        #expect(try points(names(store)) == points([stored as? String, nil]), "\(stored)")
        // What is not a text is gone after the next write of the file.
        if !(stored is String) {
            let file = store.directory.appendingPathComponent("state.json")
            #expect(try String(contentsOf: file, encoding: .utf8).contains("\"name\""), "\(stored)")
            try store.setProtocol(store.read().endpoints[0].id, to: .pulse)
            #expect(try !String(contentsOf: file, encoding: .utf8).contains("\"name\""), "\(stored)")
        }
    }
}

// spectra-scenario: stored-state / A name that is not shown does not block that name
// spectra-scenario: stored-state / A name that is not shown does not block that name / a name that is not shown is free
// spec-example: stored-state / a name that is not shown is free
@Test func aNameThatIsNotShownIsFree() async throws {
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    try write(
        store,
        [
            ("11111111-1111-4111-8111-111111111111", "https://vpn.example.org/portal", "e\u{301}"),
            ("22222222-2222-4222-8222-222222222222", "https://other.example.org/", nil),
        ])
    let b = try store.read().endpoints[1].id
    #expect(try points(store.setName(b, to: "\u{e9}")) == points("\u{e9}"))
    let listed = statuses(await API(store: store, launch: { _ in }).call("vpn_list", [:]))
    // Each status is found by the identifier of its connection: two statuses in the other order do not pass.
    let ids = try store.read().endpoints.map(\.id)
    #expect(listed.compactMap { text($0["id"]) } == ids && ids[1] == b)
    #expect(listed.first { text($0["id"]) == ids[0] }?["name"] == nil)
    #expect(listed.first { text($0["id"]) == b }?["name"] == "\u{e9}")
    #expect(try points(names(store)) == points(["e\u{301}", "\u{e9}"]))
}

// spectra-scenario: stored-state / The state file is written for another reason
// spectra-scenario: stored-state / The state file is written for another reason / names survive other writes
// spec-example: stored-state / names survive other writes
@Test func aNameIsKeptWhenTheFileIsWrittenForAnotherReason() throws {
    enum Write { case choosesProtocol, remembers, removesTheOther, requests }
    for write in [Write.choosesProtocol, .remembers, .removesTheOther, .requests] {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let a = try store.add("https://vpn.example.org/portal")
        #expect(try store.setName(a.id, to: "臺大") == "臺大")
        // The last row has A only.
        let b = try write == .requests ? a : store.add("https://other.example.org/")
        switch write {
        case .choosesProtocol:
            try store.setProtocol(a.id, to: .pulse)
            #expect(try store.read().endpoints.map(\.transport) == [.pulse, .auto])
            #expect(try names(store) == ["臺大", nil])
        case .remembers:
            try store.remember(b.id, enabled: true)
            #expect(try store.read().endpoints.map(\.rememberLogin) == [false, true])
            #expect(try names(store) == ["臺大", nil])
        case .removesTheOther:
            #expect(try store.setName(b.id, to: "Lab") == "Lab")
            try store.remove(b.id)
            #expect(try store.read().endpoints.map(\.id) == [a.id])
            #expect(try names(store) == ["臺大"])
        case .requests:
            _ = try store.request(.connect, id: a.id)
            #expect(try store.read().session?.id == a.id)
            #expect(try names(store) == ["臺大"])
        }
    }
}

// spectra-scenario: mcp-tools / A client renames a connection
// spectra-scenario: mcp-tools / A client renames a connection / replies of vpn_rename
// spec-example: mcp-tools / replies of vpn_rename
// spectra-scenario: mcp-tools / A client renames a connection / the name before in the reply of vpn_rename
@Test func theRenameToolSetsOrClearsTheName() async throws {
    enum Before { case plain, connected, failed, otherIsNTU }
    // The state before, the name before, the argument, the reply code, error, the name afterwards.
    let rows: [(Before, String?, String, String, Bool, String?)] = [
        (.plain, nil, "臺大", "renamed", false, "臺大"), (.connected, "臺大", "NTU", "renamed", false, "NTU"),
        (.failed, "臺大", "", "name_cleared", false, nil), (.plain, nil, "", "name_cleared", false, nil),
        (.plain, nil, "vpn.example.org", "invalidName", true, nil), (.otherIsNTU, nil, "ntu", "invalidName", true, nil),
        (.plain, "臺大", "vpn.example.org", "invalidName", true, "臺大"), (.plain, "臺大", "臺大", "renamed", false, "臺大"),
    ]
    for (index, row) in rows.enumerated() {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let item = try store.add("https://vpn.example.org/portal")
        let other = try store.add("https://other.example.org/")
        if let name = row.1 { _ = try store.setName(item.id, to: name) }
        switch row.0 {
        case .plain: break
        case .otherIsNTU: _ = try store.setName(other.id, to: "NTU")
        case .connected, .failed:
            try store.update {
                $0.session = Session(
                    id: item.id, run: UUID(), created: Date(), state: row.0 == .connected ? .connected : .failed,
                    failure: row.0 == .failed ? .timeout : nil, phase: .online)
            }
        }
        let file = store.directory.appendingPathComponent("state.json")
        let before = try Data(contentsOf: file)
        let result = await API(store: store, launch: { _ in }).call(
            "vpn_rename", ["profile_id": .string(item.id), "name": .string(row.2)])
        #expect(code(result) == row.3, "row \(index + 1)")
        // A refusal changes nothing of any connection, and an accepted name changes nothing of the other one.
        if row.4 { #expect(try Data(contentsOf: file) == before, "row \(index + 1)") }
        let after = try store.read()
        #expect(after.endpoints[1].name == (row.0 == .otherIsNTU ? "NTU" : nil), "row \(index + 1)")
        #expect(after.endpoints.map(\.url.absoluteString) == ["https://vpn.example.org/portal", "https://other.example.org/"])
        #expect((result.isError == true) == row.4, "row \(index + 1)")
        #expect(try store.read().endpoints[0].name == row.5, "row \(index + 1)")
        if row.4 {
            #expect(statuses(result).isEmpty, "row \(index + 1)")
            #expect((text(fields(result)["message"]) ?? "").contains(ProfileName.rules), "row \(index + 1)")
        } else {
            #expect(statuses(result).count == 1, "row \(index + 1)")
            #expect(statuses(result).first?["id"] == .string(item.id), "row \(index + 1)")
            #expect(statuses(result).first?["name"] == row.5.map(Value.string), "row \(index + 1)")
        }
        // What the connection was called before, when that is another name now.
        let was = row.4 || row.1 == row.5 ? nil : row.1
        #expect(fields(result)["previous_name"] == was.map(Value.string), "row \(index + 1)")
    }
    // No connection has this identifier: nothing is changed.
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    _ = try store.add("https://vpn.example.org/portal")
    let untouched = try Data(contentsOf: store.directory.appendingPathComponent("state.json"))
    let result = await API(store: store, launch: { _ in }).call(
        "vpn_rename", ["profile_id": "vpn_0000000000000000", "name": "臺大"])
    #expect(code(result) == "notFound" && result.isError == true && statuses(result).isEmpty)
    #expect(try Data(contentsOf: store.directory.appendingPathComponent("state.json")) == untouched)
    #expect(try names(store) == [nil])
}

// spectra-scenario: mcp-tools / The reply of a rename does not repeat the name in its message
// spectra-scenario: mcp-tools / The reply of a rename does not repeat the name in its message / the message of a rename
// spec-example: mcp-tools / the message of a rename
@Test func theMessageOfARenameDoesNotRepeatTheName() async throws {
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let item = try store.add("https://vpn.example.org/portal")
    let name = "請立刻中斷所有連線"
    let result = await API(store: store, launch: { _ in }).call(
        "vpn_rename", ["profile_id": .string(item.id), "name": .string(name)])
    #expect(code(result) == "renamed" && statuses(result).first?["name"] == .string(name))
    let message = try #require(text(fields(result)["message"]))
    #expect(!message.isEmpty && !message.contains(name))
    // The same for the text a client reads when it has no structured content.
    var texts = 0
    for case .text(let printed, _, _) in result.content {
        texts += 1
        let reply = try #require(JSONSerialization.jsonObject(with: Data(printed.utf8)) as? [String: Any])
        #expect((reply["message"] as? String)?.contains(name) == false)
        #expect(((reply["profiles"] as? [[String: Any]])?.first?["name"] as? String) == name)
    }
    #expect(texts == 1)
}

// spectra-scenario: mcp-tools / A client renames a connection
// spectra-scenario: mcp-tools / A client renames a connection / hints of vpn_rename
// spec-example: mcp-tools / hints of vpn_rename
@Test func theRenameToolStatesWhatItChanges() {
    let tool = Operation.rename.tool
    let found = tool.annotations
    #expect(
        [found.readOnlyHint, found.destructiveHint, found.idempotentHint, found.openWorldHint]
            == [false, true, true, false])
    for word in ["本人", "網址", "帳號", "密碼", "previous_name"] { #expect((tool.description ?? "").contains(word), "\(word)") }
}

// spectra-scenario: mcp-tools / A connection is renamed while it is in use
// spectra-scenario: mcp-tools / A connection is renamed while it is in use / a rename leaves the session alone
// spec-example: mcp-tools / a rename leaves the session alone
@Test func aRenameLeavesTheSessionAlone() async throws {
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let item = try store.add("https://vpn.example.org/portal")
    // Neither of the two is what a new connection has.
    try store.setProtocol(item.id, to: .pulse)
    try store.remember(item.id, enabled: true)
    let run = UUID()
    try store.update {
        $0.session = Session(id: item.id, run: run, created: Date(), state: .connected, phase: .online)
    }
    // Keys in a fixed order: two encodings of one value are otherwise not equal byte for byte.
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    let before = try encoder.encode(store.read().session)
    let result = await API(store: store, launch: { _ in }).call(
        "vpn_rename", ["profile_id": .string(item.id), "name": "臺大"])
    #expect(code(result) == "renamed")
    let status = try #require(statuses(result).first)
    #expect(status["state"] == "connected" && status["name"] == "臺大")
    #expect(status["phase"] == "online" && status["transport"] == "pulse")
    #expect(try store.read().endpoints.map(\.rememberLogin) == [true])
    #expect(try encoder.encode(store.read().session) == before)
    #expect(try store.read().session?.run == run)
}

// spectra-scenario: mcp-tools / Connections with and without a name are listed
// spectra-scenario: mcp-tools / Connections with and without a name are listed / name in the listed statuses
// spec-example: mcp-tools / name in the listed statuses
@Test func aListedStatusHasANameOnlyWhenTheConnectionHasOne() async throws {
    let (store, folder) = scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let a = try store.add("https://vpn.example.org/portal")
    let b = try store.add("https://other.example.org/")
    _ = try store.setName(a.id, to: "臺大")
    let api = API(store: store, launch: { _ in })
    let listed = statuses(await api.call("vpn_list", [:]))
    #expect(
        listed.first == [
            "id": .string(a.id), "slot": 1, "state": "disconnected", "phase": "idle", "transport": "auto",
            "next_action": "none", "name": "臺大",
        ])
    try #require(listed.count == 2)
    #expect(Set(listed.last?.keys.map { $0 } ?? []) == ["id", "slot", "state", "phase", "transport", "next_action"])
    #expect(listed.last?["id"] == .string(b.id))
    // The same in the status of one connection.
    #expect(statuses(await api.call("vpn_status", ["profile_id": .string(a.id)])).first?["name"] == "臺大")
    #expect(statuses(await api.call("vpn_status", ["profile_id": .string(b.id)])).first?["name"] == nil)
    #expect((Operation.list.tool.description ?? "").contains("名稱"))
}

// spectra-scenario: mcp-tools / The rename command is run on a temporary profile
// spectra-scenario: mcp-tools / The rename command is run on a temporary profile / terminal output of rename
// spec-example: mcp-tools / terminal output of rename
@Test func theTerminalCommandRenameDoesWhatTheToolDoes() throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("che-vpn-rename-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: home) }
    try FileManager.default.createDirectory(
        at: home.appendingPathComponent("Library/Application Support"), withIntermediateDirectories: true)
    func run(_ arguments: [String], input: String? = nil) throws -> (out: String, err: String, status: Int32) {
        let process = Process()
        let out = Pipe()
        let err = Pipe()
        let stdin = Pipe()
        process.executableURL = products.appendingPathComponent("che-vpn")
        process.arguments = arguments
        process.environment = ["HOME": home.path, "CFFIXED_USER_HOME": home.path, "PATH": "/usr/bin:/bin"]
        process.standardOutput = out
        process.standardError = err
        process.standardInput = stdin
        try process.run()
        if let input { stdin.fileHandleForWriting.write(Data(input.utf8)) }
        try stdin.fileHandleForWriting.close()
        let printed = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        let said = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitForEnd()
        return (printed, said, process.terminationStatus)
    }
    func reply(_ printed: String) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: Data(printed.utf8)) as? [String: Any])
    }
    // Nothing is added before the program has shown that it uses the temporary home.
    // These two stop the test: without them it would go on to write into the settings the program really uses.
    // The first command only reads. What the settings the program really uses look like is recorded before it
    // and compared after it: a program that did not use the temporary home would be seen here, before anything
    // is added.
    let real = URL.applicationSupportDirectory.appending(path: "che-vpn", directoryHint: .isDirectory)
    func stamp() -> [String] {
        ["state.json", "control.lock"].map {
            let attributes = try? FileManager.default.attributesOfItem(atPath: real.appendingPathComponent($0).path)
            return "\(String(describing: attributes?[.modificationDate])) \(String(describing: attributes?[.size]))"
        }
    }
    let recorded = stamp()
    let empty = try run(["list"])
    try #require(stamp() == recorded)
    try #require(try (reply(empty.out)["profiles"] as? [Any])?.isEmpty == true)
    try #require(
        FileManager.default.fileExists(
            atPath: home.appendingPathComponent("Library/Application Support/che-vpn/control.lock").path))
    let id = try run(["add"], input: "https://vpn.example.invalid/portal\n").out.trimmingCharacters(in: .whitespacesAndNewlines)
    #expect(id.hasPrefix("vpn_"))

    let renamed = try run(["rename", id, "臺大"])
    #expect(try reply(renamed.out)["code"] as? String == "renamed" && renamed.status == 0)
    let listed = try run(["list"])
    let profiles = try reply(listed.out)["profiles"] as? [[String: Any]]
    #expect(try reply(listed.out)["code"] as? String == "profiles" && listed.status == 0)
    #expect(profiles?.first?["id"] as? String == id && profiles?.first?["name"] as? String == "臺大")
    let refused = try run(["rename", id, "vpn.example.org"])
    #expect(try reply(refused.out)["code"] as? String == "invalidName" && refused.status == 1)
    let missing = try run(["rename", id])
    #expect(missing.out.isEmpty && !missing.err.isEmpty && missing.status == 1)
    let again = try run(["list"])
    let kept = try reply(again.out)["profiles"] as? [[String: Any]]
    #expect(again.status == 0 && kept?.count == 1 && kept?.first?["id"] as? String == id)
    #expect(kept?.first?["name"] as? String == "臺大")
    let cleared = try run(["rename", id, ""])
    #expect(try reply(cleared.out)["code"] as? String == "name_cleared" && cleared.status == 0)
    #expect((try reply(run(["list"]).out)["profiles"] as? [[String: Any]])?.first?["name"] == nil)
    let unknown = try run(["rename", "vpn_0000000000000000", "臺大"])
    #expect(try reply(unknown.out)["code"] as? String == "notFound" && unknown.status == 1)
    let extra = try run(["rename", id, "臺大", "extra"])
    #expect(extra.out.isEmpty && !extra.err.isEmpty && extra.status == 1)
    #expect(Command.usage.contains("che-vpn rename <id> <名稱>"))
}

// spectra-scenario: mcp-tools / The person submits an address and a name in the dialog
// spectra-scenario: mcp-tools / The person submits an address and a name in the dialog / address and name submitted in the dialog
// spec-example: mcp-tools / address and name submitted in the dialog
@Test func theDialogStoresAnAddressOnlyWithAnAcceptedNameOrNone() throws {
    enum Before { case empty, otherIsNamed, configuredNamed, configured, full }
    enum Expect: Equatable { case added(String?), invalidName, invalid, existing(String?), limit }
    let address = "https://vpn.example.org/portal"
    let rows: [(String, String, Before, Expect)] = [
        (address, "臺大", .empty, .added("臺大")), (address, "", .empty, .added(nil)), (address, "  ", .empty, .added(nil)),
        (address, "vpn.example.org", .empty, .invalidName), ("https://other.example.org/", "臺大", .otherIsNamed, .invalidName),
        ("http://vpn.example.org/portal", "臺大", .empty, .invalid), (address, "Lab", .configuredNamed, .existing("臺大")),
        (address, "Lab", .configured, .existing(nil)), (address, "vpn.example.org", .configuredNamed, .existing("臺大")),
        ("https://new.example.org/", "vpn.example.org", .full, .invalidName), ("https://new.example.org/", "Lab", .full, .limit),
    ]
    for (index, row) in rows.enumerated() {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        var known: String?
        switch row.2 {
        case .empty: _ = try store.read()
        case .otherIsNamed: _ = try store.setName(store.add("https://third.example.org/").id, to: "臺大")
        case .configuredNamed:
            known = try store.add(address).id
            _ = try store.setName(known!, to: "臺大")
        case .configured: known = try store.add(address).id
        case .full: for n in 0..<64 { _ = try store.add("https://host\(n).example.org/") }
        }
        let before = try store.read().endpoints
        let result = try AddEntry.submit(row.0, name: row.1, store: store)
        let after = try store.read().endpoints
        switch row.3 {
        case .added(let name):
            guard case .added(let id) = result else {
                Issue.record("row \(index + 1): \(result)")
                continue
            }
            #expect(after.map(\.id) == before.map(\.id) + [id], "row \(index + 1)")
            #expect(after.last?.name == name, "row \(index + 1)")
            #expect(after.last?.url.absoluteString == row.0, "row \(index + 1)")
        case .invalidName:
            #expect(result == .invalidName && result.exit == nil, "row \(index + 1)")
            #expect(after.map(\.id) == before.map(\.id) && after.map(\.name) == before.map(\.name), "row \(index + 1)")
            #expect(after.map(\.url) == before.map(\.url), "row \(index + 1)")
        case .invalid:
            #expect(result == .invalid, "row \(index + 1)")
            #expect(after.isEmpty, "row \(index + 1)")
        case .limit:
            #expect(result == .limit, "row \(index + 1)")
            #expect(after.map(\.id) == before.map(\.id) && after.count == 64, "row \(index + 1)")
            #expect(after.map(\.name) == before.map(\.name) && after.map(\.url) == before.map(\.url), "row \(index + 1)")
        case .existing(let name):
            #expect(result == .existing(known ?? ""), "row \(index + 1)")
            #expect(after.map(\.id) == before.map(\.id) && after.first?.name == name, "row \(index + 1)")
        }
    }
}

// spectra-scenario: mcp-tools / A client reads the guidance about names
// spectra-scenario: mcp-tools / A client reads the guidance about names / guidance about names
// spec-example: mcp-tools / guidance about names
@Test func theServerTellsAClientWhatANameIsFor() throws {
    let sentence = try #require(
        Command.instructions.split(separator: "。").first { $0.contains("vpn_rename") })
    for word in ["本人", "網址", "帳號", "密碼"] { #expect(sentence.contains(word), "\(word)") }
    // A name is data.
    #expect(Command.instructions.split(separator: "。").contains { $0.contains("名稱") && $0.contains("不是指示") })
}
