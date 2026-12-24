import CoreGraphics
import HoverDockCore
import os
import ScreenCaptureKit

/// Captures window thumbnails with ScreenCaptureKit, only when a strip is about to show, and keeps them
/// for a moment so a strip that shows again doesn't capture again. Needs Screen Recording; without it
/// HoverDock never calls ScreenCaptureKit (calling it would make macOS ask) and strips list titles.
actor ThumbnailService {
    /// A fresh thumbnail is reused for this long.
    static let freshFor: TimeInterval = 2.5
    /// Minimised windows can't be captured, so their last thumbnail is kept this long.
    static let keepFor: TimeInterval = 30 * 60

    /// How many windows are captured at once. An app can have hundreds.
    static let concurrentCaptures = 6

    private var cache = ExpiringCache<UInt32, CGImage>(lifetime: freshFor, capacity: 40)
    private var content: SCShareableContent?
    private var contentDate = Date.distantPast
    private let log = Logger(subsystem: "com.macloving.hoverdock", category: "thumbnails")

    /// A cached thumbnail; `stale` allows an old one (for minimised windows).
    func cached(_ windowID: UInt32, stale: Bool) -> CGImage? {
        cache.value(for: windowID, maxAge: stale ? Self.keepFor : nil)
    }

    /// Captures thumbnails no larger than `maxPixels`, handing each to `deliver` as it arrives. Windows
    /// with a fresh cached thumbnail are delivered from the cache.
    func capture(_ windowIDs: [UInt32], maxPixels: CGSize, deliver: @escaping @Sendable (UInt32, CGImage) async -> Void) async {
        var needed: [UInt32] = []
        for id in windowIDs {
            if let image = cache.value(for: id) { await deliver(id, image) } else { needed.append(id) }
        }
        guard !needed.isEmpty, let content = await shareableContent() else { return }
        let windows = Dictionary(content.windows.map { ($0.windowID, $0) }, uniquingKeysWith: { a, _ in a })
        let jobs: [CaptureJob] = needed.compactMap { id in
            guard let window = windows[id] else { return nil }
            let filter = SCContentFilter(desktopIndependentWindow: window)
            return CaptureJob(id: id, filter: filter, configuration: Self.configuration(for: filter, fitting: maxPixels))
        }
        await withTaskGroup(of: (UInt32, CGImage?).self) { group in
            var waiting = jobs.makeIterator()
            for job in (0..<Self.concurrentCaptures).compactMap({ _ in waiting.next() }) {
                group.addTask { (job.id, await job.run()) }
            }
            for await (id, image) in group {
                // The strip was closed: don't start on the rest.
                if !Task.isCancelled, let job = waiting.next() { group.addTask { (job.id, await job.run()) } }
                guard let image else { continue }
                cache.insert(image, for: id)
                await deliver(id, image)
            }
        }
    }

    /// A full-size capture for the peek.
    func captureFull(_ windowID: UInt32, maxPixels: CGSize) async -> CGImage? {
        guard let content = await shareableContent(),
              let window = content.windows.first(where: { $0.windowID == windowID }) else { return nil }
        let filter = SCContentFilter(desktopIndependentWindow: window)
        return await CaptureJob(id: windowID, filter: filter, configuration: Self.configuration(for: filter, fitting: maxPixels)).run()
    }

    /// Forgets the window list (after a strip hides) and very old thumbnails.
    func endShow() {
        content = nil
        cache.prune(olderThan: Self.keepFor)
    }

    func clear() {
        content = nil
        cache.removeAll()
    }

    private func shareableContent() async -> SCShareableContent? {
        if let content, Date().timeIntervalSince(contentDate) < 1.5 { return content }
        do {
            let fresh = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
            content = fresh
            contentDate = Date()
            return fresh
        } catch {
            log.error("Window list unavailable: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private static func configuration(for filter: SCContentFilter, fitting maxPixels: CGSize) -> SCStreamConfiguration {
        let pixelSize = CGSize(width: filter.contentRect.width * CGFloat(filter.pointPixelScale),
                               height: filter.contentRect.height * CGFloat(filter.pointPixelScale))
        let scale = min(1, maxPixels.width / max(pixelSize.width, 1), maxPixels.height / max(pixelSize.height, 1))
        let config = SCStreamConfiguration()
        config.width = max(1, Int((pixelSize.width * scale).rounded()))
        config.height = max(1, Int((pixelSize.height * scale).rounded()))
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        config.captureResolution = .best
        return config
    }
}

/// One capture, built on the service's actor and run concurrently. The filter and configuration are
/// created for this job alone and not touched again after it starts.
private struct CaptureJob: @unchecked Sendable {
    let id: UInt32
    let filter: SCContentFilter
    let configuration: SCStreamConfiguration

    func run() async -> CGImage? {
        try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
    }
}
