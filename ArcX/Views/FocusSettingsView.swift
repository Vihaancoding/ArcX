import SwiftUI

/// Settings › Focus: start or end a session and choose what it affects.
struct FocusSettingsView: View {
    @EnvironmentObject private var state: BrowserState

    var body: some View {
        FocusPane(focus: state.focus)
    }
}

private struct FocusPane: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var focus: FocusMode
    @State private var newDomain = ""
    @State private var invalid = false

    var body: some View {
        Form {
            Section {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    if focus.isActive(at: context.date) {
                        let remaining = focus.remaining(at: context.date).map { "\(ScreenTimeStore.format($0)) left" } ?? "until you end it"
                        LabeledContent("Focus is on", value: remaining)
                    } else {
                        LabeledContent("Focus is off", value: "")
                    }
                }
                HStack {
                    if focus.isActive() {
                        Button("End Focus") { state.endFocus() }
                    } else {
                        Button("25 Minutes") { state.startFocus(minutes: 25) }
                        Button("50 Minutes") { state.startFocus(minutes: 50) }
                        Button("Until I Stop It") { state.startFocus(minutes: nil) }
                    }
                }
            } footer: {
                Text("Focus only affects ArcX. It does not turn on macOS Focus or change other apps.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("While Focus is on") {
                Toggle("Replace the sites below with a calm interruption page", isOn: $focus.blocksSites)
                Toggle("Hold back website notifications", isOn: $focus.silencesNotifications)
            }

            Section {
                if focus.blockedDomains.isEmpty {
                    Text("No sites yet.").foregroundStyle(.secondary)
                }
                ForEach(focus.blockedDomains, id: \.self) { domain in
                    HStack {
                        Text(domain)
                        Spacer()
                        Button { focus.removeDomain(domain) } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Remove \(domain)")
                    }
                }
                HStack {
                    TextField("Add a site, such as example.com", text: $newDomain)
                        .onSubmit(add)
                    Button("Add", action: add)
                        .disabled(newDomain.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if invalid {
                    Text("That doesn’t look like a website address.").font(.caption).foregroundStyle(.red)
                }
            } header: {
                Text("Sites to avoid")
            } footer: {
                Text("A site also covers its subdomains. On the interruption page you can allow a site for 10 minutes or end Focus. A session started with a timer ends by itself, even if you quit ArcX in between. It applies to every Space and Profile.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            GateSettingsSections()
        }
        .formStyle(.grouped)
    }

    private func add() {
        invalid = !focus.addDomain(newDomain) && SiteRules.normalize(newDomain) == nil
        if SiteRules.normalize(newDomain) != nil { newDomain = "" }
    }
}

/// Settings › Focus › Site gate.
private struct GateSettingsSections: View {
    @EnvironmentObject private var state: BrowserState

    var body: some View {
        GateSections(gate: state.gate)
    }
}

private struct GateSections: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var gate: SiteGate
    @State private var newDomain = ""
    @State private var invalid = false
    @State private var key = ""
    @State private var hasKey = GateKey.load() != nil

    var body: some View {
        Section {
            Toggle("Make these sites hard to open", isOn: $gate.enabled)
            Stepper("Wait: \(gate.waitSeconds / 60) min \(gate.waitSeconds % 60 == 0 ? "" : "\(gate.waitSeconds % 60) s")",
                    value: $gate.waitSeconds, in: 30...600, step: 30)
            Stepper("Stays open for up to \(gate.unlockMinutes) min", value: $gate.unlockMinutes, in: 5...120, step: 5)
            ForEach(gate.domains, id: \.self) { domain in
                LabeledContent(domain) {
                    HStack {
                        Toggle("Open in school hours", isOn: Binding(get: { gate.openDuringSchool.contains(domain) },
                                                                    set: { gate.setOpenDuringSchool(domain, $0) }))
                            .toggleStyle(.checkbox)
                        Button("Remove") { gate.removeDomain(domain) }
                    }
                }
            }
            HStack {
                TextField("Add a site, such as instagram.com", text: $newDomain).onSubmit(add)
                Button("Add", action: add).disabled(newDomain.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if invalid { Text("That doesn’t look like a website address.").font(.caption).foregroundStyle(.red) }
        } header: { Text("Site gate") } footer: {
            Text("A gated site shows a gate page. To get in: wait, finish a priority or task you wrote at least ten minutes ago, or give a reason the judge accepts. Unlocks last until the time above and reset when you quit ArcX. The page may load behind the gate screen.")
                .font(.caption).foregroundStyle(.secondary)
        }

        Section {
            HStack(spacing: 6) {
                ForEach([(2, "M"), (3, "T"), (4, "W"), (5, "T"), (6, "F"), (7, "S"), (1, "S")], id: \.0) { day, label in
                    Toggle(label, isOn: Binding(get: { gate.schoolDays.contains(day) },
                                                set: { if $0 { gate.schoolDays.insert(day) } else { gate.schoolDays.remove(day) } }))
                        .toggleStyle(.button)
                }
            }
            DatePicker("From", selection: minutesBinding($gate.schoolStart), displayedComponents: .hourAndMinute)
            DatePicker("Until", selection: minutesBinding($gate.schoolEnd), displayedComponents: .hourAndMinute)
        } header: { Text("School hours") } footer: {
            Text("Sites ticked “Open in school hours” are not gated on these days between these times (for example YouTube for lessons) and are gated the rest of the time. Hours that end before they start mean no hours.")
                .font(.caption).foregroundStyle(.secondary)
        }

        Section {
            Toggle("Use Llama on this Mac (Ollama)", isOn: $gate.useOllama)
                .onChange(of: gate.useOllama) {
                    if gate.useOllama {
                        gate.useAI = false
                        Task { await state.ollama.prepare(model: gate.ollamaModel) }
                    } else {
                        state.ollama.unload(model: gate.ollamaModel)
                    }
                }
            TextField("Llama model", text: $gate.ollamaModel).disabled(!gate.useOllama)
                .onSubmit { if gate.useOllama { Task { await state.ollama.prepare(model: gate.ollamaModel) } } }
            if gate.useOllama { OllamaStatusRow(manager: state.ollama, model: gate.ollamaModel) }
        } header: { Text("The judge") } footer: {
            Text("Runs locally and nothing leaves your Mac. Install Ollama once (`brew install ollama`) and start it once with `brew services start ollama`, so it runs at every login. ArcX downloads the model itself (about 5 GB, once) when you turn this on. The model loads only when needed and unloads after 90 seconds idle and when you quit ArcX; while answering it uses several CPU cores and about 6 GB of memory for a few seconds. For a lighter model try llama3.2:3b, for a sharper one a larger model. If Ollama isn't running, the built-in judge decides.")
                .font(.caption).foregroundStyle(.secondary)
        }

        Section {
            Toggle("Smart Tidy: also group tabs by topic", isOn: Binding(get: { state.briefing.aiTidy }, set: { state.briefing.aiTidy = $0 }))
        } header: { Text("Tidy") } footer: {
            Text("Uses the same model as the judge (Llama on this Mac if it is on, else the cloud AI if you set one up; with neither, Tidy works as before). It sends tab titles and site names, up to 40 tabs of the current Space, to that model: nothing leaves your Mac with Llama. It only reorders tabs and never closes any.")
                .font(.caption).foregroundStyle(.secondary)
        }

        Section {
            Toggle("Let a cloud AI judge reasons instead", isOn: $gate.useAI).disabled(!hasKey || gate.useOllama)
            TextField("Service address", text: $gate.apiBase)
            TextField("Model", text: $gate.apiModel)
            if hasKey {
                LabeledContent("API key", value: "Saved in your Keychain")
                Button("Remove Key") { GateKey.delete(); hasKey = false; gate.useAI = false }
            } else {
                SecureField("API key", text: $key)
                Button("Save Key") {
                    if GateKey.save(key.trimmingCharacters(in: .whitespacesAndNewlines)) { hasKey = true; key = "" }
                }
                .disabled(key.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            Button("Use Groq (free)") { gate.apiBase = ChatJudge.defaultBase; gate.apiModel = ChatJudge.defaultModel }
        } header: { Text("Cloud AI (optional)") } footer: {
            Text("By default a built-in judge decides, on this Mac, with rules and attitude. For a sharper one, get a free key at console.groq.com (no card needed), paste it here and turn this on. Then the site name and the reason you type (nothing else, no history) are sent to the service above, under its terms. Any OpenAI-style service works, such as OpenRouter, OpenAI, or Ollama at http://localhost:11434/v1 (no key needed there: enter any text as the key). If the service can't be reached, the built-in judge steps in. Model names change; if it stops working, check the service's model list.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func minutesBinding(_ minutes: Binding<Int>) -> Binding<Date> {
        Binding(get: { Calendar.current.date(bySettingHour: minutes.wrappedValue / 60, minute: minutes.wrappedValue % 60, second: 0, of: Date()) ?? Date() },
                set: { let parts = Calendar.current.dateComponents([.hour, .minute], from: $0); minutes.wrappedValue = (parts.hour ?? 0) * 60 + (parts.minute ?? 0) })
    }

    private func add() {
        invalid = !gate.addDomain(newDomain) && SiteRules.normalize(newDomain) == nil
        if SiteRules.normalize(newDomain) != nil { newDomain = "" }
    }
}


private struct OllamaStatusRow: View {
    @ObservedObject var manager: OllamaManager
    let model: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if case .pulling(let fraction, _) = manager.status {
                if let fraction { ProgressView(value: fraction) } else { ProgressView().controlSize(.small) }
            }
            HStack {
                Text(manager.statusLine).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Check") { Task { await manager.prepare(model: model) } }.controlSize(.small)
            }
        }
    }
}
