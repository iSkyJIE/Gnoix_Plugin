import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - Extractor registry
//
// Swift port of yt-dlp's extractor selection (`YoutubeDL.get_info_extractor`
// / `gen_extractors()`): try the specialised extractors first by URL, fall
// back to the generic extractor. yt-dlp ships 1000+ extractors; this port
// ships two — YouTube and Generic — and says so in the README instead of
// pretending otherwise.

/// One site handler. yt-dlp concept: an `InfoExtractor` subclass.
public protocol VideoExtractor: Sendable {
    /// Whether this extractor claims the URL (yt-dlp: `suitable()`).
    func canHandle(url: URL) -> Bool
    /// Resolve the URL to a `VideoInfo` (yt-dlp: `_real_extract()`).
    func extract(url: URL) async throws -> VideoInfo
}

public enum ExtractorRegistry {

    /// Extractors in priority order. YouTube first; Generic last as the
    /// catch-all, exactly like yt-dlp's `GenericIE` fallback.
    public static func extractors(session: URLSession = .shared) -> [any VideoExtractor] {
        [YouTubeExtractor(session: session), GenericExtractor(session: session)]
    }

    /// Pick the extractor for a URL string and run it.
    public static func extract(urlString: String, session: URLSession = .shared) async throws -> VideoInfo {
        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme == "http" || url.scheme == "https" else {
            throw ExtractorError.invalidURL(urlString)
        }
        let extractors = extractors(session: session)
        guard let extractor = extractors.first(where: { $0.canHandle(url: url) }) else {
            throw ExtractorError.unsupportedHost(url.host ?? urlString)
        }
        return try await extractor.extract(url: url)
    }
}
