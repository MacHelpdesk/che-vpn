import Foundation
import MCP

extension VPNError {
    var message: String {
        switch self {
        case .invalidURL: "請輸入 HTTPS 登入網址，可保留登入路徑，請勿夾帶帳密、查詢字串或片段。"
        case .unsafeStorage: "設定目錄或檔案權限不符。目錄僅限本人存取，設定檔僅限本人讀寫。"
        case .invalidStorage: "設定檔格式不符，已保留原檔。請在本機檢查設定。"
        case .notFound: "找不到指定的連線，請先用 vpn_list 確認識別碼。"
        case .busy: "已有其他連線或登入作業進行中，請先確認狀態。"
        case .invalidArguments: "工具名稱或參數不符。請使用已設定的 profile_id，切勿傳送帳密。"
        case .unavailable: "目前無法執行操作，請檢查安裝與本機狀態。"
        }
    }
}

extension Failure {
    package var message: String {
        switch self {
        case .workerStopped: "連線程式意外結束，請確認本機網路。"
        case .launchFailed, .helperUnavailable: "無法啟動連線程式，請確認已完整安裝 che-vpn 與 OpenConnect。"
        case .notAuthorized: "未取得 macOS 網路設定授權。"
        case .signInFailed: "登入頁無法完成驗證，請檢查本機的登入網址與網路。"
        case .timeout: "登入或連線逾時，已停止。"
        case .transportError: "連線中斷，請檢查網路後再要求重新連線。"
        case .gatewayDenied: "舊版紀錄未區分閘道回應及協定錯誤，無法判斷原因。"
        case .httpForbidden: "閘道回覆 HTTP 403，未授權建立 VPN 通道。請確認支援的用戶端和連線方式。"
        case .sessionRejected: "OpenConnect 未能使用這次登入建立通道，沒有收到可判讀的 HTTP 狀態。"
        case .deviceNegotiation: "閘道在 Network Connect 裝置交握階段回報錯誤。請確認用戶端相容性。"
        case .loginExpired: "閘道未接受這次登入或登入已到期，請重新驗證。"
        case .pulseNegotiation: "OpenConnect 未能完成 Pulse 協定版本交握，尚未建立 VPN。"
        case .hostCheckRequired: "閘道要求裝置檢查，本版無法完成，已停止。"
        case .unsupportedGateway: "閘道未提供可用的 VPN 通道，請確認服務支援第三方用戶端。"
        case .gatewayRedirect: "閘道將 VPN 要求重新導向登入頁面或另一個入口，尚未連線。"
        case .protocolMismatch: "OpenConnect 無法解讀閘道的網路設定，尚未連線。"
        case .tunnelRejected: "閘道未建立 VPN 通道，請確認服務支援 Network Connect 及目前的驗證方式。"
        case .configurationFailed: "無法確認虛擬網路介面已完成設定。"
        case .certificateInvalid: "伺服器憑證驗證失敗，連線已停止。"
        case .loginCancelled: "使用者已取消登入。"
        }
    }
}

struct Reply: Codable, Sendable {
    let code: String
    let message: String
    let profiles: [Status]
    let error: Bool

    init(_ code: String, _ message: String, _ profiles: [Status] = [], error: Bool = false) {
        self.code = code
        self.message = message
        self.profiles = profiles
        self.error = error
    }

    func result() -> CallTool.Result {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(self),
            let value = try? JSONDecoder().decode(Value.self, from: data)
        else { return .init(content: [.text(text: "回覆編碼失敗。", annotations: nil, _meta: nil)], isError: true) }
        return .init(
            content: [.text(text: String(decoding: data, as: UTF8.self), annotations: nil, _meta: nil)],
            structuredContent: Optional(value), isError: error)
    }
}

enum Operation: String, CaseIterable {
    case list = "vpn_list"
    case status = "vpn_status"
    case connect = "vpn_connect"
    case reconnect = "vpn_reconnect"
    case disconnect = "vpn_disconnect"
    case wait = "vpn_wait"

    var summary: String {
        switch self {
        case .list: "列出本機已設定的 VPN 識別碼、順序和狀態。只管理 che-vpn 的連線。"
        case .status: "查詢指定 VPN 的最新狀態。登入中請提醒本人在 che-vpn 視窗完成驗證。"
        case .connect: "依使用者要求啟動指定的 VPN。已連線時不會重複登入。可能開啟本機登入或 macOS 授權視窗。"
        case .reconnect: "依使用者要求重試失敗或中斷的連線。保留仍有效的連線，不自動重試登入。"
        case .disconnect: "依使用者要求中斷指定 VPN，可能影響傳輸中的工作。只控制 che-vpn 建立的通道。"
        case .wait: "有限時間等待指定 VPN 達到目標狀態，不會點擊、重送或發起連線。"
        }
    }

    var tool: Tool {
        let readOnly = self == .list || self == .status || self == .wait
        var props: [String: Value] = [:]
        if self != .list {
            props["profile_id"] = [
                "type": "string", "pattern": "^vpn_[a-f0-9]{16}$",
                "description": "vpn_list 回傳的 id，不接受網址、帳密或編號。",
            ]
        }
        if self == .wait {
            props["target"] = [
                "type": "string", "enum": ["connected", "disconnected"], "default": "connected",
            ]
            props["timeout_seconds"] = ["type": "integer", "minimum": 1, "maximum": 45, "default": 15]
        }
        let schema: Value = [
            "type": "object", "properties": .object(props), "additionalProperties": false,
            "required": self == .list ? [] : ["profile_id"],
        ]
        return Tool(
            name: rawValue, description: summary, inputSchema: schema,
            annotations: .init(
                readOnlyHint: readOnly, destructiveHint: !readOnly, idempotentHint: self != .reconnect,
                openWorldHint: !readOnly))
    }
}

struct API: Sendable {
    let store: Store
    let launch: @Sendable (UUID) throws -> Void

    func call(_ name: String, _ args: [String: Value]) async -> CallTool.Result {
        do { return try await checked(name, args).result() } catch let error as VPNError {
            return Reply(error.rawValue, error.message, error: true).result()
        } catch is CancellationError {
            return Reply("cancelled", "已停止等待，VPN 狀態不變。", error: true).result()
        } catch { return Reply("unavailable", VPNError.unavailable.message, error: true).result() }
    }

    private func checked(_ name: String, _ args: [String: Value]) async throws -> Reply {
        guard let op = Operation(rawValue: name) else { throw VPNError.invalidArguments }
        if op == .list {
            guard args.isEmpty else { throw VPNError.invalidArguments }
            let profiles = try store.snapshot(store.read())
            return Reply("profiles", profiles.isEmpty ? "請先在本機執行 che-vpn add。" : "che-vpn 連線清單。", profiles)
        }
        guard case .string(let id)? = args["profile_id"], id.utf8.count == 20,
            id.wholeMatch(of: /vpn_[a-f0-9]{16}/) != nil
        else { throw VPNError.invalidArguments }
        if op == .wait {
            guard Set(args.keys).isSubset(of: ["profile_id", "target", "timeout_seconds"]),
                case .int(let seconds) = args["timeout_seconds"] ?? .int(15), (1...45).contains(seconds),
                case .string(let raw) = args["target"] ?? .string("connected"),
                let target = VPNState(rawValue: raw), target == .connected || target == .disconnected
            else { throw VPNError.invalidArguments }
            let end = ContinuousClock.now.advanced(by: .seconds(seconds))
            while true {
                try Task.checkCancellation()
                let current = try store.status(id)
                if current.state == target { return Reply("target_reached", "已達到指定狀態。", [current]) }
                if current.state == .failed { return report(current, asError: true) }
                if ContinuousClock.now >= end {
                    return Reply("timeout", "等待逾時。請查詢目前狀態，勿重送登入要求。", [current])
                }
                try await Task.sleep(for: .milliseconds(350))
            }
        }
        guard args.count == 1 else { throw VPNError.invalidArguments }
        if op == .status { return report(try store.status(id)) }
        guard let intent = Intent(rawValue: String(name.dropFirst(4))) else { throw VPNError.invalidArguments }
        let receipt = try store.request(intent, id: id)
        if let run = receipt.launch {
            do { try launch(run) } catch {
                try store.launchFailed(run)
                return report(try store.status(id), asError: true)
            }
            return Reply("requested", "已發起連線。請本人在本機視窗登入並完成驗證，再以 vpn_status 確認。", [receipt.status])
        }
        let status = receipt.status
        switch receipt.decision {
        case .stop: return Reply("disconnect_requested", "已要求中斷連線，請等待確認。", [status])
        case .inProgress: return Reply("in_progress", "正在處理先前的要求，請勿重送。", [status])
        case .retryRequired:
            return Reply("retry_required", "上次連線失敗。請先確認原因，再依本人要求用 vpn_reconnect 重試。", [status], error: true)
        case .unchanged: return Reply("unchanged", "已在指定狀態，未更動連線。", [status])
        default: return report(status)
        }
    }

    private func report(_ item: Status, asError: Bool = false) -> Reply {
        let message: String =
            switch item.state {
            case .connected: "VPN 通道已建立。"
            case .disconnected: "VPN 已中斷。"
            case .authenticationRequired: "請本人在 che-vpn 視窗完成登入及第二步驗證。請勿在對話中提供帳密或驗證碼。"
            case .failed: item.failure?.message ?? "連線失敗。"
            case .connecting: "正在啟動登入或建立通道，請留意 macOS 授權視窗。"
            case .reconnecting: "OpenConnect 正在恢復連線。"
            case .disconnecting: "正在中斷連線。"
            default: "請在本機檢查連線狀態。"
            }
        return Reply(item.state.rawValue, message, [item], error: asError)
    }
}
