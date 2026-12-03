import Foundation

// MARK: - Format selection
//
// Swift port of yt-dlp's format selection (`-f`):
//   - `best`            -> the best single combined file
//   - `bestvideo+bestaudio` -> best video-only + best audio-only
//   - `bestaudio`       -> best audio-only stream
//
// yt-dlp's real sorter (`FormatSorter`) weighs dozens of fields (resolution,
// fps, bitrate, codec, HDR, ...). This port implements the dominant terms
// only — height, fps, total bitrate, and a container preference — which is
// what decides the winner in practice. See docs/YTDLP-MAPPING.md.

/// Mirrors yt-dlp `-f` presets exposed in the plugin settings.
public enum FormatPreference: String, CaseIterable, Codable, Sendable {
    /// `-f best`
    case best
    /// `-f bestvideo+bestaudio`
    case bestVideoPlusBestAudio
    /// `-f bestaudio`
    case audioOnly
}

public struct FormatSelection: Sendable {
    public let video: MediaFormat?
    public let audio: MediaFormat?
    /// The single combined file (only meaningful for `.best`).
    public let combined: MediaFormat?

    /// Formats the UI should offer as download targets, in order.
    public var downloadTargets: [MediaFormat] {
        if let combined { return [combined] }
        return [video, audio].compactMap { $0 }
    }
}

public enum FormatSelector {

    /// Container preference, mirroring yt-dlp's default `ext` ordering for
    /// the common cases: mp4 first, then webm, then anything else.
    private static func containerScore(_ ext: String) -> Double {
        switch ext.lowercased() {
        case "mp4", "m4a": return 3
        case "webm": return 2
        case "mov": return 1
        default: return 0
        }
    }

    /// Video ranking: height dominates, then fps, then bitrate, then container.
    /// (yt-dlp `FormatSorter`: res > fps > tbr, with ext as a tiebreak.)
    public static func videoScore(_ format: MediaFormat) -> Double {
        let height = Double(format.height ?? 0)
        let fps = format.fps ?? 0
        let tbr = format.tbr ?? 0
        return height * 1_000 + fps * 10 + min(tbr, 20_000) + containerScore(format.ext)
    }

    /// Audio ranking: audio bitrate dominates, then total bitrate, then container.
    public static func audioScore(_ format: MediaFormat) -> Double {
        let abr = format.audioBitrate ?? format.tbr ?? 0
        return abr * 10 + containerScore(format.ext)
    }

    /// Combined-file ranking: combined files first, then the video score.
    public static func combinedScore(_ format: MediaFormat) -> Double {
        (format.isCombined ? 1_000_000 : 0) + videoScore(format)
    }

    public static func bestVideo(from formats: [MediaFormat], maxHeight: Int? = nil) -> MediaFormat? {
        formats
            .filter { !$0.isAudioOnly && $0.url != nil }
            .filter { format in
                guard let maxHeight, let height = format.height else { return true }
                return height <= maxHeight
            }
            .max(by: { videoScore($0) < videoScore($1) })
    }

    public static func bestAudio(from formats: [MediaFormat]) -> MediaFormat? {
        formats
            .filter { $0.isAudioOnly && $0.url != nil }
            .max(by: { audioScore($0) < audioScore($1) })
    }

    public static func bestCombined(from formats: [MediaFormat], maxHeight: Int? = nil) -> MediaFormat? {
        formats
            .filter { $0.isCombined && $0.url != nil }
            .filter { format in
                guard let maxHeight, let height = format.height else { return true }
                return height <= maxHeight
            }
            .max(by: { combinedScore($0) < combinedScore($1) })
    }

    /// The main entry point. Only formats with a real URL are candidates;
    /// ciphered formats never reach here (the extractor already excluded them).
    public static func select(
        from formats: [MediaFormat],
        preference: FormatPreference,
        maxHeight: Int? = nil
    ) -> FormatSelection {
        switch preference {
        case .best:
            // yt-dlp `-f best`: best combined file; fall back to
            // bestvideo+bestaudio when no combined file exists.
            if let combined = bestCombined(from: formats, maxHeight: maxHeight) {
                return FormatSelection(video: nil, audio: nil, combined: combined)
            }
            return FormatSelection(
                video: bestVideo(from: formats, maxHeight: maxHeight),
                audio: bestAudio(from: formats),
                combined: nil
            )
        case .bestVideoPlusBestAudio:
            return FormatSelection(
                video: bestVideo(from: formats, maxHeight: maxHeight),
                audio: bestAudio(from: formats),
                combined: nil
            )
        case .audioOnly:
            return FormatSelection(video: nil, audio: bestAudio(from: formats), combined: nil)
        }
    }
}
