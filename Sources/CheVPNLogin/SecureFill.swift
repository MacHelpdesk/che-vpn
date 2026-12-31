import Foundation
import Security
import VPNCore
import WebKit

/// Why the login of a page is not filled in. The script returns one of these words.
enum FillObstacle: String, CaseIterable {
    /// No field for an account or a password can be seen.
    case nothing
    /// More than one form, account or password.
    case several
    /// The form is not sent to this site with POST.
    case destination
    /// The password field is not empty.
    case filled
    /// There is a form, but its fields do not say well enough what they are.
    case unclear

    var message: String {
        switch self {
        case .nothing: "這一頁看不到帳號或密碼欄。請先選擇使用密碼的驗證方式，或在網站上自行輸入。"
        case .several: "這一頁有不只一個登入表單，或有不只一個帳號或密碼欄，無法確認要填哪一個。請在網站上自行輸入。"
        case .destination: "這個登入表單不是用安全的方式送回目前的網站，所以沒有填入。請先確認網站，再自行輸入。"
        case .filled: "密碼欄已經有內容，沒有更動。要自動登入時，請先清空密碼欄，再按「自動登入」。"
        case .unclear: "無法確認這一頁的欄位是登入用的帳號或密碼。請在網站上自行輸入。"
        }
    }
}

enum FillError: Error, Equatable {
    case unsafeSite, unsupportedForm(FillObstacle), unavailable, cancelled, pageChanged, missing, otherAccount, notStored
    var message: String {
        switch self {
        case .unsafeSite: "請先確認登入頁使用安全的 HTTPS 連線。"
        case .unsupportedForm(let obstacle): obstacle.message
        case .unavailable: "鑰匙圈無法讀取。請確認 macOS 已授權，或自行輸入。"
        case .cancelled: "已取消，未填入任何資料。"
        case .pageChanged: "登入頁已變更，請重新確認網站。"
        case .otherAccount: "帳號欄已經有另一個帳號，沒有填入任何資料。要用鑰匙圈裡的帳號時，請先清空帳號欄，再按「自動登入」。"
        case .notStored: "這個網站沒有存下來，所以沒有送出帳密。請再按一次「自動登入」。"
        case .missing: "這組連線尚未儲存帳密。請先用 che-vpn keychain 指令設定。"
        }
    }
}

enum LoginFields: String, Sendable {
    case username, password, both
}

struct FillSite: Equatable {
    let origin: String
    /// False when the fields belong to no form: a program of the page sends them, and nothing says where.
    var statesDestination = true
    /// The account is there, and what is asked for is something else: a code, or what follows a login that was sent.
    var isPastAccount = false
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

/// Called by `SignIn` only: when the person pressed the button of the window, or on a site that they confirmed with it. No
/// command, URL handler or MCP method can invoke it.
@MainActor
enum SecureFill {
    typealias Approval = @MainActor (FillSite, LoginFields) async -> Bool
    typealias Read = @MainActor (LoginFields) throws -> [String: String]

    /// Secrets are arguments, never interpolated into executable code. The isolated world only
    /// returns a fixed outcome. Do not dispatch input events or fill OTP controls. No button is pressed but the one that signs
    /// in.
    private static let fillScript = #"""
        if (window !== window.top || !window.isSecureContext || location.origin !== site) return 'stop';
        // What an element says of itself. A form gives its field of that name instead when it has one.
        const read = (kind,x,name) => Object.getOwnPropertyDescriptor(kind.prototype,name).get.call(x);
        // `anywhere`: also when one has to scroll to it.
        const visible = (x,anywhere) => {
            if (x.disabled || x.readOnly || x.matches(':disabled') || x.closest('[inert],[hidden],[aria-hidden="true"]')) return false;
            const rect=x.getBoundingClientRect();
            if (rect.width < 8 || rect.height < 8) return false;
            if (!anywhere && (rect.right <= 0 || rect.bottom <= 0 ||
                rect.top >= innerHeight || rect.left >= innerWidth)) return false;
            for (let p=x; p; p=read(Node,p,'parentElement')) {
                const s=getComputedStyle(p);
                if (s.display==='none' || s.visibility!=='visible' || Number(s.opacity)<0.1) return false;
            }
            return true;
        };
        const description = x => [
            x.name,x.id,x.autocomplete,x.placeholder,x.getAttribute('aria-label'),...Array.from(x.labels||[],label=>label.innerText)
        ].join(' ').toLowerCase();
        const reserved = /otp|one.time|one_time|token|verification|verify|passcode|2fa|mfa|captcha|challenge|new-password|confirm|secondary|pin\b|code\b|驗證碼|認證碼|動態|一次性|備份碼|簡訊|第二步/;
        const named = x => /username|user[_-]?id|login|account|netid|ldap|帳[號戶]|使用者/.test(description(x));
        const account = x => ['text','email'].includes(x.type) && !reserved.test(description(x)) && (named(x) || /email/.test(description(x)));
        const address = x => { try { return new URL(x,document.baseURI); } catch { return null; } };
        const own = (form,name) => read(HTMLFormElement,form,name);
        // A button can send its form to another place, or into the address. `elements` leaves out those with an image.
        const buttons=Array.from(document.querySelectorAll('button,input[type=submit],input[type=image]'));
        // The page is the top one here: `_top` and `_parent` are this window.
        const here = x => ['','_self','_top','_parent'].includes(x.toLowerCase());
        const diverts = b => ['submit','image'].includes(b.type) && b.formMethod!=='dialog' &&
            ((b.hasAttribute('formaction') && address(b.formAction)?.origin!==site) ||
            (b.hasAttribute('formmethod') && b.formMethod!=='post') || (b.hasAttribute('formtarget') && !here(b.formTarget)));
        // Fields that belong to no form count as one login: some pages send them with a program of their own.
        const all=Array.from(document.querySelectorAll('input')), loose={elements:all.filter(x=>!x.form)};
        // The login of a form, a word that says why it cannot be filled in, or nothing when it is not a login.
        const examine = form => {
            const whole = form===loose, controls = Array.from(whole ? loose.elements : own(form,'elements'));
            const inputs = controls.filter(x=>x instanceof HTMLInputElement && visible(x));
            // Every password field that can be seen counts, one for a code or a new password as well.
            const passwords = inputs.filter(x=>x.type==='password');
            let users = inputs.filter(account);
            if (!users.length && passwords.every(x=>reserved.test(description(x)))) return null;
            // `autocomplete="off"` is about what a browser does by itself, and here the person asks. It still tells the
            // account from another field beside it.
            if (users.length>1) users = users.filter(x=>x.autocomplete!=='off');
            const action = whole ? null : address(own(form,'action'));
            if (!whole && (own(form,'method')!=='post' || !action || action.origin !== site || action.username || action.password ||
                !here(own(form,'target')) ||
                buttons.some(b=>b.form===form && diverts(b)))) return 'destination';
            if (users.length>1 || passwords.length>1) return 'several';
            const user=users[0], pass=passwords[0];
            if (!user && !pass) return 'several';
            if (pass && reserved.test(description(pass))) return 'unclear';
            if (pass && !/password|passwd|pwd|密碼/.test(description(pass))) return 'unclear';
            // Without a password the field has to say more than that it takes an address.
            if (!pass && user.autocomplete!=='username' && !named(user)) return 'unclear';
            if (!user && pass.autocomplete!=='current-password') return 'unclear';
            if (pass && pass.value) return 'filled';
            return {form:whole?null:form,user,pass,action:whole?'':action.href};
        };
        const found=[...Array.from(read(Document,document,'forms')),loose].map(examine).filter(x=>x);
        const logins=found.filter(x=>typeof x==='object');
        // A form with a password is the login. One that asks for an account only counts when no password field can be
        // seen on the whole page, because it can also be the form for a forgotten password.
        const asked=all.some(x=>x.type==='password' && visible(x));
        const choices=asked ? logins.filter(x=>x.pass) : logins;
        if (choices.length!==1) {
            if (phase!=='prepare') return 'stop';
            if (choices.length>1) return 'several';
            return ['filled','destination','several','unclear'].find(x=>found.includes(x)) || (logins.length ? 'unclear' : 'nothing');
        }
        const chosen=choices[0], kind=chosen.user && chosen.pass?'both':(chosen.user?'username':'password');
        if (phase==='prepare') {
            globalThis.cheVPNPending = { ...chosen, scope:nonce, href:location.href, kind };
            const past = kind==='username' && ((chosen.user.value && globalThis.cheVPNSent) ||
                all.some(x=>x!==chosen.user && ['text','tel','number','password'].includes(x.type) &&
                    reserved.test(description(x)) && visible(x)));
            return kind + (past ? ' past' : '') + (chosen.form ? '' : ' loose');
        }
        const before = globalThis.cheVPNPending;
        if (!before || before.scope!==nonce || before.href!==location.href || before.kind!==kind ||
            before.form!==chosen.form || before.user!==chosen.user || before.pass!==chosen.pass ||
            before.action!==chosen.action) return 'stop';
        if (phase==='verify') return kind;
        delete globalThis.cheVPNPending;
        if (phase!=='fill') return 'stop';
        if ((chosen.user && !values.username) || (chosen.pass && !values.password)) return 'stop';
        if (chosen.user && chosen.user.value && chosen.user.value!==values.username) return 'other';
        // Not without the password, and not when the person still has to type something, as a code.
        let send=null;
        const rest = Array.from(document.querySelectorAll('input,textarea,select[required]')).filter(x=>
            (chosen.form ? x.form===chosen.form : !x.form) && x!==chosen.user && x!==chosen.pass && !x.value &&
            visible(x,true) && !['checkbox','radio','button','submit','image','reset','file'].includes(x.type));
        if (chosen.pass && !rest.length) {
            const text = b => [b.value,b.innerText,b.getAttribute('aria-label'),b.title].join(' ').toLowerCase();
            const signs = b => /登入|登錄|sign[\s-]*in|log[\s-]*in/.test(text(b));
            const other = b => /忘記|註冊|申請|取消|清除|重設|切換|其他|說明|幫助|顯示|隱藏|qr|forg[eo]t|register|sign[\s-]*up|cancel|reset|clear|other|another|help|\b(show|hide|with)\b/.test(text(b));
            const all=Array.from(document.querySelectorAll('button,input[type=button],input[type=submit],input[type=image]'))
                .filter(b=>visible(b,true) && !other(b) && (chosen.form ? b.form===chosen.form : !b.form));
            const sends=chosen.form ? all.filter(b=>['submit','image'].includes(b.type) && b.formMethod!=='dialog') : [];
            const fits=all.filter(signs), both=fits.filter(b=>sends.includes(b));
            if (both.length===1) send=both[0];
            // One that says 登入 and sends nothing can be about the login; beside one that sends it is not certain which.
            else if (fits.length===1 && !sends.length) send=fits[0];
            else if (!fits.length && sends.length===1) send=sends[0];
        }
        const set = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set;
        if (chosen.user) set.call(chosen.user,values.username);
        if (chosen.pass) set.call(chosen.pass,values.password);
        // Then the person sends it.
        if (chosen.pass) globalThis.cheVPNSent = true;
        if (!send) return 'done';
        // After the answer: the press can end the page, and the answer with it.
        setTimeout(()=>send.click(),0);
        return 'sent';
        """#

    /// Whether the page has a login, or one that cannot be filled in: then the person is told why when they ask for it.
    /// `sent`: it had a login already. Then what follows it, as a code, is none, also when the account is still there.
    static func hasLogin(_ web: WKWebView, sent: Bool = false) async -> Bool {
        var past = false
        do {
            _ = try await send(
                web,
                confirm: { site, _ in
                    past = sent && site.isPastAccount
                    return false
                }, read: { _ in throw FillError.cancelled })
            return false
        } catch FillError.unsupportedForm(let obstacle) { return obstacle != .nothing } catch {
            return error as? FillError == .cancelled && !past
        }
    }

    /// Fills in the login and presses the button that signs in, when there is exactly one and nothing is left to type.
    static func send(
        _ web: WKWebView, confirm: Approval, read: Read
    ) async throws -> (fields: LoginFields, sent: Bool) {
        guard let url = web.url, web.hasOnlySecureContent, !web.isLoading else { throw FillError.unsafeSite }
        var origin = try FillSite(url)
        let nonce = UUID().uuidString
        func step(_ phase: String, values: [String: String] = [:]) async throws -> String {
            guard web.url == url, !web.isLoading, web.hasOnlySecureContent else { throw FillError.pageChanged }
            let response = try await web.callAsyncJavaScript(
                fillScript,
                arguments: ["site": origin.origin, "phase": phase, "values": values, "nonce": nonce],
                in: nil, contentWorld: .defaultClient)
            return response as? String ?? "stop"
        }
        var answer = try await step("prepare")
        if answer.hasSuffix(" loose") {
            origin.statesDestination = false
            answer.removeLast(" loose".count)
        }
        if answer.hasSuffix(" past") {
            origin.isPastAccount = true
            answer.removeLast(" past".count)
        }
        guard let kind = LoginFields(rawValue: answer) else {
            throw FillObstacle(rawValue: answer).map(FillError.unsupportedForm) ?? .unsafeSite
        }
        guard await confirm(origin, kind) else { throw FillError.cancelled }
        guard try await step("verify") == kind.rawValue else { throw FillError.pageChanged }
        let values = try read(kind)
        switch try await step("fill", values: values) {
        case "done": return (kind, false)
        case "sent": return (kind, true)
        case "other": throw FillError.otherAccount
        default: throw FillError.pageChanged
        }
    }

    /// Whether the keychain has both items. Nothing of them is read, so the person is not asked.
    static func isStored(_ entry: Endpoint) -> Bool {
        ["username", "password"].allSatisfy { account in
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: KeychainBroker.service(entry),
                kSecAttrAccount as String: account,
                kSecAttrSynchronizable as String: false,
            ]
            return SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess
        }
    }

    static func readFromLoginKeychain(_ entry: Endpoint, fields: LoginFields) throws -> [String: String] {
        try values(of: KeychainBroker.verifiedPair(entry), fields: fields) { account in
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
            return (code, ref as? Data)
        }
    }

    /// `inaccessible` is also what che-keychain says once the person chose 永遠允許 for this program: the item is then
    /// not its own alone any more. The keychain decides who may read it, so it is asked.
    static func values(
        of state: CredentialState, fields: LoginFields, copy: (String) -> (OSStatus, Data?)
    ) throws -> [String: String] {
        switch state {
        case .available, .inaccessible: break
        case .missing: throw FillError.missing
        case .incomplete, .unavailable, .cancelled: throw FillError.unavailable
        }
        var values: [String: String] = [:]
        for account in fields == .both ? ["username", "password"] : [fields.rawValue] {
            let (code, data) = copy(account)
            if code == errSecUserCanceled { throw FillError.cancelled }
            if code == errSecItemNotFound { throw FillError.missing }
            guard code == errSecSuccess, let bytes = data,
                !bytes.isEmpty, let value = String(data: bytes, encoding: .utf8)
            else { throw FillError.unavailable }
            values[account] = value
        }
        return values
    }
}
