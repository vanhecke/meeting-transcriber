#if !APPSTORE
    @testable import Core
    import Foundation
    @testable import MeetingTranscriber
    import ViewInspector
    import XCTest

    /// SettingsInteractionTests is at the type_body_length cap, so the
    /// Claude CLI flags field and Reset live here.
    @MainActor
    final class ClaudeCLIFlagsSettingsTests: XCTestCase {
        // swiftlint:disable:next implicitly_unwrapped_optional
        private var defaults: UserDefaults!
        // swiftlint:disable:next implicitly_unwrapped_optional
        private var suiteName: String!

        override func setUp() async throws {
            try await super.setUp()
            suiteName = "ClaudeCLIFlagsSettingsTests-\(getpid())-\(UUID().uuidString)"
            guard let suite = DefaultsSuite.open(suiteName) else {
                XCTFail("could not create test UserDefaults suite")
                return
            }
            defaults = suite
        }

        override func tearDown() async throws {
            if let suiteName {
                DefaultsSuite.remove(suiteName)
            }
            defaults = nil
            suiteName = nil
            try await super.tearDown()
        }

        func testClaudeCLIFlagsFieldWritesBackToSettings() throws {
            let settings = AppSettings(defaults: defaults)
            settings.protocolProvider = .claudeCLI
            let view = OutputSettingsView(settings: settings)
            let custom = #"-p - --output-format stream-json --verbose --model opus --tools """#

            let field = try view.inspect()
                .find(viewWithAccessibilityIdentifier: A11yID.claudeCLIFlagsField)
                .find(ViewType.TextField.self)
            XCTAssertNotEqual(settings.claudeCLIFlags, custom, "precondition: the input must differ from the stored value")
            try field.setInput(custom)

            XCTAssertEqual(settings.claudeCLIFlags, custom)
        }

        func testClaudeCLIFlagsResetRestoresTheDefault() throws {
            let settings = AppSettings(defaults: defaults)
            settings.protocolProvider = .claudeCLI
            settings.claudeCLIFlags = "--model opus"
            let view = OutputSettingsView(settings: settings)

            try view.inspect()
                .find(viewWithAccessibilityIdentifier: A11yID.claudeCLIFlagsResetButton)
                .button()
                .tap()

            XCTAssertEqual(settings.claudeCLIFlags, ClaudeCLIFlags.defaultFlags)
        }
    }
#endif
