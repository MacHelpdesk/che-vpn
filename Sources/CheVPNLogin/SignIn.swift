import Foundation
import VPNCore
import WebKit

/// Fills in and sends the login by itself, on the sites the person allowed. At most once for each site of a connection.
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
            case .paused: "自動登入已暫停：上次送出的帳密還沒有登入成功，可能是帳密不對。請自行登入，成功之後才會恢復。"
            case .account: "已自動填入帳號，請繼續。出現密碼欄之後會自動填入密碼。"
            case .filled: "已自動填入帳密。這一頁還有要你填的，或找不到唯一的登入鈕，請自行完成並登入。"
            case .sent: "已自動填入並送出帳密。第二步驗證請在網站完成。"
            case .failed(let error): error.message + "這次不再自動登入。"
            }
        }
    }

    private let worker: Worker
    private let read: SecureFill.Read
    /// The sites whose login was filled in, and those where only the account was.
    private var done = Set<String>(), named = Set<String>()
    private(set) var stopped = false
    /// An AI tool asked for the connection: nothing is done before the person allows this one.
    private(set) var permitted: Bool

    init(_ worker: Worker, read: SecureFill.Read? = nil) {
        self.worker = worker
        permitted = worker.byPerson
        self.read = read ?? { try SecureFill.readFromLoginKeychain(worker.entry, fields: $0) }
    }

    /// Whether the window has anything to do with it in this connection.
    var isOn: Bool { !stopped && worker.entry.autoLogin != nil }

    /// Whether the person has to allow this connection first.
    var asks: Bool { isOn && !permitted }

    func permit() { permitted = true }

    /// The person does it, or has not allowed it.
    func stop() { stopped = true }

    /// Looks at the page once. Called again and again, because a page can show its fields later.
    func look(_ web: WKWebView) async -> Outcome {
        guard isOn, permitted, let allowed = worker.entry.autoLogin, !web.isLoading, let url = web.url,
            let site = try? FillSite(url).origin, allowed.sites.contains(site)
        else { return .nothing }
        guard worker.maySendLogin else {
            stop()
            return .paused
        }
        var again = false
        do {
            let result = try await SecureFill.send(
                web,
                confirm: { place, fields in
                    if fields == .username { return !self.named.contains(place.origin) }
                    again = self.done.contains(place.origin)
                    return !again && !self.stopped
                },
                read: { fields in
                    let values = try self.read(fields)
                    guard !self.stopped else { throw FillError.cancelled }
                    // Recorded before anything is sent. An account alone is not sent.
                    if fields != .username { try self.worker.startAutoLogin(on: site) }
                    return values
                })
            guard result.fields != .username else {
                named.insert(site)
                return .account
            }
            done.insert(site)
            return result.sent ? .sent : .filled
        } catch let error as FillError {
            if again {
                stop()
                return .paused
            }
            switch error {
            case .missing, .unavailable, .otherAccount:
                stop()
                return .failed(error)
            case .unsafeSite, .unsupportedForm, .cancelled, .pageChanged: return .nothing
            }
        } catch {
            // Not allowed any more, or the connection is over.
            stop()
            return .nothing
        }
    }
}
