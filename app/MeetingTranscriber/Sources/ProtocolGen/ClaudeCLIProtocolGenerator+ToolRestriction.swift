#if !APPSTORE

    import Foundation

    /// Starting the CLI with no tools and no MCP servers.
    ///
    /// The prompt carries the transcript, which is untrusted text: anything
    /// said in a meeting, or anything in an imported file. Left to itself the
    /// CLI session gets the user's full tool set, shell included, and every
    /// MCP server the user configured, so a sentence in the meeting could ask
    /// the model to use them. Writing a protocol is text in, text out and
    /// needs no tool. `--tools ""` removes every built-in tool and
    /// `--strict-mcp-config` drops every MCP server not given with
    /// `--mcp-config`, which this app passes none of. Neither changes which
    /// settings, credentials or environment the CLI reads, so a CLI routed
    /// through the user's own settings (API key, proxy) keeps working.
    ///
    /// A CLI older than these options refuses them as unknown. Unlike
    /// `noSessionPersistenceFlag`, there is no second run without them: that
    /// run would hand the transcript to an unrestricted session, which is
    /// what the options are there to prevent, and a fallback nobody sees
    /// would quietly undo it. The run fails instead, with a message asking
    /// for a newer CLI. `--disallowedTools` is no substitute either: it can
    /// only name tools known in advance, not whatever MCP servers a user has.
    extension ClaudeCLIProtocolGenerator {
        /// The empty tool list is an argument of its own. `--tools` takes a
        /// variadic list, so it must be followed by another option or end
        /// the arguments, never by the prompt.
        static let noToolsArguments = ["--tools", "", "--strict-mcp-config"]

        /// Whether a run given the restriction was refused it. `--tools` counts
        /// only when the run asked for an empty tool list: a custom value is a
        /// user choice, and an unknown-option line for it is not the old-CLI
        /// case this message is for. `--strict-mcp-config` still counts whenever
        /// the run passed it, including the `--option=value` spelling.
        static func rejectedToolRestriction(stderr: String, message: String, arguments: [String]) -> Bool {
            if usedEmptyToolsRestriction(arguments),
               rejectedRestrictionOption("--tools", stderr: stderr, message: message, arguments: arguments) {
                return true
            }
            return rejectedRestrictionOption(
                "--strict-mcp-config", stderr: stderr, message: message, arguments: arguments,
            )
        }

        /// The default restriction is `--tools` followed by an empty argument,
        /// matching `noToolsArguments`, or the `--tools=` spelling of that
        /// empty list.
        private static func usedEmptyToolsRestriction(_ arguments: [String]) -> Bool {
            if arguments.contains("--tools=") { return true }
            guard let index = arguments.firstIndex(of: noToolsArguments[0]) else { return false }
            let valueIndex = index + 1
            return valueIndex < arguments.count && arguments[valueIndex] == noToolsArguments[1]
        }

        private static func rejectedRestrictionOption(
            _ option: String, stderr: String, message: String, arguments: [String],
        ) -> Bool {
            if rejectedOption(option, stderr: stderr, message: message, arguments: arguments) {
                return true
            }
            guard arguments.contains(where: { $0.hasPrefix("\(option)=") }) else { return false }
            let option = option.lowercased()
            let wordings = ["unknown option", "unrecognized option", "unrecognised option", "invalid option"]
            return [stderr, message].contains { text in
                text.split(whereSeparator: \.isNewline).contains { line in
                    let line = line.lowercased()
                    return line.contains(option) && wordings.contains { line.contains($0) }
                }
            }
        }

        /// The message for a run whose CLI refused the restriction, ending
        /// with what the CLI itself reported.
        static func toolRestrictionRejectedMessage(_ cliMessage: String) -> String {
            "This Claude CLI cannot start a session without tools (it does not know --tools or "
                + "--strict-mcp-config), so no protocol was generated. "
                + "Update the Claude CLI and try again. The CLI said: \(cliMessage)"
        }
    }

#endif
