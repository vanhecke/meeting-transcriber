#if !APPSTORE
    @testable import Core
    import Foundation
    import XCTest

    final class AppSettingsClaudeCLIFlagsTests: XCTestCase {
        // swiftlint:disable:next implicitly_unwrapped_optional
        private var settings: AppSettings!
        // swiftlint:disable:next implicitly_unwrapped_optional
        private var defaults: UserDefaults!

        override func setUp() {
            super.setUp()
            let suite = "AppSettingsClaudeCLIFlagsTests-\(getpid())-\(UUID().uuidString)"
            guard let opened = DefaultsSuite.open(suite) else {
                XCTFail("could not create test UserDefaults suite")
                return
            }
            defaults = opened
            settings = AppSettings(defaults: defaults)
            addTeardownBlock { DefaultsSuite.remove(suite) }
        }

        override func tearDown() {
            settings = nil
            defaults = nil
            super.tearDown()
        }

        func testClaudeCLIFlagsDefaultToTheHistoricalFlags() {
            XCTAssertEqual(settings.claudeCLIFlags, ClaudeCLIFlags.defaultFlags)
        }

        func testClaudeCLIFlagsPersist() {
            let custom = #"-p - --output-format stream-json --verbose --model sonnet --tools """#
            settings.claudeCLIFlags = custom
            XCTAssertEqual(defaults.string(forKey: "claudeCLIFlags"), custom)
            let fresh = AppSettings(defaults: defaults)
            XCTAssertEqual(fresh.claudeCLIFlags, custom)
        }

        func testBlankClaudeCLIFlagsAreStoredAsTyped() {
            settings.claudeCLIFlags = "   "
            XCTAssertEqual(defaults.string(forKey: "claudeCLIFlags"), "   ")
            XCTAssertEqual(ClaudeCLIFlags.resolvedArguments(from: settings.claudeCLIFlags), ClaudeCLIFlags.defaultArguments)
        }
    }
#endif
