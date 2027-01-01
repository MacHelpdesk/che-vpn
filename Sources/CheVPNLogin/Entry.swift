import AppKit
import Darwin
import NativePulse
import VPNCore
import Version
import WebKit

@main
@MainActor
struct LoginApp {
    static func main() {
        guard getuid() != 0, geteuid() == getuid() else { exit(1) }
        let args = Array(CommandLine.arguments.dropFirst())
        if args == ["--version"] {
            print("che-vpn-login \(cheVPNVersion)")
            return
        }
        if args == ["--check"] {
            guard Tunnel.check() else { exit(1) }
            print("Che VPN login ready")
            return
        }
        if args.count == 2, args[0] == "--forget" {
            AlarmedClearing.begin()
            guard let key = try? Store.local.forgetIdentifier(args[1]) else { exit(1) }
            _ = NSApplication.shared
            // Asking for the identifiers does not set up WebKit, and crashes when nothing else has. Making a store does.
            _ = WKWebsiteDataStore.nonPersistent()
            Task { @MainActor in
                do {
                    if await WKWebsiteDataStore.allDataStoreIdentifiers.contains(key) {
                        try await WKWebsiteDataStore.remove(forIdentifier: key)
                    }
                    exit(0)
                } catch { exit(1) }
            }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 30))
            exit(1)
        }
        if args == ["--add"] { AddDialog.run() }
        if args.first == "--outward" { exit(OutwardCommand.run(Array(args.dropFirst()))) }
        if args.first == "--service" {
            guard let text = TunnelService.system.answer(Array(args.dropFirst())) else {
                FileHandle.standardError.write(Data("沒有取消登記。可能有另一個帳號正在連線，或上一條連線還在結束，請稍後再試。\n".utf8))
                exit(1)
            }
            print(text)
            return
        }
        guard args.count == 2, args[0] == "--session",
            let run = UUID(uuidString: args[1]),
            let worker = try? Store.local.attach(run)
        else { exit(1) }
        let app = NSApplication.shared
        let controller = LoginController(worker, service: .system)
        app.delegate = controller
        app.setActivationPolicy(.regular)
        withExtendedLifetime(controller) { app.run() }
    }
}

@MainActor
final class LoginController: NSObject, NSApplicationDelegate, NSWindowDelegate,
    WKNavigationDelegate, WKUIDelegate, WKHTTPCookieStoreObserver
{
    let worker: Worker
    let gate: LoginGate
    private var webView: WKWebView?
    private var window: NSWindow?
    private var item: NSStatusItem?
    private let menuStatus = NSMenuItem(title: "等待登入", action: nil, keyEquivalent: "")
    private let location = NSTextField(labelWithString: "")
    private let about = NSTextField(wrappingLabelWithString: LoginWindow.about)
    private let hint = NSTextField(wrappingLabelWithString: "請在網站上登入並完成驗證。帳密不會傳給 AI。")
    private let button = NSButton(title: "取消登入", target: nil, action: nil)
    private let spinner = NSProgressIndicator()
    private let keyButton = NSButton(title: "自動登入", target: nil, action: nil)
    private let signIn: SignIn
    /// The page is being looked at or filled in.
    private var filling = false
    private var connecting = false
    private var session: PulseSession?
    private var setup: Task<Void, Never>?
    private var ending = false
    /// A question is on the screen that has to go away when there is nothing to ask any more.
    private var asking = false
    /// It is the one about the background service.
    private var allowing = false
    /// The end of the sign-in while that question was there: it goes on when the question is gone.
    private var leaving: (() -> Void)?
    private var lastState: VPNState?
    /// The connection had been there.
    private(set) var connected = false
    private var watcher: Task<Void, Never>?
    private var loginStart = ContinuousClock.now
    private var reminder = LoginReminder()

    private let service: TunnelService
    /// What a test replaces: the look at the tunnel program, the way to the gateway, a dialog, and the end of the program.
    private let installed: () -> Bool
    private let open: @Sendable (Gateway) throws -> PulseSession
    private let show: (NSAlert) -> NSApplication.ModalResponse
    private let withdraw: () -> Void
    private let quit: () -> Void
    private let outward: Tunnel.OutwardParts

    init(
        _ worker: Worker, service: TunnelService, installed: @escaping () -> Bool = { Tunnel.check() },
        open: @escaping @Sendable (Gateway) throws -> PulseSession = { try PulseSession(gateway: $0) },
        show: @escaping (NSAlert) -> NSApplication.ModalResponse = {
            NSApp.activate()
            return $0.runModal()
        },
        withdraw: @escaping () -> Void = {
            NSApp.stopModal(withCode: .alertFirstButtonReturn)
            // The modal loop looks at that only after an event.
            let wake = NSEvent.otherEvent(
                with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                context: nil, subtype: 0, data1: 0, data2: 0)
            if let wake { NSApp.postEvent(wake, atStart: true) }
        },
        quit: @escaping () -> Void = { NSApp.terminate(nil) }, outward: Tunnel.OutwardParts = .init()
    ) {
        self.worker = worker
        signIn = SignIn(worker)
        self.service = service
        self.installed = installed
        self.open = open
        self.show = show
        self.withdraw = withdraw
        self.quit = quit
        self.outward = outward
        gate = LoginGate(endpoint: worker.entry)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let obstacle = Tunnel.obstacle(worker.entry, installed: installed) {
            finish(.failed(obstacle, established: false))
            return
        }
        // Before the service is registered again, which could end the connection of another account.
        guard !service.isInUse() else {
            finish(.failed(.timeout, established: false))
            return
        }
        guard service.prepare() != .missing else {
            finish(.failed(.helperUnavailable, established: false))
            return
        }
        guard (try? worker.shouldStop()) == false else {
            finish(.disconnected)
            return
        }
        configureMenu()
        loginStart = .now
        watcher = Task { [weak self] in
            while !Task.isCancelled {
                self?.refresh()
                try? await Task.sleep(for: .milliseconds(700))
            }
        }
        if worker.entry.leadsOutward {
            if isPermitted(), isServiceAllowed() { beginOutward() }
            return
        }
        var remember = worker.entry.rememberLogin
        if worker.entry.askOnFirstLogin {
            let prompt = NSAlert()
            prompt.messageText = "要在這台 Mac 記住這組 VPN 的登入狀態嗎？"
            let host = worker.entry.url.host ?? "VPN"
            prompt.informativeText =
                "選擇「記住登入」，Che VPN 會為 \(host) 保留獨立的網站資料，方便下次登入。網站仍可能要求重新驗證。\n\n選擇「不要記住」，每次都會開啟新的私密登入視窗。這項選擇只適用於這組連線，日後可以更改。"
            prompt.addButton(withTitle: "不要記住")
            prompt.addButton(withTitle: "記住登入")
            prompt.addButton(withTitle: "取消連線").keyEquivalent = "\u{1b}"
            let response = show(prompt)
            guard !ending, response == .alertFirstButtonReturn || response == .alertSecondButtonReturn else {
                finish(.failed(.loginCancelled, established: false))
                return
            }
            remember = response == .alertSecondButtonReturn
            do { try worker.chooseRememberLogin(remember) } catch {
                finish(.disconnected)
                return
            }
        }
        guard isPermitted(), isServiceAllowed() else { return }
        begin(remember: remember)
    }

    /// Shows a question about the connection. True for the first button. Otherwise the connection has ended: the person
    /// cancelled it, or it ended while the question was there. That takes the question away and is no answer.
    private func agrees(_ question: NSAlert) -> Bool {
        guard (try? worker.change(.connecting, phase: .systemApproval)) == true else {
            finish(.disconnected)
            return false
        }
        asking = true
        let response = show(question)
        asking = false
        if let leaving {
            self.leaving = nil
            leaving()
            return false
        }
        guard !ending else { return false }
        guard response == .alertFirstButtonReturn else {
            finish(.failed(.loginCancelled, established: false))
            return false
        }
        return true
    }

    /// Nothing but this stands between an AI tool and the tunnel, once the service is allowed. So it comes before the
    /// gateway is contacted: a remembered sign-in needs nobody.
    private func isPermitted() -> Bool {
        if worker.byPerson { return true }
        let question = NSAlert()
        question.messageText = "要允許這次 VPN 連線嗎？"
        let (host, port) = worker.entry.server
        question.informativeText =
            worker.entry.leadsOutward
            ? "伺服器　\(host):\(port)\n\n這次連線不是你在終端機要求的，可能是 AI 工具。允許之後，這台 Mac 的所有流量都會經過這個 VPN，直到中斷為止。伺服器沒有回應時網路會暫停，不會改走原本的網路。"
            : "VPN 入口　\(worker.entry.origin.absoluteString)\n\n這次連線不是你在終端機要求的，可能是 AI 工具。允許之後才會開啟登入頁；網站還記得你，或開了自動登入時，會直接登入並連線。"
        let allow = question.addButton(withTitle: "允許這次連線")
        // It comes up while the person may be typing: a Return meant for something else must not allow it.
        allow.keyEquivalent = ""
        allow.bezelColor = .controlAccentColor
        question.addButton(withTitle: "取消連線").keyEquivalent = "\u{1b}"
        return agrees(question)
    }

    /// Now and not after the sign-in: the gateway does not wait as long as this can take.
    private func isServiceAllowed() -> Bool {
        guard service.state() != .allowed else { return true }
        let question = NSAlert()
        question.messageText = "請在系統設定允許 Che VPN"
        question.informativeText =
            "建立 VPN 通道需要管理者權限。只要允許一次，以後連線與更新版本都不再詢問。\n\n1. 按「打開系統設定」，會開啟「一般 → 登入項目與延伸功能」。\n2. 在「背景 App 活動」的清單找到 Che VPN，打開開關，並輸入管理者密碼。\n\n打開之後，這裡會自己繼續。要收回時，在同一個地方關掉。"
        let open = question.addButton(withTitle: "打開系統設定")
        question.addButton(withTitle: "取消連線").keyEquivalent = "\u{1b}"
        // With an action of its own the button leaves the question where it is.
        question.layout()
        open.target = self
        open.action = #selector(openSettings)
        allowing = true
        defer { allowing = false }
        return agrees(question)
    }

    @objc private func openSettings(_ sender: NSButton) {
        // Out of the way of the settings, which open in the middle.
        if let window = sender.window, let screen = window.screen?.visibleFrame {
            window.setFrameTopLeftPoint(NSPoint(x: screen.minX + 20, y: screen.maxY - 20))
        }
        service.openSettings()
    }

    /// There is no page and no window: the menu bar shows the connection.
    private func beginOutward() {
        signInFinished()
        NSApp.setActivationPolicy(.accessory)
        refresh()
        let (worker, outward) = (worker, outward)
        Task.detached { [self] in
            let outcome = await Tunnel.runOutward(worker, outward)
            await finish(outcome)
        }
    }

    private func begin(remember: Bool) {
        setup = Task { [weak self] in
            guard let self else { return }
            do {
                let fresh = try await Tunnel.begin(worker, open: open)
                guard !ending, try worker.change(.authenticationRequired) else {
                    fresh.close()
                    finish(.disconnected)
                    return
                }
                session = fresh
                presentLogin(remember: remember)
            } catch is CancellationError { finish(.disconnected) } catch {
                finish(Tunnel.failed(error, established: false))
            }
        }
    }

    private func configureMenu() {
        NSApp.mainMenu = MainMenu.make()

        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.addItem(menuStatus)
        menu.addItem(.separator())
        let show = menu.addItem(withTitle: "顯示 Che VPN", action: #selector(reveal), keyEquivalent: "")
        show.target = self
        let stop = menu.addItem(withTitle: "取消或中斷連線", action: #selector(stopRequest), keyEquivalent: "")
        stop.target = self
        status.menu = menu
        item = status
    }

    private func presentLogin(remember: Bool) {
        loginStart = .now
        let config = WKWebViewConfiguration()
        config.websiteDataStore =
            remember ? WKWebsiteDataStore(forIdentifier: worker.entry.key) : .nonPersistent()
        hint.stringValue = LoginWindow.note(remember: remember)
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        web.uiDelegate = self
        webView = web

        let panel = LoginWindow.make(on: NSScreen.main?.visibleFrame.size ?? .zero)
        panel.delegate = self
        guard let root = panel.contentView else {
            finish(.failed(.signInFailed, established: false))
            return
        }
        let icon = NSImageView(image: NSImage(systemSymbolName: "network", accessibilityDescription: "登入網站")!)
        location.font = .systemFont(ofSize: 14, weight: .medium)
        location.stringValue = worker.entry.url.host ?? ""
        location.lineBreakMode = .byTruncatingMiddle
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        spinner.startAnimation(nil)
        button.target = self
        button.action = #selector(stopRequest)
        button.bezelStyle = .rounded
        keyButton.bezelStyle = .rounded
        keyButton.target = self
        keyButton.action = #selector(signInFromKeychain)
        keyButton.image = NSImage(systemSymbolName: "key.fill", accessibilityDescription: nil)
        keyButton.imagePosition = .imageLeading
        keyButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        keyButton.toolTip = "先確認網站，再填入鑰匙圈裡的帳密並登入。以後在這個網站會自動登入。"
        // It comes up when a page needs it.
        keyButton.isHidden = true
        let head = NSStackView(views: [icon, location, spinner, keyButton])
        head.spacing = 9
        let foot = LoginWindow.foot(about: about, hint: hint, button: button)
        for view in [head, web, foot] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        NSLayoutConstraint.activate([
            head.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 18),
            head.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -18),
            head.topAnchor.constraint(equalTo: root.topAnchor),
            head.heightAnchor.constraint(equalToConstant: 44),
            web.topAnchor.constraint(equalTo: head.bottomAnchor),
            web.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            web.bottomAnchor.constraint(equalTo: foot.topAnchor, constant: -12),
            foot.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 18),
            foot.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -18),
            foot.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -12),
        ])
        window = panel
        panel.center()
        reveal()
        Task {
            // Reuse SSO where allowed, but require a newly issued VPN session for every tunnel.
            let store = web.configuration.websiteDataStore.httpCookieStore
            if remember { await clearTunnelSession(store) }
            guard !ending else { return }
            store.add(self)
            web.load(
                URLRequest(
                    url: worker.entry.url, cachePolicy: .reloadIgnoringLocalCacheData,
                    timeoutInterval: 45))
        }
    }

    private func signInByItself() {
        guard !filling, !connecting, !ending, let web = webView else { return }
        filling = true
        Task { @MainActor in
            let outcome = await signIn.look(web)
            let needed = await signIn.needsThePerson(web)
            filling = false
            guard !connecting, !ending else { return }
            if let note = outcome.note { hint.stringValue = note }
            keyButton.isHidden = !needed
        }
    }

    @objc private func signInFromKeychain() {
        guard let window, !ending, !connecting, keyButton.isEnabled else { return }
        keyButton.isEnabled = false
        Task { @MainActor in
            defer { keyButton.isEnabled = true }
            while filling { try? await Task.sleep(for: .milliseconds(20)) }
            guard let web = webView, !connecting, !ending else { return }
            filling = true
            let outcome = await signIn.begin(web) { site, _ in
                let question = SignInChoice.question(
                    gateway: self.worker.entry.origin.absoluteString, site: site,
                    isGateway: self.gate.matches(web.url ?? self.worker.entry.url))
                let answer = await question.beginSheetModal(for: window)
                return !self.connecting && !self.ending && self.webView === web && answer == .alertSecondButtonReturn
            }
            filling = false
            guard !connecting, !ending else { return }
            if let note = outcome.note { hint.stringValue = note }
            // Shown again when the page needs it.
            if ![.failed(.cancelled), .nothing].contains(outcome) { keyButton.isHidden = true }
        }
    }

    @objc private func reveal() {
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func refresh() {
        guard !ending else { return }
        if allowing, asking, service.state() == .allowed {
            allowing = false
            withdraw()
        }
        guard let state = try? worker.currentState() else {
            finish(.failed(.transportError, established: connected))
            return
        }
        if state == .connected { connected = true }
        if !connecting && state == .disconnecting {
            finish(.disconnected)
            return
        }
        if !connecting && loginStart.duration(to: .now) >= .seconds(600) {
            finish(.failed(.timeout, established: false))
            return
        }
        if state == .authenticationRequired, webView != nil,
            reminder.shouldNotify(
                elapsed: loginStart.duration(to: .now),
                isActive: NSApp.isActive && window?.isKeyWindow == true)
        {
            hint.stringValue = LoginWindow.reminder
            NSApp.requestUserAttention(.informationalRequest)
        }
        if state == .authenticationRequired { signInByItself() }
        guard state != lastState else { return }
        lastState = state
        let title = Self.title(state, outward: worker.entry.leadsOutward)
        if state == .connected {
            hint.stringValue = "VPN 已連線。你可以從選單列管理連線。"
            window?.orderOut(nil)
            NSApp.setActivationPolicy(.accessory)
        }
        if connecting {
            location.stringValue = "Che VPN · " + title
            button.title = "中斷連線"
            if state == .connected { spinner.stopAnimation(nil) } else { spinner.startAnimation(nil) }
        }
        menuStatus.title = "Che VPN · " + title
        item?.button?.toolTip = menuStatus.title
        // Nothing gets out, and no program says why: this has to be seen without opening the menu.
        let held = state == .reconnecting && worker.entry.leadsOutward
        item?.button?.title = held ? "VPN 沒有回應，網路暫停" : ""
        item?.button?.imagePosition = held ? .imageLeading : .imageOnly
        item?.button?.image = NSImage(
            systemSymbolName: state == .connected ? "lock.shield.fill" : "lock.shield",
            accessibilityDescription: menuStatus.title)
    }

    static func title(_ state: VPNState, outward: Bool) -> String {
        switch state {
        case .authenticationRequired: "等待登入"
        case .connected: outward ? "已連線，所有流量經過 VPN" : "已連線"
        case .reconnecting: outward ? "伺服器沒有回應，網路暫停" : "正在重新連線"
        case .disconnecting: "正在中斷連線"
        default: "正在建立連線"
        }
    }

    @objc func stopRequest() {
        guard !ending else { return }
        let goesOn = !connecting && !confirmsCancelling()
        // The sign-in ended while the question was there: now that it is gone, the person is told, if there is a reason.
        if let leaving {
            self.leaving = nil
            return leaving()
        }
        if goesOn { return }
        // The sign-in can have ended, or have been finished, in the moment of the answer.
        guard !ending else { return }
        if connecting {
            button.isEnabled = false
            hint.stringValue = "正在結束連線。"
            _ = try? worker.change(.disconnecting)
        } else {
            finish(.failed(.loginCancelled, established: false))
        }
    }

    /// From here on there is no sign-in to cancel: the question about it goes away with the answer to go on.
    func signInFinished() {
        connecting = true
        if asking { withdraw() }
    }

    /// The window comes to the front by itself, so a click that was meant for something else can land on it.
    private func confirmsCancelling() -> Bool {
        guard !asking else { return false }
        asking = true
        signIn.held = true
        defer {
            asking = false
            signIn.held = false
        }
        let question = NSAlert()
        question.messageText = "要取消這次登入嗎？"
        question.informativeText = "取消後不會連上 VPN。要再連線時，需要重新開始登入。"
        question.addButton(withTitle: "繼續登入")
        question.addButton(withTitle: "取消登入")
        return show(question) == .alertSecondButtonReturn
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if connecting { sender.orderOut(nil) } else { stopRequest() }
        return false
    }

    /// Whether the program is asked to quit because the person logs out, restarts or shuts down. The system gives a
    /// reason then, and none in any other case.
    static func endsWithTheSession(_ event: NSAppleEventDescriptor?) -> Bool {
        event?.attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason)) != nil
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if ending { return .terminateNow }
        if connecting {
            stopRequest()
            return .terminateCancel
        }
        let event: TunnelEvent =
            Self.endsWithTheSession(NSAppleEventManager.shared().currentAppleEvent)
            ? .disconnected : .failed(.loginCancelled, established: false)
        _ = FailureAlert.record(event, worker)
        return .terminateNow
    }

    func finish(_ result: TunnelEvent) {
        guard !ending else { return }
        ending = true
        watcher?.cancel()
        setup?.cancel()
        session?.close()
        session = nil
        webView?.configuration.websiteDataStore.httpCookieStore.remove(self)
        webView?.stopLoading()
        window?.orderOut(nil)
        let report = FailureAlert.record(result, worker)
        if asking {
            leaving = { [self] in leave(report) }
            withdraw()
        } else {
            leave(report)
        }
    }

    private func leave(_ report: FailureReport?) {
        // The person knows that they have cancelled.
        if let report, report.failure != .loginCancelled {
            let alert = NSAlert()
            alert.messageText = report.title
            alert.informativeText = report.text + "\n\n診斷代碼  " + report.diagnostic
            alert.addButton(withTitle: "好")
            _ = show(alert)
        }
        quit()
    }

    func webView(
        _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        guard let target = action.request.url, gate.permitsNavigation(target), !connecting else {
            decisionHandler(.cancel)
            return
        }
        if action.targetFrame == nil {
            decisionHandler(.cancel)
            webView.load(action.request)
        } else {
            decisionHandler(.allow)
        }
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        guard !connecting else { return }
        location.stringValue = webView.url?.host ?? ""
        spinner.startAnimation(nil)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard !connecting else { return }
        spinner.stopAnimation(nil)
        inspectLogin()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        navigationFailed(error)
    }
    func webView(
        _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error
    ) {
        navigationFailed(error)
    }

    private func navigationFailed(_ error: Error) {
        guard !connecting, !ending else { return }
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }
        if ns.domain == "WebKitErrorDomain" && ns.code == 102 { return }
        if ns.domain == NSURLErrorDomain && (-1206 ... -1200).contains(ns.code) {
            finish(.failed(.certificateInvalid, established: false))
        } else {
            finish(.failed(.signInFailed, established: false))
        }
    }

    func cookiesDidChange(in cookieStore: WKHTTPCookieStore) { inspectLogin() }

    private func gatewayCookies(_ store: WKHTTPCookieStore) async -> [HTTPCookie] {
        if #available(macOS 27, *) {
            return await store.cookies(for: worker.entry.origin)
        }
        // Older WebKit versions lack a URL-scoped API. This store is exclusive to this profile.
        return await store.allCookies().filter { $0.domain.lowercased() == worker.entry.url.host }
    }

    private func clearTunnelSession(_ store: WKHTTPCookieStore) async {
        for cookie in await gatewayCookies(store)
        where cookie.name == "DSID" && cookie.domain.lowercased() == worker.entry.url.host {
            await store.deleteCookie(cookie)
        }
    }

    private func inspectLogin() {
        guard !connecting, !ending, let web = webView, let page = web.url, gate.matches(page) else { return }
        let store = web.configuration.websiteDataStore.httpCookieStore
        Task {
            let cookies = await gatewayCookies(store)
            guard !connecting, !ending, let current = web.url, gate.matches(current),
                let grant = gate.grant(for: current, cookies: cookies)
            else { return }
            guard let session, (try? worker.change(.connecting, phase: .eapConfirm)) == true else {
                finish(.disconnected)
                return
            }
            // Without this the next connection would only pause.
            try? worker.signedIn()
            signInFinished()
            keyButton.isHidden = true
            store.remove(self)
            web.navigationDelegate = nil
            web.stopLoading()
            await clearTunnelSession(store)
            web.uiDelegate = nil
            web.isHidden = true
            web.removeFromSuperview()
            webView = nil
            hint.stringValue = "網站登入已完成。閘道核准連線後就會建立通道。"
            LoginWindow.withoutPage(window, about: about)
            refresh()
            let (currentWorker, open) = (worker, open)
            Task.detached { [self] in
                let outcome = await Tunnel.runSession(currentWorker, session: session, grant: grant) {
                    try await Tunnel.awaitingSignIn(currentWorker, open: open)
                }
                await finish(outcome)
            }
        }
    }
}
