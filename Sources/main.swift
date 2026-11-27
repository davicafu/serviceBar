import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private var timer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        menu.delegate = self
        statusItem.menu = menu
        setIcon(allUp: nil)
        refreshIcon()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.refreshIcon() }
    }

    // MARK: icon

    /// allUp nil means the config could not be read.
    private func setIcon(allUp: Bool?) {
        let (symbol, text): (String, String)
        switch allUp {
        case true?: (symbol, text) = ("checkmark.circle", "All services up")
        case false?: (symbol, text) = ("exclamationmark.triangle.fill", "A service is down")
        case nil: (symbol, text) = ("questionmark.circle", "Config error")
        }
        statusItem.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: text)
        statusItem.button?.toolTip = text
    }

    private func refreshIcon() {
        DispatchQueue.global().async {
            let allUp = (try? loadServices().get()).map { statuses(for: $0).allSatisfy(\.isUp) }
            DispatchQueue.main.async { self.setIcon(allUp: allUp) }
        }
    }

    // MARK: menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        switch loadServices() {
        case .failure(let error):
            setIcon(allUp: nil)
            menu.addItem(disabled("Cannot read \(configPath)"))
            menu.addItem(disabled(error.localizedDescription))
        case .success(let services):
            let all = statuses(for: services)
            setIcon(allUp: all.allSatisfy(\.isUp))
            for (service, status) in zip(services, all) {
                let item = NSMenuItem(title: "\(status.isUp ? "●" : "○")  \(service.name) — \(status.summary)", action: nil, keyEquivalent: "")
                item.submenu = submenu(service, status)
                menu.addItem(item)
            }
        }
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit servicebar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    private func submenu(_ service: Service, _ status: ServiceStatus) -> NSMenu {
        var running = false, loaded = true
        switch status.state {
        case .running: running = true
        case .notLoaded: loaded = false
        default: break
        }
        let sub = NSMenu()
        if case .error(let message) = status.state { sub.addItem(disabled(message)) }
        sub.addItem(action("Start", #selector(start), service, enabled: !running))
        sub.addItem(action("Stop", #selector(stop), service, enabled: loaded))
        sub.addItem(action("Restart", #selector(restart), service, enabled: loaded))
        sub.addItem(.separator())
        sub.addItem(action("Open", #selector(openURL), service, enabled: service.url != nil))
        sub.addItem(action("Show log", #selector(showLog), service, enabled: service.log != nil))
        return sub
    }

    private func disabled(_ title: String) -> NSMenuItem {
        NSMenuItem(title: title, action: nil, keyEquivalent: "")
    }

    private func action(_ title: String, _ selector: Selector, _ service: Service, enabled: Bool) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: enabled ? selector : nil, keyEquivalent: "")
        item.target = self
        item.representedObject = service
        return item
    }

    // MARK: actions

    @objc private func start(_ item: NSMenuItem) { perform(item, "Start", startAgent) }
    @objc private func stop(_ item: NSMenuItem) { perform(item, "Stop", stopAgent) }
    @objc private func restart(_ item: NSMenuItem) { perform(item, "Restart", restartAgent) }

    @objc private func openURL(_ item: NSMenuItem) {
        guard let service = item.representedObject as? Service, let url = service.url.flatMap(URL.init(string:)) else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func showLog(_ item: NSMenuItem) {
        guard let service = item.representedObject as? Service, let log = service.log else { return }
        let path = (log as NSString).expandingTildeInPath
        perform(item, "Show log") { _ in run("/usr/bin/open", ["-a", "Console", path]) }
    }

    /// Runs off the main thread so the menu bar never hangs on launchctl; reports failures in an alert.
    private func perform(_ item: NSMenuItem, _ verb: String, _ command: @escaping (String) -> CommandResult) {
        guard let service = item.representedObject as? Service else { return }
        DispatchQueue.global().async {
            let result = command(service.label)
            DispatchQueue.main.async {
                if result.status != 0 {
                    NSApp.activate(ignoringOtherApps: true)
                    let alert = NSAlert()
                    alert.messageText = "\(verb) \(service.name) failed (exit \(result.status))"
                    alert.informativeText = result.output
                    alert.runModal()
                }
                self.refreshIcon()
            }
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
