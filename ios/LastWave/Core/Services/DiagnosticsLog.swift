import Foundation
import os

public struct DiagnosticEntry: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let timestamp: Date
    public let category: String
    public let level: String
    public let message: String

    public init(id: UUID = UUID(), timestamp: Date = Date(), category: String, level: String, message: String) {
        self.id = id
        self.timestamp = timestamp
        self.category = category
        self.level = level
        self.message = message
    }
}

/// Thread-safe in-memory ring-buffer logger for diagnostics export.
public final class DiagnosticsLog: Sendable {
    public static let shared = DiagnosticsLog()

    private let maxEntries = 400
    private let buffer = OSAllocatedUnfairLock(initialState: [DiagnosticEntry]())

    public init() {}

    public func record(category: String, level: String = "info", message: String) {
        let entry = DiagnosticEntry(category: category, level: level, message: message)
        buffer.withLock { list in
            list.append(entry)
            if list.count > maxEntries {
                list.removeFirst(list.count - maxEntries)
            }
        }
    }

    public func entries() -> [DiagnosticEntry] {
        buffer.withLock { $0 }
    }

    public func clear() {
        buffer.withLock { $0.removeAll() }
    }

    public func formattedReport() -> String {
        let formatter = ISO8601DateFormatter()
        return entries().map { entry in
            "[\(formatter.string(from: entry.timestamp))] [\(entry.level.uppercased())] [\(entry.category)] \(entry.message)"
        }.joined(separator: "\n")
    }
}
