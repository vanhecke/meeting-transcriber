@testable import MeetingTranscriber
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

    func testMemoryIsCappedAtCapacity() {
        let store = DiagnosticLogStore()
        let since = Date().addingTimeInterval(-1)
        for i in 0 ..< (DiagnosticLogStore.memoryCapacity + 25) {
            store.record(
                level: "info", subsystem: AppPaths.logSubsystem, category: "t",
                message: "line-\(i)",
            )
        }

        let entries = store.snapshot(since: since)
        XCTAssertEqual(entries.count, DiagnosticLogStore.memoryCapacity)
        XCTAssertEqual(entries.first?.message, "line-25")
        XCTAssertEqual(entries.last?.message, "line-\(DiagnosticLogStore.memoryCapacity + 24)")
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
        let logger = AppLogger(
            subsystem: AppPaths.logSubsystem, category: "DiagnosticLogStoreTests", store: store,
        )
        logger.error("visible <private>")

        XCTAssertEqual(store.snapshot(since: .distantPast).map(\.message), ["visible <private>"])
    }
}
