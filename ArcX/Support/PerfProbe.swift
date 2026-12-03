import Foundation
import os

/// Timing around Space switching: where the milliseconds go (snapshot of the page being left,
/// waking the destination tab, the whole switch). Logged to the unified log (category "perf") and
/// as signposts for Instruments; under UI tests a summary is also exposed so a test can print it.
@MainActor
enum PerfProbe {
    private static let log = Logger(subsystem: "local.arcx.browser", category: "perf")
    private static let signposter = OSSignposter(subsystem: "local.arcx.browser", category: "perf")
    private(set) static var samples: [String: [Double]] = [:]

    @discardableResult
    static func measure<T>(_ name: StaticString, _ body: () -> T) -> T {
        let id = signposter.makeSignpostID()
        let state = signposter.beginInterval(name, id: id)
        let start = DispatchTime.now().uptimeNanoseconds
        let result = body()
        let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
        signposter.endInterval(name, state)
        samples["\(name)", default: []].append(ms)
        log.notice("\(String(describing: name), privacy: .public): \(ms, format: .fixed(precision: 2)) ms")
        return result
    }

    private static var switchStart: UInt64?

    /// A Space switch just began; later `since…` calls measure from here (once each).
    private static var destination = ""
    static func beginSwitch(to name: String = "") {
        switchStart = DispatchTime.now().uptimeNanoseconds
        destination = name
    }

    /// Milliseconds from the start of the switch to now, recorded under `name`. The first call after
    /// `beginSwitch` for a given name counts; the rest of that switch's calls are ignored.
    private static var recordedThisSwitch: Set<String> = []
    static func sinceSwitch(_ name: String) {
        guard let start = switchStart else { return }
        let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
        guard ms < 3_000, recordedThisSwitch.insert(name).inserted else { return }
        samples["\(name)→\(destination)", default: []].append(ms)
        log.notice("\(name, privacy: .public): \(ms, format: .fixed(precision: 2)) ms since the switch began")
    }

    static func resetSwitchMarks() { recordedThisSwitch = [] }

    /// "name n=… first=… mean=… max=…" per measurement, sorted by name.
    static var summary: String {
        samples.keys.sorted().map { key in
            let values = samples[key] ?? []
            let mean = values.reduce(0, +) / Double(max(values.count, 1))
            return String(format: "%@ n=%d first=%.1fms mean=%.1fms max=%.1fms", key, values.count, values.first ?? 0, mean, values.max() ?? 0)
        }.joined(separator: " | ")
    }
}
