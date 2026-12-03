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
        }
        .formStyle(.grouped)
    }

    private func add() {
        invalid = !focus.addDomain(newDomain) && SiteRules.normalize(newDomain) == nil
        if SiteRules.normalize(newDomain) != nil { newDomain = "" }
    }
}
