import Foundation
import os.log

private let logger = AppLogger(subsystem: AppPaths.logSubsystem, category: "SpeakerMatcher")

extension SpeakerMatcher {
    /// Forensic log for a single label match decision. Names are
    /// SHA-256-pseudonymized via `String.pseudonymized` so the log can be
    /// shared in bug reports without leaking real speaker names. Distances
    /// and margins are public; the per-label classifier ID is public too.
    static func logMatchDecision(
        label: String,
        best: TopCandidate?,
        second: TopCandidate?,
        assigned: String,
        thresholds: (distance: Float, margin: Float),
    ) {
        guard let best else {
            logger.info(
                "speaker_match label=\(label) result=no_candidates",
            )
            return
        }
        let bestPseudo = best.name.pseudonymized
        let secondPseudo = second?.name.pseudonymized ?? "none"
        let secondDist = second?.hybrid ?? .greatestFiniteMagnitude
        let actualMargin = secondDist - best.hybrid

        if assigned == best.name {
            logger.info(
                "speaker_match_assigned label=\(label) speaker=\(bestPseudo) bestDist=\(best.hybrid) secondDist=\(secondDist) margin=\(actualMargin)",
            )
        } else if best.hybrid >= thresholds.distance {
            logger.info(
                "speaker_match_rejected label=\(label) reason=above_threshold dist=\(best.hybrid) threshold=\(thresholds.distance) candidate=\(bestPseudo)",
            )
        } else {
            logger.info(
                "speaker_match_rejected label=\(label) reason=below_margin margin=\(actualMargin) min=\(thresholds.margin) candidate=\(bestPseudo) runner_up=\(secondPseudo)",
            )
        }
    }
}
