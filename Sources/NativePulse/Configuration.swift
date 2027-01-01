import Darwin
import Foundation

struct AddressRange: Codable, Equatable, Sendable {
    let start: UInt32
    let end: UInt32
    var span: Range<UInt64> { UInt64(start)..<UInt64(end) + 1 }
}

extension UInt32 {
    package var ipv4: String {
        "\(self >> 24).\((self >> 16) & 255).\((self >> 8) & 255).\(self & 255)"
    }
    var unicast: Bool { self >> 24 > 0 && self >> 24 != 127 && self >> 24 < 224 }
}

package struct TunnelPlan: Codable, Equatable, Sendable {
    package var address: UInt32 = 0
    var mask: UInt32 = .max
    package var mtu: Int = 0
    package var dns: [UInt32] = []
    package var domains: [String] = []
    var include: [AddressRange] = []
    var exclude: [AddressRange] = []
    var peer: UInt32?
    /// Set in what is applied for a connection the person limited. Absent in what a gateway gives.
    var limited: Bool?
    /// Set for an outward connection: everything goes into the tunnel, IPv6 as well, or nothing is set up.
    var outward: Bool?
    /// A gateway counts its ranges in one byte. A scope of 32 entries can make a few more of them.
    private var most: Int { limited == true ? 512 : 255 }
    /// Search suffixes do not make a default-route VPN split DNS.
    var dnsMatches: [String] {
        if include.isEmpty { return [""] }
        var cursor: UInt64 = 0
        for range in include.sorted(by: { $0.start < $1.start }) {
            if UInt64(range.start) > cursor { return domains }
            cursor = max(cursor, UInt64(range.end) + 1)
        }
        return cursor == 1 << 32 ? [""] : domains
    }

    static func parse(_ data: Data) throws -> Self {
        guard data.count >= 44, data.prefix(16).allSatisfy({ $0 == 0 }),
            try data.number(20, as: UInt32.self) == 0,
            try data.number(24, as: UInt32.self) == UInt32(data.count)
        else { throw PulseError.configuration }
        let format: UInt32 = try data.number(16)
        var at = 28
        var plan = Self()
        if format == 0x2e20_f000 {
            // Newer gateways include one or more parameter groups ahead of the routes.
            var groups = 0
            while true {
                let kind: UInt16 = try data.number(at)
                let length = Int(try data.number(at + 2, as: UInt16.self))
                groups += 1
                guard kind == 0x2c00 || kind == 0x2e00, groups <= 64, length >= 8 else {
                    throw PulseError.configuration
                }
                try plan.consumeAttributes(data.segment(at, length: length))
                at += length
                if kind == 0x2c00 { break }
            }
        } else if format != 0x2c20_f000 {
            throw PulseError.unsupported
        }
        let total = Int(try data.number(at + 2, as: UInt16.self))
        let entries = Int(try data.byte(at + 4))
        guard try data.number(at, as: UInt16.self) == 0x2e00, total == 8 + entries * 16,
            at + total + 8 <= data.count
        else { throw PulseError.configuration }
        at += 8
        for _ in 0..<entries {
            let type: UInt32 = try data.number(at)
            guard try data.number(at + 4, as: UInt32.self) == 0xffff else { throw PulseError.configuration }
            let range = try AddressRange(start: data.number(at + 8), end: data.number(at + 12))
            switch type {
            case 0x0700_0010: plan.include.append(range)
            case 0xf100_0010: plan.exclude.append(range)
            default: throw PulseError.configuration
            }
            at += 16
        }
        guard Int(try data.number(at, as: UInt32.self)) == data.count - at else {
            throw PulseError.configuration
        }
        try plan.consumeAttributes(data.segment(at, length: data.count - at))
        try plan.validate()
        return plan
    }

    private mutating func consumeAttributes(_ group: Data) throws {
        guard group.count >= 8, try group.number(4, as: UInt32.self) == 0x0300_0000 else {
            throw PulseError.configuration
        }
        var offset = 8
        while offset < group.count {
            let tag: UInt16 = try group.number(offset)
            let count = Int(try group.number(offset + 2, as: UInt16.self))
            offset += 4
            guard offset + count <= group.count else { throw PulseError.configuration }
            if [1, 2, 3, 0x4005].contains(tag), count != 4 { throw PulseError.configuration }
            switch tag {
            case 1: address = try group.number(offset)
            case 2: mask = try group.number(offset)
            case 3:
                let ip: UInt32 = try group.number(offset)
                if ip != 0, !dns.contains(ip) { dns.append(ip) }
            case 0x4005: mtu = Int(try group.number(offset, as: UInt32.self))
            case 0x4006:
                let field = try group.segment(offset, length: count)
                guard count <= 2048, let text = String(data: field, encoding: .ascii) else {
                    throw PulseError.configuration
                }
                for zone in text.lowercased().split(whereSeparator: { ",; \u{0}".contains($0) }) {
                    let name = String(zone).trimmingCharacters(in: CharacterSet(charactersIn: "."))
                    if !name.isEmpty && !domains.contains(name) { domains.append(name) }
                }
            default: break
            }
            offset += count
        }
    }

    /// A gateway may give another address when it takes a session back, and can itself be reached at another one from
    /// another network: its certificate says that it is the same. Everything else decides which traffic goes into the
    /// tunnel or how, and that is what the person allowed.
    func differsOnlyInAddresses(from other: Self) -> Bool {
        var same = self
        same.address = other.address
        same.peer = other.peer
        return same == other
    }

    package func validate() throws {
        guard address.unicast, (576...9000).contains(mtu), mask.nonzeroBitCount == (~mask).leadingZeroBitCount,
            dns.count <= 8, domains.count <= 16, dns.allSatisfy(\.unicast),
            include.count + exclude.count <= most,
            // No ranges would mean all traffic, and the DNS of the gateway is not for a limited connection.
            limited != true || (!include.isEmpty && dns.isEmpty && domains.isEmpty),
            // Anything else would leave a way past the tunnel.
            outward != true
                || (include.isEmpty && exclude.isEmpty && limited != true && !dns.isEmpty && peer?.unicast == true
                    // The server is reached past the tunnel: questions to it would be readable there.
                    && !dns.contains { $0 == peer }),
            (include + exclude).allSatisfy({ $0.start <= $0.end }),
            domains.allSatisfy({ domain in
                !domain.isEmpty && domain.utf8.count <= 253
                    && domain.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { part in
                        (1...63).contains(part.utf8.count) && part.first != "-" && part.last != "-"
                            && part.utf8.allSatisfy {
                                (97...122).contains($0) || (48...57).contains($0) || $0 == 45
                            }
                    }
            })
        else { throw PulseError.configuration }
    }

    /// The same addresses in as few ranges as possible, in order.
    private static func joined(_ ranges: [Range<UInt64>]) -> [Range<UInt64>] {
        ranges.sorted { $0.lowerBound < $1.lowerBound }.reduce(into: []) { result, next in
            if let last = result.last, next.lowerBound <= last.upperBound {
                result[result.count - 1] = last.lowerBound..<max(next.upperBound, last.upperBound)
            } else {
                result.append(next)
            }
        }
    }

    /// The disjoint ranges that go into the tunnel, in order.
    /// Ranges use 64-bit exclusive upper bounds so the last IPv4 address cannot wrap to zero.
    private func routed() -> [Range<UInt64>] {
        var ranges = Self.joined((include.isEmpty ? [AddressRange(start: 0, end: .max)] : include).map(\.span))
        var skip = exclude
        if let peer { skip.append(AddressRange(start: peer, end: peer)) }
        skip.append(AddressRange(start: 0x7f00_0000, end: 0x7fff_ffff))
        skip.append(AddressRange(start: 0xe000_0000, end: UInt32.max))
        for omit in skip {
            let hole = omit.span
            var next = [Range<UInt64>]()
            for r in ranges {
                guard r.overlaps(hole) else {
                    next.append(r)
                    continue
                }
                if r.lowerBound < hole.lowerBound { next.append(r.lowerBound..<hole.lowerBound) }
                if hole.upperBound < r.upperBound { next.append(hole.upperBound..<r.upperBound) }
            }
            ranges = next
        }
        return ranges
    }

    /// Convert server-supplied inclusive ranges to a minimal set of disjoint IPv4 prefixes.
    package func routePrefixes() throws -> [String] {
        try validate()
        var result = [String]()
        for range in routed() {
            var cursor = range.lowerBound
            while cursor < range.upperBound {
                let power = min(
                    31, cursor.trailingZeroBitCount, 63 - (range.upperBound - cursor).leadingZeroBitCount)
                result.append("\(UInt32(cursor).ipv4)/\(32-power)")
                guard result.count <= 1024 else { throw PulseError.configuration }
                cursor += UInt64(1) << power
            }
        }
        guard !result.isEmpty else { throw PulseError.configuration }
        return result
    }

    /// Everything that is led into the tunnel. The engine of an outward connection drops IPv6. Two halves win over the
    /// default route of another interface.
    func allPrefixes() throws -> [String] { try routePrefixes() + (outward == true ? ["::/1", "8000::/1"] : []) }
}

/// What is applied to this computer. Its own type, because resuming a session compares what the gateway gives with
/// what it gave before: that is the `TunnelPlan`, never this one. Only the privileged program compares this one.
package struct AppliedPlan: Encodable, Sendable {
    let plan: TunnelPlan
    package func encode(to encoder: any Encoder) throws {
        try TunnelSettings(form: TunnelSettings.form, plan: plan).encode(to: encoder)
    }
}

/// What the tunnel program is given. The number is in it because the program can be replaced between the look at its
/// version and its start: a program that knows another form finds no settings here that it could apply.
package struct TunnelSettings: Codable, Sendable {
    /// Another number whenever a program that knows only the form before would apply the settings wrongly.
    package static let form = 6
    /// What the tunnel program answers when it is asked for its version.
    package static let answer = "che-vpn/\(form)"
    let form: Int
    let plan: TunnelPlan

    static func read(_ data: Data) throws -> TunnelPlan {
        let settings = try JSONDecoder().decode(Self.self, from: data)
        guard settings.form == form else { throw PulseError.configuration }
        try settings.plan.validate()
        return settings.plan
    }
}

extension TunnelPlan {
    /// The settings of an outward connection.
    package init(outwardAddress address: UInt32, dns: [UInt32], mtu: Int, server: UInt32) throws {
        self.init()
        (self.address, self.dns, self.mtu, peer, outward) = (address, dns, mtu, server, true)
        try validate()
    }

    /// The part of these settings that is in the scope. Nil is the scope of a global connection.
    package func applied(to scope: [ClosedRange<UInt32>]?) throws -> AppliedPlan {
        try validate()
        guard let scope else { return AppliedPlan(plan: self) }
        // Entries that overlap must not count twice: the number of ranges is limited.
        let wanted = Self.joined(scope.map { AddressRange(start: $0.lowerBound, end: $0.upperBound).span })
        var narrow = self
        // The exclusions of the gateway are taken out here already. Its own address is not: it stays in `peer`, because
        // it can be another one after a recovery, and the ranges have to be the same then. `routed` takes it out.
        narrow.exclude = []
        var whole = self
        whole.peer = nil
        narrow.include = whole.routed().flatMap { range in
            wanted.compactMap { entry in
                let part = range.clamped(to: entry)
                return part.isEmpty
                    ? nil : AddressRange(start: UInt32(part.lowerBound), end: UInt32(part.upperBound - 1))
            }
        }
        // Without this, an empty list would be read as "no ranges given", and that means all traffic.
        guard !narrow.include.isEmpty, !narrow.routed().isEmpty else { throw PulseError.outsideScope }
        // Names are looked up as without the VPN. The servers of the gateway may not even be in the scope.
        narrow.dns = []
        narrow.domains = []
        narrow.limited = true
        // The privileged program checks the same. Here it fails before the person is asked to allow it.
        _ = try narrow.routePrefixes()
        return AppliedPlan(plan: narrow)
    }
}

extension PulseSession {
    /// A 0x93 frame means the gateway ended the session, on a first tunnel setup as on a resumption:
    /// its error type is read as it is while relaying. Whether the session had been established is the
    /// caller's knowledge, not this function's.
    /// `resuming`: settings that are not accepted then are not the ones that were accepted before.
    package func receivePlan(resuming: Bool = false) async throws -> TunnelPlan {
        guard case .complete = authentication else { throw PulseError.loginRequired }
        var plan: TunnelPlan?
        for _ in 0..<64 {
            let packet = try await nextFrame()
            guard packet.vendor == Frame.juniper else { throw PulseError.configuration }
            switch packet.type {
            case 0x8f:
                guard var result = plan else { throw PulseError.configuration }
                result.peer = try stream.peer()
                return result
            case 1:
                do {
                    let kind = try packet.payload.number(16, as: UInt32.self)
                    // TLS is the transport. Do not enable optional UDP/ESP.
                    if kind == 0x2120_2400 { continue }
                    guard plan == nil else { throw PulseError.configuration }
                    plan = try TunnelPlan.parse(packet.payload)
                } catch { throw resuming ? PulseError.settingsChanged : error }
            case 0x93:
                throw PulseError.sessionEnded(errorType: SessionEnd.errorType(packet.payload))
            case 0x96: continue
            default: throw PulseError.configuration
            }
        }
        throw PulseError.configuration
    }
}
