import Core

/// The test target imports `os` next to Core, so `Logger` would otherwise
/// resolve to `os.Logger` or be ambiguous. The `Core.` prefix is required
/// because FluidAudio also defines an `AppLogger`.
typealias Logger = Core.AppLogger
