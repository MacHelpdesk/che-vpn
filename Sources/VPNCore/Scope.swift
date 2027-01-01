import CheMCPKit
import Darwin
import Foundation

/// Which addresses go through the VPN, as the person chose them. A connection without one is global.
package struct Scope: Codable, Sendable, Equatable {
    static let limit = 32
    static let lengths = 8...32
    /// What `init(_:)` accepts, for the person whose scope was refused. Change both together.
    package static let rules =
        "範圍可以是 global（不縮小），或 1 到 \(limit) 個 IPv4 位址或網段，用空白分開，例如 192.0.2.10 198.51.100.0/24。網段的長度要在 /\(lengths.lowerBound) 到 /\(lengths.upperBound) 之間，而且要寫網段的第一個位址（例如 198.51.100.0/24，不是 198.51.100.7/24）。數字前面不能補 0。不能用本機、群播或保留的位址，也不能用主機名稱或 IPv6。"

    /// One address, or a prefix.
    private struct Block: Equatable {
        let first: UInt32
        let length: Int
        var last: UInt32 { first | (length == 32 ? 0 : UInt32.max >> length) }
        var text: String {
            let address = [24, 16, 8, 0].map { String(first >> $0 & 255) }.joined(separator: ".")
            return length == 32 ? address : "\(address)/\(length)"
        }

        /// Nil for a text the rules refuse.
        init?(_ text: String) {
            guard let parts = text.wholeMatch(of: /([0-9.]{7,15})(?:\/([0-9]{1,2}))?/) else { return nil }
            let length = parts.2.map { Int($0) ?? 0 } ?? 32
            var address = in_addr()
            guard Scope.lengths.contains(length), inet_pton(AF_INET, String(parts.1), &address) == 1 else { return nil }
            first = UInt32(bigEndian: address.s_addr)
            self.length = length
            // What is written back is what was offered: no leading zeros, and the first address of the prefix.
            guard (1...223).contains(first >> 24), first >> 24 != 127,
                first & (length == 32 ? 0 : UInt32.max >> length) == 0,
                self.text == text || (length == 32 && self.text + "/32" == text)
            else { return nil }
        }
    }

    /// Exactly what the state file holds. A value that cannot be read is kept, and is never taken for global: all
    /// traffic would go through the VPN without a word.
    private let stored: Value

    init(stored: Value) { self.stored = stored }

    init(_ texts: [String]) throws {
        guard let blocks = Self.blocks(texts) else { throw VPNError.invalidScope }
        stored = .array(blocks.map { .string($0.text) })
    }

    /// The entries without the repeated ones. Nil when the rules refuse one of them, or their number.
    private static func blocks(_ texts: [String]) -> [Block]? {
        var blocks = [Block]()
        for text in texts {
            guard let block = Block(text) else { return nil }
            if !blocks.contains(block) { blocks.append(block) }
        }
        return (1...limit).contains(blocks.count) ? blocks : nil
    }

    /// Never throws: a scope that cannot be read must not make every connection unreadable.
    package init(from decoder: any Decoder) throws { stored = (try? Value(from: decoder)) ?? .null }

    package func encode(to encoder: any Encoder) throws { try stored.encode(to: encoder) }

    /// Without repeated entries, the others as they are stored. A value that cannot be read becomes `null`, which cannot
    /// be read either.
    func legible() -> Scope {
        guard blocks != nil, case .array(let items) = stored else { return Scope(stored: .null) }
        var kept = [Block]()
        return Scope(
            stored: .array(
                items.filter { item in
                    guard case .string(let text) = item, let block = Block(text), !kept.contains(block) else { return false }
                    kept.append(block)
                    return true
                }))
    }

    /// Nil when the stored value is not one the rules accept.
    private var blocks: [Block]? {
        guard case .array(let items) = stored else { return nil }
        let texts = items.compactMap { item -> String? in
            if case .string(let text) = item { return text }
            return nil
        }
        return texts.count == items.count ? Self.blocks(texts) : nil
    }

    /// The addresses and prefixes as the person wrote them. Nil when they cannot be read.
    package var entries: [String]? { blocks?.map(\.text) }
    package var ranges: [ClosedRange<UInt32>]? { blocks?.map { $0.first...$0.last } }
    /// The addresses, however they were written: in order, and what overlaps or adjoins as one range.
    private var covered: [ClosedRange<UInt32>]? {
        ranges?.sorted { $0.lowerBound < $1.lowerBound }.reduce(into: []) { result, next in
            // The last address the rules accept is far below the largest number.
            if let last = result.last, next.lowerBound <= last.upperBound + 1 {
                result[result.count - 1] = last.lowerBound...max(last.upperBound, next.upperBound)
            } else {
                result.append(next)
            }
        }
    }
    /// Never true for a scope that cannot be read: what it covers is not known.
    func covers(theSameAs other: Scope?) -> Bool { covered != nil && covered == other?.covered }
    var state: ScopeState { blocks == nil ? .unreadable : .limited }
}

/// What a client is told about a scope. Never the addresses.
enum ScopeState: String, Codable, Sendable { case limited, unreadable }

extension Endpoint {
    /// The addresses the connection is limited to. Nil for a global connection.
    package func reach() throws -> [ClosedRange<UInt32>]? {
        guard let scope else { return nil }
        guard let ranges = scope.ranges else { throw Failure.scopeUnavailable }
        return ranges
    }
}

extension Store {
    /// Nil makes the connection global. Returns the scope as the terminal shows it, from the write itself: another
    /// command can change it a moment later.
    @discardableResult
    func setScope(_ id: String, to texts: [String]?) throws -> String {
        try amend { value in
            guard let index = value.endpoints.firstIndex(where: { $0.id == id }) else { throw VPNError.notFound }
            try value.endpoints[index].needsGateway()
            let state = try snapshot(value)[index].state
            guard state == .disconnected || state == .failed else { throw VPNError.busy }
            let scope = try texts.map { try Scope($0) }
            let old = value.endpoints[index].scope
            if old == nil && scope == nil || old?.covers(theSameAs: scope) == true { return (try Self.text(of: old), false) }
            // The last failure can be about the scope that is replaced.
            if value.session?.id == id { value.session = nil }
            value.endpoints[index].scope = scope
            return (try Self.text(of: scope), true)
        }
    }

    /// The scope as the terminal shows it.
    func scopeText(_ id: String) throws -> String {
        guard let entry = try read().endpoints.first(where: { $0.id == id }) else { throw VPNError.notFound }
        try entry.needsGateway()
        return try Self.text(of: entry.scope)
    }

    private static func text(of scope: Scope?) throws -> String {
        guard let scope else { return "global" }
        guard let entries = scope.entries else { throw VPNError.unreadableScope }
        return entries.joined(separator: "\n")
    }
}
