import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - Generic extractor
//
// Swift port of yt-dlp's `GenericIE` (`yt_dlp/extractor/generic.py`):
// for any page, look for a playable media URL in the places a site usually
// puts one — <video>/<source> tags, Open Graph / Twitter player tags and
// JSON-LD `VideoObject` — and treat a direct media URL as a one-format video.
//
// This is deliberately a small subset of GenericIE: no embedded-player
// detection, no Brightcove / JWPlayer / etc. provider handling. A page with
// no discoverable media URL fails with `.noFormats` instead of guessing.

public struct GenericExtractor: VideoExtractor {
    public let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    private static let directMediaExtensions: Set<String> = [
        "mp4", "webm", "mov", "m4v", "m3u8", "mp3", "m4a", "ogg", "ogv",
    ]

    public func canHandle(url: URL) -> Bool {
        // Generic is the fallback: it claims everything the specialised
        // extractors declined (the registry only calls it last).
        true
    }

    public func extract(url: URL) async throws -> VideoInfo {
        let ext = url.pathExtension.lowercased()
        if Self.directMediaExtensions.contains(ext) {
            return directVideo(url: url)
        }
        let html = try await fetchHTML(url: url)
        return try Self.parseHTML(html, baseURL: url)
    }

    /// A direct media link is a one-format video (yt-dlp: `GenericIE`
    /// direct-download path).
    func directVideo(url: URL) -> VideoInfo {
        let ext = url.pathExtension.lowercased()
        let mediaProtocol = ext == "m3u8" ? "m3u8" : "https"
        let id = url.deletingPathExtension().lastPathComponent
        let format = MediaFormat(
            formatID: "http-0",
            ext: ext == "m3u8" ? "mp4" : ext,
            resolution: "direct",
            urlString: url.absoluteString,
            mediaProtocol: mediaProtocol,
            videoCodec: ext == "mp3" || ext == "m4a" || ext == "ogg" ? "none" : nil,
            audioCodec: ext == "mp3" || ext == "m4a" || ext == "ogg" ? "mp4a.40.2" : nil
        )
        return VideoInfo(
            videoID: id.isEmpty ? url.absoluteString : id,
            title: id.isEmpty ? url.absoluteString : id,
            uploader: url.host,
            duration: nil,
            thumbnailURLString: nil,
            webpageURLString: url.absoluteString,
            extractor: "generic",
            formats: [format]
        )
    }

    private func fetchHTML(url: URL) async throws -> String {
        var request = URLRequest(url: url)
        // A desktop browser UA: many sites only render <video> tags for it.
        request.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1",
            forHTTPHeaderField: "User-Agent"
        )
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.fetchData(for: request)
        } catch {
            throw ExtractorError.networkFailure(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw ExtractorError.httpStatus((response as? HTTPURLResponse)?.statusCode ?? 0)
        }
        guard let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            throw ExtractorError.parsingFailed("Response is not text")
        }
        return html
    }

    // MARK: Parsing (also used directly by tests, no network)

    /// Parse page HTML into a `VideoInfo`. Throws `.noFormats` when no
    /// media URL can be found — an honest failure, not a fabricated video.
    public static func parseHTML(_ html: String, baseURL: URL) throws -> VideoInfo {
        let title = metaContent(html, property: "og:title")
            ?? metaContent(html, name: "twitter:title")
            ?? titleTag(html)
            ?? baseURL.host
            ?? baseURL.absoluteString
        let thumbnail = metaContent(html, property: "og:image")
            ?? metaContent(html, name: "twitter:image")

        var candidates: [(url: String, mediaProtocol: String)] = []

        // 1. Open Graph / Twitter player stream tags (most reliable).
        for property in ["og:video:secure_url", "og:video:url", "og:video", "twitter:player:stream"] {
            if let value = metaContent(html, property: property) {
                candidates.append((value, value.hasSuffix(".m3u8") ? "m3u8" : "https"))
            }
        }

        // 2. JSON-LD VideoObject contentUrl / embedUrl.
        for value in jsonLDVideoURLs(html) {
            candidates.append((value, value.hasSuffix(".m3u8") ? "m3u8" : "https"))
        }

        // 3. <video src> / <source src> tags.
        for value in mediaTagSources(html) {
            candidates.append((value, value.hasSuffix(".m3u8") ? "m3u8" : "https"))
        }

        // Resolve relative URLs, de-duplicate, keep only media URLs.
        var seen = Set<String>()
        var formats: [MediaFormat] = []
        for (index, candidate) in candidates.enumerated() {
            guard let resolved = URL(string: candidate.url, relativeTo: baseURL)?.absoluteURL,
                  let ext = mediaExtension(of: resolved),
                  !seen.contains(resolved.absoluteString) else { continue }
            seen.insert(resolved.absoluteString)
            formats.append(MediaFormat(
                formatID: candidate.mediaProtocol == "m3u8" ? "hls-\(index)" : "http-\(index)",
                ext: ext == "m3u8" ? "mp4" : ext,
                resolution: candidate.mediaProtocol == "m3u8" ? "hls" : "direct",
                urlString: resolved.absoluteString,
                mediaProtocol: candidate.mediaProtocol
            ))
        }

        guard !formats.isEmpty else { throw ExtractorError.noFormats }

        return VideoInfo(
            videoID: baseURL.absoluteString,
            title: decodeEntities(title),
            uploader: baseURL.host,
            duration: nil,
            thumbnailURLString: thumbnail,
            webpageURLString: baseURL.absoluteString,
            extractor: "generic",
            formats: formats
        )
    }

    // MARK: - Small HTML helpers (regex-based; no parser dependency)

    static func metaContent(_ html: String, property: String? = nil, name: String? = nil) -> String? {
        let key = property.map { "property=[\"']\(NSRegularExpression.escapedPattern(for: $0))[\"']" }
            ?? name.map { "name=[\"']\(NSRegularExpression.escapedPattern(for: $0))[\"']" }
            ?? ""
        let pattern = "<meta[^>]*\(key)[^>]*content=[\"']([^\"']+)[\"']"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range(at: 1), in: html) else { return nil }
        return decodeEntities(String(html[range]))
    }

    static func titleTag(_ html: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: "<title[^>]*>(.*?)</title>", options: [.caseInsensitive, .dotMatchesLineSeparators]),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range(at: 1), in: html) else { return nil }
        return decodeEntities(String(html[range]).trimmingCharacters(in: .whitespacesAndNewlines))
    }

    static func mediaTagSources(_ html: String) -> [String] {
        var results: [String] = []
        let pattern = "<(?:video|source)[^>]*\\bsrc=[\"']([^\"']+)[\"']"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        for match in regex.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            if let range = Range(match.range(at: 1), in: html) {
                results.append(String(html[range]))
            }
        }
        return results
    }

    static func jsonLDVideoURLs(_ html: String) -> [String] {
        var results: [String] = []
        let pattern = "\"(?:contentUrl|embedUrl)\"\\s*:\\s*\"([^\"]+)\""
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return [] }
        for match in regex.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            if let range = Range(match.range(at: 1), in: html) {
                results.append(String(html[range]))
            }
        }
        return results
    }

    static func mediaExtension(of url: URL) -> String? {
        let ext = url.pathExtension.lowercased()
        if directMediaExtensions.contains(ext) { return ext }
        // Query-string media URLs (e.g. ?format=mp4) have no extension.
        return nil
    }

    /// Minimal HTML entity decoding for titles / URLs.
    static func decodeEntities(_ string: String) -> String {
        string
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
    }
}
