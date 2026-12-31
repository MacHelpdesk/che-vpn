import AppKit
import Foundation
import Testing
import WebKit

@testable import CheVPNLogin

@Test func approvalShowsOnlyTheCanonicalSecureOrigin() throws {
    #expect(
        try FillSite(URL(string: "https://login.example.org:8443/show?private=1#fragment")!).origin
            == "https://login.example.org:8443")
    #expect(try FillSite(URL(string: "https://Sso.example.org:443/")!).origin == "https://sso.example.org")
    for text in [
        "http://auth.example.org", "https://a:b@example.org/path", "file:///private/tmp/x",
        "data:text/plain,hello",
    ] {
        #expect(throws: FillError.unsafeSite) { try FillSite(URL(string: text)!) }
    }
}

@Suite(.serialized)
@MainActor
struct WebLoginTests {
    private let example = """
        <form method="post" action="/login">
          <input name="username" id="who" autocomplete="username">
          <input name="password" id="pw" type="password" autocomplete="current-password">
          <input name="otp" id="otp" autocomplete="one-time-code">
          <button>Test</button>
        </form>
        """
    private func page(_ form: String) async throws -> WKWebView {
        _ = NSApplication.shared
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 640, height: 480), configuration: configuration)
        let html = """
            <!doctype html><meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; form-action 'none'">
            \(form)
            <script>window.attempts = 0; document.addEventListener('submit',e=>{e.preventDefault();window.attempts++});</script>
            """
        web.loadHTMLString(html, baseURL: URL(string: "https://login.example.org/sign-in")!)
        for _ in 0..<200 {
            try await Task.sleep(for: .milliseconds(15))
            if !web.isLoading && web.url?.host == "login.example.org" { return web }
        }
        throw FillError.unavailable
    }

    @discardableResult
    private func fill(_ web: WKWebView, confirm: SecureFill.Approval, read: SecureFill.Read) async throws -> LoginFields {
        try await SecureFill.send(web, confirm: confirm, read: read).fields
    }

    @Test func confirmationPrecedesReadAndThereIsNoSubmitOrOTP() async throws {
        let web = try await page(example)
        var approved = false
        try await fill(web) { site, fields in
            #expect(site.origin == "https://login.example.org")
            #expect(fields == .both)
            approved = true
            return true
        } read: { fields in
            #expect(approved && fields == .both)
            return ["username": "fictional-user", "password": "synthetic_'_only"]
        }
        let filled = try await web.evaluateJavaScript(
            """
                document.getElementById("who").value === "fictional-user" &&
                document.getElementById("pw").value === "synthetic_'_only" &&
                document.getElementById("otp").value === "" && window.attempts === 0
            """)
        #expect(filled as? Bool == true)
    }

    @Test func cancelNeverReadsAnything() async throws {
        let web = try await page(example)
        await #expect(throws: FillError.cancelled) {
            try await fill(
                web, confirm: { _, _ in false },
                read: { _ in
                    Issue.record("未同意前不能讀取")
                    return [:]
                })
        }
    }

    @Test func mutationDuringConfirmationPreventsAnyKeychainRead() async throws {
        let web = try await page(example)
        await #expect(throws: FillError.pageChanged) {
            try await fill(
                web,
                confirm: { _, _ in
                    _ = try? await web.evaluateJavaScript(
                        "document.forms[0].action='https://other.example.org/login'")
                    return true
                },
                read: { _ in
                    Issue.record("表單變動後不能讀取")
                    return [:]
                })
        }
    }

    // spectra-scenario: keychain-fill / The person asks for the login to be filled in
    // spectra-scenario: keychain-fill / The person asks for the login to be filled in / pages that are not filled in
    @Test func aPageThatIsNotFilledInSaysWhy() async throws {
        let account = "<input name='account' id='who'>"
        let password = "<input type='password' name='password' id='pw' autocomplete='current-password'>"
        let forgot = "<form method='post' action='/forgot'><label>帳號 <input name='forgot'></label></form>"
        let rows: [(String, FillObstacle)] = [
            (example + example, .several),
            ("<form method='post'>\(account)<input name='username'>\(password)</form>", .several),
            ("<form method='post'><input type='password' name='password'><input type='password' name='confirm'></form>", .several),
            (example.replacingOccurrences(of: "method=\"post\"", with: "method=\"get\""), .destination),
            (example.replacingOccurrences(of: "action=\"/login\"", with: "action=\"https://unrelated.example.org/\""), .destination),
            ("<form method='post'>\(account)<input type='password' name='password' value='x'></form>", .filled),
            ("<form method='post'><input type='password' name='otp' autocomplete='one-time-code'></form>", .nothing),
            ("<form method='post'><input type='password' autocomplete='new-password'></form>", .nothing),
            ("<form method='post'><input type='password' name='password' style='display:none'></form>", .nothing),
            ("<form method='post'><input name='q'></form>", .nothing), ("<p>QR</p>", .nothing),
            // Subscribing to a newsletter also asks for an address, and has no password.
            ("<form method='post'><input type='email' name='email'></form>", .unclear),
            ("<form method='post'><input type='password' name='password'></form>", .unclear),
            // A password field that is not for the password of an account: signing up, or a code.
            ("<form method='post'>\(account)<input type='password' name='password' autocomplete='new-password'></form>", .unclear),
            ("<form method='post'>\(account)<input type='password' name='otp'></form>", .unclear),
            ("<form method='post'>\(account)<input type='password' name='password' placeholder='Password or passcode'></form>", .unclear),
            // The names of the fields do not hide what the form says of itself.
            ("<form method='post' action='https://other.example.org/'>\(account)\(password)<input type='hidden' name='loose'></form>", .destination),
            ("<form method='get'>\(account)\(password)<input type='checkbox' id='loose'></form>", .destination),
            ("<form method='post' action='https://other.example.org/'>\(account)\(password)<input type='hidden' name='action' value='/login'></form>", .destination),
            ("<form method='get'>\(account)\(password)<input type='hidden' name='method' value='post'></form>", .destination),
            ("<form method='post' target='elsewhere'>\(account)\(password)<input type='hidden' name='target' value='_self'></form>", .destination),
            // A button that would send the login elsewhere, or into the address.
            ("<form method='post'>\(account)\(password)<input type='image' formaction='https://other.example.org/' alt='go'></form>", .destination),
            ("<form method='post'>\(account)\(password)<button formaction='https://other.example.org/'>go</button></form>", .destination),
            ("<form method='post'>\(account)\(password)<button formmethod='get'>go</button></form>", .destination),
            ("<form method='post'>\(account)\(password)<button formtarget='elsewhere'>go</button></form>", .destination),
            ("<form method='post' id='f'>\(account)\(password)</form><button form='f' formmethod='get'>go</button>", .destination),
            // What cannot be seen, also when a button has the name of the way up from the form.
            ("<div style='opacity:0'><form method='post' id='f'>\(account)\(password)</form></div><button form='f' name='parentElement'>go</button>", .nothing),
            ("<div style='opacity:0'><form method='post'><input name='parentElement'>\(account)\(password)</form></div>", .nothing),
            // The login itself is not filled in: then the form for a forgotten password is not either.
            ("<form method='post'>\(account)<input type='password' name='password' value='x'></form>\(forgot)", .filled),
            ("<form method='get'>\(account)\(password)</form>\(forgot)", .destination),
            ("<form method='post'>\(account)<input type='password' name='password' autocomplete='new-password'></form>\(forgot)", .unclear),
            ("\(account)<input type='password' name='password' value='x'>\(forgot)", .filled),
            // Two forms that ask for an account only.
            ("<form method='post'>\(account)</form><form method='post'>\(account)</form>", .several),
        ]
        for (index, row) in rows.enumerated() {
            let web = try await page(row.0)
            await #expect(throws: FillError.unsupportedForm(row.1), "row \(index + 1)") {
                try await fill(
                    web,
                    confirm: { _, _ in
                        Issue.record("表單不適合填入")
                        return true
                    },
                    read: { _ in
                        Issue.record("不可讀取帳密")
                        return [:]
                    })
            }
        }
        // Each has its own sentence, and each leaves the person a way to go on.
        let messages = FillObstacle.allCases.map { FillError.unsupportedForm($0).message }
        #expect(Set(messages).count == messages.count && messages.allSatisfy { $0.contains("請") })
        #expect(FillError.unsupportedForm(.nothing).message.contains("驗證方式"))
    }

    /// Whether the person can do something about the page. Nothing is asked, read or changed for it.
    @Test func aPageWithoutALoginNeedsNobody() async throws {
        for (html, needed) in [
            (example, true), (example + example, true), (example.replacingOccurrences(of: "\"post\"", with: "\"get\""), true),
            ("<form method='post'><label>帳號 <input name='account'></label></form>", true),
            ("<p>QR</p>", false), ("<form method='post'><input name='otp' autocomplete='one-time-code'></form>", false),
        ] {
            let web = try await page(html)
            #expect(await SecureFill.hasLogin(web) == needed, "\(html)")
            let typed = try await web.evaluateJavaScript("Array.from(document.querySelectorAll('input')).some(x=>x.value)")
            #expect(typed as? Bool == false)
        }
        // An account beside a field for a code is a login, and after the login it is not.
        let code = try await page("<form method='post'><label>帳號 <input name='account'></label><input name='otp'></form>")
        #expect(await SecureFill.hasLogin(code))
        #expect(!(await SecureFill.hasLogin(code, sent: true)))
    }

    // spectra-scenario: keychain-fill / The person asks for the login to be filled in / other forms beside the login
    @Test func anotherFormDoesNotHideTheLogin() async throws {
        let others = [
            // Forgotten password, signing up, a code, a newsletter, and forms that lead elsewhere.
            "<form method='post'><label>帳號 <input name='forgot'></label></form>",
            "<form method='post'><input name='username'><input type='password' name='password' autocomplete='new-password'></form>",
            "<form method='post'><input name='account'><input type='password' name='otp'></form>",
            "<form method='post'><input type='email' name='email'></form>",
            "<form method='get' action='http://['><input name='account'></form>",
            "<form method='post' action='http://['><input name='account'></form>",
            "<form method='post' action='https://other.example.org/'><input name='account'></form>",
        ]
        for other in others {
            for html in [example + other, other + example] {
                let web = try await page(html)
                let filled = try await fill(
                    web, confirm: { _, fields in fields == .both }, read: { _ in ["username": "fictional-user", "password": "synthetic"] })
                #expect(filled == .both, "\(other)")
                // Nothing in the other form.
                let count = try await web.evaluateJavaScript(
                    "Array.from(document.querySelectorAll('input')).filter(x=>x.value).map(x=>x.id).sort().join()")
                #expect(count as? String == "pw,who", "\(other)")
            }
        }
        // A field that is not to be filled in is left alone, and does not count as a second account.
        let web = try await page(
            "<form method='post'><input name='username' id='who'><input name='email' id='mail' autocomplete='off'><input type='password' name='password' id='pw'></form>")
        try await fill(
            web, confirm: { $1 == .both }, read: { _ in ["username": "fictional-user", "password": "synthetic"] })
        #expect(try await web.evaluateJavaScript("document.getElementById('mail').value") as? String == "")
        #expect(try await web.evaluateJavaScript("document.getElementById('who').value") as? String == "fictional-user")
    }

    // spectra-scenario: keychain-fill / The person asks for the login to be filled in / a page without a form
    /// Made like a page that is in use: the fields belong to no form, the way to verify decides which are shown, the
    /// password is marked `off`, and a form that is not shown belongs to another way to sign in.
    @Test func fieldsThatBelongToNoFormAreFilledIn() async throws {
        let web = try await page(
            """
            <form id="shared" method="post" action="/shared" style="display:none"><input name="sharedLoginUser" id="shared-user"></form>
            <label for="acct">帳號(Account)</label><input type="text" id="acct" name="acct" required maxlength="64">
            <label for="method">驗證方式(Login Type)</label><select id="method"><option>QR Code</option><option>Password + OTP</option></select>
            <div id="more" style="display:none">
              <label for="pwd">密碼(Password)</label><input type="password" id="pwd" name="pwd" autocomplete="off" required>
              <label for="otp">OTP(OTP)</label><input type="text" id="otp" name="otp" required>
            </div>
            <input type="button" value="登入">
            """)
        let values = ["username": "fictional-user", "password": "synthetic"]
        for expected in [LoginFields.username, .both] {
            let filled = try await fill(
                web,
                confirm: { site, fields in
                    // The person is told that the page does not say where the fields are sent.
                    #expect(!site.statesDestination && site.origin == "https://login.example.org")
                    return fields == expected
                }, read: { _ in values })
            #expect(filled == expected)
            _ = try await web.evaluateJavaScript("document.getElementById('more').style.display='block';true")
        }
        let state = try await web.evaluateJavaScript(
            "['acct','pwd','otp','shared-user'].map(x=>document.getElementById(x).value).join('|')+window.attempts")
        #expect(state as? String == "fictional-user|synthetic||0")
    }

    // spectra-scenario: keychain-fill / The person asks for the login to be filled in / a page that asks browsers not to fill it in
    @Test func thePersonDecidesAlsoWhereThePageAsksBrowsersNotToFill() async throws {
        for html in [
            "<form method='post' autocomplete='off'><input name='username' id='who' aria-label='使用者帳號 （不包含@example.org）'><input type='password' name='password' id='pw'></form>",
            "<form method='post'><input name='username' id='who' autocomplete='off'><input type='password' name='password' id='pw' autocomplete='off'></form>",
        ] {
            let web = try await page(html)
            let filled = try await fill(
                web,
                confirm: { site, fields in site.statesDestination && fields == .both },
                read: { _ in ["username": "fictional-user", "password": "synthetic"] })
            #expect(filled == .both)
        }
    }

    // spectra-scenario: keychain-fill / The person asks for the login to be filled in / names that a form uses itself
    @Test func aLoginWithFieldsNamedLikeAPropertyIsFilledIn() async throws {
        let web = try await page(
            example.replacingOccurrences(
                of: "<button>", with: ["loose", "action", "method", "target", "elements", "parentElement"].map { "<input type='hidden' name='\($0)'>" }.joined() + "<button formmethod='post' formaction='/login'>"))
        let filled = try await fill(
            web, confirm: { site, fields in site.statesDestination && fields == .both },
            read: { _ in ["username": "fictional-user", "password": "synthetic"] })
        #expect(filled == .both)
    }

    // spectra-scenario: keychain-fill / The person asks for the login to be filled in / buttons that send the login nowhere else
    @Test func aHarmlessButtonDoesNotKeepTheLoginFromBeingFilledIn() async throws {
        for button in [
            "<button formmethod='dialog'>Cancel</button>", "<button type='button' formmethod='get'>Show</button>",
            "<button type='button' formaction='https://other.example.org/'>Help</button>", "<button formtarget='_top'>go</button>",
            "<button formtarget='_SELF' formmethod='POST' formaction=''>go</button>",
        ] {
            let web = try await page(example.replacingOccurrences(of: "<button>Test</button>", with: button))
            let filled = try await fill(
                web, confirm: { _, fields in fields == .both }, read: { _ in ["username": "fictional-user", "password": "synthetic"] })
            #expect(filled == .both, "\(button)")
        }
    }

    // spectra-scenario: keychain-fill / The person asks for the login to be filled in / the button is pressed again
    @Test func aSecondPressDoesNotFillInAnotherForm() async throws {
        let web = try await page(example + "<form method='post' action='/forgot'><label>帳號 <input name='forgot' id='forgot'></label></form>")
        let values = ["username": "fictional-user", "password": "synthetic"]
        #expect(try await fill(web, confirm: { _, _ in true }, read: { _ in values }) == .both)
        await #expect(throws: FillError.unsupportedForm(.filled)) {
            try await fill(web, confirm: { _, _ in true }, read: { _ in values })
        }
        #expect(try await web.evaluateJavaScript("document.getElementById('forgot').value") as? String == "")
    }

    // spectra-scenario: keychain-fill / The person asks for the login to be filled in / a page that asks for the password later
    @Test func theAccountIsFilledInFirstAndThePasswordWhenItsFieldIsThere() async throws {
        let web = try await page(
            """
            <form method="post" action="/login">
              <label>帳號 <input name="account" id="who"></label>
              <select id="type"><option>QR Code</option><option>Password</option></select>
              <span id="later" style="display:none"><input name="password" id="pw" type="password"></span>
            </form>
            """)
        func press(_ expected: LoginFields, _ values: [String: String]) async throws -> LoginFields {
            try await fill(web, confirm: { $1 == expected }, read: { _ in values })
        }
        func value(_ id: String) async throws -> String? {
            try await web.evaluateJavaScript("document.getElementById('\(id)').value") as? String
        }
        #expect(try await press(.username, ["username": "fictional-user"]) == .username)
        #expect(try await value("who") == "fictional-user")
        #expect(try await value("pw") == "")
        _ = try await web.evaluateJavaScript("document.getElementById('later').style.display='inline';true")
        #expect(try await press(.both, ["username": "fictional-user", "password": "synthetic"]) == .both)
        #expect(try await value("who") == "fictional-user")
        #expect(try await value("pw") == "synthetic")
        #expect(try await web.evaluateJavaScript("window.attempts===0") as? Bool == true)
    }

    // spectra-scenario: keychain-fill / Another account is typed already
    @Test func anotherAccountIsNotReplaced() async throws {
        let web = try await page(example)
        _ = try await web.evaluateJavaScript("document.getElementById('who').value='someone-else'")
        await #expect(throws: FillError.otherAccount) {
            try await fill(
                web, confirm: { _, _ in true }, read: { _ in ["username": "fictional-user", "password": "synthetic"] })
        }
        let kept = try await web.evaluateJavaScript(
            "document.getElementById('who').value==='someone-else' && document.getElementById('pw').value===''")
        #expect(kept as? Bool == true)
        #expect(FillError.otherAccount.message.contains("帳號"))
    }

    @Test func replacedInputWithIdenticalIDRequiresFreshApproval() async throws {
        let web = try await page(example)
        await #expect(throws: FillError.pageChanged) {
            try await fill(
                web,
                confirm: { _, _ in
                    _ = try? await web.evaluateJavaScript(
                        "const p=document.getElementById('pw');p.replaceWith(p.cloneNode(true));true")
                    return true
                },
                read: { _ in
                    Issue.record("不得讀取")
                    return [:]
                })
        }
    }

    @Test func passwordOrUsernameOnlyRequestsOnlyThatSingleItem() async throws {
        for (type, name, ac, fields): (String, String, String, LoginFields) in [
            ("text", "username", "username", .username),
            ("password", "password", "current-password", .password),
        ] {
            let html = "<form method='post'><input type='\(type)' name='\(name)' autocomplete='\(ac)'></form>"
            let web = try await page(html)
            try await fill(
                web,
                confirm: { _, f in
                    #expect(f == fields)
                    return true
                },
                read: { f in
                    #expect(f == fields)
                    return [name: "synthetic"]
                })
            let result = try await web.evaluateJavaScript(
                "document.querySelector('input').value==='synthetic' && window.attempts===0")
            #expect(result as? Bool == true)
        }
    }

    @Test func existingPasswordIsNeverReplaced() async throws {
        let web = try await page(example)
        _ = try await web.evaluateJavaScript("document.getElementById('pw').value='already-filled'")
        await #expect(throws: FillError.unsupportedForm(.filled)) {
            try await fill(
                web,
                confirm: { _, _ in
                    Issue.record("不該詢問")
                    return true
                },
                read: { _ in
                    Issue.record("不得讀取")
                    return [:]
                })
        }
    }
}
