import AppKit
import Combine
import SwiftUI
import WidgetKit

@MainActor
final class ApplicationDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let model = PanelModel()
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var contextMenu: NSMenu?
    private var statusCancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupPopover()
        installStatusItem()
        model.start()
        observeStatusUpdates()
        updateStatusItem()
        // Show the popover once on initial launch so the user sees live status right away.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.showPopover()
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == "localquotapanel" {
            handleDeepLink(url)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPopover()
        return false
    }

    private func handleDeepLink(_ url: URL) {
        switch url.host {
        case "refresh":
            model.refresh(userInitiated: true)
        case "open":
            let raw = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if let provider = Provider(rawValue: raw), let webURL = provider.webURL {
                NSWorkspace.shared.open(webURL)
            } else {
                showPopover()
            }
        case "balance":
            let raw = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if let provider = BalanceProvider(rawValue: raw) {
                if provider == .deepseek && !model.deepSeekKeyConfigured {
                    model.showingSetup = true
                    showPopover()
                } else {
                    NSWorkspace.shared.open(provider.billingURL)
                }
            } else {
                showPopover()
            }
        case "setup":
            model.showingSetup = true
            showPopover()
        default:
            showPopover()
        }
    }

    private func setupPopover() {
        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = NSHostingController(
            rootView: PopoverDashboardView(model: model, quitAction: { NSApp.terminate(nil) })
        )
        self.popover = popover
    }

    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            let image = NSImage(systemSymbolName: "gauge.with.dots.needle.67percent",
                                accessibilityDescription: "本机额度面板")
            image?.isTemplate = true
            button.image = image
            button.toolTip = "本机额度面板"
            button.target = self
            button.action = #selector(handleStatusBarClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        statusItem = item

        let menu = NSMenu()
        menu.delegate = self
        contextMenu = menu
    }

    private func observeStatusUpdates() {
        Publishers.CombineLatest4(model.$readings, model.$balances, model.$settings, model.$pausedCLIProviders)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateStatusItem()
            }
            .store(in: &statusCancellables)
    }

    private func updateStatusItem() {
        guard let button = statusItem?.button else { return }
        let summary = model.menuBarSummary
        button.toolTip = summary.tooltip

        guard model.settings.showMenuBarBadge, let lowest = summary.lowestPercent else {
            button.attributedTitle = NSAttributedString(string: "")
            button.title = ""
            button.imagePosition = .imageOnly
            return
        }

        let attr = NSMutableAttributedString(string: " ")
        attr.append(NSAttributedString(
            string: "●",
            attributes: [
                .font: NSFont.systemFont(ofSize: 7.5),
                .foregroundColor: summary.severity.nsColor,
                .baselineOffset: 1.0
            ]
        ))
        let textColor: NSColor = summary.severity == .normal ? .labelColor : summary.severity.nsColor
        attr.append(NSAttributedString(
            string: " \(lowest)%",
            attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold),
                .foregroundColor: textColor
            ]
        ))
        button.imagePosition = .imageLeading
        button.attributedTitle = attr
    }

    @objc private func handleStatusBarClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            togglePopover()
            return
        }
        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            if let menu = contextMenu, let statusItem {
                popover?.performClose(nil)
                statusItem.menu = menu
                statusItem.button?.performClick(nil)
                statusItem.menu = nil
            }
        } else {
            togglePopover()
        }
    }

    private func togglePopover() {
        guard let popover else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            showPopover()
        }
    }

    private func showPopover() {
        guard let popover, let button = statusItem?.button else { return }
        model.loadWebReadings()
        if !popover.isShown {
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    func menuWillOpen(_ menu: NSMenu) {
        menu.removeAllItems()
        addItem("打开额度面板", action: #selector(openDashboard), to: menu)
        addItem("立即刷新客户端额度", action: #selector(refreshNow), to: menu)
        menu.addItem(.separator())
        addItem("打开 Gemini 网页版用量页", action: #selector(openGeminiWeb), to: menu)
        addItem("打开 MiniMax 用量页", action: #selector(openMiniMaxWeb), to: menu)
        addItem("打开 OpenAI Billing 页", action: #selector(openOpenAIBilling), to: menu)
        menu.addItem(.separator())
        addItem("退出本机额度面板", action: #selector(quit), to: menu)
    }

    @discardableResult
    private func addItem(_ title: String, action: Selector, to menu: NSMenu) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func openDashboard() { showPopover() }
    @objc private func refreshNow() { model.refresh(userInitiated: true) }
    @objc private func openGeminiWeb() { model.openProviderPage(.gemini) }
    @objc private func openMiniMaxWeb() { model.openProviderPage(.minimax) }
    @objc private func openOpenAIBilling() { model.openBalancePage(.openai) }
    @objc private func quit() { NSApp.terminate(nil) }
}

@main
struct LocalQuotaPanel {
    @MainActor static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        if args == ["--register-chrome"] {
            do {
                try ChromeConnection.register()
                print("Chrome 本机连接已注册。")
            } catch {
                FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
                exit(1)
            }
            return
        }
        if args == ["--collect-once"] {
            guard let script = Bundle.main.url(forResource: "collect", withExtension: "py") else {
                fputs("Missing collect.py\n", stderr)
                exit(1)
            }
            let semaphore = DispatchSemaphore(value: 0)
            Task.detached {
                for provider in [Provider.antigravity, .codex] {
                    if let reading = await PanelModel.collect(provider, script: script) {
                        try? ReadingsStore.default.save(reading)
                        print("\(provider.rawValue): \(reading.status.rawValue) (\(reading.windows.count) windows)")
                    }
                }
                if let dsKey = APIKeyStore.load(account: "deepseek") {
                    let balance = await DeepSeekBalanceClient.fetch(apiKey: dsKey)
                    try? ReadingsStore.default.saveBalance(balance)
                    print("deepseek: \(balance.status.rawValue) \(balance.formattedAmount ?? "")")
                }
                WidgetCenter.shared.reloadAllTimelines()
                semaphore.signal()
            }
            semaphore.wait()
            return
        }

        let app = NSApplication.shared
        let delegate = ApplicationDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
        withExtendedLifetime(delegate) {}
    }
}
