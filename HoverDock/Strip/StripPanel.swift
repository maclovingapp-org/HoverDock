import AppKit
import SwiftUI

/// The strip's window: a borderless, non-activating panel above the Dock. It never takes focus from the
/// app the person is using, follows them across Spaces and full-screen apps, and reports the pointer
/// entering and leaving it.
final class StripPanel: NSPanel {
    /// Room around the strip for its whisper of shadow.
    static let shadowInset: CGFloat = 14

    init(rootView: some View, model: StripModel, onEnter: @escaping () -> Void, onExit: @escaping () -> Void) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isFloatingPanel = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        setAccessibilityLabel("Window previews")
        let host = StripHostingView(rootView: AnyView(rootView), model: model)
        host.onEnter = onEnter
        host.onExit = onExit
        contentView = host
    }

    /// Middle clicks go straight to the strip's handler, whichever SwiftUI subview is under the pointer.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .otherMouseUp, event.buttonNumber == 2, let host = contentView as? StripHostingView {
            host.middleClick(event)
            return
        }
        super.sendEvent(event)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Hosts the strip's SwiftUI view: takes the first click (the panel never becomes key), tracks the
/// pointer for the hover rules, and turns a middle click on a card into Close.
final class StripHostingView: NSHostingView<AnyView> {
    var onEnter: (() -> Void)?
    var onExit: (() -> Void)?
    private weak var model: StripModel?
    private var tracking: NSTrackingArea?

    init(rootView: AnyView, model: StripModel) {
        self.model = model
        super.init(rootView: rootView)
    }

    @MainActor required init(rootView: AnyView) {
        super.init(rootView: rootView)
    }

    @MainActor required dynamic init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        // Only the strip itself, not the transparent shadow margin around it.
        let rect = bounds.insetBy(dx: StripPanel.shadowInset, dy: StripPanel.shadowInset)
        let area = NSTrackingArea(rect: rect, options: [.mouseEnteredAndExited, .activeAlways], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        onEnter?()
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onExit?()
    }

    /// A middle click on a card closes its window. Card frames are recorded in the strip's coordinate
    /// space, which starts at this view's top-left corner (shadow margin included).
    func middleClick(_ event: NSEvent) {
        guard let model else { return }
        var point = convert(event.locationInWindow, from: nil)
        if !isFlipped { point.y = bounds.height - point.y }
        let card = model.card(at: point)
        model.actions.middleClick(card)
        if let card, card.canClose {
            model.actions.close(card)
        }
    }
}
