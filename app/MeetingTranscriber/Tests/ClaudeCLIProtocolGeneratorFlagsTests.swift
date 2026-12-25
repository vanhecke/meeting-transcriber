#if !APPSTORE
    @testable import Core
    import Foundation
    @testable import ProtocolGen
    import XCTest

    /// Custom Claude CLI flags from Settings reach the subprocess, including
    /// a string that drops `--strict-mcp-config`.
    final class ClaudeCLIProtocolGeneratorFlagsTests: XCTestCase {
        func testBuildSubprocessArgsUsesCustomFlagsWithoutStrictMCPConfig() {
            let flags = #"-p - --output-format stream-json --verbose --model opus --tools """#
            let args = ClaudeCLIProtocolGenerator.buildSubprocessArgs(
                claudeBin: "claude",
                resolvedBin: "/opt/homebrew/bin/claude",
                noSessionPersistence: false,
                cliFlags: flags,
            )
            XCTAssertEqual(
                args,
                ["-p", "-", "--output-format", "stream-json", "--verbose", "--model", "opus", "--tools", ""],
            )
            XCTAssertFalse(args.contains("--strict-mcp-config"), "arguments were: \(args)")
        }

        func testBuildSubprocessArgsBlankFlagsKeepTheDefaultVector() {
            let args = ClaudeCLIProtocolGenerator.buildSubprocessArgs(
                claudeBin: "claude",
                resolvedBin: "/opt/homebrew/bin/claude",
                noSessionPersistence: true,
                cliFlags: "  ",
            )
            XCTAssertEqual(
                args,
                [
                    "-p", "-", "--output-format", "stream-json", "--verbose", "--model", "sonnet",
                    "--tools", "", "--strict-mcp-config", "--no-session-persistence",
                ],
            )
        }

        func testBuildSubprocessArgsDoesNotDuplicateTheSessionFlag() {
            let flags = ClaudeCLIFlags.defaultFlags + " --no-session-persistence"
            let args = ClaudeCLIProtocolGenerator.buildSubprocessArgs(
                claudeBin: "claude",
                resolvedBin: "/opt/homebrew/bin/claude",
                noSessionPersistence: true,
                cliFlags: flags,
            )
            XCTAssertEqual(args.filter { $0 == "--no-session-persistence" }.count, 1, "arguments were: \(args)")
        }

        func testBuildSubprocessArgsRetryStripsTheSessionFlagFromCustomFlags() {
            let flags = ClaudeCLIFlags.defaultFlags + " --no-session-persistence"
            let args = ClaudeCLIProtocolGenerator.buildSubprocessArgs(
                claudeBin: "claude",
                resolvedBin: "/opt/homebrew/bin/claude",
                noSessionPersistence: false,
                cliFlags: flags,
            )
            XCTAssertFalse(args.contains("--no-session-persistence"), "arguments were: \(args)")
        }

        func testGeneratePassesCustomFlagsWithoutStrictMCPConfig() async throws {
            let folder = FileManager.default.temporaryDirectory
                .appendingPathComponent("claude-flags-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            addTeardownBlock { try? FileManager.default.removeItem(at: folder) }

            let script = try makeExecutableScript(in: folder, name: "claude", body: """
            if [ "$1" = "--help" ]; then
                printf '%s\\n' '  --no-session-persistence  Disable session persistence'
                exit 0
            fi
            cat > /dev/null
            out=''
            for arg in "$@"; do out="$out[$arg]"; done
            printf '{"type":"content_block_delta","delta":{"type":"text_delta","text":"%s"}}\\n' "$out"
            """)

            let flags = #"-p - --output-format stream-json --verbose --model sonnet --tools """#
            let result = try await ClaudeCLIProtocolGenerator(
                claudeBin: script, language: "German", clock: ManualClock(), cliFlags: flags,
            ).generate(transcript: "Speaker 1: hello", title: "Sync", diarized: false)

            XCTAssertTrue(result.contains("[--model][sonnet][--tools][]"), "arguments were: \(result)")
            XCTAssertFalse(result.contains("[--strict-mcp-config]"), "arguments were: \(result)")
        }
    }
#endif
