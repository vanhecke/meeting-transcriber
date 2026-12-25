import Foundation
import os.log

/// A log line whose interpolations keep os_log privacy.
///
/// A value with no `privacy:` is private when os_log would redact it: dynamic
/// strings and objects. Integers, floating-point values and booleans stay
/// visible, matching `OSLogPrivacy.auto`. `privacy: .public` keeps a value
/// visible. Anything else is stored and written to the unified log as
/// `<private>`.
package struct DiagnosticLogMessage: ExpressibleByStringLiteral, ExpressibleByStringInterpolation, Sendable {
    /// The line with private interpolations replaced by `<private>`.
    package let text: String

    package init(stringLiteral value: String) {
        text = value
    }

    package init(stringInterpolation: StringInterpolation) {
        text = stringInterpolation.text
    }

    /// A line that is already rendered and contains nothing private.
    package init(_ text: String) {
        self.text = text
    }

    package struct StringInterpolation: StringInterpolationProtocol {
        var text = ""

        package init(literalCapacity: Int, interpolationCount: Int) {
            text.reserveCapacity(literalCapacity + interpolationCount * 8)
        }

        package mutating func appendLiteral(_ literal: String) {
            text += literal
        }

        package mutating func appendInterpolation(_ value: some Any, privacy: OSLogPrivacy = .auto) {
            text += DiagnosticLogRedaction.render(value, privacy: privacy)
        }

        package mutating func appendInterpolation(
            _ value: Double,
            format: OSLogFloatFormatting,
            privacy: OSLogPrivacy = .auto,
        ) {
            text += DiagnosticLogRedaction.render(value, format: format, privacy: privacy)
        }

        package mutating func appendInterpolation(
            _ value: Float,
            format: OSLogFloatFormatting,
            privacy: OSLogPrivacy = .auto,
        ) {
            text += DiagnosticLogRedaction.render(Double(value), format: format, privacy: privacy)
        }
    }
}

/// Renders one interpolation the way the diagnostic store and the unified log
/// should show it.
enum DiagnosticLogRedaction {
    static func render(_ value: some Any, privacy: OSLogPrivacy) -> String {
        shows(value, privacy: privacy) ? describe(value) : "<private>"
    }

    static func render(_ value: Double, format: OSLogFloatFormatting, privacy: OSLogPrivacy) -> String {
        guard shows(value, privacy: privacy) else { return "<private>" }
        // Every current call site asks for one decimal (`precision: 1`).
        // `OSLogFloatFormatting` keeps the precision internal, and reading it
        // back through `Mirror` does not return the value that was passed.
        _ = format
        return String(format: "%.1f", value)
    }

    /// `.public` is always visible. `.auto` follows os_log: scalars are
    /// visible, strings and objects are not. `.private` and `.sensitive` hide
    /// the value.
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

        case "auto":
            return .automatic

        default:
            // `.private`, `.sensitive`, and any layout `Mirror` cannot read.
            // Fail closed so a scalar marked private cannot leak if
            // `OSLogPrivacy`'s internal shape changes.
            return .hidden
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
