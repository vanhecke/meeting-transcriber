import Foundation
import os.log

/// App logger that writes to the unified log and to `DiagnosticLogStore`.
///
/// Interpolations keep os_log privacy. A value that is not visible under that
/// rule is written as `<private>` both to the unified log and to the store.
/// The unified log receives that already-redacted line, so a value os_log
/// would have hidden is not published in cleartext. Standard users cannot
/// read the unified log back, so the store is the source for Export
/// Diagnostics and `GET /log`.
struct AppLogger: Sendable {
    private let logger: Logger
    let subsystem: String
    let category: String
    private let store: DiagnosticLogStore

    init(
        subsystem: String,
        category: String,
        store: DiagnosticLogStore = .shared,
    ) {
        logger = Logger(subsystem: subsystem, category: category)
        self.subsystem = subsystem
        self.category = category
        self.store = store
    }

    func debug(_ message: DiagnosticLogMessage) {
        emit("debug", message)
        logger.debug("\(message.text, privacy: .public)")
    }

    func info(_ message: DiagnosticLogMessage) {
        emit("info", message)
        logger.info("\(message.text, privacy: .public)")
    }

    func notice(_ message: DiagnosticLogMessage) {
        emit("notice", message)
        logger.notice("\(message.text, privacy: .public)")
    }

    func warning(_ message: DiagnosticLogMessage) {
        emit("warning", message)
        logger.warning("\(message.text, privacy: .public)")
    }

    func error(_ message: DiagnosticLogMessage) {
        emit("error", message)
        logger.error("\(message.text, privacy: .public)")
    }

    func fault(_ message: DiagnosticLogMessage) {
        emit("fault", message)
        logger.fault("\(message.text, privacy: .public)")
    }

    func log(level: OSLogType, _ message: DiagnosticLogMessage) {
        emit(Self.levelName(level), message)
        logger.log(level: level, "\(message.text, privacy: .public)")
    }

    private func emit(_ level: String, _ message: DiagnosticLogMessage) {
        store.record(level: level, subsystem: subsystem, category: category, message: message.text)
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
