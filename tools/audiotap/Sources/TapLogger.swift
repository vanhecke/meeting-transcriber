import Foundation
import os.log

/// One capture-library log line handed to the app's diagnostic store.
public struct AudioTapLogRecord: Sendable {
    public let date: Date
    public let level: String
    public let subsystem: String
    public let category: String
    public let message: String

    public init(date: Date, level: String, subsystem: String, category: String, message: String) {
        self.date = date
        self.level = level
        self.subsystem = subsystem
        self.category = category
        self.message = message
    }
}

/// Process-wide sink the app installs so AudioTapLib lines reach the same
/// persistent diagnostics file as the rest of the app. Nil in library tests.
public enum AudioTapLogSink {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var handler: (@Sendable (AudioTapLogRecord) -> Void)?

    public static func install(_ handler: (@Sendable (AudioTapLogRecord) -> Void)?) {
        lock.lock()
        self.handler = handler
        lock.unlock()
    }

    static func emit(_ record: AudioTapLogRecord) {
        lock.lock()
        let current = handler
        lock.unlock()
        current?(record)
    }
}

/// Capture-library logger: unified log plus `AudioTapLogSink` when the app
/// has installed one. Same privacy rule as the app's `AppLogger`: private
/// interpolations are written as `<private>`.
struct TapLogger: Sendable {
    private let logger: Logger
    let subsystem: String
    let category: String

    init(subsystem: String, category: String) {
        logger = Logger(subsystem: subsystem, category: category)
        self.subsystem = subsystem
        self.category = category
    }

    func debug(_ message: String) {
        emit("debug", message) { logger.debug("\($0, privacy: .public)") }
    }

    func info(_ message: String) {
        emit("info", message) { logger.info("\($0, privacy: .public)") }
    }

    func notice(_ message: String) {
        emit("notice", message) { logger.notice("\($0, privacy: .public)") }
    }

    func warning(_ message: String) {
        emit("warning", message) { logger.warning("\($0, privacy: .public)") }
    }

    func error(_ message: String) {
        emit("error", message) { logger.error("\($0, privacy: .public)") }
    }

    func fault(_ message: String) {
        emit("fault", message) { logger.fault("\($0, privacy: .public)") }
    }

    func log(level: OSLogType, _ message: String) {
        emit(Self.levelName(level), message) { logger.log(level: level, "\($0, privacy: .public)") }
    }

    private func emit(_ level: String, _ message: String, unified: (String) -> Void) {
        unified(message)
        AudioTapLogSink.emit(
            AudioTapLogRecord(
                date: Date(),
                level: level,
                subsystem: subsystem,
                category: category,
                message: message,
            ),
        )
    }

    static func levelName(_ level: OSLogType) -> String {
        switch level {
        case .debug: "debug"
        case .info: "info"
        case .default: "notice"
        case .error: "error"
        case .fault: "fault"
        default: "undefined"
        }
    }
}
