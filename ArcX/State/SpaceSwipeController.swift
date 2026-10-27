import AppKit
import SwiftUI

/// Two-finger horizontal trackpad swipe over the sidebar switches spaces, Arc-style.
/// The sidebar follows the fingers live, then settles on the next space (or springs back).
///
/// Implemented with a local NSEvent monitor for scroll-wheel events: it only receives events
/// while ArcX is the active app, costs nothing when idle, and never touches swipes over the
/// web content (those stay WebKit's back/forward gestures).
@MainActor
final class SpaceSwipeController: ObservableObject {
    weak var state: BrowserState?

    /// Live horizontal offset of the sidebar's space pages. Negative reveals the next space
    /// (to the right), positive the previous one. 0 when not swiping.
    @Published private(set) var offset: CGFloat = 0

    /// Sidebar frame in window coordinates (top-left origin), reported by the sidebar view.
    var sidebarFrame: CGRect = .zero

    /// Width of one space page: the neighbor space sits this far to the side while swiping.
    var pageWidth: CGFloat { max(sidebarFrame.width, 1) }

    /// The space being swiped toward (+1 next, -1 previous) and how far, 0...1. The sidebar
    /// shows its tab list beside the current one and blends the background toward its color.
    var target: (space: Space, direction: Int, progress: Double)? {
        guard offset != 0, let state, let current = state.currentSpace,
              let index = state.spaces.firstIndex(where: { $0 === current }) else { return nil }
        let direction = offset < 0 ? 1 : -1
        guard state.spaces.indices.contains(index + direction) else { return nil }
        return (state.spaces[index + direction], direction, min(1, Double(abs(offset) / pageWidth)))
    }

    private var monitor: Any?
    private var tracking = false
    private var decided = false
    private var horizontal = false
    private var accumulatedX: CGFloat = 0
    private var accumulatedY: CGFloat = 0
    private var swallowMomentum = false
    /// Finger speed in points per second (smoothed), positive to the right.
    private var velocity: CGFloat = 0
    private var lastEventTime: TimeInterval = 0
    /// True while the pages finish sliding after a committed swipe.
    private var settling = false
    private var commitToken: UUID?

    /// Past this fraction of the page, letting go switches spaces.
    private let commitFraction: CGFloat = 0.3
    /// A flick at least this fast switches spaces whatever the distance.
    private let commitVelocity: CGFloat = 350
    /// Finishes the slide without overshoot, so the pages never show a gap.
    private let settle = Animation.spring(response: 0.28, dampingFraction: 1)

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            let consumed = MainActor.assumeIsolated { self?.handle(event) ?? false }
            return consumed ? nil : event
        }
    }

    /// A trackpad scroll event reduced to what the swipe needs (kept separate for unit tests).
    enum Phase {
        case began(overSidebar: Bool)
        case changed
        case ended
        case cancelled
    }

    private func handle(_ event: NSEvent) -> Bool {
        guard event.hasPreciseScrollingDeltas else { return false }

        // Momentum events that follow a space swipe must not scroll the tab list.
        if event.momentumPhase != [] {
            if event.momentumPhase.contains(.ended) || event.momentumPhase.contains(.cancelled) {
                let swallow = swallowMomentum
                swallowMomentum = false
                return swallow
            }
            return swallowMomentum
        }

        let phase: Phase
        if event.phase.contains(.began) {
            phase = .began(overSidebar: isOverSidebar(event))
        } else if event.phase.contains(.changed) {
            phase = .changed
        } else if event.phase.contains(.ended) {
            phase = .ended
        } else if event.phase.contains(.cancelled) {
            phase = .cancelled
        } else {
            return false
        }
        // Physical finger direction, independent of "natural scrolling".
        let dx = event.isDirectionInvertedFromDevice ? event.scrollingDeltaX : -event.scrollingDeltaX
        return process(phase, dx: dx, dy: event.scrollingDeltaY, time: event.timestamp)
    }

    /// Returns true when the event belongs to a space swipe (and must not scroll the tab list).
    /// `dx` is the physical finger movement, positive to the right.
    @discardableResult
    func process(_ phase: Phase, dx: CGFloat, dy: CGFloat, time: TimeInterval) -> Bool {
        switch phase {
        case .began(let overSidebar):
            tracking = !settling && overSidebar
            decided = false
            horizontal = false
            accumulatedX = 0
            accumulatedY = 0
            velocity = 0
            lastEventTime = time
            swallowMomentum = false
            return false

        case .changed:
            guard tracking else { return false }
            accumulatedX += dx
            accumulatedY += abs(dy)
            let dt = time - lastEventTime
            if dt > 0 {
                velocity = velocity * 0.5 + (dx / CGFloat(dt)) * 0.5
            }
            lastEventTime = time
            if !decided, abs(accumulatedX) + accumulatedY > 6 {
                decided = true
                horizontal = abs(accumulatedX) > accumulatedY * 1.3
                if !horizontal { tracking = false }
            }
            guard horizontal else { return false }
            // No animation: the pages stay under the fingers, frame for frame.
            offset = tracked(accumulatedX)
            return true

        case .ended, .cancelled:
            guard tracking else { return false }
            defer {
                tracking = false
                decided = false
            }
            guard horizontal else { return false }
            swallowMomentum = true
            // Fingers moving left reveal the space to the right, like pages.
            let direction = accumulatedX < 0 ? 1 : -1
            let farEnough = abs(accumulatedX) > pageWidth * commitFraction
            let flicked = abs(velocity) > commitVelocity && velocity * accumulatedX > 0
            if case .ended = phase, farEnough || flicked, hasSpace(direction) {
                commit(direction)
            } else {
                withAnimation(DS.Motion.standard) { offset = 0 }
            }
            return true
        }
    }

    /// True while a committed swipe finishes sliding; new swipes wait for it.
    var isSettling: Bool { settling }

    /// Slides the neighbor fully into place, then switches spaces with no further animation:
    /// the neighbor's page is already where the new space's page goes, so nothing jumps.
    private func commit(_ direction: Int) {
        settling = true
        let token = UUID()
        commitToken = token
        withAnimation(settle, completionCriteria: .removed) {
            offset = direction > 0 ? -pageWidth : pageWidth
        } completion: { [weak self] in
            self?.finishCommit(direction, token: token)
        }
        // SwiftUI skips the completion when nothing is on screen (a hidden window); never
        // leave swipes blocked, or the space unswitched, because of that.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            MainActor.assumeIsolated { self?.finishCommit(direction, token: token) }
        }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    private func finishCommit(_ direction: Int, token: UUID) {
        guard settling, commitToken == token else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            state?.selectAdjacentSpace(offset: direction)
            offset = 0
        }
        settling = false
    }

    private func isOverSidebar(_ event: NSEvent) -> Bool {
        guard sidebarFrame.width > 0, let window = event.window, let content = window.contentView else { return false }
        let location = event.locationInWindow
        let point = CGPoint(x: location.x, y: content.bounds.height - location.y)
        return sidebarFrame.contains(point)
    }

    /// Whether there is a space `direction` (+1 next, -1 previous) away from the current one.
    private func hasSpace(_ direction: Int) -> Bool {
        guard let state, let index = state.spaces.firstIndex(where: { $0.id == state.currentSpace?.id }) else { return false }
        return state.spaces.indices.contains(index + direction)
    }

    /// 1:1 with the fingers toward a neighbor space; rubber-banded past the first or last one.
    private func tracked(_ x: CGFloat) -> CGFloat {
        if hasSpace(x < 0 ? 1 : -1) {
            return max(-pageWidth, min(pageWidth, x))
        }
        let resistance: CGFloat = 60
        return x / (1 + abs(x) / resistance) * 0.6
    }
}
