import Foundation
import os.log

/// App logger that writes to the unified log and to `DiagnosticLogStore`.
///
/// Call sites pass an already-built `String`. Values that used to be
/// `privacy: .private` are written as the literal `<private>`, matching what
/// `OSLogStore` and `log stream` returned for those interpolations. Standard
/// users cannot read the unified log back, so the store is the source for
/// Export Diagnostics and `GET /log`.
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
        store.record(level: level, subsystem: subsystem, category: category, message: message)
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
