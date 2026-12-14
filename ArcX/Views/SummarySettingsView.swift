import SwiftUI

/// Settings › Summaries: where Summarise This Page runs. On this Mac unless you turn the cloud on.
struct SummarySettingsView: View {
    @EnvironmentObject private var state: BrowserState

    var body: some View {
        SummaryPane(settings: state.summarizer.settings, keyStore: state.summarizer.keyStore)
    }
}

private struct SummaryPane: View {
    @ObservedObject var settings: SummarySettings
    let keyStore: SummaryKeyStore

    @State private var keyDraft = ""
    @State private var hasKey = false
    @State private var keyMessage: String?
    @State private var testResult: String?
    @State private var testing = false

    var body: some View {
        Form {
            Section {
                Picker("Summarise with", selection: $settings.provider) {
                    ForEach(SummarySettings.Provider.allCases) { provider in
                        Text(provider.label).tag(provider)
                    }
                }
                .accessibilityIdentifier("summary-provider")
            } footer: {
                Text(routeText)
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Ollama") {
                TextField("Ollama address", text: $settings.ollamaURL, prompt: Text(OllamaProvider.defaultURL))
                TextField("Model", text: $settings.ollamaModel, prompt: Text("Automatic (first Llama model)"))
                if let remote = remoteOllamaHost {
                    Label {
                        Text(verbatim: "This address is another computer (\(remote)), not this Mac. The text, title and address of each page you summarise are sent to it\(settings.ollamaBaseURL.scheme == "http" ? ", unencrypted" : "").")
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                    .font(.caption)
                    .accessibilityIdentifier("summary-remote-warning")
                }
                Text("Install Ollama from ollama.com, then run “ollama pull llama3.2” in Terminal. The page text is sent only to this address.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Toggle("Allow summaries in the cloud", isOn: $settings.cloudEnabled)
                    .accessibilityIdentifier("summary-cloud-toggle")
                TextField("Model", text: $settings.anthropicModel, prompt: Text(AnthropicProvider.defaultModel))
                    .disabled(!settings.cloudEnabled)
                if hasKey {
                    HStack {
                        Text("An API key is saved in your Keychain.")
                        Spacer()
                        Button("Remove Key") {
                            keyStore.deleteKey()
                            refreshKey()
                            keyMessage = "Key removed"
                        }
                    }
                } else {
                    HStack {
                        SecureField("API key", text: $keyDraft)
                            .accessibilityIdentifier("summary-api-key")
                        Button("Save Key") { saveKey() }
                            .disabled(keyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                if let keyMessage {
                    Text(keyMessage).font(.caption).foregroundStyle(.secondary)
                }
            } header: {
                Text("Anthropic (cloud)")
            } footer: {
                Text("When this is on and Anthropic is chosen above, the text of the page you summarise, its title and its address are sent to Anthropic. Private tabs too, if you summarise them. Nothing is sent until you ask for a summary.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                HStack {
                    Button(testing ? "Testing…" : "Test Connection") { test() }
                        .disabled(testing)
                    if let testResult {
                        Text(verbatim: testResult)
                            .font(.caption).foregroundStyle(.secondary)
                            .lineLimit(3)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { refreshKey() }
    }

    private var routeText: String {
        switch settings.route(hasKey: hasKey) {
        case .local:
            if let remote = remoteOllamaHost {
                return "Summaries are made by Ollama on \(remote). The page text is sent to that computer."
            }
            return "Summaries run on this Mac. Nothing leaves it."
        case .cloud:
            return "Summaries are made by Anthropic. The page text is sent to them."
        case .cloudKeyMissing:
            return "Save an Anthropic API key below to use the cloud."
        }
    }

    /// The Ollama host when it is not this Mac's own address; nil for the default loopback one.
    private var remoteOllamaHost: String? {
        let url = settings.ollamaBaseURL
        return OllamaProvider.isLoopback(url) ? nil : (url.host() ?? url.absoluteString)
    }

    private func refreshKey() {
        hasKey = keyStore.readKey() != nil
    }

    private func saveKey() {
        let key = keyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        do {
            try keyStore.saveKey(key)
            keyDraft = ""
            keyMessage = "Key saved in your Keychain"
        } catch {
            keyMessage = "Couldn't save the key: \(error.localizedDescription)"
        }
        refreshKey()
    }

    private func test() {
        testing = true
        testResult = nil
        let route = settings.route(hasKey: hasKey)
        let ollama = OllamaProvider(baseURL: settings.ollamaBaseURL, modelSetting: settings.ollamaModel)
        let key = keyStore.readKey()
        let model = settings.anthropicModel
        Task { @MainActor in
            defer { testing = false }
            do {
                switch route {
                case .local:
                    let models = try await ollama.installedModels()
                    if models.isEmpty {
                        testResult = "Ollama is running, but no models are installed."
                    } else {
                        testResult = "Connected. Models: " + models.prefix(4).joined(separator: ", ")
                    }
                case .cloud:
                    guard let key else { testResult = SummaryError.cloudKeyMissing.message; return }
                    try await AnthropicProvider(apiKey: key, modelSetting: model).testConnection()
                    testResult = "Connected to Anthropic. The key works."
                case .cloudKeyMissing:
                    testResult = SummaryError.cloudKeyMissing.message
                }
            } catch let error as SummaryError {
                testResult = error.message
            } catch {
                testResult = error.localizedDescription
            }
        }
    }
}
