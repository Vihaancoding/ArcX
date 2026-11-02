import SwiftUI

/// The page shown instead of a gated site. Three ways through: wait, finish something you set
/// earlier, or convince the judge. Each opens the site for the unlock time, then it locks again.
struct GateView: View {
    @EnvironmentObject private var state: BrowserState
    let host: String
    @ObservedObject var tab: BrowserTab
    @ObservedObject var gate: SiteGate
    @ObservedObject var workspace: WorkspaceStore

    private enum Way: String, CaseIterable, Identifiable {
        case wait = "Wait it out", task = "Earn it", plead = "Plead your case"
        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .wait: return "hourglass"
            case .task: return "checkmark.circle"
            case .plead: return "bubble.left.and.text.bubble.right"
            }
        }
    }

    @State private var way: Way = .wait
    @State private var reason = ""
    @State private var verdict: GateVerdict?
    @State private var judging = false
    @State private var retryAt = Date.distantPast
    /// The text last sent, so pressing Submit again on the same words doesn't ask again.
    @State private var lastSubmitted = ""

    var body: some View {
        VStack(spacing: DS.Spacing.md) {
            Image(systemName: "lock.fill").font(.system(size: 30, weight: .light)).foregroundStyle(DS.Palette.textSecondary)
            Text("\(host)? Really?").font(.title2.weight(.semibold))
            Text("You put this on your own naughty list. Earn your way in.")
                .font(.callout).foregroundStyle(DS.Palette.textSecondary)

            Picker("", selection: $way) {
                ForEach(Way.allCases) { Label($0.rawValue, systemImage: $0.symbol).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 440)
            .accessibilityIdentifier("gate-way")

            Group {
                switch way {
                case .wait: waitPane
                case .task: taskPane
                case .plead: pleadPane
                }
            }
            .frame(maxWidth: 440, minHeight: 130, alignment: .top)

            Button("Close Tab") { state.closeTab(tab) }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("gate-close")
            Text("Opens \(host) for up to \(gate.unlockMinutes) minutes (the judge may give less). The page may load behind this screen.")
                .font(.caption).foregroundStyle(DS.Palette.textTertiary)
        }
        .padding(DS.Spacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DS.Palette.content)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("gate-screen")
    }

    private func open(minutes: Int? = nil) { gate.unlock(host: host, minutes: minutes) }

    // MARK: Wait

    private var waitPane: some View {
        VStack(spacing: DS.Spacing.sm) {
            if gate.waitRemaining(host: host) == nil {
                Text("Wait \(formatted(TimeInterval(gate.waitSeconds))) and it opens. No tricks, no shortcuts.")
                    .font(.callout).foregroundStyle(DS.Palette.textSecondary).multilineTextAlignment(.center)
                Button("Start the wait") { gate.startWait(host: host) }
                    .accessibilityIdentifier("gate-start-wait")
            } else {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let left = gate.waitRemaining(host: host, now: context.date) ?? 0
                    VStack(spacing: DS.Spacing.xs) {
                        if left > 0 {
                            Text(formatted(left)).font(.system(size: 34, weight: .light)).monospacedDigit()
                            ProgressView(value: 1 - left / TimeInterval(gate.waitSeconds)).frame(maxWidth: 260)
                            Text("Go stretch. Drink some water. Reconsider your life choices.")
                                .font(.callout).foregroundStyle(DS.Palette.textSecondary)
                        } else {
                            Text("Time's up. Still want it?").font(.callout)
                            Button("Open \(host)") { open() }
                                .buttonStyle(.borderedProminent)
                                .accessibilityIdentifier("gate-open")
                        }
                    }
                }
            }
        }
    }

    // MARK: Earn it

    private var taskPane: some View {
        let profile = state.currentProfileID
        let items = workspace.priorities(profileID: profile, limit: 99) + workspace.openTasks(profileID: profile)
        return VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            if items.isEmpty {
                Text("You have no priorities or tasks. Add one in the Morning Briefing (⇧⌘B). It counts once it's ten minutes old, so no, you can't add one and tick it.")
                    .font(.callout).foregroundStyle(DS.Palette.textSecondary)
            } else {
                Text("Finish one of these for real, then tick it off:").font(.callout).foregroundStyle(DS.Palette.textSecondary)
            }
            ForEach(items) { item in
                let now = Date()
                HStack {
                    Image(systemName: item.kind.symbol).foregroundStyle(DS.Palette.textSecondary)
                    Text(item.text).lineLimit(2)
                    Spacer(minLength: DS.Spacing.xs)
                    if GateRules.eligible(item, now: now) {
                        Button("Done") {
                            workspace.setDone(item, true)
                            open()
                        }
                        .accessibilityIdentifier("gate-done-\(item.id)")
                    } else {
                        Text("Too fresh — \(Int((GateRules.secondsUntilEligible(item, now: now) / 60).rounded(.up))) min")
                            .font(.caption).foregroundStyle(DS.Palette.textTertiary)
                    }
                }
            }
        }
    }

    // MARK: Plead

    private var pleadPane: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            Text(gate.useOllama ? "Convince the judge (Llama, running on this Mac)." : gate.useAI && GateKey.load() != nil
                 ? "Convince the judge (AI). Your reason and the site name are sent to \(URL(string: gate.apiBase)?.host() ?? "the AI service")."
                 : "Convince the judge. Be specific: what, who, why now.")
                .font(.callout).foregroundStyle(DS.Palette.textSecondary)
            TextField("Why do you need \(host) right now?", text: $reason, axis: .vertical)
                .lineLimit(2...4)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("gate-reason")
            if let verdict {
                Text(verdict.reply)
                    .font(.callout)
                    .padding(DS.Spacing.sm)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: DS.Radius.item, style: .continuous)
                        .fill(verdict.approved ? Color.green.opacity(0.14) : Color.orange.opacity(0.14)))
                    .accessibilityIdentifier("gate-verdict")
            }
            HStack {
                if let verdict, verdict.approved {
                    Button("Fine. Go.\(verdict.minutes.map { " (\(min($0, gate.unlockMinutes)) min)" } ?? "")") { open(minutes: verdict.minutes) }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("gate-open")
                } else {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Button(judging ? "Judging…" : "Submit") { submit() }
                            .disabled(judging || context.date < retryAt
                                      || reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                      || reason.trimmingCharacters(in: .whitespacesAndNewlines) == lastSubmitted)
                            .accessibilityIdentifier("gate-submit")
                    }
                }
            }
        }
    }

    private func submit() {
        let text = reason
        lastSubmitted = text.trimmingCharacters(in: .whitespacesAndNewlines)
        judging = true
        verdict = nil
        let key = GateKey.load()
        Task {
            var note = ""
            var judge = gate.judge(key: key)
            // Llama is only used when Ollama has the model; otherwise download it in the background and
            // let the built-in judge answer this time.
            if gate.useOllama, LocalJudge.cheapRejection(reason: text, host: host) == nil {
                await state.ollama.refresh(model: gate.ollamaModel)
                if state.ollama.status != .ready {
                    if state.ollama.status == .missingModel { state.ollama.startPull(model: gate.ollamaModel) }
                    judge = LocalJudge()
                    note = "\n(Llama isn't ready: " + state.ollama.statusLine + " The built-in judge answered.)"
                }
            }
            var result = await judge.judge(reason: text, host: host)
            if !note.isEmpty { result = GateVerdict(approved: result.approved, reply: result.reply + note, usedAI: false) }
            verdict = result
            judging = false
            if !result.approved { retryAt = Date().addingTimeInterval(5) }
        }
    }

    private func formatted(_ seconds: TimeInterval) -> String { HUDFormat.duration(seconds) }
}
