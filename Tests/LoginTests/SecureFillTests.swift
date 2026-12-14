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

    @Test func confirmationPrecedesReadAndThereIsNoSubmitOrOTP() async throws {
        let web = try await page(example)
        var approved = false
        try await SecureFill.perform(web) { site, fields in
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
            try await SecureFill.perform(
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
            try await SecureFill.perform(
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

    @Test func rejectsAmbiguousHiddenSecondFactorAndExternalForms() async throws {
        let forms = [
            example + example,
            example.replacingOccurrences(of: "method=\"post\"", with: "method=\"get\""),
            example.replacingOccurrences(
                of: "action=\"/login\"", with: "action=\"https://unrelated.example.org/\""),
            "<form method='post'><input type='password' name='otp' autocomplete='one-time-code'></form>",
            "<form method='post'><input type='password' autocomplete='new-password'></form>",
            "<form method='post'><input type='password' name='password' style='display:none'></form>",
            "<form method='post'><input name='q'></form>",
            "<form method='post'><input type='password' name='password'><input type='password' name='confirm'></form>",
        ]
        for html in forms {
            let web = try await page(html)
            await #expect(throws: FillError.unsupportedForm) {
                try await SecureFill.perform(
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
    }

    @Test func replacedInputWithIdenticalIDRequiresFreshApproval() async throws {
        let web = try await page(example)
        await #expect(throws: FillError.pageChanged) {
            try await SecureFill.perform(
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
            try await SecureFill.perform(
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
        await #expect(throws: FillError.unsupportedForm) {
            try await SecureFill.perform(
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
