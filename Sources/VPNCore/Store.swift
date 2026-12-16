import Darwin
import Foundation
import os

enum VPNError: String, Error, Sendable {
    case invalidURL, unsafeStorage, invalidStorage, notFound, busy, invalidArguments, unavailable
}

package enum VPNProtocol: String, Codable, Sendable {
    case auto, pulse
}

package struct Endpoint: Codable, Sendable {
    /// What `init` accepts, for the person whose address was refused. Change both together.
    package static let rules =
        "網址要以 https:// 開頭，最長 2048 個字元。主機要寫完整名稱（例如 vpn.example.org），只能有英文字母、數字、點與連字號，全長最多 253 個字元；每一段最多 63 個，不能是空的，也不能以連字號開頭或結尾，最後一段不能以數字開頭。也可以用 IPv4 位址。有連接埠時要在 1 到 65535 之間，前面不能補 0。路徑只能有英文字母、數字與 . _ ~ - /，不能有連續的 /，也不能有 . 與 .. 這種段落。不能含有帳號、密碼、問號之後的參數或 # 之後的片段。"

    package let key: UUID
    var loginPreference: Bool?
    var selectedProtocol: VPNProtocol?
    package var transport: VPNProtocol { selectedProtocol ?? .auto }
    package var rememberLogin: Bool { loginPreference == true }
    package var askOnFirstLogin: Bool { loginPreference == nil }
    package let url: URL
    var id: String { Profile.id(for: key.uuidString) }
    package var origin: URL { URL(string: "https://" + url.host! + (url.port.map { ":\($0)" } ?? "") + "/")! }

    package init(_ text: String, key: UUID = UUID()) throws {
        // Only an HTTPS origin plus a plain login path are allowed. Never persist a redirect, token or userinfo.
        guard text.utf8.count <= 2048,
            let match = text.wholeMatch(
                of: /https:\/\/([A-Za-z0-9.-]+)(?::([0-9]{1,5}))?(\/[A-Za-z0-9._~\/-]*)?/),
            match.1.utf8.count <= 253
        else { throw VPNError.invalidURL }
        let host = match.1.lowercased()
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count > 1,
            labels.allSatisfy({
                (1...63).contains($0.count) && $0.first != "-" && $0.last != "-"
            })
        else { throw VPNError.invalidURL }
        if labels.last?.first?.isNumber == true {
            var bytes = in_addr()
            guard inet_pton(AF_INET, host, &bytes) == 1 else { throw VPNError.invalidURL }
        }
        var port = ""
        if let s = match.2 {
            guard let n = Int(s), (1...65535).contains(n), String(n) == s else { throw VPNError.invalidURL }
            if n != 443 { port = ":\(n)" }
        }
        let path = String(match.3 ?? "/")
        guard !path.contains("//"), !path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }),
            let parsed = URL(string: "https://\(host)\(port)\(path)"), parsed.host == host
        else { throw VPNError.invalidURL }
        self.key = key
        url = parsed
    }
}

struct Registry: Codable, Sendable {
    var endpoints: [Endpoint] = []
    var session: Session?
}

/// Advisory locks are per-open-file. A crashed worker automatically loses its lease.
package final class Lease: Sendable {
    private let fd: Int32
    private let handedOver = OSAllocatedUnfairLock(initialState: false)
    init(_ file: URL, wait: Bool = true) throws {
        let handle = open(file.path, O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK, 0o600)
        guard handle >= 0 else { throw VPNError.unsafeStorage }
        var info = stat()
        guard fstat(handle, &info) == 0, Store.isPrivateFile(info) else {
            close(handle)
            throw VPNError.unsafeStorage
        }
        if flock(handle, LOCK_EX | (wait ? 0 : LOCK_NB)) != 0 {
            let locked = errno == EWOULDBLOCK
            close(handle)
            throw locked ? VPNError.busy : VPNError.unsafeStorage
        }
        fd = handle
    }
    /// Nothing happens to a lock that was handed to a program: the program would lose the lock as well.
    package func release() {
        if !handedOver.withLock({ $0 }) { _ = flock(fd, LOCK_UN) }
    }
    /// For the standard input of a program. The lock belongs to the open file, not to a process: the program then
    /// holds it too, and it stays taken until both have ended or closed the file.
    func handOver() -> FileHandle {
        handedOver.withLock { $0 = true }
        return FileHandle(fileDescriptor: fd, closeOnDealloc: false)
    }
    /// The program it was handed to has ended, or never started.
    func takeBack() { handedOver.withLock { $0 = false } }
    /// For tests.
    var descriptor: Int32 { fd }
    deinit {
        // Closing frees the lock only when no other copy of the open file is left, and a program that is being started
        // has one for an instant. Unlocking frees it at once, which is wrong only for a program that shall keep it.
        if !handedOver.withLock({ $0 }) { _ = flock(fd, LOCK_UN) }
        close(fd)
    }
}

package struct Store: Sendable {
    let directory: URL
    package static var local: Store {
        Store(
            directory: URL.applicationSupportDirectory.appending(path: "che-vpn", directoryHint: .isDirectory))
    }
    private var file: URL { directory.appendingPathComponent("state.json") }

    static func isPrivateFile(_ info: stat) -> Bool {
        (info.st_mode & S_IFMT) == S_IFREG && info.st_uid == getuid()
            && info.st_nlink == 1 && info.st_mode & 0o077 == 0
    }

    private func prepare() throws {
        if mkdir(directory.path, 0o700) != 0 && errno != EEXIST { throw VPNError.unsafeStorage }
        var info = stat()
        guard lstat(directory.path, &info) == 0, (info.st_mode & S_IFMT) == S_IFDIR,
            info.st_uid == getuid(), info.st_mode & 0o077 == 0
        else { throw VPNError.unsafeStorage }
    }

    private func load() throws -> Registry {
        let fd = open(file.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        if fd < 0 && errno == ENOENT { return Registry() }
        guard fd >= 0 else { throw VPNError.unsafeStorage }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, Self.isPrivateFile(info) else { throw VPNError.unsafeStorage }
        guard (1...262144).contains(info.st_size),
            let data = try? FileHandle(fileDescriptor: fd, closeOnDealloc: false).read(upToCount: 262145),
            data.count == info.st_size,
            let value = try? JSONDecoder().decode(Registry.self, from: data),
            value.endpoints.count <= 64, Set(value.endpoints.map(\.id)).count == value.endpoints.count,
            Set(value.endpoints.map(\.url)).count == value.endpoints.count,
            value.session.map({ active in value.endpoints.contains { $0.id == active.id } }) ?? true,
            value.endpoints.allSatisfy({
                $0.key.uuidString != "00000000-0000-0000-0000-000000000000"
                    && (try? Endpoint($0.url.absoluteString))?.url == $0.url
            })
        else { throw VPNError.invalidStorage }
        return value
    }

    private func save(_ value: Registry) throws {
        let tmp = directory.appendingPathComponent("state-\(UUID().uuidString).tmp")
        let fd = open(tmp.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw VPNError.unsafeStorage }
        defer {
            close(fd)
            unlink(tmp.path)
        }
        let data = try JSONEncoder().encode(value)
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        try handle.write(contentsOf: data)
        try handle.synchronize()
        guard rename(tmp.path, file.path) == 0 else { throw VPNError.unsafeStorage }
    }

    func read() throws -> Registry {
        try prepare()
        let lock = try Lease(directory.appendingPathComponent("control.lock"))
        return try withExtendedLifetime(lock) { try load() }
    }

    func update<T>(_ operation: (inout Registry) throws -> T) throws -> T {
        try prepare()
        let lock = try Lease(directory.appendingPathComponent("control.lock"))
        return try withExtendedLifetime(lock) {
            var value = try load()
            let result = try operation(&value)
            try save(value)
            return result
        }
    }

    func add(_ text: String) throws -> Endpoint { try insert(text).0 }

    /// Adds the address, or finds the connection that already has it. The flag says which.
    func insert(_ text: String) throws -> (Endpoint, Bool) {
        let candidate = try Endpoint(text)
        return try update { value in
            if let old = value.endpoints.first(where: { $0.url == candidate.url }) { return (old, false) }
            guard value.endpoints.count < 64 else { throw VPNError.invalidArguments }
            value.endpoints.append(candidate)
            return (candidate, true)
        }
    }

    func setProtocol(_ id: String, to mode: VPNProtocol) throws {
        try update { value in
            guard let index = value.endpoints.firstIndex(where: { $0.id == id }) else {
                throw VPNError.notFound
            }
            let state = try snapshot(value)[index].state
            guard state == .disconnected || state == .failed else { throw VPNError.busy }
            if value.endpoints[index].transport != mode && value.session?.id == id {
                value.session = nil
            }
            value.endpoints[index].selectedProtocol = mode
        }
    }

    func remember(_ id: String, enabled: Bool) throws {
        try update { value in
            guard let index = value.endpoints.firstIndex(where: { $0.id == id }) else {
                throw VPNError.notFound
            }
            let state = try snapshot(value)[index].state
            guard state == .disconnected || state == .failed else { throw VPNError.busy }
            value.endpoints[index].loginPreference = enabled
        }
    }

    package func forgetIdentifier(_ id: String) throws -> UUID {
        let value = try read()
        guard let index = value.endpoints.firstIndex(where: { $0.id == id }) else { throw VPNError.notFound }
        let state = try snapshot(value)[index].state
        guard state == .disconnected || state == .failed else { throw VPNError.busy }
        return value.endpoints[index].key
    }

    /// Refuses a connection that remembers its sign-in, unless the caller has cleared its website data.
    func remove(_ id: String, cleared: Bool = false) throws {
        try update { value in
            guard let ix = value.endpoints.firstIndex(where: { $0.id == id }) else { throw VPNError.notFound }
            guard cleared || !value.endpoints[ix].rememberLogin else { throw VPNError.busy }
            if value.session?.id == id {
                let current = try snapshot(value).first(where: { $0.id == id })
                guard current?.state == .failed || current?.state == .disconnected else {
                    throw VPNError.busy
                }
                value.session = nil
            }
            value.endpoints.remove(at: ix)
        }
    }
}
