import Foundation
import VPNCore
import WebKit

/// Fills in and sends the login: when the person asks for it, and from then on by itself on the sites they confirmed. By
/// itself at most once for each site of a connection.
@MainActor
final class SignIn {
    enum Outcome: Equatable {
        case nothing
        /// The site asks for the login again, or a login of an earlier connection has not led to a connection yet.
        case paused
        case account, filled, sent
        case failed(FillError)

        var note: String? {
            switch self {
            case .nothing: nil
            case .paused: "自動登入已暫停：上次送出的帳密還沒有登入成功，可能是帳密不對。請自行登入，或按「自動登入」再送一次。"
            case .account: "已自動填入帳號，請繼續。出現密碼欄之後會自動填入密碼並登入。"
            case .filled: "已自動填入帳密。這一頁還有要你填的，或找不到唯一的登入鈕，請自行完成並登入。"
            case .sent: "已自動填入並送出帳密。第二步驗證請在網站完成。"
            case .failed(let error): error.message
            }
        }
    }

    private let worker: Worker
    private let read: SecureFill.Read
    private let isStored: () -> Bool
    /// The sites whose login was filled in, and those where only the account was.
    private var done = Set<String>(), named = Set<String>()
    private(set) var stopped = false
    /// The person is asked whether to cancel: nothing is done until they have answered.
    var held = false
    /// A login was sent in this connection.
    private var sentOne = false

    init(_ worker: Worker, read: SecureFill.Read? = nil, isStored: (() -> Bool)? = nil) {
        self.worker = worker
        self.read = read ?? { try SecureFill.readFromLoginKeychain(worker.entry, fields: $0) }
        self.isStored = isStored ?? { SecureFill.isStored(worker.entry) }
    }

    /// Whether the person has to do something for the login of this page, and can have it done. Not while it is left to
    /// `look`, not without a stored login, and not when the page has none to fill in.
    func needsThePerson(_ web: WKWebView) async -> Bool {
        guard !held, !web.isLoading, let url = web.url, let site = try? FillSite(url).origin else { return false }
        if !stopped, worker.maySendLogin, worker.autoLoginSites.contains(site) { return false }
        guard isStored() else { return false }
        return await SecureFill.hasLogin(web)
    }

    /// The person pressed the button. `confirm` shows them the site. Once they confirm it, it is remembered, and the login
    /// is filled in and sent, also when an earlier one failed: once for each time they confirm.
    func begin(_ web: WKWebView, confirm: SecureFill.Approval) async -> Outcome {
        var known = true
        let outcome = await fill(web) { place, fields in
            guard await confirm(place, fields) else { return false }
            do { try self.worker.allowAutoLogin(on: place.origin) } catch {
                known = false
                return false
            }
            self.stopped = false
            self.done.remove(place.origin)
            self.named.remove(place.origin)
            return true
        }
        return known ? outcome : .failed(.notStored)
    }

    /// Looks at the page once. Called again and again, because a page can show its fields later.
    func look(_ web: WKWebView) async -> Outcome {
        guard !stopped, !held, !web.isLoading, let url = web.url,
            let site = try? FillSite(url).origin, worker.autoLoginSites.contains(site)
        else { return .nothing }
        guard worker.maySendLogin else {
            stopped = true
            return .paused
        }
        var again = false
        let outcome = await fill(web) { place, fields in
            if fields == .username { return !self.named.contains(place.origin) }
            again = self.done.contains(place.origin)
            return !again && !self.stopped && !self.held
        }
        if again {
            stopped = true
            return .paused
        }
        switch outcome {
        // Said when the person asks for it, and not each time the page is looked at.
        case .failed(.unsafeSite), .failed(.unsupportedForm), .failed(.pageChanged): return .nothing
        case .failed(.cancelled) where !stopped: return .nothing
        default: return outcome
        }
    }

    private func fill(_ web: WKWebView, confirm: SecureFill.Approval) async -> Outcome {
        var refused = false, recorded = false, place = ""
        // What was recorded for a login that was not sent must not keep the next connection from it.
        defer { if recorded && !sentOne { try? worker.withdrawAutoLogin() } }
        do {
            let result = try await SecureFill.send(
                web,
                confirm: { site, fields in
                    place = site.origin
                    return await confirm(site, fields)
                },
                read: { fields in
                    let values: [String: String]
                    do { values = try self.read(fields) } catch FillError.cancelled {
                        refused = true
                        throw FillError.cancelled
                    }
                    guard !self.stopped, !self.held else { throw FillError.cancelled }
                    // Recorded before anything is sent. An account alone is not sent.
                    if fields != .username {
                        try self.worker.startAutoLogin(on: place)
                        recorded = true
                    }
                    return values
                })
            guard result.fields != .username else {
                named.insert(place)
                return .account
            }
            done.insert(place)
            if result.sent { sentOne = true }
            return result.sent ? .sent : .filled
        } catch let error as FillError {
            // The keychain would be asked again and again.
            if refused || [.missing, .unavailable, .otherAccount].contains(error) { stopped = true }
            return .failed(error)
        } catch {
            // Not allowed any more, or the connection is over, or the page ended while it was filled in: then it is not
            // known whether the login was sent, and the record stays.
            if recorded { sentOne = true }
            stopped = true
            return .nothing
        }
    }
}
