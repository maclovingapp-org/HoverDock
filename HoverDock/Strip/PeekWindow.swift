import AppKit
import SwiftUI

/// The peek: while the pointer rests on a card, the window is shown full size where it is, over
/// everything but the strip. With Screen Recording it is a live capture; without it, an outline marks
/// where the window is. It never takes clicks.
@MainActor
final class PeekWindow {
    private var panel: NSPanel?
    private let state = PeekState()
    /// Counts show and hide calls, so a fade-out that was overtaken by a new peek doesn't close it.
    private var hideGeneration = 0

    func show(frame: CGRect, image: CGImage?, title: String, reduceMotion: Bool) {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        state.image = image.map { NSImage(cgImage: $0, size: frame.size) }
        state.title = title
        hideGeneration += 1
        if panel.isVisible {
            // Already peeking (moving from card to card, or back while it fades out): show the new window
            // in place and carry on from the current opacity, without a flash to nothing in between.
            panel.setFrame(frame, display: true)
            guard panel.alphaValue < 1 else { return }
        } else {
            panel.setFrame(frame, display: false)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
        }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = reduceMotion ? StripMotion.reducedFade : StripMotion.appear * Double(1 - panel.alphaValue)
            ctx.timingFunction = StripMotion.appearCurve
            panel.animator().alphaValue = 1
        }
    }

    /// Fades out quickly; showing again before it finishes cancels the fade.
    func hide() {
        guard let panel, panel.isVisible else { return }
        hideGeneration += 1
        let generation = hideGeneration
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = reduceMotion ? StripMotion.reducedFade : StripMotion.disappear
            ctx.timingFunction = StripMotion.disappearCurve
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self, weak panel] in
            MainActor.assumeIsolated {
                guard let self, let panel, generation == self.hideGeneration else { return }
                panel.orderOut(nil)
                self.state.image = nil
            }
        })
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.contentView = NSHostingView(rootView: PeekView(state: state))
        panel.setAccessibilityElement(false)
        return panel
    }
}

@MainActor
@Observable
final class PeekState {
    var image: NSImage?
    var title = ""
}

private struct PeekView: View {
    let state: PeekState

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let image = state.image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .overlay { Rectangle().strokeBorder(Color.accentColor, lineWidth: 2) }
            } else {
                Rectangle()
                    .fill(Color.accentColor.opacity(0.08))
                    .overlay { Rectangle().strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6, 4])) }
                Text(state.title)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.regularMaterial, in: Capsule())
                    .padding(12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
