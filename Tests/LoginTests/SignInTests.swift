import AppKit
import Foundation
import Testing
import WebKit

@testable import CheVPNLogin
@testable import VPNCore

private let site = "https://login.example.org"
private let secret = ["username": "fictional-user", "password": "synthetic"]
private let login = """
    <form method="post" action="/login">
      <input name="username" id="who"><input name="password" id="pw" type="password"><button>登入</button>
    </form>
    """

@MainActor
private func page(_ html: String, on address: String = site + "/sign-in") async throws -> WKWebView {
    _ = NSApplication.shared
    let configuration = WKWebViewConfiguration()
    configuration.websiteDataStore = .nonPersistent()
    let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 640, height: 480), configuration: configuration)
    web.loadHTMLString(
        """
        <!doctype html><meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; form-action 'none'">
        <script>window.sent=[]; addEventListener('submit',e=>{e.preventDefault();window.sent.push('form '+(e.submitter?.id||''))});
        const own=x=>window.sent.push('own '+x);</script>
        \(html)
        """, baseURL: URL(string: address)!)
    for _ in 0..<400 {
        try await Task.sleep(for: .milliseconds(15))
        if !web.isLoading && web.url?.host == URL(string: address)?.host { return web }
    }
    throw FillError.unavailable
}

/// What the page was told to do. The press comes a moment after the answer.
@MainActor
private func sent(_ web: WKWebView) async throws -> String? {
    try await Task.sleep(for: .milliseconds(120))
    return try await web.evaluateJavaScript("window.sent.join(',')") as? String
}

@MainActor
private func value(_ web: WKWebView, _ id: String) async throws -> String? {
    try await web.evaluateJavaScript("document.getElementById('\(id)').value") as? String
}

private func scratch() -> (Store, URL) {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("che-vpn-auto-\(UUID().uuidString)")
    return (Store(directory: folder), folder)
}

/// The next connection, at the point where the sign-in window is there.
private func next(_ store: Store, _ id: String, byPerson: Bool = true) throws -> Worker {
    try store.attach(try #require(try store.request(.connect, id: id, byPerson: byPerson).launch))
}

/// A connection on whose site the person allowed it, in an earlier one that led to a sign-in.
private func allowed(_ store: Store, on sites: [String] = [site]) throws -> String {
    let id = try store.add("https://vpn.example.org/").id
    try store.remember(id, enabled: true)
    let worker = try next(store, id)
    for site in sites { try worker.allowAutoLogin(on: site) }
    try worker.change(.disconnected)
    return id
}

@Suite(.serialized)
@MainActor
struct SignInTests {
    // spectra-scenario: auto-login / A login is sent by itself / which button is pressed
    @Test func onlyTheOneButtonThatSignsInIsPressed() async throws {
        let fields = "<input name='username' id='who'><input name='password' id='pw' type='password'>"
        func form(_ rest: String) -> String { "<form method='post' action='/login'>\(fields)\(rest)</form>" }
        let rows: [(String, String, String)] = [
            ("one button", form("<button id='a'>Go</button>"), "form a"),
            ("an input", form("<input type='submit' id='a' value='Sign in'>"), "form a"),
            ("another that sends", form("<button id='a'>登入</button><button id='b'>忘記密碼</button>"), "form a"),
            ("a button that does not send", form("<button type='button' id='b' onclick='own(\"b\")'>顯示</button><button id='a'>OK</button>"), "form a"),
            ("two that sign in", form("<button id='a'>登入</button><button id='b'>Log in</button>"), ""),
            ("two that say nothing", form("<button id='a'>A</button><button id='b'>B</button>"), ""),
            ("only a cancel button", form("<button id='a'>取消</button>"), ""),
            ("only a button for a forgotten password", form("<button id='a'>忘記密碼</button>"), ""),
            ("one that signs in by a program, beside another", form("<button type='button' id='a' onclick='own(\"a\")'>登入</button><button id='b'>忘記密碼</button>"), "own a"),
            ("one of two that say so sends", form("<button type='button' id='b' onclick='own(\"b\")'>登入說明</button><button id='a'>登入</button>"), "form a"),
            ("the login of a user", form("<button id='a'>使用者登入</button>"), "form a"),
            ("of a user, and of an administrator", form("<button id='a'>使用者登入</button><button id='b'>管理者登入</button>"), ""),
            ("one that shows the password", form("<button type='button' id='b' onclick='own(\"b\")'>顯示登入密碼</button><button id='a'>確認</button>"), "form a"),
            ("not certain which", form("<button type='button' id='b' onclick='own(\"b\")'>登入方式</button><button id='a'>確認</button>"), ""),
            ("no button", form(""), ""),
            ("an empty text", form("<textarea name='why'></textarea><button id='a'>登入</button>"), ""),
            ("a list without a choice", form("<select name='realm' required><option value=''>請選擇</option></select><button id='a'>登入</button>"), ""),
            ("a hidden button", form("<button id='a' style='display:none'>登入</button>"), ""),
            ("a code to type", form("<input name='otp' id='otp'><button id='a'>登入</button>"), ""),
            ("a code further down", form("<button id='a'>登入</button><div style='height:3000px'></div><input name='otp' id='otp'>"), ""),
            ("a second button further down", form("<button id='a'>登入</button><div style='height:3000px'></div><button id='b'>Log in</button>"), ""),
            ("another field to type", form("<input name='branch'><button id='a'>登入</button>"), ""),
            ("a choice and a box", form("<select name='realm'><option>A</option></select><input type='checkbox' name='keep'><button id='a'>登入</button>"), "form a"),
            ("no form", fields + "<input type='button' id='a' value='登入&#10;Sign in' onclick='own(\"a\")'><input type='button' value='發送' onclick='own(\"b\")'>", "own a"),
            ("no form, a code to type", fields + "<input id='otp' name='otp'><input type='button' value='登入' onclick='own(\"a\")'>", ""),
            ("no form, two that sign in", fields + "<button onclick='own(\"a\")'>登入</button><button onclick='own(\"b\")'>Login</button>", ""),
        ]
        for (name, html, expected) in rows {
            let web = try await page(html)
            let result = try await SecureFill.send(web, confirm: { _, _ in true }, read: { _ in secret })
            #expect(result.fields == .both && result.sent == !expected.isEmpty, "\(name)")
            #expect(try await sent(web) == expected, "\(name)")
            #expect(try await value(web, "pw") == "synthetic", "\(name)")
        }
    }

    // spectra-scenario: auto-login / A login is sent by itself
    @Test func aLoginIsSentOnceAndOnlyWhereThePersonAllowedIt() async throws {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let worker = try next(store, try allowed(store))
        var reads = 0
        let signIn = SignIn(worker) { _ in
            reads += 1
            return secret
        }
        for address in ["https://other.example.org/", "https://login.example.org:8443/"] {
            #expect(await signIn.look(try await page(login, on: address)) == .nothing)
        }
        #expect(reads == 0)
        let web = try await page(login)
        #expect(await signIn.look(web) == .sent)
        #expect(try await sent(web) == "form " && reads == 1)
        // The page is still there, with what was filled in.
        #expect(await signIn.look(web) == .nothing)
        // The site asks again: the account or the password was wrong.
        let again = try await page(login)
        #expect(await signIn.look(again) == .paused)
        #expect(await signIn.look(again) == .nothing)
        #expect(try await sent(again) == "" && reads == 1)
        #expect(try await value(again, "who") == "")
    }

    // spectra-scenario: auto-login / A login did not lead to a sign-in
    @Test func alsoTheNextConnectionDoesNotSendItAgain() async throws {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let id = try allowed(store)
        let first = try next(store, id)
        #expect(await SignIn(first, read: { _ in secret }).look(try await page(login)) == .sent)
        #expect(try store.status(id).autoLogin == .on)
        try first.change(.disconnected)
        #expect(try store.status(id).autoLogin == .paused)
        let second = try next(store, id)
        let signIn = SignIn(second) { _ in
            Issue.record("讀了鑰匙圈")
            return secret
        }
        let web = try await page(login)
        #expect(await signIn.look(web) == .paused)
        #expect(try await sent(web) == "")
        // The person signs in without help.
        try second.signedIn()
        try second.change(.disconnected)
        #expect(try store.status(id).autoLogin == .on)
        #expect(await SignIn(try next(store, id), read: { _ in secret }).look(try await page(login)) == .sent)
    }

    // spectra-scenario: auto-login / A page asks for the login in parts
    @Test func theAccountAloneIsNotSent() async throws {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let id = try allowed(store)
        let worker = try next(store, id)
        let signIn = SignIn(worker, read: { fields in fields == .username ? ["username": "fictional-user"] : secret })
        let web = try await page(
            """
            <form method="post" action="/login"><label>帳號 <input name="account" id="who"></label>
            <span id="later" style="display:none"><input name="password" id="pw" type="password"></span><button>登入</button></form>
            """)
        #expect(await signIn.look(web) == .account)
        #expect(await signIn.look(web) == .nothing)
        #expect(try await value(web, "who") == "fictional-user")
        #expect(try await sent(web) == "")
        _ = try await web.evaluateJavaScript("document.getElementById('later').style.display='inline';true")
        #expect(await signIn.look(web) == .sent)
    }

    // spectra-scenario: auto-login / The login cannot be filled in
    @Test func whatKeepsItFromBeingFilledInIsSaidOnce() async throws {
        for error in [FillError.missing, .unavailable] {
            let (store, folder) = scratch()
            defer { try? FileManager.default.removeItem(at: folder) }
            let id = try allowed(store)
            let worker = try next(store, id)
            let signIn = SignIn(worker, read: { _ in throw error })
            let web = try await page(login)
            #expect(await signIn.look(web) == .failed(error))
            #expect(await signIn.look(web) == .nothing)
            // Nothing was sent, so nothing keeps the next connection from it.
            try worker.change(.disconnected)
            #expect(try store.status(id).autoLogin == .on)
        }
        // The person refuses the keychain. It would ask again and again.
        do {
            let (store, folder) = scratch()
            defer { try? FileManager.default.removeItem(at: folder) }
            var reads = 0
            let signIn = SignIn(try next(store, try allowed(store))) { _ in
                reads += 1
                throw FillError.cancelled
            }
            let web = try await page(login)
            #expect(await signIn.look(web) == .failed(.cancelled))
            #expect(await signIn.look(web) == .nothing)
            #expect(reads == 1)
        }
        // Nothing is sent when another account is typed already, or when a code is left to type.
        for (html, typed, outcome) in [
            (login, "document.getElementById('who').value='someone-else'", SignIn.Outcome.failed(.otherAccount)),
            (login.replacingOccurrences(of: "<button>", with: "<input name='otp'><button>"), "1", .filled),
        ] {
            let (store, folder) = scratch()
            defer { try? FileManager.default.removeItem(at: folder) }
            let id = try allowed(store)
            let worker = try next(store, id)
            let web = try await page(html)
            _ = try await web.evaluateJavaScript(typed)
            #expect(await SignIn(worker, read: { _ in secret }).look(web) == outcome)
            try worker.change(.disconnected)
            #expect(try store.status(id).autoLogin == .on, "\(outcome)")
        }
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let id = try allowed(store)
        let worker = try next(store, id)
        let signIn = SignIn(worker, read: { _ in secret })
        let web = try await page(login)
        // The person is asked whether to cancel.
        signIn.held = true
        #expect(await signIn.look(web) == .nothing)
        signIn.held = false
        // Switched off in a terminal while the window is there. The account is not filled in either.
        try store.stopAutoLogin(id)
        #expect(worker.autoLoginSites.isEmpty && !worker.maySendLogin)
        let named = try await page("<form method='post' action='/login'><label>帳號 <input name='account' id='who'></label></form>")
        #expect(await signIn.look(named) == .nothing)
        #expect(try await value(named, "who") == "")
        #expect(await signIn.look(web) == .nothing)
        #expect(try await sent(web) == "")
        #expect(try await value(web, "pw") == "")
    }

    // spectra-scenario: keychain-fill / The keychain is asked for the login / what it says
    @Test func aLoginThatThisProgramMayAlwaysReadIsRead() throws {
        let good: (String) -> (OSStatus, Data?) = { (errSecSuccess, Data("\($0)-value".utf8)) }
        let both = ["username": "username-value", "password": "password-value"]
        // The person chose 永遠允許: che-keychain does not hold the item alone any more.
        for state in [CredentialState.available, .inaccessible] {
            #expect(try SecureFill.values(of: state, fields: .both, copy: good) == both)
            #expect(try SecureFill.values(of: state, fields: .username, copy: good) == ["username": "username-value"])
            for (code, error) in [
                (errSecUserCanceled, FillError.cancelled), (errSecItemNotFound, .missing), (errSecAuthFailed, .unavailable),
                (errSecInteractionNotAllowed, .unavailable),
            ] { #expect(throws: error) { try SecureFill.values(of: state, fields: .both) { _ in (code, nil) } } }
            #expect(throws: FillError.unavailable) { try SecureFill.values(of: state, fields: .both) { _ in (errSecSuccess, Data()) } }
        }
        for (state, error) in [
            (CredentialState.missing, FillError.missing), (.incomplete, .unavailable), (.unavailable, .unavailable),
        ] {
            #expect(throws: error) {
                try SecureFill.values(of: state, fields: .both) { _ in
                    Issue.record("The keychain must not be read")
                    return (errSecSuccess, nil)
                }
            }
        }
    }

    // spectra-scenario: auto-login / The person allows it
    @Test func thePersonIsToldWhatTheyAllow() throws {
        _ = NSApplication.shared
        let gateway = "https://vpn.example.org"
        for (states, same) in [(true, true), (true, false), (false, false)] {
            var place = try FillSite(URL(string: site)!)
            place.statesDestination = states
            let prompt = SignInChoice.question(gateway: gateway, site: place, isGateway: same)
            #expect(prompt.buttons.map(\.title) == ["取消", "自動登入"])
            // It comes up while the person may be typing.
            #expect(prompt.buttons.map(\.keyEquivalent) == ["\u{1b}", ""])
            for word in [gateway, site, "按下登入", "不再問", "驗證碼仍由你填", "暫停"] { #expect(prompt.informativeText.contains(word), "\(word)") }
            #expect(prompt.informativeText.contains("沒有寫明帳密會送到哪裡") == !states)
            #expect(prompt.informativeText.contains("不同的網站") == !same)
        }
    }

    // spectra-scenario: auto-login / The person allows it
    @Test func oneConfirmationFillsInSendsAndIsRemembered() async throws {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let id = try store.add("https://vpn.example.org/").id
        try store.remember(id, enabled: true)
        let first = try next(store, id)
        var reads = 0
        func read(_ fields: LoginFields) throws -> [String: String] {
            reads += 1
            return secret
        }
        let signIn = SignIn(first, read: read)
        let web = try await page(login)
        // Not confirmed: nothing is read or remembered.
        #expect(await signIn.begin(web) { _, _ in false } == .failed(.cancelled))
        #expect(reads == 0 && first.autoLoginSites.isEmpty)
        #expect(try await value(web, "who") == "")
        // Confirmed.
        #expect(await signIn.begin(web) { $0.origin == site && $1 == .both } == .sent)
        #expect(try await sent(web) == "form " && reads == 1 && first.autoLoginSites == [site])
        try first.signedIn()
        try first.change(.disconnected)
        // The next connection asks nobody.
        #expect(await SignIn(try next(store, id), read: read).look(try await page(login)) == .sent)
    }

    // spectra-scenario: auto-login / The person allows it
    @Test func thePasswordFollowsByItselfWhenItsFieldIsThere() async throws {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let id = try store.add("https://vpn.example.org/").id
        let signIn = SignIn(try next(store, id), read: { fields in fields == .username ? ["username": "fictional-user"] : secret })
        let web = try await page(
            """
            <form method="post" action="/login"><label>帳號 <input name="account" id="who"></label>
            <span id="later" style="display:none"><input name="password" id="pw" type="password"></span><button>登入</button></form>
            """)
        #expect(await signIn.begin(web) { _, _ in true } == .account)
        #expect(try await sent(web) == "")
        _ = try await web.evaluateJavaScript("document.getElementById('later').style.display='inline';true")
        #expect(await signIn.look(web) == .sent)
    }

    // spectra-scenario: auto-login / A login did not lead to a sign-in
    @Test func thePersonCanSendItAgainOnce() async throws {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let id = try allowed(store)
        let first = try next(store, id)
        let signIn = SignIn(first, read: { _ in secret })
        #expect(await signIn.look(try await page(login)) == .sent)
        let again = try await page(login)
        #expect(await signIn.look(again) == .paused)
        // The person says no: it stays paused.
        #expect(await signIn.begin(again) { _, _ in false } == .failed(.cancelled))
        #expect(await signIn.look(again) == .nothing)
        #expect(await signIn.begin(again) { _, _ in true } == .sent)
        #expect(try await sent(again) == "form ")
        // It was wrong again. It does not go on by itself, and neither does the next connection.
        let third = try await page(login)
        #expect(await signIn.look(third) == .paused)
        #expect(await signIn.look(third) == .nothing)
        #expect(try await sent(third) == "")
        try first.change(.disconnected)
        #expect(try store.status(id).autoLogin == .paused)
        let second = SignIn(try next(store, id), read: { _ in secret })
        #expect(await second.look(try await page(login)) == .paused)
        #expect(await second.begin(try await page(login)) { _, _ in true } == .sent)
    }

    // spectra-scenario: auto-login / A login did not lead to a sign-in
    @Test func aConfirmationCountsForItsSiteOnly() async throws {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let other = "https://sso.example.org"
        let id = try allowed(store, on: [site, other])
        let first = try next(store, id)
        #expect(await SignIn(first, read: { _ in secret }).look(try await page(login, on: other + "/")) == .sent)
        try first.change(.disconnected)
        // Paused by the other site. The person confirms this one.
        let second = SignIn(try next(store, id), read: { _ in secret })
        #expect(await second.begin(try await page(login)) { _, _ in true } == .sent)
        let failed = try await page(login, on: other + "/")
        #expect(await second.look(failed) == .paused)
        #expect(try await sent(failed) == "")
        #expect(await second.begin(failed) { _, _ in true } == .sent)
    }

    // spectra-scenario: auto-login / A login did not lead to a sign-in
    @Test func aFailureInThisConnectionPausesTheOtherSitesToo() async throws {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let other = "https://sso.example.org"
        let signIn = SignIn(try next(store, try allowed(store, on: [site, other])), read: { _ in secret })
        #expect(await signIn.look(try await page(login)) == .sent)
        let again = try await page(login)
        #expect(await signIn.look(again) == .paused)
        #expect(await signIn.begin(again) { _, _ in true } == .sent)
        let elsewhere = try await page(login, on: other + "/")
        #expect(await signIn.look(elsewhere) == .paused)
        #expect(try await sent(elsewhere) == "")
    }

    // spectra-scenario: auto-login / A login did not lead to a sign-in
    @Test func thePauseStaysWhenNothingWasSentAfterAll() async throws {
        let code = login.replacingOccurrences(of: "<button>", with: "<input name='otp'><button>")
        for (html, error, outcome) in [
            (login, FillError.cancelled, SignIn.Outcome.failed(.cancelled)), (login, .unavailable, .failed(.unavailable)), (code, nil, .filled),
        ] {
            let (store, folder) = scratch()
            defer { try? FileManager.default.removeItem(at: folder) }
            let id = try allowed(store)
            let first = try next(store, id)
            #expect(await SignIn(first, read: { _ in secret }).look(try await page(login)) == .sent)
            try first.change(.disconnected)
            let second = try next(store, id)
            let signIn = SignIn(second) { _ in
                if let error { throw error }
                return secret
            }
            #expect(await signIn.begin(try await page(html)) { _, _ in true } == outcome)
            try second.change(.disconnected)
            #expect(try store.status(id).autoLogin == .paused, "\(outcome)")
        }
    }

    // spectra-scenario: auto-login / A page asks for the login in parts
    @Test func aStepAfterTheLoginIsNotAFailedLogin() async throws {
        let account = "<label>帳號 <input name='account' id='who'></label>"
        let hide = "document.getElementById('pw').style.display='none';"
        // What the page does when 登入 is pressed, a page that comes after it, and what that is.
        let rows: [(String, String?, SignIn.Outcome)] = [
            (hide + "document.getElementById('otp').style.display='inline'", nil, .nothing), (hide, nil, .nothing),
            ("", account + "<label>驗證碼 <input name='otp'></label>", .nothing), ("", account, .paused),
            ("", account.replacingOccurrences(of: "id=", with: "value='fictional-user' id="), .paused),
        ]
        for (index, (press, then, outcome)) in rows.enumerated() {
            let (store, folder) = scratch()
            defer { try? FileManager.default.removeItem(at: folder) }
            let signIn = SignIn(try next(store, try allowed(store)), read: { _ in secret }, isStored: { true })
            let web = try await page(
                account + "<input name='password' id='pw' type='password'><input name='otp' id='otp' style='display:none'>"
                    + "<input type='button' value='登入' onclick=\"own('x');\(press)\">")
            // The account is filled in also beside a field for a code, as long as nothing was sent.
            let first = try await page(account + "<input name='otp'>")
            #expect(await signIn.look(first) == .account)
            #expect(await signIn.look(web) == .sent, "row \(index + 1)")
            #expect(try await sent(web) == "own x")
            let after = if let then { try await page(then) } else { web }
            #expect(await signIn.look(after) == outcome, "row \(index + 1)")
            #expect(await signIn.needsThePerson(after) == (outcome == .paused), "row \(index + 1)")
        }
    }

    // spectra-scenario: auto-login / A page asks for the login in parts
    @Test func aStepAfterALoginThatThePersonSentIsNotAFailedLogin() async throws {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let signIn = SignIn(try next(store, try allowed(store)), read: { _ in secret }, isStored: { true })
        let web = try await page(
            "<label>帳號 <input name='account' id='who'></label><span id='rest'><input name='password' id='pw' type='password'><input name='picture'></span><input type='button' value='登入'>")
        #expect(await signIn.look(web) == .filled)
        _ = try await web.evaluateJavaScript("document.getElementById('rest').style.display='none';true")
        #expect(await signIn.look(web) == .nothing)
        #expect(!(await signIn.needsThePerson(web)))
    }

    // spectra-scenario: auto-login / The login cannot be filled in
    @Test func aConfirmedSiteThatCannotBeFilledInSaysWhyOnce() async throws {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let signIn = SignIn(try next(store, try allowed(store)), read: { _ in secret })
        let two = try await page(login + login)
        #expect(await signIn.look(two) == .failed(.unsupportedForm(.several)))
        #expect(await signIn.look(two) == .nothing)
        // Nothing is in the way when it can be filled in after that. What comes after the login is not a login.
        #expect(await signIn.look(try await page(login)) == .sent)
        #expect(await signIn.look(try await page("<form method='post'><input name='account'><input type='password' name='otp'></form>")) == .nothing)
    }

    // spectra-scenario: auto-login / The person allows it
    @Test func aPageThatChangesUnderTheQuestionIsSignedInToAfterwards() async throws {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let signIn = SignIn(try next(store, try store.add("https://vpn.example.org/").id), read: { _ in secret })
        let web = try await page(login)
        let outcome = await signIn.begin(web) { _, _ in
            _ = try? await web.evaluateJavaScript("const p=document.getElementById('pw');p.replaceWith(p.cloneNode(true));true")
            return true
        }
        #expect(outcome == .nothing)
        #expect(try await sent(web) == "")
        #expect(await signIn.look(web) == .sent)
    }

    // spectra-scenario: auto-login / A page is shown
    // spectra-scenario: auto-login / A page is shown / when the button is there
    @Test func theButtonIsThereOnlyWhenThePersonHasToDoSomething() async throws {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let id = try store.add("https://vpn.example.org/").id
        try store.remember(id, enabled: true)
        let web = try await page(login)
        let elsewhere = try await page(login, on: "https://other.example.org/login")
        let code = try await page("<form method='post'><input name='otp'></form>", on: "https://other.example.org/code")
        func make(_ worker: Worker, stored: Bool = true, read: @escaping SecureFill.Read = { _ in secret }) -> SignIn {
            SignIn(worker, read: read, isStored: { stored })
        }
        // Not switched on. Without a stored login it could not do anything.
        let first = try next(store, id)
        #expect(await make(first).needsThePerson(web))
        #expect(!(await make(first, stored: false).needsThePerson(web)))
        #expect(!(await make(first).needsThePerson(code)))
        try first.allowAutoLogin(on: site)
        try first.change(.disconnected)
        // Switched on for this site, and not for the other.
        let second = try next(store, id)
        let signIn = make(second)
        #expect(!(await signIn.needsThePerson(web)))
        #expect(await signIn.needsThePerson(elsewhere))
        #expect(await signIn.look(web) == .sent)
        #expect(!(await signIn.needsThePerson(web)))
        // The site asks again: now the person has to.
        let again = try await page(login)
        #expect(await signIn.look(again) == .paused)
        #expect(await signIn.needsThePerson(again))
        try second.change(.disconnected)
        // The next connection is paused from its beginning.
        let third = try next(store, id)
        #expect(await make(third).needsThePerson(again))
        try third.signedIn()
        let failing = make(third, read: { _ in throw FillError.unavailable })
        #expect(!(await failing.needsThePerson(again)))
        #expect(await failing.look(again) == .failed(.unavailable))
        #expect(await failing.needsThePerson(again))
        // The site asks in parts, and begins again after the login was sent.
        let account = try await page("<form method='post'><label>帳號 <input name='account'></label></form>")
        let parts = make(third)
        #expect(await parts.look(account) == .account)
        #expect(!(await parts.needsThePerson(account)))
        #expect(await parts.look(try await page(login)) == .sent)
        let begun = try await page("<form method='post'><label>帳號 <input name='account'></label></form>")
        #expect(await parts.look(begun) == .paused)
        #expect(await parts.look(begun) == .nothing)
        #expect(await parts.needsThePerson(begun))
        // The keychain is not asked again and again by itself after the person tried it.
        #expect(await failing.begin(again) { _, _ in true } == .failed(.unavailable))
        #expect(await failing.look(again) == .nothing)
    }

    @Test func aLoginThatIsNotStoredIsFoundOutWithoutReadingIt() throws {
        let (store, folder) = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(!SecureFill.isStored(try store.add("https://vpn.example.org/")))
    }
}
