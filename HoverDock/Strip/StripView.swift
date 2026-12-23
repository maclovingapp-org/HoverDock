import AppKit
import HoverDockCore
import SwiftUI

/// The strip: a panel of the standard system material beside the Dock, headed by the app's icon and name, with one card per
/// window (its thumbnail and title) or a list of titles when there are no thumbnails.
struct StripView: View {
    @Bindable var model: StripModel

    var body: some View {
        let m = model.layout.metrics
        VStack(alignment: .leading, spacing: m.headerGap) {
            StripHeader(model: model)
                .frame(height: m.headerHeight)
            content
        }
        .padding(m.padding)
        .frame(width: model.layout.size.width, height: model.layout.size.height, alignment: .topLeading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: StripStyle.panelRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: StripStyle.panelRadius, style: .continuous).strokeBorder(.separator, lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.2), radius: 10, y: 3)
        .padding(StripPanel.shadowInset)
        .coordinateSpace(.named(StripView.space))
        .environment(\.stripTextScale, model.textScale)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(model.appName) windows")
    }

    static let space = "strip"

    @ViewBuilder private var content: some View {
        switch model.layout.arrangement {
        case .empty:
            EmptyCard(model: model)
        case .list:
            ScrollView(.vertical) {
                VStack(spacing: model.layout.metrics.rowSpacing) {
                    ForEach(model.cards, id: \.id) { card in TitleRow(model: model, card: card) }
                }
            }
            .scrollIndicators(model.layout.scrolls ? .automatic : .never)
            .scrollDisabled(!model.layout.scrolls)
        case .row:
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: model.layout.metrics.cardSpacing) { cards }
            }
            .scrollIndicators(model.layout.scrolls ? .automatic : .never)
            .scrollDisabled(!model.layout.scrolls)
        case .column:
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: model.layout.metrics.cardSpacing) { cards }
            }
            .scrollIndicators(model.layout.scrolls ? .automatic : .never)
            .scrollDisabled(!model.layout.scrolls)
        }
    }

    private var cards: some View {
        ForEach(model.cards, id: \.id) { card in WindowCard(model: model, card: card) }
    }
}

/// The strip's few fixed values. Sizes come from `StripMetrics` (HoverDockCore).
enum StripStyle {
    static let panelRadius: CGFloat = 18
    static let cardRadius: CGFloat = 10
    static let thumbnailRadius: CGFloat = 6
    /// How far the strip travels as it appears (towards the person, away from the Dock).
    static let appearTravel: CGFloat = 6
    static let graceToHide: Double = 0.3
}

/// Every animation HoverDock authors, named once so the same interaction moves the same way everywhere.
/// Hover and presses are pointer-driven with no momentum, so they are critically damped (`.smooth`, no
/// bounce). With Reduce Motion, highlights become a short crossfade and glass appears without its
/// materialize effect.
enum StripMotion {
    /// The strip and the peek appearing: a quick ease-out, so they are there by the time the eye lands.
    static let appear: Double = 0.2
    /// Leaving is faster than arriving.
    static let disappear: Double = 0.12
    /// Spacing within which the card's glass buttons read as one cluster.
    static let controlsSpacing: CGFloat = 4
    /// With Reduce Motion: a plain short fade, no travel.
    static let reducedFade: Double = 0.08
    /// Ease-out that settles without a tail (AppKit panels, which have no springs).
    static var appearCurve: CAMediaTimingFunction { CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1) }
    static var disappearCurve: CAMediaTimingFunction { CAMediaTimingFunction(name: .easeIn) }

    /// Card and row highlights following the pointer. A spring, so moving across cards quickly retargets
    /// from where each highlight is instead of restarting.
    static func hover(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeOut(duration: 0.1) : .smooth(duration: 0.18)
    }

}

private struct TextScaleKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1
}

extension EnvironmentValues {
    /// The person's strip text size (Settings › Behaviour › Text size): 1, 1.15 or 1.3.
    var stripTextScale: CGFloat {
        get { self[TextScaleKey.self] }
        set { self[TextScaleKey.self] = newValue }
    }
}

/// System text in the strip, scaled by the person's text size choice.
private struct StripFont: ViewModifier {
    let size: CGFloat
    let weight: Font.Weight
    @Environment(\.stripTextScale) private var scale

    func body(content: Content) -> some View {
        content.font(.system(size: size * scale, weight: weight))
    }
}

private extension View {
    func stripFont(_ size: CGFloat, _ weight: Font.Weight = .regular) -> some View {
        modifier(StripFont(size: size, weight: weight))
    }
}

// MARK: - Header

private struct StripHeader: View {
    let model: StripModel

    var body: some View {
        HStack(spacing: 6) {
            if let icon = model.appIcon {
                Image(nsImage: icon).resizable().interpolation(.high).frame(width: 18, height: 18)
                    .accessibilityHidden(true)
            }
            Text(model.appName)
                .stripFont(13, .semibold)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if model.mode == .titlesNoPermission {
                Label("Titles only", systemImage: "rectangle.dashed")
                    .labelStyle(.titleAndIcon)
                    .stripFont(11)
                    .foregroundStyle(.secondary)
                    .fixedSize()
                    .help("Thumbnails need Screen Recording. Open HoverDock's settings to allow it.")
                    .accessibilityLabel("Titles only. Thumbnails need Screen Recording.")
            }
            if !model.cards.isEmpty {
                Text(model.countText)
                    .stripFont(11)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .fixedSize()
            }
        }
    }
}

// MARK: - Thumbnail card

/// One window: its thumbnail and, underneath, its title and (when it is elsewhere) where it is.
struct WindowCard: View {
    let model: StripModel
    let card: PreviewWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var hovered: Bool { model.hoveredCardID == card.id }
    private var closing: Bool { model.closingIDs.contains(card.id) }

    var body: some View {
        let m = model.layout.metrics
        VStack(alignment: .leading, spacing: m.labelGap) {
            thumbnail
                .frame(width: m.well.width, height: m.well.height)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: StripStyle.thumbnailRadius, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: StripStyle.thumbnailRadius, style: .continuous))
                .padding(m.mat)
                .frame(width: m.cardSize.width, height: m.well.height + m.mat * 2)
                .background {
                    RoundedRectangle(cornerRadius: StripStyle.cardRadius, style: .continuous)
                        .fill(hovered ? AnyShapeStyle(.fill.secondary) : AnyShapeStyle(.clear))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: StripStyle.cardRadius, style: .continuous)
                        .strokeBorder(Color.accentColor, lineWidth: 2)
                        .opacity(hovered ? 1 : 0)
                }
                .overlay(alignment: .topTrailing) {
                    if hovered && !closing { CardControls(model: model, card: card).padding(m.mat + 4) }
                }
            CardLabel(card: card)
                .frame(width: m.cardSize.width, height: m.labelHeight, alignment: .topLeading)
        }
        .opacity(closing ? 0.4 : 1)
        .contentShape(Rectangle())
        .onHover { inside in
            if inside { model.hoveredCardID = card.id } else if model.hoveredCardID == card.id { model.hoveredCardID = nil }
            model.actions.hover(inside ? card : nil)
        }
        .onTapGesture { model.actions.raise(card) }
        .background(GeometryReader { geo in
            Color.clear.onAppear { model.cardFrames[card.id] = geo.frame(in: .named(StripView.space)) }
                .onChange(of: geo.frame(in: .named(StripView.space))) { _, frame in model.cardFrames[card.id] = frame }
        })
        .animation(StripMotion.hover(reduceMotion: reduceMotion), value: hovered)
        .animation(StripMotion.hover(reduceMotion: reduceMotion), value: closing)
        .cardAccessibility(model: model, card: card)
    }

    @ViewBuilder private var thumbnail: some View {
        if let image = model.thumbnails[card.id] {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .saturation(card.location == .minimized ? 0.6 : 1)
                .opacity(card.location == .minimized ? 0.75 : 1)
        } else {
            Image(systemName: card.location == .minimized ? "minus.rectangle" : "macwindow")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(.tertiary)
        }
    }
}

/// The title and place under a card, with a dot for the app's current window.
private struct CardLabel: View {
    let card: PreviewWindow

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if card.isMain {
                Circle().fill(Color.accentColor).frame(width: 6, height: 6)
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(card.title)
                    .stripFont(12, .medium)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let note = card.location.note {
                    Text(note).stripFont(11).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(card.title)
    }
}

/// Minimize (or Restore) and Close, shown on the hovered card.
private struct CardControls: View {
    let model: StripModel
    let card: PreviewWindow

    var body: some View {
        // One container, so the buttons share one glass pass and blend as a cluster.
        GlassEffectContainer(spacing: StripMotion.controlsSpacing) {
            HStack(spacing: StripMotion.controlsSpacing) {
                if card.location == .minimized {
                    CardButton(symbol: "arrow.up.right", label: "Restore") { model.actions.raise(card) }
                } else if card.canMinimize {
                    CardButton(symbol: "minus", label: "Minimize") { model.actions.minimize(card) }
                }
                if card.canClose {
                    CardButton(symbol: "xmark", label: "Close") { model.actions.close(card) }
                }
            }
        }
    }
}

private struct CardButton: View {
    let symbol: String
    let label: String
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.primary)
                .frame(width: 20, height: 20)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        // Native Liquid Glass: `.interactive()` gives the system's own press and hover response, and the
        // button materializes out of the thumbnail instead of fading. With Reduce Motion it just appears.
        .glassEffect(.regular.interactive(), in: Circle())
        .glassEffectTransition(reduceMotion ? .identity : .materialize)
        .help(label)
        .accessibilityLabel(label)
    }
}

// MARK: - Titles-only row

struct TitleRow: View {
    let model: StripModel
    let card: PreviewWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var hovered: Bool { model.hoveredCardID == card.id }

    var body: some View {
        let m = model.layout.metrics
        HStack(spacing: 8) {
            Image(systemName: card.location == .minimized ? "minus.rectangle" : "macwindow")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .frame(width: 18)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(card.title).stripFont(13).lineLimit(1).truncationMode(.middle)
                if let note = card.location.note {
                    Text(note).stripFont(11).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if hovered && !model.closingIDs.contains(card.id) {
                CardControls(model: model, card: card)
            } else if card.isMain {
                Circle().fill(Color.accentColor).frame(width: 6, height: 6).accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 10)
        .frame(width: m.rowWidth, height: m.rowHeight)
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(hovered ? AnyShapeStyle(.fill.secondary) : AnyShapeStyle(.clear))
        }
        .opacity(model.closingIDs.contains(card.id) ? 0.4 : 1)
        .contentShape(Rectangle())
        .onHover { inside in
            if inside { model.hoveredCardID = card.id } else if model.hoveredCardID == card.id { model.hoveredCardID = nil }
            model.actions.hover(inside ? card : nil)
        }
        .onTapGesture { model.actions.raise(card) }
        .background(GeometryReader { geo in
            Color.clear.onAppear { model.cardFrames[card.id] = geo.frame(in: .named(StripView.space)) }
                .onChange(of: geo.frame(in: .named(StripView.space))) { _, frame in model.cardFrames[card.id] = frame }
        })
        .animation(StripMotion.hover(reduceMotion: reduceMotion), value: hovered)
        .animation(StripMotion.hover(reduceMotion: reduceMotion), value: model.closingIDs.contains(card.id))
        .help(card.title)
        .cardAccessibility(model: model, card: card)
    }
}

// MARK: - No windows

private struct EmptyCard: View {
    let model: StripModel

    var body: some View {
        let m = model.layout.metrics
        VStack(alignment: .leading, spacing: 2) {
            Text("No windows open")
                .stripFont(13, .semibold)
            Text("\(model.appName) is running without a window.")
                .stripFont(11)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            if let title = model.newWindowTitle {
                Button(action: model.actions.newWindow) {
                    Label(title, systemImage: "plus.rectangle.on.rectangle")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(.vertical, 6)
        .frame(width: m.emptyCardSize.width, height: m.emptyCardSize.height, alignment: .topLeading)
    }
}

// MARK: - Accessibility

private extension View {
    func cardAccessibility(model: StripModel, card: PreviewWindow) -> some View {
        self
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(card.title)
            .accessibilityValue(card.location.note ?? (card.isMain ? "Current window" : ""))
            .accessibilityHint("Brings this window forward.")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { model.actions.raise(card) }
            .accessibilityAction(named: "Close") { if card.canClose { model.actions.close(card) } }
            .accessibilityAction(named: card.location == .minimized ? "Restore" : "Minimize") {
                if card.location == .minimized { model.actions.raise(card) } else if card.canMinimize { model.actions.minimize(card) }
            }
    }
}
