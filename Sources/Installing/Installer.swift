import Darwin
import Darwin.membership
import Foundation

/// Puts the application into the Applications folder and makes the command lead to it. The program in a new version does
/// this for itself: `make install` and the launcher of the plugin both start it.
package struct Installer {
    package static let application = "Che VPN.app"
    package static let command = "Contents/Helpers/che-vpn"
    package static let identifier = "org.psychquant.che-vpn.login"
    /// The exit status that says: not now, because Che VPN is in use.
    package static let busyStatus: Int32 = 75

    package enum Outcome: Equatable {
        /// The path of the application.
        case installed(String)
        /// The same version, or a newer one, is there already. The command leads to it.
        case kept(String)
        /// Its window is open or a connection is there. Nothing was changed.
        case busy(String)
    }

    /// The application that is installed: the one this program is part of.
    let source: String
    let home: String
    /// The Applications folder of all accounts. The tests have their own.
    let shared: String
    /// The paths of the programs of this account and of the system that run now.
    var running: () -> [String] = Installer.runningPrograms
    /// Asked of a copy before it comes to its place. `known` is asked of what would be exchanged.
    var signed: (String) throws -> Void = Installer.signed
    var known: (String) throws -> Void = Installer.known
    var exchange: (String, String, UInt32) -> Int32 = { renamex_np($0, $1, $2) }
    var owner: (String) -> uid_t? = Installer.owner
    var patience: TimeInterval = 60

    package init(source: String, home: String = Installer.home, shared: String = "/Applications") {
        self.source = source
        self.home = Self.tidy(home)
        self.shared = shared
    }

    /// The application that holds the program at `path`, when it is one.
    package static func application(holding path: String) -> String? {
        let end = "/" + application + "/" + command
        guard path.utf8.count > end.utf8.count, path.hasSuffix(end) else { return nil }
        return String(path.dropLast(command.count + 1))
    }

    // MARK: Installing

    package func run() throws -> Outcome {
        // An empty or relative one would make links that lead from where they are.
        guard home.utf8.first == Links.slash, home.utf8.contains(where: { $0 != Links.slash }) else {
            throw Refusal("沒有設定家目錄。")
        }
        // Before anything is changed.
        try Links.ask(link, permitted: isOurs)
        try FileManager.default.createDirectory(atPath: Links.parent(link), withIntermediateDirectories: true)
        return try alone {
            let outcome = try place()
            if case .busy = outcome { return outcome }
            removeOldLayout()
            return outcome
        }
    }

    private var link: String { home + "/.local/bin/che-vpn" }
    private var base: String { home + "/.local/libexec" }
    /// The two places where the application may be. An account that cannot write to the first one can use the second.
    private var places: [String] { [shared, home + "/Applications"].map { $0 + "/" + Self.application } }

    /// What the link of the command may hold: the way to one of the two places, or to where versions before 0.9.0 were.
    private func isOurs(_ held: String) -> Bool {
        (places.map { $0 + "/" + Self.command } + [base + "/che-vpn/che-vpn"]).contains { Links.same($0, held) }
    }

    private func place() throws -> Outcome {
        var found = places.filter { Self.kind($0) != nil }
        // The second folder can be a link to the first one.
        if found.count == 2, let real = Self.real(found[0]), real == Self.real(found[1]) { found.removeLast() }
        // The one of another account is no second one of this account.
        if found.count == 2, owner(found[0]) != getuid() { found.removeFirst() }
        guard found.count < 2 else {
            let each = found.map { "\($0)（\((try? Self.version($0)) ?? "版本不明")）" }.joined(separator: "、")
            throw Refusal("有兩份 Che VPN：\(each)。請移除其中一份再試，這裡沒有替你選。")
        }
        let target = found.first ?? places[0]
        let folder = Links.parent(target)
        let old = !found.isEmpty
        if old {
            try ask(target)
            if Self.real(source) == Self.real(target) { return try kept(target) }
            let (theirs, mine) = (try Self.version(target), try Self.version(source))
            if Self.older(mine, theirs) || (mine == theirs && Self.code(source) != nil && Self.code(source) == Self.code(target)) {
                return try kept(target)
            }
            if inUse(target) { return .busy(target) }
        }
        // A connection of a version before 0.9.0 keeps its own directory, and is not to end up beside another version.
        if let used = oldLayoutPrograms().first(where: { $0.contains(Self.inside) }), let end = used.range(of: Self.inside) {
            return .busy(String(used[..<end.lowerBound]) + "/" + Self.application)
        }
        guard access(folder, W_OK) == 0 else { throw noPermission(folder, old: old) }
        guard !othersCanWrite(folder) else {
            throw Refusal("其他帳號可以改寫 \(folder)，也就能換掉裡面的程式，所以沒有安裝。請用 chmod go-w 拿掉寫入權限。")
        }
        removeLeftovers(folder)
        // In a directory of its own on the same disk: complete and checked before it comes to its place.
        let own = folder + "/.che-vpn-" + UUID().uuidString.lowercased()
        // This takes a second or two. Ended in the middle it would leave its directory.
        return try withoutInterruption {
            guard mkdir(own, 0o700) == 0 else { throw noPermission(folder, old: old) }
            var keep = false
            defer { if !keep { try? FileManager.default.removeItem(atPath: own) } }
            try removeRules(own)
            let copy = own + "/" + Self.application
            try FileManager.default.copyItem(atPath: source, toPath: copy)
            try letNobodyElseWrite(copy)
            try signed(copy)
            guard exchange(copy, target, UInt32(old ? RENAME_SWAP : RENAME_EXCL)) == 0 else {
                throw errno == EPERM ? notAllowed(target) : Refusal("無法放到 \(target)：\(String(cString: strerror(errno)))")
            }
            func back() throws {
                guard (old ? exchange(copy, target, UInt32(RENAME_SWAP)) : exchange(target, copy, UInt32(RENAME_EXCL))) != 0 else { return }
                keep = old
                throw Refusal("安裝沒有完成，也換不回原本的版本。\(target) 是新的版本" + (old ? "，原本的在 \(copy)。" : "。"))
            }
            // Started after the first look: a program knows its file by where it is now.
            if old, inUse(copy) {
                try back()
                return .busy(target)
            }
            do { try Links.put(link, to: target + "/" + Self.command, permitted: isOurs) } catch {
                try back()
                throw error
            }
            return .installed(target)
        }
    }

    private func kept(_ target: String) throws -> Outcome {
        try Links.put(link, to: target + "/" + Self.command, permitted: isOurs)
        return .kept(target)
    }

    /// Refuses to exchange what is not an installation of this account.
    private func ask(_ target: String) throws {
        guard Self.kind(target) == .typeDirectory else { throw Refusal("\(target) 不是應用程式，沒有覆寫。") }
        guard owner(target) == getuid() else {
            throw Refusal("\(target) 是另一個帳號安裝的，沒有覆寫。" + byHand)
        }
        do { try known(target) } catch { throw Refusal("\(target) 不是完整的 Che VPN，沒有覆寫。請移走它再試。") }
    }

    /// Takes the right to write from the group and everyone else: a build has it when its maker gives it to new files,
    /// and the launcher of the plugin then refuses to start the program.
    private func letNobodyElseWrite(_ app: String) throws {
        for path in [app] + (try FileManager.default.subpathsOfDirectory(atPath: app)).map({ app + "/" + $0 }) {
            var info = stat()
            guard lstat(path, &info) == 0 else { throw Refusal("無法讀取 \(path)。") }
            try removeRules(path)
            guard info.st_mode & S_IFMT != S_IFLNK, info.st_mode & 0o022 != 0 else { continue }
            guard chmod(path, info.st_mode & 0o7755) == 0 else { throw Refusal("無法設定 \(path) 的權限。") }
        }
    }

    /// Access rules come along with a copy, or from the folder. None is needed.
    private func removeRules(_ path: String) throws {
        guard let rules = acl_get_link_np(path, ACL_TYPE_EXTENDED) else { return }
        acl_free(UnsafeMutableRawPointer(rules))
        guard let none = acl_init(0) else { throw Refusal("無法設定 \(path) 的權限。") }
        defer { acl_free(UnsafeMutableRawPointer(none)) }
        guard acl_set_link_np(path, ACL_TYPE_EXTENDED, none) == 0 else { throw Refusal("無法設定 \(path) 的權限。") }
    }

    /// Whether an account that is neither this one nor an administrator can exchange what is in the folder. The group of
    /// the administrators can write the folder of all accounts, as macOS sets it up. The launcher asks the same.
    private func othersCanWrite(_ folder: String) -> Bool {
        var info = stat()
        guard stat(folder, &info) == 0, let owner = owner(Self.real(folder) ?? folder), owner == getuid() || owner == 0,
            !Self.ruleLetsOthersWrite(folder)
        else { return true }
        // As in /tmp: only their own items.
        if info.st_mode & S_ISVTX != 0 { return false }
        let administrators = folder == shared && info.st_gid == 80
        return info.st_mode & (administrators ? 0o002 : 0o022) != 0
    }

    /// Whether an access rule lets someone else change the folder or what is in it. One that cannot be read counts as one.
    private static func ruleLetsOthersWrite(_ folder: String) -> Bool {
        errno = 0
        guard let rules = acl_get_file(folder, ACL_TYPE_EXTENDED) else { return errno != ENOENT }
        defer { acl_free(UnsafeMutableRawPointer(rules)) }
        var person = [UInt8](repeating: 0, count: 16)
        guard mbr_uid_to_uuid(getuid(), &person) == 0 else { return true }
        let rights = [
            ACL_WRITE_DATA, ACL_APPEND_DATA, ACL_DELETE, ACL_DELETE_CHILD, ACL_WRITE_ATTRIBUTES, ACL_WRITE_EXTATTRIBUTES,
            ACL_WRITE_SECURITY, ACL_CHANGE_OWNER,
        ]
        var entry: acl_entry_t?
        var next = ACL_FIRST_ENTRY.rawValue
        while acl_get_entry(rules, next, &entry) == 0, let entry {
            next = ACL_NEXT_ENTRY.rawValue
            var tag = ACL_UNDEFINED_TAG
            guard acl_get_tag_type(entry, &tag) == 0 else { return true }
            if tag == ACL_EXTENDED_DENY { continue }
            var set: acl_permset_t?
            guard let who = acl_get_qualifier(entry), acl_get_permset(entry, &set) == 0, let set else { return true }
            defer { acl_free(who) }
            if memcmp(who, person, person.count) == 0 { continue }
            if rights.contains(where: { acl_get_perm_np(set, $0) != 0 }) { return true }
        }
        return false
    }

    /// Whether its window is open, or a tunnel of it is there. The programs of AI clients do not count: they only ask.
    private func inUse(_ app: String) -> Bool {
        let inside = (Self.real(app) ?? app) + "/Contents/MacOS/"
        return running().contains { $0.hasPrefix(inside) }
    }

    private var byHand: String {
        "這個帳號可以自己用一份：把 \(Self.application) 放到 \(home)/Applications，再執行裡面的 \(Self.command) install。"
    }
    private func noPermission(_ folder: String, old: Bool) -> Refusal {
        old
            ? Refusal("這個帳號不能更新 \(folder) 裡的 Che VPN。請由管理者帳號更新，或把它移走再試。")
            : Refusal("這個帳號不能寫入 \(folder)，所以沒有安裝。可以請管理者安裝。" + byHand)
    }
    private func notAllowed(_ target: String) -> Refusal {
        Refusal("macOS 不允許更新 \(target)。請到「系統設定 → 隱私權與安全性 → App 管理」允許執行這個指令的程式，再試一次。")
    }

    /// One installation of an account at a time. The lock is free as soon as the program that holds it has ended.
    private func alone<T>(_ step: () throws -> T) throws -> T {
        let lock = open(Links.parent(link) + "/.che-vpn-install.lock", O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard lock >= 0 else { throw Refusal("無法鎖定安裝。") }
        defer { close(lock) }
        let end = ProcessInfo.processInfo.systemUptime + patience
        while flock(lock, LOCK_EX | LOCK_NB) != 0 {
            guard errno == EWOULDBLOCK || errno == EINTR, ProcessInfo.processInfo.systemUptime < end else {
                throw Refusal("另一個安裝正在進行，等不到它完成。")
            }
            usleep(100_000)
        }
        return try step()
    }

    /// From the copy to the link nothing ends this program, except KILL. When that comes after the exchange, the new
    /// version is in its place and the next installation makes the link.
    private func withoutInterruption<T>(_ step: () throws -> T) rethrows -> T {
        let signals = [SIGHUP, SIGINT, SIGTERM, SIGPIPE]
        let before = signals.map { signal($0, SIG_IGN) }
        defer { for (each, handler) in zip(signals, before) { signal(each, handler) } }
        return try step()
    }

    // MARK: What earlier installations left

    private static let inside = "/" + application + "/Contents/MacOS/"

    /// The programs that run from the versions before 0.9.0.
    private func oldLayoutPrograms() -> [String] {
        guard let real = Self.real(base) else { return [] }
        return running().filter { path in
            guard path.hasPrefix(real + "/") else { return false }
            return Links.isBuild(String(path.dropFirst(real.count + 1).prefix { $0 != "/" }))
        }
    }

    /// Whether a program of a version before 0.9.0 runs on although the command leads to the application now: the server
    /// of an AI client. It looks for the sign-in program beside the command, does not find it there, and cannot connect
    /// until that client starts it again.
    package func oldLayoutIsInUse() -> Bool {
        guard let held = try? FileManager.default.destinationOfSymbolicLink(atPath: link),
            !Links.same(held, base + "/che-vpn/che-vpn")
        else { return false }
        return !oldLayoutPrograms().isEmpty
    }

    /// Removes the versions before 0.9.0, which had a directory each, as far as nothing runs from there. The sign-in
    /// program of a connection starts the tunnel program beside it, so its directory stays until it ends.
    package func removeOldLayout() {
        let files = FileManager.default
        guard let names = try? files.contentsOfDirectory(atPath: base) else { return }
        let builds = names.filter(Links.isBuild)
        let active = base + "/che-vpn"
        let held = try? files.destinationOfSymbolicLink(atPath: active)
        guard !builds.isEmpty || held != nil else { return }
        // Not while the command still leads there.
        guard let command = try? files.destinationOfSymbolicLink(atPath: link), !Links.same(command, active + "/che-vpn") else { return }
        if let held, Links.isBuild(Links.name(held)), Links.same(held, base + "/" + Links.name(held)) { unlink(active) }
        let programs = running()
        for path in builds.map({ base + "/" + $0 }) {
            guard Self.kind(path) == .typeDirectory, owner(path) == getuid(), let real = Self.real(path),
                !programs.contains(where: { $0.hasPrefix(real + "/") })
            else { continue }
            try? files.removeItem(atPath: path)
        }
        if Self.kind(base + "/.che-vpn-install.lock") == .typeRegular { unlink(base + "/.che-vpn-install.lock") }
    }

    /// Removes copies that an installation left which was ended by force. Only ones that no running one can still need.
    func removeLeftovers(_ folder: String, now: time_t = time(nil)) {
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [] {
            let path = folder + "/" + name
            var info = stat()
            guard name.hasPrefix(".che-vpn-"), UUID(uuidString: String(name.dropFirst(".che-vpn-".count))) != nil,
                lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR, info.st_uid == getuid(),
                now - info.st_ctimespec.tv_sec > 3600, !inUse(path + "/" + Self.application)
            else { continue }
            try? FileManager.default.removeItem(atPath: path)
        }
    }

    // MARK: What is there

    /// The home directory as it is written into the links. Empty parts and "." are dropped, ".." stays, and exactly
    /// two slashes at the start stay two: the launcher of the plugin reads the links with the same rule.
    package static func tidy(_ path: String) -> String {
        let parts = path.utf8.split(separator: Links.slash).map { String(decoding: $0, as: UTF8.self) }.filter { $0 != "." }
        let slashes = path.utf8.prefix { $0 == Links.slash }.count
        let lead = slashes == 0 ? "" : slashes == 2 ? "//" : "/"
        let joined = lead + parts.joined(separator: "/")
        return joined.isEmpty ? "." : joined
    }
    package static var home: String { ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory() }

    /// Of the item itself, not of what a link leads to.
    static func kind(_ path: String) -> FileAttributeType? {
        (try? FileManager.default.attributesOfItem(atPath: path))?[.type] as? FileAttributeType
    }
    static func owner(_ path: String) -> uid_t? {
        var info = stat()
        return lstat(path, &info) == 0 ? info.st_uid : nil
    }
    static func real(_ path: String) -> String? {
        guard let real = realpath(path, nil) else { return nil }
        defer { free(real) }
        return String(cString: real)
    }

    static func version(_ app: String) throws -> String {
        let data = FileManager.default.contents(atPath: app + "/Contents/Info.plist") ?? Data()
        let info = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
        guard let version = info?["CFBundleShortVersionString"] as? String,
            version.wholeMatch(of: /[0-9]{1,9}\.[0-9]{1,9}\.[0-9]{1,9}/) != nil
        else { throw Refusal("\(app) 沒有三段數字的版本，沒有覆寫。") }
        return version
    }
    static func older(_ a: String, _ b: String) -> Bool {
        let (a, b) = (a.split(separator: ".").compactMap { Int($0) }, b.split(separator: ".").compactMap { Int($0) })
        return a.lexicographicallyPrecedes(b)
    }

    /// The application under its own name, unchanged since it was signed. Who signed it is not asked here: a build of the
    /// person has no signature of the publisher, and the launcher of the plugin asks before it starts anything.
    static func signed(_ app: String) throws {
        try Tool.run("/usr/bin/codesign", ["--verify", "--strict", "--deep", "-R", "=identifier \"\(identifier)\"", app])
    }
    /// The same without a look at what the Finder adds to a file: a colour that the person gave the application makes the
    /// strict check fail, and changes nothing in it.
    static func known(_ app: String) throws {
        try Tool.run("/usr/bin/codesign", ["--verify", "--strict=symlinks", "--deep", "-R", "=identifier \"\(identifier)\"", app])
    }
    /// The same for two copies of one build. Nil without a signature. Of each program as well: the application says of
    /// them only who made them.
    static func code(_ app: String) -> [String]? {
        let items = ["", "/" + command, "/Contents/MacOS/che-vpn-login", "/Contents/MacOS/che-vpn-tunnel"]
        let codes = items.compactMap { item -> String? in
            let said = try? Tool.run("/usr/bin/codesign", ["--display", "--verbose=4", app + item]).messages
            return said?.split(separator: "\n").first { $0.hasPrefix("CDHash=") }.map(String.init)
        }
        guard codes.count == items.count else { return nil }
        // A version before the outward connections has no such program.
        let engine = app + "/Contents/MacOS/che-vpn-wireguard"
        guard FileManager.default.fileExists(atPath: engine) else { return codes }
        let said = try? Tool.run("/usr/bin/codesign", ["--display", "--verbose=4", engine]).messages
        return said?.split(separator: "\n").first { $0.hasPrefix("CDHash=") }.map { codes + [String($0)] }
    }

    /// Those of other accounts do not count: the background service works only for the account that owns the
    /// application, so none of them is a connection, and otherwise any account could hold back every update.
    static func runningPrograms() -> [String] {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return [] }
        // Some more: programs start meanwhile.
        var numbers = [pid_t](repeating: 0, count: Int(count) + 256)
        let filled = proc_listallpids(&numbers, Int32(numbers.count * MemoryLayout<pid_t>.stride))
        var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        return numbers.prefix(Int(max(filled, 0))).compactMap { number in
            var about = proc_bsdshortinfo()
            let size = Int32(MemoryLayout<proc_bsdshortinfo>.size)
            guard number > 0, proc_pidinfo(number, PROC_PIDT_SHORTBSDINFO, 0, &about, size) == size,
                about.pbsi_uid == getuid() || about.pbsi_uid == 0, proc_pidpath(number, &path, UInt32(path.count)) > 0 else { return nil }
            return String(decoding: path.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
        }
    }
}
