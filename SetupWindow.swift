// Hey Human setup check: looks at the few things macOS controls that can stop
// Hey Human from working, says what it found, and opens the right page of
// System Settings to fix each one.

import AppKit
import SwiftUI

struct SetupCheck: Identifiable {
    enum Status { case ok, attention, info }
    let id: String
    let title: String
    let status: Status
    let detail: String
    var actionTitle: String?
    var action: (() -> Void)?
}

final class SetupModel: ObservableObject {
    @Published private(set) var checks: [SetupCheck] = []
    @Published private(set) var checking = false

    let configPath: String
    private let folder: URL
    private static let labels = ["com.heyhuman.server", "com.heyhuman.menubar"]

    init(configPath: String) {
        self.configPath = configPath
        folder = URL(fileURLWithPath: configPath).deletingLastPathComponent()
        refresh()
    }

    func refresh() {
        checking = true
        DispatchQueue.global(qos: .userInitiated).async {
            let results = [self.serverCheck(), self.backgroundCheck(), self.networkCheck(), self.soundCheck()]
            DispatchQueue.main.async {
                self.checks = results
                self.checking = false
            }
        }
    }

    private func config() -> [String: Any] {
        guard let bytes = FileManager.default.contents(atPath: configPath),
              let json = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any] else { return [:] }
        return json
    }

    private func openSettings(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:" + pane) {
            NSWorkspace.shared.open(url)
        }
    }

    private func refreshSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.refresh() }
    }

    // MARK: Checks

    private func serverCheck() -> SetupCheck {
        let url = serverURL(configPath: configPath, path: "/health")
        var running = false
        let done = DispatchSemaphore(value: 0)
        var request = URLRequest(url: url)
        request.timeoutInterval = 3
        URLSession.shared.dataTask(with: request) { _, response, _ in
            running = (response as? HTTPURLResponse)?.statusCode == 200
            done.signal()
        }.resume()
        done.wait()
        if running {
            return SetupCheck(id: "server", title: "The server is running", status: .ok,
                              detail: "Listening on port \(url.port ?? 7777).")
        }
        return SetupCheck(
            id: "server", title: "The server is not running", status: .attention,
            detail: "Agents can\u{2019}t reach Hey Human right now. Restarting usually fixes it; if not, run install.sh again.",
            actionTitle: "Restart Server",
            action: {
                DispatchQueue.global().async {
                    SettingsModel.run("/bin/launchctl", ["kickstart", "-k", "gui/\(getuid())/\(Self.labels[0])"])
                }
                self.refreshSoon()
            })
    }

    private func backgroundCheck() -> SetupCheck {
        let agents = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents")
        let installed = Self.labels.allSatisfy {
            FileManager.default.fileExists(atPath: agents.appendingPathComponent($0 + ".plist").path)
        }
        let listing = SettingsModel.run("/bin/launchctl", ["print-disabled", "gui/\(getuid())"]) ?? ""
        let switchedOff = Self.labels.contains { label in
            listing.contains("\"\(label)\" => disabled") || listing.contains("\"\(label)\" => true")
        }
        let open = { self.openSettings("com.apple.LoginItems-Settings.extension") }
        if !installed {
            return SetupCheck(id: "background", title: "Not set to start at login", status: .attention,
                              detail: "Run install.sh in the Hey Human folder to start it automatically at every login.")
        }
        if switchedOff {
            return SetupCheck(
                id: "background", title: "Running in the background is switched off", status: .attention,
                detail: "In Login Items, under \u{201C}Allow in the Background\u{201D}, switch the Hey Human items back on. They may be listed as python3 and heyhuman-menubar.",
                actionTitle: "Open Login Items", action: open)
        }
        return SetupCheck(
            id: "background", title: "Starts at login and runs in the background", status: .ok,
            detail: "macOS lists it in Login Items under \u{201C}Allow in the Background\u{201D}, possibly as python3 and heyhuman-menubar. Leave those switched on.",
            actionTitle: "Open Login Items", action: open)
    }

    private func networkCheck() -> SetupCheck {
        let settings = config()
        if (settings["host"] as? String) == "127.0.0.1" {
            return SetupCheck(id: "network", title: "Other computers are not allowed", status: .info,
                              detail: "Only agents on this Mac can send alerts. You can change this in Settings.")
        }
        let name = (SettingsModel.run("/usr/sbin/scutil", ["--get", "LocalHostName"]) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let port = (settings["port"] as? NSNumber)?.intValue ?? 7777
        let address = "http://\(name.isEmpty ? "your-mac" : name).local:\(port)"
        let firewall = SettingsModel.run("/usr/libexec/ApplicationFirewall/socketfilterfw", ["--getglobalstate"]) ?? ""
        if firewall.contains("State = 0") || firewall.lowercased().contains("disabled") {
            return SetupCheck(id: "network", title: "Other computers can connect", status: .ok,
                              detail: "The macOS firewall is off. Agents on your network reach this Mac at \(address) with the token.")
        }
        return SetupCheck(
            id: "network", title: "The firewall may block other computers", status: .attention,
            detail: "The macOS firewall is on. When macOS asks whether Python may accept incoming connections, choose Allow. If agents on other computers can\u{2019}t reach \(address), open Firewall, choose Options, and set Python to \u{201C}Allow incoming connections\u{201D}. Agents on this Mac are not affected.",
            actionTitle: "Open Firewall Settings",
            action: { self.openSettings("com.apple.Network-Settings.extension?Firewall") })
    }

    private func soundCheck() -> SetupCheck {
        let open = { self.openSettings("com.apple.Sound-Settings.extension") }
        if FileManager.default.fileExists(atPath: folder.appendingPathComponent("paused").path) {
            return SetupCheck(id: "sound", title: "Sounds are paused", status: .attention,
                              detail: "Alerts are being collected silently. Click the Hey Human icon and press the play button.")
        }
        let volume = SettingsModel.run("/usr/bin/osascript", ["-e", "get volume settings"]) ?? ""
        let level = volume.range(of: #"output volume:(\d+)"#, options: .regularExpression)
            .flatMap { Int(volume[$0].dropFirst("output volume:".count)) }
        if volume.contains("output muted:true") || level == 0 {
            return SetupCheck(id: "sound", title: "Your Mac is muted", status: .attention,
                              detail: "Alerts will arrive but you won\u{2019}t hear them until you turn the volume up.",
                              actionTitle: "Open Sound Settings", action: open)
        }
        let levelText = level.map { " Output volume is \($0)%." } ?? ""
        return SetupCheck(id: "sound", title: "Sound is on", status: .ok,
                          detail: "Alerts play through your Mac\u{2019}s current output." + levelText,
                          actionTitle: "Open Sound Settings", action: open)
    }
}

struct SetupView: View {
    @ObservedObject var model: SetupModel

    private func icon(_ status: SetupCheck.Status) -> some View {
        switch status {
        case .ok: return Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
        case .attention: return Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.orange)
        case .info: return Image(systemName: "info.circle.fill").foregroundColor(.secondary)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Hey Human needs very little from macOS. These are the things that can stop it working, and how each one looks right now.")
                .fixedSize(horizontal: false, vertical: true)
            ForEach(model.checks) { check in
                GroupBox {
                    HStack(alignment: .top, spacing: 10) {
                        icon(check.status).font(.system(size: 18)).frame(width: 22)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(check.title).font(.system(size: 13, weight: .semibold))
                            Text(check.detail)
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                        Spacer(minLength: 8)
                        if let title = check.actionTitle, let action = check.action {
                            Button(title, action: action).fixedSize()
                        }
                    }
                    .padding(6)
                }
            }
            Text("Hey Human does not need Accessibility, Screen Recording, Full Disk Access or any other privacy permission, and it never asks for them.")
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                if model.checking { ProgressView().controlSize(.small) }
                Button("Check Again") { model.refresh() }
                    .disabled(model.checking)
            }
        }
        .padding(20)
        .frame(width: 620)
    }
}
