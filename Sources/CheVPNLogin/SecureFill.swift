import Foundation
import Security
import VPNCore
import WebKit

enum FillError: Error, Equatable {
    case unsafeSite, unsupportedForm, unavailable, cancelled, pageChanged, missing
    var message: String {
        switch self {
        case .unsafeSite: "請先確認登入頁使用安全的 HTTPS 連線。"
        case .unsupportedForm: "無法確認唯一的登入表單。請在網站上自行輸入。"
        case .unavailable: "鑰匙圈無法讀取。請確認 macOS 已授權，或自行輸入。"
        case .cancelled: "已取消，未填入任何資料。"
        case .pageChanged: "登入頁已變更，請重新確認網站。"
        case .missing: "這組連線尚未儲存帳密。請先用 che-vpn keychain 指令設定。"
        }
    }
}

enum LoginFields: String, Sendable {
    case username, password, both
    var title: String {
        switch self {
        case .both: "帳號與密碼"
        case .username: "帳號"
        case .password: "密碼"
        }
    }
}

struct FillSite: Equatable {
    let origin: String
    init(_ url: URL) throws {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil,
            let name = url.host?.lowercased(), name.count <= 253,
            name.wholeMatch(of: /[a-z0-9.-]+/) != nil, !name.hasSuffix("."),
            (1...65535).contains(url.port ?? 443)
        else { throw FillError.unsafeSite }
        let port = url.port ?? 443
        origin = "https://" + name + (port == 443 ? "" : ":\(port)")
    }
}

/// Called only by an explicit on-screen button. No command, URL handler or MCP method can invoke it.
@MainActor
enum SecureFill {
    typealias Approval = @MainActor (FillSite, LoginFields) async -> Bool
    typealias Read = @MainActor (LoginFields) throws -> [String: String]

    /// Secrets are arguments, never interpolated into executable code. The isolated world only
    /// returns a fixed outcome. Do not dispatch input events, click, submit or fill OTP controls.
    private static let fillScript = #"""
        if (window !== window.top || !window.isSecureContext || location.origin !== site) return 'stop';
        const visible = x => {
            if (x.disabled || x.readOnly || x.matches(':disabled') || x.closest('[inert],[hidden],[aria-hidden="true"]')) return false;
            const rect=x.getBoundingClientRect();
            if (rect.width < 8 || rect.height < 8 || rect.right <= 0 || rect.bottom <= 0 ||
                rect.top >= innerHeight || rect.left >= innerWidth) return false;
            for (let p=x; p; p=p.parentElement) {
                const s=getComputedStyle(p);
                if (s.display==='none' || s.visibility!=='visible' || Number(s.opacity)<0.1) return false;
            }
            return true;
        };
        const description = x => [
            x.name,x.id,x.autocomplete,x.placeholder,x.getAttribute('aria-label'),...Array.from(x.labels||[],label=>label.innerText)
        ].join(' ').toLowerCase();
        const reserved = /otp|one.time|one_time|token|verification|verify|passcode|2fa|mfa|captcha|challenge|new-password|confirm|secondary|pin\b|code\b|驗證碼|認證碼|動態|一次性|備份碼|簡訊|第二步/;
        const choices=[];
        for (const form of document.forms) {
            if (form.method.toLowerCase()!=='post' || form.autocomplete==='off') continue;
            const action = new URL(form.action,document.baseURI);
            if (action.origin !== site || action.username || action.password) continue;
            if (form.target && form.target!=='_self') continue;
            const controls = Array.from(form.elements);
            if (controls.some(b=>b.hasAttribute('formaction') && new URL(b.formAction,document.baseURI).origin!==site)) continue;
            const inputs=controls.filter(x=>x instanceof HTMLInputElement && visible(x));
            const permitted=x=>x.autocomplete!=='off' && !reserved.test(description(x));
            const passwords = inputs.filter(x=>x.type==='password');
            const users = inputs.filter(x=>['text','email'].includes(x.type) && permitted(x) &&
                /username|user[_-]?id|login|account|email|netid|ldap|帳[號戶]|使用者/.test(description(x)));
            if (users.length>1 || passwords.length>1) continue;
            const user=users[0], pass=passwords[0];
            if (pass && (!permitted(pass) || !/password|passwd|pwd|密碼/.test(description(pass)))) continue;
            if (!user && !pass) continue;
            if (!pass && user.autocomplete!=='username') continue;
            if (!user && pass.autocomplete!=='current-password') continue;
            if (pass && pass.value) continue;
            choices.push({form,user,pass,action:action.href});
        }
        if (choices.length!==1) return 'stop';
        const chosen=choices[0], kind=chosen.user && chosen.pass?'both':(chosen.user?'username':'password');
        if (phase==='prepare') {
            globalThis.cheVPNPending = { ...chosen, scope:nonce, href:location.href, kind };
            return kind;
        }
        const before = globalThis.cheVPNPending;
        if (!before || before.scope!==nonce || before.href!==location.href || before.kind!==kind ||
            before.form!==chosen.form || before.user!==chosen.user || before.pass!==chosen.pass ||
            before.action!==chosen.action) return 'stop';
        if (phase==='verify') return kind;
        delete globalThis.cheVPNPending;
        if (phase!=='fill') return 'stop';
        if (chosen.user && (!values.username || (chosen.user.value && chosen.user.value!==values.username))) return 'stop';
        if (chosen.pass && !values.password) return 'stop';
        const set = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set;
        if (chosen.user) set.call(chosen.user,values.username);
        if (chosen.pass) set.call(chosen.pass,values.password);
        return 'filled';
        """#

    static func perform(_ web: WKWebView, confirm: Approval, read: Read) async throws {
        guard let url = web.url, web.hasOnlySecureContent, !web.isLoading else { throw FillError.unsafeSite }
        let origin = try FillSite(url)
        let nonce = UUID().uuidString
        func step(_ phase: String, values: [String: String] = [:]) async throws -> String {
            guard web.url == url, !web.isLoading, web.hasOnlySecureContent else { throw FillError.pageChanged }
            let response = try await web.callAsyncJavaScript(
                fillScript,
                arguments: ["site": origin.origin, "phase": phase, "values": values, "nonce": nonce],
                in: nil, contentWorld: .defaultClient)
            return response as? String ?? "stop"
        }
        guard let kind = try await LoginFields(rawValue: step("prepare")) else {
            throw FillError.unsupportedForm
        }
        guard await confirm(origin, kind) else { throw FillError.cancelled }
        guard try await step("verify") == kind.rawValue else { throw FillError.pageChanged }
        let values = try read(kind)
        guard try await step("fill", values: values) == "filled" else { throw FillError.pageChanged }
    }

    static func readFromLoginKeychain(_ entry: Endpoint, fields: LoginFields) throws -> [String: String] {
        switch KeychainBroker.verifiedPair(entry) {
        case .available: break
        case .missing: throw FillError.missing
        default: throw FillError.unavailable
        }
        var values: [String: String] = [:]
        for account in fields == .both ? ["username", "password"] : [fields.rawValue] {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: KeychainBroker.service(entry),
                kSecAttrAccount as String: account,
                kSecAttrSynchronizable as String: false,
                kSecMatchLimit as String: kSecMatchLimitOne,
                kSecReturnData as String: true,
            ]
            var ref: CFTypeRef?
            let code = SecItemCopyMatching(query as CFDictionary, &ref)
            if code == errSecUserCanceled { throw FillError.cancelled }
            guard code == errSecSuccess, let bytes = ref as? Data,
                !bytes.isEmpty, let value = String(data: bytes, encoding: .utf8)
            else { throw FillError.unavailable }
            values[account] = value
        }
        return values
    }
}
