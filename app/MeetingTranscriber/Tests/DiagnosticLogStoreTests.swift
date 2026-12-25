@testable import AudioTapLib
@testable import Core
@testable import MeetingTranscriber
import os.log
import XCTest

final class DiagnosticLogStoreTests: XCTestCase {
    func testRecordKeepsTheLineInMemory() {
        let store = DiagnosticLogStore()
        let since = Date().addingTimeInterval(-1)
        store.record(
            level: "error",
            subsystem: AppPaths.logSubsystem,
            category: "DiagnosticLogStoreTests",
            message: "memory-line",
        )

        let entries = store.snapshot(since: since)
        XCTAssertEqual(entries.map(\.message), ["memory-line"])
        XCTAssertEqual(entries.first?.level, "error")
        XCTAssertEqual(entries.first?.category, "DiagnosticLogStoreTests")
    }

    func testSnapshotDropsEntriesBeforeSince() {
        let store = DiagnosticLogStore()
        let old = Date().addingTimeInterval(-120)
        let recent = Date()
        store.record(
            level: "info", subsystem: AppPaths.logSubsystem, category: "t",
            message: "old", date: old,
        )
        store.record(
            level: "info", subsystem: AppPaths.logSubsystem, category: "t",
            message: "recent", date: recent,
        )

        XCTAssertEqual(store.snapshot(since: recent.addingTimeInterval(-1)).map(\.message), ["recent"])
    }

    func testMemoryDropsTheOlderHalfOnceItReachesTwiceCapacity() {
        let store = DiagnosticLogStore()
        let since = Date().addingTimeInterval(-1)
        let cap = DiagnosticLogStore.memoryCapacity
        for i in 0 ..< (2 * cap) {
            store.record(
                level: "info", subsystem: AppPaths.logSubsystem, category: "t",
                message: "line-\(i)",
            )
        }

        let entries = store.snapshot(since: since)
        XCTAssertEqual(entries.count, cap)
        XCTAssertEqual(entries.first?.message, "line-\(cap)")
        XCTAssertEqual(entries.last?.message, "line-\(2 * cap - 1)")
    }

    func testStartWritingFlushesLinesRecordedBeforeTheFileOpened() throws {
        let tmp = try makeTempDirectory(prefix: "DiagnosticLogStore")
        let store = DiagnosticLogStore()
        store.record(
            level: "notice", subsystem: AppPaths.logSubsystem, category: "t",
            message: "before-open",
        )

        try store.startWriting(to: tmp)
        defer { store.stopWriting() }

        let file = tmp.appendingPathComponent(PersistentDiagnosticLog.logFileName(for: Date()))
        let text = try String(contentsOf: file)
        XCTAssertTrue(text.contains("before-open"), text)
        XCTAssertNotNil(DiagnosticExporter.parseLineDate(text.split(separator: "\n").first ?? ""))
    }

    func testAppLoggerRecordsPrivateMarkerWithoutTheSecret() {
        let store = DiagnosticLogStore()
        let logger = Core.AppLogger(
            subsystem: AppPaths.logSubsystem, category: "DiagnosticLogStoreTests", store: store,
        )
        logger.error("visible <private>")

        XCTAssertEqual(store.snapshot(since: .distantPast).map(\.message), ["visible <private>"])
    }

    func testUnannotatedStringIsPrivateAndPublicStringStaysVisible() {
        let store = DiagnosticLogStore()
        let logger = Core.AppLogger(
            subsystem: AppPaths.logSubsystem, category: "DiagnosticLogStoreTests", store: store,
        )
        let secret = "meeting-title-secret"
        let shown = "public-channel"
        logger.info("title=\(secret) channel=\(shown, privacy: .public) hidden=\(secret, privacy: .private) count=\(3)")

        XCTAssertEqual(
            store.snapshot(since: .distantPast).map(\.message),
            ["title=<private> channel=public-channel hidden=<private> count=3"],
        )
    }

    func testPrivacyLevelsForStringsAndScalars() {
        XCTAssertEqual(
            DiagnosticLogMessage("s=\("title", privacy: .public)").text,
            "s=title",
        )
        XCTAssertEqual(
            DiagnosticLogMessage("s=\("title", privacy: .private)").text,
            "s=<private>",
        )
        XCTAssertEqual(
            DiagnosticLogMessage("s=\("title", privacy: .sensitive)").text,
            "s=<private>",
        )
        XCTAssertEqual(
            DiagnosticLogMessage("s=\("title", privacy: .auto)").text,
            "s=<private>",
        )
        XCTAssertEqual(
            DiagnosticLogMessage("n=\(7, privacy: .public)").text,
            "n=7",
        )
        XCTAssertEqual(
            DiagnosticLogMessage("n=\(7, privacy: .private)").text,
            "n=<private>",
        )
        XCTAssertEqual(
            DiagnosticLogMessage("n=\(7, privacy: .sensitive)").text,
            "n=<private>",
        )
        XCTAssertEqual(
            DiagnosticLogMessage("n=\(7, privacy: .auto)").text,
            "n=7",
        )
    }

    func testPublicFloatFormatKeepsTheRequestedPrecision() {
        let message = DiagnosticLogMessage(
            "gain=\(1.26, format: .fixed(precision: 1), privacy: .public)",
        )
        XCTAssertEqual(message.text, "gain=1.3")
    }

    func testDebugLinesStayInMemoryAndAreNotWrittenToDisk() throws {
        let tmp = try makeTempDirectory(prefix: "DiagnosticLogStoreDebug")
        let store = DiagnosticLogStore()
        try store.startWriting(to: tmp)
        defer { store.stopWriting() }

        store.record(
            level: "debug", subsystem: AppPaths.logSubsystem, category: "t",
            message: "debug-only-line",
        )
        store.record(
            level: "info", subsystem: AppPaths.logSubsystem, category: "t",
            message: "info-line",
        )
        store.flush()

        XCTAssertEqual(
            store.snapshot(since: .distantPast).map(\.message),
            ["debug-only-line", "info-line"],
        )
        let file = tmp.appendingPathComponent(PersistentDiagnosticLog.logFileName(for: Date()))
        let text = try String(contentsOf: file)
        XCTAssertFalse(text.contains("debug-only-line"), text)
        XCTAssertTrue(text.contains("info-line"), text)
    }

    func testStartupReplayWritesEachLineToItsOwnDay() throws {
        let tmp = try makeTempDirectory(prefix: "DiagnosticLogStoreReplay")
        let store = DiagnosticLogStore()
        let yesterday = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-05-04T23:50:00Z"))
        let later = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-05-05T00:10:00Z"))
        store.record(
            level: "info", subsystem: AppPaths.logSubsystem, category: "t",
            message: "before-midnight", date: yesterday,
        )
        store.record(
            level: "info", subsystem: AppPaths.logSubsystem, category: "t",
            message: "after-midnight", date: later,
        )

        try store.startWriting(to: tmp)
        defer { store.stopWriting() }

        let day1 = try String(contentsOf: tmp.appendingPathComponent("diagnostics-2026-05-04.log"))
        let day2 = try String(contentsOf: tmp.appendingPathComponent("diagnostics-2026-05-05.log"))
        XCTAssertTrue(day1.contains("before-midnight"), day1)
        XCTAssertFalse(day1.contains("after-midnight"), day1)
        XCTAssertTrue(day2.contains("after-midnight"), day2)
        XCTAssertFalse(day2.contains("before-midnight"), day2)
    }

    func testConcurrentRecordsAreAllPresentAfterFlush() throws {
        let tmp = try makeTempDirectory(prefix: "DiagnosticLogStoreConcurrent")
        let store = DiagnosticLogStore()
        try store.startWriting(to: tmp)
        defer { store.stopWriting() }

        let group = DispatchGroup()
        let workers = 8
        let perWorker = 40
        for worker in 0 ..< workers {
            group.enter()
            DispatchQueue.global().async {
                for index in 0 ..< perWorker {
                    store.record(
                        level: "info", subsystem: AppPaths.logSubsystem, category: "t",
                        message: "w\(worker)-\(index)",
                    )
                }
                group.leave()
            }
        }
        XCTAssertEqual(group.wait(timeout: .now() + 10), .success)
        store.flush()

        let memory = Set(store.snapshot(since: .distantPast).map(\.message))
        XCTAssertEqual(memory.count, workers * perWorker)
        let file = tmp.appendingPathComponent(PersistentDiagnosticLog.logFileName(for: Date()))
        let text = try String(contentsOf: file)
        for worker in 0 ..< workers {
            for index in 0 ..< perWorker {
                XCTAssertTrue(text.contains("w\(worker)-\(index)"), "missing w\(worker)-\(index)")
            }
        }
    }

    func testFirstWriteFailureIsNotedAndClearedByTheNextSuccess() throws {
        let tmp = try makeTempDirectory(prefix: "DiagnosticLogStoreWriteFail")
        addTeardownBlock {
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o755], ofItemAtPath: tmp.path,
            )
        }
        let store = DiagnosticLogStore()
        try store.startWriting(to: tmp)
        defer { store.stopWriting() }

        try FileManager.default.setAttributes(
            [.posixPermissions: 0o555], ofItemAtPath: tmp.path,
        )
        let tomorrow = Date().addingTimeInterval(86400)
        store.record(
            level: "info", subsystem: AppPaths.logSubsystem, category: "t",
            message: "rotate-fail", date: tomorrow,
        )
        store.flush()
        XCTAssertTrue(store.hasLoggedWriteFailure)

        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755], ofItemAtPath: tmp.path,
        )
        store.record(
            level: "info", subsystem: AppPaths.logSubsystem, category: "t",
            message: "write-ok",
        )
        store.flush()
        XCTAssertFalse(store.hasLoggedWriteFailure)
    }

    func testAudioTapLogSinkDeliversIntoTheDiagnosticStore() {
        let store = DiagnosticLogStore()
        AudioTapLogSink.install { record in
            store.record(
                level: record.level,
                subsystem: record.subsystem,
                category: record.category,
                message: record.message,
                date: record.date,
            )
        }
        defer { AudioTapLogSink.install(nil) }

        let marker = "tap-sink-\(UUID().uuidString)"
        TapLogger(subsystem: "com.meetingtranscriber.audiotap", category: "DiagnosticLogStoreTests")
            .info("tap \(marker, privacy: .public) secret=\("hidden-title")")

        XCTAssertEqual(
            store.snapshot(since: .distantPast).map(\.message),
            ["tap \(marker) secret=<private>"],
        )
    }
}
