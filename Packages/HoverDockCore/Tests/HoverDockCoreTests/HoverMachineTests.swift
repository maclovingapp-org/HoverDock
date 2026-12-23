import Testing
@testable import HoverDockCore

@Suite("Hover timing")
struct HoverMachineTests {
    typealias Machine = HoverMachine<String>

    @Test("Resting on an icon shows its strip after the delay")
    func restThenShow() {
        var m = Machine(showDelay: 0.35)
        #expect(m.handle(.hoverItem("Safari")) == [.scheduleShow(after: 0.35, token: 1)])
        #expect(m.handle(.showTimerFired(token: 1)) == [.show("Safari")])
        #expect(m.visibleItem == "Safari")
    }

    @Test("Passing over icons quickly shows nothing")
    func passingOver() {
        var m = Machine(showDelay: 0.35)
        _ = m.handle(.hoverItem("Safari"))
        _ = m.handle(.hoverItem("Mail"))
        #expect(m.handle(.showTimerFired(token: 1)).isEmpty, "the first icon's timer is stale")
        _ = m.handle(.hoverNone)
        #expect(m.handle(.showTimerFired(token: 2)).isEmpty, "left the Dock before the delay")
        #expect(m.state == .idle)
    }

    @Test("With a strip up, resting on another icon switches after the short switch delay")
    func switchesAfterIntentDelay() {
        var m = Machine(showDelay: 0.35, switchDelay: 0.12)
        _ = m.handle(.hoverItem("Safari"))
        _ = m.handle(.showTimerFired(token: 1))
        #expect(m.handle(.hoverItem("Mail")) == [.scheduleShow(after: 0.12, token: 2)])
        #expect(m.visibleItem == "Safari", "still Safari's strip until the pointer rests")
        #expect(m.handle(.hoverItem("Mail")).isEmpty)
        #expect(m.handle(.showTimerFired(token: 2)) == [.show("Mail")])
        #expect(m.visibleItem == "Mail")
    }

    @Test("Crossing other icons on the way to the strip keeps the first app's strip")
    func crossingNeighbours() {
        var m = Machine(showDelay: 0.35, graceDelay: 0.3, switchDelay: 0.12)
        _ = m.handle(.hoverItem("TextEdit"))
        _ = m.handle(.showTimerFired(token: 1))
        _ = m.handle(.hoverItem("Mail"))          // token 2
        _ = m.handle(.hoverItem("Notes"))         // token 3
        #expect(m.handle(.hoverNone) == [.scheduleHide(after: 0.3, token: 4)])
        #expect(m.handle(.showTimerFired(token: 3)).isEmpty, "the switch was abandoned")
        #expect(m.handle(.stripEntered).isEmpty)
        #expect(m.visibleItem == "TextEdit")
        // Coming back to the first icon also cancels a pending switch.
        _ = m.handle(.hoverItem("Mail"))
        _ = m.handle(.hoverItem("TextEdit"))
        #expect(m.visibleItem == "TextEdit")
    }

    @Test("Crossing from the icon to the strip keeps it up")
    func crossingTheGap() {
        var m = Machine(showDelay: 0.35, graceDelay: 0.3)
        _ = m.handle(.hoverItem("Safari"))
        _ = m.handle(.showTimerFired(token: 1))
        #expect(m.handle(.hoverNone) == [.scheduleHide(after: 0.3, token: 2)])
        #expect(m.handle(.stripEntered).isEmpty)
        #expect(m.handle(.hideTimerFired(token: 2)).isEmpty, "the hide was cancelled")
        #expect(m.visibleItem == "Safari")
    }

    @Test("Leaving both the icon and the strip hides it after the grace period")
    func leavingBoth() {
        var m = Machine(showDelay: 0.35, graceDelay: 0.3)
        _ = m.handle(.hoverItem("Safari"))
        _ = m.handle(.showTimerFired(token: 1))
        _ = m.handle(.hoverNone)
        _ = m.handle(.stripEntered)
        #expect(m.handle(.stripExited) == [.scheduleHide(after: 0.3, token: 3)])
        #expect(m.handle(.hideTimerFired(token: 3)) == [.hide])
        #expect(m.state == .idle)
    }

    @Test("Leaving the strip back onto the Dock keeps it up")
    func backToDock() {
        var m = Machine(showDelay: 0.35)
        _ = m.handle(.hoverItem("Safari"))
        _ = m.handle(.showTimerFired(token: 1))
        _ = m.handle(.hoverNone)
        _ = m.handle(.stripEntered)
        _ = m.handle(.hoverItem("Safari"))
        #expect(m.handle(.stripExited).isEmpty)
        #expect(m.visibleItem == "Safari")
    }

    @Test("Returning to the icon during the grace period keeps the strip")
    func returnDuringGrace() {
        var m = Machine(showDelay: 0.35)
        _ = m.handle(.hoverItem("Safari"))
        _ = m.handle(.showTimerFired(token: 1))
        _ = m.handle(.hoverNone)
        #expect(m.handle(.hoverItem("Safari")).isEmpty)
        #expect(m.handle(.hideTimerFired(token: 2)).isEmpty)
        #expect(m.visibleItem == "Safari")
    }

    @Test("A Dock click dismisses at once")
    func dismiss() {
        var m = Machine(showDelay: 0.35)
        _ = m.handle(.hoverItem("Safari"))
        #expect(m.handle(.dismiss).isEmpty, "nothing showing yet")
        _ = m.handle(.hoverItem("Safari"))
        _ = m.handle(.showTimerFired(token: 2))
        #expect(m.handle(.dismiss) == [.hide])
        #expect(m.state == .idle)
    }
}
