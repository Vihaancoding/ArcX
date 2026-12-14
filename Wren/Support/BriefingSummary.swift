import Foundation

/// The briefing's written summary. It is plain counting over data already on this Mac: no model, no
/// network. A line appears only when its number is real and worth saying.
struct BriefingSummary: Equatable {
    var openTabs = 0
    var spaces = 0
    var openPriorities = 0
    var unreadCount = 0
    var openTasks = 0
    var duplicateTabs = 0
    var focusActive = false
    /// Nil when the calendar is off or not allowed: the summary then says nothing about events.
    var eventsToday: Int?

    var lines: [String] {
        var result: [String] = []
        if openTabs > 0 {
            result.append("\(openTabs) tab\(openTabs == 1 ? "" : "s") open" + (spaces > 1 ? " across \(spaces) Spaces." : "."))
        } else {
            result.append("No tabs are open.")
        }
        if openPriorities > 0 { result.append("\(openPriorities) priorit\(openPriorities == 1 ? "y" : "ies") to work on.") }
        if unreadCount > 0 { result.append("\(unreadCount) page\(unreadCount == 1 ? "" : "s") waiting in your Reading Queue.") }
        if openTasks > 0 { result.append("\(openTasks) open task\(openTasks == 1 ? "" : "s").") }
        if let eventsToday { result.append(eventsToday == 0 ? "Nothing on your calendar today." : "\(eventsToday) calendar event\(eventsToday == 1 ? "" : "s") today.") }
        if duplicateTabs > 0 { result.append("\(duplicateTabs) duplicate tab\(duplicateTabs == 1 ? "" : "s") can be closed.") }
        if focusActive { result.append("Focus is on.") }
        return result
    }
}
