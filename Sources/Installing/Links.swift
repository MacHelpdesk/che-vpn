import Foundation

/// The links of an installation. Paths are compared as they are written: nothing is resolved or tidied, because the
/// launcher of the plugin compares them the same way.
package enum Links {
    /// A path with two slashes at the start is the same as with one, as the plugin writes it. A path without a slash
    /// at the start is relative to the link, and so another place. Compared byte by byte, as the launcher does: to Swift
    /// an accented letter is equal to the letter with the accent after it.
    package static func same(_ a: String, _ b: String) -> Bool {
        guard a.utf8.first == slash, b.utf8.first == slash else { return a.utf8.elementsEqual(b.utf8) }
        return a.utf8.drop { $0 == slash }.elementsEqual(b.utf8.drop { $0 == slash })
    }

    /// Taken apart byte by byte, as the launcher does: to Swift a slash and an accent after it are one character, and
    /// so no slash.
    static let slash = UInt8(ascii: "/")
    static func trimmed(_ path: String) -> Substring {
        var rest = Substring(path)
        while rest.utf8.count > 1, rest.utf8.last == slash { rest = rest[..<rest.utf8.index(before: rest.endIndex)] }
        return rest
    }
    package static func name(_ path: String) -> String {
        let rest = trimmed(path)
        return String(rest[(rest.utf8.lastIndex(of: slash).map { rest.utf8.index(after: $0) } ?? rest.startIndex)...])
    }
    package static func parent(_ path: String) -> String {
        let rest = trimmed(path)
        guard let slash = rest.utf8.lastIndex(of: slash) else { return "." }
        let head = trimmed(String(rest[..<slash]))
        return head.isEmpty ? "/" : String(head)
    }

    /// The name of the directory of a version: `che-vpn-build-` and sixteen hexadecimal digits, as the launcher of the
    /// plugin asks for it. A directory with another name belongs to someone else, also when it begins like that.
    package static func isBuild(_ name: String) -> Bool {
        let lead = "che-vpn-build-".utf8
        let digits = name.utf8.dropFirst(lead.count)
        return name.utf8.starts(with: lead) && digits.count == 16
            && digits.allSatisfy { (0x30...0x39).contains($0) || (0x61...0x66).contains($0) }
    }

    /// Refuses when `destination` is not free for a link. A file is never replaced, and a link only when `permitted`
    /// says that what it holds was put there by an installation of Che VPN.
    package static func ask(_ destination: String, permitted: (String) -> Bool) throws {
        let files = FileManager.default
        if let held = try? files.destinationOfSymbolicLink(atPath: destination) {
            guard permitted(held) else { throw Refusal("保留原有連結，未覆寫 \(destination)") }
        } else if (try? files.attributesOfItem(atPath: destination)) != nil {
            throw Refusal("保留原有檔案，未覆寫 \(destination)")
        }
    }

    /// Makes `destination` a link to `target` in one step, when it is free for that.
    package static func put(_ destination: String, to target: String, permitted: (String) -> Bool) throws {
        let files = FileManager.default
        try ask(destination, permitted: permitted)
        let pending = parent(destination) + "/.che-vpn-" + UUID().uuidString.lowercased()
        try files.createSymbolicLink(atPath: pending, withDestinationPath: target)
        guard rename(pending, destination) == 0 else {
            try? files.removeItem(atPath: pending)
            throw Refusal("無法更新連結 \(destination)")
        }
    }
}
