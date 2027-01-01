import Foundation
import Installing

/// Checks a staged or installed layout without opening the login page.
package enum BundleCheck {
    static func need(_ holds: Bool, _ what: String) throws {
        if !holds { throw Refusal("版面檢查沒有通過：\(what)") }
    }

    package static func run(_ root: URL) throws {
        let files = FileManager.default
        let cli = Layout.command(root)
        let app = Layout.application(root)
        let login = app.appendingPathComponent("Contents/MacOS/che-vpn-login")
        let tunnel = app.appendingPathComponent("Contents/MacOS/che-vpn-tunnel")
        let engine = app.appendingPathComponent("Contents/MacOS").appendingPathComponent(Layout.engine)
        for program in [cli, login, tunnel, engine] {
            // The file itself, no link to one: its permissions are read below, and those of a link say nothing.
            try need(
                (try? files.attributesOfItem(atPath: program.path)[.type]) as? FileAttributeType == .typeRegular
                    && files.isExecutableFile(atPath: program.path), "缺少執行檔 \(program.lastPathComponent)")
        }
        let data = try Data(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        let info = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] ?? [:]
        try need(info["CFBundleExecutable"] as? String == "che-vpn-login", "應用程式的執行檔名稱")
        let icon = app.appendingPathComponent("Contents/Resources")
            .appendingPathComponent(info["CFBundleIconFile"] as? String ?? "missing.icns")
        try need((try? Data(contentsOf: icon))?.starts(with: Data("icns".utf8)) == true, "缺少應用程式圖示")
        try need(info["CFBundleIdentifier"] as? String == Identity.login, "應用程式的識別名稱")
        try need(info["LSMinimumSystemVersion"] as? String == "15.0", "最低的 macOS 版本")
        let described = try? Data(
            contentsOf: app.appendingPathComponent("Contents/Library/LaunchDaemons/\(Identity.service).plist"))
        let service = try described.flatMap { try PropertyListSerialization.propertyList(from: $0, format: nil) } as? NSDictionary
        try need(service == Layout.service as NSDictionary, "背景服務的設定")
        try Tool.run("/usr/bin/codesign", ["--verify", "--strict", "--deep", app.path])
        try Tool.run("/usr/bin/codesign", ["--verify", "--strict", cli.path])

        let check = try Tool.result(tunnel.path, ["--check"], limit: 8)
        try need(check.status == 0 && check.text.trimmingCharacters(in: .whitespacesAndNewlines) == "che-vpn/6", "通道程式的版本")
        let refused = try Tool.result(tunnel.path, ["--prepare-pulse"], limit: 5)
        try need(refused.status == 64 && refused.out.isEmpty && refused.error.isEmpty, "通道程式沒有拒絕空的輸入")
        try need(try Tool.result(tunnel.path, ["--service"], limit: 5).status == 64, "背景服務沒有拒絕一般使用者")
        let silent = try Tool.result(engine.path, [], limit: 5)
        try need(silent.status == 64 && silent.out.isEmpty && silent.error.isEmpty, "向外連線的程式沒有拒絕空的輸入")
        let ready = try Tool.result(login.path, ["--check"], limit: 10)
        try need(
            ready.status == 0 && ready.text.trimmingCharacters(in: .whitespacesAndNewlines) == "Che VPN login ready",
            "登入程式無法啟動")
        let version = info["CFBundleShortVersionString"] as? String ?? ""
        for program in [cli, login, tunnel, engine] {
            let (name, reported) = (program.lastPathComponent, try Tool.result(program.path, ["--version"], limit: 8))
            try need(
                reported.status == 0 && reported.text.trimmingCharacters(in: .whitespacesAndNewlines) == name + " " + version,
                "\(name) 的版本與應用程式不同")
        }
        try need(try Tool.result(login.path, ["--session", "invalid"], limit: 8).status != 0, "登入程式接受了無效的工作階段")

        for program in [cli, login, tunnel, engine] {
            let name = program.lastPathComponent
            let linked = try Tool.run("/usr/bin/otool", ["-L", program.path]).text.lowercased()
            let foreign = ["ivanti", "pulse secure", "openconnect", "gnutls", "/opt/homebrew/", "/usr/local/"]
            try need(!foreign.contains { linked.contains($0) }, "\(name) 連結了外部的函式庫")
            if program == login || program == tunnel {
                try need(linked.contains("network.framework") && linked.contains("security.framework"), "\(name) 的系統框架")
            }
            // Not for che-vpn: the MCP library in it can store OAuth tokens in the keychain, although che-vpn never asks
            // for that. A test checks instead that no source outside the login program uses the keychain.
            if program != cli {
                let imports = try Tool.run("/usr/bin/nm", ["-u", program.path]).text
                try need(imports.contains("_SecItemCopyMatching") == (program == login), "\(name) 讀取鑰匙圈的範圍")
            }
            if program == cli { try need(!linked.contains("webkit.framework"), "che-vpn 連結了 WebKit") }
            let mode = (try files.attributesOfItem(atPath: program.path)[.posixPermissions] as? NSNumber)?.intValue ?? 0o7777
            try need(mode & 0o6022 == 0, "\(name) 的權限")
        }
    }
}
