// Hey Human settings window: edit the named sounds agents can ask for, the
// voice, and the connection settings. Everything is stored in config.json,
// which the server re-reads on every request.

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct SoundSetting: Identifiable, Equatable {
    let id = UUID()
    var name: String
    /// Absolute path, or a path relative to the Hey Human folder.
    var file: String
    var volume: Double = 1
    var repeatCount: Int = 1
}

struct SettingsData: Equatable {
    var sounds: [SoundSetting] = []
    var defaultSound = "done"
    var voice = ""
    var port = "7777"
    var allowRemote = true
    var token = ""
}

struct FileChoice: Identifiable, Hashable {
    let label: String
    let path: String
    var id: String { path }
}

final class SettingsModel: ObservableObject {
    @Published var data = SettingsData()
    @Published private(set) var saved = SettingsData()
    @Published var message: String?
    @Published var messageIsError = false
    @Published private(set) var systemChoices: [FileChoice] = []
    @Published private(set) var customChoices: [FileChoice] = []
    @Published private(set) var voices: [String] = []
    @Published private(set) var push = PushStatus()

    let configPath: String
    private let folder: URL
    private var raw: [String: Any] = [:]
    private static let systemSounds = URL(fileURLWithPath: "/System/Library/Sounds")
    private static let audioExtensions: Set<String> =
        ["aiff", "aif", "wav", "mp3", "m4a", "caf", "flac", "aac"]

    init(configPath: String) {
        self.configPath = configPath
        folder = URL(fileURLWithPath: configPath).deletingLastPathComponent()
        load()
        loadVoices()
    }

    var isDirty: Bool { data != saved }

    // MARK: Loading

    func load() {
        raw = [:]
        if let bytes = FileManager.default.contents(atPath: configPath),
           let json = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any] {
            raw = json
        }
        var loaded = SettingsData()
        let specs = raw["sounds"] as? [String: Any] ?? [:]
        let builtIn = ["done", "error", "input", "warning"]
        let names = specs.keys.sorted {
            let a = builtIn.firstIndex(of: $0) ?? builtIn.count
            let b = builtIn.firstIndex(of: $1) ?? builtIn.count
            return a == b ? $0 < $1 : a < b
        }
        for name in names {
            if let file = specs[name] as? String {
                loaded.sounds.append(SoundSetting(name: name, file: file))
            } else if let spec = specs[name] as? [String: Any], let file = spec["file"] as? String {
                loaded.sounds.append(SoundSetting(
                    name: name, file: file,
                    volume: min(2, max(0, (spec["volume"] as? NSNumber)?.doubleValue ?? 1)),
                    repeatCount: min(10, max(1, (spec["repeat"] as? NSNumber)?.intValue ?? 1))))
            }
        }
        loaded.defaultSound = raw["default_sound"] as? String ?? "done"
        loaded.voice = raw["voice"] as? String ?? ""
        loaded.port = String((raw["port"] as? NSNumber)?.intValue ?? 7777)
        loaded.allowRemote = (raw["host"] as? String ?? "0.0.0.0") != "127.0.0.1"
        loaded.token = raw["token"] as? String ?? ""
        data = loaded
        saved = loaded
        message = nil
        loadFileChoices()
        loadPush()
    }

    private func audioFiles(in directory: URL) -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { Self.audioExtensions.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent.lowercased() < $1.lastPathComponent.lowercased() }
    }

    private func loadFileChoices() {
        systemChoices = audioFiles(in: Self.systemSounds).map {
            FileChoice(label: $0.deletingPathExtension().lastPathComponent, path: $0.path)
        }
        customChoices = audioFiles(in: folder.appendingPathComponent("sounds")).map {
            FileChoice(label: $0.lastPathComponent, path: "sounds/" + $0.lastPathComponent)
        }
    }

    private func loadVoices() {
        DispatchQueue.global(qos: .utility).async {
            let names = Self.systemVoices()
            DispatchQueue.main.async { self.voices = names }
        }
    }

    /// Names of the voices installed on this Mac. Slow; call off the main thread.
    static func systemVoices() -> [String] {
        let output = run("/usr/bin/say", ["-v", "?"]) ?? ""
        // Each line: "<voice name>   <locale>   # <sample sentence>"
        let pattern = try! NSRegularExpression(pattern: #"^(.+?)\s+[a-z]{2,3}[_-][A-Za-z0-9_-]+\s+#"#)
        return output.split(separator: "\n").compactMap { line in
            let text = String(line)
            guard let match = pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let range = Range(match.range(at: 1), in: text) else { return nil }
            return String(text[range])
        }
    }

    // MARK: Sounds

    func label(for file: String) -> String {
        (systemChoices + customChoices).first { $0.path == file }?.label
            ?? (file as NSString).lastPathComponent
    }

    private func resolved(_ file: String) -> String {
        let expanded = (file as NSString).expandingTildeInPath
        return expanded.hasPrefix("/") ? expanded : folder.appendingPathComponent(expanded).path
    }

    func fileExists(_ file: String) -> Bool {
        FileManager.default.fileExists(atPath: resolved(file))
    }

    func addSound() {
        var name = "new-sound"
        var counter = 2
        while data.sounds.contains(where: { $0.name == name }) {
            name = "new-sound-\(counter)"
            counter += 1
        }
        data.sounds.append(SoundSetting(name: name, file: Self.systemSounds.appendingPathComponent("Ping.aiff").path))
    }

    func remove(_ sound: SoundSetting) {
        data.sounds.removeAll { $0.id == sound.id }
    }

    /// Plays the sound once, directly, so it can be tried before saving and while paused.
    func preview(_ sound: SoundSetting) {
        let path = resolved(sound.file)
        DispatchQueue.global(qos: .userInitiated).async {
            _ = Self.run("/usr/bin/afplay", ["-v", String(sound.volume), path])
        }
    }

    /// Lets you pick any audio file and copies it into the sounds folder, where
    /// the server can always read it.
    func chooseFile(for id: UUID) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = false
        panel.message = "Choose an audio file. It will be copied into Hey Human\u{2019}s sounds folder."
        guard panel.runModal() == .OK, let source = panel.url else { return }
        let soundsFolder = folder.appendingPathComponent("sounds")
        let target = soundsFolder.appendingPathComponent(source.lastPathComponent)
        do {
            try FileManager.default.createDirectory(at: soundsFolder, withIntermediateDirectories: true)
            if source.standardizedFileURL != target.standardizedFileURL {
                if FileManager.default.fileExists(atPath: target.path) {
                    try FileManager.default.removeItem(at: target)
                }
                try FileManager.default.copyItem(at: source, to: target)
            }
        } catch {
            show("Couldn\u{2019}t copy that file: \(error.localizedDescription)", isError: true)
            return
        }
        loadFileChoices()
        if let index = data.sounds.firstIndex(where: { $0.id == id }) {
            data.sounds[index].file = "sounds/" + source.lastPathComponent
        }
    }

    // MARK: Voice and token

    func testVoice() {
        let voice = data.voice
        DispatchQueue.global(qos: .userInitiated).async {
            let arguments = (voice.isEmpty ? [] : ["-v", voice]) + ["Hey human, this is how I sound."]
            _ = Self.run("/usr/bin/say", arguments)
        }
    }

    func regenerateToken() {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789")
        var generator = SystemRandomNumberGenerator()
        data.token = String((0..<24).map { _ in alphabet.randomElement(using: &generator)! })
    }

    func copyToken() {
        copy(data.token)
        show("Token copied.")
    }

    func copyInstructions(local: Bool) {
        let script = folder.appendingPathComponent("agent-instructions.sh").path
        guard let text = Self.run("/bin/bash", [script] + (local ? ["local"] : [])), !text.isEmpty else {
            show("Couldn\u{2019}t produce the agent instructions.", isError: true)
            return
        }
        copy(text)
        show("Agent instructions copied. Paste them into your agent\u{2019}s instructions.")
    }

    // MARK: Phone alerts

    struct PushStatus: Codable {
        var configured = false
        var project = ""
        var pairing_code = ""
        var last_error = ""
        var error: String?
    }

    private func callPush(_ path: String, post: Bool, then: @escaping (PushStatus?) -> Void) {
        var request = URLRequest(url: serverURL(configPath: configPath, path: path))
        request.httpMethod = post ? "POST" : "GET"
        request.timeoutInterval = 25
        URLSession.shared.dataTask(with: request) { data, _, _ in
            let status = data.flatMap { try? JSONDecoder().decode(PushStatus.self, from: $0) }
            DispatchQueue.main.async { then(status) }
        }.resume()
    }

    func loadPush() {
        callPush("/push", post: false) { status in
            if let status = status { self.push = status }
        }
    }

    /// Takes the service account key downloaded from Firebase and keeps a
    /// private copy next to the server, which is all it needs to send pushes.
    func choosePushKey() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.message = "Choose the service account key (.json) you downloaded from Firebase."
        guard panel.runModal() == .OK, let source = panel.url else { return }
        guard let bytes = try? Data(contentsOf: source),
              let json = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              json["private_key"] is String, json["client_email"] is String, json["project_id"] is String else {
            return show("That file is not a Firebase service account key. Download it from Firebase \u{2192} Project settings \u{2192} Service accounts.", isError: true)
        }
        let target = folder.appendingPathComponent("firebase-service-account.json")
        do {
            try bytes.write(to: target, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
        } catch {
            return show("Couldn\u{2019}t save the key: \(error.localizedDescription)", isError: true)
        }
        show("Key saved. Phone alerts are on.")
        loadPush()
    }

    func removePushKey() {
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("firebase-service-account.json"))
        show("Key removed. Phone alerts are off.")
        loadPush()
    }

    func sendTestPush() {
        show("Sending a test push\u{2026}")
        callPush("/push/test", post: true) { status in
            if let problem = status?.error {
                self.show("The test push failed: \(problem)", isError: true)
            } else if status == nil {
                self.show("Couldn\u{2019}t reach the Hey Human server.", isError: true)
            } else {
                self.show("Test push sent. It should reach paired phones within a few seconds.")
            }
        }
    }

    func copyPairingCode() {
        copy(push.pairing_code)
        show("Pairing code copied.")
    }

    // MARK: Saving

    func save() {
        var cleaned = data
        var seen = Set<String>()
        for index in cleaned.sounds.indices {
            let name = cleaned.sounds[index].name
                .trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: " ", with: "-")
            if name.isEmpty {
                return show("Every sound needs a name.", isError: true)
            }
            if name.range(of: "^[a-z0-9._-]+$", options: .regularExpression) == nil {
                return show("\u{201C}\(name)\u{201D}: names can use letters, numbers, dashes, dots and underscores.", isError: true)
            }
            if !seen.insert(name).inserted {
                return show("Two sounds are both named \u{201C}\(name)\u{201D}.", isError: true)
            }
            cleaned.sounds[index].name = name
        }
        guard let port = Int(cleaned.port.trimmingCharacters(in: .whitespaces)), (1024...65535).contains(port) else {
            return show("The port must be a number from 1024 to 65535.", isError: true)
        }
        cleaned.port = String(port)
        cleaned.token = cleaned.token.trimmingCharacters(in: .whitespaces)
        if cleaned.allowRemote && cleaned.token.isEmpty {
            return show("Other computers need a token. Generate one, or turn off access from other computers.", isError: true)
        }

        var sounds: [String: Any] = [:]
        for sound in cleaned.sounds {
            if sound.volume == 1 && sound.repeatCount == 1 {
                sounds[sound.name] = sound.file
            } else {
                sounds[sound.name] = [
                    "file": sound.file,
                    "volume": (sound.volume * 100).rounded() / 100,
                    "repeat": sound.repeatCount,
                ] as [String: Any]
            }
        }
        let oldHost = raw["host"] as? String ?? "0.0.0.0"
        let newHost = cleaned.allowRemote ? (oldHost == "127.0.0.1" ? "0.0.0.0" : oldHost) : "127.0.0.1"
        let needsRestart = cleaned.port != saved.port || newHost != oldHost
        raw["sounds"] = sounds
        raw["default_sound"] = cleaned.defaultSound
        raw["voice"] = cleaned.voice
        raw["port"] = port
        raw["host"] = newHost
        raw["token"] = cleaned.token

        do {
            let bytes = try JSONSerialization.data(withJSONObject: raw, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            try bytes.write(to: URL(fileURLWithPath: configPath), options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: configPath)
        } catch {
            return show("Couldn\u{2019}t save: \(error.localizedDescription)", isError: true)
        }
        data = cleaned
        saved = cleaned
        if needsRestart {
            // The server only reads its port and host when it starts.
            DispatchQueue.global().async {
                _ = Self.run("/bin/launchctl", ["kickstart", "-k", "gui/\(getuid())/com.heyhuman.server"])
            }
        }
        show(needsRestart ? "Saved. The server restarted with the new connection settings; give your agents fresh instructions."
                          : "Saved.", isError: false)
    }

    // MARK: Helpers

    private func show(_ text: String, isError: Bool = false) {
        message = text
        messageIsError = isError
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    @discardableResult
    static func run(_ tool: String, _ arguments: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(data: output, encoding: .utf8)
    }
}

// MARK: - Views

private enum Column {
    static let name: CGFloat = 130
    static let audio: CGFloat = 170
    static let volume: CGFloat = 100
    static let repeats: CGFloat = 84
}

struct SoundRow: View {
    @Binding var sound: SoundSetting
    @ObservedObject var model: SettingsModel

    var body: some View {
        HStack(spacing: 10) {
            TextField("name", text: $sound.name)
                .textFieldStyle(.roundedBorder)
                .frame(width: Column.name)
            Menu {
                Section("System sounds") {
                    ForEach(model.systemChoices) { choice in
                        Button(choice.label) { sound.file = choice.path }
                    }
                }
                if !model.customChoices.isEmpty {
                    Section("Your sounds") {
                        ForEach(model.customChoices) { choice in
                            Button(choice.label) { sound.file = choice.path }
                        }
                    }
                }
                Divider()
                Button("Choose File\u{2026}") { model.chooseFile(for: sound.id) }
            } label: {
                Text(model.label(for: sound.file))
                    .foregroundColor(model.fileExists(sound.file) ? .primary : .red)
            }
            .frame(width: Column.audio)
            .help(model.fileExists(sound.file) ? sound.file : "This file is missing: \(sound.file)")
            Slider(value: $sound.volume, in: 0...2)
                .frame(width: Column.volume)
                .help("Volume: \(Int((sound.volume * 100).rounded()))%")
            Stepper("\(sound.repeatCount)\u{00D7}", value: $sound.repeatCount, in: 1...10)
                .frame(width: Column.repeats, alignment: .leading)
            Button { model.preview(sound) } label: { Image(systemName: "play.fill") }
                .help("Play this sound once")
            Button { model.remove(sound) } label: { Image(systemName: "trash") }
                .help("Remove this sound")
        }
    }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    var openSetup: () -> Void = {}

    private var soundNames: [String] {
        var names = model.data.sounds.map { $0.name }
        if !names.contains(model.data.defaultSound) { names.append(model.data.defaultSound) }
        return names
    }

    /// Errors stay until the next save; "Saved." gives way to the unsaved notice.
    private var statusText: String {
        if model.messageIsError, let message = model.message { return message }
        if model.isDirty { return "You have unsaved changes." }
        return model.message ?? " "
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            GroupBox(label: Text("Sounds").font(.headline)) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("The name is what an agent sends to play that sound, as in /play/done or sound=done.")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                    HStack(spacing: 10) {
                        Text("Name").frame(width: Column.name, alignment: .leading)
                        Text("Audio").frame(width: Column.audio, alignment: .leading)
                        Text("Volume").frame(width: Column.volume, alignment: .leading)
                        Text("Repeat").frame(width: Column.repeats, alignment: .leading)
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.secondary)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach($model.data.sounds) { $sound in
                                SoundRow(sound: $sound, model: model)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .frame(height: 190)
                    HStack {
                        Button { model.addSound() } label: { Label("Add Sound", systemImage: "plus") }
                        Spacer()
                        Text("Default when an agent names no sound:")
                        Picker("", selection: $model.data.defaultSound) {
                            ForEach(soundNames, id: \.self) { Text($0).tag($0) }
                        }
                        .labelsHidden()
                        .frame(width: 130)
                    }
                }
                .padding(6)
            }

            GroupBox(label: Text("Voice").font(.headline)) {
                HStack {
                    Text("Spoken messages use:")
                    Picker("", selection: $model.data.voice) {
                        Text("System voice").tag("")
                        if !model.data.voice.isEmpty && !model.voices.contains(model.data.voice) {
                            Text(model.data.voice).tag(model.data.voice)
                        }
                        ForEach(model.voices, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden()
                    .frame(width: 240)
                    Button("Test") { model.testVoice() }
                    Spacer()
                }
                .padding(6)
            }

            GroupBox(label: Text("Connection").font(.headline)) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Port:")
                        TextField("7777", text: $model.data.port)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 70)
                        Toggle("Allow agents on other computers", isOn: $model.data.allowRemote)
                            .padding(.leading, 16)
                        Spacer()
                    }
                    HStack {
                        Text("Token:")
                        TextField("", text: $model.data.token)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12, design: .monospaced))
                            .disabled(!model.data.allowRemote)
                        Button("Copy") { model.copyToken() }
                        Button("New Token") { model.regenerateToken() }
                            .disabled(!model.data.allowRemote)
                    }
                    Text("Other computers must send this token. Agents on this Mac never need it.")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
                .padding(6)
            }

            GroupBox(label: Text("Phone Alerts").font(.headline)) {
                VStack(alignment: .leading, spacing: 10) {
                    if model.push.configured {
                        HStack {
                            Text("Pairing code:")
                            Text(model.push.pairing_code)
                                .font(.system(size: 15, weight: .semibold, design: .monospaced))
                                .textSelection(.enabled)
                            Button("Copy") { model.copyPairingCode() }
                            Spacer()
                            Button("Send Test Push") { model.sendTestPush() }
                            Button("Remove Key") { model.removePushKey() }
                        }
                        Text("Enter this code in the Hey Human app on your phone. Alerts are sent through your Firebase project \u{201C}\(model.push.project)\u{201D}.")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                        if !model.push.last_error.isEmpty {
                            Text("Last push failed: \(model.push.last_error)")
                                .font(.system(size: 11))
                                .foregroundColor(.red)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    } else {
                        HStack {
                            Text("Off. To get alerts on your phone, add a Firebase service account key.")
                            Spacer()
                            Button("Choose Key File\u{2026}") { model.choosePushKey() }
                        }
                        Text("The README\u{2019}s \u{201C}Phone app\u{201D} section walks through creating the free Firebase project and downloading the key.")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                }
                .padding(6)
            }

            HStack {
                Menu("Copy Agent Instructions") {
                    Button("For agents on other computers") { model.copyInstructions(local: false) }
                    Button("For agents on this Mac") { model.copyInstructions(local: true) }
                }
                .frame(width: 200)
                .disabled(model.isDirty)
                .help(model.isDirty ? "Save your changes first" : "Copies a ready-to-paste block for your agent")
                Button("Setup Check\u{2026}", action: openSetup)
                    .help("Check that macOS is letting Hey Human run, connect and play sound")
                Spacer()
                Button("Revert") { model.load() }
                    .disabled(!model.isDirty)
                Button("Save") { model.save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.isDirty)
            }
            Text(statusText)
                .font(.system(size: 12))
                .foregroundColor(model.messageIsError ? .red : .secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(width: 680)
    }
}
