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

/// A capture-library log line whose interpolations keep os_log privacy.
/// Same rule as the app's `DiagnosticLogMessage`: strings and objects with no
/// `privacy:` are stored as `<private>`, scalars and `privacy: .public` stay
/// visible.
struct TapLogMessage: ExpressibleByStringLiteral, ExpressibleByStringInterpolation, Sendable {
    let text: String

    init(stringLiteral value: String) {
        text = value
    }

    init(stringInterpolation: StringInterpolation) {
        text = stringInterpolation.text
    }

    init(_ text: String) {
        self.text = text
    }

    struct StringInterpolation: StringInterpolationProtocol {
        var text = ""

        init(literalCapacity: Int, interpolationCount: Int) {
            text.reserveCapacity(literalCapacity + interpolationCount * 8)
        }

        mutating func appendLiteral(_ literal: String) {
            text += literal
        }

        mutating func appendInterpolation(_ value: some Any, privacy: OSLogPrivacy = .auto) {
            text += TapLogRedaction.render(value, privacy: privacy)
        }

        mutating func appendInterpolation(
            _ value: Double,
            format: OSLogFloatFormatting,
            privacy: OSLogPrivacy = .auto,
        ) {
            text += TapLogRedaction.render(value, format: format, privacy: privacy)
        }

        mutating func appendInterpolation(
            _ value: Float,
            format: OSLogFloatFormatting,
            privacy: OSLogPrivacy = .auto,
        ) {
            text += TapLogRedaction.render(Double(value), format: format, privacy: privacy)
        }
    }
}

enum TapLogRedaction {
    static func render(_ value: some Any, privacy: OSLogPrivacy) -> String {
        shows(value, privacy: privacy) ? describe(value) : "<private>"
    }

    static func render(_ value: Double, format: OSLogFloatFormatting, privacy: OSLogPrivacy) -> String {
        guard shows(value, privacy: privacy) else { return "<private>" }
        // Every current call site asks for one decimal (`precision: 1`).
        // `OSLogFloatFormatting` keeps the precision internal.
        _ = format
        return String(format: "%.1f", value)
    }

    static func shows(_ value: some Any, privacy: OSLogPrivacy) -> Bool {
        switch kind(of: privacy) {
        case .visible:
            true

        case .hidden:
            false

        case .automatic:
            isScalar(value)
        }
    }

    private enum Kind {
        case visible
        case hidden
        case automatic
    }

    private static func kind(of privacy: OSLogPrivacy) -> Kind {
        let label = Mirror(reflecting: privacy).children.first { $0.label == "privacy" }
            .map { String(describing: $0.value) }
        switch label {
        case "public":
            return .visible

        case "private", "sensitive":
            return .hidden

        default:
            return .automatic
        }
    }

    private static func isScalar(_ value: some Any) -> Bool {
        switch value {
        case is Bool, is any BinaryInteger, is any BinaryFloatingPoint:
            true

        default:
            false
        }
    }

    private static func describe(_ value: some Any) -> String {
        if let string = value as? String { return string }
        return String(describing: value)
    }
}

/// Capture-library logger: unified log plus `AudioTapLogSink` when the app
/// has installed one. Private interpolations are written as `<private>`.
struct TapLogger: Sendable {
    private let logger: Logger
    let subsystem: String
    let category: String

    init(subsystem: String, category: String) {
        logger = Logger(subsystem: subsystem, category: category)
        self.subsystem = subsystem
        self.category = category
    }

    func debug(_ message: TapLogMessage) {
        emit("debug", message)
        logger.debug("\(message.text, privacy: .public)")
    }

    func info(_ message: TapLogMessage) {
        emit("info", message)
        logger.info("\(message.text, privacy: .public)")
    }

    func notice(_ message: TapLogMessage) {
        emit("notice", message)
        logger.notice("\(message.text, privacy: .public)")
    }

    func warning(_ message: TapLogMessage) {
        emit("warning", message)
        logger.warning("\(message.text, privacy: .public)")
    }

    func error(_ message: TapLogMessage) {
        emit("error", message)
        logger.error("\(message.text, privacy: .public)")
    }

    func fault(_ message: TapLogMessage) {
        emit("fault", message)
        logger.fault("\(message.text, privacy: .public)")
    }

    func log(level: OSLogType, _ message: TapLogMessage) {
        emit(Self.levelName(level), message)
        logger.log(level: level, "\(message.text, privacy: .public)")
    }

    private func emit(_ level: String, _ message: TapLogMessage) {
        AudioTapLogSink.emit(
            AudioTapLogRecord(
                date: Date(),
                level: level,
                subsystem: subsystem,
                category: category,
                message: message.text,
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
