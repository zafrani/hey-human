// Hey Human menu bar app: a bell in the status bar with the list of recent
// alerts. It only talks to the Hey Human server on localhost.
// Build: swiftc -O -parse-as-library *.swift -o build/heyhuman-menubar
// Run:   build/heyhuman-menubar /path/to/config.json

import AppKit
import Combine
import SwiftUI

struct AlertEntry: Codable, Identifiable, Equatable {
    let id: Int
    let time: Double
    var sound: String?
    var message: String?
    var details: String?
    var from: String?
    var host: String?
    var dir: String?
    var ip: String?
    var client: String?
    var silenced: Bool?
}

struct HistoryResponse: Codable {
    let alerts: [AlertEntry]
    var paused: Bool?
}

/// Address of the local server. The port is read from config.json every time,
/// so a port change in Settings is picked up straight away.
func serverURL(configPath: String, path: String) -> URL {
    var port = 7777
    if let data = FileManager.default.contents(atPath: configPath),
       let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
       let configured = json["port"] as? Int {
        port = configured
    }
    return URL(string: "http://127.0.0.1:\(port)\(path)")!
}

final class Store: ObservableObject {
    @Published var alerts: [AlertEntry] = []
    @Published var online = true
    /// While paused the server records alerts but plays nothing.
    @Published var paused = false
    /// Alerts with an id above this have not been seen in the list yet.
    @Published var lastSeen = UserDefaults.standard.integer(forKey: "lastSeen")
    /// Alerts above this get a "new" dot while the list is open.
    @Published var newAbove = Int.max

    let configPath: String
    private let session: URLSession

    init(configPath: String) {
        self.configPath = configPath
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 3
        session = URLSession(configuration: cfg)
    }

    var unread: Int { alerts.filter { $0.id > lastSeen }.count }

    private func url(_ path: String) -> URL {
        serverURL(configPath: configPath, path: path)
    }

    func refresh() {
        session.dataTask(with: url("/history")) { data, _, _ in
            let decoded = data.flatMap { try? JSONDecoder().decode(HistoryResponse.self, from: $0) }
            DispatchQueue.main.async {
                self.online = decoded != nil
                if let alerts = decoded?.alerts, alerts != self.alerts {
                    self.alerts = alerts
                }
                if let paused = decoded?.paused, paused != self.paused {
                    self.paused = paused
                }
            }
        }.resume()
    }

    private func post(_ path: String) {
        var request = URLRequest(url: url(path))
        request.httpMethod = "POST"
        session.dataTask(with: request) { _, _, _ in
            DispatchQueue.main.async { self.refresh() }
        }.resume()
    }

    func clear() {
        post("/history/clear")
        alerts = []
    }

    func remove(_ alert: AlertEntry) {
        post("/history/delete?id=\(alert.id)")
        alerts.removeAll { $0.id == alert.id }
    }

    func togglePaused() {
        post(paused ? "/resume" : "/pause")
        paused.toggle()
    }

    func listOpened() {
        newAbove = lastSeen
        markSeen()
    }

    func markSeen() {
        guard let newest = alerts.first?.id, newest > lastSeen else { return }
        lastSeen = newest
        UserDefaults.standard.set(newest, forKey: "lastSeen")
    }
}

// MARK: - Views

struct SoundStyle {
    let symbol: String
    let color: Color

    static func of(_ sound: String?) -> SoundStyle {
        switch (sound ?? "").lowercased() {
        case "done": return SoundStyle(symbol: "checkmark.circle.fill", color: .green)
        case "error": return SoundStyle(symbol: "xmark.octagon.fill", color: .red)
        case "input": return SoundStyle(symbol: "questionmark.circle.fill", color: .blue)
        case "warning": return SoundStyle(symbol: "exclamationmark.triangle.fill", color: .orange)
        default: return SoundStyle(symbol: "bell.fill", color: .secondary)
        }
    }
}

func formatTime(_ time: Double) -> String {
    let date = Date(timeIntervalSince1970: time)
    let formatter = DateFormatter()
    formatter.timeStyle = .short
    if Calendar.current.isDateInToday(date) {
        formatter.dateStyle = .none
    } else if Calendar.current.isDateInYesterday(date) {
        return "Yesterday, " + { formatter.dateStyle = .none; return formatter.string(from: date) }()
    } else {
        formatter.dateStyle = .medium
    }
    return formatter.string(from: date)
}

func present(_ text: String?) -> String? {
    guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
    return text
}

struct AlertRow: View {
    let alert: AlertEntry
    let isNew: Bool
    let remove: () -> Void
    /// How far the row has been dragged sideways.
    @State private var dragOffset: CGFloat = 0
    private let dismissDistance: CGFloat = 110

    private var isLocal: Bool { alert.ip == "127.0.0.1" || alert.ip == "::1" }

    /// Where the alert came from: the machine, then the folder the agent was in.
    private var origin: [(symbol: String, text: String)] {
        var items: [(String, String)] = []
        let machine = present(alert.host) ?? (isLocal ? "This Mac" : nil)
        if let machine = machine {
            let address = isLocal ? "this Mac" : (present(alert.ip) ?? "")
            let suffix = address.isEmpty || machine == "This Mac" ? "" : " (\(address))"
            items.append(("desktopcomputer", machine + suffix))
        } else if let ip = present(alert.ip) {
            items.append(("network", ip))
        }
        if let dir = present(alert.dir) {
            items.append(("folder", (dir as NSString).abbreviatingWithTildeInPath))
        }
        return items
    }

    var body: some View {
        let style = SoundStyle.of(alert.sound)
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: style.symbol)
                .font(.system(size: 18))
                .foregroundColor(style.color)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(present(alert.from) ?? "Unnamed caller")
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(2)
                    if isNew {
                        Circle().fill(Color.accentColor).frame(width: 7, height: 7)
                    }
                    Spacer(minLength: 8)
                    Text(formatTime(alert.time))
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .fixedSize()
                    Button(action: remove) {
                        Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Remove this alert")
                    .accessibilityLabel("Remove this alert")
                }
                if let message = present(alert.message) {
                    Text(message).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                }
                if let details = present(alert.details) {
                    Text(details)
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if present(alert.message) == nil && present(alert.details) == nil {
                    Text("Played \u{201C}\(present(alert.sound) ?? "sound")\u{201D} with no message")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
                if alert.silenced == true {
                    Label("Arrived while paused \u{2014} no sound was played", systemImage: "speaker.slash")
                        .font(.system(size: 11))
                        .foregroundColor(.red)
                }
                ForEach(origin, id: \.text) { item in
                    Label(item.text, systemImage: item.symbol)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .textSelection(.enabled)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .offset(x: dragOffset)
        .opacity(1 - min(abs(dragOffset) / (dismissDistance * 2), 0.75))
        // Drag a row left or right to dismiss it; let go early and it springs back.
        .highPriorityGesture(
            DragGesture(minimumDistance: 15)
                .onChanged { drag in
                    if abs(drag.translation.width) > abs(drag.translation.height) {
                        dragOffset = drag.translation.width
                    }
                }
                .onEnded { _ in
                    if abs(dragOffset) > dismissDistance {
                        withAnimation(.easeOut(duration: 0.18)) {
                            dragOffset = dragOffset > 0 ? 600 : -600
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { remove() }
                    } else {
                        withAnimation(.spring()) { dragOffset = 0 }
                    }
                }
        )
    }
}

struct AlertList: View {
    @ObservedObject var store: Store
    var openSettings: () -> Void = {}
    var openTest: () -> Void = {}

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Alerts").font(.headline)
                if !store.alerts.isEmpty {
                    Text("\(store.alerts.count)").foregroundColor(.secondary)
                }
                Spacer()
                Button { store.togglePaused() } label: {
                    Image(systemName: store.paused ? "play.fill" : "pause.fill")
                        .foregroundColor(store.paused ? .green : .primary)
                }
                .help(store.paused ? "Resume sounds" : "Pause sounds (alerts are still collected)")
                .accessibilityLabel(store.paused ? "Resume sounds" : "Pause sounds")
                Button("Clear") { store.clear() }
                    .disabled(store.alerts.isEmpty)
                Button("Test", action: openTest)
                    .help("Send a test alert with your own arguments")
                Button(action: openSettings) { Image(systemName: "gearshape") }
                    .help("Settings")
                    .accessibilityLabel("Settings")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            Divider()
            if store.paused {
                Label("Sounds are paused. Alerts are still collected here. Press play to resume.", systemImage: "speaker.slash.fill")
                    .font(.system(size: 12))
                    .foregroundColor(.red)
                    .padding(8)
                Divider()
            }
            if !store.online {
                Label("Can\u{2019}t reach the Hey Human server", systemImage: "wifi.slash")
                    .font(.system(size: 12))
                    .foregroundColor(.orange)
                    .padding(8)
                Divider()
            }
            if store.alerts.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "bell.slash").font(.system(size: 26)).foregroundColor(.secondary)
                    Text("No alerts").foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(store.alerts) { alert in
                            AlertRow(alert: alert, isNew: alert.id > store.newAbove) { store.remove(alert) }
                            Divider()
                        }
                    }
                }
            }
        }
        .frame(width: 440, height: 480)
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let store: Store
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private var subscriptions = Set<AnyCancellable>()
    private var timer: Timer?
    private var settingsWindow: NSWindow?
    private var settingsModel: SettingsModel?
    private var testWindow: NSWindow?
    private var testModel: TestModel?
    private var setupWindow: NSWindow?
    private var setupModel: SetupModel?

    init(store: Store) {
        self.store = store
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        popover.behavior = .transient
        popover.delegate = self
        popover.contentViewController = NSHostingController(
            rootView: AlertList(store: store,
                                openSettings: { [weak self] in self?.openSettings() },
                                openTest: { [weak self] in self?.openTest() }))
        installMenu()

        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusItemClicked)
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        statusItem.button?.imagePosition = .imageLeading

        store.$alerts.combineLatest(store.$lastSeen, store.$paused, store.$online)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateIcon() }
            .store(in: &subscriptions)
        // Alerts arriving while the list is open count as seen.
        store.$alerts
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                if self?.popover.isShown == true { self?.store.markSeen() }
            }
            .store(in: &subscriptions)

        updateIcon()
        store.refresh()
        // Walk a new user through the setup check once, right after installing.
        if !UserDefaults.standard.bool(forKey: "setupShown") {
            UserDefaults.standard.set(true, forKey: "setupShown")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.openSetup() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            self?.store.refresh()
        }
    }

    private func updateIcon() {
        guard let button = statusItem.button else { return }
        let unread = store.unread
        // Green bell: sounds will play. Red crossed bell: paused, or the server is down.
        let silent = store.paused || !store.online
        let state = !store.online ? "server not running" : (store.paused ? "sounds paused" : "running")
        let label = "Hey Human, \(state)" + (unread > 0 ? ", \(unread) new alerts" : "")
        let color: NSColor = silent ? .systemRed : .systemGreen
        if let logo = logoImage(color: color, label: label) {
            button.image = logo
        } else {
            // The icon file is missing; fall back to a system bell.
            let tint = NSImage.SymbolConfiguration(paletteColors: [color])
            let image = NSImage(systemSymbolName: silent ? "bell.slash.fill" : "bell.fill",
                                accessibilityDescription: label)?.withSymbolConfiguration(tint)
            image?.isTemplate = false
            button.image = image
        }
        button.title = unread > 0 ? "\(unread)" : ""
    }

    /// Left click opens the alert list; right click (or Control-click) shows a menu.
    @objc private func statusItemClicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            showContextMenu()
        } else {
            togglePopover()
        }
    }

    private func showContextMenu() {
        popover.performClose(nil)
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector, enabled: Bool = true) {
            let item = menu.addItem(withTitle: title, action: enabled ? action : nil, keyEquivalent: "")
            item.target = self
        }
        menu.autoenablesItems = false
        add(store.paused ? "Resume Sounds" : "Pause Sounds", #selector(menuTogglePaused))
        add("Clear All Alerts", #selector(menuClear), enabled: !store.alerts.isEmpty)
        menu.items.last?.isEnabled = !store.alerts.isEmpty
        menu.addItem(.separator())
        add("Send Test\u{2026}", #selector(menuTest))
        add("Settings\u{2026}", #selector(menuSettings))
        add("Setup Check\u{2026}", #selector(menuSetup))
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Hey Human", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        // Attaching the menu only for this click keeps left click free for the list.
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    /// The Hey Human speech bubble from assets/menubar-icon.svg, filled with `color`.
    private func logoImage(color: NSColor, label: String) -> NSImage? {
        let file = URL(fileURLWithPath: store.configPath).deletingLastPathComponent()
            .appendingPathComponent("assets/menubar-icon.svg")
        guard let shape = NSImage(contentsOf: file), shape.isValid else { return nil }
        let image = NSImage(size: NSSize(width: 22, height: 22), flipped: false) { rect in
            shape.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        image.isTemplate = false
        image.accessibilityDescription = label
        return image
    }

    @objc private func menuTogglePaused() { store.togglePaused() }
    @objc private func menuClear() { store.clear() }
    @objc private func menuTest() { openTest() }
    @objc private func menuSettings() { openSettings() }
    @objc private func menuSetup() { openSetup() }

    private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            store.listOpened()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func makeWindow<Content: View>(_ title: String, _ content: Content) -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: content))
        window.title = title
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }

    private func present(_ window: NSWindow?) {
        popover.performClose(nil)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func openSettings() {
        if settingsWindow == nil {
            let model = SettingsModel(configPath: store.configPath)
            settingsWindow = makeWindow("Hey Human Settings", SettingsView(
                model: model, openSetup: { [weak self] in self?.openSetup() }))
            settingsModel = model
        } else if settingsModel?.isDirty == false {
            settingsModel?.load()  // pick up edits made to config.json by hand
        }
        present(settingsWindow)
    }

    private func openSetup() {
        if setupWindow == nil {
            let model = SetupModel(configPath: store.configPath)
            setupWindow = makeWindow("Hey Human Setup Check", SetupView(model: model))
            setupModel = model
        } else {
            setupModel?.refresh()
        }
        present(setupWindow)
    }

    private func openTest() {
        if testWindow == nil {
            let model = TestModel(configPath: store.configPath)
            testWindow = makeWindow("Hey Human Test", TestView(model: model))
            testModel = model
        } else {
            testModel?.loadSounds()  // pick up sounds added in Settings
        }
        present(testWindow)
    }

    /// A menu bar app has no visible menus, but text fields still need an Edit
    /// menu for copy and paste shortcuts to work.
    private func installMenu() {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let item = NSMenuItem()
        item.submenu = edit
        let menu = NSMenu()
        menu.addItem(item)
        NSApp.mainMenu = menu
    }

    func popoverDidClose(_ notification: Notification) {
        store.newAbove = Int.max
    }
}

@main
enum Main {
    static func main() {
        let args = CommandLine.arguments
        let configPath = args.count > 1 ? args[1] : "config.json"
        let app = NSApplication.shared
        let delegate = AppDelegate(store: Store(configPath: configPath))
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
