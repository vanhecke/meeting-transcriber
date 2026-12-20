import Foundation

/// One diagnostics line held in memory and written to the persistent log file.
struct DiagnosticLogEntry: Sendable, Equatable {
    let date: Date
    let level: String
    let subsystem: String
    let category: String
    let message: String
}

/// In-process mirror of the app's own log lines.
///
/// Standard users on macOS 26 cannot run `log stream`, `log show`, or open
/// `OSLogStore`, including `OSLogStore(scope: .currentProcessIdentifier)`.
/// Measured on macOS 26.6.2: opening that store as a standard user fails with
/// `Foundation._GenericObjCError` code 0. The persistent diagnostics file and
/// `GET /log` therefore cannot read the unified log for those users. This
/// store records each line when `AppLogger` writes it, keeps a bounded
/// in-memory window for live reads, and appends the same lines to the daily
/// file `DiagnosticExporter` already reads.
///
/// `@unchecked Sendable`: every mutation goes through `lock`.
final class DiagnosticLogStore: @unchecked Sendable {
    static let shared = DiagnosticLogStore()

    /// Matches `GET /log`'s `maxLimit`, so a live read can still return the
    /// newest 5000 lines of this process.
    static let memoryCapacity = 5000

    private let lock = NSLock()
    private var entries: [DiagnosticLogEntry] = []
    private var fileDirectory: URL?
    private var fileHandle: FileHandle?
    private var openedDateString: String?
    private let now: () -> Date
    private let processName: String
    private let processIdentifier: Int32

    private static let stampFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd HH:mm:ss.SSSSSSZ"
        fmt.locale = Locale(identifier: "en_US_POSIX")
        return fmt
    }()

    init(
        now: @escaping () -> Date = { Date() },
        processName: String = ProcessInfo.processInfo.processName,
        processIdentifier: Int32 = ProcessInfo.processInfo.processIdentifier,
    ) {
        self.now = now
        self.processName = processName
        self.processIdentifier = processIdentifier
    }

    /// Record one line. Always kept in memory. Written to today's file when
    /// `startWriting(to:)` has opened one.
    func record(
        level: String,
        subsystem: String,
        category: String,
        message: String,
        date: Date? = nil,
    ) {
        let entry = DiagnosticLogEntry(
            date: date ?? now(),
            level: level,
            subsystem: subsystem,
            category: category,
            message: message,
        )
        lock.lock()
        defer { lock.unlock() }
        entries.append(entry)
        if entries.count > Self.memoryCapacity {
            entries.removeFirst(entries.count - Self.memoryCapacity)
        }
        if fileHandle != nil {
            writeLocked(entry)
        }
    }

    /// Entries from `since` on, oldest first.
    func snapshot(since: Date) -> [DiagnosticLogEntry] {
        lock.lock()
        defer { lock.unlock() }
        return entries.filter { $0.date >= since }
    }

    /// Open today's file in `directory` and append any lines recorded before
    /// writing started. Safe to call again: a second start is a no-op while
    /// writing is already on.
    func startWriting(to directory: URL) throws {
        lock.lock()
        defer { lock.unlock() }
        guard fileHandle == nil else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileDirectory = directory
        try openTodayLocked()
        for entry in entries {
            writeLocked(entry)
        }
    }

    /// Flush and close the current file. Memory is kept so `GET /log` still
    /// works after the writer stops.
    func stopWriting() {
        lock.lock()
        defer { lock.unlock() }
        try? fileHandle?.synchronize()
        try? fileHandle?.close()
        fileHandle = nil
        fileDirectory = nil
        openedDateString = nil
    }

    /// Push buffered bytes to disk. No-op when writing is off.
    func flush() {
        lock.lock()
        defer { lock.unlock() }
        try? fileHandle?.synchronize()
    }

    /// Test seam: drop memory and close any open file.
    func resetForTesting() {
        stopWriting()
        lock.lock()
        entries.removeAll()
        lock.unlock()
    }

    /// Test seam: append raw bytes to the current file, rotating first when
    /// the UTC day has changed. Used by the day-rotation tests that used to
    /// feed the `log stream` pipe.
    func appendRaw(_ data: Data) {
        lock.lock()
        defer { lock.unlock() }
        rotateIfNeededLocked()
        try? fileHandle?.write(contentsOf: data)
    }

    /// Format one entry the way `DiagnosticExporter.parseLineDate` expects:
    /// a syslog-style timestamp, then the rest of the line.
    func formatLine(_ entry: DiagnosticLogEntry) -> String {
        let stamp = Self.stampFormatter.string(from: entry.date)
        let body = entry.message.replacingOccurrences(of: "\n", with: "\n    ")
        return "\(stamp)  localhost \(processName)[\(processIdentifier)]: "
            + "[\(entry.level)] \(entry.subsystem)/\(entry.category): \(body)"
    }

    private func openTodayLocked() throws {
        guard let directory = fileDirectory else { return }
        let date = now()
        let target = directory.appendingPathComponent(PersistentDiagnosticLog.logFileName(for: date))
        let fm = FileManager.default
        if !fm.fileExists(atPath: target.path) {
            fm.createFile(atPath: target.path, contents: nil)
        }
        let handle = try FileHandle(forWritingTo: target)
        try handle.seekToEnd()
        fileHandle = handle
        openedDateString = PersistentDiagnosticLog.dateString(for: date)
    }

    private func writeLocked(_ entry: DiagnosticLogEntry) {
        rotateIfNeededLocked()
        let line = formatLine(entry) + "\n"
        try? fileHandle?.write(contentsOf: Data(line.utf8))
    }

    private func rotateIfNeededLocked() {
        guard fileHandle != nil, let directory = fileDirectory else { return }
        let date = now()
        let today = PersistentDiagnosticLog.dateString(for: date)
        guard today != openedDateString else { return }
        let newURL = directory.appendingPathComponent(PersistentDiagnosticLog.logFileName(for: date))
        let fm = FileManager.default
        if !fm.fileExists(atPath: newURL.path) {
            fm.createFile(atPath: newURL.path, contents: nil)
        }
        // Open the new handle before closing the old one — if open fails,
        // keep writing to the old file rather than dropping every later line.
        guard let newHandle = try? FileHandle(forWritingTo: newURL) else { return }
        _ = try? newHandle.seekToEnd()
        try? fileHandle?.synchronize()
        try? fileHandle?.close()
        fileHandle = newHandle
        openedDateString = today
    }
}
