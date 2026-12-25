import Foundation

/// The Claude CLI flags a protocol run is started with, and how a Settings
/// string becomes that argument vector.
///
/// `defaultFlags` is the exact vector the generator always passed, minus the
/// binary name and the help-probed `--no-session-persistence`. A blank setting
/// uses that default. Quoted arguments keep spaces and empty values, so
/// `--tools ""` stays an empty tool list. The generator always reads the
/// prompt from stdin (`-p -`) and always asks for `stream-json`, because that
/// is how it talks to the CLI; those two are restored when a custom string
/// leaves them out.
package enum ClaudeCLIFlags {
    /// Flags shown in Settings and used when the stored value is missing or blank.
    package static let defaultFlags =
        #"-p - --output-format stream-json --verbose --model sonnet --tools "" --strict-mcp-config"#

    /// `defaultFlags` already split, for callers that compare argument vectors.
    package static let defaultArguments = [
        "-p", "-", "--output-format", "stream-json", "--verbose",
        "--model", "sonnet", "--tools", "", "--strict-mcp-config",
    ]

    /// Split `text` the way a shell would for unquoted words and quoted
    /// strings. Single and double quotes group; an empty quoted string is an
    /// argument of its own. An unclosed quote takes the rest of the string.
    /// Adjacent quoted and unquoted pieces join into one argument.
    package static func parse(_ text: String) -> [String] {
        var arguments: [String] = []
        var current = ""
        var quote: Character?
        var sawQuote = false
        var index = text.startIndex

        while index < text.endIndex {
            let character = text[index]
            if let active = quote {
                if character == active {
                    quote = nil
                } else {
                    current.append(character)
                }
            } else if character.isWhitespace {
                if sawQuote || !current.isEmpty {
                    arguments.append(current)
                    current = ""
                    sawQuote = false
                }
            } else if character == "\"" || character == "'" {
                quote = character
                sawQuote = true
            } else {
                current.append(character)
            }
            index = text.index(after: index)
        }

        if sawQuote || !current.isEmpty || quote != nil {
            arguments.append(current)
        }
        return arguments
    }

    /// Argument vector for one run, before the binary name and
    /// `--no-session-persistence`. Blank input, or input that parses to
    /// nothing, uses `defaultArguments`. Required stdin and stream-json
    /// plumbing is then restored if it is missing.
    package static func resolvedArguments(from text: String) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsed = trimmed.isEmpty ? [] : Self.parse(trimmed)
        let flags = parsed.isEmpty ? Self.defaultArguments : parsed
        return Self.ensuringRequiredPlumbing(flags)
    }

    /// Keep `-p -` (print, prompt on stdin), `--output-format stream-json`,
    /// and `--verbose`. The generator writes the prompt to stdin and reads
    /// stream-json lines, so a custom flag string that drops those would
    /// hang or produce no notes. `--verbose` stays with stream-json because
    /// that is the invocation the generator has always used.
    private static func ensuringRequiredPlumbing(_ flags: [String]) -> [String] {
        ensuringVerbose(ensuringStreamJSON(ensuringPrintFromStdin(flags)))
    }

    private static func ensuringPrintFromStdin(_ flags: [String]) -> [String] {
        var args = flags
        guard let index = args.firstIndex(where: Self.isPrintFlag) else {
            args.insert(contentsOf: ["-p", "-"], at: 0)
            return args
        }
        if args[index].hasPrefix("--print=") {
            args[index] = "--print"
            args.insert("-", at: index + 1)
            return args
        }
        if args[index].hasPrefix("-p=") {
            args[index] = "-p"
            args.insert("-", at: index + 1)
            return args
        }
        let valueIndex = index + 1
        if valueIndex < args.count, args[valueIndex] == "-" {
            return args
        }
        if valueIndex < args.count, !args[valueIndex].hasPrefix("-") {
            args[valueIndex] = "-"
        } else {
            args.insert("-", at: valueIndex)
        }
        return args
    }

    private static func isPrintFlag(_ argument: String) -> Bool {
        argument == "-p" || argument == "--print"
            || argument.hasPrefix("--print=") || argument.hasPrefix("-p=")
    }

    private static func ensuringStreamJSON(_ flags: [String]) -> [String] {
        var args = flags
        if let index = args.firstIndex(where: { $0 == "--output-format" || $0.hasPrefix("--output-format=") }) {
            if args[index].hasPrefix("--output-format=") {
                args[index] = "--output-format"
                args.insert("stream-json", at: index + 1)
            } else if index + 1 < args.count, !args[index + 1].hasPrefix("-") {
                args[index + 1] = "stream-json"
            } else {
                args.insert("stream-json", at: index + 1)
            }
            return args
        }
        let insertAt: Int = if let printIndex = args.firstIndex(where: Self.isPrintFlag),
                               printIndex + 1 < args.count {
            printIndex + 2
        } else {
            0
        }
        args.insert(contentsOf: ["--output-format", "stream-json"], at: min(insertAt, args.count))
        return args
    }

    private static func ensuringVerbose(_ flags: [String]) -> [String] {
        var args = flags
        guard !args.contains("--verbose") else { return args }
        if let formatIndex = args.firstIndex(of: "--output-format"), formatIndex + 1 < args.count {
            args.insert("--verbose", at: formatIndex + 2)
        } else {
            args.append("--verbose")
        }
        return args
    }
}
