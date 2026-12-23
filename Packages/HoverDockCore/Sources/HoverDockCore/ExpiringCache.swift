import Foundation

/// A small cache whose entries expire after `lifetime` and which keeps at most `capacity` entries,
/// dropping the least recently used. Used for window thumbnails, so a strip that shows again a moment
/// later doesn't capture everything again. Not thread-safe; the owner (an actor) serialises access.
public struct ExpiringCache<Key: Hashable, Value> {
    private struct Entry {
        var value: Value
        var stored: Date
        var used: Date
    }

    public let lifetime: TimeInterval
    public let capacity: Int
    private var entries: [Key: Entry] = [:]

    public init(lifetime: TimeInterval, capacity: Int) {
        self.lifetime = lifetime
        self.capacity = max(1, capacity)
    }

    public var count: Int { entries.count }

    /// The value if it is younger than `lifetime` (or `maxAge`, when given).
    public mutating func value(for key: Key, now: Date = Date(), maxAge: TimeInterval? = nil) -> Value? {
        guard var entry = entries[key] else { return nil }
        guard now.timeIntervalSince(entry.stored) <= (maxAge ?? lifetime) else { return nil }
        entry.used = now
        entries[key] = entry
        return entry.value
    }

    public mutating func insert(_ value: Value, for key: Key, now: Date = Date()) {
        entries[key] = Entry(value: value, stored: now, used: now)
        if entries.count > capacity, let oldest = entries.min(by: { $0.value.used < $1.value.used })?.key {
            entries.removeValue(forKey: oldest)
        }
    }

    public mutating func removeValue(for key: Key) {
        entries.removeValue(forKey: key)
    }

    /// Drops everything older than `maxAge`.
    public mutating func prune(olderThan maxAge: TimeInterval, now: Date = Date()) {
        entries = entries.filter { now.timeIntervalSince($0.value.stored) <= maxAge }
    }

    public mutating func removeAll() { entries.removeAll() }
}
