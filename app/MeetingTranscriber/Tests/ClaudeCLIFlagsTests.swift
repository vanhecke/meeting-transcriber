@testable import Core
import XCTest

final class ClaudeCLIFlagsTests: XCTestCase {
    func testDefaultFlagsParseToTheHistoricalArgumentVector() {
        XCTAssertEqual(ClaudeCLIFlags.parse(ClaudeCLIFlags.defaultFlags), ClaudeCLIFlags.defaultArguments)
        XCTAssertEqual(
            ClaudeCLIFlags.defaultArguments,
            ["-p", "-", "--output-format", "stream-json", "--verbose", "--model", "sonnet", "--tools", "", "--strict-mcp-config"],
        )
    }

    func testResolvedDefaultMatchesTheHistoricalArgumentVector() {
        XCTAssertEqual(ClaudeCLIFlags.resolvedArguments(from: ClaudeCLIFlags.defaultFlags), ClaudeCLIFlags.defaultArguments)
    }

    func testCustomFlagsCanDropStrictMCPConfig() {
        let flags = #"-p - --output-format stream-json --verbose --model sonnet --tools """#
        XCTAssertEqual(
            ClaudeCLIFlags.resolvedArguments(from: flags),
            ["-p", "-", "--output-format", "stream-json", "--verbose", "--model", "sonnet", "--tools", ""],
        )
    }

    func testEmptyAndWhitespaceInputUseTheDefaultFlags() {
        XCTAssertEqual(ClaudeCLIFlags.resolvedArguments(from: ""), ClaudeCLIFlags.defaultArguments)
        XCTAssertEqual(ClaudeCLIFlags.resolvedArguments(from: "   \n\t  "), ClaudeCLIFlags.defaultArguments)
    }

    func testQuotedEmptyStringIsItsOwnArgument() {
        XCTAssertEqual(ClaudeCLIFlags.parse(#"--tools """#), ["--tools", ""])
        XCTAssertEqual(ClaudeCLIFlags.parse("--tools ''"), ["--tools", ""])
    }

    func testQuotedArgumentKeepsSpaces() {
        XCTAssertEqual(ClaudeCLIFlags.parse(#"--model "sonnet opus""#), ["--model", "sonnet opus"])
        XCTAssertEqual(ClaudeCLIFlags.parse("--model 'sonnet opus'"), ["--model", "sonnet opus"])
    }

    func testUnclosedQuoteTakesTheRestOfTheString() {
        XCTAssertEqual(ClaudeCLIFlags.parse(#"--model "sonnet opus"#), ["--model", "sonnet opus"])
    }

    func testMissingPrintAndStdinMarkerAreRestored() {
        XCTAssertEqual(
            ClaudeCLIFlags.resolvedArguments(from: "--model sonnet"),
            ["-p", "-", "--output-format", "stream-json", "--verbose", "--model", "sonnet"],
        )
    }

    func testPrintWithoutStdinMarkerGetsTheMarker() {
        XCTAssertEqual(
            Array(ClaudeCLIFlags.resolvedArguments(from: "-p --model sonnet").prefix(2)),
            ["-p", "-"],
        )
        XCTAssertEqual(
            Array(ClaudeCLIFlags.resolvedArguments(from: "-p hello --model sonnet").prefix(2)),
            ["-p", "-"],
        )
    }

    func testMissingOutputFormatIsRestoredAsStreamJSON() {
        let args = ClaudeCLIFlags.resolvedArguments(from: "-p - --model sonnet")
        XCTAssertEqual(Array(args.prefix(4)), ["-p", "-", "--output-format", "stream-json"])
    }

    func testADifferentOutputFormatIsForcedBackToStreamJSON() {
        let args = ClaudeCLIFlags.resolvedArguments(from: "-p - --output-format json --model sonnet")
        XCTAssertEqual(args[2], "--output-format")
        XCTAssertEqual(args[3], "stream-json")
    }

    func testOutputFormatEqualsFormIsNormalizedToStreamJSON() {
        let args = ClaudeCLIFlags.resolvedArguments(from: "-p - --output-format=text --verbose --model sonnet")
        XCTAssertEqual(Array(args.prefix(5)), ["-p", "-", "--output-format", "stream-json", "--verbose"])
        XCTAssertFalse(args.contains("--output-format=text"))
    }

    func testOutputFormatWithoutAValueDoesNotOverwriteTheNextFlag() {
        let args = ClaudeCLIFlags.resolvedArguments(from: "-p - --output-format --verbose --model sonnet")
        XCTAssertEqual(Array(args.prefix(5)), ["-p", "-", "--output-format", "stream-json", "--verbose"])
        XCTAssertTrue(args.contains("--model"))
    }

    func testMissingVerboseIsRestored() {
        let args = ClaudeCLIFlags.resolvedArguments(from: "-p - --output-format stream-json --model sonnet")
        XCTAssertTrue(args.contains("--verbose"), "arguments were: \(args)")
    }

    func testPrintEqualsFormIsNormalizedToStdin() {
        let long = ClaudeCLIFlags.resolvedArguments(from: "--print=hello --model sonnet")
        XCTAssertEqual(Array(long.prefix(2)), ["--print", "-"])
        XCTAssertFalse(long.contains("--print=hello"), "arguments were: \(long)")

        let short = ClaudeCLIFlags.resolvedArguments(from: "-p=hello --model sonnet")
        XCTAssertEqual(Array(short.prefix(2)), ["-p", "-"])
        XCTAssertFalse(short.contains("-p=hello"), "arguments were: \(short)")
    }
}
