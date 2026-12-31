import Foundation

/// Expanded EAP for a session established by this app's own, isolated HTTPS login.
/// The client does not submit passwords, answer additional challenges or select roles.
enum EAP {
    static let method: UInt32 = 0x000a_4c01
    static let expanded: UInt32 = 0xfe00_0a4c
    static let vendor: UInt32 = 0x583

    struct Attribute: Sendable {
        let domain: UInt32
        let code: UInt32
        let value: Data
    }

    static func attributes(_ data: Data) throws -> [Attribute] {
        var records = [Attribute]()
        var at = 0
        while at < data.count {
            guard records.count < 128, at + 8 <= data.count else { throw PulseError.malformedFrame }
            let code: UInt32 = try data.number(at)
            let meta: UInt32 = try data.number(at + 4)
            let count = Int(meta & 0xff_ffff)
            let head = (meta & 0x8000_0000) == 0 ? 8 : 12
            guard count >= head, count <= data.count - at else { throw PulseError.malformedFrame }
            let domain: UInt32 = head == 12 ? try data.number(at + 8) : 0
            let content = try data.segment(at + head, length: count - head)
            records.append(Attribute(domain: domain, code: code, value: content))
            let next = at + ((count + 3) & ~3)
            guard next <= data.count else { throw PulseError.malformedFrame }
            at = next
        }
        return records
    }

    static func inspect(_ fields: [Attribute]) throws {
        for attr in fields {
            if attr.domain == vendor {
                switch attr.code {
                case 0xd60: throw PulseError.denied
                case 0xd65, 0xd73, 0xd4e, 0xd4f, 0xd51, 0xd7b: throw PulseError.additionalAuthentication
                default: break
                }
            } else if attr.domain == 0, attr.code == 79 {
                if attr.value.count >= 12, try attr.value.number(4, as: UInt32.self) == expanded,
                    try attr.value.number(8, as: UInt32.self) == 3
                {
                    throw PulseError.deviceCheck
                }
                throw PulseError.additionalAuthentication
            }
        }
    }

    static func checkFrame(_ frame: Frame) throws {
        guard frame.vendor == Frame.tcg, frame.payload.count >= 4,
            try frame.payload.number(0, as: UInt32.self) == method
        else { throw PulseError.malformedFrame }
        if frame.payload.count >= 8 && frame.payload[4] == 4 { throw PulseError.denied }
    }

    static func challenge(_ frame: Frame) throws -> (UInt8, [Attribute]) {
        try checkFrame(frame)
        let data = frame.payload
        guard frame.type == 5, data.count >= 9, data[4] == 1,
            Int(try data.number(6, as: UInt16.self)) == data.count - 4
        else { throw PulseError.malformedFrame }
        guard data.count >= 16, try data.number(8, as: UInt32.self) == expanded,
            try data.number(12, as: UInt32.self) == 1
        else { throw PulseError.additionalAuthentication }
        let fields = try attributes(try data.segment(16, length: data.count - 16))
        try inspect(fields)
        return (data[5], fields)
    }

    static func response(id: UInt8, body: Data) throws -> Data {
        guard let length = UInt16(exactly: body.count + 4) else { throw PulseError.malformedFrame }
        var data = Data()
        data.put(method)
        data.append(2)
        data.append(id)
        data.put(length)
        data.append(body)
        return data
    }

    static func content(_ fields: [(UInt32, Data)]) throws -> Data {
        var data = Data()
        data.put(expanded)
        data.put(UInt32(1))
        for (key, value) in fields {
            guard value.count <= 2048 else { throw PulseError.malformedFrame }
            data.put(key)
            data.put(UInt32(0xc000_0000) | UInt32(value.count + 12))
            data.put(vendor)
            data.append(value)
            while data.count % 4 != 0 { data.append(0) }
        }
        return data
    }

    static func checkGrant(_ value: Data) -> Bool {
        (1...2048).contains(value.count)
            && value.allSatisfy { (0x21...0x7e).contains($0) && ![34, 44, 59, 92].contains($0) }
    }
}

extension PulseSession {
    package func startAuthentication() async throws {
        guard version != nil, case .initial = authentication else { throw PulseError.loginRequired }
        authentication = .pending
        let name = ProcessInfo.processInfo.hostName.utf8.filter {
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
                || [45, 46].contains($0)
        }.prefix(253)
        let local = name.isEmpty ? "localhost" : String(decoding: name, as: UTF8.self)
        var info = "clientHostName=\(local)"
        if let ip = (stream as? TLSChannel)?.localAddress { info += " clientIp=\(ip)" }
        info += " clientCapabilities={}\n\u{0}"
        try await sendFrame(Frame.juniper, 0x88, Data(info.utf8))
        let intro = try await answer()
        try EAP.checkFrame(intro)
        guard intro.type == 5, intro.payload.count == 4 else { throw PulseError.additionalAuthentication }
        let identity = try EAP.response(id: 1, body: Data([1]) + Data("anonymous".utf8))
        try await sendFrame(Frame.tcg, 6, identity)
        let (id, _) = try EAP.challenge(try await answer())
        authentication = .waiting(id)
    }

    package func finishAuthentication(browserGrant: Data) async throws {
        guard case .waiting(let id) = authentication, browserGrant.starts(with: Data("DSID=".utf8)) else {
            throw PulseError.loginRequired
        }
        authentication = .pending
        var token = Data(browserGrant.dropFirst(5))
        defer { token.resetBytes(in: token.startIndex..<token.endIndex) }
        guard EAP.checkGrant(token) else { throw PulseError.loginRequired }
        var body = try EAP.content([
            (0xd5e, Data("Mac".utf8)), (0xd70, Data("CheVPN/0.3 (macOS)".utf8)), (0xd53, token),
        ])
        defer { body.resetBytes(in: body.startIndex..<body.endIndex) }
        try await sendFrame(Frame.tcg, 6, try EAP.response(id: id, body: body))
        let reply = try await answer(signedIn: true)
        grantAnswered = true
        let (confirmation, fields) = try EAP.challenge(reply)
        let grants = fields.filter { $0.domain == EAP.vendor && $0.code == 0xd53 }
        guard grants.count == 1, let issued = grants.first?.value, EAP.checkGrant(issued)
        else { throw PulseError.additionalAuthentication }
        try await sendFrame(Frame.tcg, 6, try EAP.response(id: confirmation, body: EAP.content([])))
        let result = try await answer(signedIn: true)
        try EAP.checkFrame(result)
        guard result.type == 7, result.payload.count == 8,
            result.payload[4] == 3, try result.payload.number(6, as: UInt16.self) == 4
        else {
            throw PulseError.denied
        }
        resumedGrant = Data("DSID=".utf8) + issued
        authentication = .complete
    }
}

extension PulseSession {
    /// Only resume this session on its original, authenticated gateway.
    /// A new challenge, an expired session or changed settings require explicit user action. Only the address of
    /// this computer and the one of the gateway may change: what holds now is returned with the session.
    package func resume(matching plan: TunnelPlan) async throws -> (session: PulseSession, plan: TunnelPlan) {
        guard resumedGrant != nil, case .complete = authentication else { throw PulseError.loginRequired }
        return try await resume(matching: plan, transport: TLSChannel(gateway))
    }

    func resume(
        matching plan: TunnelPlan, transport: any PulseStream
    ) async throws -> (session: PulseSession, plan: TunnelPlan) {
        guard let grant = resumedGrant, case .complete = authentication else { throw PulseError.loginRequired }
        let replacement = PulseSession(gateway: gateway, stream: transport, replacing: true)
        successor = replacement
        do {
            _ = try await replacement.negotiate()
            try await replacement.startAuthentication()
            try await replacement.finishAuthentication(browserGrant: grant)
            let renewed = try await replacement.receivePlan(resuming: true)
            guard renewed.differsOnlyInAddresses(from: plan) else { throw PulseError.settingsChanged }
            resumedGrant = nil
            return (replacement, renewed)
        } catch let error as PulseError where error == .denied || error == .additionalAuthentication {
            // This session was established. A gateway that refuses its stored grant, at the HTTP upgrade or
            // in EAP, or answers it with a fresh sign-in challenge, no longer honours the session: that is
            // an ended session, not a refused sign-in. A device check keeps its own error.
            replacement.close()
            throw PulseError.sessionEnded(errorType: nil)
        } catch {
            if (error as? PulseError)?.givesUp == true { await replacement.leave() }
            replacement.close()
            throw error
        }
    }
}
