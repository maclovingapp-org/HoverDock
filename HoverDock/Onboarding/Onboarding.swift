import AppKit
import ApplicationServices
import HoverDockCore
import MaclovingOnboarding
import SwiftUI

/// First-run onboarding, built with the shared MaclovingOnboarding template in HoverDock's own look:
/// what it does, the two permissions (one required, one optional), and how to start.
@MainActor
enum Onboarding {
    static let version = 1

    /// The template's native look: system font, system colours and controls.
    static var style: OnboardingStyle { .native }

    @OnboardingBuilder
    static func pages() -> [OnboardingPage] {
        OnboardingPage.welcome(
            title: "Welcome to HoverDock",
            message: "See what's open before you click. Rest the pointer on an app in the Dock and its windows appear beside it.",
            illustration: { OnboardingIllustration() }
        )
        OnboardingPage.permission(accessibility)
        OnboardingPage.permission(.screenRecording(
            reason: "Optional. Lets cards show a thumbnail of each window. Without it, HoverDock lists window titles."
        ))
        OnboardingPage.done(
            title: "Point at the Dock",
            message: "Rest on any open app's icon. Click a card to bring that window forward.",
            items: [
                OnboardingItem(symbol: "cursorarrow.click", title: "Middle-click a card to close it",
                               detail: "Close and Minimize buttons appear on the card under the pointer."),
                OnboardingItem(symbol: "menubar.rectangle", title: "Settings are in the menu bar",
                               detail: "Change the delay, the card size, or which apps to leave alone."),
            ],
            finishTitle: "Done"
        )
    }

    /// The template's Accessibility preset, except that it asks macOS to add this exact copy of HoverDock
    /// to the list (the preset only opens the pane, where the switch can belong to another copy).
    private static var accessibility: OnboardingPermission {
        let preset = OnboardingPermission.accessibility(
            reason: "HoverDock needs Accessibility to read the Dock and to raise, close and minimize the windows you click."
        )
        return OnboardingPermission(
            id: preset.id, name: preset.name, symbol: preset.symbol, reason: preset.reason,
            instructions: preset.instructions, settingsURL: preset.settingsURL, isGranted: preset.isGranted,
            request: { Permissions.promptToAddThisCopy() }
        )
    }

    @discardableResult
    static func showIfNeeded() -> Bool {
        MaclovingOnboarding.showIfNeeded(version: version, style: style, pages: pages, onFinish: { _ in finished() })
    }

    static func show() {
        MaclovingOnboarding.show(version: version, style: style, pages: pages, onFinish: { _ in finished() })
    }

    private static func finished() {
        AppModel.shared.permissionsChanged()
    }
}

/// A small working piece of HoverDock: a strip of sample windows above a Dock shelf.
struct OnboardingIllustration: View {
    @State private var model = StripModel()
    private let scale: CGFloat = 0.56
    private let tile: CGFloat = 28

    var body: some View {
        // The strip sits centred over the hovered icon, as it does over the real Dock.
        VStack(alignment: .center, spacing: 0) {
            StripView(model: model)
                .allowsHitTesting(false)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: (model.layout.size.width + 2 * StripPanel.shadowInset) * scale,
                       height: (model.layout.size.height + 2 * StripPanel.shadowInset) * scale, alignment: .topLeading)
            HStack(spacing: 10) {
                ForEach(0..<5) { index in
                    if index == 2, let icon = model.appIcon {
                        Image(nsImage: icon).resizable().frame(width: tile + 4, height: tile + 4).padding(-2)
                    } else {
                        RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.quaternary).frame(width: tile, height: tile)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .onAppear {
            SampleStrip.fill(model, thumbnails: true, cardSize: .small, textScale: 1, count: 3, edge: .bottom)
            model.hoveredCardID = "sample0"
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("A strip of three window cards above an app's Dock icon")
    }
}
