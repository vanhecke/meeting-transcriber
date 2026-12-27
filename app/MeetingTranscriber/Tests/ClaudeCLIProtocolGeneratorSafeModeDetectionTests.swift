#if !APPSTORE
    @testable import MeetingTranscriber
    @testable import ProtocolGen
    import XCTest

    /// `--safe-mode` is chosen from the CLI's `--help`, the same way
    /// `--no-session-persistence` is. A CLI that lists it gets the
    /// restriction a managed Mac can run; one that does not keeps the
    /// flags that already work.
    final class ClaudeCLIProtocolGeneratorSafeModeDetectionTests: XCTestCase {
        func testBuildSubprocessArgsUsesSafeModeRestrictionWhenAsked() {
            let args = ClaudeCLIProtocolGenerator.buildSubprocessArgs(
                claudeBin: "claude", resolvedBin: "/opt/homebrew/bin/claude",
                noSessionPersistence: true, safeMode: true,
            )
            XCTAssertEqual(
                args,
                [
                    "-p", "-", "--output-format", "stream-json", "--verbose", "--model", "sonnet",
                    "--tools", "", "--disallowedTools", "mcp__*", "--safe-mode",
                    "--no-session-persistence",
                ],
            )
            XCTAssertFalse(args.contains("--strict-mcp-config"), "arguments were: \(args)")
        }

        func testBuildSubprocessArgsKeepsStrictMCPConfigWithoutSafeMode() {
            let args = ClaudeCLIProtocolGenerator.buildSubprocessArgs(
                claudeBin: "claude", resolvedBin: "/opt/homebrew/bin/claude",
                noSessionPersistence: false, safeMode: false,
            )
            XCTAssertEqual(
                args,
                [
                    "-p", "-", "--output-format", "stream-json", "--verbose", "--model", "sonnet",
                    "--tools", "", "--strict-mcp-config",
                ],
            )
            XCTAssertFalse(args.contains("--safe-mode"), "arguments were: \(args)")
            XCTAssertFalse(args.contains("--disallowedTools"), "arguments were: \(args)")
        }

        func testHelpListsSafeModeReadsTheOptionList() {
            XCTAssertTrue(ClaudeCLIProtocolGenerator.helpListsSafeMode(
                "  --safe-mode                           Start in safe mode",
            ))
            XCTAssertFalse(ClaudeCLIProtocolGenerator.helpListsSafeMode(
                "  --strict-mcp-config                   Only use MCP servers from --mcp-config",
            ))
            XCTAssertFalse(ClaudeCLIProtocolGenerator.helpListsSafeMode(
                "  --safe-mode-foo                       Not the safe-mode flag",
            ))
        }

        /// A CLI that listed only the session flag, then an unreadable
        /// `--help` at the same path: keep the remembered session yes and
        /// fall back to the legacy `--strict-mcp-config` restriction.
        func testAnUnreadProbeAfterASessionYesUsesLegacyFlagsWhenSafeModeWasNotListed() async throws {
            let cli = try makeCLI(listsSafeMode: false)
            _ = try await generate(claudeBin: cli)

            _ = try makeCLI(listsSafeMode: true, helpReadable: false)
            let result = try await generate(claudeBin: cli)

            XCTAssertTrue(result.contains("[--no-session-persistence]"), "arguments were: \(result)")
            XCTAssertTrue(result.contains("[--tools][][--strict-mcp-config]"), "arguments were: \(result)")
            XCTAssertFalse(result.contains("[--safe-mode]"), "arguments were: \(result)")
            XCTAssertFalse(result.contains("[--disallowedTools]"), "arguments were: \(result)")
        }

        /// A managed Mac whose CLI did not list `--safe-mode` fails on
        /// `--strict-mcp-config`. After the CLI at that path is updated to
        /// one that lists the flag, the next run asks `--help` again and
        /// succeeds without restarting the app.
        func testACLIUpdatedAtTheSamePathIsAskedAgainAndUsesSafeMode() async throws {
            let cli = try makeCLI(listsSafeMode: false, refusesStrictMCPConfig: true)
            await assertFails(claudeBin: cli, containing: "enterprise MCP config")

            _ = try makeCLI(listsSafeMode: true, refusesStrictMCPConfig: true)
            let result = try await generate(claudeBin: cli)

            XCTAssertTrue(result.contains("[--safe-mode]"), "arguments were: \(result)")
            XCTAssertFalse(result.contains("[--strict-mcp-config]"), "arguments were: \(result)")
        }

        /// A CLI replaced at the same path by one that no longer knows
        /// `--safe-mode` refuses the remembered flag. `--help` is read
        /// again and, because it no longer lists `--safe-mode`, the run
        /// is retried with the legacy restriction.
        func testACLIDowngradedAtTheSamePathIsRetriedWithLegacyFlags() async throws {
            let cli = try makeCLI(listsSafeMode: true)
            _ = try await generate(claudeBin: cli)

            _ = try makeCLI(listsSafeMode: false, rejectsSafeMode: true)
            let result = try await generate(claudeBin: cli)

            XCTAssertTrue(result.contains("[--tools][][--strict-mcp-config]"), "arguments were: \(result)")
            XCTAssertFalse(result.contains("[--safe-mode]"), "arguments were: \(result)")
            XCTAssertFalse(result.contains("[--disallowedTools]"), "arguments were: \(result)")
        }

        /// After a `--safe-mode` downgrade, the retry uses
        /// `--strict-mcp-config`. On a managed Mac that retry is itself
        /// refused: the CLI's error is surfaced and the generator does
        /// not loop.
        func testASafeModeDowngradeRetryRefusedByManagedMCPSurfacesTheErrorAndDoesNotLoop() async throws {
            let cli = try makeCLI(listsSafeMode: true)
            _ = try await generate(claudeBin: cli)

            _ = try makeCLI(listsSafeMode: false, refusesStrictMCPConfig: true, rejectsSafeMode: true)
            await assertFails(claudeBin: cli, containing: "enterprise MCP config")
            XCTAssertEqual(try runCount(), 2, "one refused --safe-mode run and one refused retry")
        }

        /// A CLI whose `--help` still lists `--safe-mode` keeps getting
        /// it, even when its run refuses it: there is no retry with the
        /// legacy flags.
        func testACLIThatListsSafeModeIsNeverRetriedWithoutIt() async throws {
            let cli = try makeCLI(listsSafeMode: true, rejectsSafeMode: true)

            await assertFailsAskingForAnUpdate(claudeBin: cli, naming: "--safe-mode")
        }

        /// When asking again gets no readable answer, nothing says the
        /// CLI lacks `--safe-mode`, so there is no retry with the legacy
        /// flags.
        func testASafeModeRetryWhoseHelpCannotBeReadKeepsTheOriginalError() async throws {
            let cli = try makeCLI(listsSafeMode: true)
            _ = try await generate(claudeBin: cli)

            _ = try makeCLI(listsSafeMode: true, helpReadable: false, rejectsSafeMode: true)
            await assertFailsAskingForAnUpdate(claudeBin: cli, naming: "--safe-mode")
        }

        /// A CLI whose `--help` lists `--safe-mode` gets the managed-Mac
        /// restriction, not `--strict-mcp-config`, and still sees
        /// `CLAUDE_CODE_SAFE_MODE=1`.
        func testGenerateUsesSafeModeFlagsWhenHelpListsThem() async throws {
            let cli = try makeCLI(listsSafeMode: true)

            let result = try await generate(claudeBin: cli)

            XCTAssertTrue(
                result.contains("[--tools][][--disallowedTools][mcp__*][--safe-mode]"),
                "arguments were: \(result)",
            )
            XCTAssertFalse(result.contains("[--strict-mcp-config]"), "arguments were: \(result)")
            XCTAssertEqual(try environmentValue(), "1")
        }

        /// A CLI whose `--help` does not list `--safe-mode` keeps the
        /// restriction that already works, including `--strict-mcp-config`.
        func testGenerateKeepsLegacyFlagsWhenHelpOmitsSafeMode() async throws {
            let cli = try makeCLI(listsSafeMode: false)

            let result = try await generate(claudeBin: cli)

            XCTAssertTrue(result.contains("[--tools][][--strict-mcp-config]"), "arguments were: \(result)")
            XCTAssertFalse(result.contains("[--safe-mode]"), "arguments were: \(result)")
            XCTAssertFalse(result.contains("[--disallowedTools]"), "arguments were: \(result)")
            XCTAssertEqual(try environmentValue(), "1")
        }

        /// A managed Mac refuses `--strict-mcp-config` even when the CLI
        /// knows the option. With `--safe-mode` in `--help` the run never
        /// passes that flag, so protocol generation succeeds.
        func testGenerateSucceedsWhenTheCLIRefusesStrictMCPConfigButListsSafeMode() async throws {
            let cli = try makeCLI(listsSafeMode: true, refusesStrictMCPConfig: true)

            let result = try await generate(claudeBin: cli)

            XCTAssertTrue(result.contains("[--safe-mode]"), "arguments were: \(result)")
            XCTAssertFalse(result.contains("[--strict-mcp-config]"), "arguments were: \(result)")
            XCTAssertEqual(try environmentValue(), "1")
        }

        // MARK: - Helpers

        private let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("claude-safe-mode-\(UUID().uuidString)", isDirectory: true)

        override func setUpWithError() throws {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        }

        override func tearDown() {
            try? FileManager.default.removeItem(at: folder)
        }

        private var envPath: String {
            folder.appendingPathComponent("safe-mode.env").path
        }

        private var runCountPath: String {
            folder.appendingPathComponent("run-count").path
        }

        private func generate(claudeBin: String) async throws -> String {
            try await ClaudeCLIProtocolGenerator(claudeBin: claudeBin, language: "German", clock: ManualClock())
                .generate(transcript: "Speaker 1: hello", title: "Sync", diarized: false)
        }

        private func assertFails(
            claudeBin: String, containing expected: String, file: StaticString = #filePath, line: UInt = #line,
        ) async {
            do {
                let result = try await generate(claudeBin: claudeBin)
                XCTFail("the run should have failed, it returned: \(result)", file: file, line: line)
            } catch let ProtocolError.cliFailed(_, message) {
                XCTAssertTrue(message.contains(expected), message, file: file, line: line)
            } catch {
                XCTFail("unexpected error \(error)", file: file, line: line)
            }
        }

        private func assertFailsAskingForAnUpdate(
            claudeBin: String, naming option: String, file: StaticString = #filePath, line: UInt = #line,
        ) async {
            do {
                let result = try await generate(claudeBin: claudeBin)
                XCTFail("the run should have failed, it returned: \(result)", file: file, line: line)
            } catch let ProtocolError.cliFailed(code, message) {
                XCTAssertEqual(code, 1, file: file, line: line)
                XCTAssertTrue(message.contains("Update the Claude CLI"), message, file: file, line: line)
                XCTAssertTrue(message.contains("unknown option '\(option)'"), message, file: file, line: line)
            } catch {
                XCTFail("unexpected error \(error)", file: file, line: line)
            }
        }

        private func environmentValue() throws -> String {
            try String(contentsOfFile: envPath, encoding: .utf8)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        private func runCount() throws -> Int {
            let text = try String(contentsOfFile: runCountPath, encoding: .utf8)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return try XCTUnwrap(Int(text))
        }

        /// Fake `claude`: `--help` lists the session flag and, when asked,
        /// `--safe-mode`. A run records `CLAUDE_CODE_SAFE_MODE`, refuses
        /// `--strict-mcp-config` with the managed-Mac message when asked,
        /// refuses `--safe-mode` as an unknown option when asked, and
        /// otherwise replies with every argument in brackets. Written as a
        /// new file over any earlier one, as an installer replacing a
        /// binary does.
        private func makeCLI(
            listsSafeMode: Bool, refusesStrictMCPConfig: Bool = false, helpReadable: Bool = true,
            rejectsSafeMode: Bool = false,
        ) throws -> String {
            let safeModeHelp = listsSafeMode
                ? "printf '%s\\n' '  --safe-mode  Start in safe mode'"
                : ":"
            let helpBody = helpReadable
                ? """
                printf '%s\\n' '  --no-session-persistence  Disable session persistence'
                \(safeModeHelp)
                """
                : "printf '\\377\\n'"
            let refuse = refusesStrictMCPConfig
                ? """
                for arg in "$@"; do
                    if [ "$arg" = '--strict-mcp-config' ]; then
                        printf '%s\\n' 'You cannot use --strict-mcp-config when an enterprise MCP config is present' >&2
                        exit 1
                    fi
                done
                """
                : ""
            let rejectSafeMode = rejectsSafeMode
                ? """
                for arg in "$@"; do
                    if [ "$arg" = '--safe-mode' ]; then
                        printf '%s\\n' "error: unknown option '--safe-mode'" >&2
                        exit 1
                    fi
                done
                """
                : ""
            try? FileManager.default.removeItem(atPath: runCountPath)
            return try makeExecutableScript(in: folder, name: "claude", body: """
            if [ "$1" = "--help" ]; then
                \(helpBody)
                exit 0
            fi
            printf '%s\\n' "$\(ClaudeCLIProtocolGenerator.safeModeVariable)" > '\(envPath)'
            n=0
            if [ -f '\(runCountPath)' ]; then n=$(cat '\(runCountPath)'); fi
            printf '%s\\n' "$((n + 1))" > '\(runCountPath)'
            cat > /dev/null
            \(refuse)
            \(rejectSafeMode)
            out=''
            for arg in "$@"; do out="$out[$arg]"; done
            printf '{"type":"content_block_delta","delta":{"type":"text_delta","text":"%s"}}\\n' "$out"
            """)
        }
    }
#endif
