/// Call sites keep the name `Logger`. A package alias is visible to every
/// app module that imports Core, and it wins over `os.Logger`, so a new
/// `Logger(` lands in the persistent diagnostic file. FluidAudio also
/// defines `AppLogger`, so the underlying type stays `AppLogger`.
///
/// The alias lives only in Core: `scripts/ci/layering-check` matches names,
/// and a `Logger` declaration in every layer would look like an upward use.
package typealias Logger = AppLogger
