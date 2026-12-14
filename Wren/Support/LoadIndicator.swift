import Foundation

/// What the browser chrome shows for one tab's page load.
struct LoadIndicator: Equatable {
    var isVisible = false
    /// 0...1 and never decreasing within one load, so a redirect (WebKit's estimate restarts)
    /// doesn't pull the bar backwards.
    var progress: Double = 0
    /// The load is over: the bar runs to the end and fades out.
    var isFinishing = false
}

/// Decides how a load is presented, from WebKit's own `isLoading` and `estimatedProgress` (the
/// single source of truth: nothing here starts or ends a load).
///
/// - A load shorter than `showDelay` shows nothing, so quick navigations don't flash a bar.
/// - Once shown, the indicator completes when the load ends and stays at least `minVisible` in
///   all, so it never blinks on and off; the view fades it out when it is removed.
/// - A failed or cancelled load ends like a finished one: `isLoading` going false is all it takes,
///   so nothing can stay stuck on screen.
/// - Progress comes from WebKit's estimate, only ever moving forward, with a small head start so
///   the bar reads as "started" immediately once it appears.
///
/// Time is passed in so the behavior can be tested without waiting.
struct LoadPresentation {
    static let showDelay: TimeInterval = 0.12
    static let minVisible: TimeInterval = 0.35
    /// Time for the bar to run to the end once the load is over.
    static let completeDuration: TimeInterval = 0.2
    static let headStart = 0.08

    private(set) var indicator = LoadIndicator()
    private var loadingSince: Date?
    private var shownAt: Date?
    private var finishedAt: Date?

    /// Feeds the latest WebKit state. Returns when to call again (a deadline for showing, or for
    /// removing the finished indicator), or nil when nothing is pending.
    @discardableResult
    mutating func update(isLoading: Bool, estimated: Double, now: Date) -> Date? {
        if isLoading {
            if indicator.isFinishing || finishedAt != nil {
                // A new navigation after the last one completed: start over.
                self = LoadPresentation()
            }
            let since = loadingSince ?? now
            loadingSince = since
            let progress = max(indicator.progress, min(max(estimated, 0), 0.95))
            if indicator.isVisible {
                indicator.progress = max(progress, Self.headStart)
                return nil
            }
            let showAt = since.addingTimeInterval(Self.showDelay)
            guard now >= showAt else { return showAt }
            shownAt = now
            indicator = LoadIndicator(isVisible: true, progress: max(progress, Self.headStart), isFinishing: false)
            return nil
        }

        guard loadingSince != nil else { return nil }
        guard indicator.isVisible, let shownAt else {
            // Finished before it was ever shown.
            self = LoadPresentation()
            return nil
        }
        if finishedAt == nil {
            // Complete the bar now; keep it long enough to be seen, then remove it.
            finishedAt = max(now.addingTimeInterval(Self.completeDuration), shownAt.addingTimeInterval(Self.minVisible))
            indicator = LoadIndicator(isVisible: true, progress: 1, isFinishing: true)
        }
        if let end = finishedAt, now >= end {
            self = LoadPresentation()
            return nil
        }
        return finishedAt
    }
}
