import Foundation
import MaclovingKit

/// HoverDock's identity. The build settings in Config/Base.xcconfig are the one place the name, slug and
/// bundle ID are set; the app reads them back from its bundle.
enum AppIdentity {
    static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "HoverDock"
    static let slug = Bundle.main.object(forInfoDictionaryKey: "HoverDockSlug") as? String ?? "hoverdock"
    static let bundleID = Bundle.main.bundleIdentifier ?? "com.macloving.hoverdock"

    /// Whether the Sparkle key has been set up (by the website session, at the first release).
    static var hasUpdateKey: Bool {
        let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? ""
        return !key.trimmingCharacters(in: .whitespaces).isEmpty
    }
}

/// The app's one Macloving object: updates, About and Report a Problem.
@MainActor
enum MaclovingService {
    static let shared = Macloving(appSlug: AppIdentity.slug)
}
