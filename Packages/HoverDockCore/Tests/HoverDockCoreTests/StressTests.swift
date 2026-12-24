import CoreGraphics
import Foundation
import Testing
@testable import HoverDockCore

@Suite("Odd input and stress", .timeLimit(.minutes(1)))
struct StressTests {
    struct Random: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return state ^ (state >> 29)
        }
    }

    /// What the app would have on screen after carrying out the machine's effects.
    final class Strip {
        var visible = false
        var showToken: Int?, hideToken: Int?
    }

    @Test("Windows at impossible positions are left out", arguments: [
        CGRect(x: CGFloat.infinity, y: 0, width: 400, height: 300),
        CGRect(x: CGFloat.nan, y: 0, width: 400, height: 300),
        CGRect(x: 0, y: -CGFloat.greatestFiniteMagnitude, width: 400, height: 300),
        CGRect(x: 0, y: 0, width: CGFloat.infinity, height: 300),
    ])
    func impossibleFrames(frame: CGRect) {
        let cards = WindowMerger.merge(ax: [AXWindowSnapshot(index: 0, title: "Odd", frame: frame)], cg: [], appName: "App",
                                       appIsHidden: false, dockDisplay: builtIn, displays: [builtIn, studio])
        #expect(cards.isEmpty)
    }

    @Test("Looking for the Dock again backs off and then stops")
    func retryDelays() {
        let delays = (0..<10).map { DockStructure.retryDelay(afterFailures: $0) }
        #expect(delays == [0.5, 1, 2, 4, 8, 16, nil, nil, nil, nil])
        #expect(DockStructure.retryDelay(afterFailures: -1) == nil)
    }

    @Test("An app with 500 windows merges quickly, with one card and one window number each")
    func manyWindows() {
        var random = Random(state: 11)
        let frames = (0..<500).map { _ in CGRect(x: Int.random(in: 0...900, using: &random), y: Int.random(in: 0...500, using: &random), width: 600, height: 400) }
        let ax = frames.enumerated().map { AXWindowSnapshot(index: $0.offset, title: "Window \($0.offset)", frame: $0.element) }
        let cg = frames.enumerated().shuffled(using: &random).map { CGWindowSnapshot(id: UInt32($0.offset + 1), pid: 1, bounds: $0.element, isOnScreen: true, title: "Window \($0.offset)") }
        var cards: [PreviewWindow] = []
        let time = ContinuousClock().measure {
            cards = WindowMerger.merge(ax: ax, cg: cg, appName: "Busy", appIsHidden: false, dockDisplay: builtIn, displays: [builtIn, studio])
        }
        #expect(cards.count == 500)
        #expect(Set(cards.map(\.id)).count == 500)
        #expect(cards.allSatisfy { $0.windowID == UInt32($0.axIndex! + 1) })
        #expect(time < .seconds(1))
    }

    @Test("No order of events leaves a strip up for good")
    func hoverMachineNeverSticks() {
        typealias Machine = HoverMachine<Int>
        var random = Random(state: 5)
        for _ in 0..<2_000 {
            var machine = Machine(showDelay: 0.3)
            let strip = Strip()
            func apply(_ effects: [Machine.Effect]) {
                for effect in effects {
                    switch effect {
                    case let .scheduleShow(_, token): strip.showToken = token
                    case let .scheduleHide(_, token): strip.hideToken = token
                    case .show: strip.visible = true
                    case .hide: strip.visible = false
                    }
                }
            }
            for _ in 0..<40 {
                switch Int.random(in: 0..<7, using: &random) {
                case 0, 1: apply(machine.handle(.hoverItem(Int.random(in: 0..<3, using: &random))))
                case 2: apply(machine.handle(.hoverNone))
                case 3: if strip.visible { apply(machine.handle(.stripEntered)) }
                case 4: if strip.visible { apply(machine.handle(.stripExited)) }
                case 5: if let token = strip.showToken { apply(machine.handle(.showTimerFired(token: token))) }
                default: if let token = strip.hideToken { apply(machine.handle(.hideTimerFired(token: token))) }
                }
                #expect(strip.visible == (machine.visibleItem != nil))
            }
            // The pointer leaves everything and the timers run out.
            if strip.visible { apply(machine.handle(.stripExited)) }
            apply(machine.handle(.hoverNone))
            if let token = strip.showToken { apply(machine.handle(.showTimerFired(token: token))) }
            if let token = strip.hideToken { apply(machine.handle(.hideTimerFired(token: token))) }
            #expect(!strip.visible && machine.state == .idle)
        }
    }
}
