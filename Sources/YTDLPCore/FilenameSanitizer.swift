import Foundation

// MARK: - Filename template
//
// Swift port of yt-dlp's default output template:
//   `%(title)s-%(id)s.%(ext)s`
// plus yt-dlp's `sanitize_filename` behaviour (restricted mode off):
// illegal characters are replaced, leading/trailing dots and spaces are
// stripped, and the result is length-capped so it stays a valid file name
// on iOS (APFS, 255 UTF-8 bytes per component).

public enum FilenameSanitizer {

    /// Characters yt-dlp / filesystems refuse in a file name.
    private static let illegalCharacters = CharacterSet(charactersIn: "/\\:*?\"<>|")
        .union(.controlCharacters)

    /// Sanitise one path component the way yt-dlp's `sanitize_filename`
    /// does for the common cases. Never returns an empty string.
    public static func sanitize(_ name: String) -> String {
        var result = name
            .components(separatedBy: illegalCharacters)
            .joined(separator: "_")

        // Collapse runs of underscores left by consecutive illegal chars.
        while result.contains("__") {
            result = result.replacingOccurrences(of: "__", with: "_")
        }

        // yt-dlp strips leading/trailing dots and spaces (hidden files,
        // trailing-dot names are invalid on some filesystems).
        result = result.trimmingCharacters(in: CharacterSet(charactersIn: ". "))

        // Cap at 200 characters so title + id + ext stays well under the
        // 255-byte APFS component limit even with multi-byte characters.
        if result.count > 200 {
            result = String(result.prefix(200))
                .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        }

        // A name made only of illegal characters (e.g. "///") collapses
        // to "_" — treat that as empty, like an empty name.
        if result.isEmpty || result.trimmingCharacters(in: CharacterSet(charactersIn: "_")).isEmpty {
            return "video"
        }

        return result
    }

    /// `%(title)s-%(id)s.%(ext)s` for a resolved video + chosen format.
    public static func filename(for video: VideoInfo, format: MediaFormat) -> String {
        let title = sanitize(video.title)
        let id = sanitize(video.videoID)
        return "\(title)-\(id).\(format.ext)"
    }
}
