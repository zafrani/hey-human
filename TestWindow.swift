// Hey Human test window: fill in the same arguments an agent can send, fire
// the request at the local server, and see exactly what was sent and returned.

import AppKit
import SwiftUI

struct SoundList: Codable {
    let sounds: [String]
}

final class TestModel: ObservableObject {
    @Published var sound = "done"
    @Published var from = "Me: test window"
    @Published var message = "Hey human, this is a test"
    @Published var details = ""
    @Published var host = ""
    @Published var dir = ""
    @Published var overrideVolume = false
    @Published var volume = 1.0
    @Published var repeatCount = 0  // 0 = use the sound's own setting
    @Published var voice = ""       // "" = use the voice chosen in Settings
    @Published var rate = ""

    @Published private(set) var sounds: [String] = []
    @Published private(set) var voices: [String] = []
    @Published private(set) var result = ""
    @Published private(set) var resultIsError = false
    @Published private(set) var sending = false

    let configPath: String
    private let session: URLSession

    init(configPath: String) {
        self.configPath = configPath
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 5
        session = URLSession(configuration: cfg)
        DispatchQueue.global(qos: .utility).async {
            let names = SettingsModel.systemVoices()
            DispatchQueue.main.async { self.voices = names }
        }
        loadSounds()
    }

    /// Asks the server which sound names exist, so new ones from Settings show up.
    func loadSounds() {
        session.dataTask(with: serverURL(configPath: configPath, path: "/sounds")) { data, _, _ in
            guard let data = data, let list = try? JSONDecoder().decode(SoundList.self, from: data) else { return }
            DispatchQueue.main.async {
                self.sounds = list.sounds
                if !self.sound.isEmpty && !list.sounds.contains(self.sound) {
                    self.sound = list.sounds.first ?? ""
                }
            }
        }.resume()
    }

    /// The arguments that will be sent, in order. Empty optional ones are left out.
    var arguments: [(name: String, value: String)] {
        var items = [("sound", sound)]
        for (name, value) in [("from", from), ("message", message), ("details", details),
                              ("host", host), ("dir", dir), ("voice", voice),
                              ("rate", rate.trimmingCharacters(in: .whitespaces))] where !value.isEmpty {
            items.append((name, value))
        }
        if overrideVolume { items.append(("volume", String(format: "%.2f", volume))) }
        if repeatCount > 0 { items.append(("repeat", String(repeatCount))) }
        return items
    }

    private var endpoint: URL { serverURL(configPath: configPath, path: "/notify") }

    /// The same request as a command you can paste into Terminal.
    var curlCommand: String {
        func quote(_ text: String) -> String {
            "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
        }
        let base = "curl -G " + quote("http://localhost:\(endpoint.port ?? 7777)/notify")
        return ([base] + arguments.map { "--data-urlencode " + quote("\($0.name)=\($0.value)") })
            .joined(separator: " \\\n  ")
    }

    func copyCurl() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(curlCommand, forType: .string)
    }

    func send() {
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)!
        components.queryItems = arguments.map { URLQueryItem(name: $0.name, value: $0.value) }
        // URLComponents leaves "+" alone, but the server reads it as a space.
        components.percentEncodedQuery = components.percentEncodedQuery?
            .replacingOccurrences(of: "+", with: "%2B")
        sending = true
        session.dataTask(with: components.url!) { data, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode
            let body = data.flatMap { String(data: $0, encoding: .utf8) }?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            DispatchQueue.main.async {
                self.sending = false
                if let status = status {
                    self.resultIsError = status >= 400
                    self.result = "HTTP \(status)\n\(body)"
                } else {
                    self.resultIsError = true
                    self.result = "Couldn\u{2019}t reach the server: \(error?.localizedDescription ?? "unknown error")"
                }
            }
        }.resume()
    }
}

struct TestView: View {
    @ObservedObject var model: TestModel
    private let labelWidth: CGFloat = 80

    private func row<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label).frame(width: labelWidth, alignment: .trailing)
            content()
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.system(size: 11)).foregroundColor(.secondary)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            GroupBox(label: Text("What the agent sends").font(.headline)) {
                VStack(alignment: .leading, spacing: 9) {
                    row("Sound") {
                        Picker("", selection: $model.sound) {
                            Text("No sound").tag("")
                            ForEach(model.sounds, id: \.self) { Text($0).tag($0) }
                        }
                        .labelsHidden()
                        .frame(width: 200)
                        Spacer()
                    }
                    row("From") {
                        TextField("Who is calling, and for what task", text: $model.from)
                            .textFieldStyle(.roundedBorder)
                    }
                    row("Message") {
                        TextField("One sentence, spoken aloud. Leave empty for a chime only.", text: $model.message)
                            .textFieldStyle(.roundedBorder)
                    }
                    row("Details") {
                        TextField("Shown in the list, not spoken", text: $model.details)
                            .textFieldStyle(.roundedBorder)
                    }
                    row("Host") {
                        TextField("Computer name the agent reports", text: $model.host)
                            .textFieldStyle(.roundedBorder)
                    }
                    row("Folder") {
                        TextField("Working folder the agent reports", text: $model.dir)
                            .textFieldStyle(.roundedBorder)
                    }
                }
                .padding(6)
            }

            GroupBox(label: Text("Optional overrides").font(.headline)) {
                VStack(alignment: .leading, spacing: 9) {
                    row("Volume") {
                        Toggle("Override", isOn: $model.overrideVolume)
                        Slider(value: $model.volume, in: 0...2)
                            .frame(width: 160)
                            .disabled(!model.overrideVolume)
                        Text("\(Int((model.volume * 100).rounded()))%")
                            .foregroundColor(model.overrideVolume ? .primary : .secondary)
                        Spacer()
                    }
                    row("Repeat") {
                        Picker("", selection: $model.repeatCount) {
                            Text("Sound\u{2019}s own setting").tag(0)
                            ForEach(1...10, id: \.self) { Text("\($0)\u{00D7}").tag($0) }
                        }
                        .labelsHidden()
                        .frame(width: 200)
                        Spacer()
                    }
                    row("Voice") {
                        Picker("", selection: $model.voice) {
                            Text("Voice from Settings").tag("")
                            ForEach(model.voices, id: \.self) { Text($0).tag($0) }
                        }
                        .labelsHidden()
                        .frame(width: 200)
                        Text("Rate").padding(.leading, 12)
                        TextField("words/min", text: $model.rate)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 90)
                        Spacer()
                    }
                }
                .padding(6)
            }

            GroupBox(label: Text("Request").font(.headline)) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(model.curlCommand)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    hint("The same request as a Terminal command. From another computer, use this Mac\u{2019}s address and add the token.")
                }
                .padding(6)
            }

            HStack {
                Button("Copy Command") { model.copyCurl() }
                Spacer()
                if model.sending { ProgressView().controlSize(.small) }
                Button("Send Test") { model.send() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.sending)
            }

            GroupBox(label: Text("Response").font(.headline)) {
                ScrollView {
                    Text(model.result.isEmpty ? "Nothing sent yet." : model.result)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(model.resultIsError ? .red : (model.result.isEmpty ? .secondary : .primary))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(6)
                }
                .frame(height: 110)
            }
        }
        .padding(20)
        .frame(width: 600)
    }
}
