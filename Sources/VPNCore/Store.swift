import Darwin
import Foundation
import os

enum VPNError: String, Error, Sendable {
    case invalidURL, unsafeStorage, invalidStorage, notFound, busy, invalidArguments, unavailable, invalidName
    case invalidScope, unreadableScope
    /// What was asked for needs a sign-in page or a gateway, and an outward connection has neither.
    case notApplicable
    /// There is no network that could be told from others.
    case noNetwork
    case unreadableFile
    case borrowLimit = "borrow_limit"
}

/// The name a person gives a connection, so that it can be told apart in a list. One place decides what a name is:
/// the tool, the terminal command and the add dialog all ask here.
package enum ProfileName {
    /// What `stored` accepts, for the person whose name was refused. Change both together.
    package static let rules =
        "名稱去掉頭尾空白後要有 1 到 40 個字元，而且最多 80 個 Unicode 碼位（不能靠疊加符號變長）；不能以疊加符號開頭，空格後面也不能直接接疊加符號；少數再次正規化時會改變的組合也不行。空白只能用一般空格或全形空格。不能有換行、控制字元、私用區的字元或看不見的字元（以零寬連接符號、變體選擇符號或膚色修飾符號組成的表情符號因此也不行）。不能含有 ://、/（分數斜線與除號斜線也算）、\\、@ 或雙引號，不能有連續兩個冒號，也不能含有連線的識別碼（vpn_ 加十六個十六進位字元）。文字、數字或連字號之間不能有點或冒號（冒號後面是漢字或假名時可以）：這擋的是網址、主機名稱與 IP 位址常見的寫法，用全形字、小型或直排的點與冒號、括號裡的數字或字母，或在符號後面加疊加符號來寫也一樣；v1.2 這種寫法，以及相容寫法裡含有點或斜線的字（例如 ½、℅、㏂）也會被擋。不能與另一組連線的名稱相同：只差在大小寫、全形半形或相容寫法（例如 Ⅱ 與 II、² 與 2）的名稱算相同，用西里爾字母、希臘字母或片假名寫成看起來一樣的常見字也算。名稱會顯示給 AI，請勿放入網址、帳號或密碼。"

    /// The form in which a name is stored, or nil for a text that means "no name". Throws for a text the rules
    /// refuse. Whether another connection has the name is decided where the other connections are known.
    package static func stored(_ text: String) throws -> String? {
        // White space as Unicode defines it. The set of Foundation also holds U+200B, which is not white space: a
        // text of only that code point is refused like every other invisible one, not read as "no name".
        let all = Array(text.unicodeScalars)
        let first = all.firstIndex { !$0.properties.isWhitespace } ?? all.endIndex
        let last = all.lastIndex { !$0.properties.isWhitespace }.map { $0 + 1 } ?? first
        let trimmed = String(String.UnicodeScalarView(all[first..<last]))
        if trimmed.isEmpty { return nil }
        // Before the text is normalized: normalizing a long run of combining marks takes time that grows with the
        // square of its length, and the dialog normalizes while it holds the lock of the settings. A name has at
        // most 80 code points afterwards, and one of them is at most 12 bytes when it is written in parts.
        guard trimmed.utf8.count <= 1024 else { throw VPNError.invalidName }
        let name = trimmed.precomposedStringWithCanonicalMapping
        if name.isEmpty { return nil }
        let scalars = Array(name.unicodeScalars)
        // Counted as a person counts: one for a letter with its accents, one for a character of several code points.
        // A character can carry any number of combining marks: the length is bounded in code points as well.
        guard name.count <= 40, scalars.count <= 80, scalars.allSatisfy(allowed),
            // A mark needs a letter to stand on: not the start of the name, and not a space. Trimming can leave either.
            scalars.indices.allSatisfy({ !mark(scalars[$0]) || ($0 > 0 && !space(scalars[$0 - 1])) }),
            // A few sequences change when they are normalized a second time. Such a name would be stored and then
            // never shown, because it is not in its own stored form.
            name.precomposedStringWithCanonicalMapping.unicodeScalars.elementsEqual(scalars)
        else { throw VPNError.invalidName }
        // What looks for an address reads the skeleton: wide and compatibility forms folded, marks taken away. A
        // wide sign, or a mark put after a sign, then hides nothing.
        // Read code point by code point: a character as a person sees it can hold a sign together with a code point
        // that joins it (a prepended letter), and would then never be compared on its own.
        let skeleton = Array(name.precomposedStringWithCompatibilityMapping.unicodeScalars.filter { !mark($0) })
        func holds(_ sequence: String) -> Bool {
            let wanted = Array(sequence.unicodeScalars)
            return skeleton.indices.contains { skeleton[$0...].starts(with: wanted) }
        }
        guard !["://", "@", "\\", "\"", "/", "\u{2044}", "\u{2215}", "::"].contains(where: holds) else {
            throw VPNError.invalidName
        }
        // The form of an identifier of a connection: a name that reads as one could be passed on as one.
        // Looked for code point by code point, like everything above: a text search reads characters as a person
        // sees them, and a code point that joins the following `v` into one character would hide it.
        let prefix = Array("vpn_".unicodeScalars)
        func hex(_ scalar: Unicode.Scalar) -> Bool { scalar.isASCII && Character(scalar).isHexDigit }
        func folded(_ scalar: Unicode.Scalar) -> Unicode.Scalar {
            ("A"..."Z").contains(scalar) ? Unicode.Scalar(scalar.value + 32) ?? scalar : scalar
        }
        for start in skeleton.indices where skeleton.count - start >= prefix.count + 16 {
            let head = skeleton[start..<start + prefix.count].map(folded)
            let digits = skeleton[(start + prefix.count)..<(start + prefix.count + 16)]
            if head == prefix && digits.allSatisfy(hex) { throw VPNError.invalidName }
        }
        // A dot or a colon between letters, digits or hyphens is how a host name, an address and `v1.2` are
        // written, in every script and also in the middle of other text. Looked for twice: in the skeleton, where
        // a wide sign is the plain one, and in the stored form, where a digit in parentheses is still a digit.
        // A code point whose compatibility form holds a letter or a digit counts as one: a letter in parentheses
        // is neither alphabetic nor numeric by itself, and its compatibility form puts a bracket beside the dot.
        func plain(_ scalar: Unicode.Scalar) -> Bool {
            scalar == "-" || scalar.properties.isAlphabetic || scalar.properties.numericType != nil
        }
        func word(_ scalar: Unicode.Scalar) -> Bool {
            plain(scalar) || String(scalar).precomposedStringWithCompatibilityMapping.unicodeScalars.contains(where: plain)
        }
        // A dot or a colon in any compatibility form: wide, small, vertical, a one dot leader.
        func sign(_ scalar: Unicode.Scalar) -> Bool {
            let form = Array(String(scalar).precomposedStringWithCompatibilityMapping.unicodeScalars)
            return form.count == 1 && [".", "\u{3002}", ":"].contains(form[0])
        }
        // `臺大：圖書館` is how Chinese and Japanese are written, and no address has such a character after a colon: a port
        // is a number.
        func named(_ index: Int, _ reading: [Unicode.Scalar]) -> Bool {
            // In their compatibility forms: half-width kana, and an ideograph in parentheses.
            let next = String(reading[index + 1]).precomposedStringWithCompatibilityMapping.unicodeScalars
            return String(reading[index]).precomposedStringWithCompatibilityMapping == ":"
                && next.contains { $0.properties.isIdeographic || (0x3041...0x30FF).contains($0.value) }
                && !next.contains { $0.isASCII && plain($0) }
        }
        for reading in [skeleton, scalars.filter({ !mark($0) })] {
            for index in reading.indices.dropFirst().dropLast() where sign(reading[index]) && !named(index, reading) {
                if word(reading[index - 1]) && word(reading[index + 1]) { throw VPNError.invalidName }
            }
        }
        return name
    }

    private static func space(_ scalar: Unicode.Scalar) -> Bool { scalar == " " || scalar == "\u{3000}" }

    private static func mark(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .nonspacingMark, .spacingMark, .enclosingMark: true
        default: false
        }
    }

    /// Refuses what nobody sees: control characters, line and paragraph separators, direction controls, zero-width
    /// characters, variation selectors, emoji modifiers, every other code point a renderer leaves out, the blank Braille
    /// pattern, the object replacement character (drawn as a blank on macOS), the null notehead (a blank in a font for music),
    /// unpaired surrogates, private-use and unassigned code points; and every space but the plain and the wide one.
    private static func allowed(_ scalar: Unicode.Scalar) -> Bool {
        let properties = scalar.properties
        switch properties.generalCategory {
        case .control, .format, .surrogate, .privateUse, .unassigned, .lineSeparator, .paragraphSeparator: return false
        case .spaceSeparator: return scalar == " " || scalar == "\u{3000}"
        default:
            return !properties.isDefaultIgnorableCodePoint && !properties.isVariationSelector
                && !properties.isEmojiModifier && scalar != "\u{2800}" && scalar != "\u{FFFC}"
                && scalar != "\u{1D159}"
        }
    }

    /// Letters that look like one of another script, the common ones only: Cyrillic and Greek beside Latin, and
    /// katakana beside ideographs and hiragana. Unicode lists many more, and two letters of one script (`I` and `l`) can look the
    /// same as well.
    private static let twins: [Unicode.Scalar: Unicode.Scalar] = {
        let pairs = [
            ("АВСЕЅІЈКМНОРТУХԚԜ", "ABCESIJKMHOPTYXQW"), ("асԁеѕіјорԛухԝһӏ", "acdesijopqyxwhl"),
            ("ΑΒΕΖΗΙΚΜΝΟΡΤΥΧ", "ABEZHIKMNOPTYX"), ("αονρυικ", "aovpuik"), ("ロエカタトハニー", "口工力夕卜八二一"), ("へ", "ヘ"),
        ]
        return Dictionary(uniqueKeysWithValues: pairs.flatMap { zip($0.0.unicodeScalars, $0.1.unicodeScalars) })
    }()

    /// Two names are the same name: equal without regard to case, to wide or narrow forms and to compatibility forms,
    /// or equal once each letter of `twins` is the one it looks like. Looked at twice, because a letter can look like
    /// one of another script in upper case only: then case would count.
    static func same(_ a: String, _ b: String) -> Bool {
        func key(_ text: String) -> String {
            text.folding(options: [.caseInsensitive, .widthInsensitive], locale: nil)
        }
        func seen(_ text: String) -> String {
            String(String.UnicodeScalarView(text.decomposedStringWithCompatibilityMapping.unicodeScalars.map { twins[$0] ?? $0 }))
                .precomposedStringWithCanonicalMapping
        }
        return key(a.precomposedStringWithCompatibilityMapping) == key(b.precomposedStringWithCompatibilityMapping)
            || key(seen(a)) == key(seen(b))
    }

    /// The name as a reply may carry it: nothing for a stored text that is not in the stored form, because another
    /// program or a person can have written the file. Compared code point by code point: `==` on two texts calls a
    /// text and its decomposed form equal.
    static func shown(_ text: String?) -> String? {
        guard let text, let form = try? stored(text), form.unicodeScalars.elementsEqual(text.unicodeScalars) else {
            return nil
        }
        return text
    }

    /// Refuses a name that another connection of these already shows. `index` is the connection that gets the name.
    /// The name that connection already has is never refused: nothing changes, also when another program wrote the
    /// same name on another connection.
    static func free(_ name: String, in endpoints: [Endpoint], except index: Int?) throws {
        if let index, let current = endpoints[index].name, current.unicodeScalars.elementsEqual(name.unicodeScalars) {
            return
        }
        let taken = endpoints.enumerated().contains { offset, entry in
            offset != index && shown(entry.name).map { same($0, name) } == true
        }
        if taken { throw VPNError.invalidName }
    }
}

package enum VPNProtocol: String, Codable, Sendable {
    case auto, pulse
    /// Of an outward connection, and of no other.
    case wireguard
}

package struct Endpoint: Codable, Sendable {
    /// What `init` accepts, for the person whose address was refused. Change both together.
    package static let rules =
        "網址要以 https:// 開頭，最長 2048 個字元。主機要寫完整名稱（例如 vpn.example.org），只能有英文字母、數字、點與連字號，全長最多 253 個字元；每一段最多 63 個，不能是空的，也不能以連字號開頭或結尾，最後一段不能以數字開頭。也可以用 IPv4 位址。有連接埠時要在 1 到 65535 之間，前面不能補 0。路徑只能有英文字母、數字與 . _ ~ - /，不能有連續的 /，也不能有 . 與 .. 這種段落。不能含有帳號、密碼、問號之後的參數或 # 之後的片段。"

    package let key: UUID
    var loginPreference: Bool?
    /// The protocol the person chose, exactly as the state file holds it, also when this version does not know it.
    var protocolCode: String?
    /// The stored choice as this version understands it. One that it does not know counts as no choice.
    var selectedProtocol: VPNProtocol? {
        get { protocolCode.flatMap(VPNProtocol.init) }
        set { protocolCode = newValue?.rawValue }
    }
    /// The name the person gave. Absent for a connection without one.
    package var name: String?
    /// Which addresses go through the VPN. Absent for a global connection.
    package var scope: Scope?
    /// Where the sign-in window may send the login by itself. Absent when nowhere.
    package var autoLogin: AutoLogin?
    /// What is kept of the server of an outward connection. Absent for every other one, and when it cannot be read.
    package var outward: Outward?
    package var transport: VPNProtocol { leadsOutward ? .wireguard : selectedProtocol ?? .auto }
    package var rememberLogin: Bool { loginPreference == true }
    package var askOnFirstLogin: Bool { loginPreference == nil }
    package let url: URL
    var id: String { Profile.id(for: key.uuidString) }
    package var origin: URL { URL(string: "https://" + url.host! + (url.port.map { ":\($0)" } ?? "") + "/")! }

    private enum CodingKeys: String, CodingKey {
        case key, loginPreference, name, scope, url, autoLogin, outward
        case protocolCode = "selectedProtocol"
    }

    /// Written out for the name: a `name` that is not a text is read as no name. The synthesized form would refuse
    /// the whole file for it, and with it every connection.
    package init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        key = try values.decode(UUID.self, forKey: .key)
        loginPreference = try values.decodeIfPresent(Bool.self, forKey: .loginPreference)
        protocolCode = try values.decodeIfPresent(String.self, forKey: .protocolCode)
        url = try values.decode(URL.self, forKey: .url)
        name = (try? values.decodeIfPresent(String.self, forKey: .name)) ?? nil
        autoLogin = ((try? values.decodeIfPresent(AutoLogin.self, forKey: .autoLogin)) ?? nil)?.legible()
        outward = (try? values.decodeIfPresent(Outward.self, forKey: .outward)) ?? nil
        // With a path it is not what this version writes, and the file could get too large.
        if url.path != "/" { outward = nil }
        // Any value counts, `null` as well: only a file without the key means global.
        scope = values.contains(.scope) ? try Scope(from: values.superDecoder(forKey: .scope)) : nil
    }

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

    /// Only what this version reads. Each such value has a largest length, and 64 connections of the largest fit in the
    /// state file. What another program wrote has none, and is kept only while there is room for it.
    func legible() -> Registry {
        var value = self
        for index in value.endpoints.indices {
            value.endpoints[index].name = ProfileName.shown(value.endpoints[index].name)
            value.endpoints[index].scope = value.endpoints[index].scope?.legible()
            value.endpoints[index].selectedProtocol = endpoints[index].selectedProtocol
        }
        if let session {
            value.session?.state = session.state
            value.session?.phase = session.phase
            value.session?.transport = session.transport
        }
        // Not through `failure`: that never stores the generic code, and here it takes the place of one of any length.
        value.session?.failureCode = session?.failure?.rawValue
        value.session?.endedCode = session?.endedBy?.rawValue
        return value
    }
}

/// Advisory locks are per-open-file. A crashed worker automatically loses its lease.
package final class Lease: Sendable {
    private let fd: Int32
    private let handedOver = OSAllocatedUnfairLock(initialState: false)
    private static func opened(_ file: URL) throws -> Int32 {
        let handle = open(file.path, O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK, 0o600)
        guard handle >= 0 else { throw VPNError.unsafeStorage }
        var info = stat()
        guard fstat(handle, &info) == 0, Store.isPrivateFile(info) else {
            close(handle)
            throw VPNError.unsafeStorage
        }
        return handle
    }
    /// Whether someone holds the lock. It is only asked, never taken: a try to take it holds it for an instant, and two
    /// that try at the same moment take each other for the holder.
    static func isHeld(_ file: URL) throws -> Bool {
        let handle = try opened(file)
        defer { close(handle) }
        // macOS keeps both kinds of advisory locks in one list, so this question sees those of `flock` as well.
        var answer = Darwin.flock()
        answer.l_type = Int16(F_WRLCK)
        answer.l_whence = Int16(SEEK_SET)
        guard fcntl(handle, F_GETLK, &answer) == 0 else { throw VPNError.unsafeStorage }
        return answer.l_type != Int16(F_UNLCK)
    }
    init(_ file: URL, wait: Bool = true) throws {
        let handle = try Self.opened(file)
        if flock(handle, LOCK_EX | (wait ? 0 : LOCK_NB)) != 0 {
            let locked = errno == EWOULDBLOCK
            close(handle)
            throw locked ? VPNError.busy : VPNError.unsafeStorage
        }
        fd = handle
    }
    /// Nothing happens to a lock that was handed to a program: the program would lose the lock as well.
    package func release() {
        handedOver.withLock { if !$0 { _ = flock(fd, LOCK_UN) } }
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
    /// The largest state file that is read.
    static let largest = 262_144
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

    /// Nil when the file is not there. Only a file that nobody else can read, and that is not too large, is read.
    func contents(of file: URL) throws -> Data? {
        let fd = open(file.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        if fd < 0 && errno == ENOENT { return nil }
        guard fd >= 0 else { throw VPNError.unsafeStorage }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, Self.isPrivateFile(info) else { throw VPNError.unsafeStorage }
        guard (1...off_t(Self.largest)).contains(info.st_size),
            let data = try? FileHandle(fileDescriptor: fd, closeOnDealloc: false).read(upToCount: Self.largest + 1),
            data.count == info.st_size
        else { throw VPNError.invalidStorage }
        return data
    }

    private func load() throws -> Registry {
        guard let data = try contents(of: file) else { return Registry() }
        guard let value = try? JSONDecoder().decode(Registry.self, from: data),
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

    /// The bytes of the state file, never more than are read. No write is refused for its size, because a connection is
    /// ended through a write as well.
    private static func encoded(_ value: Registry) throws -> Data {
        let encoder = JSONEncoder()
        let data = try encoder.encode(value)
        if data.count <= largest { return data }
        // As short as another program can write it: an address is mostly slashes at worst.
        encoder.outputFormatting = .withoutEscapingSlashes
        let short = try encoder.encode(value)
        return short.count <= largest ? short : try encoder.encode(value.legible())
    }

    private func save(_ value: Registry) throws { try replace(file, with: Self.encoded(value)) }

    /// The new file takes the place of the old one in one step.
    func replace(_ file: URL, with data: Data) throws {
        let tmp = directory.appendingPathComponent("state-\(UUID().uuidString).tmp")
        let fd = open(tmp.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw VPNError.unsafeStorage }
        defer {
            close(fd)
            unlink(tmp.path)
        }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        try handle.write(contentsOf: data)
        try handle.synchronize()
        guard rename(tmp.path, file.path) == 0 else { throw VPNError.unsafeStorage }
    }

    /// Runs something while no other process reads or changes the files.
    func locked<T>(_ operation: () throws -> T) throws -> T {
        try prepare()
        let lock = try Lease(directory.appendingPathComponent("control.lock"))
        return try withExtendedLifetime(lock) { try operation() }
    }

    func read() throws -> Registry { try locked { try load() } }

    func update<T>(_ operation: (inout Registry) throws -> T) throws -> T {
        try amend { (try operation(&$0), true) }
    }

    /// `operation` also says whether it changed anything. When it did not, the file is not touched.
    func amend<T>(_ operation: (inout Registry) throws -> (T, Bool)) throws -> T {
        try locked {
            var value = try load()
            let (result, changed) = try operation(&value)
            if changed { try save(value) }
            return result
        }
    }

    func add(_ text: String) throws -> Endpoint { try insert(text).0 }

    /// Adds the address, or finds the connection that already has it. The flag says which. A connection that is
    /// already configured keeps its name; the offered name is not even looked at then.
    func insert(_ text: String, name: String = "") throws -> (Endpoint, Bool) {
        var candidate = try Endpoint(text)
        return try update { value in
            if let old = value.endpoints.first(where: { $0.url == candidate.url }) { return (old, false) }
            // The name is looked at only now: a refused name stores nothing, the address included.
            if let label = try ProfileName.stored(name) {
                try ProfileName.free(label, in: value.endpoints, except: nil)
                candidate.name = label
            }
            guard value.endpoints.count < 64 else { throw VPNError.invalidArguments }
            value.endpoints.append(candidate)
            return (candidate, true)
        }
    }

    /// Sets the name of a connection, or clears it for a text that means "no name". Returns the stored name.
    /// Allowed in every state: a name changes nothing about a session.
    func setName(_ id: String, to text: String) throws -> String? { try named(id, text).name }

    /// The same, with the status of the connection as this change wrote it: a status read afterwards could already
    /// be another one.
    /// `before` is the name the connection showed until then, when that was another one.
    func named(_ id: String, _ text: String) throws -> (name: String?, before: String?, status: Status) {
        let name = try ProfileName.stored(text)
        return try update { value in
            guard let index = value.endpoints.firstIndex(where: { $0.id == id }) else { throw VPNError.notFound }
            if let name { try ProfileName.free(name, in: value.endpoints, except: index) }
            let before = ProfileName.shown(value.endpoints[index].name)
            value.endpoints[index].name = name
            return (name, before == name ? nil : before, try snapshot(value)[index])
        }
    }

    func setProtocol(_ id: String, to mode: VPNProtocol) throws {
        try update { value in
            guard let index = value.endpoints.firstIndex(where: { $0.id == id }) else {
                throw VPNError.notFound
            }
            try value.endpoints[index].needsGateway()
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
            try value.endpoints[index].needsGateway()
            let state = try snapshot(value)[index].state
            guard state == .disconnected || state == .failed else { throw VPNError.busy }
            value.endpoints[index].loginPreference = enabled
            // Who clears the sign-in does not want the next one to happen by itself.
            if !enabled { value.endpoints[index].autoLogin = nil }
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
