import Foundation
import VPNCore

/// Only the isolated, user-initiated web session for this VPN may start a tunnel.
struct LoginGate {
    let endpoint: Endpoint

    func permitsNavigation(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.user == nil && url.password == nil
            && url.host?.isEmpty == false
    }

    func matches(_ url: URL) -> Bool {
        permitsNavigation(url) && url.host?.lowercased() == endpoint.url.host
            && (url.port ?? 443) == (endpoint.url.port ?? 443)
    }

    func grant(for page: URL, cookies: [HTTPCookie], now: Date = Date()) -> Data? {
        guard matches(page) else { return nil }
        let candidates = cookies.filter {
            $0.name == "DSID" && $0.domain.lowercased() == endpoint.url.host && $0.path == "/"
        }
        guard candidates.count == 1, let cookie = candidates.first, cookie.isSecure,
            cookie.expiresDate == nil || cookie.expiresDate! > now,
            (1...2048).contains(cookie.value.utf8.count), cookie.value != "null",
            cookie.value.utf8.allSatisfy({ (0x21...0x7E).contains($0) && ![34, 44, 59, 92].contains($0) })
        else { return nil }
        var data = Data("DSID=".utf8)
        data.append(contentsOf: cookie.value.utf8)
        return data
    }
}
