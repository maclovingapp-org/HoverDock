import Foundation

/// The timing rules for showing and hiding a strip, as a pure state machine. The app feeds it events
/// (from the Dock's selection, the strip's tracking area, clicks and timers) and carries out the effects
/// it returns. Keeping the rules here makes them testable without a Dock, a pointer or real time.
///
/// - Resting on an app's icon for `showDelay` shows its strip.
/// - Moving to another icon while a strip is up switches to that app after `switchDelay`, a short pause
///   that tells resting from passing: crossing neighbouring icons on the way to the strip doesn't switch.
/// - Leaving both the icon and the strip hides the strip after `graceDelay`, so the pointer can cross
///   the gap between them.
/// - A click in the Dock, a dismissal or turning HoverDock off hides it straight away.
public struct HoverMachine<Item: Equatable & Sendable>: Sendable {
    public enum State: Equatable, Sendable {
        case idle
        /// Resting on `item`; the strip shows when the timer with `token` fires.
        case pending(item: Item, token: Int)
        /// The strip for `item` is up.
        case showing(item: Item, overDock: Bool, overStrip: Bool)
        /// The pointer left both; the strip hides when the timer with `token` fires.
        case leaving(item: Item, token: Int)
        /// The strip for `current` is up and the pointer rests on `next`; it switches when the timer fires.
        case switching(current: Item, next: Item, token: Int)
    }

    public enum Event: Equatable, Sendable {
        /// The Dock reports the pointer on an item HoverDock previews.
        case hoverItem(Item)
        /// The Dock reports no previewable item under the pointer (it left the Dock or rests on a folder).
        case hoverNone
        case stripEntered
        case stripExited
        case showTimerFired(token: Int)
        case hideTimerFired(token: Int)
        /// A click in the Dock, Escape, turning HoverDock off: hide now.
        case dismiss
    }

    public enum Effect: Equatable, Sendable {
        case scheduleShow(after: TimeInterval, token: Int)
        case scheduleHide(after: TimeInterval, token: Int)
        case show(Item)
        case hide
    }

    public private(set) var state: State = .idle
    public var showDelay: TimeInterval
    public var graceDelay: TimeInterval
    public var switchDelay: TimeInterval
    private var nextToken = 0

    public init(showDelay: TimeInterval, graceDelay: TimeInterval = 0.3, switchDelay: TimeInterval = 0.12) {
        self.showDelay = showDelay
        self.graceDelay = graceDelay
        self.switchDelay = switchDelay
    }

    /// The item whose strip is up (or about to hide), if any.
    public var visibleItem: Item? {
        switch state {
        case let .showing(item, _, _), let .leaving(item, _), let .switching(item, _, _): item
        default: nil
        }
    }

    public mutating func handle(_ event: Event) -> [Effect] {
        switch (state, event) {
        case let (.idle, .hoverItem(item)):
            return schedulePending(item)

        case let (.pending(current, _), .hoverItem(item)):
            return current == item ? [] : schedulePending(item)

        case let (.showing(current, _, overStrip), .hoverItem(item)):
            if current == item {
                state = .showing(item: item, overDock: true, overStrip: overStrip)
                return []
            }
            return scheduleSwitch(from: current, to: item)

        case let (.leaving(current, _), .hoverItem(item)):
            if current == item {
                state = .showing(item: item, overDock: true, overStrip: false)
                return []
            }
            return scheduleSwitch(from: current, to: item)

        case let (.switching(current, next, _), .hoverItem(item)):
            if item == current {
                state = .showing(item: current, overDock: true, overStrip: false)
                return []
            }
            return item == next ? [] : scheduleSwitch(from: current, to: item)

        case let (.switching(current, next, token), .showTimerFired(fired)) where token == fired:
            state = .showing(item: next, overDock: true, overStrip: false)
            _ = current
            return [.show(next)]

        case let (.switching(current, _, _), .hoverNone):
            return scheduleLeaving(current)

        case let (.switching(current, _, _), .stripEntered):
            state = .showing(item: current, overDock: false, overStrip: true)
            return []

        case (.switching, .dismiss):
            state = .idle
            return [.hide]

        case (.pending, .hoverNone):
            state = .idle
            return []

        case let (.showing(item, _, overStrip), .hoverNone):
            if overStrip {
                state = .showing(item: item, overDock: false, overStrip: true)
                return []
            }
            return scheduleLeaving(item)

        case let (.showing(item, overDock, _), .stripEntered):
            state = .showing(item: item, overDock: overDock, overStrip: true)
            return []

        case let (.leaving(item, _), .stripEntered):
            state = .showing(item: item, overDock: false, overStrip: true)
            return []

        case let (.showing(item, overDock, _), .stripExited):
            if overDock {
                state = .showing(item: item, overDock: true, overStrip: false)
                return []
            }
            return scheduleLeaving(item)

        case let (.pending(item, token), .showTimerFired(fired)) where token == fired:
            state = .showing(item: item, overDock: true, overStrip: false)
            return [.show(item)]

        case let (.leaving(_, token), .hideTimerFired(fired)) where token == fired:
            state = .idle
            return [.hide]

        case (.idle, .dismiss), (.pending, .dismiss):
            state = .idle
            return []

        case (.showing, .dismiss), (.leaving, .dismiss):
            state = .idle
            return [.hide]

        default:
            // Stale timers, repeated enters and exits, and events that change nothing.
            return []
        }
    }

    private mutating func schedulePending(_ item: Item) -> [Effect] {
        nextToken += 1
        state = .pending(item: item, token: nextToken)
        return [.scheduleShow(after: showDelay, token: nextToken)]
    }

    private mutating func scheduleSwitch(from current: Item, to next: Item) -> [Effect] {
        nextToken += 1
        state = .switching(current: current, next: next, token: nextToken)
        return [.scheduleShow(after: switchDelay, token: nextToken)]
    }

    private mutating func scheduleLeaving(_ item: Item) -> [Effect] {
        nextToken += 1
        state = .leaving(item: item, token: nextToken)
        return [.scheduleHide(after: graceDelay, token: nextToken)]
    }
}
