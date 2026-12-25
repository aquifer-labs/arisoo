import Foundation
import os

/// Thread-safe, bounded-TTL in-memory cache backed by `OSAllocatedUnfairLock`.
public final class TTLMemoryCache<Key: Hashable & Sendable, Value: Sendable>: Sendable {
  private struct Entry: Sendable {
    let fetchedAt: Date
    let value: Value
  }

  public let ttl: TimeInterval
  private let storage = OSAllocatedUnfairLock<[Key: Entry]>(initialState: [:])

  public init(ttl: TimeInterval) {
    self.ttl = ttl
  }

  public func get(_ key: Key, now: Date = .now) -> Value? {
    storage.withLock { dict in
      guard let entry = dict[key], now.timeIntervalSince(entry.fetchedAt) < ttl else {
        return nil
      }
      return entry.value
    }
  }

  public func set(_ key: Key, value: Value, now: Date = .now) {
    storage.withLock { dict in
      dict[key] = Entry(fetchedAt: now, value: value)
    }
  }

  public func removeAll() {
    storage.withLock { $0.removeAll() }
  }

  public var count: Int {
    storage.withLock { $0.count }
  }
}
