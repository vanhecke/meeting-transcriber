@testable import AudioTapLib
import XCTest

final class TapLoggerPrivacyTests: XCTestCase {
    func testUnannotatedStringIsPrivateAndPublicStringStaysVisible() {
        let message = TapLogMessage(
            "title=\("meeting-title") channel=\("mic", privacy: .public) count=\(2)",
        )
        XCTAssertEqual(message.text, "title=<private> channel=mic count=2")
    }

    func testPrivacyLevelsForStringsAndScalars() {
        XCTAssertEqual(
            TapLogMessage("s=\("title", privacy: .public)").text,
            "s=title",
        )
        XCTAssertEqual(
            TapLogMessage("s=\("title", privacy: .private)").text,
            "s=<private>",
        )
        XCTAssertEqual(
            TapLogMessage("s=\("title", privacy: .sensitive)").text,
            "s=<private>",
        )
        XCTAssertEqual(
            TapLogMessage("s=\("title", privacy: .auto)").text,
            "s=<private>",
        )
        XCTAssertEqual(TapLogMessage("n=\(7, privacy: .public)").text, "n=7")
        XCTAssertEqual(TapLogMessage("n=\(7, privacy: .private)").text, "n=<private>")
        XCTAssertEqual(
            TapLogMessage("n=\(7, privacy: .sensitive)").text,
            "n=<private>",
        )
        XCTAssertEqual(TapLogMessage("n=\(7, privacy: .auto)").text, "n=7")
    }

    func testInstalledSinkReceivesTheRedactedLine() {
        let received = RecordBox()
        AudioTapLogSink.install { record in
            received.append(record.message)
        }
        defer { AudioTapLogSink.install(nil) }

        TapLogger(subsystem: "com.meetingtranscriber.audiotap", category: "TapLoggerPrivacyTests")
            .info("device=\("Built-in Microphone")")

        XCTAssertEqual(received.messages, ["device=<private>"])
    }
}

/// Collects sink messages. The sink handler is `@Sendable`, so the array sits
/// behind a lock.
private final class RecordBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String] = []

    var messages: [String] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func append(_ message: String) {
        lock.lock()
        storage.append(message)
        lock.unlock()
    }
}
