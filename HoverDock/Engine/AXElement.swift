import ApplicationServices
import CoreGraphics
import Foundation

/// A thin, sendable wrapper around an Accessibility element. Accessibility calls are synchronous messages
/// to another process, so HoverDock makes them off the main thread (except quick reads of the Dock) and
/// with a short timeout, so an app that hangs can't freeze HoverDock.
struct AXElement: @unchecked Sendable, Hashable {
    let ref: AXUIElement

    static let messagingTimeout: Float = 0.35

    static func application(_ pid: pid_t) -> AXElement {
        AXElement(quick: AXUIElementCreateApplication(pid))
    }

    /// An element that answers within `messagingTimeout`. A timeout applies to one element only, not to
    /// the windows and buttons read from it, so every element HoverDock keeps is made here. Without it an
    /// app that hangs holds each call for macOS's default of several seconds.
    private init(quick ref: AXUIElement) {
        self.ref = ref
        AXUIElementSetMessagingTimeout(ref, Self.messagingTimeout)
    }

    /// Reads an Accessibility element, or nil when another app put something else in its place. (Swift's
    /// `as?` can't tell: it always succeeds for Core Foundation types.)
    static func from(_ value: AnyObject) -> AXElement? {
        guard CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return AXElement(quick: value as! AXUIElement)
    }

    /// Runs a change with macOS's own timeout: an app may take a moment to close or open a window, and
    /// giving up early would report a failure for something that then happens.
    private func patiently(_ change: () -> AXError) -> Bool {
        AXUIElementSetMessagingTimeout(ref, 0)
        defer { AXUIElementSetMessagingTimeout(ref, Self.messagingTimeout) }
        return change() == .success
    }

    static func == (lhs: AXElement, rhs: AXElement) -> Bool { CFEqual(lhs.ref, rhs.ref) }
    func hash(into hasher: inout Hasher) { hasher.combine(CFHash(ref)) }

    var pid: pid_t? {
        var pid: pid_t = 0
        return AXUIElementGetPid(ref, &pid) == .success ? pid : nil
    }

    func value(_ attribute: String) -> AnyObject? {
        var value: AnyObject?
        return AXUIElementCopyAttributeValue(ref, attribute as CFString, &value) == .success ? value : nil
    }

    /// Reads several attributes in one message. Missing values come back as `nil`.
    func values(_ attributes: [String]) -> [AnyObject?] {
        var result: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(ref, attributes as CFArray, AXCopyMultipleAttributeOptions(rawValue: 0), &result) == .success,
              let array = result as? [AnyObject], array.count == attributes.count else {
            return attributes.map { _ in nil }
        }
        return array.map { item in
            // Missing attributes come back as AXValues of type .axError.
            if CFGetTypeID(item) == AXValueGetTypeID(), AXValueGetType(item as! AXValue) == .axError { return nil }
            return item
        }
    }

    func string(_ attribute: String) -> String? { value(attribute) as? String }
    func bool(_ attribute: String) -> Bool? { (value(attribute) as? NSNumber)?.boolValue }
    func element(_ attribute: String) -> AXElement? {
        value(attribute).flatMap(Self.from)
    }
    func elements(_ attribute: String) -> [AXElement] {
        (value(attribute) as? [AnyObject])?.compactMap(Self.from) ?? []
    }

    var frame: CGRect? {
        let v = values([kAXPositionAttribute, kAXSizeAttribute])
        guard let p = v[0].flatMap(Self.point), let s = v[1].flatMap(Self.size) else { return nil }
        return CGRect(origin: p, size: s)
    }

    /// Whether the element still exists (a closed window's element stops answering).
    var isAlive: Bool {
        var value: AnyObject?
        let error = AXUIElementCopyAttributeValue(ref, kAXRoleAttribute as CFString, &value)
        return error != .invalidUIElement
    }

    @discardableResult
    func set(_ attribute: String, _ value: CFTypeRef) -> Bool {
        patiently { AXUIElementSetAttributeValue(ref, attribute as CFString, value) }
    }

    @discardableResult
    func perform(_ action: String) -> Bool {
        patiently { AXUIElementPerformAction(ref, action as CFString) }
    }

    static func point(_ value: AnyObject) -> CGPoint? {
        guard CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var p = CGPoint.zero
        return AXValueGetValue(value as! AXValue, .cgPoint, &p) ? p : nil
    }

    static func size(_ value: AnyObject) -> CGSize? {
        guard CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var s = CGSize.zero
        return AXValueGetValue(value as! AXValue, .cgSize, &s) ? s : nil
    }
}

enum AXName {
    static let isApplicationRunning = "AXIsApplicationRunning"
    static let fullScreen = "AXFullScreen"
    static let menuItemCmdChar = "AXMenuItemCmdChar"
    static let menuItemCmdModifiers = "AXMenuItemCmdModifiers"
}
